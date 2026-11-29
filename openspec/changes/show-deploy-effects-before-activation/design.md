## Context

`clan-update-ask` landed on `main` on 2026-11-28 (PR 4565, `1f8245515bf2`).
It is `pkgs/by-name/clan-update-ask`, a `writeShellApplication` over `clan-update-ask.sh` (58 lines), exposed as `.#clan-update-ask` by `modules/apps/clan-update-ask.nix` and run by `just host update-ask <host>` from `origin/main`.
What it does today, in order:
1. clones the repository with `git clone --shared` at `origin/main` into a temporary directory removed on exit, sets `CLAN_NO_COMMIT=1`, and passes the clone as `--flake` to every clan command;
2. evaluates `lib.hosts.<host>`'s `deployUser`, `fqdn` and `class` from the clone, and stops if `clan vars check` fails;
3. for the local host, builds with `clan machines build` and runs `dix diff` locally; for another host, evaluates the toplevel's `drvPath` locally with the declared stock `nix`, builds it on the target with `nix build --eval-store auto --store ssh-ng://<user>@<fqdn> '<drv>^*'`, and runs `dix diff` there, or `nix store diff-closures` where the target has no dix;
4. asks `Activate <host>? [y/N]`, and on `y` runs `clan machines update` with the build host set to the target, then warns if the clone's status is not empty.

`reduce-justfile-to-entry-points` takes this package as the prototype of its recipe-package rules and seeds this change (its design D13).
Its rules bind this change: logic in `pkgs/by-name/<name>` with every local command declared, `writers.writePython3Bin` with tests for logic that parses JSON or runs past about a page, and a check where behaviour can go wrong (its D2); the recipe runs the package from `origin/main`, so a change to the package is tried with `nix run .#clan-update-ask` until it lands (its D3); clan acts on a throwaway clone, remote work runs on the target, and commands run on the target are checked with a declared fallback or a named failure (its D12).

What the hosts offer, read at the revisions `flake.lock` pins:
- sops-nix (`d5abe5e5`) writes each system's secrets as a manifest, a store path named `manifest.json` (and `manifest-for-users.json` for `neededForUsers` secrets on NixOS), whose `secrets` list carries each secret's `name`, `path`, `owner`, `uid`, `group`, `gid` and `mode`; it is exposed as `config.system.build.sops-nix-manifest` on NixOS and nix-darwin and `sops-nix-users-manifest` on NixOS (`modules/sops/manifest-for.nix`, `modules/sops/default.nix:568`, `modules/sops/secrets-for-users/default.nix:87`, `modules/nix-darwin/default.nix:415`).
- clan-core (`78d5de23`) maps every secret vars file to a sops-nix secret, except files `neededFor` `activation` or `partitioning`, which it uploads to `/var/lib/sops-nix/activation/` or `/run/partitioning-secrets/` outside the manifest (`nixosModules/clanCore/vars/secret/sops/default.nix:29-38`).
- Every NixOS host activates secrets through the `setupSecrets` activation script, not systemd (`modules/system/hm-sops-bridge.nix`, measured 2026-09-18).
- nixpkgs (`2074cc67`): `switch-to-configuration dry-activate` prints `would stop`, `would NOT restart`, `would reload`, `would restart` and `would start` lines, for system and user units, and changes nothing (`pkgs/by-name/sw/switch-to-configuration-ng/src/main.rs:1505-1520,1753`). A toplevel holds `kernel`, `initrd` (symlinks) and `kernel-params` (`nixos/modules/system/boot/kernel.nix:407-416`), and its `bin/switch-to-configuration` wrapper sets `INSTALL_BOOTLOADER` to the bootloader installer (`nixos/modules/system/activation/switchable-system.nix:59`).
- nix-darwin (`663d8b96`) has no dry activation. `darwin-rebuild check` runs the whole activation without setting the system profile, because `activate` starts with `env -i` and drops `checkActivation` (world assumption A373, observed on stibnite 2026-11-27). Activation's launchd step copies and reloads each job plist that differs from the installed one, and unloads each job the running system had and the new one lacks (`modules/system/launchd.nix:18-50,101-160`).
- The host registry records `primaryUser`: null for a shared server (cinnabar, electrum, galena, magnetite, scheelite), a person for pyrite and the Macs. Every NixOS host is deployed as `root`; the Macs as a non-root account (`cameron` on argentum and rosegold, `crs58` on blackphos and stibnite).
- nixbot (`Mic92/nixbot` `b0472661`) on magnetite serves `/api/queue`, the running and pending builds, on `/run/nixbot/web.sock` (`nixbot/web/api_routes.py:323-327`), runs each evaluation in a delegated cgroup leaf of `nixbot.service` (`modules/nixos/nixbot.nix`), and keeps one long-running `niks3 push --stdin` child per uploader (`nixbot/upload.py:9,283`).

