"""Prepare an arXiv LaTeX source for pandoc, which drops parts of it silently.

  latex_prepass.py [--prelude pandoc-prelude.tex] <main.tex>

Run from the directory holding the source. The prepared source goes to
stdout, and a status line to stderr:

  latex_prepass: bibliography=<bbl|bib|biblatex|none> citations=<n> [entries=<n>] [bib=<files>]

- The prelude's definitions come first, each one only when the source does
  not define the same command itself. pandoc keeps the first definition of a
  command and ignores later ones, so a prelude read as a separate input would
  override the authors' own. Each one not used is named on stderr.
- Every \\input and \\include of a file that exists is inlined, after LaTeX
  comments are removed, so the rewrites below reach the whole document. A %
  inside the URL argument of \\url, \\href or \\doi is part of the URL, as in
  %2F, and stays.
- A BibTeX-style .bbl beside the main file (natbib or plain) replaces
  \\bibliography{...}, and wins over a .bib when both exist; without one named
  after the main file, the only .bbl in the source is used and named on
  stderr. Every
  thebibliography environment then becomes a References section whose
  description list is keyed by citation key, because pandoc ignores .bbl
  files and runs a thebibliography together into one paragraph without keys.
  With only a .bib, the status names it for pandoc's --citeproc.
- A custom label, \\item[+] in an itemize or enumerate, becomes bold text at
  the start of the item; pandoc drops it otherwise. Labels in a description
  list are its terms and stay.
- A description list loses the options of enumitem, with which pandoc does not
  read it as a list and drops its terms.
- \\makecell, \\shortstack and \\thead become their text on one line; pandoc
  drops all but the last line of such a cell, without a word in its log.
- An abstract environment before \\begin{document}, as acmart allows, moves
  behind it; pandoc drops it otherwise.
- table* becomes table, whose caption pandoc keeps; it drops a table*'s.
  The repairs are counted on stderr before the status line.

Exit status:

  0   prepared
  2   the source cites but has no bibliography pandoc can use (no .bbl and no
      .bib, or a biblatex .bbl with no .bib)
  3   a group the source opens is never closed, named on stderr
  64  usage error
"""

import argparse
import os
import re
import sys

INCLUDE = re.compile(r"\\(?:input|include)\{([^{}]+)\}")
CITE = re.compile(r"\\[A-Za-z]*cite[A-Za-z]*\*?(?:\[[^\]]*\]){0,2}\{([^{}]+)\}")
BIBLIOGRAPHY = re.compile(r"\\bibliography\{([^{}]*)\}")
BIBRESOURCE = re.compile(r"\\addbibresource(?:\[[^\]]*\])?\{([^{}]*)\}")
URL_ARGUMENT = re.compile(r"\\(?:url|href|doi)\s*\{")
PERCENT = "\x00percent\x00"
DEFINES = re.compile(r"\\(?:(?:re)?newcommand|providecommand|DeclareRobustCommand)\*?\s*\{?\s*\\([A-Za-z@]+)|\\def\s*\\([A-Za-z@]+)")

ABSTRACT = re.compile(r"\\begin\{abstract\}.*?\\end\{abstract\}", re.DOTALL)
NOT_TYPESET = re.compile(r"\\begin\{(comment|verbatim\*?|lstlisting|minted)\}.*?\\end\{\1\}", re.DOTALL)
CONDITIONAL = re.compile(r"\\(iffalse|iftrue|else|fi)(?![A-Za-z@])")


class Unbalanced(ValueError):
    """A group the source opens and never closes."""


def strip_comments(text):
    """Text without LaTeX comments; a % in a URL argument is not one."""
    out, i = [], 0
    for match in URL_ARGUMENT.finditer(text):
        if match.start() < i:
            continue
        close = balanced(text, match.end() - 1, "{", "}")
        out.append(text[i: match.end()])
        out.append(text[match.end(): close].replace("%", PERCENT))
        i = close
    out.append(text[i:])
    return re.sub(r"(?<!\\)%[^\n]*", "", "".join(out)).replace(PERCENT, "%")


def read(path):
    with open(path, encoding="utf-8", errors="surrogateescape") as f:
        return strip_comments(f.read())


def inline(text, seen):
    def replace(match):
        name = match.group(1).strip()
        for candidate in (name, name + ".tex"):
            if os.path.isfile(candidate) and candidate not in seen:
                return inline(read(candidate), seen | {candidate})
        return match.group(0)

    return INCLUDE.sub(replace, text)


