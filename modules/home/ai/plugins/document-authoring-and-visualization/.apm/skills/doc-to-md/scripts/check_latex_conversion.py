"""Check pandoc's markdown from an arXiv LaTeX source for what it lost silently.

  check_latex_conversion.py --markdown <md> --source <the .tex latex_prepass.py wrote>
                            --pandoc-log <stderr of pandoc --verbose>
                            --pdf-text <pdftotext of the arXiv PDF>

Every argument is required, since a measure whose input is missing would not
run. Prints one line per measure and exits 1 when any of them fails:

  citations cited=<n> entries=<n> unresolved=<keys>
  coverage distinct=<share> recall=<share> pdf-words=<n> floor=<floor>
  missing words=<n>: <word>(<count in the PDF>) ...
  missing figure-like words=<n>: ...
  front matter title=<present|absent> authors=<present|absent>
  abstract judged share=<share> floor=<floor>
  sections judged=<n> lowest=<share> floor=<floor> below=<n>: <number> "<title>" (<share>) ...
  sections not judged=<n> share-of-source=<share> limit=<limit>: <number> "<title>" (<why>) ...
  captions source=<n> markdown=<n> lost=<n>: "<caption>" ...
  dropped citations=<n>: <key>(<times>) ...
  lost content=<n>: <command>(<times>) ...
  taken on trust as repaired by hand=<n>: <command>(<times>) ...
  wrong claims of repair=<n>: <command> (<why>) ...
  skipped commands=<n>: <command>(<times>) ...
  result=<failed: measures | passed | passed, except for what is taken on trust: commands>

A list of words or keys that is cut ends with "and <n> more".

A citation resolves when the References list that latex_prepass.py keyed has
an entry with its key, or pandoc's --citeproc bibliography has ref-<key>; a
key that --citeproc reported as not found in the pandoc log is unresolved.
Under --citeproc the markdown holds no keys, so those cited are the source's.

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

Front matter only tests that the markdown's metadata holds a title and
authors. The abstract, which pandoc moves into that metadata, is scored as a
section is, against the metadata's abstract alone, since a paper's introduction
may repeat its sentences; a source without one, or with too little prose in it,
is reported as not judged.

Sections scores each section, or each chapter, of the source by itself: the
share of the five-word sequences of its prose that the markdown holds. Prose
leaves out comments, \\iffalse branches, mathematics, figure, table and
algorithm environments and citation and reference commands. One below the floor
fails. A section with too little prose is not judged, and the check fails when
such sections are a large share of the source, or when no section at all was
judged, as for headings made by a command it does not know. The reference list is left to
citations. The source is what pandoc reads, so content lost before it was
written is for coverage to find.

Captions looks for every distinct \\caption and \\captionof text the source
typesets among the captions of the markdown's figures and tables, each of which
answers to one of them, and fails when one is missing. The caption of an
algorithm, which pandoc drops, may also stand in a line of the markdown that
begins with the word Algorithm.

Dropped citations are the citation commands pandoc --verbose reports it did
not render, such as those of a figure's caption that it writes as HTML.
Skipped commands are those it reports it skipped. Both are listed for the
reader and do not fail the check.

Lost content does fail it. It counts the skipped commands known to take
content with them, such as \\begin{tikzpicture}, \\begin{algorithmic} and a
\\begin{description} with options; drawings and programming commands that
pandoc left as text in the markdown, such as a \\readlist it cannot evaluate;
and cells of several lines, whose loss it does not report. The log stays the
same when the markdown is repaired, so name each command whose every use has
been repaired and compared with the PDF, with the number this check prints for
it: --repaired '\\begin{algorithmic}=3'. The check takes that on trust and says
so in its result. A claim fails when the number differs from what was lost,
when nothing of that name was lost, and when the markdown has fewer lines that
begin with **Algorithm:**, or with a number before the colon, than the source
has algorithms.
"""

import argparse
import collections
import json
import re
import subprocess
import sys
import unicodedata

from latex_prepass import CELL, CITE, balanced, defined, visible

