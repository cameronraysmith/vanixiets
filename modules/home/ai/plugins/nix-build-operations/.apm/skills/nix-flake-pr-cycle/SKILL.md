---
name: nix-flake-pr-cycle
description: >
  Operational workflow for flake-bearing repositories: enumerate checks, probe targeted slices with nix eval and nix build, validate locally, warm CI through git-stacked-pr-integration, publish a PR, inspect the Nix CI's feedback, and hand off through that skill's Queue authorization section. Phase 1 is also a standalone coverage audit. Load when validating a flake before publication, opening a PR, investigating CI feedback, or preparing asynchronous queue authorization.
---

# Nix flake PR cycle

## Framing

This skill is the agent operationalizing the CCV closure operator on the local flake.
The phases cover local validation, publication, CI feedback, and external handoff through `git-stacked-pr-integration` §Queue authorization.
Phase 1 (enumerate and probe) is a legitimate stop-point on its own: an audit-only invocation that asks "does the current check set cover everything relevant in this repository?" without intending to push.
The later phases compose into the full validate-to-merge cycle when the intent is integration.
The theoretical anchor is operating-envelope-plus-regulator pairs composing into a single closure operator over the build graph; see `preferences-compositional-continuous-verification`.

Enumeration surveys the check suite; targeted probes and local validation exercise selected checks on `currentSystem`.
Publication exposes the change to CI, while the policy owner governs authorization and asynchronous landing.
Treating the phases as separable invocations rather than a monolithic recipe is deliberate; the agent may legitimately enter at any phase given the right state, and the phase numbering reflects the natural order rather than a rigid sequence.

## Phase 1 — enumerate and probe

Enumeration serves a tactical purpose (find the slice to probe for the current change) and a strategic purpose (audit whether the check set actually covers the artifacts in the repository).
The canonical source for these commands is `preferences-compositional-continuous-verification`; this skill is the operational instance.

```bash
nix eval --json ".#checks.$(nix eval --impure --raw --expr 'builtins.currentSystem')" --apply builtins.attrNames | jaq -r '.[]' | wc -l
nix eval --json ".#checks.$(nix eval --impure --raw --expr 'builtins.currentSystem')" --apply builtins.attrNames | jaq -r '.[]'
```

Once the slice of interest is identified, exercise it directly without paying the cost of the full check matrix.

```bash
nix eval ".#checks.$(nix eval --impure --raw --expr 'builtins.currentSystem').<name>"
nix build ".#checks.$(nix eval --impure --raw --expr 'builtins.currentSystem').<name>" -L --show-trace
```

At this phase the agent answers two audit questions in addition to whatever tactical probe motivated the enumeration.
First, does the current check set cover everything relevant in the repository, or are unchecked components leaking?
Second, do existing checks include observability-interaction verification for each artifact's check set?

Enumeration as written covers `currentSystem` only.
Audit coverage of the other systems by evaluating each declared system or reading the active CI configuration; `preferences-nix-checks-architecture` documents the multi-system audit form.
Feedback from a laptop whose system CI does not build is a separate observation, not a preview of the CI result.

VM-based (`nixosTest`) and nspawn-container check kinds may fail at `nix build` locally when the workstation's nix daemon lacks the system features they require: `kvm` and `nixos-test` for VM checks, `uid-range` and `nixos-test` for container checks.
Such failures during Phase 1 probing are worker-capability gaps in the local environment, not check-set gaps in the flake: the same attribute will build correctly on properly-configured Nix CI builders (see `preferences-nix-ci-cd-integration` §"Pipeline architecture for multi-system repositories" on builder capabilities).
Record the gap as an environmental note rather than a finding against the regulator.

Phase 1 invocations terminate here when the intent is audit-only: no push, no PR, no monitor.
The output of the audit is typically a tracker issue (or update to an existing issue) describing the unchecked artifact and the regulator that needs to exist, rather than an immediate code change.
Per the no-leak principle in `preferences-compositional-continuous-verification`, an artifact discovered to be unchecked is a structural obligation toward traceability.
So wire the regulator in the same commit that touches the artifact, or open an issue when wiring is out of scope for the current session.

## Phase 2 — full local validation

