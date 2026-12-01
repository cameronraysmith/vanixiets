<!--
Raw capture of the brainstorming pass for darwin-test-account.
Written by a delegated session without a live interlocutor: each question was
answered from the repository, the locked upstream sources and read-only
inspection on stibnite, and the answers a person must still give are collected
at the end as open questions, each with a recommendation.
-->

# darwin-test-account: decision log

## Background

stibnite has a local account nothing in the repository declares:

| Fact (read on stibnite, 2026-12-01) | Value |
|---|---|
| `dscl . -read /Users/runner` | `UniqueID 502`, `PrimaryGroupID 20` (staff), `RealName "CI Runner"`, `NFSHomeDirectory /Users/runner`, `UserShell /bin/zsh`, no `IsHidden` key |
| `id runner` | groups include `admin` (80), `_lpadmin`, `_appserveradm`, `_appserverusr`, `_developer`, `com.apple.access_ssh`, `com.apple.access_screensharing` |
| `sysadminctl -secureTokenStatus` | ENABLED for runner and for crs58 |
| `diskutil apfs listUsers /` | two cryptographic users, both `Volume Owner: Yes`: crs58 (`DA911F11-…`) and runner (`D9EEAEFA-…`) |
| `fdesetup list` | crs58, runner |
| `/Users/runner` (0750, runner:staff) | stock folders from July, `.config/raycast`, `.gnupg`, `.zcompdump`, `.zsh_sessions`, 231 preference files; no `.ssh`, no `.config/sops`, no `.nix-profile`, no home-manager state |
| `who` | runner had no session at the time of reading |

It was created by hand for the self-hosted GitHub Actions runner retired in July, and is used by hand now as a dummy account for first-launch tests (the `raycast-preferences` observations) and keyboard tests.
Its membership in `admin` makes it an administrator and, through `nix.settings.trusted-users = [ "root" "@admin" … ]` in stibnite's evaluated configuration, a trusted user of the Nix daemon.
The `.sops.yaml` comment on the `admin-user` anchor still lists runner among the accounts holding crs58's key; its home holds no copy today.
`modules/clan/inventory/services/nix-builders.nix` already reserves 502 for it in a comment ("501 crs58, 502 runner").

How homes reach a Mac today:
- attached accounts (`flake.fleet.hosts.<host>.users.<account>`, `modules/lib/host-users.nix`) get an integrated home from `system/home-manager-integration.nix`, plus `flake.darwinHomeParts`, `hm-sops-bridge`, the `sops-nix-<account>` boot daemon and `/etc/profiles/per-user/<account>`;
- `darwin-workstation` declares every attachment's `users.users` entry and puts them in `users.knownUsers`;
- a standalone home is `homeConfigurations."<user>@<system>"` from `flake.users.<user>` (`home/configurations.nix`, `home/mk-home.nix`), activated by `nh home switch` through the `.#home` app or `just host home <user>` (`pkgs/by-name/vanixiets-activate`, `home` mode);
- the Omnigent worker on stibnite (`omnigent-cameron`, uid 551) is a non-attached account whose standalone `homeManagerConfiguration` nix-darwin builds and its launchd daemon activates (`modules/darwin/omnigent-host.nix`), its `users.users` entry written in `machines/darwin/stibnite/default.nix`.

nix-darwin at the locked revision (`594c680c`, `modules/users/default.nix` and `user.nix`):
- an account in `users.knownUsers` and `users.users` that does not exist is created with `sysadminctl -addUser` (uid, gid, full name, home, shell), `IsHidden` set, and its home created when `createHome`;
- an existing account with the declared uid has `PrimaryGroupID`, `RealName` and `UserShell` rewritten at every activation; `IsHidden` and the home are touched only at creation;
- an existing account with another uid is skipped with a warning, and activation succeeds;
- a name in `knownUsers` with no `users.users` entry is deleted when its uid is above 501; a name dropped from both is left alone;
- `users.users.<a>` has no supplementary-group option (`extraGroups` is commented out); membership is written only through `users.groups.<g>.members` of a group in `users.knownGroups`, whose documentation forbids system groups such as `admin`;
- `shell` accepts a path; the shell-program assertion applies only to a package.

