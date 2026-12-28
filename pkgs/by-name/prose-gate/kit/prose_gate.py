"""Fail a change whose added or edited prose carries a stock phrase.

The gate reads the Markdown and the comments of the files a change touches with
Vale. A finding counts when its sentence, list item or paragraph, whichever the
rule judges, has a line that the change adds or edits; a moved file is all new.
Inline code and code blocks are not read. Files that .gitattributes marks
linguist-generated or linguist-vendored are left out, and those for which it
unsets prose-gate, as in `docs/old/** -prose-gate`.

Modes:
  prose-gate --staged                     the index against HEAD
  prose-gate --hook FILE...               the commit hook: the named files' part of the
                                          index against HEAD; in a jj checkout with
                                          nothing staged, their unrouted edits
  prose-gate --base REV [--head REV]      REV against the working tree, or against --head
  prose-gate --rev JJREV                  the one jj change JJREV names against its parent
  prose-gate --file PATH --base REV       one file of the working tree against REV
  prose-gate --commit REV                 one commit; of a merge the lines that no parent has
  prose-gate --tree REV                   all lines at REV, each finding with the commit it
                                          came with
  prose-gate --message FILE               the hook for commit messages: the message in FILE
                                          of the commit that the index holds
  prose-gate --message-of REV             the message of the commit REV
The list gives the rules for messages in its section for COMMIT_EDITMSG.markdown.
Paths after `--` limit the change to those paths. With `--marks REV` the
exceptions, the settings, the marks of .gitattributes and the place of the project are read at
REV, so that a change cannot bring its own.

A phrase that is the right one in its place is allowed by a line in
.prose-exceptions at the top of the project, with PATH as seen from there:
  PATH | RULE | PHRASE | REASON
A project that needs another setting of a rule than the common list has it in
.prose-rules beside that file, on a line each:
  RULE | error, warning, NO or max NUMBER | REASON
The top of the project is the top of the repository, or, where
PROSE_GATE_PROJECT_HAS is set, the directory above the file that holds the path
it names. Files of the repository outside the project are not judged.

Findings print to standard output as `path:line: RULE: message`. The project's
list gives each rule as `error`, which stops the change, as `warning`, whose
findings are marked `(only shown)`, or as `NO`.
Exit status: 0 nothing that stops the change, 1 findings that do, 2 could not complete.
"""

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from dataclasses import dataclass

import change as cg

PROG = "prose-gate"
EXCEPTIONS = ".prose-exceptions"
SETTINGS = ".prose-rules"
MARKDOWN = {".md", ".mdx"}
LEFT_OUT = ("linguist-generated", "linguist-vendored")
SWITCHED = "prose-gate"
RULE_LINE = re.compile(r"^([\w-]+)\.(\w+) = (error|warning|NO)$", re.M)
COMMENT_MARK = re.compile(r"^\s*(#+!?|//[/!]?|--|/\*\*?|\*/|\*|;+|%+|\"\"\"|''')?")
COMMENT_END = re.compile(r"\s*(?:\*/|\"\"\"|''')\s*$")
INLINE_CODE = re.compile(r"(`+)(?!`).+?(?<!`)\1(?!`)")
SWITCH = re.compile(r"\bvale\s+(?:off|on|style\b.*?|\S+\s*=\s*\w+)\s*(?:-->|\*/|[)\"'])")
SWITCHED_OFF = "SwitchedOff"
ITEM = re.compile(r"^\s*(?:[-*+]|\d+[.)])\s")
ROW = re.compile(r"\s*\|")
# A system limits how long a command may be: macOS to 1 MiB, Linux to about 2.
COMMAND_LENGTH = 500_000
SENTENCE_END = re.compile(r"[.!?][\"'`)*_]*\s*$")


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
        if level != "NO":
            names.add(f"{style}.{name}")
    if not names:
        raise cg.GateError(f"{config}: it switches no rule on")
    return names


