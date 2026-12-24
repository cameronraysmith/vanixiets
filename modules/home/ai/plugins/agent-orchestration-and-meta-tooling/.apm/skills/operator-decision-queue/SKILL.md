---
name: operator-decision-queue
description: >-
  Use when a session coordinating several agents keeps a queue of decisions and hands-on actions for the person steering it, and is asked to "switch to decision-queue mode", keep a todo or decision queue for the human, resume one from `logs/todo/<session>.md`, or act on a queue item named by its code.
  Not for small single-agent sessions.
disable-model-invocation: true
---

# Operator decision queue

Invoke by name: `operator-decision-queue` (for example "switch to decision-queue mode").

Each coordinating session keeps one categorized queue for the human steering it, as a markdown file the human marks and the session acts on.
Several sessions can run at once in one checkout: each writes only its own queue, and a generated inbox gathers everything every queue is waiting on the human for.
The queue lists work; it does not own it.
OpenSpec changes and Linear issues stay the work items, routed as `agentic-planning-development-workflow` describes; a queue item names the change, issue or PR it concerns.

## Why

When agents implement cheaply, the human's attention and the shared verification capacity (builds, CI, deploys) are the constraints, so that is where work-in-progress limits belong.
Everything the human must decide or do sits in one place, ranked by one rule: first what settles or unblocks the most other items, then cost of delay.
An item's age predicts trouble: an item sitting for days is blocked, misunderstood or unwanted, so every item carries the date it entered the list.
Items differ in class of service: stale state that already costs now (Expedite) jumps the queue; dated work (Scheduled) waits for its date.
Two sessions writing one file overwrite each other's edits, so every session writes only its own queue.
Codes numbered per queue collide, two queues each holding a `D3`, so every queue numbers its items from one shared counter and a code names one item everywhere.
The theory (Reinertsen's flow principles: work in progress as inventory, Little's law, utilization kept at 70–85%, cost of delay) is in `preferences-adaptive-planning`.

## Sections

The file has these sections, in this order, and keeps every heading even when a section is empty (write `- (none)`).

| Section | What goes in it |
|---|---|
| Expedite | Stale state already on `main` or a host that is costing now: a fix merged but not deployed, a failing job, a host behind. |
| Decisions for you | Decisions, the one whose answer settles the most others first and then by cost of delay. Each is one list item that can be answered from its own text (see "Who reads the queue") and names its recommendation with `Recommended: <choice>.` |
| Actions for you | Things the human does at a machine, ordered by the same rule: what, on which machine, roughly how long. |
| In flight | Stage (building, verifying, publishing, deploying), owner, and change id or PR. |
| Blocked | Each item with what unblocks it. |
| Scheduled | Each item with its date. |
| Backlog | Accepted work not started. |
| Decided | The human's marks, each with the date decided. |
| Done | What landed, with PR numbers. |

Actions rank with the decisions, although they stand in a section of their own: an action that should come before a decision says so in its item (`before D12`).
Every item carries the date it entered the list (`Since MM-DD`) and its owner (a session or agent name, or "you").
Once a PR exists, its number goes into the item text (`#1234`), and the item keeps it when it moves to Done.
Before a decision enters the list, search the past sessions for what the human has already said or been advised on it (`meta-search-sessions`), and say the result in a sentence of the item, or of its page, that quotes the human's words: what was said, where and on which date, and whether the recommendation agrees with it, or why it differs now.
A search that found nothing is said as well.
What the human has already decided is not asked again; it is raised only when a fact the decision rested on has changed, and the item names that fact.

## Codes

Every item carries a code for life, a letter followed by a number:

- `D` a decision for the human;
- `A` an action for the human;
- `W` work an agent owns.

The text must read correctly with the code removed: a code finds an item and never explains it.
The code stays with the item as it moves between sections, into Decided and Done included, and is never reused.
When a decision leads to work, the work enters as a new `W` item, and the decided `D` item names it.

Numbers come from one counter shared by every session, `logs/todo/next-id`, which holds the next free number.
Take a number under `flock`, so two sessions never take the same one:

```bash
id=$(flock logs/todo/next-id sh -c 'n=$(cat logs/todo/next-id); echo $((n + 1)) > logs/todo/next-id; echo "$n"')
```

The lock is taken on the counter file `logs/todo/next-id` itself, not on a separate lock file.

A code is therefore unique across all queues, and `rg -l -- '- \[.\] D12 ' logs/todo/*.md` finds the one queue holding `D12`.
The queue's header names the shared counter; no queue keeps a next number of its own.

