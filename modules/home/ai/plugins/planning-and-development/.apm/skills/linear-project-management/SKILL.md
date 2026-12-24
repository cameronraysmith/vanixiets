---
name: linear-project-management
description: Conventions for work kept in Linear and the workspace safety gate that comes before every Linear write. Load before proposing or making any change in Linear; when writing, assigning, labelling, sizing, triaging or closing an issue; when structuring a project, milestone or cycle; or when deciding what belongs in Linear, in an OpenSpec change, in beads or in a pull request.
---

# Linear project management hub

This hub states where work is recorded, how an issue is shaped, and how the right Linear workspace is made certain.
Read [the workspace safety gate](references/linear-workspace-safety-gate.md) before proposing any change in Linear.

## Who holds what

One layer holds each thing, and no layer is mirrored into another, because trackers that hold the same list drift apart.

- Linear holds the business "what" and the state of work: which issues exist, what state each is in, who has it, and what blocks it.
- The OpenSpec change holds the requirements, the design and the steps (`tasks.md`).
- beads holds local dependencies where a complex task needs a finer drill-down, and is the task ledger only in Manual mode.
- The execution mode decides which list of steps counts; `agentic-planning-development-workflow` owns that choice.

Work decomposes as Initiative > Project > Milestone > Issue; a cycle only schedules and is not a level.

## Contents

| Area | File | Read it for |
|---|---|---|
| Linear | [linear-workspace-safety-gate.md](references/linear-workspace-safety-gate.md) | Confirming the workspace before any write, and how linear-cli chooses credentials |
| Linear | [linear-conventions.md](references/linear-conventions.md) | Issue body, assignee and labels, who may close what, and where the state of work lives |
| GitHub | [github-overview.md](references/github-overview.md) | How a pull request relates to the change and to Done |
| beads | [beads-overview.md](references/beads-overview.md) | The optional drill-down, the ledger of Manual mode, and how an epic maps to a Linear parent issue |
| Method | [method-overview.md](references/method-overview.md) | Initiative, project, milestone, issue and cycle; sizing; triage, backlog and deferral; `[SYNC]` markers |

## Neighbours

- The bundled linear-cli skill, or `linear skill show`, has the commands.
- `openspec-linear-sync` binds an issue to an OpenSpec change and moves its state.
- `agentic-planning-development-workflow` moves work across the board.
