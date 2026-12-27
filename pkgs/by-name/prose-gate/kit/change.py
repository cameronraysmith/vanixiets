"""Which lines a change adds, and the comments among them.

The change is what git's index holds, one commit against another, the working
tree against a commit, or one change of jj. `uncomment` finds the comments;
comments in Nix strings and in the files it does not know are found here.
"""

import argparse
import ast
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from dataclasses import dataclass, field

# The id git gives to a tree without files.
EMPTY_TREE = "4b825dc642cb6eb9a060e54bf8d69288fbee4904"
HASH_FALLBACK_NAMES = {"justfile", "Justfile", ".justfile"}
HASH_FALLBACK_EXTS = {".just", ".jq", ".nu"}
# Prose or data; Markdown is read as a whole and not for its comments.
SKIP_EXTS = {
    ".md", ".markdown", ".json", ".jsonl", ".lock", ".patch", ".diff", ".txt", ".prom", ".svg",
}

# Every comment is wanted, also the ones uncomment would keep.
UNCOMMENT_CONFIG = """
[global]
remove_todos = true
remove_fixme = true
remove_docs = false
use_default_ignores = false
respect_gitignore = false
traverse_git_repos = false
"""


@dataclass
class Comment:
    path: str
    line: int
    end_line: int
    text: str
    kind: str
    reason: object = None
    added_lines: list = field(default_factory=list)


@dataclass
class Unit:
    """A docstring, a block comment, or a run of adjacent line comments."""

    path: str
    comments: list


@dataclass
class Change:
    comments: list
    sources: dict


class GateError(Exception):
    pass


def git(args, cwd, binary=False):
    r = subprocess.run(["git", "-c", "core.quotePath=false", *args], cwd=cwd, capture_output=True)
    if r.returncode != 0:
        raise GateError(f"git {' '.join(args)}: {r.stderr.decode(errors='replace').strip()}")
    return r.stdout if binary else r.stdout.decode(errors="replace")


def unquote(path):
    if path.startswith('"') and path.endswith('"'):
        raw = path[1:-1].encode("latin-1", "backslashreplace").decode("unicode_escape")
        return raw.encode("latin-1").decode("utf-8", "replace")
    return path


def parse_diff(text):
    """Map path -> {new line number: text} for every added line of a -U0 diff."""
    added, cur, ln, header = {}, None, 0, False
    for line in text.split("\n"):
        if line.startswith("diff --git "):
            header, cur = True, None
        elif header and line.startswith("+++ "):
            target = unquote(line[4:])
            cur = target[2:] if target.startswith("b/") else None
            if cur is not None:
                added.setdefault(cur, {})
        elif line.startswith("@@"):
            header = False
            ln = int(re.match(r"@@ -\S+ \+(\d+)", line).group(1))
        elif not header and line.startswith("+") and cur is not None:
            added[cur][ln] = line[1:]
            ln += 1
    return added


def verify_commit(root, rev):
    r = subprocess.run(["git", "rev-parse", "--verify", "-q", f"{rev}^{{commit}}"], cwd=root, capture_output=True)
    if r.returncode != 0:
        raise GateError(f"{rev} is not a commit in this repository (pass a jj revision with --rev)")


def resolve_rev(root, rev):
    """Return the git commit id of the one jj change `rev` names."""
    if shutil.which("jj") is None:
        raise GateError("--rev needs jj on PATH")
    r = subprocess.run(
        ["jj", "--ignore-working-copy", "log", "-r", rev, "--no-graph", "-T", 'commit_id ++ "\\n"'],
        cwd=root, capture_output=True, text=True,
    )
    if r.returncode != 0:
        raise GateError(f"jj log -r {rev}: {r.stderr.strip()}")
    ids = r.stdout.split()
    if len(ids) != 1:
        raise GateError(f"{rev} must name exactly one change, it names {len(ids)}")
    return ids[0]


