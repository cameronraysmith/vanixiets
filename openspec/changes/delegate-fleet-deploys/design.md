## Context

The plan as it stands on 2026-12-23:
- A deploy uploads nothing and reads no secret. The operator decided that on 2026-12-21, and it is built (D7): the deployer checks that the target holds the machine key the commit names, and activates the system the build service built.
- The deployer's age identities therefore read nothing. Their files still exist on cinnabar, with the unit that makes them and the key check that judges them, and `sops/users/fleet-deployer` and `sops/groups/fleet-deployers` still exist in the tree and name no secret. Deleting all of that is an open task that waits for the operator's explicit word (task 8.2).
- Only the servers are deployed. A request for a Mac is refused while `deploysDarwin` is false (D7).
- The deployer deploys only what the operator has released. He decided on 2026-12-23 that the rule of `converge-fleet-to-main-by-pull`, that a merge alone changes no host, covers the deployer: "Yes, if this seems most reasonable and in line with our security posture." The check is built and switched off (`requestConfig.requireRelease` is false); switching it on is his act after his first release (D16).
- Two faults found by reading on 2026-12-23 are fixed: a deployed system was the start-up system before the target was confirmed, and the rollback watcher read for itself which system to return to (D17). A third, that a deploy can start while a rollback watcher still runs, is fixed in the helper both changes share (`converge-fleet-to-main-by-pull` task 5.13).
- Where a paragraph or decision below says that the deployer reads, holds or uploads a machine key, it describes the design of 2026-11-18, which D7 replaced; the places that matter say so themselves.

Before this change only stibnite could deploy the fleet: it held the one age key that read every machine key (`age1vn8f…tmv8`, listed as both `sops/users/cameron` and `sops/users/crs58`) and the SSH identities the targets accept.
Agent forwarding is off fleet-wide (`modules/home/core/ssh.nix:122`) and asserted off for omnigent workers (`modules/home/ai/omnigent/worker.nix:171-189`), so a session on magnetite, pyrite or a future agent host cannot deploy.

clan-core `d718bcf` shapes what a deployer needs:
- `clan machines update` becomes root on the target, then always uploads the machine key `sops/secrets/<machine>-age.key` as `/var/lib/sops-nix/key.txt` plus any var marked `neededFor = "activation"`. The upload wipes and rewrites that directory every time, and no flag skips it.
- Every other secret travels encrypted in the closure and is decrypted on the target. Reading a machine's key is therefore reading all of that machine's secrets.
- The update first runs the generators of every machine in the clan.
- clan has no deploy lock, queue, audit or pull mode (brainstorm F1-F9).

clan-infra and Mic92's dotfiles deploy by hand with personal keys. Nothing there delegates a clan deploy. The reusable pieces are nixbot's default-branch-only effects and OIDC tokens (F17, F18) and a jump-only SSH account (F19).

Already in place and reused:
- the deploy record `/var/log/deploy-record.jsonl`, written at every activation on all ten machines (`modules/system/deploy-record.nix`);
- `ntfy-send` to `ntfy.zt` with the `alerter` token for `fleet-*` topics, verified against caddy's root since CAM-87; ntfy's `alerter:fleet-*:rw` already admits a `fleet-deploy` topic (`modules/machines/nixos/cinnabar/ntfy.nix:61-64`);
- omnigent worker credentials delivered as shared clan vars (`modules/home/ai/omnigent/credentials.nix`);
- the host registry `flake.lib.hosts` (CAM-109) and the terranix machine sets, which say which cloud machines exist (`enabled`);
- the machine checks' fleet obligations (`modules/checks/machines.nix`) and the `secret-custody` correspondence check.

cinnabar is a Hetzner CX43 (8 vCPU, 16 GB). It runs caddy, ntfy, fleet-alert's dead-man and the ZeroTier controller, and no untrusted or session code.

The operator decided Q1-Q8 and, after Gate 1 was approved (Q33), Q30-Q32 on 2026-11-18 (`brainstorm.md`, "Operator decisions"). Stakeholders:
- the operator, who approves scope and holds the recovery path;
- cameron's and janettesmith's agent sessions, the requesters;
- christophersmith, argentum's primary user, whose laptop is a deploy target.

## Goals / Non-Goals

**Goals:**
- A session that holds its user's request credential can deploy one host it may reach, at a commit on `main`, unattended. It receives the log and one outcome covering both the deploy and its health check.
- The deployer reads no secret and uploads none: it activates what the build service built, on a target that already holds its machine key. This path gives no session, agent host or request credential a machine key to read. Until 2026-12-21 this goal was that only the deployer could read the machine keys it uploaded.
- Every request is attributed to a requester, recorded on the deployer and announced, whether it is refused, fails or succeeds.
- Deploys of the same host never overlap. A sleeping host fails fast. A host that stops answering after activation returns to its previous system by itself.
- Requests cannot widen what the merge gates admitted: no unmerged commit, no flake reference chosen by the requester, no host outside the requester's reach, no disabled or excluded host.
- Since 2026-12-23: once the release check is switched on, a request cannot deploy what the operator has not released (D16).

**Non-Goals:**
- Pull-based activation (O6) and deploy-on-merge from a nixbot effect (O7). The request interface leaves room for O7 as a second requester.
- Deploying stibnite or blackphos, or deploying unmerged work. Both stay with the operator's workstation.
- Moving the deployer to cinnabar's successor (part of CAM-112), and key permissions on other hosts (the separate hardening change, Q8).
- Changing clan-core, sops-nix, nixbot or gitea-mq.

## Decisions

### D1: The deployer is a dedicated account on cinnabar, reached only through a forced command
- **Choice**: the NixOS module `fleet-deployer` (`modules/nixos/fleet-deployer.nix`), imported by cinnabar.
  - It creates the system account `fleet-deployer` (home `/var/lib/fleet-deployer`, mode `0700`). Its `authorized_keys` hold only requester keys, each with `restrict`, `from=` the mesh ranges (the tincr /64, ZeroTier's /64 and IPv4 /24) and `command="/run/current-system/sw/bin/fleet-deploy-request <requester>"`. The path is absolute because sshd runs a forced command through a non-login shell.
  - `fleet-deploy-request` (`pkgs/by-name/fleet-deploy-request`, Python) reads `SSH_ORIGINAL_COMMAND` and parses exactly `deploy <machine> [<commit>] [--session <id>]`, refusing anything else.
- **Rationale**: SSH needs no new listener, token store or TLS path. It carries requester identity in the key and streams output back over the connection the session opened (Q2; brainstorm O4).
- **Alternatives considered**: an HTTP API on the mesh with bearer tokens (a new listener, plus a token store); clan-infra's jump account (it forwards to targets, which would put root reach in the requester's hands).

