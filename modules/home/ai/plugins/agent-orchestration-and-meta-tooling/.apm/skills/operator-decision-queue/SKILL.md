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
Everything the human must decide or do sits in one place, ordered by cost of delay.
An item's age predicts trouble: an item sitting for days is blocked, misunderstood or unwanted, so every item carries the date it entered the list.
Items differ in class of service: stale state that already costs now (Expedite) jumps the queue; dated work (Scheduled) waits for its date.
Two sessions writing one file overwrite each other's edits, so every session writes only its own queue.
Codes numbered per queue collide, two queues each holding a `D3`, so every queue numbers its items from one shared counter and a code names one item everywhere.
The theory (Reinertsen's flow principles, Little's law, WIP limits, Kanban flow metrics) is in `preferences-adaptive-planning`.

## Sections

The file has these sections, in this order, and keeps every heading even when a section is empty (write `- (none)`).

| Section | What goes in it |
|---|---|
| Expedite | Stale state already on `main` or a host that is costing now: a fix merged but not deployed, a failing job, a host behind. |
| Decisions for you | One-line decisions, ordered by cost of delay, each ending with `Recommended: <choice>.` |
| Actions for you | Things the human does at a machine: what, on which machine, roughly how long. |
| In flight | Stage (building, verifying, publishing, deploying), owner, and change id or PR. |
| Blocked | Each item with what unblocks it. |
| Scheduled | Each item with its date. |
| Backlog | Accepted work not started. |
| Decided | The human's marks, each with the date decided. |
| Done | What landed, with PR numbers. |

Every item carries the date it entered the list (`Since MM-DD`) and its owner (a session or agent name, or "you").
Once a PR exists, its number goes into the item text (`#1234`), and the item keeps it when it moves to Done.

## Codes

Every item carries a code for life, a letter followed by a number:

- `D` a decision for the human;
- `A` an action for the human;
- `W` work an agent owns.

The code stays with the item as it moves between sections, into Decided and Done included, and is never reused.
When a decision leads to work, the work enters as a new `W` item, and the decided `D` item names it.

Numbers come from one counter shared by every session, `logs/todo/next-id`, which holds the next free number.
Take a number under `flock`, so two sessions never take the same one:

```bash
id=$(flock logs/todo/next-id sh -c 'n=$(cat logs/todo/next-id); echo $((n + 1)) > logs/todo/next-id; echo "$n"')
```

A code is therefore unique across all queues, and `rg -l -- '- \[.\] D12 ' logs/todo/*.md` finds the one queue holding `D12`.
A snapshot's header names the shared counter; no queue keeps a next number of its own.

## Marks and replies

The header of every snapshot repeats this legend:

- `[x]` agree with the recommendation
- `[-]` decline; the human writes the alternative after the item
- `[?]` discuss first
- `[ ]` undecided

The human answers in either of two ways: by marking the item in its owning queue (`logs/todo/<session>.md`), saving, and saying "marked"; or by replying with the mark and the code in any session, for example "x D12".
Read the file for new marks whenever the human says they marked it, and before each new snapshot.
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
A line indented under an item without the `- ` renders as part of the item's own paragraph, so every entry runs together with the item in a markdown viewer; an agent carrying such a human line into the next snapshot adds the `- ` and keeps the words.
Put paths, placeholders and anything holding `<` or `>` in backticks: a viewer drops `<name>` outside code as an HTML tag.

## The file

Each session keeps its queue under `logs/todo/` and writes only its own:

- snapshots: `logs/todo/<session>/<YYYYmmdd-HHMMSS>.md`, a new file on every change;
- stable link: `logs/todo/<session>.md`, a symlink to the session's newest snapshot;
- counter: `logs/todo/next-id`, shared by every session (see Codes);
- inbox: `logs/todo.md`, generated by the coordinating session from every queue (see Inbox).

A session name is one short word, lower case in paths (`logs/todo/north/`) and upper case in threads and the inbox (`NORTH`).

Re-export on every change: an item added, moved or marked, a PR number or stage appearing.
Every question or "waiting on you" put to the human in chat enters Decisions for you or Actions for you in the same turn; the queue, not the chat, is where the human follows up.

Create the first snapshot whole with the write tool.
Every later snapshot is a copy of the previous one changed only where it changed, which sends a few lines instead of the whole file and refuses to apply if the file moved underneath.
Before copying, read the current snapshot for marks and unprefixed lines the human added since it was written: the copy carries them forward, and they are replies to act on.

```bash
session=north                                   # this session's name, lower case
prev=$(readlink "logs/todo/$session.md")        # north/<stamp>.md
stamp=$(date +%Y%m%d-%H%M%S)
cp "logs/todo/$prev" "logs/todo/$session/$stamp.md"
ln -sfn "$session/$stamp.md" "logs/todo/$session.md"
```

Then, in omp:

