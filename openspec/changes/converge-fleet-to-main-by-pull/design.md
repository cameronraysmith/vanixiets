## Context

Today a host changes configuration only when it is pushed to: by the operator from stibnite (`clan machines update`, `just activate`), or, once `delegate-fleet-deploys` lands, by a session through the deployer on cinnabar.
Both are open loops: each deploy is one event, and nothing afterwards compares a host with `main` or brings it there.
A merge that nobody deploys leaves the fleet behind `main`, and a laptop asleep when someone deploys is missed.

What is in place, read on 2026-11-28 (survey: `logs/pull-deploy-survey-20261128-200227.md`, ignored by git) and on 2026-11-29 (`logs/cam150-revision-research-20261129-003828.md`, ignored by git):
- gitea-mq lands on `main` only what nixbot built. `nixbot.toml` sets `attribute = "checks"`, so every `nixos-<host>` and `darwin-<host>` machine check is built. The machine checks are the hosts' toplevels with the fleet obligations folded in (`modules/checks/machines.nix:144-158`). The aarch64-darwin checks have been required since 2026-11-25.
- nixbot pushes every build to niks3, and hosts substitute from `cache.scientistexperience.net`.
- nixbot runs a `main` push's onPush effects only after all of that build's builds succeeded (Mic92/nixbot `b0472661`, `docs/EFFECTS.md:50-67`, `nixbot/nixbot/after_build.py:36`).
- The effects are data in `modules/effects/vanixiets/effects.nix`, interpreted by `registry.nix`. Their secrets are `flake.lib.vanixietsEffectSecrets` (`secrets.nix`), held on magnetite and scoped per repository, not per effect. The App `vanixiets-flake-updater` already pushes to this repository from effects (`pull-request-notes`).
- No host configuration reads `self.rev`, `self.shortRev` or `self.lastModified`, and `system.configurationRevision` is unset (`rg` over `modules/` and `lib/`). So a host's closure depends on the commit's tree, not on its hash.
- `/var/log/deploy-record.jsonl` records every activation on every machine as `{"host","closure","previous_closure","ts"}` (`modules/system/deploy-record.nix`). The otel agent ships it into `devloop.deploy_record`, whose columns are exactly `host`, `closure`, `previous_closure` and `ts` (`modules/clan/services/otel-collector/schema.nix`, `deploy_record`); the store's pipeline keeps only those, so a line with other keys loses them.
- `devloop.ci_attribute` copies nixbot's `build_attributes` with `attr`, `outputs_out`, `commit_sha`, `branch` and `pr_number` (`modules/nixos/devloop-collection.nix`, `sources.ci_attribute`). Each machine check is its host's toplevel itself (`withFleetObligations` returns `toplevel`), so `outputs_out` of `checks.<system>.nixos-<host>` or `darwin-<host>` on a `main` push is that commit's system for the host. On 2026-11-29 every deploy target's running system, the newest `deploy_record.closure`, matched such a row.
- The fleet collector scrapes loopback exporters per host, each only where its service runs (`modules/clan/services/otel-collector/agent.nix`, `scrape_configs`; darwin in `modules/lib/otel-collector-darwin.nix`). fleet-alert rules may be SQL over `devloop` (`modules/nixos/fleet-alert/rules.nix`). Perses dashboards are JSON resources in `modules/nixos/perses/resources/`; the Dev loop dashboard holds the only deploy panel.
- `delegate-fleet-deploys` supplies:
  - the deploy targets `flake.lib.fleetDeployer.targets` (argentum, cinnabar, magnetite, pyrite, rosegold);
  - `fleet-deploy-watch`, which rolls a host back unless confirmed;
  - a health check, the topic `fleet-deploy`, and `fleet-deploy-request`, which records `commit` per request in `requests.jsonl` on cinnabar. That file does not reach the telemetry store, and the host's deploy record carries no commit.

Evaluation on the hosts:
- Every host's `nix.package` is `flake.lib.fleetNix`, stock Nix 2.35 (`modules/system/nix-package.nix`).
- nixbot evaluates with lock-wrapped iets (`modules/nixos/nixbot.nix`), so the drvPaths nixbot built come from iets. `just nix eval-identity` fails unless stock Nix and iets agree on every machine check and every host system's drvPath and `.drv` closure, and an `iets` bump merges only after it passes (`modules/README.md` §Evaluators).
- iets as `nix` (`flake.lib.nixClassic`) is a home package for the primary user of a host with `nixClassic` set (stibnite only), and the wrapper execs stock Nix for root (`modules/lib/nix-classic.nix`).
- iets' `nix eval` and `nix derivation show` do not register the derivations they evaluate (numtide/iets `cdc7dca` `docs/reference/classic.md`, "Known divergences").
- The host evaluation lock (`/etc/nix/eval.lock`, `modules/lib/nix-eval-lock.sh`) wraps only `nix-eval-jobs`; no lock-wrapped `nix` exists.
- The NixOS system derivation sets `allowSubstitutes = false` (nixpkgs `bd5b7d01` `nixos/modules/system/activation/top-level.nix:62`), and Nix substitutes such a derivation only under `always-allow-substitutes = true` (NixOS/nix `src/libstore/derivation/options.cc`). The nix-darwin system derivation sets only `preferLocalBuild`. magnetite already sets `always-allow-substitutes = true`.
- The Nix daemon applies a client's `max-jobs` for every client (NixOS/nix `src/libstore/daemon.cc`, `ClientSettings::apply`), and root with `store = auto` uses the local store in-process, so a `max-jobs = 0` in comin's environment binds either way.

magnetite, from `modules/README.md` §Evaluators and the evaluators section of `AGENTS.md`: OOM-killed on 2026-09-27 and 2026-10-01 by two overlapping evaluations, reset on 2026-11-27 by a many-attribute evaluation run beside nixbot's. A many-attribute evaluation needs 14-18 GiB of its 30 GiB; nixbot's peaks at 68-72 % of its 20 GiB `MemoryHigh` (77.6 % cold); `user.slice` is throttled at 10.1 GiB. nixbot exports `nixbot_queue_depth`, the builds pending or running, on its loopback metrics endpoint (Mic92/nixbot `nixbot/web/metrics.py`).

