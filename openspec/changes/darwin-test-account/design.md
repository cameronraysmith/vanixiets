## Context

`runner` on stibnite (read 2026-12-01, A560): uid 502, gid 20, `RealName "CI Runner"`, `/Users/runner` (0750, runner:staff), shell `/bin/zsh`, no `IsHidden` key; member of `admin` and of the groups macOS gives an administrator (`_lpadmin`, `_appserveradm`, `_appserverusr`); SecureToken ENABLED and an APFS volume owner (`D9EEAEFA-…`), as is crs58 (`DA911F11-…`); no `.ssh`, no age key, no Nix profile, no home-manager state; a `.config/raycast` and 231 preference files left by earlier first-launch tests.
Its login keychain's generic-password services, listed as runner without unlocking (`security dump-keychain`, attributes only): `com.raycast.macos`, `com.apple.scopedbookmarksagent.xpc.encrypted`, `com.apple.continuity.encryption`, `TelephonyUtilities`, `MetadataKeychain`, `Logi Options+ Software`, `Apple Persistent State Encryption`.
No file under `/Users/runner` holds `AGE-SECRET-KEY` or an OpenSSH private key (`sudo grep -rIl`), so runner holds crs58's `admin-user` key nowhere, although `.sops.yaml`'s comment still lists it.
stibnite's evaluated `nix.settings.trusted-users` is `root @admin @wheel`, so runner is a trusted Nix user today.

Read as runner (`sudo -n -u runner`, read-only): `/Users/crs58` is `drwxr-x---+ crs58 staff`, `projects` and `projects/vanixiets` are 0755, so runner, in staff, can read crs58's checkout; `~crs58/.ssh` and `~crs58/.config/sops/age` are refused (A561).
Remote Login admits `com.apple.access_ssh`, whose members are `nixbuild` and the nested group `admin`, and srvos sets `AuthorizedKeysFile none`, so keys come only from `/etc/ssh/nix_authorized_keys.d/`, which holds crs58's alone (A562).
Nix's default profile holds Nix 2.34.6 with `etc/profile.d/nix-daemon.sh` and `etc/ssl/certs/ca-bundle.crt`, left by the original installer; the system's Nix is 2.35.6 (A564).

The parts this change builds on:
- Attachments, `flake.fleet.hosts.<host>.users.<account>` (`modules/lib/host-users.nix`), generate each Mac's `users.users`, `users.knownUsers` (`darwin/darwin-workstation.nix`), integrated homes, `hm-sops-bridge`, the per-user sops boot daemon, the uid comparison `home-manager-integration.uidPreflight` and `system.primaryUser` (`system/home-manager-integration.nix:99-139`).
- Standalone homes, `homeConfigurations."<user>@<system>"`, come from `flake.users.<user>` (`home/users/lib.nix`, `home/configurations.nix`, `home/mk-home.nix`, `osConfig = null`), checked by `checks/home.nix` for every non-attached user, activated by `nh home switch` through `.#home` (`home/app.nix`). A standalone home has no `backupFileExtension` and no launchd primer (A565).
- The Omnigent worker (`darwin/omnigent-host.nix`) is the precedent for a non-attached account with its own standalone home; its `matchesUser` (`:96-100`) is the precedent for matching an account against `*`, its name and `@group`.
- nix-darwin `594c680c` `modules/users/`: creation by `sysadminctl -addUser` for a missing known user; `RealName`, `PrimaryGroupID`, `UserShell` rewritten on an existing one with the declared uid; another uid is warned about and skipped; no supplementary groups; deletion only of a name left in `knownUsers` without a `users.users` entry and uid above 501. `launchd.user.agents` are installed into the primary user's `~/Library/LaunchAgents` only (`modules/system/launchd.nix:35-48`).

## Goals / Non-Goals

**Goals:**
- runner exists because stibnite's configuration declares it, with uid 502, outside `admin`, without a SecureToken (operator action), outside the home-manager integration.
- runner has its own standalone home configuration, activated only by itself, reading secrets only with its own key.
- A recorded inventory of stibnite's system contributions, a shell that removes the removable ones for command-line tests, and a report of the rest.
- Per-application and whole-home resets that only the test account can run, only on its host, only while it is logged out.
- Typed records and an obligation with mutants; on argentum, rosegold and blackphos nothing changes but the uid comparison's wording (D4).

