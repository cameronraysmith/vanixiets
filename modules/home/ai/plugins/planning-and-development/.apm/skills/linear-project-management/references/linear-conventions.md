# Linear conventions

This reference states how a Linear issue is shaped, how status moves between layers, and how issues are sized and triaged.
For the ontology these issues live in see linear-overview.md; for the command verbs see the bundled linear-cli skill; before any mutation read linear-workspace-safety-gate.md.

## Issue body

The Linear issue body carries only three sections: a TL;DR, the Deliverables, and the Acceptance Criteria.
The TL;DR is a one-sentence statement of what the issue delivers.
The Deliverables enumerate what will exist when the issue is complete.
The Acceptance Criteria state how completeness is judged.

The title and body stand alone: a reader who opens only the issue learns what outcome it delivers, why it matters, and how completion is judged.
They carry no stage, wave or task numbers, conversational codes, agent or session names, or jj change ids; `preferences-style-and-conventions` §Terms the reader can resolve says which terms belong there.
A comment recording progress may cite structure the issue itself defines, such as one of its Deliverables, or the bound OpenSpec change's task numbers with the change named (`add-csv-export-endpoint` 12.4), and still says what was done.

Status and progress never live in the body.
They live in Linear fields (the issue state, assignee, labels, cycle) and in comments.
An issue body that records "in progress" or "blocked on X" or a running checklist of done work is mis-shaped; that information belongs in the state field and in comments.
This keeps the body a stable description of the work rather than a mutable log, and it keeps the team-visible status surface in the fields where Linear renders it.

Use the SYNC/NOSYNC section markers (see linear-overview.md) so only the team-facing `[SYNC]` portion crosses to Linear and richer local detail stays in the OpenSpec requirements document, beads, or the repo.

## Assignee and labels at creation

A created issue is assigned to the workspace owner: both `linear issue create` and `linear issue update` accept `-a @me` (or `--assignee @me`), which linear-cli resolves to the viewer of the confirmed workspace credentials, and this flag is set at creation time rather than backfilled afterward.
The `-a @me` and `--assignee @me` options were verified against 4.0.0 in both commands' help ("Assignee: a username, email, name, or @me") and in `UserRef` parsing in upstream `crates/linear-cli/src/cli/values.rs`, which also accepts `self` as the same viewer reference.
A created issue's labels are drawn from the pre-existing workspace label taxonomy rather than invented per issue: `repo:<name>` names the target repository, `type:development` marks implementation work, and the three assessment families `cynefin:*`, `confidence:*`, and `guard:*` record the Cynefin domain, the confidence level, and the regression-guard status.
Issues older than this taxonomy may carry no labels.

## Issue, parent-issue, and Project closure

An agent may close an individual issue but must never close a parent issue or a Project: closing either is a human act, reserved for the judgment that the whole grouped body of work is actually complete rather than merely that its last child issue closed.

## Where the state of work lives

Linear holds the state of work: which issues exist, what state each is in, who has it, and what blocks it.
A change's own task list holds its steps (the OpenSpec tasks.md in HIL, the plan checkboxes in AFK, the beads ledger in Manual), and the steps are never copied to Linear.
So neither is a copy of the other: a question about a piece of work is answered in Linear, and a question about a step inside a change in its task list.

The two still touch at the phase of a change, because the first checked step, the verification record and the archive each imply a Linear state.
An agent that crosses such a point moves the issue at once, so that Linear can be relied on.
A write that failed is a fault to repair, not an accepted delay: say so in the session's report, with the issue and the state it should have, and repeat it at the next opportunity unless the issue has moved since.
Where the two disagree for any other reason, for example because a person moved the issue, report the disagreement and change neither side to fit the other.
The openspec-linear-sync overlay carries this out; this reference states the policy, the overlay states the mechanics.

## Sizing and estimation

A right-sized issue is roughly three to ten distinct work items with one owner and about one to two weeks of work.
An issue larger than that should be split; an issue smaller than that is often better folded into a sibling.

Estimate at the parent-issue level on an exponential scale (1, 2, 4, 8, 16) rather than estimating every leaf work item.
A complexity-times-guidance alternative is available where exponential point estimation does not fit the team.
Estimation is for the parent issue as a unit of value; the leaf decomposition is tracked in the authoritative local ledger, not re-estimated in Linear.

## Triage versus backlog versus deferral

These three are distinct states, not synonyms for "not started."
Triage is for an item that needs a decision before it can be scoped at all; it is waiting on a human judgment, not on capacity.
Backlog is for an item that is definite but not yet sequenced; the decision is made, the work is real, it is simply unscheduled.
Deferral is for a temporary compromise with a recorded trigger; something was consciously set aside and there is an explicit condition under which it returns.
Keeping these distinct prevents a needs-a-decision item from silently sitting as if it were merely unsequenced, and prevents a deferred item from being lost because its return trigger was never written down.
