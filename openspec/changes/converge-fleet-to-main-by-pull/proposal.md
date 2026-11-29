---
linear_story_id: CAM-150
linear_story_identifier: CAM-150
linear_story_title: "Converge the fleet to main by pull after every merge"
linear_story_url: https://linear.app/cameronraysmith/issue/CAM-150/converge-the-fleet-to-main-by-pull-after-every-merge
linear_story_state: Todo
linear_team: CAM
last_synced_state: Todo
last_synced_at: "2026-11-29T01:42:41Z"
review_round: 0
max_review_rounds: 3
attempt_log:
  - { at: "2026-11-29T01:42:41Z", transition: "Backlog->Todo", outcome: "posted", note: "Created CAM-150 in Todo (team CAM, no project) on proposal.md; no CAM story covered pull convergence; related to CAM-115; description seeded from proposal.md; bind comment posted; awaiting the operator's answers to Q1-Q9" }
---

## Why

A host runs `main` only when someone deploys it: the operator from stibnite, or a session through the deployer that `delegate-fleet-deploys` adds. That is an open loop. After a merge nothing brings the fleet to `main`, so hosts drift behind it until someone remembers, and laptops asleep at merge time are missed. The merge gates already build every host's configuration and push it to the binary cache. Each host should take what they admitted by itself, without a central key reaching root on it, and catch up when it wakes.

## What Changes

Decisions D1-D13 and open questions Q1-Q9 are in `design.md`. The survey behind them is `logs/pull-deploy-survey-20261128-200227.md` (ignored by git).

**Two loops on the same hosts (D1)**
- From: deploys happen only on request, by push.
- To: `delegate-fleet-deploys` stays the fast loop for development (push, on demand). This change adds a second loop: after a merge, each host converges to `main` by pulling. The two are separate changes that share a contract: the set of hosts, the development hold, the rollback watcher and the deploy record.
- Reason: a requester needs an answer within minutes. Convergence needs to keep going while nobody watches, including on hosts that were asleep.
- Impact: non-breaking. Push deploys keep working. A push deploy now pauses convergence on its host until released or expired.

**A vetted pointer (D2, D3)**
- A nixbot effect moves the branch `deploy` only after a push to `main` built every check for every host. The new head is a commit with `main`'s tree, signed with a deploy signing key held on magnetite. The key is not the cache's signing key.
- `deploy` only moves forward.
- Only vetted collaborators can open pull requests, so magnetite builds no untrusted code. cinnabar is recorded as where the signer moves later.

**A host agent that only substitutes (D4)**
- comin runs on each converging host and follows `deploy`. It accepts only heads signed by the deploy key. It builds nothing (`max-jobs = 0`): it takes what nixbot built from the binary cache, and stops if a path is missing.
- magnetite stays on push for now (D13, Q9). Its evaluations have already reset it, and comin would add an unbounded evaluation on top of nixbot's. It converges once a host agent that evaluates nothing exists.

**Rules for convergence (D5-D10)**
- Only forward: a host never switches to a revision older than the one it runs.
- A development hold, written by `delegate-fleet-deploys` into the host's deploy record, pauses convergence on that host until it is released or expires. Held hosts are reported.
- A host that was offline converges when it comes back.
- Laptops apply `main` without switching under the person using them (on idle or at next boot, Q2). Servers switch.
- Rollout runs in waves, with a health check and rollback after each host's switch. comin has neither, so this change designs both.
- A commit that needs a host's secrets sent first waits for a push deploy of that host.
- nix-darwin is a deliberate pilot: no known comin user runs comin on darwin.

**clan keeps its role (D11)**
- clan keeps installs, vars generation and upload, key rotation and ad-hoc deploys.

**Reporting (D12)**
- Every convergence, refusal, rollback and hold is recorded on the host and announced.
- A host left behind `deploy` raises an alert.

**Out of scope**
- Correcting drift while `main` is unchanged (survey §5, question 1).
- Hosts that evaluate nothing: a store-path pointer agent (Q1).
- stibnite and blackphos.
- Moving the signer to cinnabar.

## Capabilities

### New Capabilities
- `fleet-convergence` (behavioral): after a merge, every converging host comes to run the newest vetted commit by itself. It moves only forward, builds nothing, respects development holds, catches up after being away, spares a person at a laptop, proceeds in waves, and returns a host that fails its health check to its previous configuration. Every outcome is recorded and announced, and a host left behind raises an alert.
- `fleet-convergence-interface` (interface): the `deploy` branch and the effect that alone moves it; the deploy signing key and comin's signature check; comin's settings on each converging host; the gate that accepts a pending generation (hold, forward, wave, laptop condition, needs-push trailer); the hold and convergence lines in the deploy record; the armed watcher, health check and rollback; the wave refs; the topic and the alert rule. Trust boundary: the properties end at the deploy signing key on magnetite and at the merge gates. Root on magnetite, a collaborator who merges harmful code, or the binary cache serving a substituted path are outside it. No guarantee is claimed past the activation a host performs.

### Modified Capabilities
- None in this proposal. The designation rows (`vetted commit`, `convergence`, `development hold`, `wave`, `deploy signing key`) and the world assumptions in `design.md` (§World assumptions) become a `world-assumptions` delta once Q1-Q9 are answered, because the answers change their wording (task 1.1).

## Impact

- New:
  - the `deploy` branch and a ruleset on GitHub that lets only the effect's App move it;
  - the effects `advance-deploy` (on `main`) and `advance-waves` (scheduled);
  - the effect secret `DEPLOY_SIGNING_KEY` and its committed public half;
  - `modules/system/fleet-convergence.nix` (comin and the gate, NixOS and darwin);
  - fleet obligations and fixture checks;
  - the ntfy topic `fleet-converge` and an alert rule.
- Changed:
  - the comin flake input, added;
  - the deploy record, which gains hold, release and convergence lines;
  - `fleet-deploy-watch`, which gains a local confirm.
- Interacts with:
  - `delegate-fleet-deploys`, which writes and releases the hold and records the commit it deployed (a task proposed to that change);
  - CAM-112, the agent host and cinnabar's successor, where the signer may move;
  - the fleet alert evaluator.
- Unchanged: clan's install, vars and update paths; nixbot and gitea-mq; stibnite's `just activate`.