1. Run the `grep` tool on the new snapshot for the lines that change (the header's time line, the item, the section heading an item goes under); its result carries the file's `[path#TAG]` and line numbers.
2. Read every changed line longer than 512 bytes with the `read` tool and a `:raw` line range: the `grep` tool truncates such lines, and the `edit` tool refuses a line it has not seen whole.
3. Apply one `edit` call against that tag: `PUT N.=N:` replaces an item, `CUT N.=N` removes one, `PUT >N:` adds one under the heading on line N.
4. Batch every change since the last snapshot into that one edit, and take the copy step in a turn already spent on the work that caused the change.
5. Format the new snapshot with `deno fmt --prose-wrap preserve`, which keeps one sentence per line and the task-list markers.

Never regenerate or rewrite the whole file to change a few lines, and never change items with `sed` or `awk`: a reworded item stops matching their pattern without any error.

Give the human the stable link once; afterwards each re-export only changes its target.

The harness's own todo list mirrors the same sections, one phase per section, so the queue survives in the session's state as well as on disk.

## Inbox

`logs/todo.md` shows the human everything waiting on them in one place: the Decisions for you and Actions for you items of every queue, under one heading per session and section.
The inbox is read-only; the human marks items in the owning queue or replies by code.
The coordinating session, the one the human names, regenerates it whole each time it re-exports its own queue, since nothing in it is written by hand:

```bash
{
  printf '# Inbox: everything waiting on you\n\n'
  printf 'Generated %s from every queue under `logs/todo/`; read-only.\n' "$(date '+%Y-%m-%d %H:%M %Z')"
  printf 'Reply by code in any session, or mark the item in its own queue (`logs/todo/<session>.md`), save, and say "marked".\n'
  for queue in logs/todo/*.md; do
    [ -L "$queue" ] || continue
    session=$(basename "$queue" .md | tr '[:lower:]' '[:upper:]')
    awk -v s="$session" '
      /^# / { keep = /^# (Decisions|Actions) for you/; heading = $0; sub(/^# /, "", heading); sub(/ \(.*/, "", heading); next }
      keep && /^(- \[| +[^ ])/ { if (heading != shown) { print "\n## " s ": " heading; shown = heading }; print }
    ' "$queue"
  done
} > logs/todo.md
```

The result has this shape:

```markdown
# Inbox: everything waiting on you

Generated 2026-12-01 14:05 EST from every queue under `logs/todo/`; read-only.
Reply by code in any session, or mark the item in its own queue (`logs/todo/<session>.md`), save, and say "marked".

## NORTH: Decisions for you
- [?] D12 Parser library for the import change: X or Y. Recommended: X. Since 12-01, owner BuildB
  - NORTH: X streams the input; Y loads it whole.
  - Does X build on darwin?

## NORTH: Actions for you
- [ ] A11 Plug the YubiKey into beta and touch it to re-enroll: at beta, about 2 minutes. Since 12-01, owner you

## SOUTH: Decisions for you
- [ ] D13 Dashboard colours: the fleet palette or the default. Recommended: the fleet palette. Since 12-01, owner south
```

## Example snapshot

```markdown
# NORTH todo snapshot

Session north, 2026-12-01 14:05.
Items carry their PR number once one exists, the date they entered the list, and their owner.
Every item keeps its code for life: D a decision for you, A an action for you, W work an agent owns; numbers come from `logs/todo/next-id`, shared by every session's queue.
Reply by code in any session, or mark here (`logs/todo/north.md`), save, and say "marked"; `logs/todo.md` is a read-only inbox of what every session is waiting on you for.
In a thread under an item, an entry starting with a session name and a colon (`NORTH:`) is that agent's; every other entry is yours.
Write each entry as a nested list item, two spaces and `- ` under the item.

Marks: [x] agree with the recommendation, [-] decline (write your alternative after the item), [?] discuss first, [ ] undecided.

# Expedite

- [ ] D7 Deploy alpha: the hourly backup fix is on main, alpha still runs yesterday's generation and the job fails every hour. Recommended: deploy now. Since 12-01, owner north

# Decisions for you (ordered by cost of delay)

- [?] D12 Parser library for the import change: X or Y. Recommended: X. Since 12-01, owner BuildB
  - NORTH: X streams the input; Y loads it whole.
  - Does X build on darwin?
- [ ] D9 Old browser profiles: archive (2 GB), then delete the 40 GB originals irreversibly. Recommended: yes. Since 11-30, owner north

# Actions for you

- [ ] A11 Plug the YubiKey into beta and touch it to re-enroll: at beta, about 2 minutes. Since 12-01, owner you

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

- [x] D5 Build the darwin test account (12-01; W10)

# Done

- W1 Docs fix #1233
```

## Common mistakes

- Folding Expedite into Decisions: stale state already costing now goes first, with the action that clears it.
- An item without its date or owner: its age is the signal that it is stuck.
- A decision without a recommendation: the human has to work out the answer instead of marking it.
- Copying work-item detail (acceptance criteria, task lists) into the queue instead of naming the OpenSpec change, Linear issue or PR.
- Writing another session's queue, or one shared file, instead of a new snapshot behind the session's own stable link.
- Numbering items per queue, or taking a number without the lock: two queues then hold the same code.
- Answering a code another session owns instead of relaying the reply to that session.
- An agent's line under an item without its session prefix: the next reader takes it for the human's.
- Marking items in the inbox or editing it by hand: the next regeneration drops the change.
- Acting on `[x]` for an irreversible step whose item text did not state it.
- Asking the human something in chat without adding it to the queue in the same turn.
- Regenerating or rewriting the whole snapshot, or patching it with `sed` or `awk`, instead of copying it and editing the changed lines against the grep tag.

## Related skills

- `session-checkpoint` hands the session over; the handover names the stable link, and the next session resumes from that file.
- `stigmergic-convention` defines the shared signals agents coordinate through; the queue is the human's view, not a signal table.
- `agentic-planning-development-workflow` owns the work items the queue lists.
- `preferences-adaptive-planning` holds the flow theory behind the sections.