**Non-Goals:**
- A test account on another Mac, or on NixOS.
- Emulating a borrowed Mac's Nix daemon, caches, DNS or trust stores; they are recorded, not replaced.
- Stripping system contributions from desktop applications: the test shell affects only processes it starts (D9).
- Resetting state macOS keeps outside the account's home (Background Task Management login items, the system keychain).
- Automating the SecureToken removal or renaming the account.

## Decisions

### D1: A typed relation `flake.fleet.hosts.<host>.testAccounts.<account>`
- **Choice**: `modules/lib/test-accounts.nix` merges into the host submodule, as `host-users.nix` merges `users`, an option `testAccounts : attrsOf (submodule { uid : ints.positive; })`. Its `apply` throws, naming the field, when the host's class is not darwin, the name is also an attachment of the host, the name is not a `flake.users` key, or that record's `systems` lacks the host's system. Uniqueness of the uid is judged on the evaluated host against every `users.users` entry (D11 clause 1), since attachments are not the only accounts: `omnigent-cameron` 551, `_otelcol` 536, `nix-grpc-daemon`, the ghq writer. Derived: `flake.lib.testAccounts`, the list of `{ host; account; uid; }` sorted by host and account. stibnite's record: `testAccounts.runner.uid = 502`.
- **Concept**: a relation over host and account (the conventions table's "Relations" row), clan's constraint-at-read style.
- **Alternatives**: `users.users.runner` in stibnite's host module (name and uid restated in programs, checks, obligation); an attachment flag (every attachment consumer would filter it).
- **Boundary**: first-party source.

### D2: The darwin aspect `test-accounts` declares the account
- **Choice**: `modules/darwin/test-accounts.nix` defines `flake.modules.darwin.test-accounts`, imported by `darwin-workstation` beside `home-manager-integration`. For each record it sets `users.users.<a> = { uid; gid = 20; home = "/Users/<a>"; createHome = true; shell = "/bin/zsh"; description = "Test account"; isHidden = false; }` and `users.knownUsers = [ <a> ]`.
- **Rationale**: `/bin/zsh` is macOS's own shell; a path skips nix-darwin's shell-program assertion. On the existing account nix-darwin rewrites `RealName`, keeps gid 20 and the shell; `isHidden` and `createHome` matter only if the account is recreated. The convention for where a per-host relation's darwin reader is imported is not written down; `darwin-workstation` holds the other one.
- **Retirement**: removing the record drops the name from `users.users` and `knownUsers`, so nix-darwin leaves the account on disk unmanaged.
- **Boundary**: vendored account writer used as is; first-party declaration.

### D3: Administrative authority is removed at every activation
- **Choice**: a postActivation snippet at `activationOrder.testAccounts = 1505` (`modules/system/deploy-record.nix:224-238`, after `fleetServicesTrust` and before `deployRecord` at 1900): for each test account, when `dseditgroup -o checkmember -m <a> admin` exits 0, run `dseditgroup -o edit -d <a> -t user admin` and print the change.
- **Under `set -e`**: a failing `dseditgroup` aborts the activation before the deploy record line is written, so the deploy is not recorded as finished.
- **Rationale**: nix-darwin has no supplementary-group option, and declaring `users.groups.admin.members` would make nix-darwin own a system group. Root needs no password (A552) and, over SSH, no Full Disk Access is believed needed (A563). Leaving `admin` also leaves `@admin` in `trusted-users`, the `%admin` sudoers rule and Remote Login (A562).
- **Not removed**: `_lpadmin`, `_appserveradm`, `_appserverusr`, read back after the first deploy (task 7.2).
- **Boundary**: first-party activation text over macOS's directory tools.

### D4: The uid comparison is generalised, not duplicated
- **Choice**: `system/home-manager-integration.nix` gains an internal option `home-manager-integration.recordedUids : attrsOf (submodule { uid; record; })`; the darwin integration defines it for each attachment with `record = "flake.fleet.hosts.<h>.users.<a>.uid"`, and the test-accounts aspect adds each test account with `record = "flake.fleet.hosts.<h>.testAccounts.<a>.uid"`. `uidPreflight` renders from `recordedUids`, its messages say "a recorded account" and name `modules/lib/host-users.nix or modules/lib/test-accounts.nix`, and each mismatch line names the account's own record path. The wording is the same on every Mac, so argentum's, rosegold's and blackphos's activation text and toplevel drvPaths change once, in that text only. `checks.x86_64-linux.darwin-uid-preflight` iterates `recordedUids`, so stibnite's case makes runner the mismatched account in turn.
- **Rationale**: nix-darwin warns and skips on a mismatch; one comparison, one check, keeps `darwin-uid-preflight` meaningful for every recorded account.
- **Spec**: `darwin-account-uid-agreement-interface` is modified to name recorded accounts.
- **Boundary**: first-party.

### D5: The SecureToken is an operator action; activation only warns
- **Choice**: removal is a runbook step: read `sysadminctl -secureTokenStatus crs58` (ENABLED), `diskutil apfs listUsers /` (crs58 a volume owner) and `sudo fdesetup haspersonalrecoverykey` (true); then `sudo sysadminctl -secureTokenOff runner -password - -adminUser crs58 -adminPassword -`, both passwords typed; then read back runner DISABLED and absent from `fdesetup list` and the volume's cryptographic users. Activation prints a warning naming that step while the token is ENABLED and does not fail.
- **Rationale**: removal needs two passwords (A553); a stibnite deploy must not wait on them.
- **Consequence**: crs58 is the only volume owner; the personal recovery key is the fallback.
- **Boundary**: macOS, outside nix.

### D6: Not attached, by construction
- **Choice**: runner is never an attachment, so the integration writes no `home-manager.users.runner`, `hm-sops-bridge` adds no user, there is no `sops-nix-runner` daemon, no launchd primer for runner, no `/etc/profiles/per-user/runner`, and `system.primaryUser` stays crs58. The obligation (D11) states this on the evaluated host.
- **Boundary**: first-party.

### D7: The home record `flake.users.runner`
- **Choice**: `modules/home/users/runner/meta.nix`, `default.nix` and `mac-defaults.nix`, as for the non-person profiles `ubuntu` and `claude-sandbox`:
  - `systems = [ "aarch64-darwin" ]`; `aggregates = flake.lib.defaultAggregates ++ [ mac-defaults ]`;
  - `meta`: `fullname = "Test account"`, `email = "runner@stibnite.invalid"`, `githubUser = null`, `sopsAgeKeyId = null`, `sshKeys = [ <runner's public key> ]`, `signingKey = null`; `home/users/lib.nix`'s `signingKey` description is reworded to allow null for a profile on no clan machine (the commit-signing judge reads only hosts' `home-manager.users`, `lib/commit-signing.nix:200`, so it never sees a standalone home);
  - `contentPrivate` through `flake.lib.mkUserContent "runner"`: the four secrets the default aggregates read, and `deploysWithoutScreenSession = true`, because runner activates while it has no desktop session and the default aggregates otherwise enable `gui`-domain agents (`jj-pr-sync`), which `core/launchd-domains.nix` rejects and launchd would fail with `Bootstrap failed: 125`;
  - `macDefaults.dockApps` = `flake.lib.macDockDefaultApps` without `google-chrome`, which stibnite does not install.
