# Pages for decisions

A page is one HTML file that presents a decision the queue line cannot: several questions, a comparison, an order of work, evidence to inspect.
The session that owns the item writes it at `logs/todo/<session>/<code>.html`, and the human reads it in a browser.
The page holds no mark and saves nothing.
The line in the queue stays the item every agent and the inbox read, and the only place a mark is made.

## When an item gets a page

Write a page when any of these holds:

- the item asks more than one question, so one checkbox cannot carry the answer;
- it cannot be answered from its own text in about 150 words;
- it compares three or more options on two or more properties, which is a table;
- it depends on an order or a structure that a picture shows faster than a sentence;
- the human must inspect evidence to decide, such as figures, the results of a test or an excerpt, and not merely know that it exists.

A sign while writing the line: you are about to write "mark each".
An item with one question, two options and a recommendation stays a line, however much thread has gathered under it.

## What the line keeps

The line still decides alone, for a human who never opens the page:

```markdown
- [ ] D12 Parser library for the import change: two questions (which library, what happens to the old parser's fixtures) on its page, `logs/todo/north/D12.html` (r2). Marking `[x]` takes both as recommended: X replaces the current parser in the next release, and the old fixtures stay for one release. Recommended: both as on the page. Since 12-01, owner BuildB
```

It names the page and its revision, says what `[x]` takes, and ends with the recommendation, the date and the owner.
When a recommended option is destructive, irreversible, security-sensitive or spends money, the line states that consequence in its own words, as the rule for `[x]` requires.
The thread under the line remains the place for discussion; the questions, the options and the evidence live on the page.

## What the page holds

Start from a copy of [page-template.html](page-template.html), which is a complete page for the example above, and keep its order:

1. A header line with the code, the revision and its time, the owner, the date the item entered the list, and the queue's path.
2. The item's subject as the title, then the recommended answer in one or two sentences, before any reasoning.
3. The box that says the page records nothing and how to answer.
4. One section per question, holding the context that question needs.
5. A plain section for anything that follows from the answers without being a choice, such as the order of work.
6. The evidence, folded.
7. The revisions, newest first, each saying what changed.

A question is a section carrying `data-question="Q1"`, with a heading that starts with the same name.
Within it:

- Offer two to four options, each one the human would seriously consider. The label says what the option gets and what it gives up.
- Select nothing in advance: no `checked` attribute. Tag exactly one option `data-recommended` and show the Recommended badge beside it.
- When an option matches what the code or the host does today, tag it `data-current` and show the "As it is now" badge.
- Give each option a short `value` (`a`, `b`, `yes`, `keep`); the reply quotes it.
- When an option is destructive, irreversible, security-sensitive or spends money, put the consequence in words in its `data-consequence`, and show exactly those words in a consequence note under the options. The reply repeats them, so the human pastes only words the page showed.
- End every question with the "something else" row, so the human can always answer outside the options.
- A question left with one option is a fact. State it in a plain section and ask nothing.

A comparison is a table with a caption, a header for every column and a row header for every option.
An option that was considered and ruled out stays in the table, marked as ruled out with the reason, so the human does not propose it again.

A figure is inline SVG, one figure per point, with a `<title>` and a `<desc>`.
Use the template's classes (`box`, `gate`, `arrow`) so it follows the light and dark schemes, and say in the caption what the picture shows.

Each piece of evidence is a `<details>` whose `<summary>` states the finding as a sentence and names who produced it and who checked it.
The detail goes inside, with any path written as text in `<code>`.

Write only content.
The template's `<style>` and `<script>` stay as they are, so every page looks and behaves alike and the human learns one layout.

## Replies and revisions

The human answers a page in one of two ways.
Marking the line `[x]` takes every recommendation, as the line says.
A reply by code answers question by question, typed or copied from the foot of the page:

```text
x D12 r2
D12 r2: Q1 a; Q2 something else: keep them until the release after next
D12 r2: Q2 delete (deletes the old parser's 40 fixture files in the same change as the switch)
```

The owning session acts on such a reply as follows:

1. Compare the revision with the page's. A reply naming an older revision is not applied: tell the human what changed since, from the page's revisions, and ask again.
2. A reply naming no revision is taken only while the page is at `r1`; otherwise ask which revision it answers.
3. For a destructive, irreversible, security-sensitive or money option, the reply must carry the consequence in words, as a reply copied from the page does. When it does not, ask in chat before acting.
4. When every question is answered, move the item to Decided with the answers and the revision: `- [x] D12 Parser of the nightly import: X replaces Y (Q1 a), and Y's old test files are kept (Q2) (12-02; r2; W14)`.
5. When some questions are unanswered, the item stays under Decisions. Record the answers given in an entry of your own beneath it (`- NORTH: your reply of 12-02 to r2: Q1 a; Q2 open.`), and act only on what those answers settle.

