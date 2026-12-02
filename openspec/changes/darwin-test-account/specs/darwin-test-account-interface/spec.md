## ADDED Requirements

### Requirement: The test-account relation on the host entity

`modules/lib/test-accounts.nix` SHALL merge into `flake.fleet.hosts.<host>` an option `testAccounts : attrsOf (submodule { uid : ints.positive; })` and SHALL define `flake.lib.testAccounts` as the list of `{ host; account; uid; }` over every record, sorted by host and then account.
stibnite SHALL be the only host with a record, `testAccounts.runner.uid = 502`.

#### Scenario: The relation is read

- **WHEN** `nix eval --json .#lib.testAccounts` runs
- **THEN** it prints `[ { "account": "runner", "host": "stibnite", "uid": 502 } ]`

### Requirement: The relation's constraints fail when read

Reading `flake.fleet.hosts.<host>.testAccounts` SHALL throw, naming `flake.fleet.hosts.<host>.testAccounts.<account>` and the violated constraint, when the host's class is not `darwin`, when the name is also a key of the host's `users`, when the name is not a `flake.users` key, or when that record's `systems` lacks the host's system.

#### Scenario: Each constraint is violated in a throwaway tree

- **WHEN** a throwaway tree gives magnetite a test account, attaches `runner` to stibnite as well, names a test account `nobody`, or narrows `flake.users.runner.systems` to `x86_64-linux`
- **THEN** each evaluation of `flake.lib.testAccounts` fails with a message naming the field and that constraint

### Requirement: The darwin aspect declares each test account

`flake.modules.darwin.test-accounts` (`modules/darwin/test-accounts.nix`), imported by `flake.modules.darwin.darwin-workstation`, SHALL declare each test account of the host in `users.users` and `users.knownUsers`, and SHALL set nothing on a host without a record.
Trust boundary: what nix-darwin `594c680c` `modules/users/default.nix` does with the declaration is vendored, read at each input bump and not tested here.

#### Scenario: stibnite is evaluated

- **WHEN** `darwinConfigurations.stibnite.config.users.users.runner` and `.users.knownUsers` are read
- **THEN** the account is `{ uid = 502; gid = 20; home = "/Users/runner"; createHome = true; shell = "/bin/zsh"; description = "Test account"; isHidden = false; }` and `runner` is in `knownUsers`

#### Scenario: The other Macs are evaluated

- **WHEN** argentum's, rosegold's and blackphos's `system.build.toplevel.drvPath` are compared before and after the change
- **THEN** they differ only by the uid comparison's wording ("a recorded account"), which `darwin-account-uid-agreement-interface` gives every Mac, and their configurations hold no test account

### Requirement: Each activation removes the test account from admin

The aspect SHALL add a postActivation snippet at `activationOrder.testAccounts = 1505` (`modules/system/deploy-record.nix`) that, for each test account, runs `dseditgroup -o edit -d <a> -t user admin` when `dseditgroup -o checkmember -m <a> admin` exits 0, prints the removal, and does nothing otherwise; a failure SHALL abort the activation before the deploy record line. No module SHALL declare `users.groups.admin`.

#### Scenario: The snippet is read

- **WHEN** stibnite's `system.activationScripts.postActivation.text` is read
- **THEN** it holds the `checkmember` test and the removal for `runner`, after `fleetServicesTrust` (1504) and before `deployRecord` (1900)

#### Scenario: Read back after a deploy

- **WHEN** `dseditgroup -o checkmember -m runner admin` and `id runner` run on stibnite after the deploy
- **THEN** the first exits non-zero and the second lists no `admin`

### Requirement: The test account's uid is among the recorded uids

The aspect SHALL add each test account to `home-manager-integration.recordedUids` with its uid and the record path `flake.fleet.hosts.<host>.testAccounts.<a>.uid`, so the integration's one `uidPreflight` compares it; the aspect SHALL render no comparison of its own.

#### Scenario: stibnite's recorded uids

- **WHEN** `darwinConfigurations.stibnite.config.home-manager-integration.recordedUids` is read
- **THEN** it holds `crs58` (501) and `runner` (502), and `uidPreflight` names `runner`'s record path

