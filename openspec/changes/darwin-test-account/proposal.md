## Why

stibnite's `runner` account (uid 502) exists only because someone created it by hand for the retired self-hosted GitHub Actions runner.
It is still an administrator, a trusted user of the Nix daemon and a FileVault unlock-token holder, and it is now used by hand for first-launch and keyboard tests.
Nothing declares it, so nothing stops it drifting, and a test run in it cannot tell what its own home gave it from what stibnite's system gives every account.
Making it a declared, unprivileged test account with its own standalone home lets the fleet try a home-manager-only configuration on a Mac, as a person on a borrowed Mac would run it, and reset it between tests.

## What Changes

**The account**
- From: an undeclared administrator with a SecureToken, `RealName "CI Runner"`.
- To: declared by a new relation `flake.fleet.hosts.stibnite.testAccounts.runner` (uid 502), kept by nix-darwin with shell `/bin/zsh` and full name "Test account"; every activation removes it from `admin`; its uid joins the integration's one uid comparison; activation warns while it holds a SecureToken, which the operator removes by hand.
- Impact: runner loses sudo, Nix trust and Remote Login; crs58 becomes the only volume owner.

**Its home**
- To: `flake.users.runner` (`modules/home/users/runner/`), giving `homeConfigurations."runner@aarch64-darwin"` with the default aggregates and `mac-defaults`, marked as activated without a screen session, activated only by runner itself (`sudo -iu runner` from crs58, then `nix run .#home -- runner .` in the test shell); never attached, so no deploy writes it.
- Secrets: its own key (ssh-to-age of a key made for it, kept in the key store) and a secret file of canary values.

**Testing without stibnite's system**
- New program `test-account-shell`: a shell with nix-darwin's shell start-up and system PATH removed and the upstream Nix installer's profile in their place; `--report` prints the inventory of what stibnite gives every account and what of it cannot be removed. It changes nothing for desktop applications.

**Reset**
- New program `test-account-reset`: one application's state from a typed table (Raycast first), or the whole home, refusing any other account, any other host and a logged-in test account.

**Guard**
- New darwin fleet obligation `testAccounts` with a fixture check and one mutant per clause.

## Capabilities

### New Capabilities
- `darwin-test-account` (stratum: behavioral): the test account exists by declaration with its recorded uid, holds no administrative authority and no unlock token, has a home configuration only its own standalone activation writes, reads secrets only with its own key, can run a command-line test without the removable system contributions while recording the rest, and can be reset per application or wholly, only by itself while logged out.
- `darwin-test-account-interface` (stratum: interface): the relation and its constraints, the darwin aspect and its activation steps, the home record and secret rule, the obligation and its mutants, the confounder table, the shell and reset programs and their refusals, the application reset table and the recipes. Trust boundary: evaluated configurations, the programs' own checks and what they read back on stibnite; not what macOS keeps outside the stores the table names, not the Nix daemon's or any cask's behaviour, and not whether a test's conclusion transfers to a particular borrowed Mac.

### Modified Capabilities
- `darwin-account-uid-agreement-interface` (stratum: interface): the comparison renders from recorded uids, attachments and test accounts, and its check makes each recorded account the mismatched one in turn. Trust boundary unchanged: the rendered text under a stub lookup.
- `world-assumptions` (stratum: world): assumptions A552–A567 (administrator membership, unlock tokens, `zsh -d` and nix-darwin's start-up files, where an application keeps its state, the home layout after a reset, preference caching, the system-wide key mapping, runner's state before the change, staff reads of crs58's checkout, Remote Login's group, `dseditgroup` without Full Disk Access, Nix's default profile, standalone homes and boot, Nix and a foreign-owned checkout, the home locations macOS guards behind a privacy prompt) and designations for the test account.

## Impact

- Code: `modules/lib/test-accounts.nix`, `modules/darwin/test-accounts.nix` (aspect and obligation), `modules/darwin/darwin-workstation.nix`, `modules/system/home-manager-integration.nix` (`recordedUids`), `modules/checks/darwin-uid-preflight.nix`, `modules/system/deploy-record.nix` (`activationOrder.testAccounts`), `modules/lib/test-account-confounders.nix`, `modules/lib/test-account-app-resets.nix`, `modules/home/mac-defaults/raycast-reset.nix`, `modules/home/mac-defaults/obligation.nix` (exported `installedOn`), `modules/home/users/runner/`, `modules/home/users/lib.nix` (`signingKey` description), `pkgs/by-name/test-account-shell/`, `pkgs/by-name/test-account-reset/`, `modules/apps/` entries, `justfiles/host.just`, `modules/checks/test-account-obligations.nix`, `modules/checks/machines.nix`, `modules/checks/home.nix` (`home-manager-runner` size), `modules/checks/structure/flake-shape.nix` (21 homes), `modules/checks/sops-correspondence.nix`, `.sops.yaml`, `secrets/home-manager/users/runner/secrets.yaml`.
- Docs: `modules/README.md`, `modules/home/README.md` (home count, runner, line 44), `modules/clan/inventory/services/nix-builders.nix` comment.
- Hosts: stibnite, at its next deploy; argentum, rosegold and blackphos evaluate the aspect with no test account, and their next deploy changes only the uid comparison's wording.
- Depends on: `raycast-preferences` for Raycast's seeded keys and `per-user-mac-defaults` for `mac-defaults`.
