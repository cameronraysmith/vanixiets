---
name: agentic-planning-development-workflow
description: State-machine router across a Linear-canonical board with an AFK/HIL/Manual execution-mode fork. Load when selecting an execution mode for a change, driving the agentic planning-and-development board, or routing a change between board states.
---

# Agentic planning and development workflow

This skill moves a unit of work across a board whose states are Linear's own, and lets a person choose how the work between two of those states is done.
It dispatches to other skills and repeats none of their logic:

- `linear-project-management` has the Linear conventions and the workspace safety gate.
- `openspec-linear-sync` binds one Linear issue to one OpenSpec change and writes the states.
- The `openspec-*` and superpowers skills do the spec-first work, joined by the project's configured schema (the superpowers-bridge).

Linear holds the business "what" and the state of the work; the change holds the "how" and its steps.

## Before any Linear call

Pass the gate in `linear-project-management` `references/linear-workspace-safety-gate.md`.
In short: `LINEAR_API_KEY` and `LINEAR_WORKSPACE` are unset, `linear auth whoami --workspace <slug>` reports the workspace the person means, personal or work, and every later command, reads included, carries `--workspace <slug>`.
If the workspace cannot be confirmed, write nothing to Linear and go on with the local work.

## The board

Backlog, Todo, In Progress, In Review and Done are the active states, passed in this order.
Each forward transition fires on exactly one condition, here for HIL:

| Gate | Transition | Fires when |
|---|---|---|
| readiness | Backlog to Todo | `proposal.md` is committed |
| apply | Todo to In Progress | the first `- [x]` stands in `tasks.md` |
| In-Review | In Progress to In Review | `verify.md` is created |
| archive | In Review to Done | `openspec archive` has succeeded, and nothing else |

- A change with `brainstorm.md` but no `proposal.md` stays in Backlog.
- Canceled and Duplicate carry no active work and can be reached from every active state except Done.
- In Review has two gates in this order, code review (`roborev`) and documentation review (`documenter`). A person gives both verdicts, and both must approve before the archive.
- A rejection at either gate, or a `verify.md` marked FAIL, sends the unit back to In Progress above the mode fork. After three such rounds by default the board stops and asks the person.

[references/board-and-gates.md](references/board-and-gates.md) has the signals of the other modes, the two gates, the way back and the alignment of specs with `.feature` files before apply.

## The execution-mode fork

At the boundary from Todo to In Progress a person picks the mode, for each issue.
Never derive it from a Linear label.
The mode fixes the one task ledger that counts, and all three modes meet again at In Review.

| Mode | Who does the work | Ledger |
|---|---|---|
| AFK | the Claude Code Workflows feature, without a prompt at each step | the checkboxes of its plan |
| HIL | the `openspec-*` and superpowers skills, with the person deciding at brainstorm, proposal and apply | `tasks.md` of the change |
| Manual | the agent itself, in four steps with the person | the beads issues |

- A unit that comes back keeps its mode unless the person overrides it.
- AFK cannot be run from end to end yet: what it dispatches to, and what signals that the work is verified, is confirmed with the person at the apply gate.

Read [references/execution-modes.md](references/execution-modes.md) before the person chooses, and for Manual mode's four steps.

## HIL, step by step

Once per repository, `openspec-linear-sync` sets up `openspec/linear.yaml` with the team and project the person chose.
Then for each change:

1. Place the unit on the board; the person picks HIL.
2. `openspec-ff-change` writes every planning artifact of the schema that `openspec/config.yaml` names. When `proposal.md` exists, `openspec-linear-sync` writes the binding into its frontmatter, seeds the issue's description without replacing a person's words, and sets Todo.
3. `openspec-apply-change` works through `tasks.md`. Settle the isolation first, see [references/hil-isolation.md](references/hil-isolation.md).
4. `openspec-verify-change` writes `verify.md`. Then come code review and documentation review.
5. `openspec-continue-change` writes the retrospective, while the unit is In Review.
6. `openspec-archive-change`, in this order: readiness checks, spec sync, archive, mirror to Linear, Done.

Where the person wants to look at each artifact before the next, use `openspec-new-change` and then `openspec-continue-change` once per artifact instead of step 2.

The design, tasks and verify steps of the schema `superpowers-bridge-wrspm` name the skills for drawing the map of a codebase, checking a design whose correctness depends on order, and keeping specification and code in agreement.
Under another schema, ask at the design step whether `spec-anchored-architecture` or `design-model-checking` applies, and open `refinement-driven-development` when specification and code differ.

## Isolation and integration

In a jj checkout the apply phase works on a chain of the shared development join by default, not in a tree of its own.
Never describe or move the empty `[wip]` commit at `@`: other sessions write into it at the same time.
Integration, and any pull request, waits for the person's decision.

## References

| File | Read it when |
|---|---|
| [references/board-and-gates.md](references/board-and-gates.md) | a unit is to change state, is in review, or comes back |
| [references/execution-modes.md](references/execution-modes.md) | a mode is chosen, or the mode is Manual |
| [references/hil-isolation.md](references/hil-isolation.md) | the apply phase begins in a jj checkout, or a tool asks to create a worktree |
| [references/codex-review.md](references/codex-review.md) | code review is due and the codex CLI is to give a second opinion |