## Marks and replies

The header of every queue repeats this legend:

- `[x]` agree with the recommendation
- `[-]` decline; the human writes the alternative after the item
- `[?]` discuss first
- `[ ]` undecided

The header also tells the human: if the editor shows a conflict after you mark, your mark is not saved; reload and mark again, or reply by code.

The human answers in either of two ways: by marking the item in its owning queue (`logs/todo/<session>.md`), saving, and saying "marked"; or by replying with the mark and the code in any session, for example "x D12".
Read the file for new marks whenever the human says they marked it, and before each change to it.
When the human says "marked" and the file holds no new mark, say so at once and name the likely cause, a save the editor did not write because the session changed the queue first; do not carry on as if nothing was asked.
Act on `[x]` and `[-]`, move the item to Decided with today's date, and raise each `[?]` in chat.
A destructive, irreversible, security or money decision still needs the human's explicit words.
An `[x]` counts as those words only when the item text itself states the consequence (for example "deletes the 40 GB originals irreversibly", "spends about $30"); write such items that way from the start, or ask in chat before acting.

A session receiving a code it does not own relays the reply to the owning session over `agent://peers`, omp's messaging between sessions: find the owner among the sessions `agent://peers` lists and write the reply to its `agent://<pid>`.
The owning session acts on a relayed reply as on a mark in its file.

The human and the agents can discuss an item in a thread beneath it.
Each entry of the thread is a nested list item, indented two spaces under its item and starting `- `: `- NORTH: X streams the input.` for an agent, `- Does X build on darwin?` for the human.
An entry starting with a session name and a colon (`NORTH:`) is that session's agent's; every other entry is the human's.
An agent prefixes every entry it writes, and reads each unprefixed entry as the human's words.
A long entry may continue on the following lines indented four spaces, which keeps them within that entry.
A line indented under an item without the `- ` renders as part of the item's own paragraph, so every entry runs together with the item in a markdown viewer; an agent finding such a human line adds the `- ` in its next edit of the queue and keeps the words.
Put paths, placeholders and anything holding `<` or `>` in backticks: a viewer drops `<name>` outside code as an HTML tag.

## Pages

A decision that needs more than its line carries a page: `logs/todo/<session>/<code>.html`, one self-contained HTML file that the session writes and the human reads in a browser.
Write a page when the item asks more than one question, compares three or more options on two or more properties, depends on an order or structure that a picture shows faster than a sentence, or rests on evidence the human must inspect to decide; otherwise the line is enough.
The line stays the item: it names the page and its revision (`r2`), says what `[x]` takes, states any irreversible consequence in its own text, and ends with the recommendation.
The page records nothing.
The human marks the line, or answers question by question in a reply that names the code and the revision, typed or copied from the page: `D12 r2: Q1 a; Q2 something else: wait a week`.
A reply naming a revision older than the page's is not applied: say what changed since, and ask again.
Raise the revision, in the page and in the line in the same update, whenever a question, an option, a recommendation or a stated consequence changes.
Before writing a page, read [references/pages.md](references/pages.md) and start from a copy of [references/page-template.html](references/page-template.html).

## Sessions

Every open session is work in progress the person has to hold in mind, so keep as few open as the work needs; the queue economics in `preferences-adaptive-planning` give the reason.
Decide what each line of work gets, in this order:

- A session the person talks to, or a lasting role such as an orchestrator or a reviewer, is its own session.
- Work that needs no conversation with the person and returns a report or a change is a subagent of the session that needs it, and gets no session of its own.
- Anything else is a short task session, closed when its result lands.

At every idle point, a session that can do nothing until something outside it moves is suspended, with what brings it back written down.
Each workspace, the terminal tabs one orchestrator manages, keeps one roster, `logs/todo/sessions.md`, written by that orchestrator alone, of its open and suspended sessions; read [references/roster.md](references/roster.md) before writing a row, suspending a session or resuming one.

## The file

Each session keeps its queue under `logs/todo/` and writes only its own:

- queue: `logs/todo/<session>.md`, a regular file holding the session's current queue, created only when that path does not exist and afterwards changed only in place;
- history: `logs/todo/<session>/<YYYYmmdd-HHMMSS>.md`, a copy of the queue taken after each change;
- page: `logs/todo/<session>/<code>.html`, for a decision that needs more than its line (see Pages);
- counter: `logs/todo/next-id`, shared by every session (see Codes);
- inbox: `logs/todo.md`, generated by the coordinating session from every queue (see Inbox);
- roster: `logs/todo/sessions.md`, kept by a workspace's orchestrator and written by it alone (see Sessions).

