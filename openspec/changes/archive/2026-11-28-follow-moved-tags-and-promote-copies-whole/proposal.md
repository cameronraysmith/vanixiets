---
linear_story_id: CAM-144
linear_story_identifier: CAM-144
linear_story_title: "Reference copies reject a tag upstream moved and promote without every ref's objects"
linear_story_url: https://linear.app/cameronraysmith/issue/CAM-144/reference-copies-reject-a-tag-upstream-moved-and-promote-without-every
linear_story_state: Done
linear_team: CAM
last_synced_state: Done
last_synced_at: "2026-11-28T22:48:40Z"
review_round: 0
max_review_rounds: 3
attempt_log:
  - { at: "2026-11-28T16:09:40Z", transition: "Backlog->Todo", outcome: "posted", note: "Created CAM-144 in team CAM, no project, state Todo; description seeded from proposal.md" }
  - { at: "2026-11-28T16:10:11Z", transition: "Backlog->Todo", outcome: "dropped", note: "bind comment timed out after 30 s; posted on retry at 2026-11-28T16:10:28Z" }
  - { at: "2026-11-28T16:10:19Z", transition: "Todo->In Progress", outcome: "posted", note: "tasks.md has checked tasks; milestone comment added" }
  - { at: "2026-11-28T17:45:27Z", transition: "In Progress->In Review", outcome: "posted", note: "the change landed on main as PRs #4533 to #4542 after its second verification passed; description re-synced from the proposal; milestone comment added" }
  - { at: "2026-11-28T22:48:40Z", transition: "In Review->Done", outcome: "posted", note: "archived after the deployed-host task was done; closing comment added" }
  - { at: "2026-11-28T22:48:40Z", transition: "archive->mirror", outcome: "dropped", note: "no linear_project bound; spec mirror skipped" }
  - { at: "2026-11-28T22:54:50Z", transition: "archive->mirror", outcome: "posted", note: "the omnigent-magnetite documents OpenSpec: shared-reference-tree (3eca3d5e) and OpenSpec: shared-reference-tree-interface (5dfa1af5) updated directly from the main specs; the story stays without a project" }
---

## Why

Two defects keep a reference copy from showing what upstream has.

A tag upstream moved stops the copy updating. On stibnite on 2026-11-28 every `get` with tags of `github.com/can1357/oh-my-pi` ended exit 1 with git's `! [rejected] v19.0.0 -> v19.0.0 (would clobber existing tag)` (the writer's log at 15:35:55Z, `reason: git fetch exited 1`), and a full copy fails every update the same way while a tag differs; the copy's tag meanwhile names a commit upstream's no longer does (`logs/cam-moved-tag-repro-20261128-105608.log` reproduces both).

A promoted copy can lack objects its refs reach. `ghq-sync --full` refetches only what upstream's branches reach and then removes the promisor settings, so a commit only a tag reaches keeps its tree without its blobs, and git can no longer fetch them: in `github.com/schpet/linear-cli` three blobs of `refs/tags/v0.5.4`'s commit were missing, `git fsck --connectivity-only` failed and reading those files at the tag failed; a second promote left them missing. That was 1 of the 12 promoted copies on stibnite on 2026-11-28 (`logs/linear-cli-missing-blobs-20261128-104838.log`).

## What Changes

Decisions tagged `D<n>` are developed in `design.md`.

**A tag upstream moved**
- From: the writer refuses to move a local tag upstream moved (`It SHALL NOT force a local tag that moved upstream.`); git rejects it, and the request fails with exit 1 every time.
- To: the tag moves to upstream's target in a `get` with tags, an update of a full copy and a promote, and the answer names it with both commits: `tag moved upstream: <path> <tag> (<old commit> -> <new commit>)`, or both tag objects for an annotated tag re-made at the same commit; no ref but tags is forced (D1, D2). A tag upstream deleted stays, as today.
- Reason: the copies exist to show what upstream has.

**A promoted copy**
- From: `ghq-sync --full` makes whole only what upstream's branches reach.
- To: the promote also refetches every tag the copy has that upstream still has, then fetches by id anything else its refs reach that is missing, and removes every remote's promisor settings and `extensions.partialclone` only when nothing is; otherwise it prints `failed: <path>` and leaves those settings as it found them (D2, D3, D4). Promoting a copy promoted before with missing objects fetches them.
- Reason: a promoted copy reads every revision its refs name without a further fetch, which is what promoting is for.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `shared-reference-tree` (stratum: `behavioral`): adds `A reference repository's tags name what upstream's tags name` and `A promoted reference repository reads every revision its refs name`.
- `shared-reference-tree-interface` (stratum: `interface`): modifies `The writer accepts only constrained requests`, whose sentences on tags, on the grammar of targets, revisions and paths, and on hydrate move unchanged or rewritten into the added requirements `The writer refuses targets, revisions and paths outside its grammar`, `The writer fetches every tag a request asks for`, `The writer moves a tag upstream moved and keeps one upstream deleted` and `A hydrate fetches only what the revision's tree lacks` (D5); adds `A promoted clone holds every object its refs reach` and `A promote removes the partial-clone settings only from a whole clone`.

## Impact

- Code: `pkgs/by-name/ghq-shared/ghq-writer-handler.py` (the tag fetches force tags, and a `get` that fetches tags names each tag it moved); `pkgs/by-name/ghq-sync/ghq-sync.sh` (the promote's refetch of tags, its closing check and failure rule).
- Tests: `test_handler.py`'s case of a moved tag is inverted in place; `test_handler_history.py`'s full-clone update case gains a moved tag; the wrapper check `test-wrapper.nix` gains the promote cases.
- Hosts: magnetite, pyrite and stibnite by their usual deploys; `github.com/schpet/linear-cli` is repaired by promoting it again.
