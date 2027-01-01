"""Judge that every `just <name>` written as a command names a recipe, module or alias,
and every `make <target>` a target of the root Makefile.

Prints one finding per line, sorted, and nothing when the tree passes:

  <file>:<line>: just <name> names no recipe, module or alias
  <file>:<line>: just <module> <name> names no recipe or alias of module <module>
  <file>:<line>: make <target> names no target of the root Makefile
  allowance <file> <name>: the file no longer names it; remove the entry
  <file>: lists just as a runtime input
  exception <file>: no longer lists just as a runtime input; remove the entry

A reference is `just` after a backtick, the start of a line, `$ `, `-c `,
`run:`, `&&`, `;`, `(` or a quote. In Markdown only inline code spans and
fenced code blocks are read, since a command meant to be run is written as
code there. A name followed by `*` is a pattern that must match a name.

A `make` reference has the same anchors except a quote, so a quoted phrase
such as "make sure" is never read as a command. Each word after it up to the
first other token is a target: `VAR=value` assignments and flags are
skipped, and `-C`, `-f` and their long forms name another Makefile, so the
command is not judged. An allowance for a `make` reference is named
`make <target>`.
"""

import argparse
import json
import pathlib
import re
import sys

NAME = r"[A-Za-z0-9_][A-Za-z0-9_-]*"
REFERENCE = re.compile(
    r"(?:^\s*|`|\$\s*|-c\s+|run:\s*|&&\s*|;\s*|\(|[\"'])"
    rf"just\s+({NAME})(\*?)(?:[ \t]+({NAME}))?"
)
MAKE = re.compile(r"(?:^\s*|`|\$\s*|-c\s+|run:\s*|&&\s*|;\s*|\()make(?=[ \t])")
MAKE_TARGET = re.compile(r"[A-Za-z0-9_][A-Za-z0-9_.-]*")
MAKE_ASSIGNMENT = re.compile(r"[A-Za-z_][A-Za-z0-9_]*[:+?]?=\S*")
MAKE_OTHER_FILE = re.compile(r"-[Cf]|--(?:directory|file|makefile)(?:=|$)")
MAKE_ARGUMENT = {"-I", "-o", "-W", "--include-dir", "--old-file", "--what-if"}
FENCE = re.compile(r"^ {0,3}(`{3,}|~{3,})(.*)$")
COMMENT = re.compile(r"(?:^|\s)#")
INLINE_CODE = re.compile(r"(`+)(.+?)\1")
RUNTIME_INPUTS = re.compile(r"runtimeInputs\s*=")
JUST_INPUT = re.compile(r"(?<![\w.-])(?:pkgs\.)?just(?![\w-])")
MARKDOWN = {".md", ".mdx"}


class Scope:
    def __init__(self, module):
        self.names = set(module["recipes"]) | set(module["aliases"])
        self.modules = {name: Scope(sub) for name, sub in module["modules"].items()}


def inline_code(text):
    return [span.group(2) for span in INLINE_CODE.finditer(text)]


def code_line(line):
    comment = COMMENT.search(line)
    if not comment:
        return [line]
    head, tail = line[: comment.start()], line[comment.end() :]
    return [head, *inline_code(tail)]


def code_regions(path, text):
    fence = None
    for number, line in enumerate(text.splitlines(), start=1):
        if path.suffix not in MARKDOWN:
            regions = code_line(line)
        elif fence is None:
            opening = FENCE.match(line)
            if opening:
                fence = opening.group(1)
                continue
            regions = inline_code(line)
        else:
            closing = FENCE.match(line)
            if (
                closing
                and closing.group(1)[0] == fence[0]
                and len(closing.group(1)) >= len(fence)
                and not closing.group(2).strip()
            ):
                fence = None
                continue
            regions = code_line(line)
        for region in regions:
            yield number, region


def resolve(scope, name, glob, next_name):
    if glob:
        return any(n.startswith(name) for n in scope.names | set(scope.modules))
    if name in scope.modules:
        module = scope.modules[name]
        if next_name is None or next_name in module.names | set(module.modules):
            return True
        return f"just {name} {next_name} names no recipe or alias of module {name}"
    return name in scope.names