### Requirement: Each activation warns while the test account holds a SecureToken

The aspect SHALL add a postActivation snippet that prints a warning naming the account and the operator action (`sysadminctl -secureTokenOff <a> -password - -adminUser <admin> -adminPassword -`) whenever `sysadminctl -secureTokenStatus <a>` reports ENABLED, and SHALL NOT fail the activation.

#### Scenario: The token is still enabled

- **WHEN** stibnite activates while `runner`'s token is ENABLED
- **THEN** the activation output holds the warning and the activation succeeds

### Requirement: The test account's home record and standalone home

`modules/home/users/runner/` SHALL declare `flake.users.runner` for `aarch64-darwin` only, with the default aggregates plus `mac-defaults`, no age-key bridge, no commit-signing key, a Dock list stibnite installs, and content that declares the four secrets the default aggregates read and sets `deploysWithoutScreenSession = true`; no `flake.userAliases` entry SHALL name runner.

#### Scenario: The record is read

- **WHEN** `flake.users.runner` is evaluated
- **THEN** `systems = [ "aarch64-darwin" ]`, `aggregates` is `flake.lib.defaultAggregates` followed by `mac-defaults`, `meta` is `{ fullname = "Test account"; email = "runner@stibnite.invalid"; githubUser = null; sopsAgeKeyId = null; signingKey = null; sshKeys = [ <runner's public key> ]; }`, its `contentPrivate` comes from `flake.lib.mkUserContent "runner"`, and `macDefaults.dockApps` is `flake.lib.macDockDefaultApps` without `google-chrome`

#### Scenario: The home enables no gui-domain agent

- **WHEN** `homeConfigurations."runner@aarch64-darwin".config.launchd.agents` is read
- **THEN** no enabled agent has domain `gui`, and `deploysWithoutScreenSession` is true

#### Scenario: The flake's homes are listed

- **WHEN** `builtins.attrNames self.homeConfigurations` is read
- **THEN** it holds `runner@aarch64-darwin` and no other `runner@` entry, and `structure-home-configurations` pins 21 names

#### Scenario: The home is built and checked

- **WHEN** `nix build .#homeConfigurations."runner@aarch64-darwin".activationPackage` runs and `checks.aarch64-darwin` and `testSizes.checks` are listed
- **THEN** the build succeeds, `checks/home.nix` includes runner's home, and `home-manager-runner` has a size class on aarch64-darwin

#### Scenario: Activated by the account itself

- **WHEN** crs58 runs `sudo -iu runner`, and runner starts the test shell in its own clone of `origin/main` and runs `nix run .#home -- runner .`
- **THEN** `nh home switch` activates `homeConfigurations."runner@aarch64-darwin"` with no `sudo`

### Requirement: The test account's secrets are its own

`.sops.yaml` SHALL hold an anchor `&runner-user` equal to `ssh-to-age` of runner's first `meta.sshKeys` entry and a rule for `secrets/home-manager/users/runner/` naming exactly `*admin`, `*admin-user` and `*runner-user`; `checks/sops-correspondence.nix` SHALL map `runner-user` to `runner` in `userAnchors`; runner's secret file SHALL hold only canary values; the `admin-user` anchor's comment SHALL NOT name runner.

#### Scenario: The secret file is read

- **WHEN** `secrets/home-manager/users/runner/secrets.yaml` is decrypted by the operator
- **THEN** it is encrypted to exactly the three keys and holds only `github-token`, `ssh-signing-key`, `bitwarden-email` and `atuin-key`, none a credential of any service or person

#### Scenario: The correspondence check runs

- **WHEN** the secret-custody correspondence check builds
- **THEN** it passes with `runner-user` accounted for as a user anchor, and fails on a throwaway rule that adds `*raquel-user` to runner's file

#### Scenario: The private key's places are listed

- **WHEN** the operator lists where `runner`'s private key is kept, after the copy it was generated into has been deleted
- **THEN** they are the key store item `sops-runner-user-ssh`, `/Users/runner/.ssh/id_ed25519` and its age form in `/Users/runner/.config/sops/age/keys.txt`, and no file in the repository

