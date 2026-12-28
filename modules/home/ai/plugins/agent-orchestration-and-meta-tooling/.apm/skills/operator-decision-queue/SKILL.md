---
name: operator-decision-queue
description: >-
  Use when a session coordinating several agents keeps a queue of decisions and hands-on actions for the person steering it, and is asked to "switch to decision-queue mode", keep a todo or decision queue for the human, resume one from `logs/todo/<session>.md`, or act on a queue item named by its code.
  Not for small single-agent sessions.
disable-model-invocation: true
---

# Operator decision queue

Each coordinating session keeps one queue for the human steering it, a markdown file the human marks and the session acts on.
The human's attention is the scarce resource, so everything they must decide or do stands in one place, ranked by what it settles.
The queue lists work and does not own it: an item names the OpenSpec change, Linear issue or PR it concerns and copies none of its detail (`agentic-planning-development-workflow` routes those).

Read further only in these cases:

- creating a queue: [references/new-queue.md](references/new-queue.md), which is also the example of every kind of line;
- a decision that needs a page, or a reply to one: [references/pages.md](references/pages.md);
- you are the coordinating session, the one the human names, which alone generates the inbox: [references/inbox.md](references/inbox.md);
- writing the roster, suspending or resuming a session: [references/roster.md](references/roster.md);
- the queue is damaged, or the test below says its path is a link: [references/restore-and-convert.md](references/restore-and-convert.md).

## Sections

The file has these sections in this order, and keeps every heading; an empty one holds `- (none)`.

| Section | What goes in it |
|---|---|
| Expedite | Stale state on `main` or a host that costs now (merged but not deployed, a failing job, a host behind), with the action that clears it. It is not folded into the decisions. |
| Decisions for you | Decisions, each one list item with `Recommended: <choice>.` |
| Actions for you | What the human does at a machine: what, on which machine, roughly how long. |
| In flight | Stage (building, verifying, publishing, deploying), owner, change id or PR. |
| Blocked | Each item with what unblocks it. |
| Scheduled | Each item with its date. |
| Backlog | Accepted work not started. |
| Decided | The human's marks, each with the date decided. |
| Done | What landed, with PR numbers. |

- Decisions and actions are ranked by one rule: first what settles or unblocks the most other items, then cost of delay (`preferences-adaptive-planning`).
  An action that should come before a decision says so in its item (`before D12`).
- Every item carries the date it entered the list (`Since MM-DD`), because an old item is blocked, misunderstood or unwanted, and its owner (a session or agent name, or "you").
- Once a PR exists, its number is in the item (`#1234`) and stays there through Done.

## Who reads the queue

The person steering reads it cold, often hours later and on a phone.

- Every item, thread entry and reply about an item follows `preferences-prose-clarity`.
  A decision or an action follows that skill's section "A text that asks for a decision or an action".
  Such an item states how things stand now, what exactly is asked, what a yes and what a no changes, what the human has to do, and the recommendation with its reason.
- Name the thing meant, never "the page", "the plan" or "these limits" without saying which.
  Say what a session does; its name alone means nothing to the human.
- Write from the facts, not from another agent's notes, which are shorthand.
- One item asks one question, answerable from its own text; one that needs more than about 150 words gets a page.
- Before a decision enters the list, search the past sessions for what the human has already said or been advised on it (`meta-search-sessions`).
  Say the result in a sentence of the item or its page that quotes the human's words: what was said, where, on which date, and whether the recommendation agrees or why it differs now.
  Say also when the search found nothing.
- What the human has already decided is not asked again, unless a fact it rested on has changed; the item then names that fact.
- Before an item enters the list, an agent that knows nothing else reads it and says what is asked, what a yes and a no change, and what it had to guess; repair what it guessed.
- Every question or "waiting on you" put to the human in chat enters Decisions for you or Actions for you in the same turn; the human follows up there, not in the chat.

## Codes