def references(scope, relative, text, path):
    for number, region in code_regions(path, text):
        for match in REFERENCE.finditer(region):
            name, glob, next_name = match.group(1), match.group(2), match.group(3)
            verdict = resolve(scope, name, glob, next_name)
            if verdict is True:
                continue
            if verdict is False:
                verdict = f"just {name}{glob} names no recipe, module or alias"
            yield name, f"{relative}:{number}: {verdict}"


def make_targets(region):
    for match in MAKE.finditer(region):
        tokens = iter(region[match.end() :].split())
        targets = []
        for token in tokens:
            if token in MAKE_ARGUMENT:
                next(tokens, None)
            elif MAKE_OTHER_FILE.match(token):
                targets = []
                break
            elif token.startswith("-") or MAKE_ASSIGNMENT.fullmatch(token):
                continue
            elif token.isdigit() and not targets:
                continue
            else:
                target = MAKE_TARGET.match(token)
                if target:
                    targets.append(target.group())
                if not target or target.end() < len(token):
                    break
        yield from targets


def make_references(targets, relative, text, path):
    for number, region in code_regions(path, text):
        for target in make_targets(region):
            if target not in targets:
                yield f"make {target}", f"{relative}:{number}: make {target} names no target of the root Makefile"


def strip_comments(text):
    return "\n".join(line.split("#", 1)[0] for line in text.splitlines())


def lists_just(text):
    text = strip_comments(text)
    for match in RUNTIME_INPUTS.finditer(text):
        start = text.find("[", match.end())
        if start < 0:
            continue
        depth = 0
        for end in range(start, len(text)):
            depth += {"[": 1, "]": -1}.get(text[end], 0)
            if depth == 0:
                break
        if JUST_INPUT.search(text[start : end + 1]):
            return True
    return False


def judge(dump, root, scanned, allowances, exceptions, targets):
    scope = Scope(dump)
    findings = []
    allowed = {(entry["file"], entry["name"]) for entry in allowances}
    seen = set()
    runtime_roots = ("modules/apps/", "pkgs/by-name/")
    listing = set()
    for top in scanned:
        base = root / top
        files = [base] if base.is_file() else sorted(base.rglob("*"))
        for path in files:
            # The English of a license, such as "make exceptions", reads like a call of make.
            if not path.is_file() or path.name.startswith(("LICENSE", "COPYING")):
                continue
            try:
                text = path.read_text()
            except UnicodeDecodeError:
                continue
            relative = path.relative_to(root).as_posix()
            for name, finding in [
                *references(scope, relative, text, path),
                *make_references(targets, relative, text, path),
            ]:
                if (relative, name) in allowed:
                    seen.add((relative, name))
                else:
                    findings.append(finding)
            if path.suffix == ".nix" and relative.startswith(runtime_roots):
                if lists_just(text):
                    listing.add(relative)
    for file, name in sorted(allowed - seen):
        findings.append(f"allowance {file} {name}: the file no longer names it; remove the entry")
    for relative in sorted(listing - set(exceptions)):
        findings.append(f"{relative}: lists just as a runtime input")
    for relative in sorted(set(exceptions) - listing):
        findings.append(
            f"exception {relative}: no longer lists just as a runtime input; remove the entry"
        )
    return sorted(findings)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--dump", required=True)
    parser.add_argument("--root", required=True)
    parser.add_argument("--scan", nargs="+", required=True)
    parser.add_argument("--allowances", required=True)
    parser.add_argument("--exceptions", required=True)
    parser.add_argument("--make-targets", required=True)
    args = parser.parse_args()
    with open(args.dump) as dump, open(args.allowances) as allowances, open(
        args.exceptions
    ) as exceptions, open(args.make_targets) as targets:
        findings = judge(
            json.load(dump),
            pathlib.Path(args.root),
            args.scan,
            json.load(allowances),
            json.load(exceptions),
            set(targets.read().split()),
        )
    sys.stdout.write("".join(f"{finding}\n" for finding in findings))


if __name__ == "__main__":
    main()
