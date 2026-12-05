## ADDED Requirements

### Requirement: The repository declares one install command

(R1) The repository SHALL hold `.agents/environment.json` as a JSON object whose only key is `install`, with the value `make sandbox-bootstrap || true`, so that the same object is also a valid Cursor `environment.json`, whose schema rejects unknown keys.
`.agents/environment.json` SHALL be tracked while the rest of `.agents/` stays ignored.
Relies on: A616, A622; S: the file, `.gitignore`, the `claude-sandbox-setup-script` check.

#### Scenario: A conversation starts on the repository

- **WHEN** the platform clones `main` and reads `.agents/environment.json`
- **THEN** it finds exactly `{"install": "make sandbox-bootstrap || true"}`

### Requirement: The install step never fails the environment

(R2) The Makefile's `sandbox-bootstrap` target SHALL never prompt, SHALL change nothing on a second run that the first did not, and SHALL exit with the status of its first failing step, which the install command's `|| true` turns into 0.
Neither the target nor `sandbox-setup` SHALL edit `~/.bashrc` or `~/.profile`.
Relies on: A616, A617, A622; S: the target's recipe, `.agents/environment.json`.

#### Scenario: Nothing can be installed

- **WHEN** Nix is absent and `make install-nix` fails
- **THEN** `install.log` holds the installer's output, the target exits with the installer's status without running `sandbox-setup`, and the install command exits 0

### Requirement: Nix is installed only with the repository's pin

(R3) When `nix` is not on the PATH and `/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh` does not exist, the target SHALL run `make install-nix` from the repository root, and it SHALL source that file, when readable, before running `nix`; it SHALL NOT install Nix any other way.
Relies on: A611, A612, A613; S: the Makefile's `install-nix` target, whose `trusted-users` includes `@sudo`.

#### Scenario: A fresh environment

- **WHEN** a conversation starts with no Nix, as the `antigravity` user with passwordless sudo
- **THEN** the target installs the Makefile's pinned Nix with the daemon and runs `sandbox-setup` with it

### Requirement: The Nix profiles reach every agent command's PATH

(R4) For a profile whose `etcEnvironmentPath` is true (`antigravity`), `sandbox-setup` SHALL put `$H/.nix-profile/bin` and then `/nix/var/nix/profiles/default/bin` in the last `PATH=` line of `/etc/environment`, directly after a leading `/opt/antigravity/bin` and first otherwise, moving any other copy of them there.
It SHALL keep the value's quoting and change no other line.
Relies on: A612, A615, A620; S: `update_etc_environment` in `sandbox-setup`.

#### Scenario: The file is not writable

- **WHEN** `/etc/environment` is neither writable by the invoking user nor through `sudo -n`
- **THEN** `sandbox-setup` prints one line saying it could not rewrite the file, leaves it unchanged, and continues its setup to exit 0

#### Scenario: A fresh Antigravity environment

- **WHEN** the last `PATH=` line is `PATH=/opt/antigravity/bin:/usr/local/sbin:/usr/bin`
- **THEN** it becomes `PATH=/opt/antigravity/bin:/home/antigravity/.nix-profile/bin:/nix/var/nix/profiles/default/bin:/usr/local/sbin:/usr/bin`, so `/opt/antigravity/bin/gh` stays first on PATH

#### Scenario: A quoted value without the platform's directory

- **WHEN** the last `PATH=` line is `PATH='/usr/local/sbin:/usr/bin'`
- **THEN** it becomes `PATH='/home/antigravity/.nix-profile/bin:/nix/var/nix/profiles/default/bin:/usr/local/sbin:/usr/bin'`, and a double-quoted value keeps its double quotes the same way

#### Scenario: A file an earlier install step rewrote

- **WHEN** the last `PATH=` line begins with the two Nix directories followed by `/opt/antigravity/bin`
- **THEN** the two directories move to directly after `/opt/antigravity/bin`

#### Scenario: After the target's own PATH step

- **WHEN** the last `PATH=` line is `PATH=/opt/antigravity/bin:/nix/var/nix/profiles/default/bin:/usr/bin`
- **THEN** it becomes `PATH=/opt/antigravity/bin:/home/antigravity/.nix-profile/bin:/nix/var/nix/profiles/default/bin:/usr/bin`, and a second run leaves it unchanged

#### Scenario: A second conversation in the same environment

- **WHEN** the last `PATH=` line already has that form
- **THEN** `/etc/environment` is not rewritten

### Requirement: The install runs sandbox-setup from main against the two caches

(R5) The target SHALL run `nix run` of `git+https://github.com/cameronraysmith/vanixiets?ref=main&shallow=1#sandbox-setup` with the two caches and their keys from `lib/caches.nix` and `accept-flake-config false`, never from the local clone.
Relies on: A184, A616; S: the `claude-sandbox-setup-script` check, which fails when the recipe's `nix run` command differs from the lines it generates.

#### Scenario: `lib/caches.nix` changes a key

- **WHEN** a commit changes either cache's URL or key in `lib/caches.nix` without changing the Makefile
- **THEN** the `claude-sandbox-setup-script` check fails evaluation naming the `sandbox-bootstrap` recipe

### Requirement: sandbox-setup activates the named profile

(R6) `sandbox-setup` SHALL select the profile that `SANDBOX_PROFILE` names, or, when that is unset or empty, `antigravity` where `/opt/antigravity/bin` exists, or else the one named as the invoking user, and set it up exactly as `claude-sandbox-setup` does.
Relies on: A612, A175, A620; S: `flake.lib.sandboxSetupProfiles`, `modules/apps/sandbox-setup-select.sh`.

#### Scenario: An Antigravity environment names nothing

