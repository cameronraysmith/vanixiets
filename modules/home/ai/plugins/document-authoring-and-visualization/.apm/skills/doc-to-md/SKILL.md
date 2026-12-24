---
name: doc-to-md
description: Convert a scholarly reference (paper or book) from PDF or arXiv LaTeX source into a structured, modular markdown repository with indexed sections, README, and token counts.
argument-hint: <reference> [--pdf <path>...] [--workspace <name>] [--aggregate <path>] [--confirmed] [--converter datalab|marker]
disable-model-invocation: true
---

# doc-to-md: scholarly document to modular markdown

Convert a scholarly reference into a git-initialized repository of well-organized markdown files.
Accepts a bibliographic citation plus local PDF path(s), producing modular section files, a TOC index, and a README with token counts.

## Arguments

Parse `$ARGUMENTS` for:

- **Reference**: citation text, DOI, or arXiv identifier
- **PDF paths**: one or more local PDF files (main document, supplement)
- **Workspace**: target subdirectory name under `~/projects/` (`~/projects/<workspace>/`)
- **Aggregate**: path to a subtree aggregate repository (e.g. `~/projects/<workspace>/<aggregate-repo-name>`).
  When provided, the completed repo is added as a subtree to the aggregate from its local path in Phase 5, before Phase 6 publishes both to GitHub.
- **Converter**: `datalab` (the default) or `marker`, the tool that converts PDFs in Path B.
  `marker` runs only when the invocation passes `--converter marker`; nothing else selects it.
- **Confirmed**: `--confirmed`, which doc-to-md-cmd passes after the user confirmed the citation, PDF paths, workspace and aggregate.
  It skips the confirmation at the end of Phase 1, as described there.

If arguments are ambiguous or incomplete, ask the user to clarify before proceeding.

## Phase 1: input resolution

Extract from the reference: title, authors, year, DOI and/or arXiv ID.

Derive the repo name in lowercase kebab-case as `short-title-or-author-year-descriptor`.
Examples: `effective-theories-in-physics`, `arruda-2025-compositional-amortized-inference`, `ventre-2023-one-model-fits-all`.

Check for arXiv preprint availability.
If an arXiv ID is provided or discoverable from the DOI, Path A (LaTeX source) is available and is the first choice.
Otherwise, use Path B (PDF-only).
When the reference cites a published version, such as a journal DOI, and Path A converts its arXiv version, the two can differ.
Say which version will be converted when presenting the inputs, record both in the README (Phase 4), and proceed: this alone is no reason to wait for the user.

For Path B, the converter is `datalab` unless the invocation passes `--converter marker`.
`datalab` sends the PDF to Datalab's hosted convert API (datalab.to) and returns in well under a minute for a paper; `marker` runs the same model family locally and can take hours on CPU.
Datalab needs a credential, so check for one before anything is created whenever Path B will run with `datalab`:

```bash
test -n "${DATALAB_API_KEY:-}" || test -s "${XDG_CONFIG_HOME:-$HOME/.config}/datalab/config.json" || {
  echo "doc-to-md: no Datalab credential, so this PDF cannot be converted. Set DATALAB_API_KEY or run: uvx --from 'datalab-python-sdk==0.17.0' datalab login. To convert locally instead, rerun with --converter marker." >&2
  exit 1
}
```

When the check fails, stop and show its message: never switch to `marker` on your own.
`datalab` uploads the document to a third party and bills the user's Datalab account per page ([pricing](https://www.datalab.to/pricing)).
Estimate the cost as the page count (`qpdf --show-npages`) times the per-page rate of the mode on the pricing page, and state that estimate when presenting the inputs.
If the document is not a published work, such as a draft, a manuscript under review or an internal report, ask the user before uploading it.
If they decline, stop, and tell them that rerunning with `--converter marker` converts it locally.

When Path B needs a PDF and no path was given, ask the user for one; `/doc-to-md-cmd` finds PDFs with `find-reference-pdf` before invoking this skill.

Present the resolved inputs, chosen pathway, the converter for Path B, and target path `~/projects/<workspace>/<repo-name>/` to the user for confirmation before proceeding.
With `--confirmed`, present them and proceed without waiting, unless Phase 1 found one of these:

- a document that is not published and whose upload needs the user's consent;
- a Datalab conversion of more than 100 pages in total, for which show the page count and the cost estimate above and wait.

