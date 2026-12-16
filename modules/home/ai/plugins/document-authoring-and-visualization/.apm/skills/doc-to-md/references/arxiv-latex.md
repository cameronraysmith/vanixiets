# What the arXiv route repairs and what its check measures

pandoc converts an arXiv LaTeX source with exit status 0 and an empty stderr even when it has dropped parts of the paper.
`scripts/latex_prepass.py` repairs the losses it knows of before pandoc runs, and `scripts/check_latex_conversion.py` measures what is left against the text of the arXiv PDF of the same version.

## Repaired before pandoc runs

- A `.bbl`, which pandoc ignores: its bibliography becomes a References list keyed by citation key, and wins over a `.bib`.
  Without a `.bbl` named after the main file, the only `.bbl` in the source is used; with several, none is.
  A `.bib` alone goes to pandoc's `--citeproc`.
- Markup inside bibliography entries (`\bibinfo`, `\bibfield`, `\newblock`, `\urlprefix`, `\natexlab`, `\doi` and name fonts), defined in `scripts/pandoc-prelude.tex`.
- elsarticle front matter (`\ead`, `\affiliation`, `\address`, `\tnotetext`, `\fntext`, `\cortext`), also in the prelude, kept as plain paragraphs.
  The key-value form `\affiliation[a]{organization={…},city={…}}` prints its keys as text, as in "organization=…,city=…"; nothing is lost.
- Custom labels of `itemize` and `enumerate` items, `\item[+]`, kept as bold text; a description list keeps its terms.
- The caption of a `table*`, which becomes a `table`.

The prelude's definitions go before the source only for commands the source does not define itself, because pandoc keeps the first definition of a command; `latex_prepass.py` names each one it leaves out.

## Detected only

Any other command pandoc does not know, such as a macro from a style file it does not read, is skipped.
`pandoc --verbose` reports each one, and the check lists them as `skipped commands`.
They do not fail the check by themselves: a skipped command that carried text shows up as missing words.

## The two coverage measures

Both count words of four or more letters, case-folded.

- `distinct` is the share of the PDF's distinct words that occur in the markdown at all.
- `recall` is, summed over words, min(count in the PDF, count in the markdown), divided by the PDF's word total.
  A lost paragraph of ordinary words lowers it even when each of its words also occurs elsewhere, and math source or citation keys in the markdown cannot raise it, since no word counts more than the PDF has of it.

On the PDF's side the check:

- removes the arXiv identifier stamp printed along the page edge;
- removes every line that recurs, digits aside, on three or more pages: running heads, footers and page numbers;
- normalises with NFKC, so ligatures such as "ﬁ" read as "fi", and drops soft hyphens;
- joins a word hyphenated across a line end, and counts it as found when either the joined word or both of its parts occur, so a compound such as "cell-fate" split at its hyphen still matches.

Missing words from short lines of short words, such as axis labels and legends, are listed apart as `figure-like`, so the reader can discount them.
Text mostly in a script written without spaces between words (Chinese, Japanese, Thai and others) cannot be split into words this way, and the check says it skipped the measure.

The floor that SKILL.md states for either measure is provisional, set from invented fixtures; raise it once real papers show where complete conversions score.