Stakeholders: the operator, who answers the prompt; agent sessions, which run `just host update-ask` and should not pass a hard stop with a habitual `y`; the people whose Macs are updated.

## Goals / Non-Goals

**Goals:**
- Before the question, show what activation would do to the host: secrets, services, boot, accounts, and on magnetite whether CI is working.
- Make the changes that land at once and are hard to undo on a host nobody sits at need a deliberate answer.
- Take every reading where the build already runs, from the same clone, with nothing changed on the host before the answer.

**Non-Goals:**
- Predicting what activation then does beyond these readings, or whether it succeeds.
- Changing `clan machines update`, the build path, or the closure diff.
- A dry run of darwin activation: nix-darwin has none, and `darwin-rebuild check` activates.
- Secrets clan uploads outside sops-nix's manifest; rollback; deploys by any other path (`delegate-fleet-deploys`, `converge-fleet-to-main-by-pull`, `just activate`).

## Decisions

### D1: Evaluate in the clone, read on the target, in one collector run

- **Choice**: Everything the tool learns about the new configuration comes from one `nix eval --json` over the clone (deploy user, fqdn, class, `primaryUser`, whether the new configuration enables `services.nixbot`, the declared users and groups, and the new system's evaluated manifest paths), beside the existing `drvPath` evaluation with the declared stock `nix`. Everything it learns about the host comes from one collector script sent over ssh as the deploy user (`ssh <user>@<fqdn> sh -s -- <new>`), run after the build and before the closure diff's prompt; for the local host the script runs over ssh to `<user>@localhost`, so it reads with the same rights the update uses. The collector only reads; it prints each reading as a delimited section, and the comparison happens locally.
- **Rationale**: the build already runs on the target (`reduce-justfile-to-entry-points` D12 item 5: 24 s against 15 minutes for magnetite when built here); the new system's store paths exist only there; reading there keeps one connection and no copying. Comparing locally keeps all logic in the package, where the check reaches it.
- **Alternatives considered**: copying the new closure back to compare here (the 15-minute path D12 rejected); comparing on the target (logic outside `runtimeInputs`, unchecked); evaluating the running revision too (the running system's revision is not recorded, and its store paths are on the host already).
- **Boundary**: source-versus-delivered: the running system is what was delivered, read from the host; the new system is the clone's source, built on the host.

### D2: The secrets manifest diff

- **Choice**: For each system, the collector finds in the closure (`nix-store -qR`) the store paths named `manifest.json` and `manifest-for-users.json` whose JSON has a `secrets` list and `secretsMountPoint`, and prints them. For the new system the found paths must equal the evaluated `sops-nix-manifest` and `sops-nix-users-manifest`; a mismatch, or more than one candidate in the running system, is a failed reading (D10). Secrets are keyed by `name`; each line shows `path`, owner (or uid), group (or gid) and `mode`, marked new, removed, changed or unchanged (unchanged secrets are counted, not listed). A secret in both systems whose owner or mode differs is a hard stop.
- **Rationale**: the running revision is not evaluated (D1), so its manifest is found the same way as the new one, and the new system's evaluated path proves on every run that the search finds the right file.
- **Alternatives considered**: parsing the `sops-install-secrets <manifest>` line out of each system's `activate` script (depends on the activation mode; the fleet is on the activation script today, but `sops.useSystemdActivation` would move it into a unit); reading `/run/secrets.d` on the host (shows installed files, not what the new system declares).
- **Boundary**: vendored-versus-first-party: the manifest format is sops-nix's; a sops-nix bump that renames it fails the reading loudly rather than printing an empty diff.

### D3: Unit actions on NixOS

- **Choice**: The collector runs `<new>/bin/switch-to-configuration dry-activate` as the deploy user (root on every NixOS host) and prints its output; the tool prints the stop, start, restart and reload lists, system units and user units apart, and the units dry activation would not restart. A non-zero exit is a failed reading.
- **Rationale**: dry activation is the activation program's own prediction, from the same unit comparison a switch makes.
- **Alternatives considered**: diffing the two systems' unit files here (re-implements switch-to-configuration's restart rules, which `X-Restart-Triggers`, `restartIfChanged` and socket activation make large).
- **Boundary**: vendored-versus-first-party: the output format is nixpkgs'; an unparsed line is printed verbatim and counts as a failed reading.

### D4: What darwin shows instead

- **Choice**: On darwin the tool never runs `darwin-rebuild check` or `activate` (A373). It shows, from the closures alone: the launchd jobs activation would create (in the new system's `Library/LaunchDaemons`, `Library/LaunchAgents` or `user/Library/LaunchAgents` and not the running system's), reload (in both, with different content) or remove (in the running system only). It also shows the secrets manifest diff and the accounts as on NixOS, says that the boot reading does not apply, and says that the other activation steps (defaults, Homebrew, applications, `/etc`) are shown only by the closure diff.
- **Rationale**: nix-darwin has no dry activation, and the one command named like one changes the host. The launchd step is the part of darwin activation that starts and stops services, and its decision is a file comparison the tool can repeat.
- **Alternatives considered**: comparing with the installed plists under `/Library` and `~<primaryUser>/Library`, as activation does (reading another account's `~/Library` needs that account's rights, and the deploy account is not the primary user on argentum or rosegold); running activation's checks only (no entry point runs them alone at this revision).
- **Boundary**: source-versus-delivered: a plist edited by hand after the last activation is outside what the closure comparison sees.

### D5: Boot artefacts on NixOS

- **Choice**: The collector prints, for the running and the new system, the resolved `kernel` and `initrd`, the content of `kernel-params`, and the `INSTALL_BOOTLOADER` value of `bin/switch-to-configuration`; the tool prints each as equal or changed, with both values when changed. When `/run/booted-system`'s kernel differs from `/run/current-system`'s, it also says a reboot is already pending.
- **Rationale**: these four files are what a NixOS toplevel hands the bootloader; the installer path changes whenever the installer or anything it references changes, so the line reads "bootloader installer changed", not "bootloader changed".
- **Alternatives considered**: comparing `boot.json` (bootspec carries kernel, initrd and parameters but not the installer).

### D6: A server, for the kernel hard stop

- **Choice**: A server is a NixOS host whose registry `primaryUser` is null. A changed kernel on a server is a hard stop.
- **Rationale**: the registry already draws this line (the deployer's role policy reads it), and a server runs shared services nobody watches during a reboot; pyrite, a person's NixOS laptop, is rebooted by that person.
- **Alternatives considered**: a list of server names in the package (a second record of a host fact, against `fleet-host-registry`'s "Each fact about a fleet host is recorded once"); `cloud != null` (selects the same hosts today, but records where a host runs, not whether a person uses it, so a server at home would be missed).

### D7: Accounts

- **Choice**: Declared accounts come from the clone's evaluation: on NixOS `users.users` (name, uid, group) and `users.groups` (name, gid); on darwin the names in `users.knownUsers` and `users.knownGroups` with their `uid` and `gid`. Host accounts come from `getent passwd` and `getent group` on NixOS, and `dscl . -list /Users UniqueID` and `dscl . -list /Groups PrimaryGroupID` on darwin. The tool prints each declared account the host lacks, each whose uid or gid differs from the host's, and each whose uid or gid the host gives to another name, naming both. A declared account with a null uid that the host lacks is printed as new with its uid left to activation.
- **Rationale**: the comparison that matters is against the host, because activation applies declared ids to the host's accounts; `darwin-account-uid-agreement` stops a darwin activation on an attached account's uid disagreement, and this reading shows it, and the NixOS cases, before the question.
- **Alternatives considered**: comparing the two systems' declared accounts only (misses collisions with accounts made by hand or by an earlier configuration).

### D8: Python package, pure comparison, collector as data

- **Choice**: `pkgs/by-name/clan-update-ask` becomes `writers.writePython3Bin`, wrapped with `clan`, `git`, stock `nix`, `dix` and `openssh` on `PATH`, as `comment-gate` is wrapped. The comparison is pure functions from the readings' text to findings (lines and hard stops), with `test_clan_update_ask.py` and fixtures beside it. The collector is a POSIX `sh` file in the package, sent on stdin; it checks each command it runs with `command -v` and prints a named missing-command section instead of failing silently. The dix fallback stays.
- **Rationale**: `reduce-justfile-to-entry-points` D2 puts logic that parses JSON and runs past a page in Python with tests; the readings are JSON manifests, dry-activation output and account tables.
- **Alternatives considered**: a shell runner calling a Python comparator (two languages for one tool); `jq` in shell (the comparison and the hard-stop rule would be untestable without stubbing ssh).

### D9: CI idle on magnetite

- **Choice**: When the new configuration enables `services.nixbot` (magnetite today), the collector also prints `curl --unix-socket /run/nixbot/web.sock http://localhost/api/queue` and the command lines of the processes in `nixbot.service`'s cgroup tree other than its main process and any `niks3 push --stdin`. The tool prints the running and queued builds and every other process (evaluations, builds, effects, scheduled effects) as CI work, or "CI idle". Busy CI is not a hard stop; the prompt says CI is busy.
- **Rationale**: an activation that restarts `nixbot.service` or the nix daemon kills an evaluation in flight; the queue shows builds waiting to start; the process tree catches effects, which run after a build's builds and on schedules. The uploader worker runs permanently, so counting it would report CI busy always.
- **Alternatives considered**: the queue alone (misses scheduled effects and effects in progress after a build is marked done); keying on the host name (a second host list; the evaluated option follows nixbot if it moves).

### D10: Hard stops and the answer

- **Choice**: The hard stops are: a secret whose owner or mode changes (D2), a changed kernel on a server (D6), and a reading that failed or could not be taken (a missing command, an unparsed line, a manifest not found). With none, the prompt stays `Activate <host>? [y/N]`. With any, the tool lists them and asks `Type <host> to activate:`; only the exact host name activates, and any other answer, `y` included, or end of input, leaves the host unchanged and names each hard stop. A decline exits 0, as today.
- **Rationale**: a changed owner or mode locks a service out of its secret at activation; a changed kernel on a server is booted at the server's next reboot, planned or not, with nobody at it; a failed reading means the tool does not know. A habitual or piped `y` does not pass a hard stop; an agent can still type the name, but only by naming the host after the hard stop is printed.
- **Alternatives considered**: refusing outright (blocks an urgent fix whose kernel change is intended); a `--force` flag (an agent passes it as easily as `y`).

## World assumptions

The readings rely on these facts of pinned vendored software; each is void when its violation is observed, and a version bump moves them without notice, so each is a candidate row for a `world-assumptions` delta (Q9):
- sops-nix names a system's manifests `manifest.json` and `manifest-for-users.json` and records each secret's owner, group and mode in them (`d5abe5e5`). Void when the new system's evaluated manifest path is not found in its closure by that name.
- `switch-to-configuration dry-activate` changes nothing and prints its unit lists in the `would <verb> the following [user ]units:` form (nixpkgs `2074cc67`). Void when dry activation changes a unit's state or prints a line the tool does not parse.
- nix-darwin activation reloads a job whose plist differs and unloads a job the new system lacks (`663d8b96`). Void when a darwin activation starts, reloads or stops a job the prediction did not list.
- nixbot keeps exactly one permanent `niks3 push --stdin` child per uploader and runs evaluations, builds and effects inside `nixbot.service`'s cgroup (`b0472661`). Void when an idle magnetite shows another permanent process, or CI work runs outside the cgroup.

## Risks / Trade-offs

- [Risk] Dry activation takes the switch lock and runs the activation snippets that support dry activation → Mitigation: that is upstream's contract for `dry-activate`; the tool runs it once, before the question, and the update afterwards is the only switch.
- [Risk] The manifest search finds a package's unrelated `manifest.json` in the running closure → Mitigation: candidates must carry `secrets` and `secretsMountPoint`; more than one candidate is a failed reading, so a hard stop, not a wrong diff.
- [Risk] `/api/queue` filters to the repositories an anonymous request may see → Mitigation: the process tree does not filter; the queue only adds builds not yet started (Q7).
- [Risk] A reading that always fails on one host makes every update of it a typed-name update → Mitigation: the failure names its cause (a missing command, a format change), which is fixed in the collector or the host's packages, not by weakening the rule.
- [Trade-off] An update takes longer: one more evaluation in the clone, one dry activation, a few reads over ssh. Accepted: the build on the target dominates, and the readings replace looking at the host after the fact.
- [Trade-off] Darwin shows less than NixOS. Accepted: nix-darwin offers no prediction beyond file comparison, and the one check command activates.

## Migration Plan

1. Write the comparison with fixtures and its check, red first (a mutant per hard stop), then the collector and the runner.
2. Try the package from the working copy with `nix run .#clan-update-ask -- <host>`, since the recipe runs `origin/main`: answer no on cinnabar, magnetite (CI busy and idle) and stibnite, then one real update each of cinnabar and magnetite and of one Mac, reading every alert posted since each deploy started.
3. Land it; `just host update-ask` runs it from then on. Rollback is reverting the package commit; no host state changes.

## Open Questions

Each has a recommendation; none blocks writing the comparison and its check.

- Q1. Is a group change on a secret a hard stop too? Recommendation: yes when the secret's mode grants group read, because a service reading through its group is locked out exactly as by an owner change; otherwise show it only. This widens the seed's "owner or mode".
- Q2. Which boot changes are hard stops on a server: the kernel only, or also the initrd and kernel parameters? Recommendation: the kernel only; the initrd changes with ordinary userland updates (systemd, the initrd's tools), so including it would make most updates typed-name updates. Parameters are shown.
- Q3. Compare boot artefacts against the current or the booted system? Recommendation: the current system for equality, plus the pending-reboot line when the booted kernel differs (D5).
- Q4. A failed reading: hard stop, or abort? Recommendation: hard stop (D10), so an urgent fix can still go out by typing the name, with the failure on screen.
- Q5. Should the tool also show accounts that the running system declares and the new one drops? Recommendation: not in this change; it needs the running revision's evaluation, which D1 avoids. Record it as a known gap in the capability's trust boundary.
- Q6. Find the running system's manifest by name in its closure, or by parsing its activation script? Recommendation: by name, checked against the evaluated new path on every run (D2).
- Q7. CI on magnetite: queue, process tree, or both? Recommendation: both; the process tree decides "busy", the queue adds what is waiting. Check on magnetite whether an anonymous `/api/queue` over the socket lists this repository's builds before relying on it.
- Q8. Is busy CI a hard stop? Recommendation: no, as the seed has it; the prompt says CI is busy and the operator decides.
- Q9. Add the four world assumptions above as a `world-assumptions` delta in this change? Recommendation: yes, numbered after the highest on `main` at apply, each with its violation scenario, so a bump of sops-nix, nixpkgs, nix-darwin or nixbot is checked against them at the change's close-out.
- Q10. Exit status when a hard stop is refused? Recommendation: 0, as for any decline today; an agent reads the printed hard stops, not the status.
