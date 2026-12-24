# Board and gates

The states and the four transitions are in `SKILL.md`.
State names are resolved on the board of the change's own `linear_team`, since each team has its own states.
`openspec-linear-sync` writes them.

A person creates the issue in Backlog, not an agent flow, so no transition leads into Backlog.
What the issue carries then is in `linear-project-management`, [linear-conventions.md](../../linear-project-management/references/linear-conventions.md), sections "Issue body" and "Assignee and labels at creation".

The archived change is what completes a unit.
A pull request belongs to it only where the repository's merge policy calls for one.

## Each mode has its own signals

The states are the same in every mode, the signals are not, because only HIL has OpenSpec files.

| Transition | HIL | AFK | Manual |
|---|---|---|---|
| Backlog to Todo | committed `proposal.md` | the Workflows plan file exists | beads issue moves to ready/open |
| Todo to In Progress | first `- [x]` in `tasks.md` | first plan checkbox completed | beads issue status set to in_progress |
| In Progress to In Review | `verify.md` created | the plan's completion record | beads issue status set to in_review at a checkpoint |
| In Review to Done | `openspec archive` succeeds | the person accepts the completion record at the In-Review gates | beads issue closed at a checkpoint, after both verdicts and a passing run of its acceptance criteria |

The first checkbox is the signal for In Progress, whatever isolation the apply phase uses.
In Manual mode the status is set at the checkpoint that ends a session, and the Linear binding lives in a beads issue field.

## The two gates of In Review

They run in this order in every mode.
A person who operates the session gives the verdict; the router presents the gate and acts on the verdict, and never reviews on its own.

1. **`roborev`, code review**, follows apply and verify. [codex-review.md](codex-review.md) can supply evidence. It is advisory in all modes: the person decides which findings to address, and even AFK stops here, does not advance on a pass, and waits for the person's verdict. It comes on top of superpowers:requesting-code-review in the apply phase.
   Approved: go to `documenter`. Rejected: the way back.
2. **`documenter`, writing and review of documentation**, follows verify and the retrospective. It covers the repository's documentation root and the skill and module docs the change affects.
   Passed: go to the archive. Rejected: the way back.

Tools that are added later plug into these two gates, without a fourth agent and without a new state.

## The way back

A unit goes from In Review to In Progress, above the mode fork, when `verify.md` has its Overall Decision marked FAIL, or when a person rejects it at either gate.

In HIL, record the decision to send it back in the Overall Decision line of `verify.md`, by changing `- [ ] (fail) FAIL` to `- [x] (fail) FAIL`.
Keep exactly these characters: the way back and the check before the retrospective both search for `^- \[x\] \(fail\) FAIL`, and the words without the checked box do nothing.
In AFK, record it in the plan's completion record; in Manual, it is the person's rejection at a checkpoint.

Nothing in the board itself makes this loop end, so it is counted:

- `review_round` in the frontmatter of `proposal.md` rises by one with each way back and returns to zero at the archive. AFK counts in its plan file, where that file has the counter.
- The limit is `defaults.max_review_rounds` in `openspec/linear.yaml`, 3 by default; a change may set its own `max_review_rounds` in its frontmatter.
- At the limit, stop sending the unit back, put the choice to the person as `openspec-linear-sync` `references/lifecycle.md` describes, and leave the unit where it is until they decide.
- Manual mode has no counter. There the person judges at a checkpoint whether the work goes on.

## Spec and feature alignment (pre-apply)

This step comes in every mode before the apply gate, when the delta specs of the change carry behavioral requirements.
Lay out and align the delta specs and their Gherkin `.feature` files before `openspec-apply-change` starts on `tasks.md`.
`openspec-bdd-bridge` says how, and has the tags and the guard test that tie the two together.

Requirements that are not behavior take the way that Gate 1 of `atdd-outer-loop` gives them.
Where that is a property, a contract or a symbolic check, its test is laid out in the same step, with an entry in `tasks.md`; the bridge reads this from the `modality` column of the verdict table in `design.md`.

Without delta specs, or with none of these requirements in them, the step does nothing.
Before the archive the bridge compares specs and features once more; that comparison advises and does not block.