FLOOR = 0.85
SECTION_FLOOR = 0.5
SEQUENCE = 5
MIN_SECTION_WORDS = 30
MAX_UNJUDGED = 0.25
CAPTION_MATCH = 0.5
MIN_LETTERS = 4
RECURRING_PAGES = 3
LISTED = 40
CITEPROC_MISSING = re.compile(r"Citeproc: citation (\S+) not found")
SKIPPED = re.compile(r"\[INFO\] Skipped '(\\begin\{[^}]*\}|\\end\{[^}]*\}|\\[A-Za-z@]+\*?)")
IGNORED_SKIPS = {"\\bibliographystyle"}
# Skipped commands that take content with them.
LOSSY = re.compile(
    r"\\begin\{(?:tikzpicture|tikzcd|circuitikz|forest|pspicture|picture|overpic|description|algorithmic|tabular[x*y]?|longtable)\}"
    r"|\\(?:tikz|makecell|shortstack|thead|Kw(?:In|Out|Data|Result|Ret))"
)
# Drawings and programming that no reader of the markdown evaluates.
UNEVALUATED = re.compile(
    r"\\begin\{(?:tikzpicture|tikzcd|circuitikz|forest|pspicture)\}"
    r"|\\(?:tikz|readlist|setsepchar|foreach|foreachitem|ifthenelse|whiledo|ifx|ifnum|expandafter|csname|pgfmath[a-z]+)(?![A-Za-z])"
)
ALGORITHM = re.compile(r"\\begin\{(algorithm\*?)\}.*?\\end\{\1\}", re.DOTALL)
ALGORITHM_LINE = re.compile(r"(?m)^[^\w\n]*Algorithm\b.*$")
ALGORITHM_HEAD = re.compile(r"(?m)^\*\*Algorithm\b[^*:\n]*:\*\*")
CITATION_DROPPED = re.compile(r'Not rendering Raw(?:Inline|Block) \(Format "(?:la)?tex"\) "\\\\[A-Za-z]*[Cc]ite[^\n]*\{([^{}\n]*)\}')
CAPTION = re.compile(r"\\caption(?:of\*?\s*\{[^{}]*\}|\*)?\s*(?:\[(?:[^\[\]{}]|\{[^{}]*\})*\])?\s*(?=\{)")
# The text of ![caption](file), which also stands inline and, where its link
# does not parse, as plain text.
IMAGE_TEXT = re.compile(r"!\[((?:\\.|[^\[\]\\]|\[(?:\\.|[^\[\]\\])*\])*)\]\(", re.DOTALL)
HTML_CAPTION = re.compile(r"<((?:fig)?caption)\b[^>]*>(.*?)</\1>", re.DOTALL)
ABSTRACT = re.compile(r"\\begin\{abstract\}(.*?)\\end\{abstract\}", re.DOTALL)
ABSTRACT_COMMAND = re.compile(r"\\abstract\s*(?=\{)")
# The abstract of the markdown's YAML metadata block, with its indented lines.
META_ABSTRACT = re.compile(r"\A---\n(?:(?!---\n|\.\.\.\n).*\n)*?abstract:(.*\n(?:(?: .*)?\n)*)")
INVISIBLE = re.compile(r"\\(?:label|vspace|hspace)\*?\{[^{}]*\}|\\(?:centering|footnotesize|small)(?![A-Za-z])")
MATH = re.compile(
    r"\$\$.*?\$\$|(?<!\\)\$.*?(?<!\\)\$|(?<!\\)\\\[.*?\\\]|(?<!\\)\\\(.*?\\\)"
    r"|\\begin\{((?:equation|align|alignat|flalign|gather|multline|eqnarray|displaymath|math)\*?)\}.*?\\end\{\1\}",
    re.DOTALL,
)
# Environments that hold no running prose; their captions are judged apart.
FLOATS = re.compile(
    r"\\begin\{((?:figure|wrapfigure|table|wraptable|tabular|tabularx|tabulary|longtable|tikzpicture|picture|overpic|algorithm|algorithmic)\*?)\}"
    r".*?\\end\{\1\}",
    re.DOTALL,
)
# Commands whose first argument is not printed as words.
UNPRINTED = re.compile(
    r"\\(?:[A-Za-z]*[Cc]ite[A-Za-z]*|ref|eqref|[cC]ref|autoref|labelcref|pageref|nameref|label|includegraphics|input|include"
    r"|url|path|href|textcolor|color|definecolor|vspace|hspace|vskip|hskip|setlength|addtolength|setcounter|pagestyle"
    r"|thispagestyle|bibliography|bibliographystyle|begin|end)(?![A-Za-z])\*?\s*(?:\[[^\]]*\]\s*)*(?:\{[^{}]*\})?"
)
# A command defined without parameters, whose uses stand for its body.
MACRO = re.compile(r"\\(?:(?:re|provide)?newcommand|providecommand|DeclareRobustCommand|def)\*?\s*\{?\s*\\([A-Za-z]+)\s*\}?\s*(?=\{)")
FOOTNOTE = re.compile(r"\\footnote(?:text)?\s*(?:\[[^\]]*\])?\s*(?=\{)")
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
    # A cross-reference, whose text is the label it points to.
    if kind == "Link" and any(key == "reference-type" for key, _ in node["c"][0][2]):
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