def balanced(text, start, opening, closing):
    """Index just past the group that opens at text[start]."""
    depth = 0
    tokens = re.compile(rf"\\.|{re.escape(opening)}|{re.escape(closing)}", re.DOTALL)
    for match in tokens.finditer(text, start):
        if match.group() == opening:
            depth += 1
        elif match.group() == closing:
            depth -= 1
            if depth == 0:
                return match.end()
    raise Unbalanced(f"a {opening} is never closed by {closing} in: {text[start:start + 60]!r}")


def keyed(body):
    """One thebibliography body as a References description list. The
    definitions natbib styles write before the first \\bibitem are dropped:
    pandoc would print their TeX conditionals as text, and pandoc-prelude.tex
    defines the markup they provide."""
    if body.lstrip().startswith("{"):
        body = body[balanced(body, body.index("{"), "{", "}"):]
    first = re.search(r"\\bibitem\b", body)
    body = body[first.start():] if first else ""
    out, i, entries = [], 0, 0
    for match in re.finditer(r"\\bibitem\b", body):
        if match.start() < i:
            continue
        out.append(body[i: match.start()])
        j = match.end()
        while j < len(body) and body[j].isspace():
            j += 1
        if j < len(body) and body[j] == "[":
            j = balanced(body, j, "[", "]")
        while j < len(body) and body[j].isspace():
            j += 1
        close = balanced(body, j, "{", "}")
        out.append("\\item[" + body[j + 1: close - 1].strip() + "]")
        entries += 1
        i = close
    out.append(body[i:])
    return "\\section*{References}\n\\begin{description}" + "".join(out) + "\\end{description}", entries


def keyed_all(text):
    """Every thebibliography environment in text as a keyed list."""
    pattern = re.compile(r"\\begin\{thebibliography\}(.*?)\\end\{thebibliography\}", re.DOTALL)
    total = 0

    def replace(match):
        nonlocal total
        section, entries = keyed(match.group(1))
        total += entries
        return section

    return pattern.sub(replace, text), total


LIST_TOKEN = re.compile(r"\\begin\{([A-Za-z]+\*?)\}|\\end\{([A-Za-z]+\*?)\}|\\item\s*\[")


def item_labels(text):
    """Custom labels of itemize and enumerate items as bold text."""
    out, i, stack, count = [], 0, [], 0
    for match in LIST_TOKEN.finditer(text):
        if match.start() < i:
            continue
        if match.group(1):
            stack.append(match.group(1))
        elif match.group(2):
            if stack and stack[-1] == match.group(2):
                stack.pop()
        elif stack and stack[-1] in ("itemize", "enumerate"):
            bracket = match.end() - 1
            close = balanced(text, bracket, "[", "]")
            out.append(text[i: match.start()])
            out.append("\\item \\textbf{" + text[bracket + 1: close - 1].strip() + "} ")
            count += 1
            i = close
    out.append(text[i:])
    return "".join(out), count


def visible(latex):
    """LaTeX without comment and verbatim environments and without the branches
    \\iffalse hides, read as pandoc reads them: only a nested \\iffalse or
    \\iftrue takes a \\fi of its own."""
    latex = NOT_TYPESET.sub(" ", latex)
    out, start, depth = [], 0, 0
    for match in CONDITIONAL.finditer(latex):
        word = match.group(1)
        if depth == 0:
            if word == "iffalse":
                out.append(latex[start: match.start()])
                depth = 1
        elif word in ("iffalse", "iftrue"):
            depth += 1
        elif word == "fi" or (word == "else" and depth == 1):
            depth -= 1
            if depth == 0:
                start = match.end()
    if depth == 0:
        out.append(latex[start:])
    return "".join(out)


DESCRIPTION_OPTIONS = re.compile(r"(\\begin\{description\})\s*(?=\[)")
CELL = re.compile(r"\\(makecell|shortstack|thead)\*?\s*(?:\[[^\]]*\]\s*)?(?=\{)")


def description_options(text):
    """Description lists without their options, and how many had some."""
    out, i, count = [], 0, 0
    for match in DESCRIPTION_OPTIONS.finditer(text):
        out.append(text[i: match.end(1)])
        i = balanced(text, match.end(), "[", "]")
        count += 1
    out.append(text[i:])
    return "".join(out), count


def stacked_cells(text):
    """Cells of several lines as one line, and how many there were. A command
    the source defines itself stays, since pandoc expands it, and so does a
    cell with an environment, whose line breaks are not the cell's."""
    own = defined(text)
    out, i, count = [], 0, 0
    for match in CELL.finditer(text):
        if match.start() < i or match.group(1) in own:
            continue
        close = balanced(text, match.end(), "{", "}")
        body = text[match.end() + 1: close - 1]
        if "\\begin{" in body:
            continue
        out.append(text[i: match.start()])
        out.append("{" + re.sub(r"\s*\\\\\*?\s*(?:\[[^\]]*\])?\s*", " ", body).strip() + "}")
        count += 1
        i = close
    out.append(text[i:])
    return "".join(out), count


