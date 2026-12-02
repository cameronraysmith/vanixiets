# darwin-test-account Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make stibnite's `runner` a declared, unprivileged test account with its own standalone home, a shell that strips stibnite's system contributions and reports the rest, and resets that only it can run while logged out.

**Architecture:** A relation `flake.fleet.hosts.<host>.testAccounts.<account>` feeds a darwin aspect `test-accounts` (account, admin removal, uid comparison, SecureToken warning, obligation); `flake.users.runner` gives the standalone home through the existing `homeConfigurations` path; two packages, `test-account-shell` and `test-account-reset`, read `flake.lib.testAccounts`, `flake.lib.testAccountConfounders` and `flake.testAccountAppResets`.

**Tech Stack:** Nix flake-parts modules (import-tree), nix-darwin `594c680c` (`modules/users/`), home-manager `54f903fd`, sops-nix, macOS `dscl`, `dseditgroup`, `dsmemberutil`, `sysadminctl`, `defaults`, `security`, `tccutil`, `plutil`, zsh.

**Spec:** `openspec/changes/darwin-test-account/{design.md,specs/darwin-test-account/spec.md,specs/darwin-test-account-interface/spec.md,specs/world-assumptions/spec.md}`; tasks in `tasks.md`.

## Global Constraints

- No change to any person's home, any attachment, or any host but stibnite; drv-diff allow-list in task 6.3.
- runner is never an attachment; nothing writes `home-manager.users.runner`.
- No module declares `users.groups.admin`; the removal is the postActivation snippet only.
- The SecureToken removal is an operator action; nothing automates it.
- Programs are packages with apps; recipes are one line each (`checks/justfile-entry-points.nix`).
- Every new package and check has size-class entries on `x86_64-linux` and `aarch64-darwin`, or a `meta.platforms` restriction to darwin.
- `git add` new files before evaluating.
- Nothing touches runner's account before the keyboard-mapping test on it has ended.

## Grounding of vendored consumers

