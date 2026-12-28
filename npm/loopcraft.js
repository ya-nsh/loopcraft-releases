#!/usr/bin/env node
// The "loopcraft" command of the npm package. The program itself is a
// native binary in a package of its own for each platform, of which npm
// installs the one that fits (optionalDependencies). This starts it.
"use strict";

const { spawn } = require("node:child_process");
const os = require("node:os");

const name = require("../package.json").name;
const platform = `${process.platform}-${process.arch}`;
const exe = process.platform === "win32" ? "loopcraft.exe" : "loopcraft";

let binary;
try {
  binary = require.resolve(`${name}-${platform}/bin/${exe}`);
} catch {
  console.error(
    `loopcraft: the package for this platform, ${name}-${platform}, is not installed.\n` +
      "loopcraft runs on macOS, Linux and Windows, on x64 and arm64. If this is one of\n" +
      "them, npm was told to leave optional dependencies out (--omit=optional); install\n" +
      `again without that: npm install -g ${name}`,
  );
  process.exit(1);
}

// npm owns the binary, so "loopcraft update" must not replace it: the next
// npm install would undo that. Updating packages is still loopcraft's.
const args = process.argv.slice(2);
if (args[0] === "update" && updatesItself(args.slice(1))) {
  console.error(`loopcraft: npm installed this loopcraft; update it with: npm install -g ${name}@latest`);
  process.exit(1);
}

function updatesItself(rest) {
  for (let i = 0; i < rest.length; i++) {
    if (["--check", "--extensions", "--help", "-h"].includes(rest[i])) return false;
    if (rest[i] === "--to") i++; // its value is not a package
    else if (!rest[i].startsWith("-")) return false;
  }
  return true;
}

const child = spawn(binary, args, { stdio: "inherit" });

// Ctrl+C reaches the program from the terminal as well; it decides what
// that means, so this process only has to outlive it. A signal sent to
// this process alone is passed on.
process.on("SIGINT", () => {});
for (const signal of ["SIGTERM", "SIGHUP"]) {
  process.on(signal, () => child.kill(signal));
}

child.on("error", (err) => {
  console.error(`loopcraft: could not start ${binary}: ${err.message}`);
  process.exit(1);
});
child.on("exit", (code, signal) => {
  // 128+n is how a shell reports a program that a signal ended.
  process.exit(signal ? 128 + (os.constants.signals[signal] ?? 0) : code);
});