### Requirement: The testAccounts obligation and its mutants

`modules/darwin/test-accounts.nix` SHALL define `flake.lib.testAccountObligations.failures` and register `fleetObligations.testAccounts` (`classes = [ "darwin" ]`, in `registeredObligations` between `sopsBootInstallObligations` and `zenBrowserObligations`), each failure prefixed `testAccounts:`; `modules/checks/test-account-obligations.nix` SHALL judge a passing fixture and mutants of every clause, its `testSizes.checks` entry beside it.

#### Scenario: The clauses are read

- **WHEN** the judge is read
- **THEN** it fails a host whose `test-accounts.records`, the records the aspect used, differ from `flake.fleet.hosts.<host>.testAccounts`, and a host on which (1) `users.users.<a>.uid` is not the recorded uid or another `users.users` entry has that uid; (2) `home-manager.users.<a>`, an `hm-sops-bridge` user `<a>`, a launchd daemon `sops-nix-<a>` or a launchd primer for `<a>`, or `environment.etc."profiles/per-user/<a>"` exists, or `system.primaryUser` is `<a>`; (3) the admin-removal snippet for `<a>` is absent, an entry of `nix.settings.trusted-users` or `nix.settings.extra-trusted-users` is `*`, `<a>`, `@staff`, `@everyone`, `@localaccounts` or `@g` with `<a>` in `users.groups.g.members`, `security.sudo.extraConfig` contains `<a>`, or `<a>` is a member of a declared group; (4) an application of `flake.lib.dockAppsOf "<a>"` is not installed under `flake.lib.perUserMacDefaultsObligations.installedOn`

#### Scenario: The machine check of stibnite

- **WHEN** `nix build .#checks.aarch64-darwin.darwin-stibnite` runs
- **THEN** it passes

#### Scenario: Each mutant yields only its clause

- **WHEN** `nix build .#checks.x86_64-linux.test-account-obligations` runs
- **THEN** it passes, the correct fixture yields no failure, and each mutant (records other than the registry's; another account at uid 502; a `home-manager.users.runner`; `@staff`, `@everyone` or `runner` in `trusted-users` or `extra-trusted-users`; one cask of runner's Dock not installed) yields exactly its own failure

### Requirement: The confounder inventory is typed data

`modules/lib/test-account-confounders.nix` SHALL define `flake.lib.testAccountConfounders`, a list of `{ name : str; source : str; handling : enum [ "removed" "absent" "residual" "stock" ]; probe : nullOr str; }` with exactly one entry per contribution listed below, with the handling given, and every `residual` entry SHALL have a probe a test account can run without administrator rights.

#### Scenario: The inventory is read

- **WHEN** `nix eval --json .#lib.testAccountConfounders` runs
- **THEN** it prints 22 entries: the Nix daemon and its settings (residual; its probe also shows that an untrusted user's `nix` ignores `flake.nix`'s extra substituters); nix-darwin's environment script (removed); the global zsh and bash start-up files (removed); the system packages (removed); the per-user profile (absent); the per-user sops daemon and launchd primer (absent); `secure-input-watch` (absent); the Homebrew prefix (residual; `/etc/paths.d/homebrew` is dropped, but a development home's `~/.zshenv` appends `/opt/homebrew/bin` after the stock entries, and its probe shows where `/opt/homebrew/bin` sits on PATH relative to them and what `command -v brew` finds); stock `/etc/paths` and `/etc/paths.d` entries (stock); casks, Mac App Store applications and fonts (residual); third-party launch agents and `MacGPG2` (residual); system defaults (residual); per-account defaults (absent); the Caps Lock mapping (residual); DNS (residual); mesh reachability (residual); the SSH client's `/etc/ssh/ssh_config`, its included settings and known hosts (residual); trust stores (residual); Nix's default profile and the installer hook (residual); sudo (absent); reads through staff (residual); system daemons (residual)

### Requirement: The test shell

