# Converting PDFs with marker

doc-to-md converts a PDF with local marker only when the invocation passes `--converter marker`.
These steps replace `datalab.md` in Path B; continue with Phase 3 afterwards.

Contents: set up the environment, convert and check, troubleshooting on macOS Apple Silicon.

## Set up Python environment for marker

Pin Python 3.12.
The package's metadata allows later versions, but it holds Pillow below 11 and `regex` before 2025, which have no wheels for Python 3.14 and later, so an unpinned system Python can end in a failed build.

```bash
uv init --name doc-convert --python 3.12
uv python pin 3.12
uv add "marker-pdf>=1.7.4,<1.11" tiktoken
```

Use `uv run` to invoke marker rather than activating the venv, since shell state does not persist between tool calls.

Add a `.gitignore`:

```
.venv/
__pycache__/
```

```bash
git add .gitignore pyproject.toml uv.lock && git commit -m "chore: add uv project for PDF conversion"
```

## Convert PDFs with marker

Marker conversion can be slow, especially on CPU fallback (potentially hours for long documents).
Run marker as a background job, so that no time limit on a foreground command stops it, and wait for it to finish.

```bash
# run in background:
cd <repo-dir> && uv run marker_single pdfs/<main>.pdf --output_dir ./ --output_format markdown
```

Check progress in the job's output.
Once complete:

```bash
git add <output-dir>/ && git commit -m "feat: convert main PDF via marker"
```

If a supplement PDF exists, run it the same way (background, then commit):

```bash
# run in background:
cd <repo-dir> && uv run marker_single pdfs/<supplement>.pdf --output_dir ./ --output_format markdown
```

Then check each result against its PDF; exit status 1 means that something is lost, and 3 that the places and the scanned pages it lists have to be compared with the PDF:

```bash
mkdir -p /tmp/doc-to-md && pdftotext pdfs/<file>.pdf /tmp/doc-to-md/<file>.txt
{ pdfinfo -f 1 -l -1 pdfs/<file>.pdf; pdfimages -list pdfs/<file>.pdf; } > /tmp/doc-to-md/<file>.images
python3 <skill-dir>/scripts/check_pdf_conversion.py --markdown <output-dir>/<file>.md --pdf pdfs/<file>.pdf \
  --pdf-text /tmp/doc-to-md/<file>.txt --pdf-images /tmp/doc-to-md/<file>.images; echo "check=$?"
```

## Marker troubleshooting on macOS Apple Silicon

The `surya-ocr` layout model used by marker can fail with torch tensor index errors on the MPS (Metal Performance Shaders) backend.
These errors typically manifest as `IndexError` or `RuntimeError` inside `torch/nn/modules/module.py` during the layout recognition step.

If `marker_single` crashes, apply these fallbacks in order, stopping at the first one that succeeds.
Both `PYTORCH_MPS_DISABLE=1` and `TORCH_DEVICE=cpu` are needed — torch 2.10+ may ignore `PYTORCH_MPS_DISABLE` alone.
CPU fallbacks are significantly slower (potentially hours for long documents).
Always run these as background jobs too.

**Fallback 1** — force CPU backend (slower but avoids MPS bugs):

```bash
cd <repo-dir> && PYTORCH_MPS_DISABLE=1 TORCH_DEVICE=cpu uv run marker_single pdfs/<file>.pdf --output_dir ./ --output_format markdown
```

**Fallback 2** — CPU with reduced batch sizes and no multiprocessing:

```bash
cd <repo-dir> && PYTORCH_MPS_DISABLE=1 TORCH_DEVICE=cpu uv run marker_single pdfs/<file>.pdf \
  --output_dir ./ --output_format markdown \
  --disable_multiprocessing \
  --layout_batch_size 1 \
  --detection_batch_size 1 \
  --recognition_batch_size 1
```

**Fallback 3** — skip the layout model entirely by forcing all pages to be treated as text blocks (fastest, loses layout fidelity for tables and figures):

```bash
cd <repo-dir> && PYTORCH_MPS_DISABLE=1 TORCH_DEVICE=cpu uv run marker_single pdfs/<file>.pdf \
  --output_dir ./ --output_format markdown \
  --force_layout_block Text
```

Note which fallback was required in the README so the user understands any quality tradeoffs in the conversion.

Do not substitute alternative PDF extraction tools (e.g. pymupdf4llm, pdfplumber, pdfminer) for marker-pdf.
Marker's Surya OCR pipeline is the only open-source option here that extracts mathematical notation as LaTeX (`$...$` and `$$...$$`).
Alternatives output Unicode approximations or render equations as images, which destroys math fidelity for scholarly content.
If all three marker fallbacks fail, stop and report the issue to the user rather than switching tools.
