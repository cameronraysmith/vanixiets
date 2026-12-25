"""Fail a change whose added or edited prose carries a stock phrase.

The gate reads the Markdown and the comments of the files a change touches with
Vale and reports the findings that stand on a line the change adds or edits.
Inline code and code blocks are not read. Files that .gitattributes marks
linguist-generated or linguist-vendored are left out.

Modes:
  prose-gate --staged                     the index against HEAD
  prose-gate --hook FILE...               the commit hook: the named files' part of the
                                          index against HEAD; in a jj checkout with
                                          nothing staged, their unrouted edits
  prose-gate --base REV [--head REV]      REV against the working tree, or against --head
  prose-gate --rev JJREV                  the one jj change JJREV names against its parent
  prose-gate --file PATH --base REV       one file of the working tree against REV
Paths after `--` limit the change to those paths.

A phrase that is the right one in its place is allowed by a line in
.prose-exceptions at the root of the repository:
  PATH | RULE | PHRASE | REASON

Findings print to standard output as `path:line: RULE: message`.
Exit status: 0 no finding, 1 findings, 2 could not complete.
"""

import json
import os
import re
import subprocess
import sys
import tempfile
from dataclasses import dataclass

import comment_gate as cg

PROG = "prose-gate"
EXCEPTIONS = ".prose-exceptions"
MARKDOWN = {".md", ".mdx"}
LEFT_OUT = ("linguist-generated", "linguist-vendored")
RULE_LINE = re.compile(r"^(\w+)\.(\w+) = (error|NO)$", re.M)
COMMENT_MARK = re.compile(r"^\s*(?:#+!?|//[/!]?|--|/\*\*?|\*/|\*|;+|%+|\"\"\"|''')?\s*")
COMMENT_END = re.compile(r"\s*(?:\*/|\"\"\"|''')\s*$")
INLINE_CODE = re.compile(r"(`+)(?!`).+?(?<!`)\1(?!`)")
SWITCH = re.compile(r"\bvale\s+(?:off|on|style\b.*?|\S+\s*=\s*\w+)\s*(?:-->|\*/|[)\"'])")
SWITCHED_OFF = "SwitchedOff"


@dataclass
class Document:
    """Text handed to Vale; line i of it is line `numbers[i]` of `path`, or None where the gate put it."""

    path: str
    suffix: str
    lines: list
    numbers: list


def rules(config):
    """The names of the rules vale.ini switches on; every rule it lists must have its file."""
    with open(config) as fh:
        text = fh.read()
    styles = re.search(r"^StylesPath = (.+)$", text, re.M).group(1)
    names = set()
    for style, name, level in RULE_LINE.findall(text):
        if not os.path.isfile(os.path.join(styles, style, name + ".yml")):
            raise cg.GateError(f"{config}: no rule {style}.{name} in {styles}")
        if level == "error":
            names.add(name)
    if not names:
        raise cg.GateError(f"{config}: it switches no rule on")
    return names


def normal(phrase):
    return " ".join(phrase.lower().split())


def exceptions(read, names):
    """The (path, rule, phrase) triples .prose-exceptions allows."""
    try:
        text = read(EXCEPTIONS).decode()
    except (cg.GateError, FileNotFoundError):
        return set()
    allowed = set()
    for number, line in enumerate(text.splitlines(), 1):
        if not line.strip() or line.startswith("#"):
            continue
        fields = [f.strip() for f in line.split(" | ")]
        if len(fields) != 4 or not all(fields):
            raise cg.GateError(f"{EXCEPTIONS}:{number}: expected `PATH | RULE | PHRASE | REASON`")
        path, rule, phrase, _ = fields
        if rule not in names:
            raise cg.GateError(f"{EXCEPTIONS}:{number}: no rule {rule}; the rules are {', '.join(sorted(names))}")
        allowed.add((path, rule, normal(phrase)))
    return allowed


def left_out(root, head, paths):
    """The paths .gitattributes marks as generated or vendored, read at head when the change has one."""
    if not paths:
        return set()
    source = [f"--source={head}"] if head else []
    r = subprocess.run(
        ["git", "check-attr", *source, "-z", "--stdin", *LEFT_OUT],
        cwd=root, input="\0".join(paths).encode() + b"\0", capture_output=True,
    )
    if r.returncode != 0:
        raise cg.GateError(f"git check-attr: {r.stderr.decode(errors='replace').strip()}")
    fields = r.stdout.decode().split("\0")
    return {fields[i] for i in range(0, len(fields) - 2, 3) if fields[i + 2] in ("set", "true")}


def markdown_documents(added, read):
    for path in added:
        suffix = os.path.splitext(path)[1]
        if suffix not in MARKDOWN:
            continue
        lines = read(path).decode("utf-8", "replace").split("\n")
        yield Document(path, suffix, lines, list(range(1, len(lines) + 1)))


