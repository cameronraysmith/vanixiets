"""Check the markdown a PDF converter wrote for text that is lost or changed.

  check_pdf_conversion.py --markdown <md> --pdf-text <pdftotext of the PDF>

Prints one line per measure, then the places a reader has to compare:

  pages judged=<n> lowest=<share> floor=<floor> below=<n>: <page> (<share>) ...
  equation numbers pdf=<n> missing=<n>: (<number>) ...
  filler=<n>: line <line> ...
  sub-panels not judged, in an image=<n>: Figure <number> (<letters>) ...
  look at these=<n>
    <what may have changed>: <where>
  result=<failed: measures | not checked until the places above are compared | passed>

Exit status: 1 when a measure failed, 3 when none failed but places are left to
compare, 0 when neither.

Pages scores each page of the PDF by itself: the share of the three-word
sequences in its lines of prose that the markdown holds. Running heads and
pages with too little prose are left out, so a lost page of formulas, code or
figures shows only in its equation numbers, if at all. A PDF whose text has no
page to judge, such as a scan, is left to the reader.

Equation numbers are those that stand alone in a line of the PDF's text; each
must number something in the markdown, as \\tag{7} or as (7) at the end of a
formula, line or table cell. One whose equation stands only inside an image is
missing too. Two series, as of a paper and its supplement, count as one.

Filler is what a converter writes when it loses its place in a formula: a long
run of \\quad, or a line break of HTML in a displayed formula. The length of a
line is no sign of it, since paragraphs and tables are longer.

To look at are signs of a change that only the PDF can settle:
- symbols: the markdown has fewer harpoons or element-of signs than the PDF's
  text and more plain arrows or epsilons, or more top symbols than the PDF;
- diagrams with two arrows, one over the other, that point the same way;
- sub-panels that the text or the caption names and that no label stands for
  beside the caption. Those of a figure that is an image are not judged.
"""

import argparse
import collections
import re
import sys

from check_latex_conversion import listing, markdown_words, normalise, pdf_pages, words

PAGE_FLOOR = 0.5
PAGE_SEQUENCE = 3
MIN_PAGE_SEQUENCES = 15
PROSE_TOKENS = 7
PROSE_SHARE = 0.85
QUAD_RUN = 10

PROSE_TOKEN = re.compile(r"[(\"'\u201c\u2018]?(?:[^\W\d_]{2,}(?:[-'\u2019][^\W\d_]+)*|[aAI])[-,.;:)\"'\u201d\u2019?!]*")
EQUATION_NUMBER = re.compile(r"(?m)^\((\d{1,3})\)$")
NUMBERED = re.compile(r"\\tag\*?\{\(?(\d{1,3})\)?\}|\((\d{1,3})\)[\s}$*]*(?=\$|\\\\|\n|\\end|\||</td>|\Z)")
QUADS = re.compile(rf"(?:\\q?quad\s*){{{QUAD_RUN},}}")

HARPOON = ("harpoon", "\u21c0\u21bc\u21c1\u21bd", r"\\x?(?:right|left)harpoon(?:up|down)")
ARROW = ("arrow", "\u2192\u2190", r"\\(?:x|long)?(?:right|left)arrow|\\to|\\gets")
ELEMENT = ("element-of", "\u2208", r"\\in")
# pdftotext gives the epsilon of TeX's own fonts as an o with ogonek, or as
# the control character of its slot.
EPSILON = ("epsilon", "\u03b5\u03f5\u01eb\x0f", r"\\(?:var)?epsilon")
TOP = ("top", "\u22a4", r"\\top")

DIAGRAM = re.compile(r"\\begin\{(array|matrix|gathered)\}((?:(?!\\begin).)*?)\\end\{\1\}", re.DOTALL)
DRAWN_ARROW = re.compile(r"\\x(left|right)(?:arrow|harpoonup|harpoondown)")

