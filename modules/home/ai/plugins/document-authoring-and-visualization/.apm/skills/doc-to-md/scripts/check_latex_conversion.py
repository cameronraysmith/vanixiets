"""Check pandoc's markdown from an arXiv LaTeX source for what it lost silently.

  check_latex_conversion.py --markdown <md> [--pandoc-log <stderr of pandoc --verbose>]
                            [--pdf-text <pdftotext of the arXiv PDF>]

Prints one line per measure and exits 1 when any of them fails:

  citations cited=<n> entries=<n> unresolved=<keys>
  coverage distinct=<share> recall=<share> pdf-words=<n> floor=<floor>
  missing words=<n>: <word>(<count in the PDF>) ...
  missing figure-like words=<n>: ...
  skipped commands=<n>: <command>(<times>) ...

A citation resolves when the References list that latex_prepass.py keyed has
an entry with its key, or pandoc's --citeproc bibliography has ref-<key>; a
key that --citeproc reported as not found in the pandoc log is unresolved.

Coverage compares the words of four or more letters in the PDF's text with
the markdown's: distinct is the share of the PDF's distinct words that occur
in the markdown at all; recall is the sum over words of min(count in the PDF,
count in the markdown) over the PDF's total, which a lost paragraph of
ordinary words lowers and extra math source in the markdown cannot raise.
Either below the floor fails. On the PDF side the arXiv side stamp and lines
that recur on three or more pages (running heads, footers, page numbers) are
removed, text is NFKC-normalised without soft hyphens, and a word hyphenated
across a line end counts as found when either its joined form or both of its
parts occur. Misses from short lines of short words, such as axis labels and
legends, are listed apart so the reader can discount them. Text mostly in a
script written without spaces between words is not measured.

Skipped commands are those pandoc --verbose reports it skipped; they are
listed for the reader and do not fail the check.
"""

import argparse
import collections
import json
import re
import subprocess
import sys
import unicodedata

FLOOR = 0.85
MIN_LETTERS = 4
RECURRING_PAGES = 3
LISTED = 40
CITEPROC_MISSING = re.compile(r"Citeproc: citation (\S+) not found")
SKIPPED = re.compile(r"\[INFO\] Skipped '(\\begin\{[^}]*\}|\\end\{[^}]*\}|\\[A-Za-z@]+\*?)")
IGNORED_SKIPS = {"\\bibliographystyle"}
WORD = re.compile(r"[^\W\d_]+")
STAMP = re.compile(r"arXiv:\s*\d{4}\.\d{4,5}(?:v\d+)?\s*\[[^\]]*\]\s*\d{1,2}\s+[A-Z][a-z]{2}\s+\d{4}")
UNSPACED_SCRIPTS = ("CJK", "HIRAGANA", "KATAKANA", "THAI", "LAO", "KHMER", "MYANMAR", "TIBETAN")


def stringify(node):
    if isinstance(node, list):
        return "".join(stringify(n) for n in node)
    if not isinstance(node, dict):
        return ""
    kind = node.get("t")
    if kind == "Str":
        return node["c"]
    if kind in ("Space", "SoftBreak", "LineBreak"):
        return " "
    return stringify(node.get("c", []))


def walk(node, visit):
    if isinstance(node, dict):
        visit(node)
        for value in node.values():
            walk(value, visit)
    elif isinstance(node, list):
        for value in node:
            walk(value, visit)


def citations(markdown, log):
    run = subprocess.run(["pandoc", "--from", "markdown", "--to", "json", markdown], capture_output=True, check=True)
    blocks = json.loads(run.stdout)["blocks"]
    cited, entries = set(), set()

    def visit(node):
        kind = node.get("t")
        if kind == "Cite":
            cited.update(c["citationId"] for c in node["c"][0])
        elif kind == "Div" and node["c"][0][0].startswith("ref-"):
            entries.add(node["c"][0][0][len("ref-"):])

    walk(blocks, visit)
    in_references = False
    for block in blocks:
        if block["t"] == "Header":
            in_references = stringify(block["c"][2]).strip().casefold() == "references"
        elif in_references and block["t"] == "DefinitionList":
            entries.update(stringify(term).strip() for term, _ in block["c"])
    missing = set(CITEPROC_MISSING.findall(log))
    unresolved = sorted((cited - entries) | missing)
    print(f"citations cited={len(cited | missing)} entries={len(entries)} unresolved={','.join(unresolved) or '-'}")
    return not unresolved


