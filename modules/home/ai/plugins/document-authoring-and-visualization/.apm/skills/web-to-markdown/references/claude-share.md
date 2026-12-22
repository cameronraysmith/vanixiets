# claude.ai shared conversations

A URL of the form `https://claude.ai/share/<uuid>` has a JSON API behind it, which holds the conversation more completely than the rendered page:

```text
https://claude.ai/api/chat_snapshots/<uuid>?rendering_mode=messages&render_all_tools=true
```

Both URLs sit behind Cloudflare's bot check, so trafilatura, shot-scraper and curl can get a "Just a moment..." page or a 403.
Use the kind of browser SKILL.md §"Bot-challenged pages" describes, but take the JSON as below rather than the page's HTML.

1. Open `https://claude.ai/share/<uuid>` in the browser and wait a few seconds for the check to clear.
   If the page title is still "Just a moment...", this browser cannot pass the check; fall back to the saved copy below.
2. Run `fetch("/api/chat_snapshots/<uuid>?rendering_mode=messages&render_all_tools=true")` in that page, so the request carries the cookie the check set, return the response text, and write it to `/tmp/<uuid>.json`.
   A response of type `error` with `not_found_error` means the share was revoked or is not public, and the share page redirects to sign-in; tell the user rather than retrying.
3. Check that the file is the share that was asked for, whether you fetched it or the user saved it:

   ```bash
   jq -e --arg uuid "<uuid>" '.uuid == $uuid' "<file>"
   ```

4. Render it with the filter in this skill's `scripts/` directory, using jq if jaq is not installed:

   ```bash
   jaq -r -f scripts/claude-share.jq "<file>" > "<output>.md"
   ```

Without such a browser tool, ask the user to open the API URL in their own browser, save the response, and give you the file path.
Before step 3, check that the file is the response at all:

```bash
jq -e '.chat_messages | type == "array"' "<saved-file>" > /dev/null
```

If it fails on a file that is not JSON, the user's browser saved the challenge page rather than the response; say so, and ask them to wait for the page to finish loading and save it again.
If the file is JSON of type `error`, it is the revoked-share case of step 2.
Otherwise go on from step 3 with it.
The share holds no tool results, only each tool call's name, status label and sometimes its arguments, so say so when you report.

Without an output path from the user, derive the filename from the JSON's `snapshot_name`.