### Prerequisites

`git-lfs` must be installed and available on `PATH`.
All binary file types used in scholarly documents are tracked via git-lfs to keep repository sizes manageable and avoid GitHub's 100 MB file size limit.
The comprehensive tracking list covers: `*.pdf`, `*.jpeg`, `*.jpg`, `*.png`, `*.eps`, `*.gif`, `*.webp`, `*.tiff`, `*.svg`.

## Phase 2a: arXiv LaTeX pathway

When arXiv LaTeX source is available, download and convert.

### Initialize repo

```bash
mkdir -p ~/projects/<workspace>/<repo-name> && cd ~/projects/<workspace>/<repo-name> && pwd
git init -b main && git commit --allow-empty -m "initial commit (empty)"
git lfs install --local
cat > .gitattributes << 'GITATTR'
*.pdf filter=lfs diff=lfs merge=lfs -text
*.jpeg filter=lfs diff=lfs merge=lfs -text
*.jpg filter=lfs diff=lfs merge=lfs -text
*.png filter=lfs diff=lfs merge=lfs -text
*.eps filter=lfs diff=lfs merge=lfs -text
*.gif filter=lfs diff=lfs merge=lfs -text
*.webp filter=lfs diff=lfs merge=lfs -text
*.tiff filter=lfs diff=lfs merge=lfs -text
*.svg filter=lfs diff=lfs merge=lfs -text
GITATTR
git add .gitattributes && git commit -m "chore: configure git-lfs for binary files"
```

Stop if `pwd` did not print the new directory: `git init` and the commits that follow act on whatever repository the shell is in.
Where shell state does not persist between tool calls, start every later command with `cd ~/projects/<workspace>/<repo-name> &&`.

### Download LaTeX source

Take the latest version number `<N>` from the abstract page `https://arxiv.org/abs/<arxiv-id>`, and download the source and the PDF of that one version, so that the completeness check below compares like with like.

```bash
curl -L "https://arxiv.org/e-print/<arxiv-id>v<N>" -o arxiv-source.tar.gz
mkdir -p latex && tar -xzf arxiv-source.tar.gz -C latex/
rm arxiv-source.tar.gz
mkdir -p /tmp/doc-to-md && curl -L "https://arxiv.org/pdf/<arxiv-id>v<N>" -o /tmp/doc-to-md/<repo-name>-arxiv.pdf
git add latex/ && git commit -m "feat: add arXiv LaTeX source"
```

### Convert LaTeX to markdown

Identify the main `.tex` file (the one containing `\documentclass` or `\begin{document}`).
pandoc ignores a `.bbl` and drops parts of a source without an error, so prepare the source first:

```bash
mkdir -p /tmp/doc-to-md
(cd latex && python3 <skill-dir>/scripts/latex_prepass.py --prelude <skill-dir>/scripts/pandoc-prelude.tex <main>.tex > /tmp/doc-to-md/<repo-name>.tex); echo "prepass=$?"
```

`latex_prepass.py` inlines every `\input` and `\include`, and turns the bibliography of a `.bbl` beside the main file, which wins over a `.bib`, into a References list keyed by citation key.
It puts first the definitions in `pandoc-prelude.tex` of what pandoc would otherwise drop, except any the source defines itself: the markup bibliography styles put inside entries (`\bibinfo`, `\newblock`, `\urlprefix` and others) and elsarticle's front matter (`\ead`, `\affiliation`, `\tnotetext` and others).
It also keeps custom list labels such as `\item[+]` and the captions of `table*`, and prints `latex_prepass: repaired …` and then `latex_prepass: bibliography=<bbl|bib|biblatex|none> citations=<n> …`.
With `prepass=2` the source cites but ships no bibliography pandoc can use: stop before converting, and offer the choices under "When a check fails" below.
With `prepass=3` the source opens a group it never closes, and the message shows where: stop before converting, show it, and offer converting the arXiv PDF of the same version through Datalab as in Path B, the second choice below.
With `bibliography=bib`, add `--citeproc` to the pandoc command, which then renders the citations and the list from the `.bib`.