### D2: The deployer's age and SSH keys are generated on cinnabar and never leave it
- **Choice**:
  - `fleet-deployer-keys`, a oneshot running as the account with `UMask=0277`, creates `/var/lib/fleet-deployer/keys/{age.key,age-pq.key,id_ed25519,id_rsa}` when they are absent, `age.key` classical and `age-pq.key` post-quantum, and writes `age-pq.pub` and `age-keys.txt`, the post-quantum identity followed by the classical one. The files are `0400` in a `0700` directory. Until 2026-12-21 `fleet-deploy-request` handed `age-keys.txt` to sops; it hands it to nothing now.
  - The public halves are committed as `flake.lib.fleetDeployer.keys = { age; ssh; }` and `sops/users/fleet-deployer/key.json`. Until then `keys` is `null`. No host accepts a deployer key and no secret names the group, which the obligation and the correspondence check hold (provisioning conditional, removed in task 7.1).
  - The deployer offers `id_rsa` alone, the key `keys.ssh.current` names. `id_ed25519`, the key `keys.ssh.previous` names, stays on disk and authorized on every target until `previous` is dropped.
  - `fleet-deployer-keycheck`, at start and daily, fails when its unit's `FLEET_DEPLOYER_AGE_RECIPIENT` (`keys.age`, or `none` when `keys` is null) is unset, when the modes or owner differ from the flake, when no identity in `age-keys.txt` has `keys.age` or an age identity file present is missing from it, when an SSH public half is held by no key file, or when `id_rsa` does not hold `keys.ssh.current`.
  - Since 2026-12-21 the age identities are used for nothing, because a deploy reads no secret (D7). They are still created and key-checked as above. Deleting the files, the age half of the two units, `keys.age` and the sops user and group is task 8.2, which waits for the operator's explicit word. The SSH keys are unaffected.
- **Rationale**: a clan var would be encrypted to the current admin as well (clan-core `secrets.py:221-222`), so the private key would sit in the repository, readable by the operator's key. Generated in place, it exists only on cinnabar. The move to the successor mints new keys and re-encrypts, which is the rotation that move deserves (Q8 lesson).
- **Boundary**: source-versus-delivered. The repository carries only public keys. The keycheck compares them with the private keys on cinnabar, which the source cannot see.
- **Alternatives considered**: a clan vars generator for cinnabar (the private key readable from the repository by the admin key); a key in Bitwarden (a human retrieval step on every rebuild).

### D3: Targets are derived from enabled state, and read access is scoped per machine by one sops group
- **Choice**:
  - `flake.lib.fleetDeployer.targets` is every NixOS or darwin inventory machine that is enabled, minus stibnite and blackphos (Q30). A machine is enabled when its `flake.lib.cloudMachines` entry says `enabled = true`, or when it has no cloud entry. The terranix sets moved into `modules/lib/cloud-machines.nix` unchanged; the terraform JSON is byte-identical (sha256 `3cea80f0…98ec` before and after).
  - Today the targets are argentum, cinnabar, magnetite, pyrite and rosegold. electrum, galena and scheelite are disabled. Re-enabling one in terranix makes it a target with no other edit.
  - The sops group `fleet-deployers` (only `fleet-deployer`) reads exactly what `clan machines update` decrypts on the deployer for each target. That is the machine key, plus every secret var with `neededFor = "activation"`; clan's sops `populate_dir` decrypts these for the update phases activation, users and services (clan-core `d718bcf`, `clan_lib/vars/secret_modules/sops.py:243-290`, `clan_lib/vars/upload.py:21`). Partitioning vars are decrypted only by `clan machines install`; users and services vars travel encrypted.
  - The group is added per file with clan's own commands: `clan secrets groups add-secret fleet-deployers <m>-age.key`, and a `groups/fleet-deployers` link on each activation var followed by `clan vars fix <m> -g <generator>`. Today that is the five machine keys alone: no target has an activation var since the initrd SSH host key, the only one, was removed with the initrd SSH server.
  - `flake.lib.fleetDeployer.failures` derives the same set from each target's evaluated `clan.core.vars.generators`. Any such file without the group link fails that target's machine check, so a future activation var fails CI rather than a deploy.
  - Since 2026-12-21 the group reads nothing. The three paragraphs above describe what was provisioned on 2026-11-18, when a deploy uploaded the machine key. A deploy now uploads nothing (D7): the group was taken off the five machine keys, the obligation that required its link is gone, and the correspondence check fails any secret that names the group, the user or the deployer's age key (`secret-custody-interface`). `sops/users/fleet-deployer` and `sops/groups/fleet-deployers` still exist in the tree and name no secret; removing them goes with task 8.2.
- **Rationale**: per machine is the narrowest scope the sops backend offers (A155). Deriving targets from the enabled state means a disabled machine can never be in reach, which the policy judge and every machine check enforce.
- **Boundary**: vendored-versus-first-party. Recipient computation and re-encryption are clan's; we declare the group and its links.
- **Alternatives considered**:
  - a typed list of targets (rejected by Q30: it can drift from what exists);
  - clan's experimental age backend with per-host recipients (a fleet-wide backend migration);
  - (b) `clan.core.sops.defaultGroups = [ "fleet-deployers" ]` on targets followed by `clan vars fix`. This was rejected for diff size, not reach. By A155 the machine key already opens every var of the machine, so (b) grants nothing more. But it re-encrypts every per-machine var of every target in one change, which buries the few files that matter under dozens of unrelated rewrites in the operator's review. Until that `vars fix` lands, clan's recipient check also flags every existing var, which would make the deployer's `clan vars check` refuse every request.

### D4: Reach is a role policy over each machine's primary user
- **Choice**: `flake.lib.hosts.<name>.primaryUser` is a typed field: null, or one of the names under `flake.users` (aliases included). It is checked with `types.nullOr (types.enum …)`. The values are pyrite cameron, rosegold janettesmith, argentum christophersmith, stibnite crs58 and blackphos raquel; servers and phones are null. The policy (Q31), as data in `flake.lib.fleetDeployer`:
  - a shared server (no primary user) is reachable by every operator (`operators = [ cameron janettesmith ]`);
  - a personal machine is reachable by its primary user and by the admin (`admin = cameron`).
  - So cameron reaches argentum, cinnabar, magnetite, pyrite and rosegold, and janettesmith reaches cinnabar, magnetite and rosegold. christophersmith reaches argentum by the policy but holds no request credential.
  - The forced command refuses any machine outside its requester's reach.
  - The obligation requires each primary user to have an account on that machine.
- **Rationale**: one rule covers a new operator, a new laptop or a re-enabled server without per-person lists. Changes go through review and the merge gates.
- **Alternatives considered**: per-requester machine lists (superseded by Q31); a free-form inventory tag for the primary user (untyped).

