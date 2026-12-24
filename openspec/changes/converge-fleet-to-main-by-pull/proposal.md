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
  - { at: "2026-12-21T16:50:00Z", transition: "proposal->description", outcome: "dropped", note: "proposal.md revised on 2026-12-21 for deploys that upload no key: a host waits for its machine key and not for a push, and clan no longer carries the routine push. The issue description was not re-synced, because the revising session made no Linear write; re-sync it from proposal.md when the revision lands. State unchanged, In Progress" }
  - { at: "2026-12-21T17:35:30Z", transition: "proposal->description", outcome: "dropped", note: "proposal.md revised on 2026-12-21 for the operator's decision of 2026-12-17: a merge alone changes no host, the operator releases a built commit by a steering-key signature, comin accepts only those keys, and no effect holds a signing key. The issue's title and description still say hosts converge after every merge; they were not re-synced, because the revising session made no Linear write. Re-sync both from proposal.md when the revision lands. State unchanged, In Progress" }
  - { at: "2026-12-23T20:07:20Z", transition: "proposal->description", outcome: "dropped", note: "proposal.md revised on 2026-12-23 for the operator's answers of that day: the change ends with pyrite, cinnabar and magnetite following releases and the Macs are later; the fleet deployer deploys only what was released; a release becomes a host's start-up system only after it is confirmed. The issue's title and description were not re-synced, because the revising session made no Linear write; re-sync both from proposal.md when the revision lands. State unchanged, In Progress" }
---

## Why

A host runs `main` only when someone deploys it: the operator from stibnite, or a session through the deployer that `delegate-fleet-deploys` adds. That is an open loop. After a merge nothing brings the fleet to `main`, so hosts drift behind it until someone remembers, and laptops asleep when someone deploys are missed. The merge gates already build every host's configuration and push it to the binary cache. Once the operator releases what they admitted, each host should take it by itself, without a central key reaching root on it, and catch up when it wakes.

## What Changes

Decisions D1-D16 are in `design.md`, and the questions Q1 to Q9 are settled there as decisions. The survey behind them is `logs/pull-deploy-survey-20261128-200227.md` (ignored by git), and the facts behind the revision on comin, iets, magnetite and reporting are in `logs/cam150-revision-research-20261129-003828.md` (ignored by git).

The plan as it stands on 2026-12-23, after the operator's answers of that day to a review of it:
- This change ends when three hosts follow releases: pyrite, then cinnabar, then magnetite. Whether and when argentum and rosegold follow is later and the operator's to decide; their design is kept (D15).
- Hosts follow the public repository, and releases are signed there. Asked on 2026-12-23 to approve the plan, the operator agreed in general and added a requirement: the setup must also work with a repository that refuses an anonymous read and holds this flake in a subdirectory. So the repository's address, the directory that holds the flake and the read credential are one setting that every reader takes, built before any host is enrolled. The setting is not the whole of a switch of repository, which this change does not build; D4 lists its steps, the tools that ignore the directory, and the three things it would still need designed.
- He approved the release rules, the source setting included, later that day; `design.md` records what the approval covers and what is still asked at its own time.
- The fleet deployer deploys only a commit at or before the newest release, which `delegate-fleet-deploys` states and builds. The operator's answer was "Yes, if this seems most reasonable and in line with our security posture."
- Each act stays his at the time it is made: the branch rule on GitHub, the first releases, switching the deployer's check on, and enrolling each server.
- What the rule covers, in plain words: "only released commits act" is a rule about servers. A push to `main` still publishes the documentation site and the package releases, by nixbot's own jobs, and writes its records; those follow `main`, not `deploy`. Whether they should follow releases is not decided here.
- The release step is built first, then the deployer's check, then the three servers in turn. After a release, a deploy through the deployer is the normal route for a server that is awake, and the waves serve a release that nobody pushes (D8).
- A release becomes the system a host starts from only after its health check confirmed it (D16).
- One limit is stated and not closed: no host checks that a release was signed with a touch, so a release could probably be signed with the PIN alone. Whether hosts should check is the operator's to decide, and undecided (D3).

The three paragraphs below record how the plan came to this; where they say that questions remain for the operator, `design.md` §Open Questions now gives the answers.

Revised on 2026-12-21: the operator decided that no deploy uploads anything to a host, by pull or by push. The rule that a commit needing a push waits for one is therefore replaced by a comparison of machine keys (D11). The analysis behind that decision is `logs/track-secret-rotation/deploy-and-secrets-long-term-options-20261221.md` (ignored by git). The review of the revision, on the same day, decided four of the points it had left open and left two questions for the operator, both answered since; both lists are in `design.md` §Open Questions.

