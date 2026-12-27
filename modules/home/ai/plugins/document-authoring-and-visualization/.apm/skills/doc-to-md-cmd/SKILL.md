---
name: doc-to-md-cmd
description: >-
  Session-priming skill for batch construction of /doc-to-md invocations.
  Invoke once at session start, then provide citations, with or without
  PDF paths, to get formatted commands copied to clipboard; the PDFs are
  found with find-reference-pdf when no path is given.
---

# doc-to-md-cmd

Format `/doc-to-md` skill invocations from citations, finding each reference's PDF with `find-reference-pdf` when the user gives no path, and copy each to the system clipboard.

## Behavior

This skill primes the session for batch command construction.
After invocation, confirm readiness and wait for inputs.
The user will provide repeated inputs, each a citation string optionally followed by one or more PDF file paths.
For each input:

1. Use the PDF paths the user gave; when there are none, find them as described in "Finding the PDF".
2. Show the user the citation, the PDF paths and the defaults below, and wait for confirmation.
3. Construct the `/doc-to-md` invocation with `--confirmed`, copy it to the system clipboard, confirm with "On your clipboard.", and wait for the next input.

## Defaults

The workspace defaults to `modeling-workspace` unless the user specifies otherwise.
The aggregate defaults to `~/projects/modeling-workspace/modeling-references` unless the user specifies otherwise.
No converter is passed by default, so `/doc-to-md` converts PDFs through Datalab's hosted API, and stops when no Datalab credential exists.
Append `--converter marker` only when the user asks for local marker conversion; a missing credential or a failed request is not such a request.
Each override persists for the remainder of the session once changed.

## Finding the PDF

Take from the citation the first author's surname as printed, the year and the title, and run:

```bash
find-reference-pdf --author '<surname>' --year <year> --title '<title>'
```

Inside each single-quoted argument, write a `'` as `'\''`.
The finder prints one tab-separated record per line on stdout, and its exit status says what it found:

| exit | meaning | records |
|---|---|---|
| 0 | one file matches exactly | `main`, then any `supplement` |
| 1 | no file matches | `weak`, then any `supplement` |
| 2 | several files match exactly, or one or more possibly match | `candidate`, then any `supplement` |
| 3 | no usable library root, or the search failed | none |
| 64 | usage error | none |

The fields of each record, in order:

```text
main pages provenance year path
candidate pages provenance year path
supplement main-path path
weak share year path
```

`provenance` is `arxiv` when page 1 carries an arXiv identifier, `other` when it does not, and `unreadable` when page 1 could not be read.
`year` is the year in the file name, or `noyear` when the name has none.
`main-path` is the path of the `main` or `candidate` record the supplement belongs to, or `-` when it belongs to none.
`share` is the fraction of the shorter title's words that the file's title shares.

An exact match has the surname, no year other than the one asked for, and the title: either the same title, or one of the two titles begins with the whole of the other.
Only when there is no exact match does the finder report possible matches.
Possible matches are files whose title matches in that way but whose year differs, and files of any year whose title and the asked one share every word of the shorter, in any order.
Titles that are not the same need at least four words in the shorter one to match in either way.
Candidates of another year come last, and a `weak` file is at most one year from the year asked for.

What to do with each exit status:

- 0: the PDF paths are the `main` path, then each `supplement` path whose `main-path` is that path.
- 2: show every `candidate` with its page count, provenance and year, and ask the user which one to convert, even when there is only one; never choose yourself.
  Say so when a candidate's year is not the citation's: the preprint, conference and journal versions of one work can carry different years.
  A published version and its arXiv preprint often both match, the preprint with provenance `arxiv`.
- 1: show the `weak` records, if any, and ask the user for the PDF paths.
- 3, 64, or no `find-reference-pdf` on `PATH` (`command -v find-reference-pdf` fails): ask the user for the PDF paths.
  For 3, show the finder's message, which names the ways to set the library root.

## Command construction

The output is a single-line string with this structure:

```
/doc-to-md <citation> --pdf '<path1>' ['<path2>' ...] --workspace <workspace> --aggregate <aggregate-path> --confirmed [--converter marker]
```

Wrap each PDF path in single quotes to handle spaces.
Place `--pdf` before the path list, `--workspace` next, then `--aggregate`, then `--confirmed`, and `--converter` last when present.
Strip trailing arXiv references (e.g., `arXiv:2404.12484`, `arXiv:https://arxiv.org/abs/...`) from citations when a DOI is already present, since `/doc-to-md` resolves arXiv sources via DOI.
Preserve the citation string exactly as provided otherwise.

If the user provides PDF paths without quotes, add single quotes in the output.
If the user provides PDF paths already quoted, preserve them as single-quoted in the output.

## Clipboard

Copy via Bash:

```bash
echo "<constructed-command>" | cb copy
```

## Example

User provides:

```
Cao Z, Grima R. Analytical distributions for detailed models of
stochastic gene expression in eukaryotic cells. Proc Natl Acad Sci
U S A. 2020;117: 4682-4692. doi:10.1073/pnas.1910888117

'/path/to/library/C/Cao and Grima 2020 - Analytical distributions.pdf'
'/path/to/library/C/Cao and Grima 2020 - Analytical distributions-supplement.pdf'
```

Clipboard output:

```
/doc-to-md Cao Z, Grima R. Analytical distributions for detailed models of stochastic gene expression in eukaryotic cells. Proc Natl Acad Sci U S A. 2020;117: 4682-4692. doi:10.1073/pnas.1910888117 --pdf '/path/to/library/C/Cao and Grima 2020 - Analytical distributions.pdf' '/path/to/library/C/Cao and Grima 2020 - Analytical distributions-supplement.pdf' --workspace modeling-workspace --aggregate ~/projects/modeling-workspace/modeling-references --confirmed
```
