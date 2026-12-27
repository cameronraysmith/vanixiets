---
name: git-stacked-pr-integration
description: First-party queue authorization for ordinary trunk-based PRs and registered stacks, including worker/orchestrator roles, risk-based review timing, asynchronous handoff, CI warming, and fleet overrides of mergify-stack. Use when preparing or publishing stacked changes, authorizing an ordinary PR or stack, or reviewing VCS routing and landing evidence.
---

# PR integration policy

This skill guides authors and orchestrators preparing ordinary PRs or stacked changes for repositories managed by gitea-mq.
It owns queue authorization, fleet role contracts, VCS routing, and landing evidence.
The upstream `mergify-stack` skill owns Git-native stack authoring and publication mechanics, subject to §Fleet upstream overrides below.
Keep both skills separately visible; the upstream skill is third-party content and must remain unedited.

The queue lands a batch by fast-forward, and the forge then marks the pull requests merged by reachability.
A landing of that kind does not by itself establish Mergify publication, native registration, queue batching, or asynchronous queue completion.

## Needs

- `mergify-stack`: it holds the commands and mechanics for creating, rewriting and publishing a stack, which this skill only overrides in places.

## Role contracts

A worker prepares and verifies one independently shippable change, commits it, and returns its ref plus verification evidence to the orchestrator without publishing or landing it.
The worker follows `mergify-stack` for Git-native stack identity, commit, and rewrite mechanics while keeping the result local.
Each stack delivery step remains one commit and one PR, with exactly one `Change-Id` matching `^I[0-9a-f]{40}$` and the Linear issue id in the commit body.
Corrections update that delivery commit only; this does not permit rewriting unrelated history.
`mergify stack` copies each delivery commit's subject and body into its pull request's title and body, so the commit message is the pull request's text.
Title each member by what it changes, never by its place in the stack or the plan (`wave 3`, `part 2 of 4`), and write the body for a reader who has only that pull request and the repository.
`preferences-style-and-conventions` §Terms the reader can resolve says which terms that reader can resolve, and its §Forge and tracker text sets line wrapping and references to other repositories.
These rules for title and body hold also for an ordinary PR and for each of several PRs authorized together.

For delegated work, the orchestrator alone orders returned refs and publishes their pull-request stack through `mergify-stack`, subject to §Fleet upstream overrides.
Its terminal action is authorization under §Queue authorization, followed by asynchronous queue ownership of landing.
Independent authors use the same policy directly for their own PRs and stacks.

## Requirement-to-mechanism map

| Requirement | Mechanism | Owner |
| --- | --- | --- |
| Each step is independently shippable | Run relevant tests and return the ref with evidence. | Worker |
| Git-native identity survives worker rewrites | Follow upstream `mergify-stack` and preserve `Change-Id` without publishing. | Worker |
| Delegated refs form the intended stack | Order and inspect refs, then publish under §Fleet upstream overrides. | Orchestrator |
| Authorization covers the intended changes | Follow §Queue authorization. | Author or orchestrator |
| Authorized work lands asynchronously | Test and land the selected head or batch. | Queue |
| Colocated-jj local work preserves the development join | Follow `jj-version-control` and its return-by-ref contract. | Worker and orchestrator |

## Cold read before publishing

Before a pull request is opened or a stack is pushed, the publisher (the orchestrator, or an author publishing their own work) has the titles, bodies and commit messages read by someone with none of the conversation.
That reader is a fresh subagent given only that text and the diff, or, when no subagent is available, the publisher rereading them alone, which is weaker, because he knows the conversation.
The reader lists every term it cannot resolve from that text and the repository, and every sentence that justifies a change by who decided it rather than by a reason.
The publisher replaces each listed term with what it refers to, or defines it where it stands, and each listed sentence with the reason, following `preferences-style-and-conventions` §Terms the reader can resolve, and then publishes.
Nothing enforces this step; it is not a gate.
Give the reader this prompt:

```text
You have only the pull-request titles, bodies, commit messages and diff below, and this repository at the diff's head commit.
Quote every word, number or label in the titles, bodies and commit messages whose meaning you cannot work out from them or from the repository.
Also quote every sentence that justifies a change by who decided or approved it rather than by a reason.
For each quote, say what you would need to know. Report nothing else and change nothing.
```

## Queue authorization

The queue's required external checks come from the repository's active default-branch ruleset.
The queue App's own ruleset requires the `gitea-mq` context, which it posts only after enqueue; never treat that context's absence as a reason to withhold authorization.
When the queue skips pull requests already up to date with the target, the forge merges such a pull request directly.
`.github/mergify.yml` carries pull-request rules only and no queue rules; Mergify lands nothing.
For a repository whose queue is not yet installed, stop before authorization and request the coordinated cutover; do not use a direct-push or real `stack-land` fallback.

Risk class determines when to authorize; PR shape independently determines how to enqueue.
Human or agent authorship determines neither axis.
CI-sufficient changes need no additional review by policy, while review-required changes need review of all intended changes before the signal.
For a stack, that review includes every member selected by the topmost intended PR.
If the risk classification is unresolved, ask before authorizing.

The enqueue signal itself is merge authorization, governed by convention and manual audit rather than queue enforcement of review; this is a policy a repository adopts, not a property of queues.
The queue is review-blind and its App bypasses rulesets, so an approving-review rule does not constrain its ref update.
The queue derives required external checks from the forge ruleset; those checks gate the selected head and tested batch, not each lower stack member separately.
A repository that adopts this policy records the decision in its own documentation.

Before publication from a machine whose system differs from the one CI builds, warm CI by building that system's checks on the CI host:

```bash
mkdir -p logs/<category>
nix-fast-build --skip-cached --no-nom --remote <ci-host> --no-download --retries 2 --eval-workers <workers> --eval-max-memory-size <MiB> --flake ".#checks.<ci-system>" 2>&1 | tee logs/<category>/checks-<ci-system>-$(date +%Y%m%d-%H%M%S).log
```

Never run it without both bounds: the evaluation runs on `<ci-host>`, and `<workers>` times `<MiB>` is its memory budget, chosen by measurement on that host so that it leaves headroom for the builds, as `preferences-nix-ci-cd-integration` §"nix-eval-jobs and nix-fast-build" describes.
Where the repository wraps this in a recipe of its own, use the recipe, because it carries the bounds that suit the host.
The run builds on `<ci-host>` and leaves the outputs in that host's own store, where CI finds them and skips the builds; nixbot, for example, reports them as `local` (`build_scheduler.py::JobScheduler._classify`).
Uploading the outputs to a binary cache serves other machines and is not needed to warm CI.
Feedback for the local machine's own system is separate; `--no-download` brings no outputs back to it, and changed post-merge trees can still require new builds.

After warming and any required review, authorize according to shape:

1. For an ordinary trunk-based PR, enable GitHub native auto-merge with the button or `gh pr merge <PR> --auto --rebase`.
   That act authorizes the queue to merge the PR; approving a review does not, because no ruleset requires review and the App bypasses rulesets.
   `--rebase` matters only on the single up-to-date entry path, where the forge performs the merge; a batch lands by fast-forward to the tested SHA regardless.
   For several PRs at once, a script can derive the required set from the live rulesets, report each PR's verdict, and enqueue the green ones.
   Such a script must report rather than enqueue any PR that is draft, conflicting, already queued, labelled `merge-queue`, or based on a branch other than the target, so that bulk authorization cannot trip the stack hazard below.
2. For a registered stack, publish with `mergify stack push --trunk origin/main -R` under §Fleet upstream overrides.
   Verify actual GitHub-native membership, that all intended lower-member heads are ancestors of the selected head, and that the selected head descends from the intended target.
   Command success or `Depends-On:` headers alone do not establish native registration; withhold authorization until missing membership or ancestry evidence is resolved.
   Verify absence of auto-merge on every stack member, then label only the topmost intended PR `merge-queue`.

Never enable auto-merge on any stack member, including the bottom member, even when the top PR has the correct label.
Gitea-mq `internal/poller/poller.go::enqueueAutoMergePRs` targets `pr.BaseBranch` without resolving the stack; `internal/poller/poller.go::labeledTargetBranch` calls `ResolveStack` to select the stack base.
`internal/poller/poller.go::PollOnce` runs auto-merge enqueue first, and `internal/poller/poller.go::enqueueLabeledPRs` skips already-queued PRs.
An upper member's auto-merge can therefore override a correct top label and silently land into the member below.
If any member has auto-merge enabled, remove it and inspect queue state before authorization.
Adding the correct top label does not repair an already queued entry; resolve that entry with the operator before proceeding.

After authorization, the author does not wait for landing and can begin other work.
The queue owns testing and landing; rejection arrives as a queue comment on the PR.

## Fleet upstream overrides

For this protocol, these first-party overrides take precedence over examples in the unedited upstream `mergify-stack` skill.
Stack publication requires native registration (default since mergify-cli 2026.9.16.1; never pass `--no-github-native` and never set `mergify-cli.stack-github-native false`) and the registration checks in §Queue authorization, even when an upstream example uses plain push.
The client silently skips registration where GitHub's Stacks API is unavailable, so the default does not replace those checks.

The remote stack namespace comes from `mergify-cli.stack-branch-prefix`, defaulting to `stack/<author>` when unset.
See mergify-cli `crates/mergify-stack/src/stack_context.rs::configured_branch_prefix`, `default_branch_prefix`, and `resolve_default_branch_prefix`.
Keep that published namespace and the PR-opening identity stable across updates so stack discovery finds the existing PRs.
The local work branch is separate from generated remote stack branches; renaming it alone does not redefine their identity.
There is no fixed fleet prefix that replaces the configured namespace.

Never resync or repush a landed stack as the normal author workflow; start a fresh stack for subsequent work.
Merged detection requires a merge timestamp and a head matching the local commit (`crates/mergify-stack/src/sync_status.rs::classify` and `crates/mergify-stack/src/changes.rs::classify`).
Closed-unmerged PRs can be recreated by the client (`crates/mergify-stack/src/remote_changes.rs::group_by_change_id`).
A controlled test of how the client treats a landed stack is a verification activity, not permission to reuse one.

## Optional assertions

Where a `stack-land` tool is installed, `stack-land --dry-run --tip REV PR...` is only an optional diagnostic in this protocol, never a landing mechanism or prerequisite for authorization.
It checks target ancestry, exactly one valid `Change-Id` per selected commit, and nonempty reported-check sets containing only `SUCCESS`, `NEUTRAL`, or `SKIPPED`.
Pending, failing, empty, or other check sets fail that diagnostic.
These all-member assertions differ from the queue's selected-head gate and establish neither review approval nor PR-set completeness.
Do not invoke the tool's real mode.

## VCS routing

Git is the baseline; jj is an upgrade path when conflict volume warrants it.
The shared `Change-Id` format preserves identity and PR bookkeeping across that switch.
Use `mergify-stack` for Git-native local mechanics under the first-party overrides above.
When `.jj/` is present, keep development-join, hazard, recovery, and worktree operations in `jj-version-control`.
In either mode, workers return verified refs and the publisher follows §Queue authorization for external handoff.