Revised a second time on 2026-12-21, for a decision the operator made on 2026-12-17. A merge to `main` does not by itself run as root on a machine: a deploy needs an act that a session of a workstation account cannot perform. He took that as a rule with no exception, so no host converges from `main` unattended; a test host could later be named as one. With it he accepted this shape: the build service builds and the merge queue lands as before, a touch of one of his steering keys signs the `deploy` commit, comin on every host accepts only those keys, one touch releases to every host and every wave, and it is one touch per release, not per merge. He accepted its costs: nothing deploys until he touches, an urgent fix needs him present, with the hand deploy remaining, and an outage of the build service stops releases. Until this revision the plan had a nixbot effect sign `deploy` with a key held on magnetite, under which every merge would have become a deploy. The review of this revision, on the same day, decided five of the points the decision left open and left three questions for the operator, the first being whether the rule also covers the push deploys that sessions request through the fleet deployer. He answered that one on 2026-12-23: it does. Both lists are in `design.md` §Open Questions.

Revised on 2026-12-23, after a review of the whole plan, a runtime test of 2026-12-22 on pyrite with comin v0.15.0, and the operator's answers. Besides the plan above it fixes five faults before any host is enrolled: a release whose secrets failed to install passed the health check; comin kept the signers it had read when it started; a release was a host's start-up system before it was confirmed; a deploy could start while a rollback watcher was still running; and the watcher read for itself which system to return to. The 24-hour hold after a hand deploy is dropped.

**Two loops on the same hosts (D1)**
- From: deploys happen only on request, by push.
- To: `delegate-fleet-deploys` stays the fast loop for development (push, on demand). This change adds a second loop: after the operator releases a merged commit, each host converges to it by pulling. The two are separate changes that share a contract: the set of hosts, the development hold, the rollback watcher and the deploy record.
- Reason: a requester needs an answer within minutes. Convergence needs to keep going while nobody watches, including on hosts that were asleep.
- Impact: non-breaking. Push deploys keep working. A push deploy now pauses convergence on its host until released or expired.

**A pointer the operator signs (D2, D3)**
- A merge alone changes no host. The operator releases: at a workstation, one command signs, with a steering key, a commit that carries `main`'s tree at a merged commit the build service built for every host. A steering key is a key held in one of his hardware security keys, which signs only after its PIN, so no session can use it without that PIN. The release command also asks for a touch, but no host checks that there was one (D3).
- A nixbot effect records each `main` commit that built every check for every host on the branch `deploy-proposed`, unsigned. On a schedule the same effect moves the branch `deploy` to a commit the operator signed, and only when that commit carries a recorded commit's tree. The effect holds no signing key, and the effect secret `DEPLOY_SIGNING_KEY` is withdrawn; it was never created.
- `deploy` only moves forward. One release covers every merge before it, and every wave takes the same signed commit.
- comin's signers are the operator's steering keys, read from the declaration the fleet deployer already uses for releasing holds. No machine holds a key comin accepts.

**A host agent that only substitutes (D4, D14)**
- comin runs on every deploy target and follows `deploy`. It accepts only heads signed by one of the operator's steering keys. It builds nothing (`max-jobs = 0`, no builders): it takes what nixbot built from the binary cache, and stops if a path is missing. On NixOS it also sets `always-allow-substitutes = true`, because the NixOS system derivation forbids substitution otherwise and would have to be built.
- comin evaluates with the fleet's stock Nix. iets is not used for it: iets' `nix derivation show` writes no `.drv` file, and comin builds the `.drv` it just showed (D14).

**magnetite converges too, last and bounded (D13)**
- magnetite runs comin like every other host, in the last wave. comin's evaluations there wait on the host's evaluation lock, so they never run beside nixbot's, and comin's unit has a hard memory limit.
- The gate on magnetite refuses while nixbot has builds pending or running, because a switch restarts nixbot and would kill them.

**Rules for convergence (D5-D10, D15)**
- Only forward: a host never switches to a revision older than the one it runs.
- A development hold, written by `delegate-fleet-deploys` into the host's deploy record, pauses convergence on that host until it is released or expires. Held hosts are reported.
- A host that was offline converges when it comes back.
- Laptops apply `main` without switching under the person using them: after 30 minutes of inactivity on mains power, not at next boot. Servers switch.
- Rollout runs in waves, with a health check and rollback after each host's switch. comin has neither, so this change designs both. The wave list is pyrite and argentum, then cinnabar, then rosegold, then magnetite, each following once the one before it converged, with a laptop that was switched off since before the release holding the next wave only until it has been silent for 24 h, and any other silent host holding it until a person acts. This change enrols pyrite, cinnabar and magnetite; a host that is not enrolled is not waited for.
- A release becomes the system a host starts from only after it is confirmed: comin activates without making it the start-up system, and the health hook does that after a pass. A host restarted before then starts its last confirmed system, and the ordinary rollback goes back one release (D16).
- A host does not converge to a commit that names a machine key it does not hold. It waits, and is reported as waiting, by a warning, until the operator installs that key; no deploy sends a host a key or a secret (D11).
- nix-darwin is a deliberate pilot, and later: no known comin user runs comin on darwin, and neither Mac is enrolled by this change's finish line. The design kept for that day has argentum observe-only for two weeks, applying only if its evaluations stayed under 3 GiB, free disk stayed at or above 20 GiB and memory pressure was never left at critical, because it has 8 GiB, as rosegold has, macOS grows swap into free disk, and nix-darwin can put no memory limit on comin. The collector already records the Macs' memory pressure, swap-out, compressed memory and swap series for this.

