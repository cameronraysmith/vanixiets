## Context

Today a host changes configuration only when it is pushed to: by the operator from stibnite (`clan machines update`, `just activate`), or, once `delegate-fleet-deploys` lands, by a session through the deployer on cinnabar.
Both are open loops: each deploy is one event, and nothing afterwards compares a host with `main` or brings it there.
A merge that nobody deploys leaves the fleet behind `main`, and a laptop asleep when someone deploys is missed.

What is in place, read on 2026-11-28 (survey: `logs/pull-deploy-survey-20261128-200227.md`, ignored by git):
- gitea-mq lands on `main` only what nixbot built. `nixbot.toml` sets `attribute = "checks"`, so every `nixos-<host>` and `darwin-<host>` machine check is built. The machine checks are the hosts' toplevels with the fleet obligations folded in (`modules/checks/machines.nix:144-158`). The aarch64-darwin checks have been required since 2026-11-25.
- nixbot pushes every build to niks3, and hosts substitute from `cache.scientistexperience.net`.
- nixbot runs a `main` push's onPush effects only after all of that build's builds succeeded (Mic92/nixbot `b0472661`, `docs/EFFECTS.md:50-67`, `nixbot/nixbot/after_build.py:36`).
- The effects are data in `modules/effects/vanixiets/effects.nix`, interpreted by `registry.nix`. Their secrets are `flake.lib.vanixietsEffectSecrets` (`secrets.nix`), held on magnetite and scoped per repository, not per effect. The App `vanixiets-flake-updater` already pushes to this repository from effects (`pull-request-notes`).
- No host configuration reads `self.rev`, `self.shortRev` or `self.lastModified`, and `system.configurationRevision` is unset (`rg` over `modules/` and `lib/`). So a host's closure depends on the commit's tree, not on its hash.
- `/var/log/deploy-record.jsonl` records every activation on every machine (`modules/system/deploy-record.nix`) and ships to the telemetry store.
- `delegate-fleet-deploys` supplies:
  - the deploy targets `flake.lib.fleetDeployer.targets` (argentum, cinnabar, magnetite, pyrite, rosegold);
  - `fleet-deploy-watch`, which rolls a host back unless confirmed;
  - a health check, the topic `fleet-deploy`, and `fleet-deploy-request`, which records `commit` per request on cinnabar. The host's deploy record carries no commit.