CAPTION = re.compile(r"[*_#\s]*(?:Figure|Fig\.?)\s*(\d+)[*_]*\s*[.:]", re.IGNORECASE)
PANEL_NAMED = re.compile(r"\b(?:Figures?|Figs?\.?)\s*(\d+)\s*(?:\(([a-z])\)|([a-z])(?![\w]))", re.IGNORECASE)
PANEL_LABEL = re.compile(r"\(\$?([a-z])\$?\)", re.IGNORECASE)
IMAGE = re.compile(r"!\[|<(?:img|embed)\b")
BOLD_LABEL = re.compile(r"\s*\*\*\(?([a-z])[a-z]?\)?\*\*(?!\w)", re.IGNORECASE)
DISPLAYED = re.compile(r"\$\$.*?\$\$", re.DOTALL)
HTML_BREAK = re.compile(r"<br\s*/?>")


def line_of(text, position):
    return text.count("\n", 0, position) + 1


def sequences(words_in_order):
    kept = [w for w in words_in_order if len(w) >= 3]
    return list(zip(*(kept[i:] for i in range(PAGE_SEQUENCE))))


def pages(markdown, pdf_text):
    """Whether every page with enough prose has its share in the markdown,
    and what is left to compare."""
    # Read with and without the mathematics, since code printed as prose in
    # the PDF can stand in mathematics here.
    have = set(sequences(markdown_words(markdown))) | set(sequences(words(re.sub(r"\\[A-Za-z]+", " ", markdown))))
    judged, low = [], []
    for number, page in enumerate(pdf_pages(pdf_text), 1):
        found = total = 0
        for line in page:
            tokens = line.split()
            prose = sum(1 for token in tokens if PROSE_TOKEN.fullmatch(token))
            if len(tokens) < PROSE_TOKENS or prose < PROSE_SHARE * len(tokens):
                continue
            # The first and last word of a line can be halves of a word.
            grams = sequences([w for w in words(line) if len(w) >= 3][1:-1])
            total += len(grams)
            found += sum(gram in have for gram in grams)
        if total < MIN_PAGE_SEQUENCES:
            continue
        judged.append(found / total)
        if judged[-1] < PAGE_FLOOR:
            low.append(f"{number} ({judged[-1]:.2f})")
    if not judged:
        print("pages none judged: the PDF's text has no page with enough prose")
        return True, ["no page could be judged, so a lost page would not be seen: every page"]
    print(f"pages judged={len(judged)} lowest={min(judged):.2f} floor={PAGE_FLOOR} below={len(low)}:{listing(low)}")
    return not low, []


def equation_numbers(markdown, pdf_text):
    printed = {int(n) for n in EQUATION_NUMBER.findall(pdf_text.replace("\f", "\n"))}
    kept = {int(a or b) for a, b in NUMBERED.findall(markdown)}
    missing = sorted(printed - kept)
    print(f"equation numbers pdf={len(printed)} missing={len(missing)}:{listing([f'({n})' for n in missing])}")
    return not missing


def filler(markdown):
    places = [match.start() for match in QUADS.finditer(markdown)]
    for formula in DISPLAYED.finditer(markdown):
        places += [formula.start() + match.start() for match in HTML_BREAK.finditer(formula.group())]
    found = sorted({line_of(markdown, place) for place in places})
    print(f"filler={len(found)}:{listing([f'line {n}' for n in found])}")
    return not found


def numbers(lines):
    return "lines " + " ".join(str(n) for n in sorted(set(lines)))