```bash
(cd latex && pandoc /tmp/doc-to-md/<repo-name>.tex -o ../<repo-name>.md \
  --wrap=none --standalone --from=latex --to=markdown --verbose 2> /tmp/doc-to-md/<repo-name>.pandoc.log); echo "pandoc=$?"
pdftotext /tmp/doc-to-md/<repo-name>-arxiv.pdf /tmp/doc-to-md/<repo-name>-arxiv.txt
python3 <skill-dir>/scripts/check_latex_conversion.py --markdown <repo-name>.md \
  --pandoc-log /tmp/doc-to-md/<repo-name>.pandoc.log --pdf-text /tmp/doc-to-md/<repo-name>-arxiv.txt \
  --source /tmp/doc-to-md/<repo-name>.tex
```

The check prints, whatever its result:

- `citations cited=<n> entries=<n> unresolved=<keys>`, failing when a cited key has no entry;
- `coverage distinct=<share> recall=<share> …`, two measures of how much of the PDF's text the markdown holds, failing when either is below the floor of 0.85;
- `front matter title=<present|absent> authors=<present|absent>`, failing when the markdown's metadata lacks either;
- `abstract judged share=<share> …`, or `abstract not judged: <why>`, failing when the metadata's abstract holds less than 0.5 of the source's;
- `sections judged=<n> … below=<n>: …`, the share of each source section's prose that the markdown holds, failing for a section below the floor of 0.5, which it names, and, as `sections none judged`, when no section could be scored;
- `sections not judged=<n> share-of-source=<share> …`, the sections with too little prose to score, failing when they are more than a quarter of the source;
- `captions source=<n> markdown=<n> lost=<n>: …`, failing when a caption of the source is on no figure or table of the markdown, and naming each;
- the words the markdown lacks, with the misses from short lines such as axis labels in a group of their own, the citations pandoc dropped and the commands it skipped.

On every run, show the user the two coverage scores; when any section other than the reference list, or the abstract, is not judged, their number and names; and say that the title and authors are only tested for presence, not judged.
The check requires all four arguments, so that no measure is left out unnoticed.
`references/arxiv-latex.md` says what each measure counts and what the check leaves out of the PDF's text.
When the failure is in the list of skipped commands or missing words, say which part of the paper they come from.
When it names a section, the abstract or a caption, find it in the prepared source `/tmp/doc-to-md/<repo-name>.tex`, and say what the markdown lacks of it.

#### When a check fails

When the prepass exits 2 or the check exits 1, stop and show its output; never continue silently.
Offer the user two choices, and take neither on your own:

- proceed, and record in the README what the check reported as missing, beside what Phase 4 records of every LaTeX conversion;
- convert the arXiv PDF of the same version, `/tmp/doc-to-md/<repo-name>-arxiv.pdf`, through Datalab as in Path B, after Phase 1's credential check.

Marker is used only when the user asks for it with `--converter marker`.

```bash
git add <repo-name>.md && git commit -m "feat: convert LaTeX to markdown via pandoc"
```

If pandoc fails on complex LaTeX (custom macros, missing packages), the next step is converting the PDF through Datalab as in Path B, never marker.
Run Phase 1's credential check first, and stop on its message.
Note the fallback in the README if this occurs.

### Copy local PDF

If a local PDF was also provided, rename to lowercase kebab-case on copy (see Path B for naming convention):

```bash
mkdir -p pdfs && cp "<pdf-path>" "pdfs/<first-author>-<year>-<title-fragment>.pdf"
git add pdfs/ && git commit -m "feat: add source PDF"
```

## Phase 2b: PDF-only pathway

When only PDF(s) are available, convert them with the converter resolved in Phase 1.

### Initialize repo

```bash
mkdir -p ~/projects/<workspace>/<repo-name> && cd ~/projects/<workspace>/<repo-name> && pwd
git init -b main && git commit --allow-empty -m "initial commit (empty)"
git lfs install --local
cat > .gitattributes << 'GITATTR'
*.pdf filter=lfs diff=lfs merge=lfs -text
*.jpeg filter=lfs diff=lfs merge=lfs -text
*.jpg filter=lfs diff=lfs merge=lfs -text
*.png filter=lfs diff=lfs merge=lfs -text
*.eps filter=lfs diff=lfs merge=lfs -text
*.gif filter=lfs diff=lfs merge=lfs -text
*.webp filter=lfs diff=lfs merge=lfs -text
*.tiff filter=lfs diff=lfs merge=lfs -text
*.svg filter=lfs diff=lfs merge=lfs -text
GITATTR
git add .gitattributes && git commit -m "chore: configure git-lfs for binary files"
```