Run this phase when the change reaches the whole repository or you cannot tell what it reaches.
Otherwise build the checks it can reach, `nix build .#checks.<system>.<name>`, and go on to Phase 3; CI runs the whole set.

`nix-fast-build` evaluates and builds `.#checks.<currentSystem>` in parallel and skips what the binary cache already holds.
Set `EVAL_WORKERS` and `EVAL_MAX_MEMORY_MIB` together to values measured on the local machine, as `preferences-nix-ci-cd-integration` §"nix-eval-jobs and nix-fast-build" describes: memory and the cost of worker restarts decide them.
Where the repository wraps this in a recipe of its own, use the recipe, because it carries the flags that repository settled on.
A local pass establishes feedback for the tested inputs and system; a changed post-merge tree may require new CI builds.

Pipe through tee so subsequent failure investigation has structured evidence on disk.

```bash
system=$(nix eval --impure --raw --expr 'builtins.currentSystem')
mkdir -p logs/<category>
nix-fast-build --skip-cached --no-nom --eval-workers "$EVAL_WORKERS" --eval-max-memory-size "$EVAL_MAX_MEMORY_MIB" --flake ".#checks.$system" 2>&1 | tee logs/<category>/checks-$(date +%Y%m%d-%H%M%S).log
```

Before publication from a machine whose system differs from the one CI builds, follow the CI-warming command and store-reuse explanation in `git-stacked-pr-integration` §Queue authorization.
That warming step is separate from this native local feedback loop.

To check a system the local machine cannot build, name it in `--flake` and add `--remote <host> --no-download`, which evaluates and builds on `<host>` and leaves the outputs in that host's store.
Set `--eval-workers` and `--eval-max-memory-size` to what that host has free, as `preferences-nix-ci-cd-integration` §"nix-eval-jobs and nix-fast-build" describes, because the evaluation runs there and not on the local machine.
A host that also runs CI may serialize evaluations with a host-wide lock, so that two do not exhaust its memory together.
A run that reports it is waiting for that lock is queueing, not hanging; do not interrupt it or start a second one, which would queue behind the same lock.
The remote's `nix-eval-jobs` is whichever evaluator that host installs, which need not be stock nix-eval-jobs and may lower the worker count it is given to the host's own bound; the repository's documentation should say which evaluator each host has.

`nix flake check -L --show-trace` runs the same checks sequentially and is the slower, verbose alternative.
Prefer it when a single-derivation failure under `nix-fast-build` is obscured by parallel buffering and the linear trace order matters more than wall-clock.

On failure, drop to `nix build .#checks.<system>.<name> -L --show-trace` for the failing slice in isolation, then dispatch a surgical-search subagent with the log as context for root-cause analysis and a minimal-fix proposal.
The single-slice rebuild with `-L --show-trace` is also the right form for capturing a clean trace for the issue tracker when the failure cause is non-obvious from the parallel output.
Keep `logs/` gitignored at the repo root, so failure logs persist on disk without polluting tracked state; the `preferences-style-and-conventions` skill's "Log capture and scratch output" section says how `<category>` is chosen and which logs are kept.

Some behaviour is covered only by a runtime test that no gating check runs, such as a NixOS VM or container test kept off the pull-request gate.
A change to what such a test covers runs it before merge, with its output kept in `logs/<category>/`, and the pull request names that log and the result.

The relationship between `nix-fast-build` and `nix flake check` is one of execution strategy rather than coverage: both evaluate the same `.#checks.<currentSystem>` attrset against the same pinned inputs and produce the same pass-or-fail decision modulo parallel scheduling order.
Treat them as interchangeable for the closure-operator semantics and choose between them based on the diagnostic question being asked.

Validation can run on the development join or on a sealed, linearized chain when their relevant inputs match.
Recheck affected inputs after linearization rather than inferring queue eligibility from the position of `@`.

### Choosing the derivation comparison

Compare derivation paths between two revisions only as widely as the change reaches.
CI shows that every check still evaluates and builds; only a comparison shows that nothing outside the expected set has moved.

- Start from the change's own checks.
  Then evaluate, with the stock evaluator, at the base and at the change, the derivation path of each configuration the diff reaches: a host's system, a home's activation package.
  Say which configurations were compared and which were not.