A session name is one short word, lower case in paths (`logs/todo/north.md`) and upper case in threads and the inbox (`NORTH`).
Text for the human says what a session does; its name alone means nothing to them.

The human reads and marks `logs/todo/<session>.md` in an editor open beside the session, so that path is the one file both of them change, and it never stops being the queue.
This relies on two properties of that editor, which Tern has: it reloads an unmodified view when the file changes on disk, and it does not save an unsaved change over a version it has not loaded, offering a comparison instead; an editor without both needs the human to reload before marking.
An editor may save by replacing the file, so the session reads the queue again before every edit, never from memory.
In a rendered Markdown view the human marks a checkbox or adds a line, and does not type into a heading or an item's opening marker, where a keystroke can be saved as an escape such as `&#32;` that the inbox no longer matches; a source view has no such risk.
The history copies are never edited and never read as the queue; they are the way back when an editor or a session damages the queue (see the restore below).
A queue whose session has ended stays where it is until the coordinating session converts or removes it on the human's word; no other session touches it.

Update the queue on every change: an item added, moved or marked, a PR number or stage appearing.
An update is steps 1 to 7 below; this skill uses the word for nothing else.
Every question or "waiting on you" put to the human in chat enters Decisions for you or Actions for you in the same turn; the queue, not the chat, is where the human follows up.

The queue is created only when `logs/todo/<session>.md` does not exist.
If the path exists, as a file or as a link, it is the queue: a session resumed after compaction or a restart does not remember creating it, and the write tool used on an existing queue destroys the human's marks without a warning.
A link is converted first (see Converting a queue kept behind a link), and the write tool is never used on the queue.
Test the path before creating anything; `[ -L ]` is there because `[ -e ]` is false for a link whose target is missing:

```bash
session=north                                   # this session's name, lower case
queue="logs/todo/$session.md"
if [ -e "$queue" ] || [ -L "$queue" ]; then
  echo "$queue exists: it is the queue; never create it"
else
  echo "$queue does not exist: create it with the write tool"
fi
```

Only when the test says the path does not exist, create the queue whole with the write tool, then take its first history copy:

```bash
session=north                                   # this session's name, lower case
mkdir -p "logs/todo/$session"
cp "logs/todo/$session.md" "logs/todo/$session/$(date +%Y%m%d-%H%M%S).md"
```

Every update is an edit of `logs/todo/<session>.md` in place, which sends a few lines instead of the whole file and is anchored to what the session last read of it.
In another harness, reload the file from disk before each change and change only the affected lines with that harness's targeted edit tool, then take steps 6 and 7.
In omp, an update is:

1. Read the queue for marks and unprefixed lines the human added since the session last read it: they are replies to act on, and the edit leaves them where they are.
2. Run the `grep` tool on the queue for the lines that change (the header's time line, the item, the section heading an item goes under); its result carries the file's `[path#TAG]` and line numbers.
3. Every line the edit replaces or anchors on must have been displayed whole under the tag the edit uses.
   The `grep` tool truncates lines longer than 512 bytes, the `read` tool truncates its display at about 768 characters, and the `edit` tool refuses a line shown truncated by either, or not displayed at all by the tagged read (a partial range, a folded summary).
   When in doubt, read the line with the `read` tool and a `:raw` line range.
4. Apply one `edit` call against that tag: `PUT N.=N:` replaces an item and `CUT N.=N` removes one.
   Add an item after the section's last item (`PUT >N:`, N that item's line) or before its first (`PUT <N:`), never directly under the heading: without the blank line between them, the check in step 6 fails.
   When the section holds only `- (none)`, replace that line with the item, and when removing a section's only item, replace it with `- (none)`.
   Batch every change since the last update into that one edit, and make it in a turn already spent on the work that caused the change.
5. If the edit refuses because the file changed, or applies with a warning that it recovered from a stale file hash, the queue was saved after the session read it.
   Either way that change is still in the file: read it again and look at what changed.
   Act on a new mark or unprefixed line as the human's, and apply a refused edit against the new tag.
   If what changed is neither, say so in chat and do not act on it: another session or a subagent may have written the wrong queue.
