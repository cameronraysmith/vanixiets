## MODIFIED Requirements

### Requirement: Shared re-queue with bounded-retries termination guarantee

The board SHALL provide a single shared re-queue node that receives both sub-gate rejections and re-queues into In Progress above the execution-mode fork.
The re-queue SHALL fire on either a verify.md Overall Decision of checked-FAIL or a human rejection at either sub-gate.
A bounded-retries policy SHALL give the board a counter-backed termination guarantee in the execution modes whose ledger carries the review-round counter, which the scenarios below name.

#### Scenario: the counter-backed guarantee holds where the ledger carries the counter
- **WHEN** the issue runs in HIL mode, or in AFK mode where the plan file backs the review-round counter
- **THEN** the bounded-retries policy applies as a maximum review-round counter that escalates to the human PM layer on exhaustion

#### Scenario: Manual mode terminates by human judgement
- **WHEN** the issue runs in Manual mode
- **THEN** the human is the regulator and termination is human-judged at the checkpoint that ends a session, the fairness-assumption path rather than the counter-backed guarantee

#### Scenario: re-queue lands above the mode fork
- **WHEN** the shared re-queue node receives a rejection
- **THEN** the issue transitions In Review to In Progress above the mode fork, where it re-selects its execution mode

#### Scenario: verify.md checked-FAIL triggers the re-queue
- **WHEN** verify.md records an Overall Decision of checked-FAIL
- **THEN** the re-queue fires by machine detection

#### Scenario: bounded retries escalate on exhaustion
- **WHEN** the review-round counter reaches its maximum
- **THEN** the board escalates to the human PM layer and stops firing automatic re-queues, parking the issue for human decision

#### Scenario: Manual-mode resume is recognized from beads status
- **WHEN** a bounced Manual-mode issue re-enters the board
- **THEN** its resume is recognized from the beads issue status at the last checkpoint and is human-judged, because Manual mode has no verify.md and no attempt_log to key the deterministic HIL/AFK resume detection on

### Requirement: AFK, HIL, and Manual execution-mode fork at the Todo to In Progress boundary

The router SHALL place a three-way execution-mode fork (AFK, HIL, Manual) at the Todo to In Progress boundary, where a human picks the mode per-issue with no automatic Linear-label selection, and all three modes converge on In Review.
Each mode SHALL declare its entry criteria and its per-mode authoritative task ledger: HIL uses OpenSpec tasks.md, AFK uses the workflow or superpowers plan checkboxes, and Manual uses the beads issues, with the status and notes the last checkpoint left on them.

#### Scenario: human selects the mode per-issue
- **WHEN** an issue reaches the Todo to In Progress boundary
- **THEN** the router presents the AFK, HIL, and Manual modes and the human selects one per-issue, with no Linear label mechanizing the choice

#### Scenario: mode selection picks the authoritative ledger
- **WHEN** a mode is selected
- **THEN** the authoritative task ledger is fixed for that issue (HIL to tasks.md, AFK to plan checkboxes, Manual to the beads issues), and no parallel beads task list is created in HIL or AFK

#### Scenario: re-queued issue defaults to its original mode
- **WHEN** a bounced issue re-enters the mode fork through the shared re-queue
- **THEN** it defaults to its original mode unless the human explicitly overrides, and any override is recorded as an explicit ledger hand-off in the attempt log

## REMOVED Requirements

### Requirement: Compose by delegation, never re-implement

**Reason**: it has Manual mode pass through to four session skills that are no longer delivered, and it names those skills in its scenarios' titles, which a modified requirement has to keep.

**Migration**: "Delegate each mode's phases, never re-implement them" keeps the obligations for the router, AFK and HIL, and gives Manual mode's four steps to the agent.

## ADDED Requirements

### Requirement: Delegate each mode's phases, never re-implement them

The router SHALL be a thin mode-selector that dispatches and never re-implements orient, plan, review, or checkpoint.
AFK SHALL hand off to the Claude Code Workflows feature and track via its plan checkboxes; HIL SHALL delegate to the opsx and superpowers skills via the bridge; Manual SHALL delegate to no skill, and the agent SHALL itself orient, plan, review and checkpoint with the human.
The router itself SHALL NOT read beads graph metrics.

#### Scenario: Manual mode leaves the four steps to the agent
- **WHEN** Manual mode is selected
- **THEN** the router steps aside, and the agent takes the four steps that the router skill's execution-modes reference describes, reading the beads issues itself when it orients

#### Scenario: router does not re-implement a delegated phase
- **WHEN** AFK or HIL reaches a phase that another skill or feature owns
- **THEN** the router dispatches to that skill or feature rather than re-implementing its logic, honoring the extend-not-parallel discipline