Stop if `pwd` did not print the new directory: `git init` and the commits that follow act on whatever repository the shell is in.
Where shell state does not persist between tool calls, start every later command with `cd ~/projects/<workspace>/<repo-name> &&`.

### Copy and rename source PDFs

Rename PDFs to lowercase kebab-case on copy: `<first-author>-<year>-<title-fragment>.pdf`.
For multiple PDFs from the same reference, append a disambiguating suffix like `-supplement`.
Example: `gorin-2022-rna-velocity-unraveled.pdf` and `gorin-2022-rna-velocity-unraveled-supplement.pdf`.

```bash
mkdir -p pdfs
cp "<original-path>" "pdfs/<first-author>-<year>-<title-fragment>.pdf"
git add pdfs/ && git commit -m "feat: add source PDFs"
```

### Convert through Datalab

Follow "Convert PDFs with marker" below in place of this section only when the invocation passed `--converter marker`.

One request converts one file, so when the reference has more than one PDF, merge them first, main document first, into `/tmp/doc-to-md/<repo-name>.pdf`, outside the repository.
The single markdown file that comes back then reads as one document, main text followed by supplement, and Phase 3 splits it like any other.

```bash
mkdir -p /tmp/doc-to-md
qpdf --show-npages pdfs/<main>.pdf; qpdf --show-npages pdfs/<supplement>.pdf
qpdf --empty --pages pdfs/<main>.pdf pdfs/<supplement>.pdf -- /tmp/doc-to-md/<repo-name>.pdf; echo "merge=$?"
qpdf --check /tmp/doc-to-md/<repo-name>.pdf >/dev/null; echo "check=$?"
qpdf --show-npages /tmp/doc-to-md/<repo-name>.pdf
```

`merge=3` means `qpdf` repaired a defect in an input and still wrote the output; `merge=2` is a failure.
The merge is good when `qpdf --check` on the output exits 0 and its page count is the sum of the inputs'.
With a single PDF, skip the merge.
Below, `<input>` stands for the file that is converted: `/tmp/doc-to-md/<repo-name>.pdf` after a merge, `pdfs/<main>.pdf` for a single PDF.

```bash
uvx --from 'datalab-python-sdk==0.17.0' datalab convert <input> \
  --mode balanced --disable_image_captions --format markdown,json --max_polls 1800 -o ./
```

The CLI writes `./<stem>/<stem>.md`, `<stem>.json`, the extracted figures as `<hash>_img.jpg`, `<stem>.metadata.json`, and a `.datalab-output` marker file, where `<stem>` is the file name of `<input>` without `.pdf`: `<repo-name>` for a merged file.
Each flag is there for a reason:

- `--mode balanced` is stated because the CLI's own default is `fast`.
  `accurate` rewrites the text inside figures and can emit a long run of invented panel entries, so use it only when `balanced` garbles a table or a scanned page, and run the repetition check below on its output.
- `--disable_image_captions` asks the service not to write a description of each figure into the text.
  It reduces them without removing them, and the step below removes the rest.
- `--format markdown,json` adds the JSON output, whose Figure blocks say which paragraphs of the markdown the service produced from each image.
- `--max_polls 1800` raises the wait from the default of 300 one-second polls, which a book can exceed.

Do not pass `--paginate`, which puts page separators into the text that Phase 3 would have to remove.
Page headers and footers are dropped by default.

After each image link the markdown carries paragraphs produced from the image itself: the labels printed inside the figure and model-written descriptions of it, neither of which is the paper's prose.
Remove them, then delete the JSON, which is not committed:

```bash
python3 <skill-dir>/scripts/strip_figure_text.py <stem>/<stem>.md <stem>/<stem>.json
rm <stem>/<stem>.json
```

The script keeps each image link and the paper's own caption and prints `removed=<n> unmatched=<m>`.
`removed=0 unmatched=0` is a normal result: the service wrote no text from the figures.
When `unmatched` is not 0, some figure's paragraphs did not follow its image link as the JSON describes, and the script left them: read the text after each image link and delete what the PDF does not contain as running text.

Check the result before committing it:

```bash
md=<stem>/<stem>.md
jq '.failed_pages' <stem>/<stem>.metadata.json
wc -w < "$md"; pdftotext <input> - | wc -w
rg -c '^\$\$' "$md"
rg -v '^\s*$' "$md" | sort | uniq -c | sort -rn | head -5
```

`failed_pages` must be `[]`.
The two word counts differ by a few percent in either direction, because equations become LaTeX and the text inside figures is removed; a markdown count more than a tenth below `pdftotext`'s means pages were dropped.
Display equations appear as `$$...$$` and inline math as `$...$`, so a math-heavy paper with a count of zero was not converted properly.
In the last command, a line of prose repeated dozens of times is invented content: rerun in `balanced` if it came from `accurate`, and report it to the user if it came from `balanced`.

```bash
rm <stem>/.datalab-output
git add <stem>/ && git commit -m "feat: convert PDFs via Datalab"
```

If the request fails, report the error to the user, with the request id and check URL when the CLI printed them, and stop: never switch to `marker` on your own.
The user may rerun with `--converter marker` to convert locally.
Path B ends here for `datalab`; continue with Phase 3.
Without the uv project that the marker steps create, run Phase 4's token counting with `uv run --no-project --with tiktoken python3`.

### Convert PDFs with marker

Only when the invocation passed `--converter marker`, follow `references/marker.md` in place of "Convert through Datalab", then continue with Phase 3.

## Phase 3: structure analysis and splitting

### Analyze heading structure

List the headings of the monolithic markdown with their line numbers to identify section boundaries:

```bash
rg -n '^#{1,6} ' <source>.md
```

### Determine split strategy

- **Books**: split by chapter into `chapters/` directory, files named `NN-chapter-title.md`
- **Papers**: split by major section into `sections/` directory, files named `NN-section-title.md`
- **Front matter** (abstract, preface, acknowledgments): `00-front-matter.md`
- **Back matter** (references, appendices, index): last numbered file or separate `NN-back-matter.md`

### Generate and run the split script

Dynamically create `scripts/split-sections.py` (or `split-chapters.py`) tailored to the document.
The script should:

1. Read the monolithic markdown file
2. Split at heading boundaries identified by line number ranges from the analysis above
3. Normalize heading levels so the top-level section in each file is h1, subsections are h2, etc., by changing only the `#` prefix of heading lines
4. Rewrite each image link from `![...](<file>)` to `![...](../<image-dir>/<file>)`, where `<image-dir>` is the folder that holds the monolithic markdown and its figures, so the link resolves from the section file
5. Write each section to its numbered file

Do not pass the text through a pandoc markdown round trip, which rewrites escapes, tables and math throughout.

```bash
mkdir -p scripts
# (write the generated script to scripts/split-sections.py)
python3 scripts/split-sections.py
git add scripts/ sections/ && git commit -m "feat: split into modular section files"
```

Use `chapters/` in place of `sections/` for books, here and in Phase 4.
Verify no empty files were produced and that all content from the source is accounted for.
Verify that every image link resolves:

```bash
cd sections && rg -o --no-filename '!\[[^]]*\]\(([^)]*)\)' -r '$1' *.md | sort -u | while read -r f; do test -f "$f" || echo "missing: $f"; done
```

## Phase 4: README and index

### Token counting

Count tokens per file using tiktoken with cl100k_base encoding:

```python
import tiktoken
enc = tiktoken.get_encoding("cl100k_base")
token_count = len(enc.encode(text))
```

If tiktoken is not available, use `ttok` from the command line:

```bash
cat <file>.md | ttok
```

### README.md structure

1. Document title as h1
2. Authors and formatted citation
3. Source information: DOI/arXiv link, conversion method (pandoc from LaTeX / Datalab hosted convert with its mode / marker from PDF), and, when an arXiv version and a published version both exist, which one was converted and the identifier of the other; for a conversion from LaTeX, also the two coverage scores, the number and names of the sections and the abstract the check did not judge, when any, and that the title and authors were only tested for presence
4. Files table: filename, brief description, token count
5. Total token count across all section files
6. Contents: hierarchical outline showing major sections and key subsections from each file

### 00-index.md structure

Document title as h1, then a table mapping each numbered file to a one-line description.
Write it to `sections/00-index.md`.

```bash
git add README.md sections/00-index.md && git commit -m "docs: add README and section index"
```