def settings(config, text, tmp):
    """The configuration with the project's own settings, written into tmp."""
    with open(config) as fh:
        listed = fh.read()
    styles = re.search(r"^StylesPath = (.+)$", listed, re.M).group(1)
    own = os.path.join(tmp, "styles")
    shutil.copytree(styles, own, copy_function=shutil.copyfile)
    subprocess.run(["chmod", "-R", "u+w", own], check=True)
    listed = listed.replace(f"StylesPath = {styles}", f"StylesPath = {own}")
    for number, line in enumerate(text.splitlines(), 1):
        if not line.strip() or line.startswith("#"):
            continue
        fields = [f.strip() for f in line.split(" | ")]
        level = re.fullmatch(r"error|warning|NO|max (\d+)", fields[1]) if len(fields) == 3 else None
        if level is None or not all(fields):
            raise cg.GateError(f"{SETTINGS}:{number}: expected `RULE | error, warning, NO or max NUMBER | REASON`")
        entry = re.compile(rf"^{re.escape(fields[0])} = \w+$", re.M)
        if not entry.search(listed):
            raise cg.GateError(f"{SETTINGS}:{number}: no rule {fields[0]} in the list")
        if level[1] is None:
            listed = entry.sub(f"{fields[0]} = {fields[1]}", listed)
            continue
        file = os.path.join(own, *fields[0].split(".")) + ".yml"
        with open(file) as fh:
            rule, count = re.subn(r"^max: \d+$", f"max: {level[1]}", fh.read(), flags=re.M)
        if count != 1:
            raise cg.GateError(f"{SETTINGS}:{number}: {fields[0]} has no limit")
        with open(file, "w") as fh:
            fh.write(rule)
    path = os.path.join(tmp, "vale.ini")
    with open(path, "w") as fh:
        fh.write(listed)
    return path


def optional(read, path):
    try:
        return read(path).decode()
    except (cg.GateError, FileNotFoundError):
        return ""


def normal(phrase):
    return " ".join(phrase.lower().split())


def project_of(root, head, path, holds):
    """The directory of the project path lies in, from root and with a slash at its end, or None."""
    if not holds:
        return ""

    def is_top(directory):
        found = os.path.join(directory, holds)
        if head:
            return subprocess.run(["git", "cat-file", "-e", f"{head}:{found}"], cwd=root, capture_output=True).returncode == 0
        return os.path.exists(os.path.join(root, found))

    directory = os.path.dirname(path)
    while not is_top(directory):
        if not directory:
            return None
        directory = os.path.dirname(directory)
    return directory and directory + "/"


def exceptions(read, names, project):
    """The (path, rule, phrase) triples the project's .prose-exceptions allows."""
    text = optional(read, project + EXCEPTIONS)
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
        allowed.add((project + path, rule, normal(phrase)))
    return allowed


def left_out(root, head, paths):
    """The paths .gitattributes leaves out, with the reason, read at head when the change has one."""
    if not paths:
        return {}
    source = [f"--source={head}"] if head else []
    r = subprocess.run(
        ["git", "check-attr", *source, "-z", "--stdin", SWITCHED, *LEFT_OUT],
        cwd=root, input="\0".join(paths).encode() + b"\0", capture_output=True,
    )
    if r.returncode != 0:
        raise cg.GateError(f"git check-attr: {r.stderr.decode(errors='replace').strip()}")
    fields = r.stdout.decode().split("\0")
    out = {}
    for path, attribute, value in zip(fields[0::3], fields[1::3], fields[2::3]):
        if attribute in LEFT_OUT and value in ("set", "true"):
            out[path] = "generated or vendored"
        elif attribute == SWITCHED and value == "unset":
            out.setdefault(path, "switched off for its path")
    return out


def without_description(lines):
    """The lines, those of `description` in the frontmatter emptied: a skill is opened or not by its exact words."""
    if lines[0] != "---" or "---" not in lines[1:]:
        return lines
    end = lines.index("---", 1)
    kept, inside = [], False
    for line in lines[:end]:
        if line.strip() and not line.startswith((" ", "\t")):
            inside = line.startswith("description:")
        kept.append("" if inside else line)
    return kept + lines[end:]


def markdown_documents(added, read):
    for path in added:
        suffix = os.path.splitext(path)[1]
        if suffix not in MARKDOWN:
            continue
        lines = without_description(read(path).decode("utf-8", "replace").split("\n"))
        yield Document(path, suffix, lines, list(range(1, len(lines) + 1)))


def plain(lines):
    """A comment's lines without its marks; what they are indented by beyond the first stays."""
    marked = [COMMENT_MARK.match(line) for line in lines]
    bare = [line for line, m in list(zip(lines, marked))[1:] if not m[1] and line.strip()]
    margin = min((len(line) - len(line.lstrip()) for line in bare), default=0)
    return [
        COMMENT_END.sub("", line[m.end():].removeprefix(" ") if m[1] else line.lstrip() if i == 0 else line[margin:])
        for i, (line, m) in enumerate(zip(lines, marked))
    ]


def comment_documents(change):
    for unit in cg.build_units(change.comments, change.sources):
        if unit.comments[0].reason == "shebang":
            continue
        # The empty first line keeps a comment that opens with `---` from being read as frontmatter.
        lines, numbers = [""], [None]
        for comment in unit.comments:
            for offset, line in enumerate(plain(comment.text.split("\n"))):
                lines.append(line)
                numbers.append(comment.line + offset)
        in_block = False
        for i, line in enumerate(lines):
            indented = line.startswith("    ")
            if indented and not in_block:
                above = next((x for x in reversed(lines[:i]) if x.strip()), "")
                in_block = not above.startswith(" ") and not ITEM.match(above)
            elif line.strip() and not indented:
                in_block = False
            if in_block:
                lines[i] = ""
        yield Document(unit.path, ".md", lines, numbers)


