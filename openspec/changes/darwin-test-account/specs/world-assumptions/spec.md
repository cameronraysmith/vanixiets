## ADDED Requirements

### Requirement: A552 — Membership in admin is what makes a macOS account an administrator, and root can end it without a password

It is true of macOS on stibnite, independent of what this fleet builds, that an account is an administrator because it is in the `admin` group, that the sudoers rule and the Nix daemon's `@admin` trusted users follow that membership, and that root can remove an account from the group with `dseditgroup` without any password.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Evidence recorded so far

- **WHEN** the evidence is read
- **THEN** it is `id runner` listing `admin` and stibnite's evaluated `nix.settings.trusted-users` holding `@admin` (2026-12-01); the removal itself is to be observed at stibnite's first deploy with the test account declared

#### Scenario: The removal does not take

- **WHEN** after the deploy `dsmemberutil checkmembership -U runner -G admin` still reports membership, or `sudo -l -U runner` still lists a rule, or the account still passes the daemon's trusted-user test
- **THEN** this assumption is void; the `darwin-test-account` requirement `The test account holds no administrative authority` loses its discharge until another mechanism removes the authority

### Requirement: A553 — Removing an unlock token takes two typed passwords and ends the account's unlock right

It is true of macOS on Apple silicon with FileVault, independent of what this fleet builds, that `sysadminctl -secureTokenOff` removes an account's SecureToken only with that account's and a token-holding administrator's passwords, after which the account cannot unlock the startup disk at boot and is no volume owner.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Evidence recorded so far

- **WHEN** the evidence is read
- **THEN** it is Apple's platform deployment guide alone (believed); the removal is to be observed when the operator removes runner's token

#### Scenario: The token outlives the command

- **WHEN** after the removal `sysadminctl -secureTokenStatus runner` reports ENABLED, or runner is still listed by `fdesetup list` or among the volume's cryptographic users
- **THEN** this assumption is void; the `darwin-test-account` requirement `The test account holds no unlock token` loses its discharge

### Requirement: A554 — An account without an unlock token does not gain one at a later login

It is believed of macOS on stibnite, independent of what this fleet builds, that an account without a SecureToken does not receive one at a later login while another account holds one and no bootstrap token is escrowed.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Evidence recorded so far

- **WHEN** the evidence is read
- **THEN** none is recorded yet; it is to be observed at runner's first desktop session after its token is removed

#### Scenario: A login grants the token again

- **WHEN** `sysadminctl -secureTokenStatus runner` reports ENABLED after a login that followed the removal
- **THEN** this assumption is void; the `darwin-test-account` requirement `The test account holds no unlock token` loses its discharge, and the token check moves from a warning at deploys to a check after every login

### Requirement: A555 — zsh started without global start-up files skips nix-darwin's shell contributions and still reads the account's own

It is true of zsh and nix-darwin's `/etc/zshenv` on stibnite, independent of what this fleet builds, that `zsh -d` reads no `/etc/zprofile`, `/etc/zshrc` or `/etc/zlogin`, that `/etc/zshenv` runs nix-darwin's environment script only under `[[ -o rcs && -o global_rcs ]]`, and that the account's own start-up files are still read.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Probed on stibnite, 2026-12-01

- **WHEN** `env -i HOME=/tmp/zempty ZDOTDIR=/tmp/zempty PATH=/usr/bin:/bin /bin/zsh -d -l -c 'echo $PATH'` and the same without `-d` were run
- **THEN** the first printed `/usr/bin:/bin` with `__NIX_DARWIN_SET_ENVIRONMENT_DONE` unset, and the second printed nix-darwin's PATH beginning with `.nix-profile/bin`, `/etc/profiles/per-user//bin` and `/run/current-system/sw/bin` with it set to 1

#### Scenario: nix-darwin drops the guard

- **WHEN** a nix-darwin revision's `/etc/zshenv` runs its environment script without testing `global_rcs`, or zsh reads a global file under `-d`
- **THEN** this assumption is void; the `darwin-test-account` requirement `A test on the test account runs without the removable system contributions and records the rest` loses its discharge for the shell rows of the inventory