## Verification checklist

Before presenting results to the user, verify:

- All section files are properly numbered and named in lowercase kebab-case
- 00-index.md lists every file with a description
- README.md has accurate token counts and a contents outline
- No empty section files exist
- Heading levels are normalized within each file
- Image links in section files resolve to files in the repository
- Mathematical notation is preserved (inline `$...$`, display `$$...$$`)
- Git history has atomic commits for each phase
- `.venv/` and `__pycache__/` are gitignored (if uv project was created)
- Original PDF(s) are preserved in `pdfs/`
- Git LFS is active (`git lfs ls-files` lists all binary files; `.gitattributes` contains filter/diff/merge entries)

Report the final `tree --du -ah` output and any quality issues to the user.

## Phase 5: aggregate integration (local)

When `--aggregate` is provided, add the new repo to the subtree aggregate repository and update its README.
All operations in this phase are local and require no user approval.
Skip this phase if no aggregate path was specified.

### Add subtree to aggregate

Fetch from the local repo path rather than GitHub so the subtree add completes without requiring the individual repo to be published first.
The LFS smudge filter must be skipped during subtree add to prevent pointer/blob mismatches in the working tree.

```bash
cd <aggregate-path>
export GIT_LFS_SKIP_SMUDGE=1
git remote add <repo-name> ~/projects/<workspace>/<repo-name> 2>/dev/null || true
git fetch <repo-name> main
git update-index -q --refresh
git subtree add --prefix=<repo-name> <repo-name> main -m "subtree: add <repo-name>"
unset GIT_LFS_SKIP_SMUDGE
```

### Update aggregate README

The aggregate's `README.md` organizes all constituent repos into topical categories, each with a section heading, a brief description, and a table of directory-to-reference mappings.

Read the existing `README.md` to understand the current categories and their scope.
Determine where the new repo belongs by considering the document's subject matter against the existing categories.
Three outcomes are possible:

- The new repo fits an existing category.
  Add a row to that category's table, maintaining chronological order by year within the table.
- The new repo does not fit any existing category.
  Create a new section with a heading, a one-to-two sentence description, and a table containing the new entry.
  Place the new section in a logical position relative to existing sections.
- Adding the new repo reveals that an existing repo would be better placed in a different category.
  Move the entry between tables.
  This should be rare; prefer the simplest change that maintains coherent categories.

Each table row follows the format:

```markdown
| `<repo-name>` | Authors (Year). Title. |
```

Commit the README update separately from the subtree add:

```bash
cd <aggregate-path>
git add README.md && git commit -m "docs: add <repo-name> to README"
```

## Phase 6: publish, transfer, and notify

Every command in this phase except the notification changes GitHub or prepares a push to it.
Show the user the repository to be created, with its owner and visibility, and each push, those to a default branch included, and wait for explicit confirmation before running any of them; `--confirmed` does not cover them, and a permission prompt of the harness does not replace asking.
The ntfy notification fires first so the user sees a summary of completed local work before the question arrives.

```bash
ntfy-send "doc-to-md: <repo-name> complete"
```

### Create GitHub repository

```bash
cd ~/projects/<workspace>/<repo-name> && gh repo create <owner>/<repo-name> --private --push -r github -s .
```

`<owner>` is the account `gh` is signed in with, `gh api user --jq .login`, unless the user names another account or an organization.
`-r github` names the remote `github`, the name the push of the aggregate below also uses.

### Update subtree remote and transfer LFS

After the individual repo exists on GitHub, update the subtree remote in the aggregate from the local path to the GitHub URL for future `git subtree pull` and `git subtree push` operations.

GitHub's server-side GH008 pre-receive hook rejects pushes containing LFS pointer references when the corresponding LFS objects are not yet in the target repo's LFS storage.
LFS objects must be transferred before pushing the aggregate's refs.

```bash
cd <aggregate-path>
git remote set-url <repo-name> "https://github.com/<owner>/<repo-name>.git"

cd ~/projects/<workspace>/<repo-name>
git remote add aggregate "https://github.com/<owner>/<aggregate-repo-name>.git" 2>/dev/null || true
git lfs push aggregate --all

cd <aggregate-path>
git push github main
```

### Verify

```bash
cd <aggregate-path>
git lfs ls-files --include="<repo-name>/**" | wc -l
```