A SecureToken can only be removed with `sysadminctl -secureTokenOff <user> -password … -adminUser <token holder> -adminPassword …`: both passwords, typed by a person.

## Q1. A new typed record, or the account written in stibnite's host module?

Options:
1. Write `users.users.runner` in `machines/darwin/stibnite/default.nix`, as the Omnigent worker is.
2. An attachment with a flag that excludes it from the integration.
3. A new relation, `flake.fleet.hosts.<host>.testAccounts.<account>`, merged into the host submodule as `lib/host-users.nix` merges `users`.

Chosen: 3.
The reset and shell programs, the obligation and the home record all need the account's name, uid and host as data; a literal in a host module would be restated in each.
Option 2 puts a mode flag on a record every consumer of attachments reads (integration, secret bridge, clan user instances, home checks, uid comparison, Dock installs, Zen), each of which would have to filter it: the untyped-bag smell the repository avoids.
The relation is the conventions table's "Relations: an account on a host" row; a test account is an account on a host with no person.

## Q2. Which name and uid?

Keep `runner`, uid 502, gid 20, `/Users/runner`.
Changing the uid would mean re-owning the home and leaves nix-darwin warning and skipping; renaming a macOS account means renaming its record and home, which nix-darwin cannot do and which loses nothing worth keeping only if the whole home is reset anyway.
The name is legacy ("CI Runner"); `RealName` becomes "Test account" through `description`, which nix-darwin rewrites at every activation.
A rename is left as an open question.

## Q3. How does it stop being an administrator?

nix-darwin cannot drop a supplementary group (Background).
Root can: `dseditgroup -o edit -d runner -t user admin` needs no password.
Chosen: a first-party postActivation step, idempotent, run at every activation while `dsmemberutil checkmembership -U runner -G admin` reports membership.
That also removes it from `@admin` in the Nix daemon's `trusted-users` and from the `%admin` sudoers rule.
The other groups macOS adds an administrator to (`_lpadmin`, `_appserveradm`, `_appserverusr`) grant printer and legacy server administration only; they are left and listed, to be read back after the first deploy.

## Q4. SecureToken

Removal needs two passwords typed by a person, so it is an operator action recorded in the runbook, not an activation step.
Preconditions, read first: crs58's token ENABLED, crs58 a volume owner, `fdesetup haspersonalrecoverykey` true.
After it, crs58 is the only volume owner and token holder; runner can no longer unlock the startup disk at boot, which a test account does not need.
Activation prints a warning naming the step while the token is enabled; it does not fail, because a deploy of stibnite must not wait on two typed passwords.

## Q5. How is it kept out of the integration?

By construction: it is not an attachment.
The obligation then states the consequence on the evaluated host: no `home-manager.users.runner`, no `hm-sops-bridge` user, no `sops-nix-runner` daemon, no `/etc/profiles/per-user/runner`, not `system.primaryUser`.
The only writer of its home configuration is its own `nh home switch`.

## Q6. Where does its home configuration come from?

`flake.users.runner` in `home/users/runner/` (`meta.nix`, `default.nix`), as the non-person profiles `ubuntu` and `claude-sandbox` are, with `systems = [ "aarch64-darwin" ]`.
`home/configurations.nix` then emits `homeConfigurations."runner@aarch64-darwin"` with no new code, and `checks/home.nix`'s rule (b) checks it, because no host attaches runner.
Aggregates: `flake.lib.defaultAggregates` plus `mac-defaults`, so the account starts from what most people's standalone homes take, and per-app first-launch tests (Raycast's seeds) have the seeded keys.
Its Dock list is the default list without Google Chrome, which stibnite does not install; the obligation fails a Dock application stibnite does not install.

## Q7. Secrets: none, or its own key?

