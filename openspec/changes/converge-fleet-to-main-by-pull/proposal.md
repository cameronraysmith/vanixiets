---
linear_story_id: CAM-150
linear_story_identifier: CAM-150
linear_story_title: "Converge the fleet to main by pull after every merge"
linear_story_url: https://linear.app/cameronraysmith/issue/CAM-150/converge-the-fleet-to-main-by-pull-after-every-merge
linear_story_state: In Progress
linear_team: CAM
last_synced_state: In Progress
last_synced_at: "2026-11-30T07:44:47Z"
review_round: 0
max_review_rounds: 3
attempt_log:
  - { at: "2026-11-29T01:42:41Z", transition: "Backlog->Todo", outcome: "posted", note: "Created CAM-150 in Todo (team CAM, no project) on proposal.md; no CAM story covered pull convergence; related to CAM-115; description seeded from proposal.md; bind comment posted; awaiting the operator's answers to Q1-Q9" }
  - { at: "2026-11-30T07:44:47Z", transition: "Todo->In Progress", outcome: "posted", note: "Moved to In Progress on 2026-11-30 as the first build pull requests landed (#4605 deploy-record helper, readers and store columns; #4606 darwin memory series and comin scrape; #4607 world-assumptions delta, lock-wrapped nix, fleet-convergence library, obligation and gate)" }
---

## Why

A host runs `main` only when someone deploys it: the operator from stibnite, or a session through the deployer that `delegate-fleet-deploys` adds. That is an open loop. After a merge nothing brings the fleet to `main`, so hosts drift behind it until someone remembers, and laptops asleep at merge time are missed. The merge gates already build every host's configuration and push it to the binary cache. Each host should take what they admitted by itself, without a central key reaching root on it, and catch up when it wakes.

## What Changes

Decisions D1-D15 are in `design.md`, and every open question is settled there as a decision. The survey behind them is `logs/pull-deploy-survey-20261128-200227.md` (ignored by git), and the facts behind the revision on comin, iets, magnetite and reporting are in `logs/cam150-revision-research-20261129-003828.md` (ignored by git).

**Two loops on the same hosts (D1)**
- From: deploys happen only on request, by push.
- To: `delegate-fleet-deploys` stays the fast loop for development (push, on demand). This change adds a second loop: after a merge, each host converges to `main` by pulling. The two are separate changes that share a contract: the set of hosts, the development hold, the rollback watcher and the deploy record.
- Reason: a requester needs an answer within minutes. Convergence needs to keep going while nobody watches, including on hosts that were asleep.
- Impact: non-breaking. Push deploys keep working. A push deploy now pauses convergence on its host until released or expired.

**A vetted pointer (D2, D3)**
- A nixbot effect moves the branch `deploy` only after a push to `main` built every check for every host. The new head is a commit with `main`'s tree, signed with a deploy signing key held on magnetite. The key is not the cache's signing key.
- `deploy` only moves forward.
- Only vetted collaborators can open pull requests, so magnetite builds no untrusted code. cinnabar is recorded as where the signer moves later.

**A host agent that only substitutes (D4, D14)**
- comin runs on every deploy target and follows `deploy`. It accepts only heads signed by the deploy key. It builds nothing (`max-jobs = 0`, no builders): it takes what nixbot built from the binary cache, and stops if a path is missing. On NixOS it also sets `always-allow-substitutes = true`, because the NixOS system derivation forbids substitution otherwise and would have to be built.
- comin evaluates with the fleet's stock Nix. iets is not used for it: iets' `nix derivation show` writes no `.drv` file, and comin builds the `.drv` it just showed (D14).

**magnetite converges too, last and bounded (D13)**
- magnetite runs comin like every other host, in the last wave. comin's evaluations there wait on the host's evaluation lock, so they never run beside nixbot's, and comin's unit has a hard memory limit.
- The gate on magnetite refuses while nixbot has builds pending or running, because a switch restarts nixbot and would kill them.

