// scan.mjs <root> <untracked.json>: every version, commit and digest written by
// hand under <root> is read by a regex manager of its modules/lib/renovate-rules.json or
// stands in a file that <untracked.json> names, { "<glob>": "<reason>" }.
// Prints each that does neither, and each glob nothing needs, and exits 1.
import { readFileSync, readdirSync } from "node:fs";
import { join, matchesGlob, relative } from "node:path";

const [root, untrackedFile] = process.argv.slice(2);
const untracked = JSON.parse(readFileSync(untrackedFile, "utf8"));
const managers = JSON.parse(
  readFileSync(join(root, "modules/lib/renovate-rules.json"), "utf8"),
).customManagers.filter((manager) => manager.customType === "regex");

const hex = /(?<![0-9a-zA-Z/+=_-])(?:[0-9a-f]{40}|sha256:[0-9a-f]{64})(?![0-9a-zA-Z/+=@])/g;
const versioned =
  /(?<![\w.-])"?(?:version|tag|ref|finalImageTag|[a-z]+Version)"?\s*[:=]\s*"([^"$\n]*\d+\.\d[^"$\n]*)"/g;
// A flake input at a commit, which `hex` leaves out for the slash before it.
const input = /"github:[^"/]+\/[^"/]+\/([0-9a-f]{40})"/g;

function spansOf(file, text) {
  const spans = [];
  for (const manager of managers) {
    if (!manager.managerFilePatterns.some((glob) => matchesGlob(file, glob))) continue;
    for (const pattern of manager.matchStrings) {
      for (const match of text.matchAll(new RegExp(pattern, "dg"))) {
        for (const group of ["currentValue", "currentDigest"]) {
          if (match.indices.groups[group]) spans.push(match.indices.groups[group]);
        }
      }
    }
  }
  return spans;
}

const unused = new Set(Object.keys(untracked));
const problems = [];
let tracked = 0;
for (const entry of readdirSync(root, { recursive: true, withFileTypes: true })) {
  if (!entry.isFile()) continue;
  const path = join(entry.parentPath, entry.name);
  const file = relative(root, path);
  const text = readFileSync(path, "utf8");
  const spans = spansOf(file, text);
  const excuse = Object.keys(untracked).find((glob) => matchesGlob(file, glob));
  const found = [
    ...[...text.matchAll(hex)].map((match) => [match.index, match[0]]),
    ...[...text.matchAll(versioned), ...text.matchAll(input)].map((match) => [
      match.index + match[0].lastIndexOf(match[1]),
      match[1],
    ]),
  ];
  for (const [at, literal] of found) {
    const line = text.slice(text.lastIndexOf("\n", at) + 1, at);
    if (/^\s*(#|\/\/)/.test(line)) continue;
    if (spans.some(([from, to]) => from <= at && at + literal.length <= to)) {
      tracked += 1;
    } else if (excuse !== undefined) {
      unused.delete(excuse);
    } else {
      problems.push(`${file}: ${literal} is read by no Renovate manager`);
    }
  }
}
problems.push(...[...unused].map((entry) => `${entry} is excused, and has no such version`));
if (problems.length > 0) {
  console.error([...new Set(problems)].sort().join("\n"));
  process.exit(1);
}
console.log(`${tracked} versions read by Renovate's regex managers`);
