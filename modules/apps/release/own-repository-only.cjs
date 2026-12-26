// Every semantic-release configuration here extends this file, and
// semantic-release loads what it extends before its first git command. A later
// refusal would not do: it pushes every tag of the clone to the repository
// package.json names, and even --dry-run fetches that repository's main over
// the clone's own. The words are those of vanixiets-root --own, which a direct
// start may not have on its PATH; they are printed here too because the loader
// can replace an error thrown here with one of its own.
const { execFileSync } = require("node:child_process");
const { realpathSync } = require("node:fs");
const { resolve } = require("node:path");

const own = realpathSync(resolve(__dirname, "../../.."));
const top = realpathSync(
  execFileSync("git", ["rev-parse", "--show-toplevel"], { cwd: own, encoding: "utf8" }).trimEnd(),
);
if (top !== own) {
  const refusal = `semantic-release: refused, nothing was done: this writes to the public repository of vanixiets, and git's top level here, ${top}, is not a checkout of it`;
  console.error(refusal);
  throw new Error(refusal);
}

module.exports = {};
