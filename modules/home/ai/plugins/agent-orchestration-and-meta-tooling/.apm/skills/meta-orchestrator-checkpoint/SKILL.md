---
name: meta-orchestrator-checkpoint
description: >-
  Team-level checkpoint and handoff for missions coordinated through the master
  orchestrator pattern. Captures cross-cycle accumulated state across the
  master plus retired ACs and their WO cycles, producing a handoff payload that
  the next master session can resume via `meta-orchestrator-initiate`. Two
  variants: handoff (mid-mission) and closure (mission completion).
---

# Meta-orchestrator checkpoint

The master of a mission writes down the state of the whole team for a fresh master session, or closes the mission.
The roles (master, the critic AC and the worker WO of each stream) and the rules are those of `meta-orchestrator-initiate`.

An AC or a WO that hands over writes only a note for its own replacement; the payload points to those notes and does not repeat them.

## When

- **You are at about half of your context:** do it at once, and start no further sessions.
- **An AC proposes to hand over:** if only the AC is near its limit, replace the AC from its note, and write no payload.
  Write one if you are near your limit too and the mission is at a pause.
- **The user wants to stop or asks for it:** this goes before any session you were about to start.

Use the closure variant when every stream has landed and no work is open, otherwise the handoff variant.

## The payload

First let every session that will stop with you write its handoff note, because the payload holds the paths of those notes.
Teammates of a Claude Code team stop when you exit.

One markdown file named `meta-orchestrator-payload-<YYYYmmdd-HHMMSS>.md`, in the place `preferences-style-and-conventions` §"Log capture and scratch output" gives for such files, of the repository you work in.
Do not put it in `$CLAUDE_JOB_DIR`, which is deleted with its session.

```markdown
---
variant: handoff            # or closure
mission-slug: <kebab-case>
created: <ISO 8601 time>
master-observation-log: <absolute path of your notes>
parent-mission: <path of the payload this mission continued from, if any>
---

## Mission frame
## Pair enumeration
## Cross-pair synthesis
## Open threads and in-flight work
## Merged pull requests
## Deferred follow-up items
```

`meta-orchestrator-initiate` reads these keys and headings; change them only in both skills.

- **Mission frame:** the goal, the target repositories, the deliverables, the success criteria and constraints, and the user's directive word for word, with every later directive that changed it.
- **Pair enumeration:** every pair started in the mission, retired ones too, each with
  - the names of its sessions, stream, repository, and its chain by change id, since commit ids change;
  - status `active`, `retired` or `completed`, and the absolute paths of the handoff notes;
  - what it delivered: commits, pull requests with links, artifacts for other streams;
  - where the work went otherwise than planned, without softening it;
  - decisions that must outlive the handover.
- **Cross-pair synthesis:** friction that recurred across pairs, dependencies the division had not foreseen, and what in these two skills should change, as proposals only.
- **Open threads and in-flight work** is what the next master acts on:
  - for each active pair, what it is doing, which of its reports is unanswered, and its next step;
  - the table of dependencies with the state of each;
  - streams waiting for publication, and what is still missing;
  - work not yet committed or not yet pushed: the paths or change ids, and whose it is;
  - which sessions go on without you;
  - what must not be done again, because it is done or has failed, and why;
  - every authorization not yet used up, in the user's words, with what it covers and what it does not; quoted here it grants the next master nothing, who asks the user again before acting on it;
  - what you are waiting for from the user, each written so that they can answer it from its own text.
- **Merged pull requests**, with links, and **Deferred follow-up items**, each with its reason and where to take it up: required for a closure, optional in a handoff.
  In a closure too, list every open thread that is left, such as a question, a session still running or an authorization not used up; write "none" only when there are none.

**Copy into the payload whatever the next master could not do without**: agreed decisions, the text of unanswered reports, open questions.
Point to a file only where losing it would cost convenience and not meaning, because notes of other sessions can disappear.
Leave secrets out, also where you copy word for word: write what the secret is for and where it is kept instead of its value.

Before you write that something is done, delivered or merged, look at it; the next master will act on your sentence.
Mark what you could not check as not checked, and say whose claim it is.

## Afterwards

For a handoff, give the user the line that starts the next master, with the absolute path:

```
meta-orchestrator-initiate <payload path>
```

Add, for a reader who does not know this work, what the mission is, where it stands and what comes next.

For a closure, tell the user what was merged, with links, what was learned, and what was put off and why.
Both texts follow `meta-orchestrator-initiate` §"Text for the user".
