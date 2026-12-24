# Method overview

These conventions draw on the Linear Method and on CCPM.
CCPM's `.claude/prds` and `.claude/epics` directories and its scripts are not used, because OpenSpec changes already hold the requirements and the steps, and beads the local dependencies.

## The levels

Initiative > Project > Milestone > Issue.

- An initiative is a strategy across projects.
- A project is one theme of changes: a directional document and an objective, which links to the OpenSpec change that defines what is correct and never repeats it.
- A milestone is a phase that ends when its work is complete and the system is stable, not on a date.
- An issue is the unit of both value and behavior, with a deliverable that fits in one sentence.

A cycle only schedules when issues are worked on.
It is not a level: never decompose work into cycles, and leave them out where the team runs no sprints.

## Sizing and estimation

An issue has about three to ten distinct work items, one owner, and one to two weeks of work.
Split a larger one, and fold a smaller one into a sibling.
Estimate only the parent issue, on the scale 1, 2, 4, 8, 16.

## Triage versus backlog versus deferral

- Triage: a person must decide something before the item can be scoped.
- Backlog: the item is decided and only not yet scheduled.
- Deferral: the item was set aside on purpose, with the condition under which it returns written down.

## SYNC and NOSYNC markers

Where one text holds both what the team sees and local detail, mark the parts `[SYNC]` and `[NOSYNC]`.
Only the `[SYNC]` part goes to Linear.
linear-cli does not know the markers, so take the `[NOSYNC]` part out of the text before it is sent; it stays in the OpenSpec change, in beads or in the repository.