- **WHEN** `sandbox-setup` runs with no `SANDBOX_PROFILE` where `/opt/antigravity/bin` exists
- **THEN** it selects `antigravity`, whatever the invoking user's name

### Requirement: sandbox-setup does nothing without a profile

(R12) When no profile is selected, `sandbox-setup` SHALL write one stderr line beginning `sandbox-setup: no sandbox profile` and listing the known profiles, and exit 0, doing nothing else.
Relies on: S: the `case` that `modules/apps/sandbox-setup.nix` generates.

#### Scenario: An unknown name

- **WHEN** `sandbox-setup` runs with `SANDBOX_PROFILE=devbox`
- **THEN** it prints `sandbox-setup: no sandbox profile devbox; known profiles: antigravity claude-sandbox; nothing to do` on stderr and exits 0

### Requirement: Root selects the Claude profile only by name

(R11) No profile SHALL be named `root`, so `sandbox-setup` selects `claude-sandbox` only by `SANDBOX_PROFILE=claude-sandbox`, and `claude-sandbox-setup` SHALL keep its fixed profile, ignore `SANDBOX_PROFILE` and leave `/etc/environment` alone.
Relies on: S: the `claude-sandbox-setup-script` check.

#### Scenario: A root-running platform names nothing

- **WHEN** `sandbox-setup` runs as `root` with no `SANDBOX_PROFILE`
- **THEN** it prints the no-profile line naming `root` and activates nothing

### Requirement: The install step streams the setup's output

(R10) The target SHALL print the output of `make install-nix` and of `sandbox-setup` and append it to `~/.local/state/sandbox-bootstrap/install.log` line by line as it is printed, still running when that directory cannot be made.
Relies on: A616; S: the target's recipe.

#### Scenario: An Antigravity environment

- **WHEN** the target runs in an environment with `/opt/antigravity/bin` and `main`'s tip is published
- **THEN** `sandbox-setup` selects `antigravity`, activates `antigravity@x86_64-linux`'s closure as `USER=antigravity HOME=/home/antigravity`, and `/home/antigravity/.local/state/sandbox-bootstrap/setup.log` gains one marker line

#### Scenario: The platform stops a long setup

- **WHEN** the platform kills the install step while `sandbox-setup` runs
- **THEN** `install.log` already holds every line `sandbox-setup` printed before the kill

### Requirement: Nix is on an Antigravity PATH before sandbox-setup runs

(R14) Before running `sandbox-setup`, the target SHALL insert `/nix/var/nix/profiles/default/bin` directly after `/opt/antigravity/bin:` in each line of `/etc/environment` that begins `PATH=/opt/antigravity/bin:` and lacks that directory, when `sudo -n true` succeeds, and SHALL otherwise leave the file alone; this step SHALL NOT fail the target.
Relies on: A612, A615, A620; S: the target's recipe, held by the `claude-sandbox-setup-script` check.

#### Scenario: sandbox-setup fails before its own rewrite

- **WHEN** `nix run` of `sandbox-setup` fails on a cache miss in a fresh Antigravity environment
- **THEN** the next agent command still finds `nix` in `/nix/var/nix/profiles/default/bin`

#### Scenario: Another PATH form

- **WHEN** no line begins `PATH=/opt/antigravity/bin:`, or every such line has the directory already
- **THEN** the step leaves `/etc/environment` unchanged, and `sandbox-setup`'s rewrite alone applies

### Requirement: Each profile's directories match its home configuration

(R7) Each entry of `flake.lib.sandboxSetupProfiles` SHALL name its home configuration's `home.username`, `home.homeDirectory` and `vanixiets.sandbox.bootstrapReport.directory`.
Relies on: S: the `claude-sandbox-setup-script` check.

#### Scenario: A profile's report directory moves

- **WHEN** a profile's bootstrap report directory changes without its entry
- **THEN** the `claude-sandbox-setup-script` check fails evaluation naming the profile and both values

### Requirement: The platform's gh owns GitHub credentials

(R9) The antigravity profile SHALL NOT configure a git credential helper that runs its own `gh`, and `sandbox-setup` SHALL keep `/opt/antigravity/bin` ahead of the Nix directories on PATH, so `gh` and git's GitHub access go through the platform's launcher.
Relies on: A620; S: `programs.gh.gitCredentialHelper.enable = lib.mkForce false` in the profile, `update_etc_environment` in `sandbox-setup`.

#### Scenario: An agent command runs gh

- **WHEN** an agent command in an environment set up by the install step runs `gh`
- **THEN** `/opt/antigravity/bin/gh` runs, not the profile's `gh`

### Requirement: The platform's launcher can write git's global configuration

(R13) The antigravity profile's activation SHALL create an empty regular `~/.gitconfig` when none exists, and leave an existing one alone, so that the launcher's `git config --global` writes succeed while `~/.config/git/config` is a store link.
Relies on: A620, A621; S: `home.activation.writableGitconfig` in the profile.

#### Scenario: The launcher writes its credential helper

- **WHEN** an agent command in an environment set up by the install step runs `gh` with the platform's GitHub credential
- **THEN** the launcher's `git config --global` writes land in `~/.gitconfig` without a lock error, and git uses the launcher's credential helper

### Requirement: The antigravity closure is published by CI

(R8) `checks.x86_64-linux.home-manager-antigravity` SHALL be the `antigravity@x86_64-linux` activation package, so nixbot builds it and the fleet's cache serves it.
Relies on: A175; S: `modules/checks/home.nix`.

#### Scenario: A profile change lands on main

- **WHEN** a commit on `main` changes the antigravity profile and nixbot has built its checks
- **THEN** `cache.scientistexperience.net` serves the new activation package's narinfo, and the next conversation's `sandbox-setup` can accept it