def symbols(markdown, pdf_text):
    """Hints that one symbol was read as another."""
    def count(symbol):
        _, characters, commands = symbol
        places = [line_of(markdown, m.start()) for m in re.finditer(rf"(?:{commands})(?![A-Za-z])|[{characters}]", markdown)]
        return sum(pdf_text.count(c) for c in characters), places

    hints = []
    for right, wrong in ((HARPOON, ARROW), (ELEMENT, EPSILON)):
        (right_pdf, right_md), (wrong_pdf, wrong_md) = count(right), count(wrong)
        if len(right_md) < right_pdf and len(wrong_md) > wrong_pdf:
            hints.append(
                f"{right[0]} read as {wrong[0]}? {right[0]} pdf={right_pdf} markdown={len(right_md)}, "
                f"{wrong[0]} pdf={wrong_pdf} markdown={len(wrong_md)}: {numbers(wrong_md)}"
            )
    top_pdf, top_md = count(TOP)
    if 0 < top_pdf < len(top_md):
        hints.append(f"another letter read as top? top pdf={top_pdf} markdown={len(top_md)}: {numbers(top_md)}")
    return hints


def diagrams(markdown):
    lines = []
    for match in DIAGRAM.finditer(markdown):
        arrows = DRAWN_ARROW.findall(match.group(2))
        if len(arrows) == 2 and arrows[0] == arrows[1]:
            lines.append(line_of(markdown, match.start()))
    return [f"both arrows of a diagram point the same way: {numbers(lines)}"] if lines else []


def figure_body(lines, caption):
    """The paragraphs around a caption, up to the nearest prose, that are the
    figure: tables, images, formulas and labels."""
    def part(line):
        text = line.strip()
        return (
            not text or text.startswith(("|", "<", "$$")) or IMAGE.search(text)
            or BOLD_LABEL.match(text) or len(text.split()) < PROSE_TOKENS
        )

    first, last = caption, caption + 1
    while first > 0 and part(lines[first - 1]) and not CAPTION.match(lines[first - 1]):
        first -= 1
    while last < len(lines) and part(lines[last]) and not CAPTION.match(lines[last]):
        last += 1
    return "\n".join(lines[first:caption] + lines[caption + 1: last])


def sub_panels(markdown):
    named = collections.defaultdict(set)
    for number, bracketed, bare in PANEL_NAMED.findall(markdown):
        named[number].add((bracketed or bare).lower())
    lines = markdown.split("\n")
    hints, images = [], []
    for at, line in enumerate(lines):
        caption = CAPTION.match(line)
        if not caption:
            continue
        number = caption.group(1)
        wanted = named[number] | {letter.lower() for letter in PANEL_LABEL.findall(line)}
        if not wanted:
            continue
        body = figure_body(lines, at)
        if IMAGE.search(line + body):
            images.append(f"Figure {number} ({','.join(sorted(wanted))})")
            continue
        labels = PANEL_LABEL.findall(PANEL_NAMED.sub("", body)) + [m.group(1) for m in map(BOLD_LABEL.match, body.split("\n")) if m]
        absent = sorted(wanted - {letter.lower() for letter in labels})
        if absent:
            hints.append(f"sub-panels named but not labelled in the figure: Figure {number} {' '.join(f'({a})' for a in absent)}, line {at + 1}")
    print(f"sub-panels not judged, in an image={len(images)}:{listing(images)}")
    return hints


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--markdown", required=True)
    parser.add_argument("--pdf-text", required=True)
    args = parser.parse_args()

    def read(path):
        with open(path, encoding="utf-8", errors="replace") as f:
            return normalise(f.read())

    markdown, pdf_text = read(args.markdown), read(args.pdf_text)
    pages_kept, unjudged = pages(markdown, pdf_text)
    measures = {
        "pages": pages_kept,
        "equation numbers": equation_numbers(markdown, pdf_text),
        "filler": filler(markdown),
    }
    hints = unjudged + sub_panels(markdown) + symbols(markdown, pdf_text) + diagrams(markdown)
    print(f"look at these={len(hints)}")
    for hint in hints:
        print(f"  {hint}")
    failed = [name for name, passed in measures.items() if not passed]
    if failed:
        print(f"result=failed: {', '.join(failed)}")
        return 1
    if hints:
        print("result=not checked until the places above are compared with the PDF")
        return 3
    print("result=passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