def is_jj_checkout(root):
    return os.path.isdir(os.path.join(root, ".jj"))


def index_matches_head(root):
    return subprocess.run(["git", "diff", "--cached", "--quiet", "HEAD", "--"], cwd=root, capture_output=True).returncode == 0


def jj_change_unseen(root):
    """True in a jj checkout whose index matches HEAD, where git's index holds no jj change for --staged to judge."""
    return is_jj_checkout(root) and index_matches_head(root)


def repo_path(root, path):
    """path, relative to the current directory, as a path relative to the repository root."""
    rel = os.path.relpath(os.path.realpath(path), os.path.realpath(root))
    if rel.startswith(".."):
        raise GateError(f"{path} is outside the repository")
    return rel


def collect_change(root, staged, base, head, pathspec):
    """Return the added lines by path and a function reading a path's post-image.

    `base` can be the list of a commit's parents; a line counts as added when it
    is new against each of them. A moved file is new as a whole.
    """
    diff = ["diff", "--no-color", "--no-ext-diff", "-U0", "-w", "--no-renames", "--diff-filter=d", "--src-prefix=a/", "--dst-prefix=b/"]
    if not isinstance(base, list):
        for rev in filter(None, (base, head)):
            verify_commit(root, rev)
    if staged:
        has_head = subprocess.run(["git", "rev-parse", "-q", "--verify", "HEAD"], cwd=root, capture_output=True).returncode == 0
        ref = "HEAD" if has_head else git(["hash-object", "-t", "tree", "/dev/null"], root).strip()
        added = parse_diff(git(diff + ["--cached", ref, "--", *pathspec], root))

        def read(path):
            return git(["show", f":{path}"], root, binary=True)
    elif head:
        added, *others = (
            parse_diff(git(diff + [b, head, "--", *pathspec], root)) for b in (base if isinstance(base, list) else [base])
        )
        for other in others:
            added = {p: {n: t for n, t in lines.items() if n in other.get(p, {})} for p, lines in added.items()}

        def read(path):
            return git(["show", f"{head}:{path}"], root, binary=True)
    else:
        added = parse_diff(git(diff + [base, "--", *pathspec], root))
        for path in git(["ls-files", "--others", "--exclude-standard", "-z", "--", *pathspec], root).split("\0"):
            if path and os.path.isfile(os.path.join(root, path)):
                with open(os.path.join(root, path), "rb") as fh:
                    lines = fh.read().decode("utf-8", "replace").split("\n")
                added[path] = {i: t for i, t in enumerate(lines, 1) if i < len(lines) or t}

        def read(path):
            with open(os.path.join(root, path), "rb") as fh:
                return fh.read()
    return {p: v for p, v in added.items() if v}, read


def bare_environment(home):
    """All that a program gets which reads text a stranger may have written: no variable of the caller's."""
    return {"PATH": os.environ["PATH"], "HOME": home}


def run_scan(tree, config, paths):
    """uncomment's comment records for paths; it leaves out files of a type it does not know."""
    r = subprocess.run(
        ["uncomment", "scan", "--format", "jsonl", "-j", "0", "-c", config, "--", *paths],
        cwd=tree, env=bare_environment(tree), capture_output=True, text=True,
    )
    if r.returncode != 0:
        raise GateError(f"uncomment scan failed ({r.returncode}): {r.stderr.strip()[:400]}")
    return [json.loads(line) for line in r.stdout.splitlines() if line.startswith("{")]


def scan(tree, paths):
    config = os.path.join(os.path.dirname(tree), "uncomment.toml")
    with open(config, "w") as fh:
        fh.write(UNCOMMENT_CONFIG)
    records = []
    for i in range(0, len(paths), 300):
        records += run_scan(tree, config, paths[i:i + 300])
    return records


