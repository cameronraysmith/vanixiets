# Converting arXiv LaTeX source

Read this for Path A.
pandoc exits 0 with an empty stderr even when it has dropped parts of the paper.
So `scripts/latex_prepass.py` repairs the losses it knows of before pandoc runs, and `scripts/check_latex_conversion.py` measures what is left against the prepared source and the text of the arXiv PDF of the same version.

Contents: download, convert, read the check, when a check fails (with repairs by hand), judging a result, what the prepass repairs and what stays lost.

## Download

Take the latest version number `<N>` from `https://arxiv.org/abs/<arxiv-id>`, and download source and PDF of that one version, so that the check compares like with like.

```bash
curl -L "https://arxiv.org/e-print/<arxiv-id>v<N>" -o arxiv-source.tar.gz
mkdir -p latex && tar -xzf arxiv-source.tar.gz -C latex/ && rm arxiv-source.tar.gz
mkdir -p /tmp/doc-to-md && curl -L "https://arxiv.org/pdf/<arxiv-id>v<N>" -o /tmp/doc-to-md/<repo-name>-arxiv.pdf
git add latex/ && git commit -m "feat: add arXiv LaTeX source"
```

If `tar` fails, look at the file with `file`: a source of one file can come as a gzipped `.tex` without an archive (`gunzip -c`).

## Convert

The main file is the one with `\documentclass` or `\begin{document}`.

```bash
(cd latex && python3 <skill-dir>/scripts/latex_prepass.py --prelude <skill-dir>/scripts/pandoc-prelude.tex <main>.tex > /tmp/doc-to-md/<repo-name>.tex); echo "prepass=$?"
```

It prints what it repaired and then `latex_prepass: bibliography=<bbl|bib|biblatex|none> citations=<n> …`.

- `prepass=2`: the source cites but ships no bibliography pandoc can use.
  Stop before converting, and offer the choices under "When a check fails".
- `prepass=3`: the source opens a group it never closes, and the message shows where.
  Stop, show it, and offer converting the arXiv PDF of the same version, the last of those choices.
- `bibliography=bib`: add `--citeproc` to the pandoc command, which then renders citations and list from the `.bib`.

```bash
(cd latex && pandoc /tmp/doc-to-md/<repo-name>.tex -o ../<repo-name>.md \
  --wrap=none --standalone --from=latex --to=markdown --verbose 2> /tmp/doc-to-md/<repo-name>.pandoc.log); echo "pandoc=$?"
pdftotext /tmp/doc-to-md/<repo-name>-arxiv.pdf /tmp/doc-to-md/<repo-name>-arxiv.txt
python3 <skill-dir>/scripts/check_latex_conversion.py --markdown <repo-name>.md \
  --pandoc-log /tmp/doc-to-md/<repo-name>.pandoc.log --pdf-text /tmp/doc-to-md/<repo-name>-arxiv.txt \
  --source /tmp/doc-to-md/<repo-name>.tex
```

If pandoc itself fails, the next step is converting the PDF through Datalab, never marker.
That is a paid upload the user has not been told of.
So before it, run Phase 1's credential check, stop on its message, and follow its rules "Before every upload" (cost estimate, consent for an unpublished work, wait above 100 pages).
Without `--confirmed`, wait for the user's yes in any case, because what they confirmed was Path A.
Note the fallback in the README.

## Read the check

It exits 1 when any of these fails:

| Line | Fails when |
|---|---|
| `citations` | a cited key has no entry |
| `coverage distinct= recall=` | either share of the PDF's text in the markdown is below 0.85 |
| `front matter` | the metadata lacks the title or the authors; only their presence is tested |
| `abstract` | the metadata's abstract holds less than 0.5 of the source's |
| `sections judged` | a section, which it names, holds less than 0.5 of its prose, or none could be scored |
| `sections not judged` | those with fewer than 30 words of prose make up more than a quarter of the source |
| `captions` | a caption of the source, which it names, is on no figure or table of the markdown, nor, for an algorithm, in a line that begins with `Algorithm` |
| `lost content` | pandoc skipped something with its content, or left a drawing or a macro it cannot evaluate as text; or a claim made with `--repaired` is wrong |

It also lists, without failing, missing words (those from short lines such as axis labels apart), citations pandoc dropped, and commands it skipped.

