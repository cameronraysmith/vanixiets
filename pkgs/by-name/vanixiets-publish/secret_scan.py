"""Scan added lines and other text with gitleaks, and prove that each was read.

Run as a program, it scans what the git index adds to HEAD: the commit hook.
With --tree <directory> it scans every file there: the flake's gitleaks check.

gitleaks' git mode runs git itself, stops at the first warning git writes, and
then reports no leaks with exit status 0. Here git's output is parsed first and
gitleaks reads plain files, each closed by a planted token it must report.
"""

import argparse
import collections
import json
import os
import re
import subprocess
import sys
import tempfile
import tomllib

CONFIG = ".gitleaks.toml"
IGNORE = ".gitleaksignore"
LEAKS = 10
# gitleaks reads a file in pieces of 100 kB and can miss a secret that lies
# across two, so no file it gets is larger and neighbours overlap.
WINDOW = 90_000
OVERLAP = 10_000
# In pieces, so that no scan of this file reports it.
CANARY_RULE = "github-pat"
CANARY = b"token = " + b"gh" + b"p_" + b"Zq7Xw3Rt9Lk2Mn5Bv8" + b"Cx1Jh4Gf6Ds0Pa3Yu7E"
HUNK = re.compile(rb"@@ -\d+(?:,(\d+))? \+(\d+)(?:,(\d+))? @@")
FAILURE = re.compile(r"(?:^|\s)(?:ERR|FTL|PNC)\s")

# gitleaks skips a file with one of these anywhere in its name, as in
# x.tar.xz.sha256 or x.browser.ts, so the scan writes it without the dot.
ARCHIVE = re.compile(rb"\.(?=7z|br|bz2|gz|lz|mz|rar|s2|sz|tar|xz|zip|zst|zz)", re.I)

# lines holds (line number, bytes).
Text = collections.namedtuple("Text", "where path lines")
Finding = collections.namedtuple("Finding", "where path line rule")


class ScanFailed(Exception):
    """The scan did not finish, so nothing is known about the texts."""


def _run(argv, **options):
    try:
        return subprocess.run(argv, capture_output=True, **options)
    except OSError as error:
        raise ScanFailed(f"{argv[0]} cannot run: {error.strerror}") from error


def git(*args):
    result = _run(["git", *args], stdin=subprocess.DEVNULL)
    if result.returncode != 0:
        raise ScanFailed(f"git {args[0]} exited {result.returncode}: {result.stderr.decode(errors='replace').strip()}")
    return result.stdout


def empty_tree():
    return git("hash-object", "-t", "tree", "--stdin").decode().strip()


def message(where, text):
    """Return text, such as a commit message, as a Text."""
    return Text(where, b"message", list(enumerate(text.encode().split(b"\n"), 1)))


def added_lines(where, *trees):
    """Return a Text for each file with added lines, between two trees or from one tree to the index.

    Files that git takes for binary are included, and a rename adds the whole
    file. A merge commit compared with its first parent adds what it merges.
    """
    command = ["diff-tree"] if len(trees) == 2 else ["diff-index", "--cached"]
    options = ["-r", "-z", "--raw", "-p", "-U0", "--text", "--no-renames", "--no-ext-diff", "--no-textconv", "--no-color"]
    raw, _, patch = git(*command, *options, *trees).partition(b"\0\0")
    fields = raw.split(b"\0") if raw else []
    paths = []
    for meta, path in zip(fields[::2], fields[1::2]):
        # A change of file type is shown as a deletion and an addition.
        paths += [path] * (2 if meta.endswith(b" T") else 1)

    sections = []
    lines = iter(patch.split(b"\n"))
    for line in lines:
        hunk = HUNK.match(line)
        if line.startswith(b"diff --git "):
            sections.append([])
        elif hunk:
            removed, number, added = int(hunk[1] or 1), int(hunk[2]), int(hunk[3] or 1)
            while removed or added:
                line = next(lines, b"")
                if removed and line.startswith(b"-"):
                    removed -= 1
                elif added and line.startswith(b"+"):
                    sections[-1].append((number, line[1:]))
                    number, added = number + 1, added - 1
                elif not line.startswith(b"\\"):
                    raise ScanFailed(f"the diff of {where} is not in the expected form")
    if len(sections) != len(paths):
        raise ScanFailed(f"the diff of {where} shows {len(sections)} files and names {len(paths)}")
    return [Text(where, path, added) for path, added in zip(paths, sections) if added]