def preamble_abstract(text):
    """The abstract moved from the preamble into the document, and whether
    there was one."""
    begin = "\\begin{document}"
    preamble, found, body = text.partition(begin)
    match = ABSTRACT.search(visible(preamble))
    if not found or not match or match.group() not in preamble:
        return text, 0
    return preamble.replace(match.group(), "", 1) + begin + "\n" + match.group() + "\n" + body, 1


def wide_tables(text):
    """table* as table, and how many there were."""
    count = len(re.findall(r"\\begin\{table\*\}", text))
    return re.sub(r"\\(begin|end)\{table\*\}", r"\\\1{table}", text), count


class Parser(argparse.ArgumentParser):
    def error(self, message):
        self.print_usage(sys.stderr)
        print(f"latex_prepass: {message}", file=sys.stderr)
        sys.exit(64)


def defined(text):
    return {a or b for a, b in DEFINES.findall(text)}


def prelude(path, text):
    """The prelude's definitions of commands the source does not define."""
    own = defined(text)
    kept = []
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = strip_comments(line).strip()
            if not line:
                continue
            names = defined(line)
            if names & own:
                commands = ", ".join("\\" + n for n in sorted(names & own))
                print(f"latex_prepass: the source defines {commands} itself; the prelude's definition is not used", file=sys.stderr)
                continue
            kept.append(line)
    return "".join(line + "\n" for line in kept)


def main():
    parser = Parser(prog="latex_prepass.py", description="Prepare an arXiv LaTeX source for pandoc; run from the source directory.")
    parser.add_argument("--prelude", help="definitions to put before the source")
    parser.add_argument("main_tex", metavar="main.tex")
    args = parser.parse_args()
    main_tex = args.main_tex
    if not os.path.isfile(main_tex):
        parser.error(f"{main_tex} is not a file in the current directory")
    text = inline(read(main_tex), {main_tex})
    citations = len({key.strip() for group in CITE.findall(text) for key in group.split(",")} - {"*", ""})
    bbl_path = os.path.splitext(main_tex)[0] + ".bbl"
    if not os.path.isfile(bbl_path):
        found = sorted(os.path.relpath(os.path.join(d, f)) for d, _, files in os.walk(".") for f in files if f.endswith(".bbl"))
        if len(found) == 1:
            bbl_path = found[0]
            print(f"latex_prepass: no {os.path.splitext(main_tex)[0]}.bbl; using {bbl_path}, the only .bbl in the source", file=sys.stderr)
        elif found:
            print(f"latex_prepass: no {os.path.splitext(main_tex)[0]}.bbl, and {len(found)} other .bbl files ({', '.join(found)}); using none", file=sys.stderr)
    bbl = read(bbl_path) if os.path.isfile(bbl_path) else None
    resources = [m.group(1) for pattern in (BIBLIOGRAPHY, BIBRESOURCE) for m in pattern.finditer(text)]
    bibs = [name.strip() for group in resources for name in group.split(",") if name.strip()]
    bibs = [b if b.endswith(".bib") else b + ".bib" for b in bibs]
    bibs = [b for b in bibs if os.path.isfile(b)]

    status = f"citations={citations}"
    code = 0
    if bbl is not None and "\\begin{thebibliography}" in bbl and BIBLIOGRAPHY.search(text):
        text = BIBLIOGRAPHY.sub(lambda m: bbl, text, count=1)
        text = BIBLIOGRAPHY.sub("", text)
    if "\\begin{thebibliography}" in text:
        text, entries = keyed_all(text)
        status = f"bibliography=bbl {status} entries={entries}"
    elif bibs:
        status = f"bibliography=bib {status} bib={','.join(bibs)}"
    elif bbl is not None and "\\entry{" in bbl:
        status = f"bibliography=biblatex {status}"
        code = 2 if citations else 0
    else:
        status = f"bibliography=none {status}"
        code = 2 if citations else 0
    if args.prelude:
        text = prelude(args.prelude, text) + text
    text, labels = item_labels(text)
    text, tables = wide_tables(text)
    text, options = description_options(text)
    text, cells = stacked_cells(text)
    text, abstracts = preamble_abstract(text)
    sys.stdout.write(text)
    print(
        f"latex_prepass: repaired item-labels={labels} wide-tables={tables} description-options={options} stacked-cells={cells} preamble-abstract={abstracts}",
        file=sys.stderr,
    )
    print(f"latex_prepass: {status}", file=sys.stderr)
    return code


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Unbalanced as error:
        print(f"latex_prepass: {error}", file=sys.stderr)
        sys.exit(3)