### D5: Request credentials are one SSH key per user, delivered as an omnigent worker credential
- **Choice**: the credential kind `deployRequestKey` in the worker options and policy (`modules/system/omnigent-worker-options.nix`, `modules/home/ai/omnigent/credentials.nix`):
  - Its shared generator `<worker>-deploy-request` produces a private `key` (owner the worker, `0400`) and a public `key.pub` with `ssh-keygen`, without prompts.
  - The worker home gets an SSH alias `fleet-deployer` (`cinnabar.zt`, `IdentitiesOnly`, no agent) and a `fleet-deploy` command.
  - `flake.lib.fleetDeployer` reads each public key from `vars/shared/omnigent-<user>-deploy-request/key.pub/value`.
  - Every worker passes the kind through the flag `deployRequestEnrolled` (`modules/clan/inventory/services/omnigent.nix`). The flag stays false until the operator generates the vars, because a worker with a selected credential and no ciphertext fails its machine check (provisioning conditional, removed in task 7.1).
  - Keys are generated for cameron (magnetite, pyrite, stibnite) and janettesmith (magnetite, pyrite); she has agent-host accounts (Q31).
- **Accepted risk (Q31)**: a request key in an agent-run worker home lets that agent trigger deploys of merged `main` to its requester's hosts. That is bounded by the merged-only gate, the per-host lock, the health check, the rollback and the audit.
- **Boundary**: source-versus-delivered. The policy decides placement in the worker's home; delivery is observed on the host (task 3.3).

### D6: Only commits on `main` are deployed, from the deployer's own mirror
- **Choice**:
  - The deployer keeps a bare mirror (`/var/lib/fleet-deployer/mirror.git`) and fetches `main` from `https://github.com/cameronraysmith/vanixiets.git` at each request.
  - The requested commit (default: the fetched head) must be an ancestor of, or equal to, that head.
  - The deploy uses a detached worktree of that commit, never a path, ref or flake URI from the requester.
  - For a NixOS target, the evaluated toplevel must already be in `https://cache.scientistexperience.net` (`nix path-info --store`). For darwin a missing entry is allowed (A158).
- **Rationale**: the merge queue and the required checks stay the only route to a deployable commit (Q1). A cache check keys on the closure, so it holds for gitea-mq's merge commits.

### D7: Deploys run what `clan machines update` runs on the target, without its upload, to the commit's own target, after a vars check and a machine-key comparison
- **Choice**:
  - Per request, `fleet-deploy-request` evaluates the target at the commit being deployed: `clan.inventory.machines.<m>.deploy.targetHost` for NixOS, `darwinConfigurations.<m>.config.clan.core.networking.targetHost` for darwin.
  - It runs `clan vars check` for every machine; any failure refuses the request, so clan never generates on cinnabar. The check reads each secret's recipients from its cleartext sops metadata and decrypts nothing (clan-core `0bf280e5`, `clan_lib/vars/check.py`, `sops.py` `needs_fix`, `secrets/sops.py` `get_recipients`), so it runs with no age identity.
  - Before activating, it compares the public halves of the identities in the target's `/var/lib/sops-nix/key.txt`, read as root, with the keys `sops/machines/<m>/key.json` names at the commit, and refuses (3) when none matches. A NixOS target reads the key with the deployer's own `age`, which it substitutes; a Mac with the commit's `pkgs.age`, which it builds or substitutes.
  - It then activates without `clan machines update`. On NixOS it runs, as root, `nix-store --realise <toplevel>`, then `switch-to-configuration test` in a transient unit, which sets no start-up system. That is set last, once the target is confirmed and healthy (D17). On darwin it runs `nix copy` of the commit's source to the Mac and `sudo darwin-rebuild switch --flake <source>#<m>` there (clan's `upload_sources` and `_update_darwin`). No environment it starts holds an age identity; it keeps `CLAN_NO_COMMIT=1` for the vars check, no agent socket, and `~/.ssh/config` naming only the deployer's key.
  - For now only the servers are deployed: while `requestConfig.deploysDarwin` is false, a request for a Mac is refused (3) before anything is fetched, held or run on it, naming the hand deploy `just host update-ask <host>`. The darwin step above stays written; turning the setting on is a one-line change, made once the step has passed a darwin clone test or the owner waives that.