`pkgs/by-name/test-account-shell` (app `.#test-account-shell`) SHALL refuse, before running anything else, unless `id -un`, `id -u` and the host name equal a `flake.lib.testAccounts` record and the default profile's `nix-daemon.sh` and `ca-bundle.crt` exist; it SHALL then run `/bin/zsh -d` under a cleared environment with that profile sourced, and with `--report` SHALL print each inventory entry with its handling and its probe's output.

#### Scenario: The environment it starts

- **WHEN** the program's exec line is read
- **THEN** it is `env -i` with only `HOME`, `USER`, `LOGNAME`, `SHELL=/bin/zsh`, `TERM`, `LANG`, `TMPDIR`, `PATH` set to macOS's `/etc/paths` followed by the entries of `/etc/paths.d/10-cryptex` and `/etc/paths.d/10-pmk-global`, and `NIX_SSL_CERT_FILE=/nix/var/nix/profiles/default/etc/ssl/certs/ca-bundle.crt`, running `/bin/zsh -f`, which reads none of the account's start-up files, that sources `/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh` and then runs an interactive `zsh -d`, or the command given with `-c`

#### Scenario: Run as runner with a command

- **WHEN** `runner` runs `nix run .#test-account-shell -- -c 'echo $PATH; whence -p git just'`
- **THEN** the PATH holds no `/run/current-system/sw/bin` and no `/etc/profiles/per-user`, `/opt/homebrew/bin` appears only after macOS's stock entries, where runner's own home appends it, and `git` and `just` resolve to runner's home profile or to nothing

#### Scenario: A desktop application

- **WHEN** an application is launched from the Dock, Finder, Spotlight or Raycast in runner's desktop session
- **THEN** it runs in launchd's environment, which the test shell does not change, and only the inventory's residual rows describe what the system gave it

#### Scenario: Run as crs58

- **WHEN** crs58 runs `nix run .#test-account-shell`
- **THEN** it exits non-zero naming crs58 and that it is no test account of stibnite

#### Scenario: The account's start-up files run once

- **WHEN** the package's check runs the program with a real `env` and `zsh` for an account whose `~/.zshenv` appends to `PATH`, once with a command and once with `--report` and a probe printing `PATH`
- **THEN** the command and the probe both see macOS's `PATH` followed by that tail exactly once

### Requirement: The application reset table

`modules/lib/test-account-app-resets.nix` SHALL declare `flake.testAccountAppResets : attrsOf (submodule { bundleIds; appPaths; domains; paths; keychainServices; symbolicHotKeys; })`, every `paths` entry relative to the home with no empty, `.` or `..` component and no control character, and `modules/home/mac-defaults/raycast-reset.nix` SHALL define its `raycast` entry.

#### Scenario: Raycast's entry is read

- **WHEN** `nix eval --json .#testAccountAppResets.raycast` runs
- **THEN** it names bundle and domain `com.raycast.macos`; the paths `Library/Application Support/com.raycast.macos`, `Library/Caches/com.raycast.macos`, `Library/HTTPStorages/com.raycast.macos`, `Library/HTTPStorages/com.raycast.macos.binarycookies`, `Library/WebKit/com.raycast.macos`, `Library/Saved Application State/com.raycast.macos.savedState` and `.config/raycast`; the keychain service `com.raycast.macos`; and symbolic hotkey `64`

#### Scenario: A path escapes the home

- **WHEN** a throwaway entry lists `../crs58/Library`
- **THEN** evaluating `flake.testAccountAppResets` fails naming the entry and the path

### Requirement: The reset program refuses before it removes

`pkgs/by-name/test-account-reset` (app `.#test-account-reset`) SHALL, before removing anything, refuse an account, uid and host that are not a `flake.lib.testAccounts` record and a logged-in account, and in `app` mode refuse an unknown name, a running application of the entry, a failing `mdfind`, a path whose parent resolves outside the home, and a path that is, lies in or holds a protected location, by name and again once its parent is resolved; it SHALL read an entry's paths NUL-separated.

#### Scenario: What counts as logged in and running