def normalise(text):
    return unicodedata.normalize("NFKC", text).replace("\u00ad", "")


def unspaced(text):
    letters = [c for c in text if c.isalpha()]
    if not letters:
        return False
    names = (unicodedata.name(c, "") for c in letters)
    return sum(1 for n in names if n.startswith(UNSPACED_SCRIPTS)) > len(letters) / 2


def pdf_lines(text):
    """The PDF text's lines without the arXiv stamp and recurring lines."""
    pages = [[STAMP.sub("", line) for line in page.split("\n")] for page in text.split("\f")]
    seen = collections.Counter()
    for page in pages:
        seen.update({re.sub(r"\d+", "#", line.strip()) for line in page if line.strip()})
    recurring = {key for key, count in seen.items() if count >= RECURRING_PAGES}
    return [line for page in pages for line in page if re.sub(r"\d+", "#", line.strip()) not in recurring]


def figure_like(line):
    words = line.split()
    return len(words) <= 3 and len(line.strip()) <= 30


def pdf_words(lines):
    """(word, (first part, second part) or None, figure-like) for every word."""
    rows = [[(w.casefold(), None, figure_like(line)) for w in WORD.findall(line)] for line in lines]
    for n in range(len(lines) - 1):
        if rows[n] and rows[n + 1] and re.search(r"[^\W\d_]-$", lines[n].rstrip()) and re.match(r"\s*[^\W\d_]", lines[n + 1]):
            first, _, figure = rows[n].pop()
            second = rows[n + 1].pop(0)[0]
            rows[n].append((first + second, (first, second), figure))
    return [word for row in rows for word in row]


def coverage(markdown_text, pdf_text):
    if unspaced(pdf_text):
        print("coverage skipped: the PDF text is mostly in a script written without spaces between words, which this measure cannot split into words")
        return True
    words = [w for w in pdf_words(pdf_lines(pdf_text)) if len(w[0]) >= MIN_LETTERS]
    if not words:
        print("coverage skipped: the PDF text has no words to compare")
        return True
    md = collections.Counter(w.casefold() for w in WORD.findall(markdown_text))
    pdf = collections.Counter(w[0] for w in words)
    parts = {w: alt for w, alt, _ in words if alt}
    figure = {w for w, _, f in words if f} - {w for w, _, f in words if not f}

    def found(word):
        alt = parts.get(word)
        return max(md[word], min(md[alt[0]], md[alt[1]]) if alt else 0)

    distinct = sum(1 for w in pdf if found(w)) / len(pdf)
    recall = sum(min(c, found(w)) for w, c in pdf.items()) / sum(pdf.values())
    print(f"coverage distinct={distinct:.3f} recall={recall:.3f} pdf-words={sum(pdf.values())} floor={FLOOR}")
    missing = sorted((w for w in pdf if not found(w)), key=lambda w: (-pdf[w], w))
    for label, group in (("missing", [w for w in missing if w not in figure]), ("missing figure-like", [w for w in missing if w in figure])):
        listed = " ".join(f"{w}({pdf[w]})" for w in group[:LISTED])
        print(f"{label} words={len(group)}:{' ' + listed if listed else ''}")
    return distinct >= FLOOR and recall >= FLOOR


def skipped(log):
    commands = collections.Counter(c for c in SKIPPED.findall(log) if c not in IGNORED_SKIPS)
    listed = " ".join(f"{c}({n})" for c, n in commands.most_common())
    print(f"skipped commands={len(commands)}:{' ' + listed if listed else ''}")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--markdown", required=True)
    parser.add_argument("--pandoc-log")
    parser.add_argument("--pdf-text")
    args = parser.parse_args()
    log = ""
    if args.pandoc_log:
        with open(args.pandoc_log, encoding="utf-8", errors="replace") as f:
            log = f.read()
    ok = citations(args.markdown, log)
    if args.pdf_text:
        with open(args.markdown, encoding="utf-8") as f:
            markdown_text = normalise(f.read())
        with open(args.pdf_text, encoding="utf-8", errors="replace") as f:
            pdf_text = normalise(f.read())
        ok = coverage(markdown_text, pdf_text) and ok
    if args.pandoc_log:
        skipped(log)
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