comin at `21ad96a` (nlewo/comin), the host agent this change adopts:
- It polls git remotes, follows a `main` branch per remote, and evaluates and builds `git+file://<checkout>?rev=<commit>` on the host. That is the same flake reference form nixbot builds (`internal/executor/nix_flake.go:61`).
- It refuses a `main` that moved to a commit not descending from the last deployed one (`docs/design.md`).
- It verifies an SSH or GPG signature on the selected commit only (`internal/repository/repository.go:220-232`).
- Its deployment operation is `switch`, `test` or `boot` on NixOS. On nix-darwin the operation is ignored: it always runs `activate-user` and `activate` (`internal/executor/utils.go:268-295,332-347`).
- `deployConfirmer.mode = "manual"` holds a built generation until `comin confirmation accept`.
- `postBuildCommand` and `postDeploymentCommand` receive `COMIN_GIT_SHA`, `COMIN_GENERATION` and `COMIN_STATUS`.
- It has no health check and no rollback (nlewo/comin#59). It retries failed builds forever (`buildRetryTimer`).

Of the users the survey found:
- four point comin at a branch that CI moves after building every host: JulienMalka/snowfield (a nixbot effect), kleinbem, queze1 and xinyangli;
- kleinbem sets `max-jobs = 0` so devices build nothing;
- measlesbagel built a confirm-or-rollback watchdog around comin;
- the one clan+comin user, AodhanHayter/kin, keeps `clan machines install`, `clan vars generate` and ad-hoc `clan machines update` on push;
- nobody runs comin on nix-darwin.

Stakeholders:
- the operator, who approves scope and holds the recovery path;
- cameron's and janettesmith's agent sessions, which push deploys during development;
- janettesmith (rosegold) and christophersmith (argentum), whose laptops would change without them asking.

## Goals / Non-Goals

**Goals:**
- After a merge, every converging host comes to run the newest vetted commit without anyone deploying it, and a host that was away catches up when it returns.
- A host takes only what the merge gates admitted and nixbot built, signed by a key that exists only where effects run, and builds nothing itself.
- A host never moves backwards, never switches under a person at a laptop, and pauses while a push deploy holds it.
- A switch that breaks a host is undone without a person, and stops the rollout.
- Every convergence, refusal, rollback and hold is recorded on the host and announced, and a host left behind raises an alert.

**Non-Goals:**
- Correcting drift while `main` is unchanged. comin acts on a new commit, not on a changed host (survey §3).
- A host agent that evaluates nothing (Q1). It is recommended as a later replacement, not built here.
- stibnite (the operator's workstation) and blackphos (not enrolled).
- Moving the signer to cinnabar or its CAM-112 successor.
- Changing comin upstream, clan-core, nixbot or gitea-mq.

## Decisions

### D1: Two loops on the same hosts, as two changes with one contract
- **Choice**: `delegate-fleet-deploys` stays the fast loop: push, on demand, with an answer in the request. This change is the slow loop: pull, after every merge, by the host itself. They share four things, and each is owned once:
  - the set of hosts, `flake.lib.fleetDeployer.targets`, read here and minus magnetite until Q9 is answered (D13);
  - the development hold, written and released by the deployer and read here (D6);
  - `fleet-deploy-watch`, armed and confirmed here as there (D9);
  - the deploy record, which gains hold, release and convergence lines (D6, D12).
- **Rationale**: the push loop answers a requester within minutes and needs a deployer that can reach root. The pull loop must keep going while nobody watches, needs no inbound credential, and must reach laptops that were asleep when the merge happened (A157). One mechanism serves neither well. The closed-loop argument (`GitOps vs. Push Deployments`) is about the second loop.
- **Alternatives considered**: deploy-on-merge from a nixbot effect over SSH (`runNixOS`/`runNixDarwin`; delegate's O7). It is still open loop, misses sleeping laptops, and gives magnetite root on every host. Extending the deployer with a scheduler instead of pulling: same reach problem.

### D2: The pointer is a `deploy` branch, moved only by a nixbot effect after `main` built every host
- **Choice**: an onPush effect `advance-deploy` in `modules/effects/vanixiets/effects.nix`, running on pushes to `main` only, under lock `advance-deploy`. In nixbot's checkout of the pushed commit it:
  1. fetches `deploy` and refuses unless the pushed commit descends from the `main` commit the current `deploy` head names (its second parent), so a restarted old build cannot move it back;
  2. creates a commit whose tree is the pushed commit's tree and whose parents are the current `deploy` head and the pushed commit, with the trailer `Main: <sha>` and, when needed, `Needs-Push: <host>…` (D11);
  3. signs it with the deploy signing key (D3) and pushes it as `deploy` without force, with an installation token of the App, narrowed to contents write.

  A GitHub ruleset on `deploy` admits pushes from that App only, and forbids force pushes and deletion.
  The effect's rehearsal (`checks.advance-deploy-rehearsal`) runs the program against a local bare repository: a forward move, a refused backward move, a refused unsigned push, and the trailer on a fixture with a changed activation var.
- **The fact it establishes** (`preferences-nix-ci-cd-integration` §Effect execution strategies): every host's configuration at this commit was built by the required checks and is in the binary cache. No evaluation, build or existing check records that where a host can read it. It cannot be a derivation input, because it is the outcome of that very build.
- **Rationale**: this is the established pattern (snowfield with a nixbot effect; kleinbem, queze1 and xinyangli with other CI). Hosts poll a branch, so no credential or network path from CI into the fleet is needed.
- Parent order and tree identity keep `deploy` a forward-only history that comin accepts (it refuses a non-descending `main`). Because closures depend on the tree only (Context), a host evaluating the `deploy` commit gets exactly the closures nixbot built for `main`. D10's obligation keeps it that way.
- **Boundary**: vendored-versus-first-party. When effects run, and with which secrets, is nixbot's; the program, its refusal rules and its rehearsal are ours.
- **Alternatives considered**:
  - fast-forwarding `deploy` to `main`'s own commit: it cannot carry our signature, and `main`'s commits are signed by whoever authored them, or not at all;
  - a signed tag: comin verifies commits, not tags;
  - a niks3 pin per host: needs a non-evaluating agent (Q1);
  - `when.changed` over the targets' toplevels, so `deploy` moves only when a closure changes: it saves host evaluations but needs registry support for onPush `when`. It is deferred, since an unchanged closure costs one evaluation and no activation.

### D3: The deploy head is signed by its own key, held on magnetite
- **Choice**:
  - A new effect secret `DEPLOY_SIGNING_KEY` (`flake.lib.vanixietsEffectSecrets`, hidden prompt): an ed25519 key made for this alone. It is not the cache's signing key, not the App key and not a person's key.
  - Its public half is committed as `flake.lib.fleetConvergence.signer` and rendered into the allowed-signers file comin reads (`sshAllowedSignersPath`), with principal `deploy@vanixiets` and namespace `git`.
  - Only `advance-deploy` declares the secret.
- **Rationale**: a host should accept a head only from where merges become final. magnetite builds no untrusted code, because only vetted collaborators can open pull requests and nixbot's approval holds anything else (`modules/nixos/nixbot.nix` `prApproval`). Keeping the key apart from the cache key means a leaked deploy key cannot forge cache entries, and the reverse holds too.
- cinnabar runs no build and no session code, so it is the better long-term holder. It is recorded as the place to move the signer to, with CAM-112's successor, by a signing request from the effect.
- **Boundary**: source-versus-delivered. The repository carries the public half only, and the private key reaches the effect sandbox through nixbot's secrets file.
- **Accepted risk**: nixbot scopes secrets per repository. Any effect declared on `main` could name `DEPLOY_SIGNING_KEY`, and review is what enforces "only `advance-deploy`" (as for the App keys today).
- **Alternatives considered**: signing on cinnabar now (a new request path and credential before the loop is proven); no signature, trusting GitHub's branch protection (a forge compromise or a mis-set ruleset would then be root on every host).

### D4: comin on each converging host follows `deploy` and builds nothing
- **Choice**: `modules/system/fleet-convergence.nix` (NixOS and darwin, imported by every base, acting only on converging hosts) enables `services.comin` from a new `comin` flake input:
  - one remote, `https://github.com/cameronraysmith/vanixiets.git` (public, no token), `branches.main.name = "deploy"`;
  - a testing branch name nobody pushes;
  - `sshAllowedSignersPath` from D3;
  - `deployConfirmer.mode = "manual"` (D5);
  - `postBuildCommand` and `postDeploymentCommand` (D9, D12);
  - the exporter on loopback only.

  comin's builds run with `NIX_CONFIG` containing `max-jobs = 0` and `builders =` in comin's own environment: the systemd unit on NixOS, the launchd daemon's `EnvironmentVariables` on darwin. A missing path then fails the build instead of compiling it.
- **Rationale**: kleinbem's `requireCache` shows the setting. Setting it host-wide would stop pyrite's VM tests and any other local builds, so it is scoped to comin's process.
- Whether the daemon honours a client's `max-jobs = 0` for a root client is not yet observed (task 3.2). The fallback is comin's `buildConfirmer`, gated on `nix path-info --store <cache>` of the evaluated toplevel.
- **Boundary**: vendored-versus-first-party. Fetch, commit selection, signature check, evaluation and activation are comin's; the settings, the gate and the hooks are ours.
- **Alternatives considered**: a niks3-pin agent that never evaluates (Q1); dm-pull-deploy (NixOS only, a shared key that is root everywhere, author disabled it; survey §2); `system.autoUpgrade` (NixOS only, no signature, no forward rule).

### D5: A first-party gate decides when comin may deploy
- **Choice**: `fleet-converge-gate`, run by comin's `postBuildCommand` and by a 5-minute timer (systemd) or `StartInterval` job (launchd). It accepts the pending generation (`comin confirmation accept`) only when all of these hold:
  - no active hold (D6);
  - the generation's `Main:` commit descends from the last commit the host's deploy record attributes to it (D7);
  - the host's wave is open (D8);
  - for a laptop, the laptop condition holds (Q2, recommended: idle);
  - the `deploy` commit's `Needs-Push:` trailer does not name the host (D11);
  - the commit is not marked rejected on this host (D9).

  A refused gate leaves the generation pending and appends no record line, so comin's state shows why it waits; a refusal that lasts over an hour is posted (D12).
  The decision is a pure function over the deploy record lines, the commit trailers and the host's facts. `checks.x86_64-linux.fleet-converge-gate` runs it over fixtures with mutants.
- **Rationale**: comin's confirmer is the only hook between build and activation on both platforms, so every rule this change adds rests on it.
- **Boundary**: vendored-versus-first-party. comin keeps the generation pending; we decide when it proceeds.
- **Alternatives considered**: per-rule forks of comin (an upstream dependency we would carry); a host-wide `system.switch.inhibitors` (NixOS only, and it turns a switch into a boot rather than holding it).

### D6: The development hold is a line in the host's deploy record
- **Choice**:
  - When `fleet-deploy-request` deploys a host, it first appends `{"host","hold":"<request id>","by":"<requester>","commit":"<sha>","until":"<UTC>","ts"}` to the target's `/var/log/deploy-record.jsonl`, then waits until the host's comin is idle.
  - `fleet-deploy release <machine>` appends `{"host","release":"<request id>","by","ts"}`.
  - A hold is active while its `until` lies ahead and no later release names it.
  - The gate reads the newest hold.
  - A held host is reported once a day on `fleet-converge` at low priority, with requester, commit and expiry.

  The writing half is a task proposed to `delegate-fleet-deploys`. This change reads the line, owns the format's judge (D5's check) and owns the report.
- **Rationale**: the record is on the host, so the hold works with the forge unreachable and survives a reboot. The deployer already writes there as root through its target key, and the record already ships to the telemetry store, so held hosts are visible centrally for free. Q5 weighs a forge ref instead.
- **Boundary**: source-versus-delivered. Activation keeps writing its own lines (`deploy-record.nix`); the hold lines are appended at run time by the deployer.

### D7: Only forward, judged by the commit the host last ran
- **Choice**: the gate refuses a generation whose `Main:` commit does not descend from the newest commit attributed to this host. That commit comes from the convergence line comin's post-deployment hook writes (D12), or from the `commit` of a deployer hold. When the host has neither (first run, or a deploy by `clan machines update` from a workstation), the gate accepts only the current `deploy` head and records it.
- **Rationale**: comin's own forward rule covers its own history only. A push deploy can put a host ahead of `deploy`, and a later convergence to an older `deploy` head would undo a developer's newer `main` (the brief's "never switch to an older revision").
- **Alternatives considered**: embedding the commit in the closure through `system.configurationRevision`. That would make every commit change every host's closure, and make the signed `deploy` commit's closure differ from what nixbot built for `main`, so `max-jobs = 0` would refuse every convergence (Q7).

### D8: Waves, ordered in data, advanced centrally
- **Choice**:
  - `flake.lib.fleetConvergence.waves` is an ordered list of host lists. Wave 1 follows `deploy`; wave *k* follows `deploy-wave-<k>`.
  - A scheduled effect `advance-waves` (every 15 minutes) fast-forwards `deploy-wave-<k>` to the `deploy` commit that every wave *k*-1 host has converged to and reported healthy for a soak period (Q4). It reads the convergence lines in the telemetry store.
  - The wave refs point at existing signed `deploy` commits, so nothing new is signed.
  - An unreachable host in a wave delays the next wave for at most its soak period plus a cap. It is reported, not waited for: a sleeping laptop must not stop the servers.
- **Rationale**: hosts stay simple and never read each other's state; the halt on a failed health check is one central rule.
- **Boundary**: vendored-versus-first-party. comin follows a branch; the order, soak and halt are ours.
- **Alternatives considered**: one branch with per-host delays in the gate (no halt when an earlier host fails); comin testing branches per host (they run `test`, not a lasting switch).

### D9: Health check, rollback and the rejected commit
- **Choice**:
  - Before accepting, the gate arms `fleet-deploy-watch <id> 7200 300`, as the deployer does (systemd transient unit; launchd system-domain job on darwin).
  - comin's `postDeploymentCommand` then runs `fleet-converge-health` after a 60 s settle. It checks the same things as the deployer's health check:
    - `/run/current-system` resolves to the deployed generation;
    - no failed units (NixOS), or every `org.nixos.*` job last exited 0 (darwin);
    - the host can reach the forge and the binary cache;
    - its collector is running.
  - On a pass it confirms the watcher locally and appends the convergence line.
  - On a failure it rolls back at once, to the previous generation by profile plus activation, which writes a deploy record line. It appends `{"host","rejected":"<Main sha>","reason","ts"}`, which the gate honours, and posts at high priority, which halts the waves (D8).
  - Losing connectivity, so that nothing confirms, is the watcher's case.
  - `fleet-deploy-watch` gains a local confirm path (the same file, written by root).
- **Rationale**: comin has neither health checking nor rollback (Context). Unlike the push loop, no requester reads an unhealthy outcome, so a failed check rolls back rather than keeping the host (Q3).
- **Boundary**: vendored-versus-first-party. The watcher and the health check are ours, shared with `delegate-fleet-deploys`.

### D10: The closure stays independent of the commit hash
- **Choice**: a fleet obligation `fleetConvergence` on every machine check of a converging host requires:
  - `system.configurationRevision == null`, on NixOS and on darwin;
  - comin enabled with exactly D4's remote, branch, signer and confirmer;
  - comin's environment carrying `max-jobs = 0`;
  - the gate and health units present;
  - the host in exactly one wave.

  `checks.x86_64-linux.fleet-convergence-obligations` runs the judge over fixtures with mutants.
- **Rationale**: D2 depends on the tree alone deciding the closure. `configurationRevision` from `self.rev` is the one known way to break that, and it is checkable. Other reads of the revision are caught at runtime as a missing path (D4) and alerted (D12).

### D11: A commit that needs a push waits for one
- **Choice**: `advance-deploy` compares the set of activation-phase and partitioning-phase vars and machine keys of each converging host, between the previous `deploy` head's `Main:` commit and the pushed commit. It writes `Needs-Push: <host>` for each host whose set changed.
  The gate refuses such a commit on that host until a deploy record line written after the commit's time shows a push deploy (clan uploads those files at every update; A156). The daily report lists hosts waiting for a push.
- **Rationale**: a pull deploy uploads nothing. Today those files are the initrd SSH host key and pyrite's ZFS key (survey §4, "Secrets"). Every other secret travels encrypted in the closure and is decrypted on the host with the key it already holds (A155).
- **Boundary**: vendored-versus-first-party. Which phases clan uploads is clan's, read from `clan.core.vars.generators`.

### D12: Reporting and the stuck-host alert
- **Choice**:
  - The post-deployment hook appends `{"host","converged":"<deploy sha>","main":"<Main sha>","closure","ts"}` after a passing health check.
  - Every refusal that persists past an hour, every rejection, every hold and every needs-push wait is posted to the topic `fleet-converge` (ntfy's `alerter:fleet-*:rw` admits it), high priority for rejections.
  - `advance-deploy` writes the `deploy` head and its time to the telemetry store.
  - A fleet-alert rule `ConvergenceBehind` fires for a host whose collector is reporting, that is not held and not waiting for a push, and whose newest `main` attribution is behind the `deploy` head's `Main:` for longer than its holding time (Q8).
- **Rationale**: the closed loop needs a sensor, and the deploy record is already one, on every host and shipped. `configurationRevision` adds nothing it does not (Q7).

### D13: magnetite stays on push until a host agent evaluates nothing
- **Choice (recommended, Q9)**: magnetite is not a converging host. It stays deployed by push through the deployer, which evaluates on cinnabar, until the non-evaluating agent of Q1 exists. magnetite then converges by its store-path pin. `flake.lib.fleetConvergence.hosts` is `flake.lib.fleetDeployer.targets` minus `magnetite`, and D10's obligation fails if magnetite enables comin.
  On every other NixOS converging host, comin's `nix` is the host's lock-wrapped evaluator, put first on comin's `PATH`. comin runs `nix` from its unit's `path`, which is `config.nix.package` (`nix/module.nix:60-61`). So comin's evaluation queues behind any other evaluation there, as the evaluator section of `AGENTS.md` requires.
- **Reasoning from the documented figures, without new measurement**:
  - One host toplevel evaluates at about 2.4 GiB peak (iets on stibnite, 2026-11-23, at about the same peak as stock; `AGENTS.md`, evaluator section). comin evaluates one toplevel per new `deploy` head.
  - On magnetite (30 GiB usable of 32), nixbot's evaluation peaks at 68-72 % of its 20 GiB `MemoryHigh` (`modules/README.md` §Measurements behind the bounds), about 14 GiB. A many-attribute evaluation needs 14-18 GiB, user evaluations are throttled at user.slice's 10.1 GiB, and the binary cache, telemetry store and OmniGraph run there too. Two evaluations at once have already reset the host (2026-11-27).
  - comin's unit runs in `system.slice`, outside both `MemoryHigh` limits, and its stock `nix` takes no lock. So its 2.4 GiB comes on top of whatever runs then.
  - Its timing is the worst case. `deploy` moves when nixbot finishes `main`'s build, which is when gitea-mq's next batch evaluation starts.
  - 14-18 GiB for nixbot, up to 10.1 GiB for a user evaluation and 2.4 GiB for comin come to 26.5-30.5 GiB before the services' own memory. That is past what the host has.
- **Rationale**: magnetite builds every host and holds the signer. A convergence that takes it down stops `deploy` itself, and the host that would have to recover it is the one that failed. Its benefit is the smallest in the fleet: magnetite never sleeps, so a push deploy through the deployer reaches it at any time.
- **Alternatives considered**:
  - comin on magnetite through the evaluation lock and in a slice with `MemoryHigh = 3G`. This would fit, at the cost of waiting behind nixbot's evaluations, which run back to back while the queue is busy. It means two first-party wrappers around vendored code on the host where a mistake costs the most, and it is the recommended fallback if the operator wants magnetite converging before Q1 is answered, after a peak measured on another host as `AGENTS.md` requires;
  - comin on magnetite unwrapped (rejected by the arithmetic above).

## World assumptions

To land in a `world-assumptions` delta with numbers once Q1-Q9 fix their wording (task 1.1).
The proposed designation rows are:

| Term | Sense | World phenomenon | Status |
|---|---|---|---|
| vetted commit | — | a merged commit at which the build service built every host's configuration under the required checks and the binary cache holds the result, vouched for by the fleet's deploy signing key | shared |
| convergence | — | a host coming, by its own action, to run the configuration of the newest vetted commit it may take | shared |
| development hold | — | a person's mark on one host, set by a deploy through the deployer, asking that convergence leave the host alone until released or expired | shared |
| wave | — | one of the ordered groups of hosts that take a vetted commit only after the group before it took it and stayed healthy | shared |
| deploy signing key | — | the key that alone vouches that a commit is a vetted commit, held only where the build service runs effects | shared |

The proposed assumptions are below. Each states its violation condition, which becomes the scenario in the delta.
- The build service runs a `main` push's effects only after every build of that push succeeded (nixbot `docs/EFFECTS.md:66`, `after_build.py:36` at `b0472661`). Void when an effect runs for a failed or partial build.
- The build service has pushed every output of a build to the binary cache before that build's effects start. This is `[INFERENCE]` from the upload-local patch (`modules/nixos/nixbot.nix:251-269`) and is observed in task 2.4. Void when a host on `deploy` finds a path missing that the build produced.
- comin verifies only the selected commit's signature, and refuses a followed branch that moved to a non-descendant of its last deployed commit (comin `docs/design.md`, `repository.go:220-232` at `21ad96a`). Void at a comin bump that changes either.
- comin ignores the deployment operation on nix-darwin and always activates (`utils.go:268-295,332-347` at `21ad96a`). Void when comin honours `boot` or `test` on darwin.
- No host closure depends on the commit hash (Context). Void when two commits with one tree evaluate a converging host to different toplevels.
- Darwin configurations are built as required checks before a commit lands. Observed 2026-11-25 (survey §4); this supersedes the delegated deployer's darwin-best-effort assumption. Void when the darwin checks become optional again, at which point darwin convergence with `max-jobs = 0` stalls.
- Laptops are often unreachable (the delegated deployer's assumption, reused).

## Risks / Trade-offs

- [Risk] The deploy signing key leaks from magnetite, and the holder can make any tree a vetted commit → Mitigation: the GitHub ruleset still admits pushes to `deploy` only from the App, so a forged head also needs the App key; the `Main:` trailer must name a commit on `main` (gate check); rotation is one effect secret and one committed public half.
- [Risk] A collaborator merges harmful code; it is vetted and converges everywhere → Mitigation: waves with soak and halt (D8); rollback on a failed health check (D9); out of the trust boundary otherwise.
- [Risk] A bad switch breaks comin itself or the host's network → Mitigation: the watcher rolls back unless confirmed (D9), as in the push loop.
- [Risk] Host evaluation memory: 2.4 GiB per toplevel on 8 GiB Macs with a desktop, and on cinnabar beside ntfy, DNS and caddy → Mitigation: the lock-wrapped evaluator on NixOS (D13); the darwin pilot observes memory before activation is enabled (Migration step 3); magnetite excluded (D13).
- [Risk] comin's darwin path is unused by anyone known, and two darwin regressions are open upstream (nlewo/comin#231, #238) → Mitigation: darwin is a pilot after the NixOS hosts, observe-only first. F72's console-session limit applies as in the push loop, and the gate's idle rule makes it likelier that users are logged in but not active.
- [Risk] comin retries a failed build forever, for example on a missing path → Mitigation: the refusal is posted after an hour and `ConvergenceBehind` fires; the next `deploy` head supersedes it.
- [Trade-off] The host evaluates, which costs memory and time and depends on its evaluation reproducing nixbot's → accepted until Q1's agent exists; `max-jobs = 0` turns any mismatch into a stop, not a build.
- [Trade-off] Convergence lags `main` by nixbot's build plus the poll plus the waves → accepted; the push loop is for speed.
- [Trade-off] A host deployed by hand from a workstation has no attributed commit and so converges only to the current head → accepted (D7).

## Migration Plan

1. Land the regulators red: D10's obligation, D5's gate check and the effect rehearsal. Converging hosts are an empty list, so nothing changes on any host.
2. Generate `DEPLOY_SIGNING_KEY`, commit its public half, create the ruleset, and land `advance-deploy`. `deploy` starts moving on every `main` push. No host follows it yet.
3. Observe-only: enable comin on pyrite, then cinnabar, then rosegold with the gate disabled, so the confirmer never accepts. This proves fetch, signature, evaluation memory and substitution with `max-jobs = 0` without any activation. Each enablement is a push deploy, since the hosts read the converging list from their own closure.
4. Enable the gate wave by wave in the recommended order (Q4): pyrite, then cinnabar, then rosegold and argentum.
5. Answer Q9, then either keep magnetite on push or enable it under D13's fallback.

Rollback: removing a host from `flake.lib.fleetConvergence.hosts` and push-deploying it stops convergence there. Deleting the ruleset's App bypass stops `deploy` moving. Each is one revertible commit.

## Open Questions

Each has a recommendation; none blocks Migration steps 1-2.

- Q1. Evaluate on the host (comin), or evaluate nothing (a store-path pointer: niks3 pins, read by an agent we would write; comin#207 is a draft)? Recommendation: comin now, because it is maintained, covers darwin and verifies signatures. Plan to replace its evaluation with a pin reader once comin#207 or a small first-party agent is proven on pyrite, which also unblocks magnetite (D13).
- Q2. Laptop apply mode: on idle, or at next boot? Recommendation: on idle. comin ignores `boot` on darwin, and the Macs rarely reboot. The gate accepts after 30 minutes of inactivity on mains power, outside the primary user's working hours, with `boot` kept for pyrite only if wanted.
- Q3. Health check definition and rollback trigger? Recommendation: the deployer's check plus forge and cache reachability and a running collector. Roll back on any failure, not only on lost contact, because no requester reads the outcome. Mark the commit rejected on that host and halt the waves.
- Q4. Wave order and pilot? Recommendation: pyrite first (the operator's own NixOS laptop, no shared service), then cinnabar (alerting and ntfy, so after one proven host), then rosegold and argentum as the darwin pilot. Soak 2 h per wave, with an unreachable host's wait capped at 24 h.
- Q5. How does the hold reach the host: a line in its deploy record, or a ref on the forge (`hold/<host>`)? Recommendation: the deploy record. It works offline, survives reboot, the deployer already writes there as root, and it already reaches the telemetry store.
- Q6. darwin: pilot now, or after Q1's agent? Recommendation: pilot now, observe-only first, rosegold before argentum. Proceed past observe-only only if evaluation stays under 3 GiB and no F72-class failure appears in two weeks.
- Q7. `system.configurationRevision` and the deploy record for reporting? Recommendation: keep `configurationRevision` null (D10). It would make every commit change every closure and break D2's tree identity. Report the commit through convergence and hold lines in the deploy record instead.
- Q8. What alerts on a host stuck behind `deploy`? Recommendation: `ConvergenceBehind` at warning after 2 h for a reporting, unheld server, and after 24 h of reporting time for a laptop. Held hosts and needs-push waits go in a daily low-priority list, not alerts.
- Q9. magnetite: comin within its memory limits, comin through the evaluation lock, or push until the store-path pin? Recommendation: push until the pin (D13); the lock-and-slice fallback only after a measured peak.