Every item carries a code for life: `D` a decision for the human, `A` an action for the human, `W` work an agent owns, followed by a number.

- The text reads correctly with the code removed: a code finds an item and never explains it.
- The code moves with the item, into Decided and Done too, and is never reused.
- Work that follows from a decision enters as a new `W` item, and the decided `D` item names it.
- Numbers come from one counter shared by every session, so a code names one item across all queues; no queue numbers its own.
  Take each number under the lock, which is on the counter file itself:

```bash
id=$(flock logs/todo/next-id sh -c 'n=$(cat logs/todo/next-id); echo $((n + 1)) > logs/todo/next-id; echo "$n"')
```

`rg -l -- '- \[.\] D12 ' logs/todo/*.md` finds the queue that holds `D12`.

## Marks and replies

- `[x]` agree with the recommendation
- `[-]` decline; the human writes the alternative after the item
- `[?]` discuss first
- `[ ]` undecided

The human marks the item in its queue, saves and says "marked", or replies with mark and code in any session ("x D12").

- Read the file for new marks whenever the human says they marked it, and before each change to it.
- When they say "marked" and the file holds no new mark, say so at once and name the likely cause: the editor did not save, because the session had changed the queue first.
  Do not carry on as if nothing was asked.
- Act on `[x]` and `[-]`, move the item to Decided with today's date, and raise each `[?]` in chat.
- A destructive, irreversible, security or money decision needs the human's explicit words.
  An `[x]` counts as those words only when the item's own text states the consequence ("deletes the 40 GB originals irreversibly", "spends about $30"); write such items that way, or ask in chat before acting.
- Relay a reply to a code you do not own: find the owner among the sessions `agent://peers` lists and write the reply to its `agent://<pid>`; the owner acts on it as on a mark in its file.
  Where sessions cannot message each other, tell the person which session and queue file hold the item, and do nothing else with the reply.

An item is discussed in a thread beneath it, each entry a nested list item indented two spaces:

```markdown
  - Does X build on darwin?
  - NORTH: Yes. We built X on your Mac today.
```

- An agent begins every entry with its session's name and a colon; every entry without one is the human's words.
- A long entry continues on lines indented four spaces.
- A human line without the `- ` runs into the item in a viewer: add the `- ` in your next edit and keep the words.
- Put paths, placeholders and anything with `<` or `>` in backticks: a viewer drops `<name>` as an HTML tag.

## Pages

A decision gets a page, `logs/todo/<session>/<code>.html`, when it asks more than one question, compares three or more options on two or more properties, depends on an order or structure a picture shows faster, or rests on evidence the human must inspect.
The line stays the item: it names the page and its revision (`r2`), says what `[x]` takes, states any irreversible consequence itself, and ends with the recommendation.
The page records nothing; the human marks the line or replies by question, `D12 r2: Q1 a; Q2 something else: wait a week`.
A reply to an older revision is not applied: say what changed since, and ask again.
Raise the revision, in page and line together, whenever a question, an option, a recommendation or a stated consequence changes.
Where an act has several steps, the page begins with one numbered list of all of them, one line each.
Each step says in half a sentence why only the person can do it, and the details follow under the same numbers.

## Sessions

The person has to hold every open session in mind, so keep as few open as the work needs:

- A session the person talks to, or a lasting role such as an orchestrator or a reviewer, is its own session.
- Work that needs no conversation with the person and returns a report or a change is a subagent of the session that needs it.
- Anything else is a short task session, closed when its result lands.

A session that can do nothing until something outside it moves is suspended, with what brings it back written in the roster, `logs/todo/sessions.md`, which its workspace's orchestrator alone writes.
A session that hands over names its queue in the handoff note, and the next session resumes from that file.

## The file