- **Rationale**: the target follows the deployed commit, so CAM-109's switch of targets to the registry takes effect with the commit that makes it. Passing it explicitly keeps clan's network selection out, so F36 does not apply. `clan machines update` sends the target its machine key at every deploy (A156), which made the deployer a reader of every target's machine key; without the upload the deployer reads no secret, and the comparison stands in for the check the upload made implicit, that the target holds the key its new system's secrets are encrypted to.
- **Boundary**: vendored-versus-first-party. The activation steps are clan-core `0bf280e5`'s, reproduced; a clan release that changes them is not followed until this is read again.
- **Alternatives considered**: `deployUser@fqdn` from the registry (wrong while targets are still `.zt`); `clan vars upload` plus `nixos-rebuild` (nix-darwin has no remote target, and the upload needs a reader); activating a cached darwin system path (the cache is not checked for darwin systems, A158, and nix-darwin's activation outside `darwin-rebuild` has not run here).

### D8: Targets accept the deployer's SSH key from cinnabar only
- **Choice**: `fleet-deploy-target` (NixOS and darwin, imported by every base, acting only on targets) installs `fleet-deploy-watch`. Once `keys` is set, it adds `from="<cinnabar's tincr, ZeroTier IPv6 and IPv4 addresses>",restrict <key>` to the deploy account: root on NixOS, `flake.lib.hosts.<m>.deployUser` on darwin (`cameron`, `NOPASSWD`).
- **Rationale**: root reach only from the one host that holds the key, without forwarding or a PTY.

### D9: One deploy per host at a time; sleeping hosts fail fast; two slots bound memory
- **Choice**:
  - The target is probed (`ssh -o ConnectTimeout=10`, status 5 on failure, nothing queued, Q6) twice:
    - first at `flake.lib.hosts.<name>.targetHost`, before the worktree and any evaluation, so a sleeping host fails in seconds (F83);
    - again at the address resolved from the commit, after the slot is released. A host can drop off during evaluation, and the commit names the address the deploy uses.
  - Evaluation (resolve, cache check, vars check) holds one of two slot locks.
  - The second probe precedes `flock` on `/run/fleet-deployer/lock/<machine>` (status 4 after 600 s).
  - The deploy takes a slot again.

### D10: The target arms its own rollback before activation and the deployer confirms after verification
- **Choice**: `fleet-deploy-watch <id> 7200 300`, started by `systemd-run` on NixOS. On darwin, `sudo fleet-deploy-watch --arm <id> 7200 300` bootstraps the job the target's configuration declares (`vanixiets.fleetDeployWatch`, rendered to `/etc/fleet-deploy-watch`) into launchd's system domain. There is one job label per host, and a second arm while it is loaded fails. The watcher:
  - is armed with the system the target runs and the one it starts from (D17). It waits up to 2 h for the running system to change and then up to 1,200 s for its switch to end. After that it waits 300 s for `<run>/fleet-deploy/<id>.confirmed`. The confirmation ends it whenever it arrives, during the first wait too, so a deploy of the running closure does not keep it for 2 h (F90);
  - unless confirmed, puts the start-up system back where it moved (the profile, then `switch-to-configuration boot`) and activates the system the target ran (`switch-to-configuration test` or `activate`), which writes a deploy record. It waits for a switch that still runs, and says that the target returned only when the target shows it.

  The deployer confirms as soon as SSH answers after the settle period, whatever the health result. It stops its watcher when the deploy command fails. When the confirm fails, it reads the target's `/run/current-system` until `confirmWindow + rollbackGrace` has passed, and reports rolled back only once the target runs the closure it ran before the deploy; otherwise the request is unconfirmed.
- **Rationale**: only a host that stops answering rolls back (Q5). Watching `/run/current-system`, not the profile, covers every activation, specialisations included.
- **F84 (2026-11-19)**: the darwin watcher was first started with `sudo sh -c 'launchctl submit …'` over SSH. `submit` is a legacy subcommand that acts on the caller's bootstrap namespace, which sudo does not change, so the job ran as the deploy user in `gui/502` (`logs/cam115-e2e3-20261119T1852Z-6.3-rolledback-diag.log`). It could not create `/var/run/fleet-deploy`, so the confirm failed, and it could not roll back. The deployer then reported rolled back after sleeping without reading the host, and every Mac deploy exited 8. `launchctl bootstrap system <plist>` names its domain and requires root. `asuser 0` is documented only as running as close as possible to the user's context. A nix-darwin daemon was rejected, because activation reloads a daemon whose plist changed, which would end the watcher in the middle of the deploy it watches. The obligation in `flake.lib.fleetDeployer.failures` requires every darwin target's job to be in the system domain, run as root, not kept alive and run `fleet-deploy-watch --run`.

### D11: Feedback is the streamed log, a settle period and a health verdict
- **Choice**: after the update, 60 s of settling, then:
  - SSH answers, and the confirm is sent;
  - the newest deploy record names the deployed closure;
  - `systemctl --failed` is empty (NixOS), or every `org.nixos.*` job's last exit is 0 (darwin).

  Exit statuses: 0 deployed, 3 refused, 4 busy, 5 unreachable, 6 failed, 7 unhealthy, 8 rolled back, 9 unconfirmed (not confirmed and not read back on its previous closure, F84).

### D12: Every request is recorded and announced, with the token kept root-only
- **Choice**: `fleet-deploy-request` appends `{ts, id, requester, command, session, machine, target, commit, closure, previous, outcome, reason, finished}` to `/var/lib/fleet-deployer/requests.jsonl` (`0600`) for every request. `previous` is the target's running system read before the deploy. The path unit `fleet-deploy-notify` (root, the alerter token through `NTFY_TOKEN_FILE`) posts each new line to the topic `fleet-deploy` (Q32), with `Priority: high` for refused, unhealthy, rolled-back and unconfirmed. ntfy's existing `alerter:fleet-*:rw` admits the topic, so no ACL edit is needed.
- **Rationale**: the request process never holds the alerter token.

### D13: The deployer itself is deployed like any other target
- **Choice**: cinnabar is a target. The request process is a child of `sshd`, not a unit activation restarts, and D10's watcher covers a switch that cuts SSH.

### D14: A darwin host's deploy depends on the darwin machine-key guard
- **Choice**: no change. The existing guard refuses darwin activation without the host's machine key; the deploy uploads no key, so a person with a root key installs it. While Macs are not deployed (D7), a Mac is activated only by hand, where the guard and the hand deploy's upload apply; once they are, D7's comparison refuses a Mac that does not hold its key before `darwin-rebuild` runs. Task 6.3 exercises the guard on rosegold.

### D15: Regulators sit in the machine checks and in fixture checks
- **Choice**:
  - `flake.lib.fleetDeployer.failures` is asserted on every `nixos-<host>` and `darwin-<host>` check, at no added evaluation: it is registered as `fleetObligations.fleetDeployer` (`modules/lib/fleet-deployer.nix`), and `modules/checks/machines.nix` folds every registered judge into each machine check. It requires:
    - the primary user's account;
    - no deployer key on a non-target, nor on a second account;
    - exactly the restricted line on a target's deploy account;
    - on the deployer host only, the account's keys equal to the requesters' lines, the key directory `0700` and `UMask=0277`.
  - `flake.lib.fleetDeployer.problems`, asserted by the machine checks module, judges the real policy: no disabled, excluded or non-system target, and no reach outside the role rule.
  - `checks.x86_64-linux.fleet-deployer-obligations` runs both judges over fixtures with mutants; `checks.x86_64-linux.fleet-deploy-request` runs the parser; `sops-correspondence` covers the deployer's reach.
  - `vmTests.x86_64-linux.fleet-deployer` (on-demand, KVM on pyrite) runs the request path end to end with a local forge, cache and stubbed clan.

### D16: The deployer deploys only what the operator has released
- **Decided** by the operator on 2026-12-23. `converge-fleet-to-main-by-pull` holds the rule that a merge to `main` does not by itself change a host: a deploy needs the operator's release, one steering-key signature on a commit of the branch `deploy`. Asked whether that rule covers this deployer, he answered: "Yes, if this seems most reasonable and in line with our security posture." Built on 2026-12-23, switched off (task 8.3).
- **Choice**:
  - With the setting `requestConfig.requireRelease` true, `fleet-deploy-request` fetches `deploy` with `main`, verifies its head against the allowed signers, and reads that head's `Main:` trailer, the `main` commit the release carries.
  - It refuses a requested commit that is neither that commit nor an ancestor of it. D6's rules stay: the commit is on `main` and, for a NixOS target, built.
  - A request that names no commit deploys the release's `Main:` commit, where it deployed the head of `main` before.
  - A commit on top of `deploy` that is not a release, because it does not verify or names no single `Main:` commit, is passed by, and the newest release below it counts, as on the servers. A missing branch, or one without any release, refuses every deploy. All of this applies only while `requestConfig.requireRelease` is true, and it is false.
  - The signers are the operator's steering keys as the pull change renders them for comin, read from the configuration cinnabar runs. They are never read from the commit being deployed, which could otherwise name its own signer.
- **Switching it on**: the check lands with the setting false, like `deploysDarwin`, and changes nothing while it is false. A commit made after the operator's first release sets it true, on his word at that time (task 8.4); the first release exists before cinnabar is deployed with it, else every request is refused. It is a setting and not a test for whether `deploy` exists: a missing `deploy`, or one that holds no release signed by a listed key, refuses every deploy; a source that cannot be read ends the request as failed.
- **As built**, read on 2026-12-23 in `modules/lib/fleet-deployer.nix` and `fleet_deploy_request.py`: the setting is `requestConfig.requireRelease`, false. The signers are a file rendered from the steering keys into the deployer host's configuration. The refusals have status 3 and the failed request status 6, so an outage is not reported as a missing release. The refusal of an unreleased commit names the release's `deploy` commit and its `Main:` commit. The runtime tests on `main` set the setting false; the change that switches it on was tested with it true (task 8.4).
- **What it gives**: no session can put a host ahead of the newest release. A deploy of an older released commit stays possible, which is how one host is taken back (`converge-fleet-to-main-by-pull` D2).
- **What it does not cover**: the hand deploy under a root key, which is the operator's own act.
- **A change of steering keys** reaches cinnabar like any host, by a deploy or a release, so a release signed with a key cinnabar does not yet accept is refused there until it has taken the change. The pull change's rule for changing a steering key counts cinnabar among the hosts that must have taken it.
- **Boundary**: source-versus-delivered. The signers are declared in the repository and verified against what cinnabar runs.
- **Alternatives considered**: verifying with the signers of the fetched `main` (a merged commit could add a signer and release itself); deploying only the head of `deploy` and never an older release (no way to take one host back); inferring the check from the branch's existence (deleting the branch would switch it off).

### D17: A deployed system becomes the start-up system only after the target is confirmed, and the watcher is told what to return to
- **Decided** on 2026-12-23, by reading, and both parts built the same day (tasks 8.5, 8.6); where a paragraph below says what the deployer did before, it says why the rule exists. `converge-fleet-to-main-by-pull` D16 and D9 hold the same two rules for a release a host takes by itself.
- **The first fault**: on NixOS the deployer set the system profile and ran `switch-to-configuration boot` before `switch`, so the deployed system was the start-up system before anything had checked it. The rollback watcher is a transient unit, which a restart ends. A system that crashes its host then came back at every start, with nothing left to undo it.
- **Choice**: activate first, with `switch-to-configuration test`, which writes no boot entry and sets no profile. After the settle period the deployer confirms; then it reads the target's health; and only after a healthy result it sets the system profile and runs `switch-to-configuration boot`. When that last step fails the request does not end deployed, its reason names the step, and nothing is rolled back, since the system is running and confirmed. Which exit status that takes is left to the task.
- **The confirmation must be able to refuse**: the deployer once confirmed by creating `<dir>/<id>.confirmed` over SSH, which succeeds even when the watcher's window has just ended and it is returning the host. A start-up step after that would make a rolled-back system the start-up system. So the deployer confirms through the watcher's own `fleet-deploy-watch --confirm <id>`, which refuses once another verdict stands, and goes on only when that was accepted. A refusal is read as a failed confirmation is today: the deployer reads the target until it runs the previous closure, or ends unconfirmed (D10).
- **A target with an older watcher**: the watcher that is armed is the one of the system the target runs before the deploy. `--confirm` is in the watcher since #4718; a target whose running watcher lacks it fails the confirmation, which is read as failed, never as accepted, so such a target could not be deployed through the deployer. Read on 2026-12-23 on cinnabar, magnetite and pyrite: each one's running watcher has it.
- **After an unhealthy result** the system keeps running, as today, and is not made the start-up system, so a restart of an unhealthy target returns it to the system it ran before; the outcome message says so. This order, health before the start-up step, is a default taken on 2026-12-23 that the operator can overrule.
- **What the record says after such a restart**: a NixOS start runs the activation, which appends an activation line naming the system that started (`modules/system/deploy-record.nix`), so the target's newest line with a closure names the previous system again, and the readers of that line are right. The outcome message therefore does not say that the record keeps naming the deployed commit. One reader is not right, and that is accepted: the gate of `converge-fleet-to-main-by-pull` attributes a commit from a hold line once an activation names the hold's closure, and the request's hold and the activation of the deployed system both stay in the record, so the gate goes on counting the deployed commit as the host's, as it does today after a watcher's rollback. That errs only towards waiting. The gate then refuses a release that does not contain that commit, and since every release is on `main` and moves forward, the next release made after that commit contains it. It shows only before the release check is on: after a rolled-back deploy of a `main` commit newer than the newest release, the host waits for a release that contains that commit.
- **Consequence**: a target that restarts before it is confirmed and found healthy starts the system it ran before the deploy.
- **Found by a model of the design** on 2026-12-23, which covered one host and every order of comin, the gate, the deployer, a hand deploy, the watcher, one restart and one stop of comin: three orders that break the deployer's part, each checked against the code. The next three paragraphs repair them. A fourth, in the holds, is repaired in `converge-fleet-to-main-by-pull` D6.
- **What the watcher returns**: two things, separately. The watcher is armed with the system the target runs and the system it starts from, and on a return it puts each back to what it was. A watcher with one system, which it read for itself once it had started, and whose return set the system profile to that system and activated it with `switch`, had two faults. An activation quicker than the watcher's start is taken for the system to return to, and the watcher then waits for a change that has already happened. And the return makes the system it returns to the start-up system. After a push that was confirmed, found unhealthy and left running, a release that then fails on the host would be returned to the unhealthy push with the profile and the boot entry set to it. With two systems the watcher returns the host to run the push and leaves it starting from the system before it. The start-up half also matters while a deployer with the old order, which sets the start-up system before it activates, can still arm a watcher (task 8.6).
- **Who reads the two systems, and under what**: the command that arms, on the target, in the same command that starts the watcher. A read made earlier, over a connection of its own, can be stale by the time the watcher starts. The request's record of the previous system is what that command reports. That command also takes the deploy record's lock and requires the request's own hold to be active; when it is not, the request ends failed and arms nothing. Without that, a hold released before the arming lets the gate start a release with its own watcher, and the deployer would arm over it.
- **No activation without its own watcher and its own hold**: two orders end in an activation that should not happen. A restart of the target between the arming and the activation ends the watcher, a transient unit, and a deployer that does not look would then activate unwatched. And a deployer that is only slow can be taken for dead. A hand deploy gives way to its hold and prints how to release it, the person releases it and deploys by hand, and the deployer then activates as well. So the command that activates takes the deploy record's lock on the target, checks that this request's own watcher runs there and that its own hold is still active. It then starts the activation in a unit of its own, and lets the lock go before the activation runs. When either check fails, the request ends failed and activates nothing. From the moment the activation is started, a hand deploy finds the request's watcher running and waits (task 8.5).
- **Other watchers are not stopped**: a deploy waits while a watcher runs (`converge-fleet-to-main-by-pull` task 5.13), so before it arms the deployer clears only the watcher units that ended failed. When the deployer finds such a unit, its first message to the requester says so, because the return that watcher was making may not have completed (task 8.7).
- **The switch lock**: `switch-to-configuration` holds `/run/nixos/switch-to-configuration.lock` for its whole run, and a watcher armed beside another activation would return the target from that activation's system. So the deployer tries that lock just before it arms, and ends busy when it is held, and tries it once more right before its own switch. The lock is tried and dropped at once, never held, because an activation that starts in the moment it is held dies; the test comes last in each command for that reason. The gate does the same before it arms (`converge-fleet-to-main-by-pull` D16).
- **Bounds**: the deployer's start-up step has the health check's bound and grace, from one setting: it is told to stop after 120 s and killed 60 s later. The deployer's ssh gives up on a target that stays silent after about 70 s.
- **A later hold costs the start-up step**, on purpose: any hold line after the request's own, released or not, keeps an older deploy from setting the start-up system, also when that later deploy looks finished. The stricter rule was kept because the looser one can set the start-up system back to an older deploy's.
- **The start-up step gives way to a later deploy**: a hold counts as finished once its closure is activated (`converge-fleet-to-main-by-pull` D6), but the deployer then still has work: it confirms, reads health and sets the start-up system. A hand deploy may run and finish in between, and the deployer would then set the start-up system to its own, older one. So the start-up step is one command on the target, under the deploy record's lock, that sets the profile and the boot entry only if the host still runs the request's closure and no hold line follows the request's own in the record, released ones included. Active holds alone are not enough, since the hand deploy may already have released its own. When the rule stops the step, the request's outcome says so: the system runs and is healthy, and is not the start-up system because a later deploy took over (task 8.5).
- **Macs**: `darwin-rebuild switch` sets the start-up profile as it activates. Macs are not deployed, and the order for them is settled before `deploysDarwin` is turned on.
- **Alternatives considered**: keeping `boot` before `switch` and removing the boot entry on rollback (a restart ends the watcher that would remove it); a watcher that outlasts a restart (it would have to act before the new system has finished starting).

### D18: The deployer reads the repository through the convergence setting
- **Decided** from the operator's requirement of 2026-12-23 on `converge-fleet-to-main-by-pull`, that the setup also work with a repository that refuses an anonymous read and holds this flake in a subdirectory. Built on 2026-12-23 (task 8.8).
- **Choice**: the deployer takes the repository's address, the directory in it that holds the flake and the host path of a read credential from the one setting that change defines (its D4), where it had a `forge` of its own. It fetches with the credential when the setting names one, evaluates the flake in that directory of the fetched tree, and reads `sops/machines/<machine>/key.json` under that directory.
- **Before it**, read on 2026-12-23: the fetch presented no credential, the flake reference was `git+file://<tree>?rev=<commit>` with no `dir`, and the key file was read from the tree's top.
- **Not part of it**: the credential itself, a secret on cinnabar at the path the setting names, and the deployer's other uses of the repository's top: its `clan vars check`, since clan's command line looks for `vars/` and `sops/` at the top, and its flake references for Macs and for `vanixiets-activate`. Those are steps of a switch of repository, which neither change builds (`converge-fleet-to-main-by-pull` D4). Tried on 2026-12-23: clan's commands fail on a flake in a subdirectory, so there the deployer's check of stored values would refuse; `converge-fleet-to-main-by-pull` task 2.12 is to solve it first.

## Risks / Trade-offs

- [Risk] cinnabar compromise yields root on the targets, and root on a target reads that target's machine key → Mitigation: no session or untrusted code runs there; the keys belong to one account at `0400`; every use is announced; stibnite and blackphos are out of reach; the move to the CAM-112 successor rotates the keys. Until 2026-12-21 the deployer also held an age key that read the targets' machine keys from the repository; it reads no secret now.
- [Risk] `clan vars check` or the update's health pass needs to decrypt an out-of-scope file → Mitigation: task 4.2 tests it on cinnabar before any target trusts the key. If it fails, D7 changes before rollout. Closed on 2026-12-21: the vars check reads cleartext metadata and runs with no age identity, and the deployer no longer runs the update (D7).
- [Risk] A request key in a worker home is used by the agent there (accepted, Q31) → Mitigation: bounded by D4, D6, D9, D10, D11 and D12.
- [Risk] The darwin watcher does not survive `darwin-rebuild`, or launchd restarts it → Mitigation: the watcher removes its own job on every path; task 5.4 confirms it on a no-op deploy (A159).
- [Risk] Evaluation of two deploys exhausts cinnabar's memory beside ntfy and caddy → Mitigation: two slots; magnetite's memory-budget pattern is available if observed peaks warrant it.
- [Risk] A request can redeploy an older merged commit → Mitigation: allowed by design, recorded and announced; refusing downgrades would need the deployed commit, which the deploy record does not carry. Once the release check is on, only an older released commit can be asked for (D16).
- [Risk] The release check is on and the head of `deploy` cannot be verified, so the deployer refuses every deploy → Mitigation: the setting is turned on only after a first release exists; the refusal names `deploy`; the hand deploy under a root key remains.
- [Risk] A release is signed with a steering key that cinnabar's running configuration does not yet list → Mitigation: the pull change's rule for changing a steering key counts cinnabar among the hosts that must have taken the change (D16).
- [Risk] The deployer dies between a healthy result and the start-up step → Accepted as safe and unreported: its system keeps running with the older confirmed system as the start-up system, until the next deploy or release sets one. Nothing announces that state, and a restart in it returns the target to the older confirmed system.
- [Trade-off] darwin targets are gated on `main` only → accepted (A158).
- [Trade-off] session ids are not verified → accepted (Q3).
- [Trade-off] Two provisioning conditionals (`keys = null`, `deployRequestEnrolled = false`) live until the host steps → removed by task 7.1.
- [Known limit, F72] A darwin deploy can fail inside a person's home-manager activation: argentum, 2026-11-18, `Activating sops-nix` → `Bootstrap failed: 5: Input/output error`, because launchd cannot load a per-user agent without that person's console session. It leaves `/etc` and the system profile on the new generation and the running system on the old one.
  - **What the code does today:** `fleet-deploy-request` treats any non-zero exit of `clan machines update` as `failed` (status 6, "the deploy command failed"). It stops the rollback watcher, records the request and posts it at normal priority. This case is therefore never reported as success, provided clan exits non-zero, which it did here.
  - **Gap, closed (Q66, 2026-11-19):** the health check now begins by comparing `readlink -f /run/current-system` on the target with the deployed closure, on both NixOS and darwin. A mismatch ends the request as `unhealthy` (7), with a reason naming both paths, so an activation that exits 0 without switching is never reported as deployed. The deploy record alone is not evidence, because activation writes it before the switch.
  - **Remaining limit:** a darwin target needs its users logged in with a console session for a deploy that changes their agents. Physical presence is not needed: the operator's `clan machines update argentum` at 04:23Z on 2026-11-19 completed remotely (generation 30), with both users holding console sessions. Statuses 6 and 7 send the operator to the machine.
- [Fixed, F83] A request to a sleeping host used to end `unreachable` (5) only after the resolve, the cache check and the vars check: argentum, 2026-11-19 18:36Z, took 133 s against task 6.3's one minute. The deployer now probes `flake.lib.hosts.<name>.targetHost` before evaluating (D9). That address is the single source of every deploy address:
  - darwin machine modules set `clan.core.networking.targetHost` from it;
  - NixOS inventory `deploy.targetHost` reads it;
  - no darwin machine has an inventory `deploy.targetHost`, so manual `clan machines update` keeps its network-peer path (F36).
  - `flake.lib.networkTargetObligations` holds this on every machine check.

## Migration Plan

1. Land the regulators red, then the deployer on cinnabar, the target module, the request credential kind (enrollment off) and the VM test. No host trusts a deployer key while `keys` is null (done in this change's code commit).
2. Deploy cinnabar from stibnite; `fleet-deployer-keys` generates the keys. Commit their public halves to `flake.lib.fleetDeployer.keys` and `sops/users/fleet-deployer`. Create the group and add it to the targets' machine keys and activation vars (D3). Verify that only those files changed (tasks 2.1-2.4).
3. On cinnabar, as the deployer, run the vars check and a target-unreachable dry pass (task 4.2).
4. Generate the request keys (`clan vars generate`) and flip `deployRequestEnrolled`; deploy magnetite, pyrite and stibnite (task 3.3).
5. Deploy each target from stibnite so it trusts the deployer, laptops when awake (task 5.2).
6. Run the integration verification (group 6).

Rollback: setting `keys = null` and redeploying withdraws every target's trust; `clan secrets groups remove-secret fleet-deployers <m>-age.key` and removing the activation vars' group links followed by `clan vars fix` withdraw read access. Each is one revertible commit. Since 2026-12-21 the group reads nothing, so there is no read access left to withdraw.

What remains on 2026-12-23, in order (tasks section 8): the start-up order and the watcher's argument (D17), before any host follows releases by itself; the release check, built switched off (D16); the operator's first release, in `converge-fleet-to-main-by-pull`; the commit that switches the check on, on his word; and, whenever he says so, the deletion of the unused age identities.

## Open Questions

1. World-assumption numbers A155-A159 follow A154 (`diagram-fleet-topology`). A concurrent change claiming the same numbers is reconciled at archive.
2. The `world-assumptions` MODIFIED delta copies the designation table at `main@origin` `82010ba4`; other in-flight changes modify the same table, and their rows are merged at archive.
3. Answered on 2026-11-18: a failing `fleet-deployer-keycheck` raised no alert. #4042 adds it to cinnabar's `notifiedUnits`.

## Gate 1 modality verdicts

This table is the pre-apply spec-and-feature alignment record.
The repository has no BDD runner and no `.feature` file, so no row routes to a Gherkin scenario. Each requirement is witnessed by one of:
- a build gate: `nix eval`, `nix build`, a fleet obligation on the machine checks, the fixture checks, or the correspondence check;
- the on-demand VM test;
- a smoke observation on a deployed host, recorded in `verify.md`.

The operator approved this table on 2026-11-18 (Q33). It was revised the same day for Q30-Q32 (derived targets, role policy, `fleet-deploy` topic) and for the implementation's check names; the revision changes witnesses, not modalities.

Revised on 2026-12-23. It adds, below the rows of 2026-11-18, one row for each requirement that day added or restated, and corrects two rows that named a witness their requirement no longer has: since 2026-12-21 the deployer reads no secret file, so task 2.2's decrypt test witnesses neither `secret-custody` row. Added: "The deployer deploys only what the operator has released", "A deploy is refused unless the newest release contains its commit", "A deployed system becomes the start-up system only after the target is confirmed" and "The correspondence check compares each vars file's recipients with its reading machine's key". Restated, and split where one requirement held several behaviours: "The deployer activates the commit's system on the commit's own target without uploading a secret" (now activating before anything is made the start-up system), from which "The deployer takes its target from the deployed commit", "A Mac is refused while the deployer does not deploy Macs", "The deployer refuses a target that does not hold the commit's machine key" and "No command the deployer starts holds an age identity or an agent" were split with their behaviour unchanged; and "The target arms its own rollback before the deploy" (now passing the watcher the system to return to), from which "The rollback watcher returns the target to the system it was armed with", "A darwin target declares the watcher's job in the system domain" and "The deployer confirms the watcher and reports a rollback only after reading it" were split. The collective row for the interface capability still stands for every requirement that has no row of its own. The rows added here are not yet approved by the operator.

Amended on 2026-12-23, after a model of the design found orders of events that broke it (D17). Added: "The deployer activates only under its own running watcher" and "A watcher unit that ended failed is reported before the deploy". Restated: "The target arms its own rollback before the deploy" (the arming command reads both systems on the target, and stops no watcher), and "The rollback watcher returns the target to the system it was armed with", now "The rollback watcher returns the target to the systems it was armed with" (the running system and the start-up system, separately). Their rows below are changed to match, and none is yet approved by the operator.

Amended once more on 2026-12-23. Added: "The start-up step gives way to a later deploy", with a planned witness in task 8.5. "The deployer activates only under its own running watcher" is restated and renamed "The deployer activates only under its own running watcher and its own active hold".

Amended a third time on 2026-12-23. "The target arms its own rollback before the deploy" is restated again: the arming command takes the deploy record's lock and requires the request's own hold to be active. Its witness is planned in task 8.6, and the restatement is not approved by the operator.

Amended a fourth time on 2026-12-23, after the operator's requirement that the setup also work with a repository that refuses an anonymous read and holds this flake in a subdirectory. Added: "The deployer takes the source from the convergence setting", with a planned witness in task 8.8. It is not approved by the operator.

Amended a fifth time on 2026-12-23, after the runtime runs. Added: "The deployer arms and switches only while no other activation runs". Tasks 8.5, 8.6 and 8.7 were ticked that day, and the witness column of their rows was brought up to date: "at `45cb7e4d`" is the run of thirteen checks on pyrite and of `vmTests.x86_64-linux.fleet-deployer` there, 193.5 s of script (#5396).

Amended a sixth time on 2026-12-23, after one run at the tip of this change and of `converge-fleet-to-main-by-pull`: tasks 8.3 and 8.8 were ticked and their rows' witnesses brought up to date. The change that switches the release check on is prepared and tested (task 8.4).

The operator approved the release rules on 2026-12-23: at 16:31 he agreed in general and added the source requirement, and at 19:30 he approved the rules (`converge-fleet-to-main-by-pull`, `design.md` §Gate 1 modality verdicts, which lists what he approved). The rows above that carry those rules are approved: a deploy becomes the start-up system only once confirmed, a bad deploy undoes itself, and the source as a setting. The statements in the amendment lines that a row was not approved were true when written. Not covered, and still asked at its own time: a deploy, a key, deleting the deployer's age identities, and switching the deployer's release check on. A deploy, too, rests on the operator's word for it, given each time; an approval to merge is not one.

| Requirement | Capability | Stratum | Modality | Witness |
|---|---|---|---|---|
| A requester can have a host redeployed at a merged commit and learn the outcome | `fleet-deploy-delegation` | behavioral | VM test and smoke | tasks 4.3, 5.1, 6.1, 6.2, 6.3 |
| Only merged commits are deployed | `fleet-deploy-delegation` | behavioral | build gate (fixture check), VM test and smoke | tasks 1.2, 4.1, 4.3, 6.4 |
| A requester deploys only the hosts allowed to them | `fleet-deploy-delegation` | behavioral | build gate (fixture checks, policy judge) and smoke | tasks 1.1, 1.2, 3.1, 6.4 |
| Every deploy request is recorded and announced | `fleet-deploy-delegation` | behavioral | VM test and smoke | tasks 4.3, 4.4, 6.1, 6.4 |
| Two deploys of the same host never overlap | `fleet-deploy-delegation` | behavioral | VM test | task 4.3 |
| A sleeping or unreachable host is reported without a deploy | `fleet-deploy-delegation` | behavioral | VM test and smoke | tasks 4.3, 6.3 |
| A host that stops answering after a deploy returns to its previous configuration | `fleet-deploy-delegation` | behavioral | VM test and smoke | tasks 5.3, 5.4, 6.5; the darwin "cut connection" scenario is accepted from 5.4's exercise plus the VM test, because cutting a laptop's connection on purpose is not worth the disruption |
| stibnite and blackphos are never deployed by the deployer | `fleet-deploy-delegation` | behavioral | build gate (obligation, fixture checks, correspondence check) and smoke | tasks 1.1, 1.2, 1.3, 2.2, 6.4 |
| A disabled host is never deployed by the deployer | `fleet-deploy-delegation` | behavioral | build gate (policy judge, obligation, fixture check) | tasks 1.1, 5.1 |
| Each `fleet-deploy-delegation-interface` requirement | `fleet-deploy-delegation-interface` | interface | build gate and VM test | tasks 1.1-1.4, 2.1-2.4, 3.1-3.3, 4.1-4.4, 5.1-5.3 |
| The deployer reads only the machine keys of the hosts it deploys | `secret-custody` | behavioral | build gate (correspondence check) | task 1.3 and the correspondence check's cases that fail any secret naming the deployer's group, user or age key. Since 2026-12-21 the requirement under this name is that the deployer reads no secret file |
| The operator identity can read every secret file (modified: the deployer's key recovers no machine key) | `secret-custody` | behavioral | build gate (correspondence check) | task 1.3 |
| The correspondence check compares user anchors and clan user keys with login keys (modified) and compares the deployer's reach with the deploy targets | `secret-custody-interface` | interface | build gate (correspondence check, mutants) | tasks 1.3, 2.2 |
| A155-A159 | `world-assumptions` | world | monitoring (violation scenarios) | A155 by 2.2's decrypt test and review of clan-core's sops backend at each clan-core bump; A156 by 4.2 at each clan-core bump; A157 by 6.3 and the `unreachable` outcomes in `requests.jsonl`; A158 by review of `modules/nixos/nixbot.nix` when its darwin builds change; A159 by 5.3 (NixOS) and 5.4 (darwin) |
| Grounded vocabulary for behavioral requirements (modified: eleven rows, from `deployer` to `rollback`) | `world-assumptions` | world | designation lint (verify §8) | `verify.md` §8 |
| The deployer deploys only what the operator has released | `fleet-deploy-delegation` | behavioral | build gate (fixture check) and operator procedure | existing: `checks.x86_64-linux.fleet-deploy-request`'s release cases and their mutants, among thirteen checks in one run on 2026-12-23 at the tip of both changes, task 8.3; planned: task 8.4 (the operator has it switched on after his first release) |
| A deploy is refused unless the newest release contains its commit | `fleet-deploy-delegation-interface` | interface | build gate (`fleet-deploy-request`) | existing: `checks.x86_64-linux.fleet-deploy-request` in that run, task 8.3; the change that switches it on, `vmTests.x86_64-linux.fleet-deployer` with the check on, 206.1 s of script, task 8.4's note |
| The deployer takes the source from the convergence setting | `fleet-deploy-delegation-interface` | interface | build gate (`fleet-deploy-request`) | existing: `checks.x86_64-linux.fleet-deploy-request` in that run, and `vmTests.x86_64-linux.fleet-deployer` with 197.5 s of script, task 8.8 |
| The deployer activates the commit's system on the commit's own target without uploading a secret | `fleet-deploy-delegation-interface` | interface | build gate (`fleet-deploy-request`) and VM test | existing: the VM test's deploy with no age identity on the deployer, task 8.1; activation with `test`, at `45cb7e4d`, task 8.5 |
| A deployed system becomes the start-up system only after the target is confirmed | `fleet-deploy-delegation-interface` | interface | build gate (`fleet-deploy-request`) and VM test | existing: `fleet-deploy-request` and the VM test, at `45cb7e4d`, task 8.5 |
| The start-up step gives way to a later deploy | `fleet-deploy-delegation-interface` | interface | build gate (`fleet-deploy-request`) | existing: a later hold line, released or not, and a host that no longer runs the request's closure, with a mutant for each, at `45cb7e4d`, task 8.5 |
| The deployer arms and switches only while no other activation runs | `fleet-deploy-delegation-interface` | interface | build gate (`fleet-deploy-request`) | existing: `checks.x86_64-linux.fleet-deploy-request` at `45cb7e4d`, built on pyrite, task 8.5 |
| The deployer takes its target from the deployed commit; A Mac is refused while the deployer does not deploy Macs; The deployer refuses a target that does not hold the commit's machine key; No command the deployer starts holds an age identity or an agent | `fleet-deploy-delegation-interface` | interface | build gate (`fleet-deploy-request`) and VM test | existing: each keeps the scenario it had inside the requirement it was split from, task 8.1 |
| The target arms its own rollback before the deploy | `fleet-deploy-delegation-interface` | interface | build gate (`fleet-deploy-request`, `fleet-deploy-watch`) and VM test | existing: the arming, tasks 4.3, 5.3, 5.4; the arming command reading the running system and the start-up system on the target under the request's own active hold, at `45cb7e4d`, task 8.6 |
| The rollback watcher returns the target to the systems it was armed with | `fleet-deploy-delegation-interface` | interface | build gate (`fleet-deploy-watch`) and VM test | existing: the VM test's rollback case, tasks 4.3, 5.3; the two systems returned separately, at `45cb7e4d`, task 8.6 |
| The deployer activates only under its own running watcher and its own active hold | `fleet-deploy-delegation-interface` | interface | build gate (`fleet-deploy-request`) and VM test | existing: a target restarted between the arming and the activation, and a hold released on the host before the activation, at `45cb7e4d`, task 8.5 |
| A watcher unit that ended failed is reported before the deploy | `fleet-deploy-delegation-interface` | interface | build gate (`fleet-deploy-request`) | existing: `fleet-deploy-request`, at `45cb7e4d`, task 8.7 |
| A darwin target declares the watcher's job in the system domain; The deployer confirms the watcher and reports a rollback only after reading it | `fleet-deploy-delegation-interface` | interface | build gate and VM test | existing: each keeps the scenario it had inside the requirement it was split from, tasks 4.3, 5.3, 5.4; the second confirming through the watcher's `--confirm`, at `45cb7e4d`, task 8.5 |
| The correspondence check compares each vars file's recipients with its reading machine's key | `secret-custody-interface` | interface | build gate (correspondence check, mutants) | existing: `checks.x86_64-linux.sops-correspondence` with its mutants `machine-key-dropped` and `non-target-key-dropped`, built on magnetite on 2026-12-22 (`converge-fleet-to-main-by-pull` task 2.10) |