def comment_documents(change):
    for unit in cg.build_units(change.comments, change.sources):
        if unit.comments[0].reason == "shebang":
            continue
        # The empty first line keeps a comment that opens with `---` from being read as frontmatter.
        lines, numbers = [""], [None]
        for comment in unit.comments:
            for offset, line in enumerate(comment.text.split("\n")):
                lines.append(COMMENT_END.sub("", COMMENT_MARK.sub("", line, count=1)))
                numbers.append(comment.line + offset)
        yield Document(unit.path, ".md", lines, numbers)


def run_vale(config, documents):
    """Vale's findings, per document, as (rule, line, match, message)."""
    with tempfile.TemporaryDirectory(prefix="prose-gate.") as tmp:
        # The sections of vale.ini select by path; a comment is read as Markdown.
        names = [f"{i}/{d.path}" + ("" if d.path.endswith(d.suffix) else d.suffix) for i, d in enumerate(documents)]
        for name, document in zip(names, documents):
            os.makedirs(os.path.dirname(os.path.join(tmp, name)), exist_ok=True)
            with open(os.path.join(tmp, name), "w") as fh:
                # Vale obeys its switches only in lower case.
                fh.write(re.sub(r"\bvale\b", "VALE", "\n".join(document.lines)))
        r = subprocess.run(
            ["vale", "--no-global", "--config", config, "--output", "JSON", *names],
            cwd=tmp, capture_output=True, text=True,
            env={k: v for k, v in os.environ.items() if not k.startswith("VALE_")} | {"HOME": tmp},
        )
    if r.returncode not in (0, 1):
        detail = r.stderr.strip()
        for name, document in reversed(list(zip(names, documents))):
            detail = detail.replace(f'"{name}"', f'"{document.path}"')
        raise cg.GateError(f"vale: {detail}")
    found = json.loads(r.stdout)
    return [
        [(a["Check"].split(".")[1], a["Line"], a["Match"], a["Message"]) for a in found.get(name, [])]
        for name in names
    ]


def span(lines, line, match):
    """The indexes of the lines a match stands on.

    Vale places a match in folded frontmatter on the first line of the folded
    text, so the match is looked for from the line Vale names to the end of its
    paragraph.
    """
    end = line
    while end < len(lines) and lines[end].strip():
        end += 1
    text = "\n".join(lines[line - 1:end])
    m = re.search(r"\s+".join(map(re.escape, match.split())), text)
    if m is None:
        return range(line - 1, line)
    return range(line - 1 + text.count("\n", 0, m.start()), line + text.count("\n", 0, m.end()))


def judge(document, found, added, allowed):
    findings = []
    for rule, line, match, message in found:
        on = [document.numbers[i] for i in span(document.lines, line, match)]
        changed = [n for n in on if n in added]
        if changed and (document.path, rule, normal(match)) not in allowed:
            findings.append((document.path, changed[0], rule, message))
    for number, line in zip(document.numbers, document.lines):
        if number in added and SWITCH.search(INLINE_CODE.sub("", line)):
            findings.append((document.path, number, SWITCHED_OFF, f"a comment that switches Vale off; write the exception into {EXCEPTIONS}"))
    return findings


def run_gate(config, root, selection):
    names = rules(config)
    added, read = cg.collect_change(root, *selection)
    skipped = left_out(root, selection[2], list(added))
    documents = list(markdown_documents([p for p in added if p not in skipped], read))
    documents += [d for d in comment_documents(cg.gather(root, *selection)) if d.path not in skipped]
    if not documents:
        return [], documents, skipped
    allowed = exceptions(read, names)
    findings = [
        finding
        for document, found in zip(documents, run_vale(config, documents))
        for finding in judge(document, found, added[document.path], allowed)
    ]
    return sorted(set(findings)), documents, skipped


def main(argv):
    args, status = cg.parse_args(PROG, __doc__, argv)
    if args is None:
        return status
    try:
        if args.hook and not args.pathspec:
            raise cg.GateError("--hook names no file")
        root = cg.git(["rev-parse", "--show-toplevel"], os.getcwd()).strip()
        findings, documents, skipped = run_gate(os.environ["PROSE_GATE_CONFIG"], root, cg.select(PROG, args, root))
    except (cg.GateError, OSError) as exc:
        print(f"{PROG}: could not complete: {exc}", file=sys.stderr)
        return 2
    for path, line, rule, message in findings:
        print(f"{path}:{line}: {rule}: {message}")
    if skipped:
        print(f"{PROG}: not judged: " + ", ".join(f"{p} (generated or vendored)" for p in sorted(skipped)), file=sys.stderr)
    print(f"{PROG}: {len(documents)} text(s) read, {len(findings)} finding(s)", file=sys.stderr)
    return 1 if findings else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