def nix_strings(src):
    """The lines that begin inside a Nix indented string."""
    inside = set()
    # What is open: its kind, and for code the depth of its braces.
    stack, i, n, line = [["code", 0]], 0, len(src), 1

    while i < n:
        ch, fr = src[i], stack[-1]
        if ch == "\n":
            line += 1
            if fr[0] == "ind":
                inside.add(line)
            i += 1
            continue
        if fr[0] == "code":
            if ch == "#":
                j = src.find("\n", i)
                i = n if j < 0 else j
            elif src.startswith("/*", i):
                j = src.find("*/", i + 2)
                j = n if j < 0 else j + 2
                line += src.count("\n", i, j)
                i = j
            elif src.startswith("''", i):
                stack.append(["ind", 0])
                i += 2
            elif ch == '"':
                stack.append(["dq", 0])
                i += 1
            elif ch == "{":
                fr[1] += 1
                i += 1
            elif ch == "}":
                if fr[1] == 0 and len(stack) > 1:
                    stack.pop()
                else:
                    fr[1] -= 1
                i += 1
            else:
                i += 1
        elif fr[0] == "ind":
            if src.startswith("'''", i) or src.startswith("''$", i):
                i += 3
            elif src.startswith("''\\", i):
                i += 4
            elif src.startswith("''", i):
                stack.pop()
                i += 2
            elif src.startswith("${", i):
                stack.append(["code", 0])
                i += 2
            else:
                i += 1
        else:
            if ch == "\\":
                i += 2
            elif ch == '"':
                stack.pop()
                i += 1
            elif src.startswith("${", i):
                stack.append(["code", 0])
                i += 2
            else:
                i += 1
    return inside


HASH_LINE = re.compile(r"^\s*#(?:\s|$)")


def hash_line_comments(path, src, accept):
    """Full-line `#` comments on the lines accept admits."""
    return [
        Comment(path, i, i, text.strip(), "line")
        for i, text in enumerate(src.split("\n"), 1)
        if accept(i) and HASH_LINE.match(text)
    ]


def python_string_statements(path, src):
    """Bare string statements outside docstring position, which uncomment does not report."""
    try:
        tree = ast.parse(src)
    except SyntaxError:
        return []
    docstrings = set()
    for node in ast.walk(tree):
        if isinstance(node, (ast.Module, ast.ClassDef, ast.FunctionDef, ast.AsyncFunctionDef)) and node.body:
            first = node.body[0]
            if isinstance(first, ast.Expr) and isinstance(first.value, ast.Constant) and isinstance(first.value.value, str):
                docstrings.add(id(first))
    return [
        Comment(path, node.lineno, node.end_lineno, ast.get_source_segment(src, node) or node.value.value, "string-statement")
        for node in ast.walk(tree)
        if isinstance(node, ast.Expr) and isinstance(node.value, ast.Constant) and isinstance(node.value.value, str) and id(node) not in docstrings
    ]


def in_scope(path):
    return os.path.splitext(path)[1] not in SKIP_EXTS


def gather(root, staged, base, head, pathspec):
    added, read = collect_change(root, staged, base, head, pathspec)
    comments, sources, scan_paths = [], {}, []
    tmp = tempfile.mkdtemp(prefix="prose-gate.")
    try:
        tree = os.path.join(tmp, "tree")
        for path in sorted(p for p in added if in_scope(p)):
            try:
                data = read(path)
            except (GateError, OSError) as exc:
                raise GateError(f"{path}: cannot read the post-image: {exc}")
            try:
                src = data.decode("utf-8")
            except UnicodeDecodeError:
                continue
            sources[path] = src
            name = os.path.basename(path)
            if name in HASH_FALLBACK_NAMES or os.path.splitext(name)[1] in HASH_FALLBACK_EXTS:
                comments += hash_line_comments(path, src, lambda i: True)
                continue
            dest = os.path.join(tree, path)
            os.makedirs(os.path.dirname(dest), exist_ok=True)
            with open(dest, "wb") as fh:
                fh.write(data)
            scan_paths.append(path)
            if path.endswith(".nix"):
                inside = nix_strings(src)
                comments += hash_line_comments(path, src, inside.__contains__)
            elif path.endswith(".py"):
                comments += python_string_statements(path, src)
        if scan_paths:
            for r in scan(tree, scan_paths):
                c = Comment(r["path"], r["line"], r["end_line"], r["text"], r["kind"], r.get("reason"))
                if c.kind in ("line", "doc") and c.reason == "documentation" and c.text.startswith("##"):
                    c.kind, c.reason = "line", None
                comments.append(c)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    for c in comments:
        lines = added.get(c.path, {})
        c.added_lines = [n for n in range(c.line, c.end_line + 1) if n in lines]
    return Change([c for c in comments if c.added_lines], sources)