def describe(alert):
    """Vale's message, and the words it means where the message does not have them."""
    words = " ".join(alert["Match"].split())
    return alert["Message"] if not words or words in alert["Message"] else f"{alert['Message']} ({words[:60]})"


def in_commands(names):
    """The names in parts that each fit into one command."""
    part, length = [], 0
    for name in names:
        size = len(os.fsencode(name)) + 1
        if part and length + size > COMMAND_LENGTH:
            yield part
            part, length = [], 0
        part.append(name)
        length += size
    if part:
        yield part


def run_vale(config, documents):
    """Vale's findings, per document, as (rule, line, match, message, whether it stops the change)."""
    with tempfile.TemporaryDirectory(prefix="prose-gate.") as tmp:
        # The sections of vale.ini select by path; a comment is read as Markdown.
        names = [f"{i}/{d.path}" + ("" if d.path.endswith(d.suffix) else d.suffix) for i, d in enumerate(documents)]
        for name, document in zip(names, documents):
            os.makedirs(os.path.dirname(os.path.join(tmp, name)), exist_ok=True)
            with open(os.path.join(tmp, name), "w") as fh:
                # Vale obeys its switches only in lower case.
                fh.write(re.sub(r"\bvale\b", "VALE", "\n".join(document.lines)))
        found = {}
        for part in in_commands(names):
            r = subprocess.run(
                ["vale", "--no-global", "--config", config, "--output", "JSON", *part],
                cwd=tmp, capture_output=True, text=True,
                env=cg.bare_environment(tmp),
            )
            if r.returncode not in (0, 1):
                detail = r.stderr.strip()
                for name, document in reversed(list(zip(names, documents))):
                    detail = detail.replace(f'"{name}"', f'"{document.path}"')
                raise cg.GateError(f"vale: {detail}")
            found |= json.loads(r.stdout)
    return [
        [(a["Check"], a["Line"], a["Match"], describe(a), a["Severity"] == "error") for a in found.get(name, [])]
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


def scopes(config):
    """What a rule judges as a whole, for those that judge more than a sentence."""
    with open(config) as fh:
        styles = re.search(r"^StylesPath = (.+)$", fh.read(), re.M).group(1)
    wide = {}
    for style in os.listdir(styles):
        for name in os.listdir(os.path.join(styles, style)):
            with open(os.path.join(styles, style, name)) as fh:
                m = re.search(r"^scope: (list|paragraph)$", fh.read(), re.M)
            if m:
                wide[f"{style}.{name.removesuffix('.yml')}"] = m[1]
    return wide


def whole(lines, on, scope):
    """The indexes of the paragraph, the list item, the table row or the sentence that the lines `on` belong to."""
    first, last = on[0], on[-1]
    if not lines[first].strip() or ROW.match(lines[first]):
        return on

    def opens(i):
        return not lines[i].strip() or ROW.match(lines[i]) or scope != "paragraph" and ITEM.match(lines[i])

    while first > 0 and lines[first - 1].strip() and not (scope != "paragraph" and ITEM.match(lines[first])):
        first -= 1
    while last + 1 < len(lines) and not opens(last + 1):
        last += 1
    if scope:
        return range(first, last + 1)
    # A sentence ends where a line does: one that begins or ends within a line
    # shares that line with its neighbour, which then counts as well.
    start = next((i for i in range(on[0], first, -1) if SENTENCE_END.search(lines[i - 1])), first)
    end = next((i for i in range(on[-1], last + 1) if SENTENCE_END.search(lines[i])), last)
    return range(start, end + 1)


def judge(document, found, added, allowed, wide):
    findings = []
    for rule, line, match, message, stops in found:
        on = span(document.lines, line, match)
        changed = [n for i in [*on, *whole(document.lines, on, wide.get(rule))] if (n := document.numbers[i]) in added]
        if changed and (document.path, rule, normal(match)) not in allowed:
            findings.append((document.path, changed[0], rule, message, stops))
    for number, line in zip(document.numbers, document.lines):
        if number in added and SWITCH.search(INLINE_CODE.sub("", line)):
            findings.append((document.path, number, SWITCHED_OFF, f"a comment that switches Vale off; write the exception into {EXCEPTIONS}", True))
    return findings


def run_gate(config, root, selection, holds, marks):
    names = rules(config)
    added, read = cg.collect_change(root, *selection)
    marks = marks or selection[2]
    projects = {p: project_of(root, marks, p, holds) for p in added}
    skipped = left_out(root, marks, [p for p in added if projects[p] is not None])
    skipped |= {p: "outside the project" for p in added if projects[p] is None}
    documents = list(markdown_documents([p for p in added if p not in skipped], read))
    documents += [d for d in comment_documents(cg.gather(root, *selection)) if d.path not in skipped]
    if not documents:
        return [], documents, skipped

    def read_mark(path):
        return cg.git(["show", f"{marks}:{path}"], root, binary=True) if marks else read(path)

    wide = scopes(config)
    findings = []
    for project in {projects[d.path] for d in documents}:
        mine = [d for d in documents if projects[d.path] == project]
        allowed = exceptions(read_mark, names, project)
        for document, found in zip(mine, with_settings(config, optional(read_mark, project + SETTINGS), mine)):
            findings += judge(document, found, added[document.path], allowed, wide)
    return sorted(set(findings)), documents, skipped


def with_settings(config, text, documents):
    """run_vale by the common list, changed as the project's settings say."""
    if not text.strip():
        return run_vale(config, documents)
    with tempfile.TemporaryDirectory(prefix="prose-gate.") as tmp:
        return run_vale(settings(config, text, tmp), documents)


def judge_message(config, own, text):
    lines = text.split("\n")
    document = Document("COMMIT_EDITMSG", ".markdown", lines, list(range(1, len(lines) + 1)))
    rules(config)
    return sorted(set(judge(document, with_settings(config, own, [document])[0], set(document.numbers), set(), {}))), [document], {}


def gate(config, root, args):
    holds = os.environ.get("PROSE_GATE_PROJECT_HAS")

    def own(project):
        def read(path):
            if args.marks:
                return cg.git(["show", f"{args.marks}:{path}"], root, binary=True)
            with open(os.path.join(root, path), "rb") as fh:
                return fh.read()
        return optional(read, project + SETTINGS)

    if args.message_of:
        inside = cg.repo_path(root, args.pathspec[0]) + "/x" if args.pathspec else ""
        return judge_message(config, own(project_of(root, args.marks, inside, holds) or ""), cg.git(["log", "-1", "--format=%B", args.message_of, "--"], root))
    if args.message:
        staged = cg.git(["diff", "--cached", "--name-only", "-z"], root).split("\0")
        touched = {project_of(root, None, p, holds) for p in staged if p} - {None}
        if holds and not touched:
            return [], [], {}
        with open(args.message) as fh:
            # Below the scissors stands the diff, and git drops the lines with `#`.
            text = fh.read().split("\n# ------------------------ >8")[0]
        return judge_message(config, own(min(touched, default="")), re.sub(r"^#.*$", "", text, flags=re.M))
    findings, documents, skipped = run_gate(config, root, cg.select(PROG, args, root), holds, args.marks)
    if args.tree:
        came = came_with(root, args.tree, {(p, n) for p, n, *_ in findings})
        findings = [(p, n, rule, f"{message} [{came[p, n]}]", stops) for p, n, rule, message, stops in findings]
    return findings, documents, skipped


def came_with(root, rev, places):
    """For each (path, line) the commit that brought the line, and its subject."""
    lines = {}
    for path, line in places:
        lines.setdefault(path, set()).add(line)
    commits = {}
    for path, numbers in lines.items():
        blamed = cg.git(["blame", "-l", "-s", rev, "--", path], root).split("\n")
        commits |= {(path, n): blamed[n - 1].split()[0].lstrip("^") for n in numbers}
    subjects = {c: cg.git(["log", "-1", "--format=%h %s", c], root).strip() for c in set(commits.values())}
    return {place: subjects[c] for place, c in commits.items()}


def main(argv):
    args, status = cg.parse_args(PROG, __doc__, argv)
    if args is None:
        return status
    try:
        if args.hook and not args.pathspec:
            raise cg.GateError("--hook names no file")
        root = cg.git(["rev-parse", "--show-toplevel"], os.getcwd()).strip()
        findings, documents, skipped = gate(os.environ["PROSE_GATE_CONFIG"], root, args)
    except (cg.GateError, OSError) as exc:
        print(f"{PROG}: could not complete: {exc}", file=sys.stderr)
        return 2
    for path, line, rule, message, stops in findings:
        print(f"{path}:{line}: {rule}: {message}" + ("" if stops else " (only shown)"))
    stopping = sum(f[-1] for f in findings)
    if skipped:
        print(f"{PROG}: not judged: " + ", ".join(f"{p} ({why})" for p, why in sorted(skipped.items())), file=sys.stderr)
    print(f"{PROG}: {len(documents)} text(s) read, {len(findings)} finding(s), {stopping} of them stop the change", file=sys.stderr)
    return 1 if stopping else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