def listing(items):
    """The first LISTED items, and how many more there are."""
    more = len(items) - LISTED
    return "".join(f" {item}" for item in items[:LISTED]) + (f" and {more} more" if more > 0 else "")


def parse(markdown):
    """pandoc's document of the markdown, with its meta and blocks."""
    run = subprocess.run(["pandoc", "--from", "markdown", "--to", "json", markdown], capture_output=True, check=True)
    return json.loads(run.stdout)


def citations(blocks, log, source):
    cited, entries = set(), set()

    def visit(node):
        kind = node.get("t")
        if kind == "Cite":
            cited.update(c["citationId"] for c in node["c"][0])
        elif kind == "Div" and node["c"][0][0].startswith("ref-"):
            entries.add(node["c"][0][0][len("ref-"):])

    walk(blocks, visit)
    citeproc = bool(entries)
    in_references = False
    for block in blocks:
        if block["t"] == "Header":
            in_references = stringify(block["c"][2]).strip().casefold() == "references"
        elif in_references and block["t"] == "DefinitionList":
            entries.update(stringify(term).strip() for term, _ in block["c"])
    missing = set(CITEPROC_MISSING.findall(log))
    unresolved = sorted((cited - entries) | missing)
    if citeproc or missing:
        keys = {key.strip() for group in CITE.findall(typeset(source)) for key in group.split(",")}
        cited |= {key for key in keys if key and key != "*" and "#" not in key}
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


def pdf_pages(text):
    """The lines of each page of the PDF text, without the arXiv stamp and
    recurring lines."""
    pages = [[STAMP.sub("", line) for line in page.split("\n")] for page in text.split("\f")]
    seen = collections.Counter()
    for page in pages:
        seen.update({re.sub(r"\d+", "#", line.strip()) for line in page if line.strip()})
    recurring = {key for key, count in seen.items() if count >= RECURRING_PAGES}
    return [[line for line in page if re.sub(r"\d+", "#", line.strip()) not in recurring] for page in pages]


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
    words = [w for w in pdf_words([line for page in pdf_pages(pdf_text) for line in page]) if len(w[0]) >= MIN_LETTERS]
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
        print(f"{label} words={len(group)}:{listing([f'{w}({pdf[w]})' for w in group])}")
    return distinct >= FLOOR and recall >= FLOOR


def typeset(source):
    """What the document body typesets."""
    return visible(source.split("\\begin{document}", 1)[-1].split("\\end{document}")[0])


def words(text):
    """Case-folded words without their accents."""
    decomposed = unicodedata.normalize("NFKD", text)
    return WORD.findall("".join(c for c in decomposed if not unicodedata.combining(c)).casefold())


def definitions(source):
    """The bodies of the parameterless commands the source defines."""
    found = {}
    for match in MACRO.finditer(source):
        close = balanced(source, match.end(), "{", "}")
        found[match.group(1)] = source[match.end() + 1: close - 1].replace("\\xspace", "")
    return found


