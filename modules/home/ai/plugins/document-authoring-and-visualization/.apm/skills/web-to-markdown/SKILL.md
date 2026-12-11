---
name: web-to-markdown
description: Convert a URL to clean markdown by downloading the rendered HTML and extracting main content. Use when the user provides a URL and wants it saved as markdown, or asks to download/capture/convert a webpage.
argument-hint: <url> [output-path]
disable-model-invocation: true
---

# Web to markdown

Convert a URL to clean, readable markdown using globally installed CLI tools.

## Decision tree

Determine the page type and follow the appropriate path.
Check the claude.ai branch first, because the generic branches below would otherwise send a share URL to trafilatura.

### claude.ai shared conversations

A URL of the form `https://claude.ai/share/<uuid>` has a JSON API behind it, which holds the conversation more completely than the rendered page:

```text
https://claude.ai/api/chat_snapshots/<uuid>?rendering_mode=messages&render_all_tools=true
```

Both URLs sit behind Cloudflare's bot check, so trafilatura, shot-scraper and curl can get a "Just a moment..." page or a 403.
Fetch the JSON with the harness's browser tool driving a non-headless browser, because Cloudflare can block headless ones; the tool must also be able to run JavaScript in the page and return the result.

1. Open `https://claude.ai/share/<uuid>` in the browser and wait a few seconds for the check to clear.
   If the page title is still "Just a moment...", this browser cannot pass the check; fall back to the saved copy below.
2. Run `fetch("/api/chat_snapshots/<uuid>?rendering_mode=messages&render_all_tools=true")` in that page, so the request carries the cookie the check set, return the response text, and write it to `/tmp/<uuid>.json`.
   A response of type `error` with `not_found_error` means the share was revoked or is not public, and the share page redirects to sign-in; tell the user rather than retrying.
3. Render it with the filter in this skill's `scripts/` directory, using jq if jaq is not installed:

   ```bash
   jaq -r -f scripts/claude-share.jq /tmp/<uuid>.json > "<output>.md"
   ```

Without such a browser tool, ask the user to open the API URL in their own browser, save the response, and give you the file path.
Before step 3, check that the file is the response:

```bash
jq -e '.chat_messages | type == "array"' "<saved-file>" > /dev/null
```

If it fails on a file that is not JSON, the user's browser saved the challenge page rather than the response; say so, and ask them to wait for the page to finish loading and save it again.
If the file is JSON of type `error`, it is the revoked-share case of step 2.
Otherwise run step 3 on it.
The share holds no tool results, only each tool call's name, status label and sometimes its arguments, so say so when you report.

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
Open the URL in a real browser session, as for claude.ai shares, and have the browser tool return the rendered page's HTML (`document.documentElement.outerHTML`); write it to a file and extract it with trafilatura as for login-gated pages.
If the title is still the challenge, ask the user for a saved copy as for login-gated pages.

## Output path conventions

If the user provides `$ARGUMENTS[1]`, use it as the output path.
Otherwise, derive a kebab-case filename from the page title or URL slug and write to the current working directory; for a claude.ai share, the page title is the JSON's `snapshot_name`.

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
- For a claude.ai share, the JSON is the share that was asked for: `jq -e --arg uuid "<uuid>" '.uuid == $uuid' /tmp/<uuid>.json` succeeds

Report any significant content loss or quality issues to the user.