- **WHEN** the refusals are read
- **THEN** the account is logged in when it owns `/dev/console` or `launchctl print gui/<uid>` succeeds, and an application of the entry runs when a process under the uid runs from one of its `appPaths`, names one of its `bundleIds`, or runs from a bundle `mdfind` finds for one

#### Scenario: The refusals under stubs

- **WHEN** the package's check runs the program with stubbed `id`, `stat`, `launchctl`, `pgrep`, `mdfind` and host name for: another account; the right account on another host; a console owned by runner; a live `gui/502` domain; a process running from `/Applications/Raycast.app`; a process naming `com.raycast.macos`; a process running from a Raycast bundle `mdfind` prints; a failing `mdfind`; an unknown application; an entry path under a home folder that is a symlink out of the home; entry paths `Library/Containers/com.raycast.macos`, `desktop/x`, `Library/Application Support` and one below each Full Disk Access-only location; an entry path under a home folder that is a symlink to `Desktop`
- **THEN** each run exits non-zero with its own message, the unknown-application message lists the known names, each protected-location message names the protected location, and the stubbed `defaults`, `rm`, `security` and `plutil` were never called

#### Scenario: A path holding a newline

- **WHEN** the package's check gives an entry the path `Library/Caches/a<newline>b`
- **THEN** that one path is removed, and `Library/Caches/a` and `Library/Caches/b` are kept

### Requirement: The reset program's two modes

In `app` mode the reset program SHALL remove exactly what the entry names and print each removal; in `home` mode it SHALL remove all but the keep-list, the protected locations and the unlistable folders, and exit non-zero listing every other entry it could not remove. Neither mode SHALL run `tccutil` (A567).
Recipes `just host test-account-reset-app <app>`, `just host test-account-reset-home` and `just host test-account-shell` SHALL each be one line running the app.

#### Scenario: What app mode does

- **WHEN** the `app` mode's commands are read
- **THEN** it runs `defaults delete` for each domain, removes each path under the home, deletes each keychain service's generic passwords, and removes each hotkey id from `com.apple.symbolichotkeys` `AppleSymbolicHotKeys` (export, `plutil -remove`, import)

#### Scenario: What home mode keeps

- **WHEN** the `home` mode's keep-list and folders are read
- **THEN** it keeps `.ssh/id_ed25519`, `.ssh/id_ed25519.pub`, `.config/sops/age/keys.txt` and `.CFUserTextEncoding`, leaves every protected location as it is, empties every folder carrying the stock deny-delete ACL in place, and recreates `Library` (0700) and `Public` (0755) when missing; a `Public` without the ACL is removed and recreated by `mkdir -p` as a plain folder, without the ACL or `Drop Box`

### Requirement: The reset program's reach

The reset program SHALL act only on the account's own home, its preference domains and its login keychain, never on a database or service shared by accounts, and its package check SHALL fail on any system command it calls outside a fixed allow-list (A567).

#### Scenario: The allow-list

- **WHEN** the package check's allow-list is read
- **THEN** it admits `id -un` and `id -u`, `scutil --get LocalHostName`, `stat -f %Su /dev/console`, `launchctl print gui/<uid>`, `pgrep -u <uid> -f <pattern>`, `mdfind` for a bundle id, `defaults delete <domain>` and `defaults export|import com.apple.symbolichotkeys` on a `mktemp` file, `plutil -extract|-remove` on that file, `security find-generic-password|delete-generic-password -s <service>` and `show-keychain-info|unlock-keychain login.keychain`, `rm -rf --`, `ls -lde --` and `ls -A --` under the home, and `mkdir`, `chmod` and `rm` from `PATH` under the home or on a `mktemp` file; nothing else, `tccutil` included

#### Scenario: A forbidden call under stubs

- **WHEN** the package check runs every case with each `/bin`, `/sbin`, `/usr/bin` and `/usr/sbin` command routed through a dispatcher and a `command_not_found_handle` that records any `PATH` lookup outside the runtime inputs
- **THEN** no run records a call outside the allow-list, and a throwaway `tccutil reset All`, `/usr/bin/sqlite3` or `/usr/bin/defaults write -g` added to the script fails the check

### Requirement: The reset program's protected locations