**What clan keeps, and what it no longer does (D11)**
- clan keeps the inventory, vars generation, installs, and the stored copy of each host's machine key with its upload under a hardware-held root key.
- clan no longer carries the routine push. The deployer activates what the build service built and uploads nothing, and `clan machines update` remains only in the hand deploy, under a root key, for installing or repairing a machine key and for deploying when the deployer is broken.

**Reporting (D12)**
- Every convergence, refusal, rollback and hold is recorded on the host and announced.
- The deploy record gains the commit, the system profile's generation number, and the hold and convergence fields, and its table in the telemetry store keeps them.
- A host's convergence is measured centrally by matching its running system against nixbot's build outputs for `main`, already in the telemetry store. A host left behind the newest release raises an alert from that match. Merges that await a release raise no alert; one low-priority line a day says how many await and since when. The store gains a record of each release, and a head on `deploy` that no steering key signed raises a warning.
- comin's metrics are scraped on loopback, and a new dashboard, `fleet-convergence`, shows each host's state.

**Out of scope**
- Correcting drift while `main` is unchanged (survey §5, question 1).
- Hosts that evaluate nothing: a store-path pointer agent, recorded in D14 as the later replacement for host evaluation.
- stibnite and blackphos.
- Enrolling argentum and rosegold, which is later and the operator's to decide.
- A host that converges from `main` unattended.
- The guard on the planned file of ceilings, the rules that cap what each key and account may reach. The operator decided on 2026-12-17 that root keys sign it. A session's note of 2026-12-02 records the steering keys on the same two security keys as the root keys; the repository does not record that yet (D3).

## Capabilities

### New Capabilities
- `fleet-convergence` (behavioral): a merge alone changes no host. After the operator releases a merged commit, every converging host comes to run it by itself. It moves only forward, builds nothing, respects development holds, catches up after being away, spares a person at a laptop, proceeds in waves, and returns a host that fails its health check to its previous configuration. Every outcome is recorded and announced, and a host left behind raises an alert.
- `fleet-convergence-interface` (interface): the `deploy` branch, the effect that records built commits and alone moves it, the release command, and the steering keys that are comin's only signers; comin's settings on each converging host, its evaluator, its evaluation lock and memory limit; the gate that accepts a pending generation (hold, forward, wave, laptop condition, machine key held, nixbot idle on magnetite); the deploy record's line kinds and the table that keeps them; the armed watcher, health check and rollback, and the step that makes a confirmed release the start-up system; the wave refs; the topic, the comin scrape, the dashboard, the alert rules and the record of releases. Trust boundary: the properties end at the operator's security keys and workstation and at the merge gates. Outside it are a security key that signs without its PIN, software on the operator's workstation that has the PIN and signs with a plugged-in key without a touch, which no host can tell from a release, a workstation that hands the key something other than what the operator meant to release, root on magnetite, which holds no key comin accepts, a collaborator who merges harmful code, and the binary cache serving a substituted path. So is how a machine key reaches a host: the gate only compares the key a host holds with the key a commit names. No guarantee is claimed past the activation a host performs.

### Modified Capabilities
- None in this proposal. The designation rows (`vetted commit`, `convergence`, `development hold`, `wave`, `release`, `steering key`, `observing host`) and the world assumptions in `design.md` (§World assumptions) are a `world-assumptions` delta since task 1.1; the revision of 2026-12-21 for releases withdrew the row `deploy signing key` and added `release` and `steering key`. The requirement that a secret file under `vars/` names its reading machine's key, which this change's machine-key rule rests on, is written in `delegate-fleet-deploys`' delta to `secret-custody-interface`.

## Impact

- New:
  - the branches `deploy`, `deploy-proposed` and `deploy-signed`, and rulesets on GitHub that let only the effect's App move the first two;
  - the effects `advance-deploy` (on `main`, and scheduled) and `advance-waves` (scheduled), neither holding a signing key;
  - the release command the operator runs at a workstation with a steering key;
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
  - `delegate-fleet-deploys`, which writes and releases the hold, records the commit it deployed, and, by the decision of 2026-12-23, deploys only what the operator released once its release check is switched on;
  - `track-secret-rotation`, whose replacement of a machine key writes the new key to the host before the commit that names it merges, so that no host waits at that commit;
  - the fleet deployer's declaration of steering keys (`flake.users.<account>.meta.steeringKeys`), which this change also reads as comin's signers;
  - the fleet alert evaluator.
- Unchanged by this change: clan's install and vars paths; nixbot and gitea-mq; stibnite's `just activate`. `clan machines update` stops being the deployer's deploy step in `delegate-fleet-deploys`, not here.