- nix-darwin `594c680c` `modules/users/default.nix`: creation argv `sysadminctl -addUser <name> -UID <uid> -GID <gid> -fullName <description> -home <home> -shell <shell>`; existing-account updates `dscl . -create /Users/<name> PrimaryGroupID|RealName|UserShell`; uid mismatch prints `warning: existing user '<name>' has unexpected uid <u>, skipping...`.
- Nix installer `/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh`: honours a preset `NIX_SSL_CERT_FILE`, else prefers `/etc/ssl/certs/ca-certificates.crt` (nix-darwin's on stibnite).
- nix-darwin `/etc/zshenv`: body under `[[ -o rcs && -o global_rcs ]]` (probe in A555).

## Review Focus

1. The reset program's refusals: a reset that runs as crs58 or while runner is logged in would destroy the wrong state. Task 5.3's stubbed cases.
2. The relation's `apply`: an attachment and a test account with the same name would put runner back under the integration. Task 2.1.
3. The admin removal running on the right account only. Task 2.3's text and task 7.2's read-back.
4. Canary values: no real credential enters runner's secret file. Task 3.3.

---

### Task 1: Evidence (tasks.md 1)

**Files:** none in the repository; outputs under `/tmp/darwin-test-account/<date>/`.

- [ ] **Step 1:** Confirm with the person steering that the keyboard test on runner has ended.
- [ ] **Step 2:** Run the read-only commands of tasks.md 1.1; save outputs.
- [ ] **Step 3:** Run `just nix drv-diff` baseline at the parent; save.

### Task 2: Relation and aspect (tasks.md 2)

**Files:** create `modules/lib/test-accounts.nix`, `modules/darwin/test-accounts.nix`; modify `modules/darwin/darwin-workstation.nix`, `modules/system/deploy-record.nix`, `modules/system/home-manager-integration.nix`, `modules/checks/darwin-uid-preflight.nix`.

- [ ] **Step 1:** Write the relation module, mirroring `modules/lib/host-users.nix`'s `hostUsersModule` merge; the `apply` reads `host.class`, `host.users`, `flake.users` and `flake.lib.machineSystems`.
- [ ] **Step 2:** Run the four throwaway evaluations; expected: four distinct messages.
- [ ] **Step 3:** Write the aspect (account, knownUsers); import it from `darwin-workstation`.
- [ ] **Step 4:** Add the admin-removal snippet (`dseditgroup -o checkmember` exit status) and `activationOrder.testAccounts = 1505`.
- [ ] **Step 5:** Add the internal option `home-manager-integration.recordedUids` (attachments by default), render `uidPreflight` from it, add runner from the aspect; make `darwin-uid-preflight` iterate `recordedUids`; build it.
- [ ] **Step 6:** Add the SecureToken warning; run it under a stub.
- [ ] **Step 7:** Commit: `feat(darwin): declare stibnite's test account and remove its administrator rights`.

### Task 3: Home record and secrets (tasks.md 3)

**Files:** create `modules/home/users/runner/{meta.nix,default.nix,mac-defaults.nix}`, `secrets/home-manager/users/runner/secrets.yaml`; modify `.sops.yaml`, `modules/checks/sops-correspondence.nix`, `modules/checks/structure/flake-shape.nix`, `modules/checks/home.nix`, `modules/home/users/lib.nix` (description only).

- [ ] **Step 1:** Operator makes runner's key (tasks.md 3.1).
- [ ] **Step 2:** Write the record; `aggregates = config.flake.lib.defaultAggregates ++ [ config.flake.modules.homeManager.mac-defaults ]`; content sets `deploysWithoutScreenSession = true` and the four secrets.
- [ ] **Step 3:** Add the anchor, rule and `userAnchors.runner-user`; `sops` the file with the four canary values.
- [ ] **Step 4:** Update the 21-name pin and `home-manager-runner`'s size class; build the home and the correspondence check.
- [ ] **Step 5:** Commit: `feat(home): give the test account its own standalone home and canary secrets`.

### Task 4: Inventory and shell (tasks.md 4)

**Files:** create `modules/lib/test-account-confounders.nix`, `pkgs/by-name/test-account-shell/{package.nix,test-account-shell.sh}`, `modules/apps/test-account-shell.nix`; modify `justfiles/host.just`.

- [ ] **Step 1:** Write the 22 entries with probes (`nix config show substituters trusted-substituters builders`, `nix --version` of both Nixes, `hidutil property --get UserKeyMapping`, `scutil --dns`, `ls /Library/LaunchAgents`, …).
- [ ] **Step 2:** Write the package: identity refusal from a baked JSON of `flake.lib.testAccounts`, then the `env -i … /bin/zsh -d` exec; `--report` iterates a baked JSON of the inventory.
- [ ] **Step 3:** Package check: stubbed `id` and host name for the refusal; `--report` against a fixture inventory.
- [ ] **Step 4:** Commit: `feat(test-account): add a shell without stibnite's system contributions`.

### Task 5: Resets (tasks.md 5)

**Files:** create `modules/lib/test-account-app-resets.nix`, `modules/home/mac-defaults/raycast-reset.nix`, `pkgs/by-name/test-account-reset/{package.nix,test-account-reset.sh}`, `modules/apps/test-account-reset.nix`; modify `justfiles/host.just`.

- [ ] **Step 1:** Confirm A560's keychain service `com.raycast.macos` is still the only Raycast item (tasks.md 1.1).
- [ ] **Step 2:** Write the option and Raycast's entry.
- [ ] **Step 3:** Write the program: refusals first (identity, console owner, `gui/<uid>`, running bundle, unknown name), then `app` and `home` modes.
- [ ] **Step 4:** Package check: the six refusals with recording stubs for every mutator; one `app` run and one `home` run in a temporary HOME with stubs.
- [ ] **Step 5:** Commit: `feat(test-account): reset one application or the whole home of the test account`.

### Task 6: Obligation (tasks.md 6)

**Files:** modify `modules/darwin/test-accounts.nix`, `modules/checks/machines.nix`; create `modules/checks/test-account-obligations.nix`.

- [ ] **Step 1:** Export `installedOn` from `home/mac-defaults/obligation.nix`; write the four clauses, clause 3 matching `trusted-users` as `omnigent-host.nix`'s `matchesUser` does and reading `security.sudo.extraConfig` as `shared-reference-tree.nix` does; register between `sopsBootInstallObligations` and `zenBrowserObligations`.
- [ ] **Step 2:** Write the fixture and mutants; build.
- [ ] **Step 3:** Build the four darwin machine checks; run the drv-diff with the allow-list.
- [ ] **Step 4:** Commit: `feat(checks): judge the test account in the darwin machine checks`.

### Task 7–8: Deploy, operator actions, procedures (tasks.md 7, 8)

- [ ] **Step 1:** Deploy stibnite after landing; read back; read alerts since the deploy started.
- [ ] **Step 2:** Operator removes the SecureToken; read back; observe at next login.
- [ ] **Step 3:** From crs58, `sudo -H -u runner <crs58's git by its store path> clone` of `origin/main` into `/Users/Shared/vanixiets-runner`, then `sudo -iu runner`; in that clone, whole-home reset, test shell, `nix run .#home -- runner .`, report, Raycast round trip with an activation between reset and login, refusals, restart reading, second whole-home reset; record A552–A567 evidence in the world-assumptions delta.

### Task 9–10: Docs and close-out (tasks.md 9, 10)

- [ ] **Step 1:** README edits; rendered-diff read.
- [ ] **Step 2:** Close-out of conditional branches; commit: `docs(modules): document the test account`.
