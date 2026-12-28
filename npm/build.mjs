// build.mjs makes the npm packages of a release from its published files:
// one package per platform that holds the binary, and the main one with
// the "loopcraft" command, which names the others as optional
// dependencies.
//
//   node npm/build.mjs --version 0.2.0 --assets <dir> --keys <signing_keys.txt> --out <dir>
//
// <assets> holds checksums.txt, checksums.txt.sig and the six archives.
// Nothing is built unless checksums.txt is signed with one of the keys and
// every archive matches it, the checks "loopcraft update" makes too.
import { execFileSync } from "node:child_process";
import { createHash, createPublicKey, verify } from "node:crypto";
import { chmodSync, copyFileSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { parseArgs } from "node:util";

export const NAME = "@deva00/loopcraft";
const here = dirname(fileURLToPath(import.meta.url));

// Each platform by npm's names (process.platform, process.arch) and by the
// release archive's.
const PLATFORMS = [
  { os: "darwin", cpu: "arm64", archive: "darwin_arm64.tar.gz" },
  { os: "darwin", cpu: "x64", archive: "darwin_amd64.tar.gz" },
  { os: "linux", cpu: "arm64", archive: "linux_arm64.tar.gz" },
  { os: "linux", cpu: "x64", archive: "linux_amd64.tar.gz" },
  { os: "win32", cpu: "arm64", archive: "windows_arm64.zip" },
  { os: "win32", cpu: "x64", archive: "windows_amd64.zip" },
];

const { values: args } = parseArgs({
  options: { version: { type: "string" }, assets: { type: "string" }, keys: { type: "string" }, out: { type: "string" } },
});
for (const need of ["version", "assets", "keys", "out"]) {
  if (!args[need]) fail(`--${need} is missing`);
}
if (!/^\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?$/.test(args.version)) fail(`"${args.version}" is not a version such as 1.2.0`);

function fail(message) {
  console.error(`npm/build: ${message}`);
  process.exit(1);
}

// signed says whether a line of sig is an ed25519 signature over data by
// one of the keys (signing_keys.txt: a base64 key per line, # comments).
function signed(data, sig, keys) {
  const spki = Buffer.from("302a300506032b6570032100", "hex");
  const publicKeys = keys
    .split("\n")
    .filter((line) => line.trim() && !line.startsWith("#"))
    .map((line) => Buffer.from(line.trim().split(/\s+/)[0], "base64"))
    .filter((raw) => raw.length === 32)
    .map((raw) => createPublicKey({ key: Buffer.concat([spki, raw]), format: "der", type: "spki" }));
  const signatures = sig
    .split("\n")
    .map((line) => Buffer.from(line.trim(), "base64"))
    .filter((raw) => raw.length === 64);
  return signatures.some((s) => publicKeys.some((key) => verify(null, data, key, s)));
}

const asset = (name) => join(args.assets, name);
const checksums = readFileSync(asset("checksums.txt"));
if (!signed(checksums, readFileSync(asset("checksums.txt.sig"), "utf8"), readFileSync(args.keys, "utf8"))) {
  fail("checksums.txt is not signed with a trusted release key; nothing was built");
}
const sums = new Map(
  checksums
    .toString()
    .split("\n")
    .filter(Boolean)
    .map((line) => line.split(/\s+\*?/).reverse()),
);

// The fields all the packages share. npm refuses a publish from GitHub
// Actions unless the repository is the one the workflow runs in.
const shared = {
  version: args.version,
  license: "SEE LICENSE IN LICENSE",
  author: "Deva Shriyansh Annamaraju",
  homepage: "https://loopcraft.devaa.dev",
  repository: { type: "git", url: "git+https://github.com/ya-nsh/loopcraft-releases.git" },
  bugs: "https://github.com/ya-nsh/loopcraft-releases/issues",
  publishConfig: { access: "public" },
};
const writeJSON = (dir, data) => writeFileSync(join(dir, "package.json"), JSON.stringify(data, null, 2) + "\n");

const packages = [];
const optionalDependencies = {};
const main = join(args.out, "loopcraft");
for (const p of PLATFORMS) {
  const file = `loopcraft_${args.version}_${p.archive}`;
  const want = sums.get(file);
  if (!want) fail(`checksums.txt does not list ${file}`);
  const got = createHash("sha256").update(readFileSync(asset(file))).digest("hex");
  if (got !== want) fail(`${file} does not match checksums.txt`);

  const name = `${NAME}-${p.os}-${p.cpu}`;
  const exe = p.os === "win32" ? "loopcraft.exe" : "loopcraft";
  const dir = join(args.out, `loopcraft-${p.os}-${p.cpu}`);
  mkdirSync(join(dir, "bin"), { recursive: true });
  const tmp = mkdtempSync(join(tmpdir(), "loopcraft-npm-"));
  try {
    if (file.endsWith(".zip")) execFileSync("unzip", ["-q", asset(file), "-d", tmp]);
    else execFileSync("tar", ["-xzf", asset(file), "-C", tmp]);
    copyFileSync(join(tmp, exe), join(dir, "bin", exe));
    chmodSync(join(dir, "bin", exe), 0o755);
    // The licence asks for both to go with every copy.
    for (const text of ["LICENSE", "THIRD_PARTY_NOTICES.txt"]) {
      copyFileSync(join(tmp, text), join(dir, text));
      mkdirSync(join(main, "bin"), { recursive: true });
      copyFileSync(join(tmp, text), join(main, text));
    }
  } finally {
    rmSync(tmp, { recursive: true, force: true });
  }
  writeJSON(dir, {
    name,
    description: `The ${p.os} ${p.cpu} binary of ${NAME}`,
    ...shared,
    os: [p.os],
    cpu: [p.cpu],
    files: ["bin", "THIRD_PARTY_NOTICES.txt"],
    // Package managers that keep packages in archives must unpack this one.
    preferUnplugged: true,
  });
  writeFileSync(join(dir, "README.md"), `# ${name}\n\nThe ${p.os} ${p.cpu} binary of [${NAME}](https://www.npmjs.com/package/${NAME}). Install that one.\n`);
  optionalDependencies[name] = args.version;
  packages.push(dir);
}

copyFileSync(join(here, "loopcraft.js"), join(main, "bin", "loopcraft.js"));
chmodSync(join(main, "bin", "loopcraft.js"), 0o755);
copyFileSync(join(here, "README.md"), join(main, "README.md"));
writeJSON(main, {
  name: NAME,
  description: "An agent harness for coding, in your terminal",
  ...shared,
  keywords: ["agent", "ai", "cli", "coding-agent", "mcp", "terminal"],
  bin: { loopcraft: "bin/loopcraft.js" },
  files: ["bin", "THIRD_PARTY_NOTICES.txt"],
  engines: { node: ">=18" },
  optionalDependencies,
});
packages.push(main); // last: it needs the others to be there
writeFileSync(join(args.out, "order.json"), JSON.stringify(packages.map((d) => d.split(/[\\/]/).pop())) + "\n");
console.log(`npm/build: ${packages.length} packages of ${args.version} in ${args.out}`);
