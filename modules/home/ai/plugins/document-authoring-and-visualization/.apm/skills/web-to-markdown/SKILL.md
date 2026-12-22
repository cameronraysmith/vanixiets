---
name: web-to-markdown
description: Use when the user provides a URL and wants its content as markdown, asks to download, capture or convert a webpage or a claude.ai share, or wants a transcript of a YouTube video.
argument-hint: <url> [output-path]
disable-model-invocation: true
---

# Web to markdown

Convert a URL to clean, readable markdown using globally installed CLI tools.

## Decision tree

Determine the page type and follow the appropriate path.
Check these two first, because the generic branches below would otherwise send such a URL to trafilatura.

| URL | Read before doing anything else |
|---|---|
| `https://claude.ai/share/<uuid>` | [references/claude-share.md](references/claude-share.md) |
| a YouTube video (`youtube.com`, `youtu.be`) | [references/youtube.md](references/youtube.md) |

### Static or server-rendered pages

Trafilatura can fetch and extract directly:

```bash
trafilatura -u "<URL>" --markdown --formatting --links > "<output>.md"
```

### JS-rendered pages (SPAs, Angular, React)

Use shot-scraper to capture the rendered DOM first, then extract with trafilatura:

```bash
shot-scraper html "<URL>" > /tmp/web-to-md-source.html
trafilatura --markdown --formatting --links < /tmp/web-to-md-source.html > "<output>.md"
rm /tmp/web-to-md-source.html
```

### Authenticated or login-gated pages

Neither tool can bypass authentication.
Instruct the user to save the page from their browser using "Web Page, complete" and provide the HTML file path, then extract:

```bash
trafilatura --markdown --formatting --links < "<saved-file>.html" > "<output>.md"
```

### Bot-challenged pages

If the extracted markdown is a challenge page ("Just a moment...", "Performing security verification", "Verify you are human"), stop retrying headless tools.
Open the URL with the harness's browser tool driving a non-headless browser, because Cloudflare can block headless ones; the tool must also be able to run JavaScript in the page and return the result.
Wait a few seconds for the check to clear, then have the tool return the rendered page's HTML (`document.documentElement.outerHTML`); write it to a file and extract it with trafilatura as for login-gated pages.
If the title is still the challenge, ask the user for a saved copy as for login-gated pages.

## Output path conventions

These apply to every branch, the two in `references/` included.
If the user provides `$ARGUMENTS[1]`, use it as the output path.
Otherwise, derive a kebab-case filename from the page title or URL slug and write to the current working directory.

## Trafilatura flags

These flags are recommended for high-fidelity markdown output:

- `--markdown` selects markdown output format
- `--formatting` preserves bold, italic, and other inline formatting
- `--links` preserves hyperlinks in the output
- `--images` includes image references (add when the user wants images)
- `--precision` prioritizes clean extraction over completeness (use when output is noisy)
- `--recall` prioritizes completeness over cleanliness (use when content is missing)

## Verification

After conversion, briefly review the markdown output for:

- Presence of the main content (title, body sections)
- Absence of excessive boilerplate (nav, footers, cookie banners)
- Reasonable formatting (headers, lists, emphasis preserved)

Report any significant content loss or quality issues to the user.