The reset program SHALL hold two fixed lists of protected locations relative to the home, the guarded ones and the Full Disk Access-only ones (A567), match a path against them by name, case-insensitively, before it reads, creates or removes anything there, never read, create or remove anything at or below one, and list each one `home` mode leaves without failing for it.

#### Scenario: The lists are read

- **WHEN** the reset program's protected locations are read
- **THEN** the guarded ones are `Desktop`, `Documents`, `Downloads`, `Movies`, `Music`, `Pictures`, `Library/Application Support/AddressBook`, `Library/Calendars`, `Library/CloudStorage`, `Library/Containers`, `Library/Group Containers`, `Library/Mobile Documents` and `Library/Photos`, and the Full Disk Access-only ones are `.Trash`, `Library/Mail`, `Library/Messages`, `Library/Safari` and `Library/Application Support/com.apple.TCC`

#### Scenario: Protected locations under stubs

- **WHEN** the package's check runs `home` mode with `rm`, `mkdir`, `chmod` and `ls` stubs that record a privacy prompt for an argument at or below a guarded location, and, for `rm`, one holding it, and that fail without a prompt for one at or below a Full Disk Access-only location or another entry given as refusing; the program's own listing of the folders it descends into is not watched
- **THEN** no run records a prompt; every file in a protected location remains, `Desktop`'s mode is unchanged and every protected location is listed; the run succeeds; and with `Library/stuck` refusing, the run fails naming that entry alone

### Requirement: The reset program's stock and unlistable folders

In `home` mode the reset program SHALL descend into, and so empty in place, every folder whose `ls -lde` shows macOS's stock `group:everyone deny delete` ACL, and SHALL leave and list, under a heading of their own and without failing, the folders it could not remove whose listing fails with `Operation not permitted`; a listing failing for any other reason SHALL refuse the folder, and a folder it could not remove but can list SHALL be examined entry by entry.

#### Scenario: Stock and unlistable folders under stubs

- **WHEN** the package's check runs `home` mode with an `ls -lde` stub showing the ACL for `Library`, `Public`, `Public/Drop Box`, `Library/Caches` and `Library/Fonts`, and `rm` and `ls` stubs refusing `Library/Biome`, `Library/Application Support/FaceTime` and `Library/Metadata/CoreSpotlight` even a listing
- **THEN** the run succeeds; each ACL folder remains, emptied; `Public` holds only an empty `Drop Box`; the three unlistable folders remain and are listed under their heading; and `Library/Metadata` keeps only `CoreSpotlight` and is not refused

#### Scenario: A listing refused by permissions

- **WHEN** the package's check runs `home` mode with an `ls` stub failing the listing of `.cache/nix` with `Permission denied`
- **THEN** the run fails naming `.cache/nix` alone as refused, and `.cache`, which holds it, is not named

#### Scenario: A Raycast reset on stibnite

- **WHEN** `runner`, not logged in, runs `nix run .#test-account-reset -- app raycast` after a Raycast first launch
- **THEN** `defaults read com.raycast.macos` reports no domain, the listed paths are gone, `security find-generic-password -s com.raycast.macos` finds nothing, and `AppleSymbolicHotKeys` has no key `64`; the next activation of runner's home writes the seeded `com.raycast.macos` keys again

#### Scenario: The recipes are checked

- **WHEN** `nix build .#checks.x86_64-linux.justfile-entry-points` runs
- **THEN** it passes with the three new recipes

### Requirement: Trust boundary of the test-account interface

These requirements SHALL be judged only on evaluated configurations, on the obligation's and the programs' own checks, and on what the programs and the operator read back on stibnite; they SHALL NOT be taken to guarantee that an application keeps no state outside its entry (A556), that macOS rebuilds an emptied home (A557), or that a conclusion drawn on stibnite holds on a borrowed host.

#### Scenario: A conclusion is reported

- **WHEN** a test on the test account is reported
- **THEN** the report carries the shell's `--report` output from the same session, so its residual contributions are stated with it, and nothing about the Nix daemon, Homebrew or a cask is claimed beyond what the probes printed
