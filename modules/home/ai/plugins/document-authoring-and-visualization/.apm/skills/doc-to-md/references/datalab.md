# Converting PDFs through Datalab

Read this for Path B, unless the invocation passed `--converter marker`, and when Path A falls back to the PDF.
Before the upload, Phase 1's credential check has to have passed and its rules "Before every upload" have to be met: the cost estimate, consent for an unpublished work, and the wait above 100 pages.

Contents: merge several PDFs, convert, remove the text made from figures, check the figures, check and commit, repairing and rerunning.

## Merge several PDFs

One request converts one file, so merge a paper and its supplement first, main document first, outside the repository:

```bash
mkdir -p /tmp/doc-to-md
qpdf --empty --pages pdfs/<main>.pdf pdfs/<supplement>.pdf -- /tmp/doc-to-md/<repo-name>.pdf; echo "merge=$?"
qpdf --check /tmp/doc-to-md/<repo-name>.pdf >/dev/null; echo "check=$?"
for f in pdfs/<main>.pdf pdfs/<supplement>.pdf /tmp/doc-to-md/<repo-name>.pdf; do qpdf --show-npages "$f"; done
```

`merge=3` means `qpdf` repaired a defect in an input and still wrote the output; `merge=2` is a failure.
The merge is good when `check=0` and its page count is the sum of the inputs'.

Below, `<input>` is the merged file, or `pdfs/<main>.pdf` for a single PDF, and `<stem>` its name without `.pdf`.

## Convert

```bash
uvx --from 'datalab-python-sdk==0.17.0' datalab convert <input> \
  --mode balanced --disable_image_captions --format markdown,json --max_polls 1800 -o ./
```

It writes `<stem>/` with `<stem>.md`, `<stem>.json`, `<stem>.metadata.json`, the figures as `<hash>_img.jpg`, and a marker file `.datalab-output`.

- `--mode balanced`: the CLI's own default is `fast`.
  `accurate` rewrites the text inside figures and can emit a long run of invented panel entries; it is only for a rerun (see "Repairing and rerunning").
- `--disable_image_captions` reduces the descriptions the service writes of each figure, without removing them all.
- The JSON says which paragraphs came from an image, and where on its page each figure stands; the next two steps need it.
- `--max_polls 1800`: a book can exceed the default of 300 one-second polls.
- Do not pass `--paginate`, whose page separators Phase 3 would have to remove.

If the request fails, report the error, with the request id and check URL when the CLI printed them, and stop.
The user may rerun with `--converter marker`.

## Remove the text made from figures

After each image link stand paragraphs made from the image: labels printed inside the figure and model-written descriptions, neither of which is the paper's prose.
Remove them:

```bash
python3 <skill-dir>/scripts/strip_figure_text.py <stem>/<stem>.md <stem>/<stem>.json; echo "strip=$?"
```

The script keeps each image link and the paper's caption, and prints `removed=<n> unmatched=<m>`; two zeros are a normal result.
`strip=1` with that line means that `unmatched` is not 0 and some of these paragraphs are left: read the text after each image link and delete what the PDF does not contain as running text.
Without that line the script failed: keep the JSON and find out why.

An invented description can also stand where there is no image link, and the script does not see it.

The JSON is not committed, but getting it back takes another conversion, which can be billed.
Keep git from adding it, and delete it only when the text is stripped and the figures are checked:

```bash
mkdir -p .git/info && echo '<stem>/<stem>.json' >> .git/info/exclude
```

## Check the figures

Compare every figure with the PDF: the service can cut off the right and bottom edge.
Crop a clipped one again from the PDF.
The `bbox` of its `Figure` block in the JSON is given in the units of the `bbox` of its `Page` block, so render the page with `pdftoppm`, scale the box to it, and widen it until no line crosses its edge.

## Check and commit

```bash
md=<stem>/<stem>.md
jq '.failed_pages' <stem>/<stem>.metadata.json
mkdir -p /tmp/doc-to-md && pdftotext <input> /tmp/doc-to-md/<repo-name>.txt
{ pdfinfo -f 1 -l -1 <input>; pdfimages -list <input>; } > /tmp/doc-to-md/<repo-name>.images
wc -w "$md" /tmp/doc-to-md/<repo-name>.txt
rg -c '^\$\$' "$md"
rg -v '^\s*$' "$md" | sort | uniq -c | sort -rn | head -5
python3 <skill-dir>/scripts/check_pdf_conversion.py --markdown "$md" --pdf <input> \
  --pdf-text /tmp/doc-to-md/<repo-name>.txt --pdf-images /tmp/doc-to-md/<repo-name>.images; echo "check=$?"
```

- `failed_pages` must be `[]`.
- A markdown word count more than a tenth below `pdftotext`'s means pages were dropped; a few percent either way is normal.
- A paper with much mathematics and no display equation was not converted properly.
- A line of prose repeated dozens of times is invented content.
- `check=1`: something is lost.
  `pages` names pages of the PDF whose prose is missing, and `equation numbers` those printed in the PDF that number nothing in the markdown.
  `filler` names the lines where the converter lost its place in a formula, and `illegible` those where it wrote `[illegible]` for what it could not read.
  An equation that stands only inside an image counts as missing: write it out below the image.
- `check=3`: nothing failed, but this is no pass.
  Compare each place under `look at these` with the PDF: a harpoon read as an arrow, an element-of sign as an epsilon, or a reversed arrow changes what a formula says.
  A place that is right as it stands stays in the list; say in the README that it was compared.
- `scanned pages` names pages that are images: their text layer is OCR too, or missing, so the scores mean little there, and one such page keeps the check from passing.
  Render each with `pdftoppm`, compare it with the markdown symbol by symbol, and say in the README that this was done; for a figure that fills its page, see that it is there and whole.
  Nothing reports a symbol that lost its negation, a letter that changed its script, such as $A$ and $\mathcal{A}$, or a wrong index.
- `sub-panels not judged` names figures that are images: see that each panel is in the image.
- Code listings are not checked: compare each with the PDF for LaTeX commands in the code, lost brackets and indentation, and corrected spelling.

When one of these fails, decide between repair and rerun (below) before going on.
Commit the output unless a rerun replaces it, and the repairs after it:

```bash
rm <stem>/.datalab-output
git add <stem>/ && git commit -m "feat: convert PDFs via Datalab"
# after the repairs, and with the check run again:
git add <stem>/ && git commit -m "fix: repair Datalab output against the PDF"
rm <stem>/<stem>.json
```

Continue with Phase 3.

## Repairing and rerunning

Repair by hand, from the PDF, what is damaged in a few places: a lost page, formulas, sub-panels, listings.
It costs nothing, and a second conversion can damage other places.
Offer a rerun only when tables or scanned pages are garbled throughout, so that repairing would mean typing most of them again.

Each conversion is billed again, so a document gets at most one rerun, in the other of the two modes: `accurate` after `balanced` garbled tables or scanned pages, `balanced` after `accurate` invented content.
Tell the user what is wrong, give the estimate for that mode, and wait for their yes, also with `--confirmed`.
Whatever you can neither repair nor convert again is reported to the user.