- queue: `logs/todo/<session>.md`; the name is one short word, lower case in paths (`north`), upper case in threads and the inbox (`NORTH`);
- history: `logs/todo/<session>/<YYYYmmdd-HHMMSS>.md`, a copy taken after each change, never edited, marked or read as the queue;
- `logs/todo/next-id`, the counter, and `logs/todo.md`, the generated inbox.

Write only your own queue: two sessions writing one file overwrite each other.
The queue of an ended session stays until the coordinating session converts or removes it on the human's word; no other session touches it.
Give the human the queue's path once; it is the queue for the session's whole life.

**Create it only when the path does not exist.**
If it exists, as a file or as a link, it is the queue: a session resumed after compaction does not remember creating it, and the write tool on an existing queue destroys the human's marks without a warning.
A link is converted before any edit ([references/restore-and-convert.md](references/restore-and-convert.md)); until then the marks land in its target, not in the copy you would edit.
`-L` is there because `-e` is false for a link whose target is missing:

```bash
session=north                                   # this session's name, lower case
queue="logs/todo/$session.md"
if [ -L "$queue" ]; then
  echo "$queue is a link: convert it before any edit"
elif [ -e "$queue" ]; then
  echo "$queue exists: it is the queue; never create it"
else
  echo "$queue does not exist: create it with the write tool"
fi
```

**Afterwards edit only the changed lines in place.**
Never regenerate or replace the file (write tool, `cp`, `mv`, a symlink over it) and never change items with `sed` or `awk`: neither notices a mark saved in between.
The two exceptions, a restore and the conversion of a link, are in `references/restore-and-convert.md`.

Update on every change: an item added, moved or marked, a PR number or stage appearing.
Batch all changes since the last update into one edit, in a turn already spent on the work that caused them.
In omp:

1. Read the queue from disk, never from memory, for marks and unprefixed lines added since you last read it: they are replies to act on, and the edit leaves them in place.
2. Run the `grep` tool on it for the lines that change (the header's time line, the item, the target section's heading) to get the `[path#TAG]` and line numbers.
3. Every line the edit replaces or anchors on must have been shown whole under that tag, or the `edit` tool refuses it; `grep` cuts lines at 512 bytes and `read` at about 768.
   When in doubt, `read` the line with `:raw` and its number.
4. Make one `edit` call: `PUT N.=N:` replaces an item, `CUT N.=N` removes one.
   Add an item after the section's last (`PUT >N:`) or before its first (`PUT <N:`), never directly under the heading, which needs its blank line.
   Replace `- (none)` with a first item, and a section's only item with `- (none)`.
5. If the edit refuses because the file changed, or warns that it recovered from a stale hash, the queue was saved after you read it: read it again and look at what changed.
   Act on a new mark or unprefixed line as the human's, and apply a refused edit against the new tag.
   If it is neither, say so in chat and do not act on it: another session may have written the wrong queue.
6. Check the form with `deno fmt --check --prose-wrap preserve logs/todo/<session>.md` and fix what it reports with another edit.
   Never let it format in place, which makes your tag stale and step 5's warning meaningless.
   Without `deno`, keep the form by hand: one sentence per line, `- [ ]` markers, a blank line before and after each heading.
7. Copy the queue into its history, after the edit:

   ```bash
   session=north                                   # this session's name, lower case
   cp "logs/todo/$session.md" "logs/todo/$session/$(date +%Y%m%d-%H%M%S).md"
   ```

In another harness, reload the file before each change, edit only the affected lines with its targeted edit tool, then do steps 6 and 7.
The harness's own todo list mirrors the sections, one phase each, so the queue survives in the session's state too.

What the human's editor must do, and how they mark in a rendered view, is in `references/new-queue.md`; tell them when you give them the path.

## Inbox

`logs/todo.md` shows the human, in one place, the items under Decisions for you and Actions for you of every queue, and the `D` and `A` items under Expedite.
An item under any other section, Blocked included, does not reach the inbox.
It is read-only: a mark made there is lost at the next regeneration, so they mark the owning queue or reply by code.
