// publish.mjs publishes the packages build.mjs made, the main one last.
// A package whose version is on npm already is passed over, so a run that
// stopped half way can be run again.
//
//   node npm/publish.mjs <dir> [--dry-run]
import { execFileSync, spawnSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { join, resolve } from "node:path";

// Absolute: npm takes a relative "packages/x" for the GitHub repository
// packages/x, not for the folder.
const dir = resolve(process.argv[2]);
const dryRun = process.argv.includes("--dry-run");
const npm = process.platform === "win32" ? "npm.cmd" : "npm";

// published returns a package's versions and its latest one, or null when
// npm has no such package. Any other answer is an error: taking a failed
// lookup for "not there" could move "latest" backwards.
function published(name) {
  const r = spawnSync(npm, ["view", name, "versions", "dist-tags", "--json"], { encoding: "utf8" });
  if (r.status === 0) {
    const data = JSON.parse(r.stdout);
    return { versions: [data.versions].flat(), latest: data["dist-tags"]?.latest };
  }
  if (r.stdout.includes("E404") || r.stderr.includes("E404")) return null;
  throw new Error(`could not look up ${name} on npm: ${r.stderr || r.stdout}`);
}

const core = (v) => v.split("-")[0].split(".").map(Number);
function newer(a, b) {
  const [x, y] = [core(a), core(b)];
  for (let i = 0; i < 3; i++) if (x[i] !== y[i]) return x[i] > y[i];
  return b.includes("-") && !a.includes("-");
}

for (const folder of JSON.parse(readFileSync(join(dir, "order.json"), "utf8"))) {
  const path = join(dir, folder);
  const { name, version } = JSON.parse(readFileSync(join(path, "package.json"), "utf8"));
  const now = published(name);
  if (now?.versions.includes(version)) {
    console.log(`${name}@${version} is on npm already`);
    continue;
  }
  // "latest" is what a plain npm install gets: not a pre-release, nor an
  // older version published late.
  let tag = "latest";
  if (version.includes("-")) tag = "next";
  else if (now?.latest && !newer(version, now.latest)) tag = "previous";
  const args = ["publish", path, "--access", "public", "--tag", tag];
  if (dryRun) args.push("--dry-run");
  else if (process.env.GITHUB_ACTIONS) args.push("--provenance");
  console.log(`${dryRun ? "would publish" : "publishing"} ${name}@${version} as ${tag}`);
  execFileSync(npm, args, { stdio: "inherit" });
}