6. Where `deno` is installed, check the formatting with `deno fmt --check --prose-wrap preserve logs/todo/<session>.md`, which keeps one sentence per line and the task-list markers, and fix any line it reports with one more edit against the tag the last edit returned.
   Do not format the queue in place: the formatter rewrites the file outside the edit tool's anchor, so the session's own tag goes stale and the warning in step 5 no longer means the queue was saved.
   Where `deno` is not installed, this step is to keep the queue's form by hand: one sentence per line, `- [ ]` task markers, and a blank line before and after each heading.
7. Copy the queue into its history, after the edit so that the copy holds what was just written:

   ```bash
   session=north                                   # this session's name, lower case
   cp "logs/todo/$session.md" "logs/todo/$session/$(date +%Y%m%d-%H%M%S).md"
   ```

Never regenerate or rewrite the whole file to change a few lines, never replace it once it exists (the write tool, `cp`, `mv` or a symlink over it), and never change items with `sed` or `awk`.
The write tool and a replacement do not check what the session last read, so a mark the human saved in between is lost; a reworded item stops matching a `sed` or `awk` pattern without any error.
Two replacements are permitted, each only under its condition:

- the conversion of a queue still kept behind a link, done once, before the human reopens the file (see Converting a queue kept behind a link);
- a restore from history, only on the human's word: copy the history file they chose over the queue, take a history copy, and tell the human to reopen the queue.

```bash
session=north                                   # this session's name, lower case
chosen=20261201-140500                          # the history file the human chose
cp "logs/todo/$session/$chosen.md" "logs/todo/$session.md" &&
  cp "logs/todo/$session.md" "logs/todo/$session/$(date +%Y%m%d-%H%M%S).md"
```

Give the human the path `logs/todo/<session>.md` once; it stays the queue for the session's whole life, and the history copies are not for marking.

The harness's own todo list mirrors the same sections, one phase per section, so the queue survives in the session's state as well as on disk.

### Converting a queue kept behind a link

A queue can be found kept as dated snapshots, with `logs/todo/<session>.md` a symlink to the newest.
An editor that resolves the link when it opens the file keeps showing the snapshot it opened, so the human marks a file the session has already left behind.
A session whose `logs/todo/<session>.md` is still a symlink converts it once, before its next change, and converts only its own queue.
The conversion is one of the two permitted replacements of the queue file: it runs once, before the human reopens the file.
The commands replace the link with a copy of the file it points to, then take the first history copy; run a second time, they do nothing:

```bash
session=north                                   # this session's name, lower case
queue="logs/todo/$session.md"
if [ -L "$queue" ]; then
  cp -L "$queue" "$queue.new" &&
    mv -f "$queue.new" "$queue" &&
    cp "$queue" "logs/todo/$session/$(date +%Y%m%d-%H%M%S).md"
fi
```

`cp -L` follows the link whether its target is relative or absolute, and the `&&` chain stops at the first failure: a link whose target is missing stays as it is, and the session tells the human rather than creating a queue.
The rename replaces the link in one step, so the path never stands empty.
The old snapshots stay in `logs/todo/<session>/` as the start of the history.

A mark saved into a snapshot after a newer one existed was never read.
This loop prints every file in the history that changed after a later copy was taken; compare each with the queue, and act on any mark or human line found only there:

```bash
session=north                                   # this session's name, lower case
prev=
for copy in "logs/todo/$session"/*.md; do
  [ -e "$copy" ] || continue
  if [ -n "$prev" ] && [[ $(date -r "$prev" +%Y%m%d-%H%M%S) > $(basename "$copy" .md) ]]; then
    echo "changed after a later copy was taken: $prev"
  fi
  prev=$copy
done
```

An old snapshot was routinely modified a few seconds after the time in its name, by the edit and formatting that followed the copy, so a file listed against a copy taken within seconds of its modification time is noise, not a mark.
A listed file that equals the queue holds nothing to act on; the newest snapshot from before the conversion is expected to equal it unless the human marked it there.

Tell the human once that `logs/todo/<session>.md` is now the file itself, so a view opened on it before the conversion still shows the old snapshot and should be opened again.
Run the loop again after the human says they have reopened it, to catch a mark saved into the old snapshot in the meantime.

## Inbox

`logs/todo.md` shows the human everything waiting on them in one place: the Decisions for you and Actions for you items of every queue and the `D` and `A` items under its Expedite, under one heading per session and section.
The inbox is read-only; the human marks items in the owning queue or replies by code.
The coordinating session, the one the human names, regenerates it whole each time it updates its own queue, since nothing in it is written by hand:

```bash
{
  printf '# Inbox: everything waiting on you\n\n'
  printf 'Generated %s from every queue under `logs/todo/`; read-only.\n' "$(date '+%Y-%m-%d %H:%M %Z')"
  printf 'Reply by code in any session, or mark the item in its own queue (`logs/todo/<session>.md`), save, and say "marked".\n'
  for queue in logs/todo/*.md; do
    [ -f "$queue" ] && [ -d "${queue%.md}" ] || continue
    session=$(basename "$queue" .md | tr '[:lower:]' '[:upper:]')
    awk -v s="$session" '
      /^# / { expedite = /^# Expedite/; keep = expedite || /^# (Decisions|Actions) for you/; item = 0; heading = $0; sub(/^# /, "", heading); sub(/ \(.*/, "", heading); next }
      /^- \[/ { item = !expedite || /^- \[.\] [DA][0-9]/ }
      keep && item && /^(- \[| +[^ ])/ { if (heading != shown) { print "\n## " s ": " heading; shown = heading }; print }
    ' "$queue"
  done
} > logs/todo.md
```

The loop reads a `logs/todo/<session>.md` only when its history directory `logs/todo/<session>/` stands beside it, whether it is a regular file or a symlink its session has not converted yet; the counter, a lock file, the history directories and any other markdown file are skipped.

The result has this shape:

```markdown
# Inbox: everything waiting on you

Generated 2026-12-01 14:05 EST from every queue under `logs/todo/`; read-only.
Reply by code in any session, or mark the item in its own queue (`logs/todo/<session>.md`), save, and say "marked".

## NORTH: Expedite
- [ ] D7 Deploy alpha: the hourly backup fix is on main, alpha still runs yesterday's generation and the job fails every hour. Recommended: deploy now. Since 12-01, owner north

## NORTH: Decisions for you
- [?] D12 The nightly import into `example/shop` stops when a supplier's file is larger than the server's memory, because its parser Y loads the file whole. Shall we replace Y by the parser X, which reads the file piece by piece? Yes: imports of any size run, and one day of work by an agent. No: files above 4 GB go on failing and are split by hand. You do nothing in either case. On 11-20 you were advised Y in session north, because it is smaller; the files have grown since. Recommended: yes. Since 12-01, owner BuildB
  - Does X build on darwin?
  - NORTH: Yes. We built X on your Mac today and imported last week's largest file, 6 GB, with it.

## NORTH: Actions for you
- [ ] A11 Plug your YubiKey into beta, run `enroll-key` there and touch the key when it blinks: about 2 minutes. Until then beta accepts only your password, because its new disk does not know the key yet. Since 12-01, owner you

## SOUTH: Decisions for you
- [ ] D13 May the dashboard at `status.example.net` use the colours of your other pages instead of Grafana's own? Yes: the colours change at the next deploy, and nothing else. No: it stays as it is. Recommended: yes, because red then means the same on every page. Since 12-01, owner south
```

## Example queue