def tree_files(root):
    """Return a Text for each file under the directory root; a symbolic link holds its target."""
    texts = []
    try:
        for directory, _, names in os.walk(os.fsencode(root), onerror=_raise):
            for name in names:
                path = os.path.join(directory, name)
                if os.path.islink(path):
                    data = os.readlink(path)
                else:
                    with open(path, "rb") as handle:
                        data = handle.read()
                texts.append(Text(root, os.path.relpath(path, os.fsencode(root)), list(enumerate(data.split(b"\n"), 1))))
    except OSError as error:
        raise ScanFailed(f"cannot read the files of {root}: {error}") from error
    return texts


def _raise(error):
    raise error


def ignored(root):
    """Return the `path:rule:line` entries of root's ignore file; its entries for one commit name none of these."""
    try:
        with open(os.path.join(root, IGNORE)) as handle:
            return {line.strip() for line in handle}
    except FileNotFoundError:
        return set()


def allowed_paths(config, defaults=True):
    """Return the patterns of the paths that a configuration, given as bytes, allows whatever they hold.

    Without `defaults` these are only the ones written in the configuration itself.

    An allowlist that needs a second condition, or is for some rules only,
    allows no path as such. gitleaks may skip such a file all the same, and
    then its planted token is missing.
    """
    try:
        configs = [tomllib.loads(config.decode())]
        if defaults and configs[0].get("extend", {}).get("useDefault"):
            with open(os.environ.get("VANIXIETS_GITLEAKS_DEFAULTS", ""), "rb") as handle:
                configs.append(tomllib.load(handle))
        patterns = []
        for each in configs:
            for allowlist in [each.get("allowlist", {}), *each.get("allowlists", [])]:
                both = allowlist.get("condition", "").upper() in ("AND", "&&")
                if not allowlist.get("targetRules") and not (both and set(allowlist) & {"commits", "regexes", "stopwords"}):
                    patterns += allowlist.get("paths", [])
        return [re.compile(pattern, re.ASCII) for pattern in patterns]
    except (OSError, ValueError, AttributeError, TypeError, re.error) as error:
        raise ScanFailed(f"cannot read the allowed paths from the gitleaks configuration: {error}") from error


def _windows(data):
    """Yield (offset, bytes) pieces of at most WINDOW bytes, cut and overlapping at line ends where lines allow it."""
    start = 0
    while start + WINDOW < len(data):
        cut = data.rfind(b"\n", start + OVERLAP, start + WINDOW) + 1 or start + WINDOW
        yield start, data[start:cut]
        start = data.find(b"\n", cut - OVERLAP, cut) + 1 or cut - OVERLAP
    yield start, data[start:]


def _write(tree, texts):
    """Write each text as <n>/<path> files under tree and return, for each n, its text, line numbers and last content line."""
    written = []
    for text in texts:
        numbers, joined = [], []
        for number, line in text.lines:
            if numbers and number != numbers[-1] + 1:
                numbers.append(number - 1)
                joined.append(b"")
            numbers.append(number)
            joined.append(line)
        data = b"\n".join(joined)
        for offset, piece in _windows(data):
            directory, name = os.path.split(text.path)
            path = os.path.join(os.fsencode(tree), str(len(written)).encode(), directory, ARCHIVE.sub(b"_", name))
            os.makedirs(os.path.dirname(path))
            with open(path, "wb") as handle:
                # The leading newline keeps gitleaks from skipping the file
                # for a first line that looks like a binary format's.
                handle.write(b"\n" + piece + b"\n" * 5 + CANARY + b"\n")
            skipped = data.count(b"\n", 0, offset)
            written.append((text, numbers[skipped:], piece.count(b"\n") + 2))
    return written