Raise the revision whenever a question, an option, a recommendation or a stated consequence changes.
New evidence that leaves all four as they were does not raise it.
In the same update, change the number in the page's `<html data-revision>`, its `<title>`, its header line and the hand-written reply shown at its foot, add an entry at the top of its revisions, and change `(r2)` in the line.
Once the item is under Decided, leave the page as the record of what was offered.

## Keeping the page on the host

A queue holds private decisions, and a page must not send any of it elsewhere.

- The page is one file. Styles, script and figures are inside it; nothing is loaded by `src`, `href`, `url()` or `@import`, and no font is downloaded.
- Keep the template's `Content-Security-Policy` element exactly as it is. With it, the browser refuses every resource the page tries to load and every request its script tries to send.
- The policy does not stop the page from navigating away, by a link, a refresh element, or script that sets `location` or calls `window.open`, and the address navigated to can carry content. A page therefore has none of these, and the first check below looks for them.
- Write a path or a URL the human may want as text in `<code>`, never as a link.
- The page lives under `logs/todo/`, which the repository ignores, like the queue.

Check a page before telling the human about it; each command prints nothing when the page passes:

```bash
page=logs/todo/north/D12.html
template="<skill-dir>/references/page-template.html"   # <skill-dir> is this skill's directory
rg -n -P -i '\b(src|href|action)\s*=|url\((?!#)|@import|http-equiv\s*=\s*"?refresh|\blocation\s*(\.\w+\s*)?=|\blocation\.(assign|replace)|window\.open' "$page"
rg -n -i '<input[^>]*\schecked' "$page"
policy=$(sed -n '/Content-Security-Policy/p' "$template")
[ -n "$policy" ] && grep -qxF -- "$policy" "$page" || echo "$page: Content-Security-Policy is not the template's"
```

The first allows `url(#…)`, which points at an element inside the same file.
The third fails when the policy line is missing or differs from the template's in any character, and when the template was not found.
It matters most: the first two read only the markup, and a request made by script would pass them, while the policy stops it in the browser.

## Writing, changing and showing the file

Create the page by copying the template, only when the path does not exist, then change its content with the edit tool:

```bash
session=north                                   # this session's name, lower case
code=D12
page="logs/todo/$session/$code.html"
# <skill-dir> is this skill's directory: this file is <skill-dir>/references/pages.md.
# `install` makes the copy writable where the skill's own files are read-only.
template="<skill-dir>/references/page-template.html"
[ -e "$page" ] || install -m 644 "$template" "$page"
```

The page shares `logs/todo/<session>/` with the queue's history copies.
Those are named by time and end in `.md`, so nothing that reads the history reads a page.

Give the human the page's path in the line, and show the page as soon as it is written or revised.
On the local host, the session that writes or revises a page opens it in a browser block beside its own pane, in its own tab, and its message to the human says where to look, such as "review it in the browser block beside NORTH in tab plans", not the bare path.
A session that relays the item opens the page beside the owner's pane, not its own, or points at the block already showing it; in Tern, `tern inspect` lists each tab's name and every pane's id and session title, and a session's own pane is `$TERN_PANE`.
Never open a page twice: every session, the owner too, lists the blocks first, and if one already shows the page's address, reloads it there on a revision and points at it.
A block the person opened, which no session drives, is reloaded the same way and then handed back with `release`, so its settings are the person's again.
If two blocks show the same page anyway, only the page's owner closes one: it keeps the block beside its own pane and says which block it closed and which stays.
In Tern, with `pane` set to the owner's pane:

```bash
url="file://$PWD/$page"
read -r block driven < <(tern browser '{"op":"blocks"}' |
  jaq -r --arg u "$url" '.ok.blocks[] | select(.url == $u) | "\(.block) \(.driven)"' | head -n 1)
if [ -n "$block" ]; then
  tern browser "$(jaq -nc --argjson b "$block" --arg u "$url" '{op: "goto", block: $b, url: $u}')"
  [ "$driven" = true ] || tern browser "$(jaq -nc --argjson b "$block" '{op: "release", block: $b}')"
else
  tern browser "$(jaq -nc --argjson p "$pane" --arg u "$url" '{op: "open", owner: $p, how: "beside", url: $u}')"
fi
```

A page written on a remote host cannot be opened from the human's own machine by a `file://` address.
The line must then be enough, which is why it always states what `[x]` takes.

## Credits

The rules for options (nothing selected in advance, a tagged recommendation, the option that matches the present state, a "something else" row, labels that say what is gained and given up, one option being a fact), the answer placed before folded evidence, the tie between an answer and the version it was given to, and the no-network policy are adapted from the card authoring guide of Infinitary (`infinitary-labs/infinitary-apps`, MIT licence).
The control that copies every answer as one reply and the list of revisions are adapted from Lavish (`kunchenguid/lavish-axi`, MIT licence).
The template's design tokens are a subset of Open Props, copied under its names with its values (`argyleink/open-props`, MIT licence, Copyright (c) 2021 Adam Argyle).