def build_units(comments, sources):
    """Group adjacent standalone line comments into runs; other comments stand alone."""
    units, by_path = [], {}
    for c in comments:
        by_path.setdefault(c.path, []).append(c)
    for path, cs in by_path.items():
        src_lines = sources.get(path, "").split("\n")

        def standalone(c):
            if c.kind != "line" or c.line > len(src_lines):
                return False
            return src_lines[c.line - 1].strip().startswith(c.text.strip()[:2])

        cs.sort(key=lambda c: c.line)
        run = []
        for c in cs:
            if run and standalone(c) and standalone(run[-1]) and c.line == run[-1].end_line + 1:
                run.append(c)
                continue
            if run:
                units.append(Unit(path, run))
            run = [c]
        if run:
            units.append(Unit(path, run))
    return units


def parse_args(prog, description, argv):
    """The arguments of a gate, or the exit status to stop with."""
    ap = argparse.ArgumentParser(prog=prog, description=description, formatter_class=argparse.RawDescriptionHelpFormatter)
    mode = ap.add_mutually_exclusive_group(required=True)
    mode.add_argument("--staged", action="store_true")
    mode.add_argument("--hook", action="store_true")
    mode.add_argument("--base")
    mode.add_argument("--rev")
    mode.add_argument("--commit")
    mode.add_argument("--tree")
    mode.add_argument("--message")
    mode.add_argument("--message-of")
    ap.add_argument("--head")
    ap.add_argument("--file")
    ap.add_argument("--marks")
    ap.add_argument("pathspec", nargs="*")
    try:
        args = ap.parse_args(argv)
    except SystemExit as exc:
        return None, 2 if exc.code else 0
    if args.head and not args.base or args.file and not args.base:
        print(f"{prog}: --head and --file need --base", file=sys.stderr)
        return None, 2
    return args, None


def parents(root, rev):
    """What a commit is compared with: its parents, or the empty tree."""
    verify_commit(root, rev)
    return git(["log", "-1", "--format=%P", rev], root).split() or [EMPTY_TREE]


def select(prog, args, root):
    """The staged, base, head and pathspec arguments of collect_change that args ask for."""
    pathspec = list(args.pathspec)
    if args.file:
        pathspec = [repo_path(root, args.file)]
    base, head = args.base, args.head
    if args.rev:
        head = resolve_rev(root, args.rev)
        base = f"{head}^"
    if args.commit:
        base, head = parents(root, args.commit), args.commit
    if args.tree:
        verify_commit(root, args.tree)
        base, head = [EMPTY_TREE], args.tree
    if args.staged and jj_change_unseen(root):
        raise GateError(f"this jj checkout stages nothing in git's index, so the hook cannot see the change; judge it with `{prog} --rev <change>`")
    staged = args.staged
    if args.hook:
        literal = [":(literal)" + repo_path(root, p) for p in args.pathspec]
        if is_jj_checkout(root) and index_matches_head(root):
            staged, base, pathspec = False, "HEAD", literal
        else:
            staged, pathspec = True, literal
    return staged, base, head, pathspec