- **mac-defaults in a standalone home**: it evaluates there (the person resolves through `flake.lib.accountOf`), so runner takes it through `aggregates`; `perUserMacDefaults` judges only attached homes, so runner's Dock is judged by D11 clause 4, and `home/README.md:44` is reworded.
- **Effect**: `homeConfigurations."runner@aarch64-darwin"` and nothing else; `checks/home.nix` checks it, with a `testSizes` entry `home-manager-runner` on aarch64-darwin; 21 standalone homes.
- **First activation**: a standalone home has no `backupFileExtension`, so a file in the home that the home manages would stop activation; a whole-home reset (D10) runs before the first activation.
- **Activation path**: crs58 runs `sudo -iu runner` (crs58's passwordless sudo; `su` would need runner's password; SSH is closed to runner, A562); runner starts `test-account-shell` and runs `nix run .#home -- runner .` inside it from its own clone of `origin/main` in `/Users/Shared/vanixiets-runner`, which crs58 makes with `sudo -H -u runner` and crs58's git by its store path (not `/usr/bin/git`, Apple's shim, which can open an install dialog), since Nix refuses a git repository another account owns (A566 void); `just` is not on the stripped PATH.
- **Boundary**: first-party; every other home's `activationPackage` is unchanged (task 6.3).

### D8: Its own key and canary secrets
- **Choice**:
  - an ed25519 SSH key made for runner; private half in the key store as `sops-runner-user-ssh` and in `/Users/runner/.ssh/id_ed25519`; its age form in `~/.config/sops/age/keys.txt`;
  - `.sops.yaml`: anchor `&runner-user` = `ssh-to-age` of the public key; rule `secrets/home-manager/users/runner/.*\.yaml$` for `*admin`, `*admin-user`, `*runner-user`; the `admin-user` comment no longer lists runner;
  - `checks/sops-correspondence.nix`: `userAnchors.runner-user = "runner"`; the comment over `runnerAnchors`, where "runner" means a key with no person counterpart, distinguishes it from the account (designations);
  - `secrets/home-manager/users/runner/secrets.yaml`: `github-token` a placeholder string, `ssh-signing-key` a throwaway key, `bitwarden-email` `runner@stibnite.invalid`, `atuin-key` random; none a credential.