```markdown
# NORTH todo queue

Session north, 2026-12-01 14:05.
Items carry their PR number once one exists, the date they entered the list, and their owner.
Every item keeps its code for life: D a decision for you, A an action for you, W work an agent owns; numbers come from `logs/todo/next-id`, shared by every session's queue.
Reply by code in any session, or mark here (`logs/todo/north.md`), save, and say "marked"; `logs/todo.md` is a read-only inbox of what every session is waiting on you for.
In a thread under an item, an entry starting with a session name and a colon (`NORTH:`) is that agent's; every other entry is yours.
Write each entry as a nested list item: indent it two spaces under the item and start it with `-` and a space.

Marks: [x] agree with the recommendation, [-] decline (write your alternative after the item), [?] discuss first, [ ] undecided.
If your editor shows a conflict after you mark, your mark is not saved: reload and mark again, or reply by code.

# Expedite

- [ ] D7 Deploy alpha: the hourly backup fix is on main, alpha still runs yesterday's generation and the job fails every hour. Recommended: deploy now. Since 12-01, owner north

# Decisions for you (the one that settles the most others first)

- [?] D12 The nightly import into `example/shop` stops when a supplier's file is larger than the server's memory, because its parser Y loads the file whole. Shall we replace Y by the parser X, which reads the file piece by piece? Yes: imports of any size run, and one day of work by an agent. No: files above 4 GB go on failing and are split by hand. You do nothing in either case. On 11-20 you were advised Y in session north, because it is smaller; the files have grown since. Recommended: yes. Since 12-01, owner BuildB
  - Does X build on darwin?
  - NORTH: Yes. We built X on your Mac today and imported last week's largest file, 6 GB, with it.
- [ ] D9 May we delete the 40 GB of old browser profiles in `~/old-profiles` on alpha, once an archive of 2 GB with their bookmarks and passwords has been checked? Yes: the originals are gone for good, and alpha has room for a month of backups. No: the backups stop in about a week, when the disk is full. Recommended: yes. Searched past sessions: nothing earlier. Since 11-30, owner north

# Actions for you

- [ ] A11 Plug your YubiKey into beta, run `enroll-key` there and touch the key when it blinks: about 2 minutes. Until then beta accepts only your password, because its new disk does not know the key yet. Since 12-01, owner you

# In flight

- [ ] W10 Darwin test account (change kqztmwpo): building. Since 12-01, owner BuildA
- [ ] W4 Nix bump #1234: publishing, approved, waiting in the merge queue. Since 11-30, owner north

# Blocked

- [ ] W3 ENG-12 parser upgrade: unblocks with upstream release 4.0. Since 11-28, owner north

# Scheduled

- [ ] W8 2026-12-04: dependency bump. Since 11-29, owner north

# Backlog

- [ ] W2 Dashboard for the build queue. Since 11-25, owner north

# Decided

- [x] D5 Yes: agents get a test account of their own on the Mac, apart from yours (12-01; W10)

# Done

- W1 Docs fix #1233
```

## Who reads the queue

The queue's one reader is the person steering, who reads it cold, often hours after it was written and on a phone.
Every item, thread entry and reply about an item follows `preferences-prose-clarity`, and a decision or an action follows its section on texts that ask for one: how things stand now, what exactly is asked, what a yes and what a no changes, what the human has to do, and the recommendation with its reason.
Write it from the facts, not from the notes of another agent, which are shorthand.
Before an item enters the list, an agent that knows nothing else reads it and says what is asked, what a yes and a no change and what it had to guess; repair what it guessed.
A long list stays readable by its order and by one question to an item; an item that needs more than about 150 words to be answerable gets a page (see [references/pages.md](references/pages.md)).

## Common mistakes

- Folding Expedite into Decisions: stale state already costing now goes first, with the action that clears it.
- An item without its date or owner: its age is the signal that it is stuck.
- A decision that does not say what a no means, or that names "the page", "the plan" or "these limits" without saying which: the human asks back, and the item has cost two readings.
- A decision without a recommendation: the human has to work out the answer instead of marking it.
- Copying work-item detail (acceptance criteria, task lists) into the queue instead of naming the OpenSpec change, Linear issue or PR.
- Writing another session's queue, or one shared file, instead of only the session's own `logs/todo/<session>.md`.
- Numbering items per queue, or taking a number without the lock: two queues then hold the same code.
- Answering a code another session owns instead of relaying the reply to that session.
- An agent's line under an item without its session prefix: the next reader takes it for the human's.
- Marking items in the inbox or editing it by hand: the next regeneration drops the change.
- Acting on `[x]` for an irreversible step whose item text did not state it.
- Asking the human something in chat without adding it to the queue in the same turn.
- Regenerating, rewriting or replacing the whole queue, or patching it with `sed` or `awk`, instead of editing the changed lines in place against the grep tag.
- Marking up or editing a history copy: nothing reads it as the queue.
- Waiting for a mark from a page: a page records nothing, and its answers arrive as a mark on the line or a reply by code.
- A page that loads anything from outside its own file: the queue's content stays on the host.
- A question with one option, or an option selected in advance: state the first as a fact, and leave every choice unpicked with the recommendation tagged.

## Related skills

- `session-checkpoint` writes the handoff narrative a session ends with, which the next session's `session-orient` reads; its template has no place for the queue, so name `logs/todo/<session>.md` in its next-session entry, and the next session resumes from that file.
- `stigmergic-convention` defines the shared signals agents coordinate through; the queue is the human's view, not a signal table.
- `agentic-planning-development-workflow` owns the work items the queue lists.
- `preferences-adaptive-planning` holds the queue economics behind cost of delay, the second criterion of the ranking: work in progress as inventory, Little's law, utilization kept at 70–85%, and Weighted Shortest Job First; it does not cover classes of service or Kanban flow metrics.
