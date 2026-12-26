"""Find the PDF of a reference in a library whose files are named
'<authors> <year> - <title>.pdf', the naming Paperpile gives the files it
syncs. The finder never chooses among several matching files: it reports
each with its page count and whether its first page carries an arXiv
identifier, and the caller chooses."""

import argparse
import glob
import os
import re
import subprocess
import sys
import unicodedata

EXIT_FOUND = 0
EXIT_NONE = 1
EXIT_CANDIDATES = 2
EXIT_ROOT = 3
EXIT_USAGE = 64

ROOT_ENV = "FIND_REFERENCE_PDF_ROOT"
DRIVE_GLOB = "~/Library/CloudStorage/GoogleDrive-*/My Drive/Paperpile/All Papers"
MATCH_MIN_WORDS = 4
WEAK_SHARE = 0.6
WEAK_LIMIT = 20

YEAR = re.compile(r"(?:^|\s)(\d{4})[a-z]?$")
DUPLICATE = re.compile(r" \(\d+\)$")
SUPPLEMENT = "-supplement"
ARXIV = re.compile(r"arXiv:\s*(\d{4}\.\d{4,5}|[a-z-]+(\.[a-z]{2})?/\d{7})", re.IGNORECASE)
PAGES = re.compile(r"^Pages:\s+(\d+)\s*$", re.MULTILINE)

HELP = f"""\
Print the PDF of one reference in a library of files named
'<authors> <year> - <title>.pdf'.

The library root is the first of: --root; ${ROOT_ENV}; the first line of
$XDG_CONFIG_HOME/find-reference-pdf/root (default ~/.config/...); the one
directory matching {DRIVE_GLOB}, used only when exactly one matches.

Output, one tab-separated record per line on stdout:
  main        pages provenance year path   exit 0, the one exact match
  candidate   pages provenance year path   exit 2, one line per possible match
  supplement  main-path path               a '-supplement' file of a match ('-' when it has none)
  weak        share year path             exit 1, a near miss with its title-word share
provenance is arxiv, other or unreadable; year is the file's year or noyear.

An exact match has the surname, no year other than --year, and either the
same title or one title that begins with the whole of the other. Only when
there is none are these candidates, the files of another year last:
  - a title that matches so, filed under any other year;
  - a title that shares every word of the shorter title, in any order and
    filed under any year.
Titles that are not the same need at least {MATCH_MIN_WORDS} words in the shorter one to match
in any of these ways. A weak file is at most one year from --year.

Exit status: 0 one exact match; 1 no match; 2 several exact matches, or one
or more candidates that are not exact; 3 no usable library root or the
search failed; 64 usage error.
"""


class Parser(argparse.ArgumentParser):
    def error(self, message):
        self.print_usage(sys.stderr)
        print(f"find-reference-pdf: {message}", file=sys.stderr)
        sys.exit(EXIT_USAGE)


def fail(code, message):
    print(f"find-reference-pdf: {message}", file=sys.stderr)
    sys.exit(code)


def tokens(text):
    decomposed = unicodedata.normalize("NFKD", text)
    bare = "".join(c for c in decomposed if not unicodedata.combining(c))
    return re.findall(r"[^\W_]+", bare.casefold())


def config_path():
    base = os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config")
    return os.path.join(base, "find-reference-pdf", "root")


def ways():
    return f"pass --root, set {ROOT_ENV}, or write the absolute path to {config_path()}"


def configured_root(given):
    if given:
        return "--root", given
    if os.environ.get(ROOT_ENV):
        return ROOT_ENV, os.environ[ROOT_ENV]
    path = config_path()
    if os.path.isfile(path):
        with open(path, encoding="utf-8") as f:
            first = f.readline().strip()
        if first:
            return path, first
    return None, None


def locate_root(given):
    source, value = configured_root(given)
    if source is not None:
        if not os.path.isabs(value) or not os.path.isdir(value):
            fail(EXIT_ROOT, f"the library root from {source} is not an absolute path to a directory")
        return source, value
    matches = [m for m in glob.glob(os.path.expanduser(DRIVE_GLOB)) if os.path.isdir(m)]
    if len(matches) == 1:
        return DRIVE_GLOB, matches[0]
    if not matches:
        fail(EXIT_ROOT, f"no library root: {ways()}; no directory matches {DRIVE_GLOB}")
    fail(EXIT_ROOT, f"no library root: more than one directory matches {DRIVE_GLOB}, one per Google Drive account; {ways()}")


def resolve_root(given):
    source, root = locate_root(given)
    if not os.access(root, os.R_OK | os.X_OK):
        fail(EXIT_ROOT, f"the library root from {source} is not readable")
    return root