On every run, show the user the two coverage scores; the number and names of the sections other than the reference list, and the abstract, that were not judged; and say that title and authors were only tested for presence.
Record the same in the README.
Say which part of the paper a missing word or a skipped command comes from.
For a named section, abstract or caption, find it in `/tmp/doc-to-md/<repo-name>.tex` and say what the markdown lacks of it.

When every check passes, or the user has chosen to proceed, or repairs follow:

```bash
git add <repo-name>.md && git commit -m "feat: convert LaTeX to markdown via pandoc"
```

## When a check fails

When the prepass exits 2 or the check exits 1, show its output; never continue silently.
Repair by hand, without asking, what you can restore in full from the source and the PDF, and run the check again.
For everything else stop and offer the user two choices, and take neither on your own:

- proceed, and record in the README what the check reported as missing;
- convert the arXiv PDF of the same version, `/tmp/doc-to-md/<repo-name>-arxiv.pdf`, through Datalab ([datalab.md](datalab.md)), after Phase 1's credential check and its rules "Before every upload"; give the cost estimate with the choice.

### Repairs by hand

Commit pandoc's output first, then the repairs, each compared with the PDF.
Repair the prepared source where you can and run pandoc again, because the check then measures the repair; keep the script that does it in `scripts/`, and leave `latex/` unchanged.

- Drawings (`tikzpicture`): typeset all of them with the authors' preamble and `\usepackage[active,tightpage]{preview}\PreviewEnvironment{tikzpicture}`, one to a page, convert the pages to PNG, put `\includegraphics` in the place of each, and compare every image with the PDF.
- Macros pandoc cannot evaluate, such as `\readlist`: write out each use in the prepared source.
- Algorithms (`algorithmic`): pandoc runs the steps together and drops `\Return`, `\If` and `\Comment`, which can reverse a meaning.
  In the markdown, write a line `**Algorithm:** <caption>` and below it one numbered line for each step.
- The log keeps naming what was repaired in the markdown: once every use of a command is repaired and compared, pass it with the number `lost content` prints for it, as in `--repaired '\begin{algorithmic}=3'`.
  A claim fails when that number is not the one lost, when nothing of that name was lost, and, for `algorithmic`, when fewer lines begin with `**Algorithm:**` than the source has algorithms.
  Everything else the check takes on trust, and its result says so: do not report it as fully checked, and copy its line `taken on trust as repaired by hand` into the README.
- The README names for each hand repair the file, the place in it, and the page of the PDF it was compared with.

## Judging a result

- A score just below a floor makes the floor the suspect: read the named part against the PDF before blaming the conversion.
  Words inside figures alone can push coverage just below it.
- A pass is not proof: a section that lost half its prose may still pass, and coverage alone never shows a lost section.
- The section measure reads what the prepass wrote, so an `\input` of a missing file shows only in the coverage.
  Text before the first section, other than title, authors and abstract, is not judged.
- `sections none judged` also comes from a source whose headings are made by its own command.
- A title or authors set by a style's own commands, such as `\icmltitle`, are lost, and so is an `\abstract{…}` command.
- Usual causes of a lost caption: `\captionof`, an `algorithm`, a second caption in one environment, and a table inside `\resizebox` or `\subfloat`.
- Coverage counts words of four or more letters, and is skipped, with a message, for scripts written without spaces between words.
- An unresolved key can differ from its entry only in upper and lower case: correct it in the prepared source.

## What the prepass repairs, and what stays lost

- A `.bbl`, which pandoc ignores, becomes a References list keyed by citation key, and wins over a `.bib`; without one named after the main file, the only `.bbl` is used, and with several none.
- `scripts/pandoc-prelude.tex` defines the markup of bibliography entries and elsarticle's front matter, except what the source defines itself, because pandoc keeps the first definition of a command.
  The form `\affiliation[a]{organization={…}}` prints its keys as text and loses the label that ties an author to it.
- Custom labels such as `\item[+]` are kept as bold text, and a `table*` becomes a `table`, whose caption pandoc keeps.
- A `description` list loses its options, with which pandoc would drop its terms; the lines of a `\makecell`, `\shortstack` or `\thead` are joined, since pandoc keeps only the last; an abstract before `\begin{document}` moves behind it.
- A figure stays a link to its file, often a PDF, in the form `![…](…)` or as HTML with `<img>` or `<embed>`.
- `\cref` and `\Cref` lose the prefix they print, such as "Figure".
- The llncs class loses the numbers and titles of theorems, `\institute` and `\keywords`, and references to the theorems print their labels; no check sees it.