comin at `21ad96a` (nlewo/comin), the host agent this change adopts:
- It polls git remotes, follows a `main` branch per remote, and evaluates and builds `git+file://<checkout>?rev=<commit>` on the host. That is the same flake reference form nixbot builds (`internal/executor/nix_flake.go:61`). It runs `nix` by name from its unit's `PATH` (`internal/executor/utils.go:72-87`), three times per new commit: `nix derivation show` of the toplevel, `nix eval …services.comin.machineId --json`, and, unless the output path exists, `nix build <drvPath>^* --no-link` (`utils.go:22-47,161-191`, `internal/builder/builder.go:339`).
- It refuses a `main` that moved to a commit not descending from the last deployed one (`docs/design.md`).
- It verifies an SSH or GPG signature on the selected commit only (`internal/repository/repository.go:220-232`).
- Its deployment operation is `switch`, `test` or `boot` on NixOS. On nix-darwin the operation is ignored: it always runs `activate-user` and `activate` (`internal/executor/utils.go:268-295,332-347`).
- `deployConfirmer.mode = "manual"` holds a built generation until `comin confirmation accept`.
- `postBuildCommand` and `postDeploymentCommand` receive `COMIN_GIT_SHA`, `COMIN_GIT_MSG` (the whole message, trailers included), `COMIN_GENERATION` (comin's own UUID, not the system profile's number) and `COMIN_STATUS` (`internal/utils/postcmd.go`).
- It has no health check and no rollback (nlewo/comin#59). By default (`buildAttemptsLimit = 0`) it retries a failed build every `buildRetryTimer` forever.
- Its exporter listens on all interfaces at port 4243 unless `exporter.listen_address` is set, and exports `comin_deployment_info{commit_id,status}`, `comin_last_fetch_failed`, `comin_last_eval_failed`, `comin_last_build_failed`, `comin_last_deployment_failed`, `comin_fetch_count` and `comin_is_suspended` (`internal/prometheus/prometheus.go`).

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
- A host agent that evaluates nothing. D14 records it as the later replacement for host evaluation, not built here.
- stibnite (the operator's workstation) and blackphos (not enrolled).
- Moving the signer to cinnabar or its CAM-112 successor.
- Changing comin upstream, clan-core, nixbot or gitea-mq.

## Decisions

### D1: Two loops on the same hosts, as two changes with one contract
- **Choice**: `delegate-fleet-deploys` stays the fast loop: push, on demand, with an answer in the request. This change is the slow loop: pull, after every merge, by the host itself. They share four things, and each is owned once:
  - the set of hosts, `flake.lib.fleetDeployer.targets`, read here, magnetite included (D13);
  - the development hold, written and released by the deployer and read here (D6); the deployer's side of it is built in this change, because `delegate-fleet-deploys` carries no task for it;
  - `fleet-deploy-watch`, armed and confirmed here as there (D9);
  - the deploy record, which gains the generation number and the hold, release, convergence, rejection and waiting lines (D6, D12).
- **Rationale**: the push loop answers a requester within minutes and needs a deployer that can reach root. The pull loop must keep going while nobody watches, needs no inbound credential, and must reach laptops that were asleep when the merge happened (A157). One mechanism serves neither well. The closed-loop argument (`GitOps vs. Push Deployments`) is about the second loop.
- **Alternatives considered**: deploy-on-merge from a nixbot effect over SSH (`runNixOS`/`runNixDarwin`; delegate's O7). It is still open loop, misses sleeping laptops, and gives magnetite root on every host. Extending the deployer with a scheduler instead of pulling: same reach problem.

### D2: The pointer is a `deploy` branch, moved only by a nixbot effect after `main` built every host
- **Choice**: an onPush effect `advance-deploy` in `modules/effects/vanixiets/effects.nix`, running on pushes to `main` only, under lock `advance-deploy`. In nixbot's checkout of the pushed commit it:
  1. fetches `deploy` and refuses unless the pushed commit descends from the `main` commit the current `deploy` head names (its second parent), so a restarted old build cannot move it back;
  2. creates a commit whose tree is the pushed commit's tree and whose parents are the current `deploy` head and the pushed commit, with the trailer `Main: <sha>` and, when needed, `Needs-Push: <host>…` (D11);
  3. signs it with the deploy signing key (D3) and pushes it as `deploy` without force, with an installation token of the App, narrowed to contents write.

  On its first run there is no `deploy` branch (it does not exist on 2026-11-29). The effect then creates the first head: a signed commit with the pushed commit's tree, the pushed commit as its only parent and the trailer `Main: <sha>`, pushed without force as a new branch. Every later run follows steps 1-3.

  A GitHub ruleset on `deploy` and `deploy-wave-*` admits pushes from that App only, and forbids force pushes and deletion; `advance-waves` (D8) moves the wave refs with the same App.
  The effect's rehearsal (`checks.advance-deploy-rehearsal`) runs the program against a local bare repository: the first run creating `deploy`, a forward move, a refused backward move, a refused unsigned push, and the trailer on a fixture that changes a listed push-only path.
- **The fact it establishes** (`preferences-nix-ci-cd-integration` §Effect execution strategies): every host's configuration at this commit was built by the required checks and is in the binary cache. No evaluation, build or existing check records that where a host can read it. It cannot be a derivation input, because it is the outcome of that very build.
- **Rationale**: this is the established pattern (snowfield with a nixbot effect; kleinbem, queze1 and xinyangli with other CI). Hosts poll a branch, so no credential or network path from CI into the fleet is needed.
- Parent order and tree identity keep `deploy` a forward-only history that comin accepts (it refuses a non-descending `main`). Because closures depend on the tree only (Context), a host evaluating the `deploy` commit gets exactly the closures nixbot built for `main`. D10's obligation keeps it that way.
- **Boundary**: vendored-versus-first-party. When effects run, and with which secrets, is nixbot's; the program, its refusal rules and its rehearsal are ours.
- **Alternatives considered**:
  - fast-forwarding `deploy` to `main`'s own commit: it cannot carry our signature, and `main`'s commits are signed by whoever authored them, or not at all;
  - a signed tag: comin verifies commits, not tags;
  - a niks3 pin per host: needs a non-evaluating agent (D14);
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
  - `branches.testing.name = ""`, which turns comin's testing branch off: comin deploys a signed testing head ahead of the main branch, and the ruleset of D3 protects only `deploy` and `deploy-wave-*`, so any other name would let anyone with push access skip a wave's soak;
  - the gRPC socket root's alone (`grpc.unix_socket_mode = "0700"`, `grpc.unix_socket_group = ""`), since comin's default lets the `users` group confirm, suspend or submit a deployment around the gate;
  - `sshAllowedSignersPath` from D3;
  - `deployConfirmer.mode = "manual"` (D5);
  - `postBuildCommand` and `postDeploymentCommand` (D9, D12);
  - `exporter.listen_address = "127.0.0.1"` and the default port 4243, set explicitly because comin's default listens on every interface.

  comin's builds run with `NIX_CONFIG` containing `max-jobs = 0` and `builders =` in comin's own environment: the systemd unit on NixOS, the launchd daemon's `EnvironmentVariables` on darwin. On NixOS it also contains `always-allow-substitutes = true`. A missing path then fails the build instead of compiling it.
- **Rationale**: kleinbem's `requireCache` shows the setting. Setting it host-wide would stop pyrite's VM tests and any other local builds, so it is scoped to comin's process.
- The NixOS system derivation forbids substitution (`allowSubstitutes = false`, Context). Without `always-allow-substitutes`, `nix build <toplevel.drv>^*` would try to build the toplevel and its trivial-builder inputs, and with `max-jobs = 0` fail although the binary cache holds the output. The nix-darwin system derivation is substitutable, so darwin needs no override; magnetite already sets the option host-wide.
- `max-jobs = 0` binds: the daemon applies a client's `max-jobs` for every client, and root with `store = auto` builds in-process (Context, `daemon.cc`). No fallback through comin's build confirmer is needed.
- **What the runtime test covers**: `vmTests.x86_64-linux.fleet-convergence` substitutes each system from a signed cache on a guest that holds no build closure and has `max-jobs = 0`, but the guest sees the host's store through its 9p mount, and comin decides "already built" by `os.Stat` (`internal/executor/utils.go`, `isStorePathExist`), so there the substitution happens in the deploy's `nix-env --profile … --set` rather than in comin's `nix build <drv>^*`; comin's own build call is covered on the first enrolled host, not in the test, which asserts the "already built" reason so that a change to comin's check shows.
- **Boundary**: vendored-versus-first-party. Fetch, commit selection, signature check, evaluation and activation are comin's; the settings, the gate and the hooks are ours.
- **Alternatives considered**: a niks3-pin agent that never evaluates (D14); dm-pull-deploy (NixOS only, a shared key that is root everywhere, author disabled it; survey §2); `system.autoUpgrade` (NixOS only, no signature, no forward rule).

### D5: A first-party gate decides when comin may deploy
- **Choice**: `fleet-converge-gate`, run by comin's `postBuildCommand` and by a 5-minute timer (systemd) or `StartInterval` job (launchd). It accepts the pending generation (`comin confirmation accept`) only when all of these hold:
  - no active hold (D6);
  - the generation's `Main:` commit descends from the last commit the host's deploy record attributes to it (D7);
  - the host's wave is open (D8);
  - for a laptop, at least 1800 s of console inactivity on mains power;
  - the `deploy` commit's `Needs-Push:` trailer does not name the host (D11);
  - the commit is not marked rejected on this host (D9);
  - on magnetite, nixbot reports no build pending or running (`nixbot_queue_depth` is 0 on its loopback metrics endpoint, D13).

  A refused gate leaves the generation pending and appends no record line, so comin's state shows why it waits; a refusal that lasts over an hour is posted (D12). The one exception is a refusal for a `Needs-Push:` trailer naming the host: the gate appends one waiting line `{"host","kind":"waiting","waiting":"needs-push","commit":"<Main sha>","ts"}` per commit, so the wait is visible centrally and `ConvergenceBehind` can leave the host out (D11, D12).
  The decision is a pure function over the deploy record lines, the commit trailers and the host's facts. `checks.x86_64-linux.fleet-converge-gate` runs it over fixtures with mutants.
  - How comin runs the gate. comin runs its post-build command while it holds its builder's lock, and submits the built generation to the deploy confirmer only after the command returns (nlewo/comin `21ad96a`): `internal/builder/builder.go:326-346` holds `b.mu` across `runPostBuildCommandIfSet` when the output already exists, and `builder.go:468-484` holds it across that call after a build, sending `BuildDone` before unlocking; `internal/manager/manager.go:212-223` calls `DeployConfirmer.Submit` only on `BuildDone`, and not for a generation whose out path comin deployed last. `comin status` takes the same lock (`Builder.State`, `builder.go:109-111`), so a gate that read comin's state from inside the post-build command would wait on comin forever, and comin on it, and would find nothing submitted. So with `COMIN_PHASE=build` the gate judges nothing: after a build whose `COMIN_STATUS` is not `failed` (a failed build submits nothing) it writes the generation's id (and on darwin the memory pressure and swap-outs, D15) to `/run/fleet-converge/after-build.json`, starts its own unit (`systemctl start --no-block fleet-converge-gate.service`) or job (`launchctl kickstart system/org.nixos.fleet-converge-gate`) and exits 0 at once. That run takes the note, reads `comin status --json` every 0.5 s until `deploy_confirmer.submitted` names the generation or comin shows it as the generation it deployed last, for at most 30 s (`submitWait`), and then judges whatever is pending, as the timer's run would; a wait that runs out is logged. A start that systemd merges into a run already under way leaves its note, which that run takes before it ends. The post-deployment command runs outside the deployer's lock (`internal/deployer/deployer.go:257-263`), so `fleet-converge-health` reads `comin status` directly.
  - Every `comin status` call has a timeout, so a comin that holds its lock cannot hang a caller: the gate's (5 s per call, and no longer than the wait it is in has left), `fleet-converge-health`'s (10 s; no answer rejects the generation with that reason), and the deployer's comin wait (its SSH call's `probeTimeout` + 30 s, an unanswered status counting as busy).
- **Rationale**: comin's confirmer is the only hook between build and activation on both platforms, so every rule this change adds rests on it.
- **Settles Q2 (laptop apply mode)**: a laptop applies on idle, not at next boot. comin ignores `boot` on nix-darwin (Context), and the Macs rarely reboot, so a boot-time apply would leave them behind for weeks. Thirty minutes of inactivity on mains power falls outside the primary user's working hours in practice. pyrite applies on idle like the Macs; `boot` stays available to it as a later choice, not enabled here.
- **Boundary**: vendored-versus-first-party. comin keeps the generation pending; we decide when it proceeds.
- **Alternatives considered**: per-rule forks of comin (an upstream dependency we would carry); a host-wide `system.switch.inhibitors` (NixOS only, and it turns a switch into a boot rather than holding it).

### D6: The development hold is a line in the host's deploy record
- **Choice**:
  - When `fleet-deploy-request` deploys a host, it first appends `{"host","hold":"<request id>","by":"<requester>","session":"<session id>","commit":"<sha>","until":"<UTC>","ts"}` to the target's deploy record through the record's append helper (D12), then waits until the host's comin is idle (`comin status` run as root over its existing connection to the target reports no evaluation, build or deployment in progress; a host without comin counts as idle), then activates.
  - A hold lasts 24 h by default. A requester may ask for up to 72 h with `deploy <machine> [<commit>] --hold <hours>`; a longer request is refused.
  - `release <machine> [--session <id>]` is a second verb of the forced command. It appends `{"host","release":"<request id>","by","ts"}` naming the newest active hold. It is allowed to the session whose request set that hold (same requester and same `--session`) and to the person steering through their own requester key, which no agent session can read (the requester keys the sessions use are owned by their omnigent accounts); anyone else is refused.
  - Hand deploys hold too: `just host update-ask` (`pkgs/by-name/clan-update-ask`) appends a 24 h hold with `by` set to the person running it before it activates, so a deploy from a workstation is not reverted by the next convergence.
  - A hold is active while its `until` lies ahead and no later release names it. The gate reads the newest hold.
  - A merged commit is not a release. A hold ends only by a release or by its expiry. A merge says the change is on `main`, not that the developer has finished on that host: a session may still be iterating there, or may have deployed an older commit on purpose to compare or bisect, and releasing on merge would switch the host under it.
  - A held host is reported once a day on `fleet-converge` at low priority, with requester, commit and expiry.
  - The person steering's requester keys are steering keys, the person's `flake.users.<account>.meta.steeringKeys`: a list of `sk-ssh-ed25519@openssh.com` public key lines, one per security key the person carries, empty until set; losing one security key leaves the others. The person generates each private half on a security key with user verification (`ssh-keygen -t ed25519-sk -O verify-required`), and the deployer's line for each carries `verify-required`, so each use needs the key's PIN and touch. It is not a clan vars generator: a generator keeps the private half in sops, which an agent running as the person's account with the person's age key can decrypt. `flake.lib.fleetDeployer.problems`, asserted by the machine checks, fails a steering key that is also a deploy-request key, another steering key (another person's or the person's own), or one of the people's login, signing or retired signing keys. Its forced-command line runs `fleet-deploy-request --steering <requester>`, with the same `restrict` and `from=` as the session keys and covered by the same obligation. It releases any active hold on a host the requester reaches and deploys nothing; deploys come from session keys. A release by a steering key carries `"steering": true`.
  - The deployer appends the hold after it takes the host's lock and resolves the closure, and the hold carries that `closure`. It then reads `comin status --json` and waits while `builder.is_evaluating`, `builder.is_building`, `deployer.is_deploying` or a `running` deployment is reported, or the status is unreadable; a host without comin, or whose comin daemon does not answer, is idle. It waits at most `cominWait` (3600 s). A hold line carries `session` only when the request named one.
  - A request that activates nothing (comin still busy after `cominWait`, no slot, the running system unreadable, the watcher not armed, the deploy command failing while the target does not run the hold's closure) appends a release of its own hold before it ends, and its message says the hold was released. A request that dies while it waits (the deployer killed, cinnabar rebooted) cannot, so the gate counts a hold's `commit` as attributed to the host only when an activation line after the hold names the hold's `closure`; two requests resolving one closure share the commit, so either's activation serves. Until it expires such a hold still blocks the gate, but its commit never becomes the base of the forward rule (D7).
  - The gate holds an exclusive lock on the deploy record's lock file (`/var/log/deploy-record.jsonl.lock`) from its read of the record through `comin confirmation accept`, and `deploy-record-append` takes the same lock, so a hold cannot land between the gate's judgement and comin's acceptance; a hold appended meanwhile waits, and the deployer's comin wait then sees the deployment. A release takes the host's deploy lock too, so it cannot end the hold of a deploy that is still waiting for comin or activating; while that lock is held it ends busy.
  - Under that lock the gate also waits for comin to take the accepted generation: after `comin confirmation accept` it reads `comin status --json` every 0.5 s, for at most 30 s, until `deployer.deployment.generation.uuid` or `deployer.generation_to_deploy.uuid` names it, and on a timeout logs that and lets the lock go. So the acceptance and the start of comin's deployment happen under the lock, and comin's activation, whose line goes through `deploy-record-append`, happens outside it; the gate never waits for the deployment to finish while holding the lock, or that activation would wait on the gate. Every comin call made under the lock has a timeout (5 s, and no longer than the start wait has left), so a comin that hangs cannot keep the lock: a status read that times out before the acceptance means the gate does not accept in that run, and one during the start wait counts as not started. The deployer's comin wait counts `generation_to_deploy` as busy, which covers a deployment comin has taken but not started and a suspended comin deployer. A deploy command that fails after switch-to-configuration activated (clan can exit non-zero afterwards) leaves the target running the hold's closure; the deployer then keeps the hold and ends failed (6) saying the hold stays and health was not checked, so the status does not read as a healthy switch, and it releases the hold only when the target runs something else. The alternative, a record line written when comin accepts that the deployer reads, was not taken: a comin deployment that fails before activating writes no further line, so such a line could not tell a deployer whether the deployment still runs.

  This change builds the deployer's side (hold, release, comin-idle wait) in `pkgs/by-name/fleet-deploy-request/`, reads the line in the gate, owns the format's judge (D5's check) and owns the report.
- **Rationale**: the record is on the host, so the hold works with the forge unreachable and survives a reboot. The deployer already writes there as root through its target key, and the record ships to the telemetry store, whose table keeps the hold fields once D12 extends it, so held hosts are visible centrally.
- **Settles Q5 (how the hold reaches the host)**: the deploy record, not a ref on the forge (`hold/<host>`). A forge ref would need the forge reachable to set and to read, a credential to push it, and a cleanup when it expires; the deploy record has none of these.
- **Boundary**: source-versus-delivered. Activation keeps writing its own lines (`deploy-record.nix`); the hold and release lines are appended at run time by the deployer and by `clan-update-ask`.

### D7: Only forward, judged by the commit the host last ran
- **Choice**: the gate refuses a generation whose `Main:` commit does not descend from the newest commit attributed to this host. That commit comes from the convergence line comin's post-deployment hook writes (D12), or from the `commit` of a hold whose `closure` a later activation line names (the deployer's, or the hand deploy's, which names the commit `clan-update-ask` deployed). When the host has neither (first run, or a deploy outside both), the gate accepts only the current `deploy` head and records it.
- **Rationale**: comin's own forward rule covers its own history only. A push deploy can put a host ahead of `deploy`, and a later convergence to an older `deploy` head would undo a developer's newer `main` (the brief's "never switch to an older revision").
- **Alternatives considered**: embedding the commit in the closure through `system.configurationRevision`. That would make every commit change every host's closure, and make the signed `deploy` commit's closure differ from what nixbot built for `main`, so `max-jobs = 0` would refuse every convergence (settled in D12).

### D8: Waves, ordered in data, advanced centrally
- **Choice**:
  - `flake.lib.fleetConvergence.waves` is an ordered list of host lists. Wave 1 follows `deploy`; wave *k* follows `deploy-wave-<k>`.
  - A scheduled effect `advance-waves` (every 15 minutes) fast-forwards `deploy-wave-<k>` to the `deploy` commit that every wave *k*-1 host has converged to and reported healthy for the soak period of 2 h. It reads the convergence lines in the telemetry store.
  - The wave refs point at existing signed `deploy` commits, so nothing new is signed.
  - An unreachable host in a wave delays the next wave for at most 24 h. It is reported, not waited for: a sleeping laptop must not stop the servers.
  - A host in `flake.lib.fleetConvergence.observeOnly` (gate disabled, D15) is not waited for and raises no `ConvergenceBehind`: it never converges by design, so counting it would stall its wave's successors and alert on purpose.
  - The waves are, in order: pyrite and argentum; cinnabar; rosegold; magnetite.
- **Settles Q4 (wave order and pilot)**: the first wave holds one NixOS and one nix-darwin host, pyrite (the operator's own NixOS laptop, no shared service) and argentum (the first nix-darwin host, D15), so both platforms' paths are proven before any shared service converges. cinnabar follows alone, because it carries alerting and ntfy and so converges only after one host of each platform proved the loop. rosegold follows as the second nix-darwin host. magnetite is last and alone (D13), so a commit reaches the host that signs `deploy` and builds every host only after every other host took it and stayed healthy. Each wave soaks 2 h, and an unreachable host holds the next wave for at most 24 h.
- **Rationale**: hosts stay simple and never read each other's state; the halt on a failed health check is one central rule.
- **Boundary**: vendored-versus-first-party. comin follows a branch; the order, soak and halt are ours.
- **Alternatives considered**: one branch with per-host delays in the gate (no halt when an earlier host fails); comin testing branches per host (they run `test`, not a lasting switch); pyrite alone first with both Macs together in the third wave (darwin, the platform no known comin user runs, would be proven last and on two people's laptops at once).

### D9: Health check, rollback and the rejected commit
- **Choice**:
  - Before accepting, the gate arms `fleet-deploy-watch <id> 7200 300 <rejected line>`, as the deployer does (systemd transient unit; launchd system-domain job on darwin), with the id taken from comin's generation and the line `{"host","rejected":"<deploy sha>","commit":"<Main sha>"}` the watcher appends if it returns the host. The deployer arms it without a line and gets none.
  - comin's `postDeploymentCommand` then runs `fleet-converge-health` after a 60 s settle. It checks the same things as the deployer's health check:
    - `/run/current-system` resolves to the deployed generation, and the newest activation line of the deploy record names it (a hold line carries the closure a deploy is about to activate, and one may land while comin deploys, since the deployer then waits for comin);
    - no unit failed since the gate armed the watcher (NixOS: the gate records `systemctl --failed` when it arms, so a unit already failed then does not reject every commit), or no stopped `org.nixos.*` job whose last exit was not 0 and differs from the one the gate recorded for it when it armed (darwin: the gate records the stopped `org.nixos.*` jobs and their last exit statuses in the same file, so a one-shot job already failed then does not reject every commit; a running kept-alive job keeps a non-zero last exit after its relaunch, so a running job never counts);
    - the host can reach the forge and the binary cache, each probe retried through the settle period, so a transient miss does not fail it;
    - its collector is running.
  - On a pass it confirms the watcher locally (`fleet-deploy-watch --confirm <id>`) and appends the convergence line.
  - On a failure it rejects the generation to the watcher (`fleet-deploy-watch --reject <id> <reason>`), and the watcher rolls back at once, in its own unit or job and not inside comin, whose switch could restart comin mid-rollback: it appends `{"host","kind":"rejected","rejected":"<deploy sha>","commit":"<Main sha>","reason","ts"}`, which the gate honours and which is posted at high priority, halting the waves (D8), then returns to the previous generation by profile plus activation, which writes a deploy record line.
  - Losing connectivity, or a health check that never ends, so that nothing confirms, is the watcher's case: when its window ends it rolls back the same way and appends the same line, with the reason that nothing confirmed it.
  - The local verdicts are root's, and the watcher takes them only for the id it watches. Each is linked whole into `<dir>/<id>.verdict`, which fails when one is there, so the first of a confirmation (the health check's, or the deployer's `<id>.confirmed`, which the watcher claims the same way), a rejection and the window's end wins and the others are refused; the rejected line is written once. A watcher that ends any other way, stopped by systemd or launchd or disarmed included, closes the verdict first, so a verdict that arrives later is refused.
- **Rationale**: comin has neither health checking nor rollback (Context). Unlike the push loop, no requester reads an unhealthy outcome, so a failed check rolls back rather than keeping the host.
- **Settles Q3 (health check and rollback trigger)**: the check is the deployer's plus forge and cache reachability and a running collector, as listed above, and any failure rolls back, not only lost contact. The commit is marked rejected on that host and the waves halt.
- **Boundary**: vendored-versus-first-party. The watcher and the health check are ours, shared with `delegate-fleet-deploys`.

### D10: The closure stays independent of the commit hash
- **Choice**: a fleet obligation `fleetConvergence` is judged on the machine check of every host in `flake.lib.fleetConvergence.enrolled`, a list that starts empty, and requires:
  - `system.configurationRevision == null`, on NixOS and on darwin;
  - comin enabled with exactly D4's remote, branch, signer, confirmer and loopback exporter;
  - comin's environment carrying `max-jobs = 0` and an empty `builders`, and on NixOS `always-allow-substitutes = true`;
  - on NixOS, the lock-wrapped `nix` first on comin's unit `path` and a `MemoryMax` on comin's unit (D13);
  - the gate and health units present;
  - the host in exactly one wave, and magnetite alone in the last.

  A host joins `enrolled` when its pilot wave starts, in the same commit that enables comin on it, so every machine check stays green on `main` before and after. `hosts` and `waves` are the whole plan; `enrolled` is how far it has gone. The wave list's own rules (every host in one wave, magnetite alone and last) are judged from the start.

  `checks.x86_64-linux.fleet-convergence-obligations` runs the judge over fixtures with mutants.
- **Rationale**: D2 depends on the tree alone deciding the closure. `configurationRevision` from `self.rev` is the one known way to break that, and it is checkable. Other reads of the revision are caught at runtime as a missing path (D4) and alerted (D12).

### D11: A commit that needs a push waits for one
- **Choice**: the paths that only a push deploy uploads are a fixed list per host, `flake.lib.fleetConvergence.pushOnlyPaths`, kept as plain data in `modules/lib/fleet-convergence-push-paths.json`: each host's activation-phase and partitioning-phase vars under `vars/per-machine/<host>/` and its machine key under `sops/machines/<host>/`. The `fleetConvergence` obligation fails a host's machine check when that list differs from what its `clan.core.vars.generators` declare, so nixbot's checks keep the list true. `advance-deploy` reads the file from the checkout and runs `git diff --name-only <previous Main:> <pushed>` over those paths; it writes `Needs-Push: <host>` for each host with a changed path. It evaluates no host.
  The gate refuses such a commit on that host until a deploy record line written after the commit's time shows a push deploy (clan uploads those files at every update; A156). The daily report lists hosts waiting for a push.
- **Rationale**: a pull deploy uploads nothing. Today those files are the initrd SSH host key and pyrite's ZFS key (survey §4, "Secrets"). Every other secret travels encrypted in the closure and is decrypted on the host with the key it already holds (A155). Evaluating each converging host at two commits inside an effect on magnetite, outside the evaluation lock, would cost about ten host-sized evaluations per `main` push; a `git diff` over a list the machine checks keep true costs nothing.
- **Boundary**: vendored-versus-first-party. Which phases clan uploads is clan's, read from `clan.core.vars.generators` by the obligation; the list and the diff are ours.

### D12: Reporting and the stuck-host alert
- **Choice**:
  - The deploy record carries everything central reporting needs, on the host and in the telemetry store:
    - the activation line gains `generation`, the number of the system profile link (`/nix/var/nix/profiles/system-<N>-link`) that `/nix/var/nix/profiles/system` names, read by the record script at activation and written only when that link resolves to the activated system (a `test` activation, or one whose profile was not set, writes none). comin sets its own profile, `/nix/var/nix/profiles/system-profiles/comin`, on NixOS and darwin alike (comin `21ad96a` `internal/profile/profile.go:15-17,91`), so an activation by comin writes none;
    - convergence: `{"host","kind":"converged","converged":"<deploy sha>","commit":"<Main sha>","closure","generation","ts"}`, appended by the post-deployment hook after a passing health check; its `generation` is the N of the `comin-<N>-link` that comin's profile (`flake.lib.fleetConvergence.cominProfile`) names, written only when that link's system is both the deployed closure and `/run/current-system`, so a profile still naming a generation the watcher rolled back from gives none. That rejected generation's link stays a garbage-collector root until comin's next generation replaces it, so a host that rejected a convergence keeps one extra system closure on disk until its next good one;
    - rejection (D9), hold and release (D6) and waiting (D5) lines as given there.
  - `devloop.deploy_record` (`modules/clan/services/otel-collector/schema.nix`) keeps its primary key, `host`, and gains the ordinary columns `kind`, `generation`, `commit`, `hold`, `release`, `by`, `session`, `until`, `converged`, `rejected`, `reason` and `waiting`. GreptimeDB adds nullable columns to an existing table but cannot change its primary key (`modules/lib/greptimedb-log-table.nix`, `ADD COLUMN IF NOT EXISTS`), and rows with one key and one time index collapse into one. So every writer stamps `kind` itself (a line without one, written before the change, is an activation), and every line's `ts` is strictly increasing per host, at millisecond precision:
    - all writers append through one helper on the host, `deploy-record-append` (`flake.lib`, from `modules/system/deploy-record.nix`): the activation snippet, the gate, the health hook, and the deployer and `clan-update-ask` over SSH;
    - the helper takes an exclusive `flock` on `/var/log/deploy-record.jsonl.lock`, reads the last line's `ts`, stamps `date -u +%Y-%m-%dT%H:%M:%S.%3NZ` from the coreutils it carries on both platforms, and when that is not later than the last line's, stamps the last line's plus 1 ms;
    - the store's pipeline parses `ts` with and without milliseconds, so the lines written before the change still ingest.
  - Readers no longer assume the last line is an activation. The deployer's health check (`fleet_deploy_request.py`, which reads `tail -n 1` and expects `closure`) and devloop-reconcile's C7 (`modules/nixos/devloop-collection.nix`, the last line and the store's newest row) read the newest line, and the newest row, that carries a `closure`.
  - The deployer's `requests.jsonl` on cinnabar is not shipped: the hold line carries the requester and the commit a push deploy took, and the activation line that follows carries its closure.
  - Every refusal that persists past an hour, every rejection, every hold and every needs-push wait is posted to the topic `fleet-converge` (ntfy's `alerter:fleet-*:rw` admits it), high priority for rejections.
  - A host's convergence is measured from closures, not from attribution lines. The `main` commit a host runs is the earliest `main` push (`branch = 'main'`, no pull request) whose `devloop.ci_attribute` row for the host's machine check (`checks.x86_64-linux.nixos-<host>` or `checks.aarch64-darwin.darwin-<host>`) has `outputs_out` equal to the host's newest `deploy_record.closure`. The host is current when that closure equals the newest such row's `outputs_out`; `main` pushes behind counts the distinct `main` commits built after the host's closure was last current. No writer on magnetite records the `deploy` head: nixbot's records already hold it.
  - `ConvergenceBehind` is a SQL fleet-alert rule over `devloop.deploy_record` and `devloop.ci_attribute`. It fires for a converging host whose collector reported in the last 10 minutes, with no active hold and no waiting line for a commit at or after its target, whose newest closure equals no machine-check output of a `main` push at or after its target. The target is the newest `main` push older than the host's holding time: 2 h times the host's wave number for a host not tagged `laptop`, 24 h of reporting for a laptop. The holding times are rendered from `flake.lib.fleetConvergence.waves` into the rule.
  - The collector scrapes comin on every converging host as job `comin` at `127.0.0.1:4243` (NixOS `agent.nix`, darwin `otel-collector-darwin.nix`), only where `services.comin.enable` holds, keeping the `comin_*` series.
  - A Perses dashboard `fleet-convergence` (`modules/nixos/perses/resources/dashboard-fleet-convergence.json`) shows per host: the running system (newest `deploy_record.closure`), the `main` commit it matches, its generation, the time since that activation, `main` pushes behind, the hold state (`by`, `commit`, `until`, or released), a needs-push wait, and comin's last results (`comin_last_fetch_failed`, `comin_last_eval_failed`, `comin_last_build_failed`, `comin_last_deployment_failed`, `comin_deployment_info`). Beside the table: hosts behind over time, and rejections. The Dev loop dashboard's Deploys panel links to it.
- **Rationale**: the closed loop needs a sensor. The deploy record is already one, on every host and shipped; with the build outputs nixbot records per commit it answers "which `main` commit does this host run" without the commit in the closure. On 2026-11-29 that join matched every deploy target's running system to `main` builds. comin's metrics add what only the host agent knows: whether its last fetch, evaluation, build or deployment failed.
- **Settles Q7 and Q8.** `system.configurationRevision` stays null (D10): it would make every commit change every closure and break D2's tree identity, and the closure join reports the commit without it. The alert is `ConvergenceBehind` as above, at warning, with held hosts and needs-push waits in the daily low-priority list instead.
- **Boundary**: source-versus-delivered. The table's columns, the pipeline and the rule are declared here and reach the store only when magnetite is deployed; the lines are appended at run time by activation, the gate, the hook and the deployer.

### D13: magnetite converges last, behind the evaluation lock and a memory limit
- **Choice (settles Q9)**: magnetite is a converging host. `flake.lib.fleetConvergence.hosts` is `flake.lib.fleetDeployer.targets`, and magnetite is alone in the last wave (D8). It joins `enrolled` (D10) when the last wave starts.
  - On every NixOS converging host, comin's unit `path` starts with a lock-wrapped `nix`: a new `flake.lib` wrapper built from `modules/lib/nix-eval-lock.sh`, with its name and message prefix made parameters. It takes the host evaluation lock (`/etc/nix/eval.lock`) for `nix derivation show` and `nix eval` only, and execs `nix` directly for everything else, so comin's substitution never holds nixbot's evaluations up. comin runs `nix` from its unit's `path`, which upstream sets to `config.nix.package` (`nix/module.nix:60-61`). Time waiting for the lock counts against comin's `evalTimeout` (1800 s), and the wrapper's lock dies with it when comin cancels.
  - comin's systemd unit has `MemoryMax`, sized from the peaks task 4.3 measures on pyrite and cinnabar (about 2.4 GiB per toplevel, 2026-11-23, stibnite). Its unit is added to magnetite's `schema.memoryBudgetUnits`, so `magnetite-memory-budget` records it.
  - On magnetite the gate refuses while nixbot reports builds pending or running (`nixbot_queue_depth > 0`, D5), because a switch restarts nixbot and kills the builds in flight.
- **Reasoning from the documented figures**:
  - Under the lock, comin's evaluation never coincides with nixbot's or with another locked many-attribute evaluation. The evaluation phase on magnetite then peaks at the larger of nixbot's 14-15.5 GiB and comin's 2.4 GiB, not their sum, plus `user.slice` (soft at 10.1 GiB) and the services. Without the lock the sum came to 26.5-30.5 GiB before the services' own memory, past what the host has.
  - `MemoryMax` bounds comin's cgroup, whose largest process is the `nix` evaluation, so an out-of-bound evaluation is killed alone and retried at the next commit, rather than pushing the host to its limit. The lock wrapper's `oom_score_adj` of 900 makes it the first victim host-wide as well.
  - comin usually waits: `deploy` moves when nixbot finishes `main`'s build, which is when gitea-mq's next batch is evaluated (about 41-69 s with iets on magnetite). The slow loop affords that.
- **Rationale**: no host is left out of the closed loop, magnetite included, which also makes magnetite's drift from `main` visible on the same dashboard and alert as every other host. Being last, magnetite takes a commit only after every other host took it and stayed healthy, which bounds a bad commit's reach to the host that signs `deploy`.
- **Boundary**: vendored-versus-first-party. comin and its unit are upstream's; the lock wrapper, the unit's `path` and `MemoryMax`, and the gate's nixbot rule are ours.
- **Alternatives considered**: magnetite on push until a non-evaluating agent exists (it leaves one host out of the loop, and its drift unmeasured by the alert); comin on magnetite unwrapped (rejected by the arithmetic above); `MemoryHigh` instead of `MemoryMax` (throttles a single-process evaluation instead of ending it).

### D14: comin evaluates with the fleet's stock Nix, not iets
- **Choice (settles Q1)**: comin evaluates with `flake.lib.fleetNix`, the hosts' `nix.package`, as upstream's unit `path` gives it. No converging host routes comin's `nix` through iets, and the obligation of D10 keeps the lock-wrapped stock `nix` first on NixOS.
- **Rationale**: comin shows the system derivation with `nix derivation show` and then builds that `.drv` with `nix build <drvPath>^*` (Context). iets' `nix derivation show` computes the derivation's path without writing the `.drv` file (Context), so the build would fail with the path not valid on every new commit. The wrapper `flake.lib.nixClassic` would not reach comin anyway: it is a home package for one user and execs stock Nix for root.
- What still ties the host to iets is identity, not use: nixbot built drvPaths that iets computed, and a host's stock evaluation must give the same ones, or its system is missing from the cache and `max-jobs = 0` stops it. `just nix eval-identity`, required at every `iets` bump, is the regulator; a divergence fails safe.
- What would change this decision:
  - an iets whose `nix derivation show` writes the `.drv` files it shows, or a comin that builds the evaluated installable instead of the shown `.drv`; either would let comin evaluate with iets, at stock's memory and several times its speed;
  - the store-path pin reader, an agent that reads the system path nixbot built for the host and evaluates nothing (comin#207 is a draft, or a small first-party agent proven on pyrite). It would replace host evaluation entirely, and with it this decision and D13's lock and memory limit.
- **Boundary**: vendored-versus-first-party. Which `nix` comin runs is set by our unit `path`; how comin hands evaluation to build is upstream's, and changing it is a non-goal here.

### D15: argentum is the first nix-darwin host, observe-only before it applies
- **Choice (settles Q6)**: nix-darwin converges now, not after a non-evaluating agent exists, and argentum is its first host, in the first wave beside pyrite (D8). Its user, christophersmith, is told in advance.
  - argentum first runs comin observe-only: the gate is disabled, so comin fetches, verifies, evaluates and substitutes, and the generation stays pending.
  - argentum applies only after two weeks of observe-only evaluations in which all of these held:
    - each evaluation's footprint stayed under 3 GiB;
    - none failed the way argentum's evaluation did on 2026-11-23, when two iets workers exceeded the swap guard on both systems (`modules/README.md` §Measurements behind the bounds);
    - free space on `/System/Volumes/Data` stayed at or above 20 GiB;
    - the swap-outs during an evaluation did not leave memory pressure at critical.
  - rosegold follows in its own, later wave (D8), observe-only first under the same conditions.
- **argentum's memory**: argentum has 8 GiB (`modules/lib/hosts.nix`, `memory = 8`) and a desktop. One host toplevel evaluates at about 2.4 GiB, and comin evaluates twice per commit, one after the other (Context).
  - nix-darwin has no `MemoryMax` equivalent: launchd bounds no memory (`modules/clan/services/otel-collector/README.md`, darwin collection). The repository's darwin analogue, the envelope's footprint check (C5), reads a job's own pid, and comin's evaluation is a child `nix` process, so that check would not see it either.
  - The observe-only phase is therefore the bound. It records, per evaluation, the footprint of comin's `nix` process (task 4.3) and, from the collector, the host's memory pressure level, its swap-outs, compressed memory, swap used and free space on `/System/Volumes/Data`. argentum applies only if the conditions above hold.
- **Why these signals**: macOS has no configured swap size. `dynamic_pager` adds swap files on demand, bounded by free disk, so swap used says little on its own. What shows an evaluation hurting the person at the laptop is the kernel's memory pressure level (`kern.memorystatus_vm_pressure_level`: normal, warning, critical) and the rate of swap-outs, and what bounds swap is free space on the data volume.
- **What the collector records today** (darwin agent, `modules/lib/otel-collector-darwin.nix`; observed for argentum in the telemetry store on 2026-11-29): `system_memory_usage_bytes` with states `used`, `free` and `inactive`, and `system_filesystem_usage_bytes` with states `used`, `free` and `reserved` on `/System/Volumes/Data` (argentum had 75 GB free). The darwin memory scraper's paging series are empty or zero (the same file's header), so the Fleet hosts dashboard's "Swap used" panel, which reads `system_paging_usage_bytes`, is empty for the Macs. Memory pressure, swap-outs, compressed memory and swap used are not collected.
- **Collecting the missing signals**: the darwin host probe (`flake.lib.otelHostProbe`, run every 60 s as `org.nixos.otel-host-probe`) writes four more series to node_exporter's textfile directory: `vanixiets_memory_pressure_level` (from `sysctl kern.memorystatus_vm_pressure_level`), `vanixiets_swapouts_total` (`vm_stat` "Swapouts"), `vanixiets_compressor_bytes` (`vm_stat` "Pages occupied by compressor" times the page size) and `vanixiets_swap_used_bytes` (`sysctl vm.swapusage`). They join `schema.darwinNodeExporterKeep`, and the `fleet-convergence` dashboard shows them for the nix-darwin hosts beside free disk. A 60 s sample can miss a short peak of pressure, so `fleet-converge-gate`, which comin's post-build hook runs on an observe-only host too, also logs the pressure level and the swap-out count with the generation right after each evaluation.
- **Rationale**: no known comin user runs nix-darwin (Context), so the darwin path is the least proven and is better proven early and on one host than late and on two. argentum's smaller memory is the harder case of the two Macs, so passing there covers rosegold's.
- **Boundary**: vendored-versus-first-party. comin's darwin activation is upstream's; the observe-only switch, the footprint record and the criteria are ours.
- **Alternatives considered**: rosegold first (its larger margin would not prove argentum's case); waiting for a non-evaluating agent (leaves both Macs out of the loop with no date).

## World assumptions

To land in a `world-assumptions` delta with numbers (task 1.1); every question that would have changed their wording is settled.
The proposed designation rows are:

| Term | Sense | World phenomenon | Status |
|---|---|---|---|
| vetted commit | — | a merged commit at which the build service built every host's configuration under the required checks and the binary cache holds the result, vouched for by the fleet's deploy signing key | shared |
| convergence | — | a host coming, by its own action, to run the configuration of the newest vetted commit it may take | shared |
| development hold | — | a person's mark on one host, set by a deploy through the deployer, asking that convergence leave the host alone until released or expired | shared |
| wave | — | one of the ordered groups of hosts that take a vetted commit only after the group before it took it and stayed healthy | shared |
| deploy signing key | — | the key that alone vouches that a commit is a vetted commit, held only where the build service runs effects | shared |
| observing host | — | a converging host whose host agent fetches, verifies and evaluates each vetted commit but takes none, because convergence is not yet enabled on it | shared |

The proposed assumptions are below. Each states its violation condition, which becomes the scenario in the delta.
- The build service runs a `main` push's effects only after every build of that push succeeded (nixbot `docs/EFFECTS.md:66`, `after_build.py:36` at `b0472661`). Void when an effect runs for a failed or partial build.
- The build service has pushed every output of a build to the binary cache before that build's effects start. This is `[INFERENCE]` from the upload-local patch (`modules/nixos/nixbot.nix:251-269`) and is observed in task 3.4. Void when a host on `deploy` finds a path missing that the build produced.
- comin verifies only the selected commit's signature, and refuses a followed branch that moved to a non-descendant of its last deployed commit (comin `docs/design.md`, `repository.go:220-232` at `21ad96a`). Void at a comin bump that changes either.
- comin ignores the deployment operation on nix-darwin and always activates (`utils.go:268-295,332-347` at `21ad96a`). Void when comin honours `boot` or `test` on darwin.
- No host closure depends on the commit hash (Context). Void when two commits with one tree evaluate a converging host to different toplevels.
- Darwin configurations are built as required checks before a commit lands. Observed 2026-11-25 (survey §4); this supersedes the delegated deployer's darwin-best-effort assumption. Void when the darwin checks become optional again, at which point darwin convergence with `max-jobs = 0` stalls.
- Laptops are often unreachable (the delegated deployer's assumption, reused).
- A converging host's stock evaluation of a `deploy` commit gives the drvPath nixbot's iets evaluation gave for its `Main:` commit, regulated by `just nix eval-identity` at every `iets` bump (Context). Void when a host on `deploy` finds its system missing from the binary cache while nixbot's machine check for that commit succeeded.
- The NixOS system derivation forbids substitution (`allowSubstitutes = false`, nixpkgs `bd5b7d01`), so a substitution-only NixOS host needs `always-allow-substitutes = true`; the nix-darwin system derivation does not (nix-darwin `c2c8034c`). Void at a nixpkgs or nix-darwin bump that changes either.
- nixbot's `nixbot_queue_depth` counts the builds pending or running (Mic92/nixbot `nixbot/web/metrics.py`). Void at a nixbot bump that renames or redefines it, at which point magnetite's gate must refuse rather than read a missing series as idle.
- comin runs as a root LaunchDaemon without Full Disk Access, so on macOS 26 with System Integrity Protection on an activation it runs (A402) is believed to be denied any write under `/etc/pam.d`: a new or removed entry, a `sudo_local` that is not nix-darwin's link, or the pam script's `sed -i` on `/etc/pam.d/sudo` (comin `21ad96a` `nix/darwin-module.nix:32-57`; nix-darwin `c2c8034c` `modules/system/etc.nix:94-130` and `modules/security/pam.nix:74-104`; `darwin-vm-tests` measurement M7). An existing Mac already holds nix-darwin's `sudo_local` link, so the operator activates it once through `sudo` at enrolment, and later changes under `/etc/pam.d` through `sudo` too. Void when comin activates such a change on an enrolled Mac and the activation exits 0.

## Risks / Trade-offs

- [Risk] The deploy signing key leaks from magnetite, and the holder can make any tree a vetted commit → Mitigation: the GitHub ruleset still admits pushes to `deploy` only from the App, so a forged head also needs the App key; the `Main:` trailer must name a commit on `main` (gate check); rotation is one effect secret and one committed public half.
- [Risk] A collaborator merges harmful code; it is vetted and converges everywhere → Mitigation: waves with soak and halt (D8); rollback on a failed health check (D9); out of the trust boundary otherwise.
- [Risk] A bad switch breaks comin itself or the host's network → Mitigation: the watcher rolls back unless confirmed (D9), as in the push loop.
- [Risk] Host evaluation memory: 2.4 GiB per toplevel on 8 GiB Macs with a desktop, on cinnabar beside ntfy, DNS and caddy, and on magnetite beside nixbot → Mitigation: the lock-wrapped `nix` and `MemoryMax` on every NixOS host (D13); the darwin pilot observes memory before activation is enabled (Migration step 3); magnetite last, after its peak is measured on pyrite and cinnabar.
- [Risk] A switch on magnetite restarts nixbot and kills builds in flight, and a switch that breaks magnetite stops `deploy` itself, with the failed host the one that would have to recover it → Mitigation: the gate refuses while nixbot reports builds pending or running (D5, D13); magnetite is alone in the last wave, after every other host took the commit and stayed healthy (D8); the watcher rolls it back unless confirmed (D9); removing magnetite from the converging hosts is one revertible commit.
- [Risk] comin's darwin path is unused by anyone known, and two darwin regressions are open upstream (nlewo/comin#231, #238) → Mitigation: argentum is the only nix-darwin host of the first wave and runs observe-only first, rosegold follows in a later wave (D15). F72's console-session limit applies as in the push loop, and the gate's idle rule makes it likelier that users are logged in but not active.
- [Risk] argentum has 8 GiB and a desktop, comin evaluates about 2.4 GiB per toplevel there twice per commit, and nix-darwin has no `MemoryMax` equivalent, so nothing bounds the evaluation; swap grows on demand into free disk (D15) → Mitigation: the observe-only phase records each evaluation's footprint with memory pressure, swap-outs, compressed memory, swap used and free disk, and argentum applies only after two weeks under 3 GiB, with free disk at or above 20 GiB, no evaluation leaving pressure at critical, and none failing as argentum's did on 2026-11-23; otherwise it stays observe-only.
- [Risk] comin retries a failed build forever, for example on a missing path → Mitigation: the refusal is posted after an hour and `ConvergenceBehind` fires; the next `deploy` head supersedes it.
- [Trade-off] The host evaluates, which costs memory and time and depends on its evaluation reproducing nixbot's → accepted until the pin reader of D14 exists; `max-jobs = 0` turns any mismatch into a stop, not a build.
- [Trade-off] comin evaluates with stock Nix, several times slower than iets at the same memory → accepted (D14): one toplevel per merge, in a loop that is slow by design.
- [Trade-off] Convergence lags `main` by nixbot's build plus the poll plus the waves → accepted; the push loop is for speed.
- [Trade-off] A host deployed by hand from a workstation has no attributed commit and so converges only to the current head → accepted (D7).

## Migration Plan

1. Land the regulators: D10's obligation over `enrolled`, which is empty, D5's gate check, the effect rehearsal, the `nix` lock wrapper's rehearsal, the record's append helper and the readers that take the newest line with a `closure`. No host is enrolled, so every machine check is green and nothing changes on any host's convergence.
2. The person steering generates `DEPLOY_SIGNING_KEY` and enters it into nixbot's secrets, and creates the ruleset on `deploy` and `deploy-wave-*`, each after approving that step at the time. Then the public half is committed and `advance-deploy` lands; its first run creates `deploy`, which then moves on every `main` push. No host follows it yet.
3. Observe-only: enable comin on pyrite and argentum, then cinnabar, then rosegold, with the gate disabled, so the confirmer never accepts. Each host joins `enrolled` in the commit that enables comin on it. This proves fetch, signature, evaluation memory, the lock wrapper and substitution with `max-jobs = 0` and `always-allow-substitutes` without any activation. Each enablement is a push deploy, since the hosts read the converging list from their own closure. The darwin probe's pressure, swap-out, compressor and swap series land before argentum is enabled, so its two-week record (D15) starts with every signal.
4. Land the reporting: the `deploy_record` columns and pipeline, the generation in the activation line, the `comin` scrape, `ConvergenceBehind` and the `fleet-convergence` dashboard, and deploy magnetite so the store and Perses take them.
5. Enable the gate wave by wave: pyrite first; argentum beside it once its two weeks meet every condition of D15; then cinnabar; then rosegold, under the same conditions.
6. Enable comin on magnetite observe-only with `MemoryMax` from step 3's peaks, observe one evaluation queue behind nixbot's and the nixbot rule refuse during a busy queue, then enable its gate as the last wave.

Rollback: removing a host from `flake.lib.fleetConvergence.enrolled` and push-deploying it stops convergence there. Deleting the ruleset's App bypass stops `deploy` moving. Each is one revertible commit.

## Open Questions

All questions are settled: Q1 as D14, Q2 in D5, Q3 in D9, Q4 in D8, Q5 in D6, Q6 as D15, Q7 and Q8 in D12, and Q9 as D13. None remains open.
