---
name: doc-to-md
description: Convert a scholarly reference (paper or book) from PDF or arXiv LaTeX source into a structured, modular markdown repository with indexed sections, README, and token counts.
argument-hint: <reference> [--pdf <path>...] [--workspace <name>] [--aggregate <path>] [--confirmed] [--converter datalab|marker]
disable-model-invocation: true
---

# doc-to-md: scholarly document to modular markdown

The result is a git repository of section files with an index and a README.
Below, `<repo>` stands for `~/projects/<workspace>/<repo-name>` and `<skill-dir>` for this skill's directory.

Read one conversion page, and the last only with `--aggregate`:

- Path A, arXiv LaTeX source: [references/arxiv-latex.md](references/arxiv-latex.md);
- Path B, PDF through Datalab: [references/datalab.md](references/datalab.md);
- Path B with `--converter marker`: [references/marker.md](references/marker.md);
- Phase 5 and its push in Phase 6: [references/aggregate.md](references/aggregate.md).

## Arguments

Parse `$ARGUMENTS` for:

- **Reference**: citation text, DOI, or arXiv identifier
- **PDF paths**: one or more local PDF files (main document, supplement)
- **Workspace**: target subdirectory name under `~/projects/`
- **Aggregate**: path to a subtree aggregate repository, to which the finished repository is added
- **Converter**: `datalab` (the default) or `marker`, for PDFs in Path B
- **Confirmed**: `--confirmed`, which `doc-to-md-cmd` passes after the user confirmed the citation, PDF paths, workspace and aggregate

If arguments are ambiguous or incomplete, ask the user before proceeding.

## Phase 1: input resolution

Extract title, authors, year, DOI and arXiv ID.
Name the repository in lowercase kebab-case, `short-title-or-author-year-descriptor`, such as `ventre-2023-one-model-fits-all`.

**Path.**
Take Path A when an arXiv ID is given or can be found from the DOI, otherwise Path B.
When the reference cites a published version and Path A converts its arXiv version, the two can differ: say which one will be converted, record both in the README, and proceed; this alone is no reason to wait.
When Path B needs a PDF and no path was given, ask for one.

**Converter.**
`marker` runs only when the invocation passes `--converter marker`.
Nothing else selects it, neither a missing credential nor a failed request or conversion: never switch to it on your own, because it can take hours on a CPU.

Whenever `datalab` will run, check for its credential before anything is created, and when the check fails, stop and show its message:

```bash
test -n "${DATALAB_API_KEY:-}" || test -s "${XDG_CONFIG_HOME:-$HOME/.config}/datalab/config.json" || {
  echo "doc-to-md: no Datalab credential, so this PDF cannot be converted. Set DATALAB_API_KEY or run: uvx --from 'datalab-python-sdk==0.17.0' datalab login. To convert locally instead, rerun with --converter marker." >&2
  exit 1
}
```

`datalab` uploads the document to a third party and bills the user's account per page.
Before every upload, a rerun and a fallback from Path A included:

- State the estimated cost: the page count (`qpdf --show-npages`) times the rate of the mode on the [pricing page](https://www.datalab.to/pricing).
- If the document is not a published work, such as a draft, a manuscript under review or an internal report, ask the user before uploading it.
  If they decline, stop, and tell them that rerunning with `--converter marker` converts it locally.
  A technical report that was issued with a number and that published work cites counts as published; ask when in doubt.
- If it has more than 100 pages in total, show the page count and the estimate, and wait for the user, also with `--confirmed`.

**Confirmation.**
Present the resolved inputs, the path, the converter for Path B and the target `<repo>`, and wait for the user.
With `--confirmed`, present them and proceed without waiting, unless the rules on an upload above require the user's answer.

## Phase 2: repository and conversion

Every binary file is tracked with `git-lfs`, which must be installed.

```bash
mkdir -p ~/projects/<workspace>/<repo-name> && cd ~/projects/<workspace>/<repo-name> && pwd
git init -b main && git commit --allow-empty -m "initial commit (empty)"
git lfs install --local
git lfs track '*.pdf' '*.jpeg' '*.jpg' '*.png' '*.eps' '*.gif' '*.webp' '*.tiff' '*.svg'
git add .gitattributes && git commit -m "chore: configure git-lfs for binary files"
```

Stop if `pwd` did not print the new directory: `git init` and the commits that follow act on whatever repository the shell is in.
Where shell state does not persist between tool calls, start every later command with `cd <repo> &&`.

Copy each local PDF, in Path A too, under a lowercase kebab-case name, `<first-author>-<year>-<title-fragment>.pdf`, with a suffix such as `-supplement` for a further one:

```bash
mkdir -p pdfs && cp "<original-path>" "pdfs/<first-author>-<year>-<title-fragment>.pdf"
git add pdfs/ && git commit -m "feat: add source PDFs"
```

Then follow the page of the path, and come back for Phase 3.
What a conversion lost or changed may be repaired by hand from the PDF: commit the converter's output first, then the repairs in their own commit, each compared with the PDF.
The README names for each repair the file, the place in it and the PDF's page.

## Phase 3: splitting

List the headings with their line numbers:

```bash
rg -n '^#{1,6} ' <source>.md
```

- Books: one file per chapter, `chapters/NN-chapter-title.md`; use `chapters/` for `sections/` everywhere below.
- Papers: one file per major section, `sections/NN-section-title.md`.
- Abstract, preface and acknowledgments go to `00-front-matter.md`; references, appendices and index to the last numbered files.

Write `scripts/split-sections.py` for this document.
It splits the monolithic file at the line numbers found, and in each file:

- makes the top heading h1 and shifts the others with it, changing only the `#` prefix of heading lines;
- rewrites each image link, `![...](<file>)` and the `src` of `<img>` and `<embed>` alike, to `../<image-dir>/<file>`, where `<image-dir>` is the folder that holds the monolithic markdown and its figures.

Do not pass the text through a pandoc markdown round trip, which rewrites escapes, tables and math throughout.

```bash
python3 scripts/split-sections.py
git add scripts/ sections/ && git commit -m "feat: split into modular section files"
```

Verify that no file is empty, that all content of the source is accounted for, and that every image link resolves; the number of links printed must fit the paper's figures:

```bash
python3 <skill-dir>/scripts/check_image_links.py sections/*.md
```

## Phase 4: README and index

Count the tokens of each file with tiktoken's `cl100k_base`; `uv run --no-project --with tiktoken python3` supplies tiktoken.

`README.md` holds, in this order:

1. the title as h1;
2. the authors and the formatted citation;
3. the source:
   - DOI or arXiv link;
   - how it was converted (pandoc from LaTeX, Datalab hosted convert with its mode, marker from PDF), with any fallback;
   - when an arXiv and a published version both exist, which was converted and the identifier of the other;
   - for a conversion from LaTeX, also what `references/arxiv-latex.md` says to record;
4. a table of the files with a brief description and the token count of each;
5. the total token count;
6. an outline of the major sections and key subsections of each file.

`sections/00-index.md` holds the title as h1 and a table with one line of description per file.

```bash
git add README.md sections/00-index.md && git commit -m "docs: add README and section index"
```

Before presenting the result, check also that:

- mathematical notation survived, inline `$...$` and display `$$...$$`;
- `git lfs ls-files` lists every binary file;
- the original PDFs are in `pdfs/`;
- `.venv/` and `__pycache__/` are ignored if a uv project was created.

Report the output of `tree --du -ah` and any quality issue to the user.

## Phase 5: aggregate (local)

Only with `--aggregate`: follow "Add to the aggregate" in `references/aggregate.md`.
It is all local and needs no approval.

## Phase 6: publish, transfer, and notify

Every command in this phase except the notification changes GitHub or prepares a push to it.
Show the user the repository to be created, with its owner and visibility, and each push, those to a default branch included, and wait for explicit confirmation before running any of them.
`--confirmed` does not cover them, and a permission prompt of the harness does not replace asking.
The ntfy notification fires first so the user sees a summary of completed local work before the question arrives.

```bash
ntfy-send "doc-to-md: <repo-name> complete"
```

### Create GitHub repository

```bash
cd ~/projects/<workspace>/<repo-name> && gh repo create <owner>/<repo-name> --private --push -r github -s .
```

`<owner>` is the account `gh` is signed in with, `gh api user --jq .login`, unless the user names another account or an organization.
`-r github` names the remote `github`, the name the push of the aggregate also uses.

With `--aggregate`, continue with "Publish the aggregate" in `references/aggregate.md`, under the same confirmation.