**Rules for convergence (D5-D10, D15)**
- Only forward: a host never switches to a revision older than the one it runs.
- A development hold, written by `delegate-fleet-deploys` into the host's deploy record, pauses convergence on that host until it is released or expires. Held hosts are reported.
- A host that was offline converges when it comes back.
- Laptops apply `main` without switching under the person using them: after 30 minutes of inactivity on mains power, not at next boot. Servers switch.
- Rollout runs in waves, with a health check and rollback after each host's switch. comin has neither, so this change designs both. The waves are pyrite and argentum, then cinnabar, then rosegold, then magnetite, each soaking 2 h, with an unreachable host holding the next wave for at most 24 h.
- A commit that needs a host's secrets sent first waits for a push deploy of that host.
- nix-darwin is a deliberate pilot: no known comin user runs comin on darwin. argentum is its first host, beside pyrite in the first wave. It runs observe-only for two weeks and applies only if its evaluations stayed under 3 GiB, free disk stayed at or above 20 GiB and memory pressure was never left at critical, because it has 8 GiB, macOS grows swap into free disk, and nix-darwin can put no memory limit on comin. The collector gains the Macs' memory pressure, swap-out, compressed memory and swap series for this. rosegold follows in a later wave.

**clan keeps its role (D11)**
- clan keeps installs, vars generation and upload, key rotation and ad-hoc deploys.

**Reporting (D12)**
- Every convergence, refusal, rollback and hold is recorded on the host and announced.
- The deploy record gains the commit, the system profile's generation number, and the hold and convergence fields, and its table in the telemetry store keeps them.
- A host's convergence is measured centrally by matching its running system against nixbot's build outputs for `main`, already in the telemetry store. A host left behind raises an alert from that match.
- comin's metrics are scraped on loopback, and a new dashboard, `fleet-convergence`, shows each host's state.

**Out of scope**
- Correcting drift while `main` is unchanged (survey §5, question 1).
- Hosts that evaluate nothing: a store-path pointer agent, recorded in D14 as the later replacement for host evaluation.
- stibnite and blackphos.
- Moving the signer to cinnabar.

## Capabilities

### New Capabilities
- `fleet-convergence` (behavioral): after a merge, every converging host comes to run the newest vetted commit by itself. It moves only forward, builds nothing, respects development holds, catches up after being away, spares a person at a laptop, proceeds in waves, and returns a host that fails its health check to its previous configuration. Every outcome is recorded and announced, and a host left behind raises an alert.
- `fleet-convergence-interface` (interface): the `deploy` branch and the effect that alone moves it; the deploy signing key and comin's signature check; comin's settings on each converging host, its evaluator, its evaluation lock and memory limit; the gate that accepts a pending generation (hold, forward, wave, laptop condition, needs-push trailer, nixbot idle on magnetite); the deploy record's line kinds and the table that keeps them; the armed watcher, health check and rollback; the wave refs; the topic, the comin scrape, the dashboard and the alert rule. Trust boundary: the properties end at the deploy signing key on magnetite and at the merge gates. Root on magnetite, a collaborator who merges harmful code, or the binary cache serving a substituted path are outside it. No guarantee is claimed past the activation a host performs.

### Modified Capabilities
- None in this proposal. The designation rows (`vetted commit`, `convergence`, `development hold`, `wave`, `deploy signing key`) and the world assumptions in `design.md` (§World assumptions) become a `world-assumptions` delta in task 1.1, now that every question that would have changed their wording is settled.

## Impact

- New:
  - the `deploy` branch and a ruleset on GitHub that lets only the effect's App move it;
  - the effects `advance-deploy` (on `main`) and `advance-waves` (scheduled);
  - the effect secret `DEPLOY_SIGNING_KEY` and its committed public half;
  - `modules/system/fleet-convergence.nix` (comin and the gate, NixOS and darwin);
  - a lock-wrapped `nix` for comin's evaluating commands on NixOS (`flake.lib`, beside the `nix-eval-jobs` lock wrapper);
  - fleet obligations and fixture checks;
  - the ntfy topic `fleet-converge`, the SQL alert rule `ConvergenceBehind`, the `comin` scrape job and the Perses dashboard `fleet-convergence`.
- Changed:
  - the comin flake input, added;
  - the deploy record, whose activation line gains the generation number and which gains hold, release, convergence, rejection and waiting lines;
  - `devloop.deploy_record` in the telemetry store, which keeps the new fields;
  - the Dev loop dashboard, whose Deploys panel links to `fleet-convergence`;
  - `fleet-deploy-watch`, which gains a local confirm.
- Interacts with:
  - `delegate-fleet-deploys`, which writes and releases the hold and records the commit it deployed (a task proposed to that change);
  - CAM-112, the agent host and cinnabar's successor, where the signer may move;
  - the fleet alert evaluator.
- Unchanged: clan's install, vars and update paths; nixbot and gitea-mq; stibnite's `just activate`.
