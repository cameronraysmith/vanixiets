# Execution modes

A person picks one of the three modes for each issue, at the boundary from Todo to In Progress.
In each mode exactly one list of steps counts, and no list is mirrored into another.

## AFK

Take it when the work is scoped well enough to run unattended, the person accepts that they step in only at the In-Review gates, and a plan with checkboxes exists or comes out of the handoff.

The router hands the unit to the Claude Code Workflows feature, which drives it to In Review without a prompt at each step.
The checkboxes of the plan it executes are the ledger.

Two points are open, and the person confirms them at the apply gate: whether the handoff goes to the Workflows feature directly or to a named workflow, and what record shows that the work is verified and so moves it to In Review.
Until then AFK does not run from end to end.

## HIL

Take it when the work deserves a documented spec-first change, the person stays in the loop at brainstorm, proposal and apply, and an OpenSpec change directory exists or will be created with the proposal.

The router dispatches to the `openspec-*` and superpowers skills and acts on the files they produce.
`tasks.md` is the ledger.

## No second list in AFK and HIL

Create no parallel beads task list.
A beads id may be mapped to the plan's path or to the OpenSpec change id, as a reference only.
In HIL a beads drill-down may track a complex task in finer detail than the spec should carry; `tasks.md` still decides what is done.

## Manual

A human steers a series of coding-agent sessions over the beads issues, and in each session the agent takes the steps that apply:

- **Orient** when the session starts: read the issue, what blocks it, the note the last session left on it and the documents it names, then say what to work on next and why.
- **Plan** when no issue is ready to start: split the work into issues with acceptance criteria, and record which one blocks which.
- **Review** when the issues that block another are all closed: run that issue's acceptance criteria against the assembled work, and open an issue for each part that does not fit.
- **Checkpoint** before the session ends: set the status of every issue it touched, and write into the issue's notes what was done, what was learned and what remains. Close an issue only when the person has approved it at both gates of In Review and its own acceptance criteria were run and met. Raise the confidence in a result only on evidence the session produced, not on effort or intent.

The router takes none of these steps and does not read beads graph metrics.

Authoritative ledger: the beads issues.
beads is the task tracker in Manual mode, and the status and notes that the last checkpoint left are the single source of truth for task completion.

Entry criteria: there is no OpenSpec change and no away-from-keyboard plan, the work is exploratory or session-shaped rather than spec-shaped, and beads is initialized for the repository.
Its command reference is `bd --help`.
In Manual mode there is no proposal.md to hold linear_story_* frontmatter, so any Linear binding lives in a beads issue field rather than in frontmatter.

## When a unit comes back

It keeps its mode unless the person explicitly overrides it, because a unit begun with one ledger and continued with another would have two that nobody reconciles.
If the person overrides, record the new ledger in the attempt log as the one that counts from now on.

In HIL and AFK, a unit that is In Progress with a `verify.md` marked FAIL, or with a rejection in the attempt log, is one that came back: resume it with the recorded feedback, do not start over.
Manual mode has neither file, so there the beads issue status at the last checkpoint shows it, and the person judges.
