# beads overview

beads is an optional local sublayer beneath the OpenSpec requirements document, for detail finer than the spec should carry.
Except in Manual mode it is never the ledger; `agentic-planning-development-workflow` owns the choice of mode.

- **With an OpenSpec change or a plan file**, their checkboxes own the steps.
  Keep no parallel task list in beads and copy no steps into it.
  Where a complex task needs a drill-down, map the beads id to the change id or the plan's path, as a reference only.
- **In Manual mode** there is neither a change nor a plan, so the beads issue graph is the authoritative task ledger, driven from `session-orient` to `session-checkpoint`.
  The link to the Linear issue then lives in a field of the beads issue, because there is no `proposal.md` to hold it.

A beads epic corresponds to a Linear parent issue, and its sub-issues to the technical decomposition.
Linear holds the state of the parent issue; beads holds the local dependencies and what is ready to start.
A branch for a drill-down can carry the binding in its name, as `ID-descriptor` with the beads id; everywhere else `openspec-linear-sync` owns the binding.

The commands, and the conventions for dependencies, status and closing, are in `bd --help` and the help of each command.