- Apart from a bump, which the next item covers, compare every configuration of the flake only in two cases.
  The first is when the diff does not show what it reaches, such as a library or module that many configurations import, a module moved between aggregates, or a change to how hosts and homes are composed.
  The second is when a refactor claims to change no derivation, because then this comparison is the cheapest proof of the claim.
- For a bump of a flake input or of nixpkgs, read the input's source diff first, and compare everything only when that diff gives a specific reason.
- Such a comparison usually takes more than five minutes, so say before starting it what it proves that the narrower one cannot.

## Phase 3 — bookmark and push

The following bookmark and draft-PR examples are for an ordinary PR authored in colocated jj.
For a stack, return the verified chain ref to the publisher and follow `git-stacked-pr-integration` §Queue authorization and §Fleet upstream overrides for publication instead.
Workers in a shared development join retain the return-by-ref and no-VCS-write restrictions in `jj-version-control`.
Create a bookmark on the parent of `@` (the working-copy commit is conventionally empty) or advance an existing bookmark to track the most recent sealed change.

```bash
jj bookmark create -r @- <bookmark-name>
# or, advancing an existing bookmark:
jj bookmark set <bookmark-name> -r @-
```

If `main@origin` has advanced, update the local chain under the jj safety contract and revalidate changed inputs before publication.

```bash
jj git fetch
jj rebase -s <chain-base> -d main@origin
```

Push the non-default task bookmark to the GitHub remote.

```bash
jj git push -b <bookmark-name>
```

A push to the default branch, by `jj git push` or `git push`, forced or not, needs the person's explicit confirmation, or a standing one that the person gave for that repository and that the repository's README states with its conditions.
A push to a task bookmark needs no such confirmation.
A standing confirmation covers a forced push only if it says so.
Where the agent harness gates commands with a permission hook, read what the hook lets through before relying on it.
A sound gate permits a push to a task bookmark and asks for a push to the default branch without a standing confirmation that covers it, a deleted ref, and `--mirror` or `--all`.
Such a hook usually reads the command text of the tool call, so it does not see a push performed inside a script.
Hook permission does not authorize direct-default-branch landing in a queue-managed repository; external handoff follows the policy owner.

## Phase 4 — draft pull request creation

Use this creation form unchanged: a permission hook that permits draft creation may match it exactly and ask about any other shape.

```bash
gh pr create -d -a "@me" -B main -H <bookmark-name> -t "<conventional-commits title>" -b ""
```

The flags are `-d` for draft, `-a "@me"` to self-assign, `-B main` for the base branch, `-H <bookmark>` for the head, and `-b ""` to leave the body empty.
Per the user's PR creation protocol, the body stays empty at creation while the description goes in as a post-creation comment.
That protocol is referenced in full via the GitHub PR safety section of `preferences-git-version-control`.

```bash
gh pr comment <N> --body "<markdown description>"
```

Title and body can be edited later, but an edit does not recall the notification already sent, and earlier versions of the body stay readable until someone deletes each revision from the edit history.
So the description goes in a comment, which can be deleted as a whole.
Keep the PR title descriptive under the referenced creation protocol: title and description say what the PR changes, in the terms `preferences-style-and-conventions` §Terms the reader can resolve allows, wrapped and referenced as its §Forge and tracker text sets.
Before `gh pr create`, and again before posting the description comment, run the cold read in `git-stacked-pr-integration` §Cold read before publishing.
In a cold read, a reader with none of the conversation lists every term it cannot resolve from the title, description, commit messages and diff, and every change justified by who decided it, and each is fixed before publishing.

For multi-chain work, `jj-version-control/diamond-workflow.md` §Phase 4 preserves local linearization and returns a verified chain ref for stack publication.
Queue-managed GitHub repositories follow `git-stacked-pr-integration` §Queue authorization; do not create an extra aggregate PR as a separate merge gate.

## Phase 5 — inspect CI feedback

Inspect the PR's reported check names, links, and states:

```bash
gh pr checks <N> --json name,link,state
```

