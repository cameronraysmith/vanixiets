# Linear conventions

Before any change in Linear, pass the gate in [linear-workspace-safety-gate.md](linear-workspace-safety-gate.md).

## Issue body

The body has three sections and no others:

- TL;DR: one sentence on what the issue delivers.
- Deliverables: what will exist when it is complete.
- Acceptance Criteria: how completeness is judged.

Status and progress never stand in the body, neither "in progress" nor "blocked on X" nor a checklist of finished work.
They belong in the fields (state, assignee, labels, cycle) and in comments.

The title and body stand alone: a reader who opens only the issue learns what outcome it delivers, why it matters, and how completion is judged.
They carry no stage, wave or task numbers, conversational codes, agent or session names, or jj change ids; `preferences-style-and-conventions` §Terms the reader can resolve says which terms belong there.
A comment on progress may cite one of the issue's own Deliverables, or a task number of the bound OpenSpec change with the change named (`add-csv-export-endpoint` 12.4), and still says what was done.

## Assignee and labels at creation

Assign the issue to the owner of the confirmed credentials when you create it, with `-a @me`.

Take labels from those the workspace already has (`linear label list --workspace <slug>`), and never invent one for an issue.
Where the workspace has these families, use them: `repo:<name>` for the target repository, `type:development` for implementation work, and `cynefin:*`, `confidence:*` and `guard:*` for the domain, the level of confidence and the state of the regression guard.
On an existing issue use `--add-label`, because `linear issue update --label` replaces every label it has.

## Issue, parent-issue, and Project closure

An agent may close a single issue.
It never closes a parent issue or a project, not even when the last child is closed: a person judges whether the whole is complete.

## Where the state of work lives

Linear holds the state of work: which issues exist, what state each is in, who has it, and what blocks it.
A change's own task list holds its steps (the OpenSpec `tasks.md` in HIL, the plan's checkboxes in AFK, the beads ledger in Manual), and the steps are never copied to Linear.
A question about a piece of work is answered in Linear, and a question about a step in the task list.

The two touch where the first checked step, the verification record or the archive implies a Linear state.
An agent that crosses such a point moves the issue at once, so that Linear can be relied on.
A write that failed is a fault to repair, not an accepted delay.
So say in the session's report that the write failed, with the issue and the state it should have, and repeat the write at the next opportunity unless the issue has moved since.
Where the two disagree for any other reason, for example because a person moved the issue, report the disagreement and change neither side to fit the other.
`openspec-linear-sync` has the mechanics.