def printed_words(latex, macros):
    """The words of the running prose a piece of LaTeX prints: without floats
    and mathematics, and with footnotes moved out of their sentences to the
    end, since pandoc takes them out too."""
    if macros:
        used = re.compile(r"\\(" + "|".join(macros) + r")(?![A-Za-z])(?:\{\})?")
        for _ in range(2):
            latex = used.sub(lambda m: macros[m.group(1)], latex)
    notes, rest, start = [], [], 0
    for match in FOOTNOTE.finditer(latex):
        if match.start() < start:
            continue
        close = balanced(latex, match.end(), "{", "}")
        rest.append(latex[start: match.start()])
        notes.append(latex[match.end() + 1: close - 1])
        start = close
    text = " ".join(["".join([*rest, latex[start:]]), *notes])
    text = MATH.sub(" ", FLOATS.sub(" ", text))
    text = re.sub(r"\\\\\*?\s*\[[^\]]*\]", " ", text)
    text = UNPRINTED.sub(" ", text)
    text = re.sub(r"""\\[`'^"~=.]\s*|\\[cvuHkdbr](?=\{)""", "", text)
    text = re.sub(r"\\(?:[A-Za-z@]+\*?|.)", " ", text, flags=re.DOTALL)
    return words(re.sub(r"[{}]", "", text).replace("~", " "))


def markdown_words(markdown_text):
    """The words of a pandoc markdown's prose, without mathematics, citation
    keys, cross-references, link targets, attributes and HTML tags."""
    text = re.sub(r"\[(?:\\.|[^\[\]\\])*\]\([^()\s]*\)\{reference-type[^{}]*\}", " ", markdown_text)
    text = MATH.sub(" ", text)
    text = re.sub(r"\[[^\[\]]*@[^\[\]]*\]|@[\w:.+/-]*\w", " ", text)
    text = re.sub(r"\]\([^()\s]*\)|\{[^{}]*\}|<[^<>]+>", " ", text)
    return words(text)


def source_captions(source):
    """The distinct captions the source typesets, in order."""
    body = typeset(source)
    found = {}
    for match in CAPTION.finditer(body):
        close = balanced(body, match.end(), "{", "}")
        found[" ".join(INVISIBLE.sub(" ", body[match.end() + 1: close - 1]).split())] = None
    found.pop("", None)
    return list(found)


def markdown_captions(blocks, markdown_text):
    """The distinct captions of the markdown's figures and tables."""
    texts = IMAGE_TEXT.findall(markdown_text)
    texts += [html for _, html in HTML_CAPTION.findall(markdown_text)]

    def visit(node):
        if node.get("t") == "Table":
            texts.append(" ".join(stringify(block) for block in node["c"][1][1]))

    walk(blocks, visit)
    found = {}
    for text in texts:
        # pandoc writes a graphic without a caption as ![image](file).
        if text.strip() not in ("", "image"):
            found.setdefault(tuple(markdown_words(text)) or text, text)
    return list(found.values())


def lost_captions(wanted, kept, macros):
    """The source captions no markdown caption answers to. Each markdown
    caption answers to one source caption at most, the closest first."""
    source = [set(printed_words(caption, macros)) for caption in wanted]
    target = [set(markdown_words(caption)) for caption in kept]
    # By the share of the source caption's words, then by the share of all the
    # words of both, so that a short caption does not take a longer one's.
    pairs = sorted(
        (-len(s & t) / len(s), -len(s & t) / len(s | t), i, j)
        for i, s in enumerate(source) if s for j, t in enumerate(target)
    )
    answered, used = set(), set()
    for share, _, i, j in pairs:
        if -share >= CAPTION_MATCH and i not in answered and j not in used:
            answered.add(i)
            used.add(j)
    # A caption without words, such as one of mathematics only, takes any left.
    spare = len(kept) - len(used)
    for i, s in enumerate(source):
        if not s and spare > 0:
            answered.add(i)
            spare -= 1
    return [caption for i, caption in enumerate(wanted) if i not in answered]


def squashed(text):
    return re.sub(r"[\s*_\\{}$~]", "", text)


def algorithm_captions(source, wanted, markdown_text):
    """The wanted captions of algorithms that a line of the markdown beginning
    with the word Algorithm holds."""
    own = {caption for match in ALGORITHM.finditer(typeset(source)) for caption in source_captions(match.group())}
    lines = [squashed(line) for line in ALGORITHM_LINE.findall(markdown_text)]
    return [caption for caption in wanted if caption in own and any(squashed(caption) in line for line in lines)]