def scan(texts, config):
    """Return the findings in texts and the (where, path) gitleaks passed over because the configuration, given as bytes, allows the path.

    Neither names a secret. An allowed path only explains why a planted token
    is missing: whatever gitleaks reports counts. Raises ScanFailed unless
    gitleaks finished and every other text's token came back.
    """
    gitleaks = os.environ.get("VANIXIETS_GITLEAKS")
    if not gitleaks:
        raise ScanFailed("$VANIXIETS_GITLEAKS names no gitleaks: run this from its package")
    patterns = allowed_paths(config)
    with tempfile.TemporaryDirectory(prefix="secret-scan-") as root:
        tree, config_file, report = (os.path.join(root, name) for name in ("tree", "config.toml", "report.json"))
        try:
            os.mkdir(tree)
            with open(config_file, "wb") as handle:
                handle.write(config)
            written = _write(tree, texts)
        except OSError as error:
            raise ScanFailed(f"cannot write the text to scan: {error.strerror}") from error
        result = _run(
            [gitleaks, "dir", "--redact", "--no-banner", "--no-color", "--log-level", "warn", "--exit-code", str(LEAKS),
             "--config", config_file, "--report-format", "json", "--report-path", report, "."],
            cwd=tree, stdin=subprocess.DEVNULL,
        )
        log = result.stderr.decode(errors="replace").strip()
        if result.returncode != LEAKS:
            raise ScanFailed(f"gitleaks exited {result.returncode}, not {LEAKS} for the planted tokens: {log}")
        if FAILURE.search(log):
            raise ScanFailed(f"gitleaks reported an error: {log}")
        try:
            with open(report) as handle:
                reported = [(int(leak["File"].split("/")[0]), leak["StartLine"], leak["RuleID"]) for leak in json.load(handle)]
        except (OSError, ValueError, KeyError, TypeError) as error:
            raise ScanFailed(f"gitleaks left no readable report ({type(error).__name__})") from error

    findings, read = {}, set()
    for index, line, rule in sorted(reported):
        text, numbers, last = written[index]
        if line > last:
            if rule == CANARY_RULE:
                read.add(index)
        else:
            number = numbers[max(line - 2, 0)] if numbers else 1
            findings[Finding(text.where, os.fsdecode(text.path), number, rule)] = None
    # A long text is written as several files, which gitleaks skips all or none.
    partly_read = {id(written[index][0]) for index in read}
    allowed = {}
    for index, (text, _, _) in enumerate(written):
        if index in read:
            continue
        path = os.fsdecode(text.path)
        if id(text) in partly_read or not any(pattern.search(path) for pattern in patterns):
            raise ScanFailed(
                f"gitleaks did not report the token planted in {path} of {text.where}:"
                f" it skipped the file, or {CONFIG} silences the rule {CANARY_RULE}"
            )
        allowed[text.where, path] = None
    return list(findings), list(allowed)


def scan_index():
    head = _run(["git", "rev-parse", "--verify", "--quiet", "HEAD"]).stdout.decode().strip()
    texts = [message("the index", ""), *added_lines("the index", head or empty_tree())]
    config = git("cat-file", "blob", f":{CONFIG}")
    findings, allowed = scan(texts, config)
    # gitleaks passes over lock files, images and others by their names. Unless
    # our own configuration allows them too, their lines are read without a name.
    own = allowed_paths(config, defaults=False)
    kept = [(where, path) for where, path in allowed if any(pattern.search(path) for pattern in own)]
    passed_over = {path for _, path in allowed if ("the index", path) not in kept}
    again = [Text(os.fsdecode(text.path), b"text", text.lines) for text in texts if os.fsdecode(text.path) in passed_over]
    if again:
        found, _ = scan(again, config)
        findings += [finding._replace(path=finding.where) for finding in found]
    return findings, kept


def scan_tree(root):
    try:
        with open(os.path.join(root, CONFIG), "rb") as handle:
            config = handle.read()
    except OSError as error:
        raise ScanFailed(f"cannot read {CONFIG}: {error.strerror}") from error
    findings, allowed = scan([message(root, ""), *tree_files(root)], config)
    entries = ignored(root)
    return [f for f in findings if f"{f.path}:{f.rule}:{f.line}" not in entries], allowed


def main():
    parser = argparse.ArgumentParser(description="Scan staged lines, or a directory, for secrets.")
    parser.add_argument("--tree", metavar="DIRECTORY", help="scan every file of this directory instead of the staged lines")
    args = parser.parse_args()
    try:
        findings, allowed = scan_tree(args.tree) if args.tree else scan_index()
    except ScanFailed as error:
        print(f"SECRET_SCAN_FAILED {error}", file=sys.stderr)
        return 1
    for _, path in allowed:
        print(f"not scanned (path is on the allowlist): {path}")
    for finding in findings:
        print(f"SECRET_FOUND {finding.path}:{finding.line}: {finding.rule}", file=sys.stderr)
    return 1 if findings else 0


if __name__ == "__main__":
    sys.exit(main())