A Nix CI usually reports evaluation and build as separate checks, for example nixbot's `nixbot/nix-eval` and `nixbot/nix-build`.
Use the returned links and `ci-log-verification` to investigate failures, then return to targeted local validation before republishing.
Reported PR checks provide feedback; they do not redefine the ruleset-derived selected-head gate described in `git-stacked-pr-integration` §Queue authorization.
Lower stack members can provide independent build feedback without each becoming a separate queue gate.
Fetch the Nix CI log of a failing check with the repository's log-fetch command, as in `ci-log-verification`; that diagnostic does not select this protocol's landing authority.

## Phase 6 — prepare authorization

Mark the PR ready when it is ready for the applicable review:

```bash
gh pr ready <N>
```

Follow `git-stacked-pr-integration` §Queue authorization for review timing, publication-shape checks, the installation hold, and the authorization signal.
The owner also supplies the upstream overrides for registered stacks.
Do not signal a queue that is not yet installed and ready for the repository.

## Phase 7 — asynchronous handoff

After authorization, return to other work without polling for landing.
Use the rejection-feedback route in `git-stacked-pr-integration` §Queue authorization if the queue reports a problem.
When later work needs an updated base, fetch and rebase its fresh chain under `jj-version-control`'s local safety contracts.
Do not resync a landed stack; the owner defines that upstream override.

## Evidence convention

The `logs/` directory at the repo root is the canonical evidence directory and is gitignored.
On failure, keep the local check logs and `logs/<category>/nix-ci-*.log` for the duration of the investigation so subagents have stable input.
Retain verification evidence needed for the handoff; an authorization report must not claim that landing has already completed.
The naming convention uses ISO-8601 timestamps for local check runs and the CI build identifier for Nix CI fetches so the filename itself answers "which run is this?" without requiring the contents to be opened.
Subagents tasked with failure analysis should be pointed at the specific log file path rather than at the `logs/` directory in general.
This avoids loading unrelated history into their context and makes the evidence chain explicit for later session checkpoints.

## NOTICEs at meaningful transitions

Where the person has a push-notification command, use it at meaningful transitions; `<notify>` below stands for that command.
Useful transitions include task publication, PR draft creation with its URL, CI failure, PR readiness, and queue handoff.
Keep messages short: repo name plus state plus PR number is sufficient.

```bash
<notify> "<repo> PR #<N> draft created — <url>"
<notify> "<repo> PR #<N> CI feedback available"
<notify> "<repo> PR #<N> authorized; queue owns landing"
```

Post only to the channel meant for the person at the keyboard, never to one that carries production alerts, and keep any token off the command line.
Suppress NOTICEs during dense local iteration (rapid push-monitor-fix cycles) and re-enable them once the cadence drops to integration-significant transitions, so the notification stream stays signal-rich.

## Caveats and known scope

Phase 2 without a named system covers `currentSystem` only; follow the owner's CI-warming route before publication for this protocol.
Every queue-managed external handoff follows `git-stacked-pr-integration` §Queue authorization, independently of local VCS mode or author identity.

The phase numbering is procedural rather than rigid: entering at Phase 3 with an already-validated chain is legitimate, as is iterating Phase 1–2 multiple times before any push.
The numbering reflects the natural order when starting from a fresh chain and pursuing integration; it is not a sequence the agent is obligated to execute monolithically.
Use the narrowest validation that can falsify the change: targeted Phase 1 probes for a scoped edit and the broader Phase 2 pass when the affected check set warrants it.

## Cross-references

- `preferences-compositional-continuous-verification`: theoretical anchor; canonical source for the enumeration commands
- `preferences-nix-checks-architecture`: flake-side check taxonomy and meta-check derivation patterns; §"Choosing among integration regulators" for the three-way process-compose / nspawn / full VM regulator-kind framing referenced in Phase 1 worker-capability gap diagnosis
- `preferences-nix-ci-cd-integration`: the Nix CI as the closure-operator executor in CI; effect system; migration patterns
- `preferences-validation-assurance`: severity, evidence quality, confidence promotion chain
- `preferences-git-version-control`: GitHub PR creation safety, branch workflow, working branch isolation
- `jj-version-control/diamond-workflow.md` §Phase 4: local chain linearization and return-by-ref
- `git-stacked-pr-integration` §Queue authorization: CI warming, authorization, and asynchronous landing; §Fleet upstream overrides: stack publication constraints