def captions(source, blocks, markdown_text):
    wanted, kept = source_captions(source), markdown_captions(blocks, markdown_text)
    standing = algorithm_captions(source, wanted, markdown_text)
    lost = lost_captions([caption for caption in wanted if caption not in standing], kept, definitions(source))
    named = [f'"{caption[:70]}"' for caption in lost]
    print(f"captions source={len(wanted)} markdown={len(kept) + len(standing)} lost={len(lost)}:{listing(named)}")
    return not lost


def sections(source):
    """(title, LaTeX) of every chapter, or without chapters every section, of
    what the source typesets."""
    body = typeset(source)
    level = "chapter" if re.search(r"\\chapter\*?\s*[\[{]", body) else "section"
    heads = list(re.finditer(rf"\\{level}\*?\s*(?:\[[^\]]*\]\s*)?(?=\{{)", body))
    found = []
    for head, following in zip(heads, [*heads[1:], None]):
        close = balanced(body, head.end(), "{", "}")
        title = re.sub(r"\\label\{[^{}]*\}|\\[A-Za-z@]+\*?|[{}$~\\]", " ", body[head.end() + 1: close - 1])
        found.append((" ".join(title.split()), body[close: following.start() if following else len(body)]))
    return found


def abstract(source):
    """The abstract the source sets, as an environment or a command, from the
    preamble too."""
    latex = visible(source)
    found = ABSTRACT.findall(latex) or [
        latex[match.end() + 1: balanced(latex, match.end(), "{", "}") - 1] for match in ABSTRACT_COMMAND.finditer(latex)
    ]
    return " ".join(found)


def sequences(words_in_order):
    """Every run of SEQUENCE consecutive words."""
    return list(zip(*(words_in_order[i:] for i in range(SEQUENCE))))


def scorer(source, markdown_text):
    """A function from a piece of the source's LaTeX to the share of its
    prose's five-word sequences that the markdown holds, None when it has too
    little prose to judge, and to its number of words of prose."""
    macros = definitions(source)
    have = set(sequences(markdown_words(markdown_text)))

    def score(latex):
        prose = printed_words(latex, macros)
        if len(prose) < MIN_SECTION_WORDS:
            return None, len(prose)
        grams = sequences(prose)
        return sum(g in have for g in grams) / len(grams), len(prose)

    return score


def front_matter(meta):
    kept = {name: "present" if stringify(meta.get(key, [])).strip() else "absent" for name, key in (("title", "title"), ("authors", "author"))}
    print("front matter " + " ".join(f"{name}={state}" for name, state in kept.items()))
    return "absent" not in kept.values()


def abstract_coverage(source, markdown_text):
    latex = abstract(source)
    kept = META_ABSTRACT.match(markdown_text)
    share, count = scorer(source, kept.group(1) if kept else "")(latex)
    if share is None:
        print(f"abstract not judged: {f'{count} words of prose' if latex else 'none found in the source'}")
        return True
    print(f"abstract judged share={share:.3f} floor={SECTION_FLOOR}")
    return share >= SECTION_FLOOR


def section_coverage(source, score):
    judged, low, unjudged, total, left_out = [], [], 0, 0, []
    for number, (title, latex) in enumerate(sections(source), 1):
        name = f'{number} "{title}"'
        # latex_prepass.py's reference list, which the citations measure judges.
        if title == "References":
            left_out.append(f"{name} (judged by citations)")
            continue
        total += len(latex)
        share, count = score(latex)
        if share is None:
            unjudged += len(latex)
            left_out.append(f"{name} ({count} words of prose)")
            continue
        judged.append(share)
        if share < SECTION_FLOOR:
            low.append(f"{name} ({share:.3f})")
    large = unjudged > MAX_UNJUDGED * total
    if judged:
        print(f"sections judged={len(judged)} lowest={min(judged):.3f} floor={SECTION_FLOOR} below={len(low)}:{listing(low)}")
    else:
        print("sections none judged: the source has no \\section or \\chapter with prose to score, so a lost section would not be seen")
    share = unjudged / total if total else 0
    print(f"sections not judged={len(left_out)} share-of-source={share:.2f} limit={MAX_UNJUDGED}:{listing(left_out)}")
    return bool(judged) and not low and not large