- **Confirmed** (2026-12-01): runner holds no copy of the `admin-user` private key in its home or its login keychain.
- **Rationale**: the per-user sops LaunchAgent and RAM-disk secrets with no boot daemon are what a standalone darwin home does differently; canary values make the key worthless.
- **Boundary**: secret custody unchanged for every other file; source (`.sops.yaml`, the file) versus delivered (runner's RAM disk after its own activation).

### D9: The confounder inventory and the stripped shell
- **Choice**: `modules/lib/test-account-confounders.nix` defines `flake.lib.testAccountConfounders`, a typed list `{ name; source; handling; probe; }`, `handling` one of `removed` (the shell drops it), `absent` (it does not reach a test account), `residual` (cannot be removed per account; reported), `stock` (macOS's own, kept, because a borrowed Mac has it too). `pkgs/by-name/test-account-shell` (app `.#test-account-shell`):
  - refuses unless account, uid and host are a `flake.lib.testAccounts` record;
  - runs `env -i HOME USER LOGNAME SHELL=/bin/zsh TERM LANG TMPDIR PATH=<stock> NIX_SSL_CERT_FILE=/nix/var/nix/profiles/default/etc/ssl/certs/ca-bundle.crt /bin/zsh -d`, which sources `/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh` and then runs an interactive `zsh -d` (or `-c <command>`); `<stock>` is macOS's `/etc/paths` followed by the entries of macOS's own `/etc/paths.d` files `10-cryptex` and `10-pmk-global`;
  - `--report` prints each row with its handling and its probe's output.
- **Scope**: the shell affects only the processes it starts. An application launched from the Dock, Finder, Spotlight or Raycast inherits launchd's environment, not the shell's, so a desktop first-launch test gets nothing from it; for such tests only the residual rows and the reset matter.
- **The inventory** (stibnite, 2026-12-01):

  | # | Contribution | Source | Reaches a test account | Handling |
  |---|---|---|---|---|
  | 1 | Nix daemon and its settings: substituters (cache.nixos.org plus nine fleet caches), trusted keys, `auto-allocate-uids`, `nix/machines` remote builders, `nix/registry.json` pin, Nix 2.35.6. As an untrusted user runner's `nix` ignores `flake.nix`'s `nixConfig.extra-substituters`; stibnite's daemon lists the same caches itself, which hides that a borrowed Mac's daemon would not | `nix.*`, `base-nix-*`, `base-caches`, nix-builders | every `nix` command | residual; probe: the account and its groups, `nix config show trusted-users`, each of `flake.nix`'s extra substituters with the daemon list that holds it (`trusted-substituters`, `substituters`) or neither, `nix config show builders`, and `nix --version` against the default profile's 2.34.6 |
  | 2 | `set-environment` in `/etc/zshenv`: PATH with `/run/current-system/sw/bin` and `/etc/profiles/per-user/$USER/bin`, `NIX_PATH`, `NIX_SSL_CERT_FILE`, `EDITOR=nano`, `PAGER`, `TERMINFO_DIRS`, `XDG_CONFIG_DIRS`, `XDG_DATA_DIRS` | `environment.*` | every zsh | removed (`-d`, A555) |
  | 3 | `/etc/zprofile`, `/etc/zshrc` (history, `prompt suse`, `compinit`, `bashcompinit`, `bindkey -e`), `/etc/bashrc` | `programs.zsh`, `programs.bash` | every interactive shell | removed (`-d`); bash not tested |
  | 4 | 44 system packages on `/run/current-system/sw` (git, jq, curl, vim, tmux, zsh 5.9.2, nix, darwin-rebuild, colima, dix, …) | `environment.systemPackages` | by PATH | removed from PATH; reachable by absolute path |
  | 5 | `/etc/profiles/per-user/<a>` | integration | attached accounts only | absent (obligation) |
  | 6 | sops-nix boot daemon `sops-nix-<a>`, launchd primer `org.nix-community.home.launchd-primer.<a>` | integration | attached accounts only | absent (obligation); runner's `user`-domain agents are therefore not reloaded at boot (A565) |
  | 7 | `secure-input-watch` user agent | `darwin/base.nix:20`, `darwin/secure-input-watch.nix:61` | the primary user only (nix-darwin installs `launchd.user.agents` into `~crs58/Library/LaunchAgents`) | absent |
  | 8 | Homebrew prefix `/opt/homebrew` (`incus`, `mas`, `pinentry-mac`) and `/etc/paths.d/homebrew` | `base-homebrew`; `home/shell/session-path.nix` (`programs.zsh.envExtra` of every development home) | by `path_helper` in a stock login shell; by the `~/.zshenv` of an account whose home is a development home, which the test shell still reads | residual: `/etc/paths.d/homebrew` is dropped, but runner's own home appends `/opt/homebrew/bin` after the stock entries; probe: where `/opt/homebrew/bin` sits on PATH relative to the last stock entry, and `command -v brew` |
  | 9 | stock `/etc/paths` and `/etc/paths.d/{10-cryptex,10-pmk-global}`; `100-rvictl` (Xcode) | macOS | every login shell | stock (kept); `100-rvictl` removed |
  | 10 | 69 casks and the Mac App Store apps in `/Applications`, fonts | `base-homebrew`, host casks | every account | residual; per-app tests take the application as given |
  | 11 | third-party launch agents in `/Library/LaunchAgents` (Logi Options+, GPG Suite, Zoom, Google Keystone), and `/etc/paths.d/MacGPG2` | casks | every desktop session | residual (agents); removed (`MacGPG2` path) |
  | 12 | system defaults: login window (9 keys), Software Update, startup chime | `base-system-defaults` | every account | residual |
  | 13 | per-account defaults | `mac-defaults` through the integration | attached accounts only | absent; runner's own home writes them |
  | 14 | Caps Lock as Escape on every keyboard (`hidutil`, at activation and by `activate-system` at boot) | `base-keyboard` | every session | residual (A559); probe `hidutil property --get UserKeyMapping` |
  | 15 | DNS: dnscrypt-proxy as resolver, `/etc/resolver/zt`, `/etc/resolver/vanixiets.internal`, host entries | `dnscrypt-proxy`, `base-mesh-dns`, `base-etc-hosts` | every lookup | residual |
  | 16 | mesh reachability (tincr, ZeroTier) | `mesh-hosts`, tincr | every connection | residual |
  | 17 | SSH client: stock `/etc/ssh/ssh_config`, which includes nix-darwin's `ssh_config.d/100-nix-darwin.conf`, and `/etc/ssh/ssh_known_hosts` | macOS, `ssh-known-hosts`, `ssh-ca-trust` | every `ssh` | residual; a test strips it with `ssh -F /dev/null -o GlobalKnownHostsFile=/dev/null` |
  | 18 | trust: `/etc/ssl/certs/ca-certificates.crt`, the fleet services CA in the system keychain | `environment.etc`, `fleet-services-trust` | Nix tools; every keychain TLS client | removed for Nix tools; residual for the keychain |
  | 19 | Nix's default profile (Nix 2.34.6, `nix-daemon.sh`, `ca-bundle.crt`) and the `systems.determinate.nix-installer.nix-hook` LaunchDaemon, left by the original install | none (stibnite's history) | the shell sources the profile; the hook acts at macOS updates | residual; the shell relies on the profile (A564) |
  | 20 | sudo: `pam.d/sudo_local`, `sudoers.d/10-nix-darwin-extra-config` | `base-essentials` | administrators | absent once runner leaves `admin` |
  | 21 | reads through staff: crs58's 0755 directories under a 0750 home owned by group staff | macOS defaults on crs58's home | every staff member | residual (A561) |
  | 22 | system daemons (nix-daemon, activate-system, dnscrypt, harmonia-gc, nix-grpc, otel collectors and probes, node exporter, omnigent host, ghq writer) | various | none run as a test account; host probes may observe its processes | residual |

- **Rationale**: a borrowed Mac is modelled as stock macOS plus the upstream Nix installer.
- **Boundary**: first-party program over vendored shell start-up (nix-darwin's guard, the installer's profile script on the host).

### D10: Resets: a typed table and one program
- **Choice**:
  - `modules/lib/test-account-app-resets.nix` declares `flake.testAccountAppResets : attrsOf (submodule { bundleIds; appPaths; domains; paths; keychainServices; symbolicHotKeys; })`, each entry beside its feature as `flake.attachmentFieldParts` entries are; a `paths` entry with an empty, `.` or `..` component (so also `""` and an absolute path) fails evaluation. Raycast's, in `modules/home/mac-defaults/raycast-reset.nix`: bundle and domain `com.raycast.macos`; application `/Applications/Raycast.app`; paths `Library/Application Support/com.raycast.macos`, `Library/Caches/com.raycast.macos`, `Library/HTTPStorages/com.raycast.macos`, `Library/HTTPStorages/com.raycast.macos.binarycookies`, `Library/WebKit/com.raycast.macos`, `Library/Saved Application State/com.raycast.macos.savedState`, `.config/raycast`; keychain service `com.raycast.macos` (read in runner's keychain, Context); symbolic hotkey `64`.
  - `pkgs/by-name/test-account-reset` (app `.#test-account-reset`), modes `app <name>` and `home`. Refusals before any change: account, uid and host not a `flake.lib.testAccounts` record; `/dev/console` owned by the account or `launchctl print gui/<uid>` succeeding; in `app` mode, an unknown name, or a process under the uid running from one of the entry's `appPaths`, naming one of its bundle ids, or running from a bundle `mdfind` finds for one; a failing `mdfind` refuses, since a process outside a desktop session passes the logout checks; an entry path that is, lies in or holds a protected location, by name before anything is read, created or removed there, and again once its parent is resolved, which may stat a protected folder itself but reads nothing in it.
  - Protected locations (A567), in two lists. Guarded: `Desktop`, `Documents`, `Downloads`, `Library/Mobile Documents`, `Library/CloudStorage`, `Library/Containers`, `Library/Group Containers`, `Library/Application Support/AddressBook`, `Library/Calendars`, `Library/Photos`, `Pictures`, `Music` and `Movies`, where a read, creation or removal asks the account's consent in a prompt unless the responsible process (the terminal crs58 runs `sudo` from, or sshd) holds Full Disk Access; root is not exempt. Only the libraries inside `Pictures`, `Music` and `Movies` prompt; those folders are guarded whole because a library's name and place in them vary. Full Disk Access-only: `.Trash`, `Library/Mail`, `Library/Messages`, `Library/Safari` and `Library/Application Support/com.apple.TCC`, which refuse without a prompt; every account that has logged in holds `com.apple.TCC`, so counting them as refusals would fail every reset. A reset runs only while the account has no desktop session, so no prompt could be answered; the program matches both lists by name, case-insensitively, never reads, creates or removes anything at or below a protected location, and lists the ones it leaves without failing for them. When the responsible process holds Full Disk Access, the reset still leaves them, some of which it could have cleared.
  - `app`: `defaults delete` each domain, remove each path, delete each keychain service's generic passwords (unlocking the login keychain with a typed password when locked), remove each hotkey id from `com.apple.symbolichotkeys` `AppleSymbolicHotKeys`.
  - `home`: remove every entry but the keep-list (`.ssh/id_ed25519`, `.ssh/id_ed25519.pub`, `.config/sops/age/keys.txt`, `.CFUserTextEncoding`) and the protected locations, descending into a folder that holds either or whose `ls -lde` shows macOS's stock `group:everyone deny delete` ACL (`Library`, `Public`, and stock folders in them such as `Library/Caches` or `Public/Drop Box`), which keeps the folder and so is emptied in place; recreate `Library` and `Public` when missing, a `Public` without the ACL being removed and recreated by `mkdir -p` as a plain folder without the ACL or `Drop Box`; a folder left after its removal whose listing fails with `Operation not permitted`, even to its owner (a data vault, a System Integrity Protection location or a privacy location outside the lists, A567), is left and listed under its own heading, a listing failing for any other reason refuses the folder, and one it can list is examined entry by entry; list the protected locations left; list every other entry macOS refused and exit non-zero when there is one.
  - Privacy grants: neither mode runs `tccutil`. Run as runner on stibnite, `tccutil reset All` reached the system `tccd` (`tccd_uid=0`, `sender_uid=502`), which deleted crs58's Accessibility, Input Monitoring, PostEvent and Full Disk Access grants for Raycast, Maccy, the Logitech software and others, after which the keyboards stopped responding (A567). The per-user database is Full Disk Access-only as well, so the grants of the test account are left alone and recorded as residue.
  - Reach: the reset acts only on the account's own home, its preference domains and its login keychain, never on a database or service shared by accounts; the package check holds every `/bin`, `/sbin`, `/usr/bin` and `/usr/sbin` command the program names, and every command it finds on `PATH` outside its runtime inputs, to an allow-list derived from the script, and fails on any other call. The rewrite sees only literal paths, so a system binary reached through a variable, `env`, `xargs` or `bash -c` would escape it, and the check refuses a script holding such an invocation; runtime inputs other than `rm`, `mkdir` and `chmod` are unrestricted, because what makes a call dangerous is a macOS client binary reaching a shared service, while plain writes outside the home are stopped by Unix permissions.
  - Recipes in `justfiles/host.just` (`test-account-reset-app app`, `test-account-reset-home`, `test-account-shell *ARGS`), one line each, for when `just` is on runner's PATH; before runner's first activation and inside the test shell, where no system `just` is reachable, the apps run as `nix run .#<app>` from the checkout.