### Requirement: A556 — An application keeps its per-account state in the stores its reset entry names

It is believed of each application with a reset entry, independent of what this fleet builds, that it keeps its state for one account in the preference domains, home paths, login-keychain services and symbolic hotkeys its entry names, apart from login items, kept per host, and privacy grants, which no reset touches.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge for an application once the violation below is observed for it.

#### Scenario: Evidence recorded so far

- **WHEN** the evidence is read for Raycast
- **THEN** it is Raycast 2.14.1's stores as found on stibnite (`com.raycast.macos`, `~/Library/Application Support/com.raycast.macos`, the login keychain key of its databases, Spotlight's hotkey 64); a reset followed by a first launch is yet to be observed

#### Scenario: A reset application remembers

- **WHEN** after `test-account-reset app <name>` and a new activation of the test account's home, which writes the application's seeded preferences again, the application's first launch in the test account shows a setting that the earlier use made in the application itself and that no seeded preference gives, such as a Raycast hotkey, extension or Pop to Root value chosen in Raycast
- **THEN** this assumption is void for that application; the `darwin-test-account` requirement `One application's state can be reset on the test account` loses its discharge for it until the store is found and added to its entry

### Requirement: A557 — macOS rebuilds an emptied home at the next login, except what it protects

It is believed of macOS, independent of what this fleet builds, that an account whose home directory remains, owned by it, with its contents removed, logs in with its `Library` layout and login keychain created afresh, and that a process without Full Disk Access cannot delete some entries under `~/Library`.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Evidence recorded so far

- **WHEN** the evidence is read
- **THEN** none is recorded yet; it is to be observed at runner's first login after its first whole-home reset

#### Scenario: The emptied home cannot log in

- **WHEN** after a whole-home reset the test account's login fails, or its desktop session reports a damaged keychain or home
- **THEN** this assumption is void; the `darwin-test-account` requirement `The test account's whole home can be reset` loses its discharge until the keep-list holds what macOS needs

### Requirement: A558 — Preferences changed during a session can be written back by what holds them

It is true of macOS's preference daemon and of running applications, independent of what this fleet builds, that a preference store changed behind them while the account has a desktop session can be overwritten from their memory, and that with no session and no running application nothing writes the store back.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: A logged-out store is rewritten

- **WHEN** a domain deleted by a reset while the test account had no session reappears before the account's next login
- **THEN** this assumption is void; the refusal of a logged-in test account no longer suffices, and the `darwin-test-account` reset requirements lose their discharge until the writer is found

### Requirement: A559 — The keyboard mapping applies to every session on the host

It is true of the `hidutil` key mapping as stibnite applies it, independent of what this fleet builds, that it applies to every keyboard in every account's session, that root sets it at each activation and at boot, and that it cannot be withdrawn for one account alone.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Evidence recorded so far

- **WHEN** the evidence is read
- **THEN** it is `modules/darwin/keyboard.nix` and nix-darwin's `system.keyboard` at the locked revision, which apply the mapping at activation and through `activate-system` at boot

#### Scenario: The mapping becomes per account

- **WHEN** a macOS or nix-darwin revision applies the mapping only to the admin account's session
- **THEN** this assumption is void; the inventory row for the key mapping moves from residual to absent

### Requirement: A560 — The runner account's state before the change

It is true of stibnite on 2026-12-01, independent of what this fleet builds, that `runner` has uid 502, gid 20, a 0750 home holding `.config/raycast` and 231 preference files, a login keychain with seven generic-password services including `com.raycast.macos`, no age or SSH private key, membership in `admin`, and a SecureToken.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Read on stibnite, 2026-12-01

- **WHEN** `dscl . -read /Users/runner`, `id runner`, `sysadminctl -secureTokenStatus runner`, `sudo ls -la /Users/runner`, `sudo grep -rIl` for `AGE-SECRET-KEY` and OpenSSH private keys, and `security dump-keychain` as runner were run
- **THEN** they showed the state above, the keychain services being `com.raycast.macos`, `com.apple.scopedbookmarksagent.xpc.encrypted`, `com.apple.continuity.encryption`, `TelephonyUtilities`, `MetadataKeychain`, `Logi Options+ Software` and `Apple Persistent State Encryption`

