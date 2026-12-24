# Converting arXiv LaTeX source

Read this for Path A.
pandoc exits 0 with an empty stderr even when it has dropped parts of the paper.
So `scripts/latex_prepass.py` repairs the losses it knows of before pandoc runs, and `scripts/check_latex_conversion.py` measures what is left against the prepared source and the text of the arXiv PDF of the same version.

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
  Stop, show it, and offer converting the arXiv PDF of the same version, the second of those choices.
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
That is a paid upload the user has not been told of: before it, run Phase 1's credential check, stop on its message, and follow its rules "Before every upload" (cost estimate, consent for an unpublished work, wait above 100 pages).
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
| `captions` | a caption of the source, which it names, is on no figure or table of the markdown |

It also lists, without failing, missing words (those from short lines such as axis labels apart), citations pandoc dropped, and commands it skipped.

On every run, show the user the two coverage scores; the number and names of the sections other than the reference list, and the abstract, that were not judged; and say that title and authors were only tested for presence.
Record the same in the README.
Say which part of the paper a missing word or a skipped command comes from.
For a named section, abstract or caption, find it in `/tmp/doc-to-md/<repo-name>.tex` and say what the markdown lacks of it.

When every check passes, or the user has chosen to proceed:

```bash
git add <repo-name>.md && git commit -m "feat: convert LaTeX to markdown via pandoc"
```

## When a check fails

When the prepass exits 2 or the check exits 1, stop and show its output; never continue silently.
Offer the user two choices, and take neither on your own:

- proceed, and record in the README what the check reported as missing;
- convert the arXiv PDF of the same version, `/tmp/doc-to-md/<repo-name>-arxiv.pdf`, through Datalab ([datalab.md](datalab.md)), after Phase 1's credential check and its rules "Before every upload"; give the cost estimate with the choice.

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

## What the prepass repairs, and what stays lost

- A `.bbl`, which pandoc ignores, becomes a References list keyed by citation key, and wins over a `.bib`; without one named after the main file, the only `.bbl` is used, and with several none.
- `scripts/pandoc-prelude.tex` defines the markup of bibliography entries and elsarticle's front matter, except what the source defines itself, because pandoc keeps the first definition of a command.
  The form `\affiliation[a]{organization={…}}` prints its keys as text and loses the label that ties an author to it.
- Custom labels such as `\item[+]` are kept as bold text, and a `table*` becomes a `table`, whose caption pandoc keeps.
- A figure stays a link to its file, often a PDF.
- `\cref` and `\Cref` lose the prefix they print, such as "Figure".