The default aggregates read four secrets (`github-token`, `ssh-signing-key`, `bitwarden-email`, `atuin-key`), declared by each person's content.
"No secrets" would mean a narrower aggregate list and would leave untested the one part of a standalone darwin home that differs most from an integrated one: sops-nix's per-user LaunchAgent and RAM-disk secrets with no `sops-nix-<user>` boot daemon.
Chosen: its own key and canary values.
- Key: an ed25519 SSH key made for runner; the private half in the key store as `sops-runner-user-ssh` and in runner's home; its age identity is `ssh-to-age` of it, as for every other user anchor, so the correspondence check holds.
- Rule: `secrets/home-manager/users/runner/` for `*admin`, `*admin-user` (the operator identity is in every rule) and `*runner-user`.
- Values: a placeholder token string, a throwaway SSH key, an `example.invalid` address and a random atuin key; none lets anyone act as anyone.
- No commit signing: `meta.signingKey = null`; a standalone home configures none (`vcs-signing.nix`).
The stale `admin-user` comment loses runner.

## Q8. What does stibnite's system give every account that a borrowed Mac would not?

Read from stibnite's evaluated configuration (`environment.etc` names, `environment.systemPackages`, `launchd.daemons`, `environment.variables`, `environment.systemPath`, `nix.settings`, `homebrew`) and from the host (`/etc/zshenv`, `/etc/zshrc`, `/etc/zprofile`, `/etc/paths`, `/etc/paths.d`, `/Library/LaunchDaemons`, `/Library/LaunchAgents`) on 2026-12-01; the full inventory is design D9.
Probe: `env -i HOME=/tmp/zempty ZDOTDIR=/tmp/zempty PATH=/usr/bin:/bin /bin/zsh -d -l -c 'echo $PATH'` printed `/usr/bin:/bin` with `__NIX_DARWIN_SET_ENVIRONMENT_DONE` unset; without `-d` it printed the nix-darwin PATH with it set. nix-darwin's `/etc/zshenv` guards its body with `[[ -o rcs && -o global_rcs ]]`.
So a shell started with `zsh -d` under a cleared environment drops nix-darwin's shell contributions and still runs the account's own (home-manager's) startup files.
The upstream Nix installer's `nix-daemon.sh` picks `/etc/ssl/certs/ca-certificates.crt` first, which on stibnite is nix-darwin's bundle; the default profile has its own `ca-bundle.crt`.
What cannot be removed per account (Nix daemon settings, casks in /Applications, third-party launch agents, the Caps Lock mapping, DNS and mesh, trust stores, login window) is listed and probed instead.

## Q9. Reset: who runs it, and when?

Only the test account, on its host, while it has no desktop session (neither foreground nor switched away from), so no application or `cfprefsd` holds state in memory that would be written back.
Per app: a typed table entry (preference domains, paths under the home, keychain services, symbolic-hotkey ids, privacy grants by bundle id); Raycast's entry is the first.
Whole home: remove everything but a keep-list (the account's own key files), recreate the stock top-level folders empty, reset the account's privacy grants; anything macOS refuses to delete is listed and fails the run.
Logic in a package and app; recipes are names for it (`modules/README.md`, Command row).

## Q10. How does runner get a revision to activate?

crs58's checkout is unreadable to runner (`/Users/crs58` is 0750).
runner keeps its own clone of the public repository and activates with `just host home runner` from it, or `nix run github:cameronraysmith/vanixiets -- runner` for main, the borrowed-Mac path.
An unpublished revision reaches it as a pushed branch.

## Q11. Is there a real invariant worth an obligation?

Yes: the account must stay declared, out of the integration, without authority, and its home must fit its host.
A `testAccounts` darwin fleet obligation beside the aspect, judged in the machine checks, with a fixture check and one mutant per clause; the relation's own constraints throw when read, as the attachment's do.

## Open questions for the person steering

1. Rename `runner`? Recommendation: keep it for now.
2. Should the SecureToken warning fail activation instead? Recommendation: warn.
3. Keep the account's key across a whole-home reset? Recommendation: keep it (keep-list), so a reset does not need the key store.
4. Default aggregates plus canary secrets, or a narrower secret-free set? Recommendation: default aggregates.
5. Import the darwin aspect from `darwin-workstation` (beside the integration) or list it in `darwinBaseParts`? Recommendation: `darwin-workstation`.
6. Should the test account be a `flake.users` record at all, given `flake.users` is described as people? Recommendation: yes, as `ubuntu` and `claude-sandbox` already are.
7. Should the other administrator-only groups be removed too? Recommendation: no, read back and decide after the first deploy.

All seven, and the four further questions design.md raised, were answered as recommended by the person steering after a den/clan review; design D13 records them.

## Review round 1 (den/clan review, adjustments)

Findings taken over, each checked against the cited source or a read-only probe on 2026-12-01:

- **Logged-out activation**: the default aggregates enable `jj-pr-sync`'s `gui`-domain agent (`home/development/jj-pr-tags.nix`), which `core/launchd-domains.nix` rejects when `deploysWithoutScreenSession` is set and launchd would otherwise fail with `Bootstrap failed: 125`; runner's content sets the flag, as the laptop accounts' attachments do.
- **Raycast's seeds**: the reset deletes `com.raycast.macos`, seeds included; runner's home is activated again between reset and login. A556's violation condition is reworded.
- **Inventory**: `secure-input-watch` is a `launchd.user.agents` entry, which nix-darwin installs only into the primary user's `~/Library/LaunchAgents` (`modules/system/launchd.nix:35-48`), so it is absent for runner; `/etc/ssh/ssh_config` is stock and includes nix-darwin's file; the stock `/etc/paths.d` files `10-cryptex` and `10-pmk-global` are kept in the shell's PATH (a new handling, `stock`), `100-rvictl` is Xcode's; reads through staff are a row. The test shell does nothing for desktop applications. Nix's default profile is an assumption (A564): it holds Nix 2.34.6, the installer's `nix-daemon.sh` and `ca-bundle.crt`.
- **crs58's checkout**: readable by runner through staff (`/Users/crs58` is `drwxr-x---+ crs58 staff`, the checkout 0755); `~crs58/.ssh` and `~crs58/.config/sops/age` are refused. Recorded as A561; the earlier claim that it was unreadable was wrong.
- **Access path**: Remote Login admits `nixbuild` and the nested group `admin` only, and srvos's `AuthorizedKeysFile none` leaves crs58's keys alone (A562); `su` needs runner's password. crs58 uses `sudo -iu runner`, and runner runs `nix run .#home -- runner .` inside the test shell, where no system `just` is reachable.
- **Caches**: as an untrusted user runner's `nix` ignores `flake.nix`'s `extra-substituters`; stibnite's daemon lists the same caches, which hides it. Row 1's probe shows it.
- **Correspondence check**: `userAnchors` gains `runner-user`; "runner" also names a key class there (`runnerAnchors`), so the designations split the word.
- **uid comparison**: generalised through `recordedUids` instead of a second comparison, so `darwin-uid-preflight` covers runner.
- **Relation**: `description` dropped; uid uniqueness judged against every evaluated `users.users` entry, not only attachments.
- **Admin removal**: tested with `dseditgroup -o checkmember`'s exit status, at `activationOrder` 1505; under `set -e` a failure stops the activation before the deploy record line.
- **Obligation**: clause 1 is uid uniqueness; clause 3 matches `trusted-users` as `omnigent-host.nix`'s `matchesUser` does, `@staff` included, and reads `security.sudo.extraConfig`; clause 4 reads `flake.lib.dockAppsOf "runner"` with `perUserMacDefaults`' exported `installed` predicate; registration between `sopsBootInstallObligations` and `zenBrowserObligations`.
- **mac-defaults in a standalone home**: it evaluates there; `home/README.md:44` is reworded. A standalone home has no `backupFileExtension`, so a whole-home reset precedes the first activation.
- **Keys**: no `AGE-SECRET-KEY` or OpenSSH private key under `/Users/runner`, and its login keychain's seven generic-password services (A560) include none for sops or age; Raycast's is `com.raycast.macos`.
- **Boot**: a standalone home has no launchd primer, so its `user`-domain agents are not reloaded at boot (A565).