- **The seeds**: Raycast's seeded keys live in `com.raycast.macos`, which the reset deletes; runner's home activation writes them again. A first-launch test is therefore: reset, activate runner's home, log in, launch.
- **Rationale**: a logged-out account has no running application or `cfprefsd` state to write back (A558).
- **Stays manual**: Background Task Management login items, the system keychain, privacy grants, any refused deletion, and what the protected locations hold, which only a desktop session of the account, or a process with Full Disk Access, can clear.
- **Boundary**: first-party program; the stores are macOS's and each application's.

### D11: The `testAccounts` obligation
- **Choice**: `modules/darwin/test-accounts.nix` defines `flake.lib.testAccountObligations.failures` and registers `fleetObligations.testAccounts` (`classes = [ "darwin" ]`), listed in `registeredObligations` (`modules/checks/machines.nix:38-58`) between `sopsBootInstallObligations` and `zenBrowserObligations`. The judge reads the records the aspect used, `test-accounts.records`, and fails a host on which they differ from `flake.fleet.hosts.<host>.testAccounts`. Clauses, per record:
  1. the recorded uid is `users.users.<a>.uid` and no other `users.users` entry on the host has it;
  2. no `home-manager.users.<a>`, no `hm-sops-bridge` user `<a>`, no launchd daemon `sops-nix-<a>` or launchd primer for `<a>`, no `environment.etc."profiles/per-user/<a>"`, and `system.primaryUser != <a>`;
  3. the admin-removal snippet for `<a>` is in the activation text; no entry of `nix.settings.trusted-users` or `nix.settings.extra-trusted-users` matches `<a>` by the rule of `omnigent-host.nix:96-100` (`*`, the name, `@g` with `<a>` in `users.groups.g.members`), or is `@staff` (its primary group by gid 20), `@everyone` or `@localaccounts` (groups macOS gives every local account); `security.sudo.extraConfig` does not contain `<a>` (as `shared-reference-tree.nix:139-140` judges the writer); `<a>` is in no `users.groups.<g>.members`;
  4. every application of `flake.lib.dockAppsOf "<a>"` is installed by the host under `perUserMacDefaults`' `installed` predicate, exported as `flake.lib.perUserMacDefaultsObligations.installedOn` from `home/mac-defaults/obligation.nix:28-33`.
  `modules/checks/test-account-obligations.nix`: `flake.lib.mkJudgeCheck` over a passing fixture and one mutant per clause, `testSizes.checks.test-account-obligations` beside it as in `per-user-mac-defaults-obligations.nix:96-101`.
