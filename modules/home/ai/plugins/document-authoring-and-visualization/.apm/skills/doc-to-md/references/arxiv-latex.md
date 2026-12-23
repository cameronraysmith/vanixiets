# What the arXiv route repairs and what its check measures

pandoc converts an arXiv LaTeX source with exit status 0 and an empty stderr even when it has dropped parts of the paper.
`scripts/latex_prepass.py` repairs the losses it knows of before pandoc runs, and `scripts/check_latex_conversion.py` measures what is left against the prepared source and the text of the arXiv PDF of the same version.

## Repaired before pandoc runs

- A `.bbl`, which pandoc ignores: its bibliography becomes a References list keyed by citation key, and wins over a `.bib`.
  Without a `.bbl` named after the main file, the only `.bbl` in the source is used; with several, none is.
  A `.bib` alone goes to pandoc's `--citeproc`.
- Markup inside bibliography entries (`\bibinfo`, `\bibfield`, `\newblock`, `\urlprefix`, `\DOIprefix`, `\URLprefix`, `\natexlab`, `\doi` and name fonts), defined in `scripts/pandoc-prelude.tex`.
- elsarticle front matter (`\ead`, `\affiliation`, `\address`, `\tnotetext`, `\fntext`, `\cortext`), also in the prelude, kept as plain paragraphs.
  The key-value form `\affiliation[a]{organization={…},city={…}}` prints its keys as text, as in "organization=…,city=…".
  Its values stay; the label `a` that ties an author to an affiliation does not.
- Custom labels of `itemize` and `enumerate` items, `\item[+]`, kept as bold text; a description list keeps its terms.
- The caption of a `table*`, which becomes a `table`.

The prelude's definitions go before the source only for commands the source does not define itself, because pandoc keeps the first definition of a command; `latex_prepass.py` names each one it leaves out.

## Detected only

Any other command pandoc does not know, such as a macro from a style file it does not read, is skipped.
`pandoc --verbose` reports each one, and the check lists them as `skipped commands`.
They do not fail the check by themselves: a skipped command that carried text shows up as missing words.

pandoc also leaves some citation commands out of the markdown, mostly those in a caption that it writes as HTML, and logs `Not rendering RawInline` for each.
The check lists their keys as `dropped citations`; they do not fail it.

## Title, authors and abstract

pandoc moves these into the markdown's metadata, where any of them may be missing without a trace.
The title and the authors are only tested for presence: the `front matter` line fails when the metadata lacks either, and nothing compares what it holds.
Two of the papers below set them with `\icmltitle` and `\icmlauthor`, which pandoc skips, and both fail.
The abstract, an `abstract` environment or an `\abstract{…}` command, is scored as a section is, with the same floor, but against the metadata's abstract alone, because an introduction often repeats its sentences.
Ten abstracts that pandoc kept scored 0.92 or more, and 0.00 with the metadata's abstract removed; the eleventh, an `\abstract{…}` command, which pandoc skips, scored 0.00.
A source without an abstract the check can find, or with fewer than 30 words in it, is reported as `abstract not judged`.

## Sections

The check scores each `\section` of the prepared source by itself, or each `\chapter` where there are chapters.
A section's score is the share of the five-word sequences of its prose that occur in the markdown, and one below 0.5 fails and is named with its number and title.
Prose leaves out what LaTeX does not typeset or does not set as running text: comments, `\iffalse` branches, verbatim, mathematics, figure, table and algorithm environments, and citation and reference commands.
Commands the source defines without parameters are expanded, and footnotes are taken out of their sentences, as pandoc takes them out.

A section with fewer than 30 words of prose, such as one of equations or tables only, is listed as `not judged`.
Sections of tables or figures only are covered by the caption measure, as far as those have captions, not by this one.
When such sections are more than a quarter of the source by length, the check fails, since it has then not looked at much of the paper.
The reference list is listed there too and left to the `citations` line.
A source in which no section is judged fails as `sections none judged`, such as one whose headings a command of its own makes: a lost section would not be seen.
Text before the first section, other than the title, authors and abstract above, is not judged.
The source is what `latex_prepass.py` wrote, so this measure cannot see content lost before it, such as an `\input` of a missing file; the coverage measures can.

The floor comes from nine arXiv papers, and two more that played no part in choosing it.
A conversion's sections all scored 0.54 or more, and all but one 0.77 or more; the one had lost a list of abbreviations.
The same sections scored at most 0.38 once removed from the markdown, and all but one 0.13 or less; the one is a proof of formulaic sentences that other proofs repeat.
The two held-out papers scored 0.89 or more whole and 0.37 or less removed.
The margin under the floor is therefore 0.12, and over it 0.04 at the closest.
A section that lost half its prose scores near the floor and may pass: with the second half of one section removed at a time, 59 of 100 failed.
A failure only slightly below a floor, of sections or of coverage, makes the floor the suspect: read the named part against the PDF before blaming the conversion.

## Captions

pandoc can drop a figure or table caption, or a whole table with it, and no score shows it.
The check takes each distinct `\caption` and `\captionof` text the prepared source typesets and looks for it among the captions of the markdown's figures and tables, each of which answers to one source caption; it names those it does not find.
Each distinct text counts once, because pandoc gives each tabular of one table environment the same caption.
Known causes of a lost caption are `\captionof`, the caption of an `algorithm`, a second caption in one figure or table environment, and a table inside `\resizebox` or `\subfloat`.

## Known losses

The check does not fail for these.

- A figure stays a link to its file in the source, often a PDF, and the words inside it are not in the markdown; they show up as missing words.
- `\cref` and `\Cref` lose the prefix they print, such as "Figure" or "Section".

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

## What the coverage floor does not catch

The floor of 0.85 on either coverage score catches a conversion that lost much of the paper; a lost section is for the section measure, and a lost reference list for the `citations` line.
No floor on these scores would catch a lost section: on unedited conversions of nine arXiv papers `distinct` ran from 0.88 to 0.98 and `recall` from 0.85 to 0.99, while with one section removed they still reached 0.98 and 0.98.
A conversion can fall just below the floor through words inside figures.