#### Scenario: The state differs when the change is applied

- **WHEN** the reading is repeated before the first deploy and differs
- **THEN** this assumption is void; the decisions that rest on it (the uid, the keychain service of Raycast's reset entry, the absence of a borrowed key) are re-read before the deploy

### Requirement: A561 — A staff account can read crs58's checkout

It is true of stibnite on 2026-12-01, independent of what this fleet builds, that `/Users/crs58` is `drwxr-x---+ crs58 staff` and that its 0755 directories, the repository checkout among them, are readable by every account in staff, `runner` included, while `~crs58/.ssh` and `~crs58/.config/sops/age` are not.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Probed as runner, 2026-12-01

- **WHEN** `sudo -n -u runner ls -ld /Users/crs58/projects/vanixiets`, `head flake.nix` there, and `ls` of `~crs58/.ssh` and `~crs58/.config/sops/age` were run
- **THEN** the checkout was listed and read, and both secret directories were refused

#### Scenario: The home is closed to staff

- **WHEN** crs58's home or checkout stops being readable by runner
- **THEN** this assumption is void; runner activates from its own clone of the public repository, and the inventory's staff row moves to absent

### Requirement: A562 — Remote Login admits administrators and nixbuild, with keys only from nix-darwin's directory

It is true of stibnite on 2026-12-01, independent of what this fleet builds, that Remote Login is on and admits the members of `com.apple.access_ssh`, which are `nixbuild` and the nested group `admin`, and that `AuthorizedKeysFile none` leaves only `/etc/ssh/nix_authorized_keys.d/`, holding crs58's keys alone.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Read on stibnite, 2026-12-01

- **WHEN** `dscl . -read /Groups/com.apple.access_ssh`, `systemsetup -getremotelogin` and `/etc/ssh/sshd_config.d/102-srvos.conf` were read
- **THEN** they showed the membership, Remote Login on, and `AuthorizedKeysFile none`

#### Scenario: runner can log in over SSH

- **WHEN** runner, outside `admin` and without keys, logs in over SSH
- **THEN** this assumption is void; the inventory gains a row for SSH access and the access path is re-decided

### Requirement: A563 — dseditgroup changes admin membership in an activation run over SSH

It is believed of macOS on stibnite, independent of what this fleet builds, that `dseditgroup -o edit -d <account> -t user admin`, run by root in an activation started over SSH or by the deploy daemon, needs no Full Disk Access, unlike nix-darwin's change of a home directory.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: The removal is refused

- **WHEN** the admin-removal step fails with a permission error in an activation not started from a desktop session
- **THEN** this assumption is void; under `set -e` the activation stops before its deploy record line, and the `darwin-test-account` requirement `The test account holds no administrative authority` loses its discharge for such deploys

### Requirement: A564 — Nix's default profile holds the upstream installer's profile script and certificate bundle

It is true of stibnite on 2026-12-01, independent of what this fleet builds, that `/nix/var/nix/profiles/default` holds Nix 2.34.6 with `etc/profile.d/nix-daemon.sh` and `etc/ssl/certs/ca-bundle.crt`, left by the original installation and not managed by nix-darwin, whose own Nix is 2.35.6.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Read on stibnite, 2026-12-01

- **WHEN** `ls /nix/var/nix/profiles/default/etc/profile.d /nix/var/nix/profiles/default/etc/ssl/certs` and the profile's `nix --version` were run
- **THEN** they listed `nix-daemon.sh` and `ca-bundle.crt` and printed 2.34.6

#### Scenario: The default profile changes

- **WHEN** either file is absent, or a garbage collection or reinstall replaces the profile
- **THEN** this assumption is void; the test shell refuses to start, and the `darwin-test-account` requirement `A test on the test account runs without the removable system contributions and records the rest` loses its discharge until the shell names another source for them

### Requirement: A565 — A standalone home's user agents are not reloaded at boot

It is true of home-manager at the locked revision on darwin, independent of what this fleet builds, that only the nix-darwin integration installs the launchd primer that loads a home's `user`-domain agents at boot, so a standalone home's agents run from its activation until the next restart.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Agents return after a restart

- **WHEN** after a restart of stibnite runner's `user`-domain agents are loaded without a new activation
- **THEN** this assumption is void; the inventory's primer row is re-read

### Requirement: A566 — Nix reads a git checkout owned by another account

It is believed of Nix as runner's shell finds it, independent of what this fleet builds, that `nix run .#home` in a git checkout owned by crs58 and readable by runner evaluates the flake without a `safe.directory` entry.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Observed as runner, 2026-12-02

- **WHEN** runner ran `nix run .#test-account-reset -- home` and `nix run .#test-account-shell` in a clone of `origin/main` owned by crs58
- **THEN** each failed with `repository path … is not owned by current user (libgit2 error code = 7)`; this assumption is void, and runner works from a clone it owns

#### Scenario: Nix refuses the checkout

- **WHEN** runner's `nix run .#home -- runner .` in crs58's checkout fails on the checkout's ownership
- **THEN** this assumption is void; runner activates from its own clone

### Requirement: A567 — macOS guards only the listed home locations behind a privacy prompt

It is believed of macOS 26 on stibnite, independent of what this fleet builds, that in a home only the guarded locations prompt, and only the Full Disk Access-only ones refuse silently, a process whose responsible process lacks Full Disk Access, and that an account without a desktop session cannot answer a prompt.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: The sources

- **WHEN** the sources are read
- **THEN** Apple's "Controlling app access to files in macOS" names `Desktop`, `Documents`, `Downloads`, iCloud Drive and network and removable volumes as prompting, and Full Disk Access as set in System Settings only; Apple's "Protecting local app data using containers on macOS" says access to another app's data or group container prompts; Mark Rowe's "TCC and the macOS Platform Sandbox Policy" shows the platform sandbox raising prompts by storage class, among them AddressBook, Calendar, FileProviderDomain, MediaLibrary, Photos, SystemPolicyAppData and the three folders

#### Scenario: Who is asked

- **WHEN** what decides a prompt is read
- **THEN** TCC judges the responsible process, not the account or uid: the terminal application crs58 runs `sudo` from, or `sshd-keygen-wrapper` for a login over SSH, and `sudo -iu runner` keeps that process responsible; root is not exempt; when the responsible process holds Full Disk Access no prompt or refusal occurs at all, and the reset still leaves every protected location, some of which it could then have cleared

#### Scenario: Why whole folders

- **WHEN** the guarded `Movies`, `Music` and `Pictures` are read
- **THEN** only the media and Photos libraries inside them prompt, not the folders themselves; they are guarded whole because a library's name and place inside them are the user's choice, so no fixed path names every one

#### Scenario: Two kinds that are neither prompts nor Full Disk Access

- **WHEN** what kept the 51 entries a whole-home reset run as runner on 2026-12-02 could not remove is read back as root with `ls -ldeO`
- **THEN** two kinds appear. Stock folders such as `Library/Caches`, `Library/Logs`, `Library/Fonts`, `Library/Preferences` and `Public/Drop Box` carry `0: group:everyone deny delete`, which keeps the folder and lets its contents go; the reset empties them in place. Folders with no ACL, such as `Library/Biome`, `Library/Weather`, `Library/Accounts` and `Library/Application Support/FaceTime`, whose contents not even root can list, are data vaults or System Integrity Protection locations: XNU's `bsd/sys/stat.h` defines `UF_DATAVAULT` with "entitlement required for reading", and which of these carry that flag is [INFERENCE]; the reset leaves and lists them, and the refused listing raises no prompt

#### Scenario: Evidence recorded so far

- **WHEN** the evidence is read
- **THEN** a whole-home reset run as runner on 2026-12-02, before the reset kept out of these locations, left `.Trash`, `Desktop`, `Documents`, `Downloads`, `Library`, `Movies`, `Music`, `Pictures` and `Public` in place; which of them a prompt, Full Disk Access or the stock deny-delete ACL kept was not told apart, and whether a prompt was raised was not observed

#### Scenario: A tccutil reset reaches every account

- **WHEN** the unified log of stibnite around the whole-home resets run as runner on 2026-12-02 is read
- **THEN** it shows the system `tccd` (`tccd_uid=0`) taking `TCCAccessResetInternal` requests from `sender_uid=502` and then deleting crs58's grants system-wide: Accessibility for Raycast, Maccy, BetterDisplay, VoiceInk, the Logitech device manager, Claude, Gemini, Google Drive and Script Editor; Input Monitoring for the Logitech software; PostEvent for Maccy; Full Disk Access for Raycast, the Logitech software, Gemini and Slack; stibnite's keyboards stopped responding minutes later. A `tccutil reset` from any account therefore reaches the system database and every account's grants, and the reset runs none

#### Scenario: Another location prompts

- **WHEN** a reset of the test account raises a privacy prompt, or macOS documents another prompting location in a home
- **THEN** this assumption is void; the `darwin-test-account` reset requirements lose their discharge until the location joins the guarded list

### Requirement: Designations for the test account

The corpus SHALL provide one designation record for each term the `darwin-test-account` requirements introduce, recording the term, the phenomenon it denotes and whether that phenomenon is world-only, shared or machine-only, in addition to the records of the requirement `Grounded vocabulary for behavioral requirements`.

#### Scenario: The added designation records are read

- **WHEN** the designation records this requirement adds are read
- **THEN** they are the rows of this table

| Term | Sense | Phenomenon it denotes | Status |
|---|---|---|---|
| test account | — | an account on a host that belongs to no person, which the operator uses by hand to try a home configuration or an application from a fresh start, and on which nothing else depends | shared |
| standalone activation | — | the activation of a home configuration by its own account, in which no host's configuration takes part | shared |
| borrowed host | — | a host running macOS that the fleet does not configure, on which a person has an account and an installation of Nix and nothing else of the fleet's | world-only |
| system contribution | — | something a host's configuration gives every account on that host, such as programs on the search path, shell start-up settings, applications, keyboard mappings, name resolution or trusted certificates, which an account on a borrowed host would not have | shared |
| residual contribution | — | a system contribution that a test on the test account cannot remove and therefore records | shared |
| unlock token | — | the standing macOS gives an account (its SecureToken) to unlock the encrypted startup disk with its password and to pass that standing to other accounts | shared |
| application state | — | what one application keeps for one account: its preferences, its files in the account's private home, its keychain items, the keyboard shortcuts it changed and the privacy grants given to it | shared |
| fresh start | — | the condition of an account, or of one application in it, that holds none of the state an earlier use left | world-only |
| reset | test account | the removal from the test account of one application's state, or of everything in its private home but what macOS needs, the account's own key and the locations macOS guards with a privacy prompt or Full Disk Access | shared |
| logged in | test account | the condition in which the test account has a desktop session on its host, in front or switched away from | shared |
| canary secret | — | a value delivered to an account through the same means as a secret, whose disclosure lets no one act as anyone | shared |
| test | test account | a trial the operator runs by hand on the test account, such as the first launch of an application or a keyboard check, whose outcome the operator records; distinct from the repository's checks and runtime tests | world-only |
| application | — | a program with its own windows that a person starts in a desktop session, installed on a host for every account on it | shared |
| runner | test account | the test account on stibnite, uid 502 | shared |
| runner | key class | a key with no person, machine or host-key counterpart in the repository, such as the CI runner's, the Devin profile's or the Claude Code environment's, as the secret correspondence check classes it | machine-only |

#### Scenario: A term resolves to two phenomena

- **WHEN** a term in this table is found to denote two phenomena in the repository's vocabulary
- **THEN** it is split into two rows with senses, as the requirement `Grounded vocabulary for behavioral requirements` requires