def list_pdfs(root):
    run = subprocess.run(
        ["fd", "--show-errors", "--absolute-path", "--type", "f", "--no-ignore", "--follow", "--ignore-case", "--print0", r"\.pdf$", root],
        capture_output=True,
    )
    paths = sorted(os.fsdecode(p) for p in run.stdout.split(b"\0") if p)
    errors = os.fsdecode(run.stderr).strip()
    if run.returncode != 0 and not paths:
        fail(EXIT_ROOT, f"searching the library root failed: {errors}")
    for line in errors.splitlines():
        print(f"find-reference-pdf: warning: {line}", file=sys.stderr)
    return paths


def parse(path):
    stem = os.path.basename(path)[: -len(".pdf")]
    authors, separator, title = stem.partition(" - ")
    if not separator:
        return None
    title = DUPLICATE.sub("", title)
    supplement = title[-len(SUPPLEMENT):].casefold() == SUPPLEMENT
    if supplement:
        title = title[: -len(SUPPLEMENT)]
    year = YEAR.search(authors)
    if year:
        authors = authors[: year.start()]
    return {
        "path": path,
        "authors": tokens(authors),
        "year": year.group(1) if year else None,
        "title": tokens(title),
        "supplement": supplement,
    }


def compare(given, found):
    short, long = sorted((given, found), key=len)
    if not short:
        return None, 0.0
    if given == found or (long[: len(short)] == short and len(short) >= MATCH_MIN_WORDS):
        return "strong", 1.0
    words = set(short)
    shared = words & set(long)
    share = len(shared) / len(words)
    if shared == words and len(words) >= MATCH_MIN_WORDS:
        return "full", share
    return ("weak" if share >= WEAK_SHARE else None), share


def years_apart(given, filed):
    return abs(int(given) - int(filed)) if given and filed else 0


def pages(path):
    run = subprocess.run(["pdfinfo", path], capture_output=True)
    found = PAGES.search(os.fsdecode(run.stdout)) if run.returncode == 0 else None
    return found.group(1) if found else "?"


def provenance(path):
    run = subprocess.run(["pdftotext", "-l", "1", "-q", path, "-"], capture_output=True)
    if run.returncode != 0:
        return "unreadable"
    return "arxiv" if ARXIV.search(run.stdout.decode("utf-8", "replace")) else "other"


def record(*fields):
    print("\t".join(fields))


def main():
    parser = Parser(prog="find-reference-pdf", description=HELP, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--root", help="the library root, overriding every other source")
    parser.add_argument("--author", required=True, help="the first author's surname as the citation gives it")
    parser.add_argument("--year", help="the publication year; files without a year still match, files of another year are at most candidates")
    parser.add_argument("--title", required=True, help="the title as the citation gives it")
    args = parser.parse_args()
    surname, title = tokens(args.author), tokens(args.title)
    if not surname or not title:
        parser.error("--author and --title need at least one letter or digit")
    if args.year is not None and not re.fullmatch(r"\d{4}", args.year):
        parser.error("--year takes four digits")

    root = resolve_root(args.root)
    sys.stdout.reconfigure(errors="surrogateescape")
    exact, exact_supplements, possible, possible_supplements, weak = [], [], [], [], []
    for path in list_pdfs(root):
        entry = parse(path)
        if entry is None or entry["authors"][: len(surname)] != surname:
            continue
        apart = years_apart(args.year, entry["year"])
        strength, share = compare(title, entry["title"])
        if strength == "strong" and apart == 0:
            (exact_supplements if entry["supplement"] else exact).append(entry)
        elif strength in ("strong", "full"):
            (possible_supplements if entry["supplement"] else possible).append((apart, entry))
        elif strength == "weak" and apart <= 1 and not entry["supplement"]:
            weak.append((apart, share, entry))

    def key(entry):
        return entry["authors"], entry["year"], entry["title"]

    if exact:
        matches, supplements = exact, exact_supplements
    else:
        matches, near = ([entry for _, entry in sorted(group, key=lambda p: p[0])] for group in (possible, possible_supplements))
        supplements = exact_supplements + near

    if not matches:
        wanted = " ".join(filter(None, [args.author, args.year]))
        print(f"find-reference-pdf: no file under the library root matches {wanted} with that title", file=sys.stderr)
        for _, share, entry in sorted(weak, key=lambda w: (w[0], -w[1], w[2]["path"]))[:WEAK_LIMIT]:
            record("weak", f"{share:.2f}", entry["year"] or "noyear", entry["path"])
        for entry in supplements:
            record("supplement", "-", entry["path"])
        return EXIT_NONE

    kind = "main" if len(exact) == 1 else "candidate"
    for entry in matches:
        record(kind, pages(entry["path"]), provenance(entry["path"]), entry["year"] or "noyear", entry["path"])
    for entry in supplements:
        paired = [m["path"] for m in matches if key(m) == key(entry)] or ["-"]
        for main_path in paired:
            record("supplement", main_path, entry["path"])
    return EXIT_FOUND if kind == "main" else EXIT_CANDIDATES


if __name__ == "__main__":
    sys.exit(main())
