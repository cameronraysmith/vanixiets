"""Judge `just --dump --dump-format json` output for recipes that are not entry points.

Prints one finding per line, sorted, and nothing when the tree passes:

  recipe <path>: <violation>[, <violation>...] (body sha256 <hash>)
  exception <path>: <problem>
  module <path>: working-directory is <value>, not '..'
  <file>:<line>: optional <import|mod> statement

A recipe's path is its dumped `namepath` (`check-fast`, `nix::check`). An
exception maps a path to the sha256 of the compact JSON of the recipe's dumped
`body`, which is what `jq -c '.body'` prints without its trailing newline.
"""

import argparse
import hashlib
import json
import pathlib
import re
import sys

MAX_BODY_LINES = 3
ALLOWED_SUBSTITUTIONS = (
    "$(git rev-parse origin/main)",
    "$(nix eval --raw --impure --expr builtins.currentSystem)",
)
CONTROL_OPERATORS = re.compile(r"&&|\|\||\||;")
SHELL_KEYWORDS = re.compile(
    r"^[@-]*\s*(if|then|elif|else|fi|case|esac|for|while|until|do|done|"
    r"trap|select|function)\b"
)
OPTIONAL_STATEMENT = re.compile(r"^\s*(import|mod)\?")


def body_hash(body):
    text = json.dumps(body, separators=(",", ":"), ensure_ascii=False)
    return hashlib.sha256(text.encode()).hexdigest()


def expression_kinds(expression):
    if isinstance(expression, list):
        if expression and isinstance(expression[0], str):
            yield expression[0]
        for part in expression:
            yield from expression_kinds(part)


def line_violations(line):
    text = "".join(f if isinstance(f, str) else "{{}}" for f in line)
    found = []
    for operator in sorted(set(CONTROL_OPERATORS.findall(text))):
        found.append(f"shell control `{operator}`")
    if text.rstrip().endswith("\\"):
        found.append("line continuation")
    keyword = SHELL_KEYWORDS.match(text)
    if keyword:
        found.append(f"shell keyword `{keyword.group(1)}`")
    unpinned = text
    for pin in ALLOWED_SUBSTITUTIONS:
        unpinned = unpinned.replace(pin, "")
    if "$(" in unpinned:
        found.append("command substitution `$(`")
    if "`" in unpinned:
        found.append("command substitution in backticks")
    kinds = set()
    for fragment in line:
        if not isinstance(fragment, str):
            kinds.update(expression_kinds(fragment))
    if "if" in kinds:
        found.append("conditional interpolation")
    if "evaluate" in kinds:
        found.append("backtick interpolation")
    return found


def recipe_violations(recipe):
    found = []
    if recipe["shebang"]:
        found.append("script")
    if len(recipe["body"]) > MAX_BODY_LINES:
        found.append(f"body has {len(recipe['body'])} lines")
    for line in recipe["body"]:
        for violation in line_violations(line):
            if violation not in found:
                found.append(violation)
    return found


def walk(module, path, recipes, findings):
    if path:
        working_directory = module["settings"]["working_directory"]
        if working_directory != "..":
            shown = "unset" if working_directory is None else repr(working_directory)
            findings.append(f"module {path}: working-directory is {shown}, not '..'")
    for recipe in module["recipes"].values():
        recipes[recipe["namepath"]] = recipe
    for name, submodule in module["modules"].items():
        walk(submodule, f"{path}::{name}" if path else name, recipes, findings)


def judge(dump, exceptions, source_root):
    findings = []
    recipes = {}
    walk(dump, "", recipes, findings)
    if not recipes:
        findings.append("dump: no recipes")
    for path, recipe in recipes.items():
        violations = recipe_violations(recipe)
        digest = body_hash(recipe["body"])
        if path in exceptions:
            if not violations:
                findings.append(
                    f"exception {path}: recipe no longer violates; remove the entry"
                )
            elif exceptions[path] != digest:
                findings.append(
                    f"exception {path}: body sha256 {digest} differs from the "
                    f"pinned {exceptions[path]}"
                )
        elif violations:
            findings.append(
                f"recipe {path}: {', '.join(violations)} (body sha256 {digest})"
            )
    for path in exceptions:
        if path not in recipes:
            findings.append(f"exception {path}: names no recipe")
    root = pathlib.Path(source_root)
    sources = [root / "justfile", *sorted(root.glob("justfiles/**/*.just"))]
    for source in sources:
        if not source.is_file():
            continue
        lines = source.read_text().splitlines()
        for number, text in enumerate(lines, start=1):
            statement = OPTIONAL_STATEMENT.match(text)
            if statement:
                relative = source.relative_to(root)
                findings.append(
                    f"{relative}:{number}: optional {statement.group(1)} statement"
                )
    return sorted(findings)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--dump", required=True)
    parser.add_argument("--exceptions", required=True)
    parser.add_argument("--source-root", required=True)
    args = parser.parse_args()
    with open(args.dump) as dump, open(args.exceptions) as exceptions:
        findings = judge(json.load(dump), json.load(exceptions), args.source_root)
    sys.stdout.write("".join(f"{finding}\n" for finding in findings))


if __name__ == "__main__":
    main()