def dropped_citations(log):
    keys = collections.Counter(key.strip() for group in CITATION_DROPPED.findall(log) for key in group.split(","))
    print(f"dropped citations={len(keys)}:{listing([f'{key}({n})' for key, n in keys.most_common()])}")


def lost_content(source, blocks, markdown_text, log, repaired):
    """Whether all that was lost is claimed as repaired and every claim holds,
    and the commands taken on trust."""
    lost = collections.Counter(c for c in SKIPPED.findall(log) if LOSSY.fullmatch(c))

    def visit(node):
        if node.get("t") in ("Math", "RawInline", "RawBlock"):
            lost.update(UNEVALUATED.findall(node["c"][1]))

    walk(blocks, visit)
    own = defined(source)
    lost.update(f"\\{name}" for name in CELL.findall(typeset(source)) if name not in own)
    wrong = {}
    for command, claimed in repaired.items():
        if not lost[command]:
            wrong[command] = "nothing lost, so the claim is no longer needed"
        elif lost[command] != claimed:
            wrong[command] = f"claimed {claimed}, lost {lost[command]}"
        elif command == "\\begin{algorithmic}":
            wanted, written = typeset(source).count(command), len(ALGORITHM_HEAD.findall(markdown_text))
            if written < wanted:
                wrong[command] = f"algorithms in the source {wanted}, lines that begin with **Algorithm:** {written}"
    trusted = [f"{c}({n})" for c, n in repaired.items() if c not in wrong]
    left = [f"{c}({n})" for c, n in lost.most_common() if n and (c not in repaired or c in wrong)]
    print(f"lost content={len(left)}:{listing(left)}")
    print(f"taken on trust as repaired by hand={len(trusted)}:{listing(trusted)}")
    print(f"wrong claims of repair={len(wrong)}:{listing([f'{c} ({why})' for c, why in wrong.items()])}")
    return not left and not wrong, trusted


def skipped(log):
    commands = collections.Counter(c for c in SKIPPED.findall(log) if c not in IGNORED_SKIPS)
    listed = " ".join(f"{c}({n})" for c, n in commands.most_common())
    print(f"skipped commands={len(commands)}:{' ' + listed if listed else ''}")


def repair(claim):
    """The command and the number of a --repaired."""
    command, _, number = claim.rpartition("=")
    if not command or not re.fullmatch(r"[1-9][0-9]*", number):
        raise argparse.ArgumentTypeError(f"{claim!r} is not <command>=<number>, such as '\\begin{{algorithmic}}=3'")
    return command, int(number)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    for argument in ("--markdown", "--source", "--pandoc-log", "--pdf-text"):
        parser.add_argument(argument, required=True)
    parser.add_argument(
        "--repaired", action="append", default=[], type=repair, metavar="COMMAND=NUMBER",
        help="a command whose lost content was repaired by hand and compared with the PDF, and how often it was lost",
    )
    args = parser.parse_args()

    def read(path):
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read()

    markdown_text, source, log, pdf_text = read(args.markdown), read(args.source), read(args.pandoc_log), read(args.pdf_text)
    document = parse(args.markdown)
    score = scorer(source, markdown_text)
    results = {
        "citations": citations(document["blocks"], log, source),
        "coverage": coverage(normalise(markdown_text), normalise(pdf_text)),
        "front matter": front_matter(document["meta"]),
        "abstract": abstract_coverage(source, markdown_text),
        "sections": section_coverage(source, score),
        "captions": captions(source, document["blocks"], markdown_text),
    }
    dropped_citations(log)
    results["lost content"], trusted = lost_content(source, document["blocks"], markdown_text, log, dict(args.repaired))
    skipped(log)
    failed = [name for name, passed in results.items() if not passed]
    if failed:
        print(f"result=failed: {', '.join(failed)}")
    elif trusted:
        print(f"result=passed, except for what is taken on trust:{listing(trusted)}")
    else:
        print("result=passed")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