- **Note**: `@admin` stays in stibnite's `trusted-users`; the judge cannot see runtime membership, which D3's snippet removes and task 7.2 reads back.
- **Boundary**: first-party judge of evaluated configurations.

### D12: Documentation
- `modules/README.md`: a "Where an addition goes" row "Test account on a Mac" (a `testAccounts` record, a `flake.users` profile for the host's system, an age anchor and rule; example `runner`) and a paragraph in "Accounts and workers on a host".
- `modules/home/README.md`: 21 standalone homes; runner's profile; line 44 reworded: a standalone home may take `mac-defaults` through `aggregates`; `perUserMacDefaults` judges attached homes only.
- `home/users/lib.nix`: the `signingKey` description; `.sops.yaml` comment; `nix-builders.nix:16` comment ("502 runner, the test account").

### D13: Questions resolved by the person steering
- The account keeps the name `runner` (a rename needs the record and home renamed by hand).
- The SecureToken check warns and does not fail activation.
- A whole-home reset keeps the account's key files.
- runner takes the default aggregates with canary secrets.
- `test-accounts` is imported from `darwin-workstation`.
- A non-person profile in `flake.users` is acceptable, as `ubuntu` and `claude-sandbox` are; the "People" row may read "People and profiles".
- The other administrator-only groups stay; they are read back after the first deploy.
- `testAccountAppResets` is declared in `lib/`, each entry beside its feature.
- `meta.signingKey = null` is allowed for a profile on no clan machine, and `home/users/lib.nix`'s description says so.
- At archive, the corpus row `test` gains the sense `repository`, in the same commit that adds the `test account` sense.
- Evidence for A552–A567 is recorded in this change's world-assumptions delta before archive.

## Risks / Trade-offs

- [Risk] crs58 becomes the only volume owner and token holder. → Mitigation: the precondition reads the personal recovery key first.
- [Risk] runner loses sudo, Nix trust and SSH in the middle of the keyboard test. → Mitigation: stibnite deploys this only after that test ends.
- [Risk] Nix refuses a git checkout owned by another account (A566). → Observed; runner works from its own clone of `origin/main` in `/Users/Shared/vanixiets-runner`, which a whole-home reset does not reach.
- [Risk] runner reads every 0755 directory under crs58's home through staff (A561). → Accepted for a test account crs58 controls; recorded as a residual row.
- [Risk] a whole-home reset run as runner without a desktop session touches a location macOS guards with a privacy prompt, which cannot be answered there. → Mitigation: the reset leaves the protected locations (A567) untouched and lists them, and an app entry whose path reaches one is refused; any other entry macOS refuses is named and fails the run, and is recorded rather than removed by hand.
- [Risk] the canary `atuin-key` and `github-token` make atuin sync and `gh` fail in runner's account. → Accepted.
- [Trade-off] `deploysWithoutScreenSession = true` turns off runner's `gui`-domain agents, so runner's home differs from a person's in those agents.
- [Trade-off] the stripped shell does nothing for desktop applications; their tests carry the residual rows.
- [Trade-off] a borrowed Mac's account is often an administrator; the test account is not.

## Migration Plan

1. Wait until the keyboard-mapping test on runner has ended.
2. As runner, at its desktop session: make the SSH key, store it in the key store as `sops-runner-user-ssh`, write the age identity.
3. Land the change after the machine and home checks pass and the drv-diff shows only stibnite's toplevel, runner's home and the new checks.
4. Deploy stibnite: confirm `RealName`, shell, uid, the removal from `admin`, the warning; read every alert or notice posted since the deploy started.
5. Operator action: the SecureToken removal (D5), then the read-back.
6. From crs58, `sudo -H -u runner <crs58's git by its store path> clone` of `origin/main` into `/Users/Shared/vanixiets-runner`, then `sudo -iu runner`; logged out of the desktop: whole-home reset, then the test shell, `nix run .#home -- runner .` from that clone, `--report`, a Raycast reset, activation, login and first launch.
7. Rollback: deploy the previous generation; runner stays outside `admin` and keeps `RealName "Test account"`; its home keeps what its own activation wrote.

argentum, rosegold and blackphos evaluate the new aspect with no record; their toplevels change once, for the uid comparison's wording (D4).

## Open Questions

None; D13 records the answers.
