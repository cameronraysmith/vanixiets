---
name: operator-decision-queue
description: >-
  Use when one orchestrating session coordinates several agents and the person steering it faces many decisions and hands-on actions, and is asked to "switch to decision-queue mode", keep a todo or decision queue for the human, or resume one from `logs/todo-*.md`.
  Not for small single-agent sessions.
disable-model-invocation: true
---

# Operator decision queue

Invoke by name: `operator-decision-queue` (for example "switch to decision-queue mode").

The orchestrator keeps one categorized queue for the human steering it, as a markdown file the human marks and the orchestrator acts on.
The queue lists work; it does not own it.
OpenSpec changes and Linear issues stay the work items, routed as `agentic-planning-development-workflow` describes; a queue item names the change, issue or PR it concerns.

## Why

When agents implement cheaply, the human's attention and the shared verification capacity (builds, CI, deploys) are the constraints, so that is where work-in-progress limits belong.
Everything the human must decide or do sits in one place, ordered by cost of delay.
An item's age predicts trouble: an item sitting for days is blocked, misunderstood or unwanted, so every item carries the date it entered the list.
Items differ in class of service: stale state that already costs now (Expedite) jumps the queue; dated work (Scheduled) waits for its date.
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
| Done today | What landed today, with PR numbers. |

Every item carries the date it entered the list (`Since MM-DD`) and its owner (a session or agent name, or "you").
Once a PR exists, its number goes into the item text (`#1234`), and the item keeps it when it moves to Done today.

## Marks

The header of every snapshot repeats this legend:

- `[x]` agree with the recommendation
- `[-]` decline; the human writes the alternative after the item
- `[?]` discuss first
- `[ ]` undecided

Read the file for new marks whenever the human says they marked it, and before each re-export.
Act on `[x]` and `[-]`, move the item to Decided with today's date, and raise each `[?]` in chat.
A destructive, irreversible, security or money decision still needs the human's explicit words.
An `[x]` counts as those words only when the item text itself states the consequence (for example "deletes the 40 GB originals irreversibly", "spends about $30"); write such items that way from the start, or ask in chat before acting.

## The file

Each session writes its own snapshot and its own stable link, so several sessions can share a checkout without overwriting each other:

- snapshot: `logs/todo-<session>-<YYYYmmdd-HHMMSS>.md`, a new file on every change;
- stable link: `logs/todo-<session>.md`, a symlink to the newest snapshot;
- `logs/todo.md`: pointed at the session's snapshot only by the session the human names as coordinator.

Re-export on every change: an item added, moved or marked, a PR number or stage appearing.
Every question or "waiting on you" put to the human in chat enters Decisions for you or Actions for you in the same turn; the queue, not the chat, is where the human follows up.

Create the first snapshot whole with the write tool.
Every later snapshot is a copy of the previous one changed only where it changed, which sends a few lines instead of the whole file and refuses to apply if the file moved underneath:

```bash
session=orch-a                                # this session's name
prev=$(readlink "logs/todo-$session.md")
snapshot="todo-$session-$(date +%Y%m%d-%H%M%S).md"
cp "logs/$prev" "logs/$snapshot"
ln -sfn "$snapshot" "logs/todo-$session.md"
ln -sfn "$snapshot" logs/todo.md              # coordinator session only
```

Then, in omp:

1. Run the `grep` tool on the new snapshot for the lines that change (the header's time line, the item, the section heading an item goes under); its result carries the file's `[path#TAG]` and line numbers.
2. Apply one `edit` call against that tag: `PUT N.=N:` replaces an item, `CUT N.=N` removes one, `PUT >N:` adds one under the heading on line N.
3. Batch every change since the last snapshot into that one edit, and take the copy step in a turn already spent on the work that caused the change.

Never rewrite the whole file to change a few lines, and never change items with `sed` or `awk`: a reworded item stops matching their pattern without any error.

Give the human the stable link once; afterwards each re-export only changes its target.

The harness's own todo list mirrors the same sections, one phase per section, so the queue survives in the session's state as well as on disk.

## Example snapshot

```markdown
# orch-a todo snapshot

Session orch-a, 2026-12-01 14:05. Items carry their PR number once one exists, the date they entered the list, and their owner.

Marks: [x] agree with the recommendation, [-] decline (write your alternative after the item), [?] discuss first, [ ] undecided.

# Expedite
- [ ] Deploy alpha: the hourly backup fix is on main, alpha still runs yesterday's generation and the job fails every hour. Recommended: deploy now. Since 12-01, owner orch-a

# Decisions for you (ordered by cost of delay)
- [ ] Parser library for the import change: X or Y. Recommended: X. Since 12-01, owner BuildB
- [ ] Old browser profiles: archive (2 GB), then delete the 40 GB originals irreversibly. Recommended: yes. Since 11-30, owner orch-a

# Actions for you
- [ ] Plug the YubiKey into beta and touch it to re-enroll: at beta, about 2 minutes. Since 12-01, owner you

# In flight
- [ ] Darwin test account (change kqztmwpo): building. Since 12-01, owner BuildA
- [ ] Nix bump #1234: publishing, approved, waiting in the merge queue. Since 11-30, owner orch-a

# Blocked
- [ ] ENG-12 parser upgrade: unblocks with upstream release 4.0. Since 11-28, owner orch-a

# Scheduled
- [ ] 2026-12-04: dependency bump. Since 11-29, owner orch-a

# Backlog
- [ ] Dashboard for the build queue. Since 11-25, owner orch-a

# Decided
- [x] Keep one queue per session in logs/ (12-01)

# Done today
- Docs fix #1233
```

## Common mistakes

- Folding Expedite into Decisions: stale state already costing now goes first, with the action that clears it.
- An item without its date or owner: its age is the signal that it is stuck.
- A decision without a recommendation: the human has to work out the answer instead of marking it.
- Copying work-item detail (acceptance criteria, task lists) into the queue instead of naming the OpenSpec change, Linear issue or PR.
- Overwriting one fixed file, or another session's file, instead of a new snapshot behind the session's own stable link.
- Acting on `[x]` for an irreversible step whose item text did not state it.
- Asking the human something in chat without adding it to the queue in the same turn.
- Rewriting the whole snapshot, or patching it with `sed` or `awk`, instead of copying it and editing the changed lines against the grep tag.

## Related skills

- `session-checkpoint` hands the session over; the handover names the stable link, and the next session resumes from that file.
- `stigmergic-convention` defines the shared signals agents coordinate through; the queue is the human's view, not a signal table.
- `agentic-planning-development-workflow` owns the work items the queue lists.
- `preferences-adaptive-planning` holds the flow theory behind the sections.
