## ADDED Requirements

### Requirement: The repository declares one install command

(R1) The repository SHALL hold `.agents/environment.json` as a JSON object whose only key is `install`, with the value `bash scripts/sandbox-bootstrap.sh || true`, so that the same object is also a valid Cursor `environment.json`, whose schema rejects unknown keys.
`.agents/environment.json` SHALL be tracked while the rest of `.agents/` stays ignored.

**Relies on**: A616, A622.

**Discharged by**: the file, `.gitignore`, the `claude-sandbox-setup-script` check.

#### Scenario: A conversation starts on the repository

- **WHEN** the platform clones `main` and reads `.agents/environment.json`
- **THEN** it finds exactly `{"install": "bash scripts/sandbox-bootstrap.sh || true"}`

#### Scenario: An operator runs the install by hand

- **WHEN** an operator runs `make sandbox-bootstrap`
- **THEN** the Makefile runs `bash scripts/sandbox-bootstrap.sh`, the same script

### Requirement: The install step never fails the environment

(R2) `scripts/sandbox-bootstrap.sh` SHALL never prompt, SHALL change nothing on a second run that the first did not, and SHALL exit with the status of its first failing step, which the install command's `|| true` turns into 0.
Neither the script nor `sandbox-setup` SHALL edit `~/.bashrc` or `~/.profile`.

**Relies on**: A616, A617, A622.

**Discharged by**: the script, `.agents/environment.json`.

#### Scenario: Nothing can be installed

- **WHEN** Nix is absent and `scripts/bootstrap/install-nix.sh` fails
- **THEN** `install.log` holds the installer's output, the script exits with the installer's status without running `sandbox-setup`, and the install command exits 0

#### Scenario: An image without make

- **WHEN** Nix is absent and `make` is not on the PATH
- **THEN** the script installs Nix all the same, since it calls no `make`

### Requirement: Nix is installed only with the repository's pin

(R3) When `nix` is not on the PATH and `/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh` does not exist, the script SHALL run `bash scripts/bootstrap/install-nix.sh` from the repository it belongs to, and it SHALL source that file, when readable, before running `nix`; it SHALL NOT install Nix any other way, and SHALL NOT call `make`.

**Relies on**: A611, A612, A613.

**Discharged by**: `scripts/bootstrap/install-nix.sh`, whose `trusted-users` includes `@sudo`; the `claude-sandbox-setup-script` check.

#### Scenario: A fresh environment

- **WHEN** a conversation starts with no Nix, as the `antigravity` user with passwordless sudo
- **THEN** the script installs the repository's pinned Nix with the daemon and runs `sandbox-setup` with it

### Requirement: The Nix profiles reach every agent command's PATH

(R4) For each file a profile's `platformPathFiles` lists, `sandbox-setup` SHALL put `$H/.nix-profile/bin` and then `/nix/var/nix/profiles/default/bin` in the file's last `PATH=` line, directly after a leading `/opt/antigravity/bin` and first otherwise, moving any other copy of them there.
It SHALL keep the value's quoting, change no other line, skip a listed file that does not exist with one line naming it, and never create one.

**Relies on**: A612, A615, A620, A623.

**Discharged by**: `put_profiles_on_paths` in `sandbox-setup`, the `claude-sandbox-setup-script` check.

#### Scenario: The files each profile lists

- **WHEN** `sandbox-setup` sets up `antigravity`, or `claude-sandbox`
- **THEN** it rewrites `/etc/environment` and `/etc/antigravity-devbox/environment` for `antigravity`, and no file for `claude-sandbox`

#### Scenario: A listed file in a shape not recognised

- **WHEN** a listed file exists but has no `PATH=` line
- **THEN** `sandbox-setup` prints one line naming the file and that its shape is not recognised, leaves it unchanged, still rewrites the other listed files, and continues its setup to exit 0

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

#### Scenario: After the install script's own PATH step

- **WHEN** the last `PATH=` line is `PATH=/opt/antigravity/bin:/nix/var/nix/profiles/default/bin:/usr/bin`
- **THEN** it becomes `PATH=/opt/antigravity/bin:/home/antigravity/.nix-profile/bin:/nix/var/nix/profiles/default/bin:/usr/bin`, and a second run leaves it unchanged

#### Scenario: A second conversation in the same environment

- **WHEN** the last `PATH=` line already has that form
- **THEN** `/etc/environment` is not rewritten

### Requirement: A person's terminal finds the profile's tools

(R15) A login shell a person opens in a terminal of an environment set up by the install step SHALL find the profile's tools on PATH, with `/opt/antigravity/bin` first, then `$H/.nix-profile/bin`, then `/nix/var/nix/profiles/default/bin`.

**Relies on**: A620, A623.

**Discharged by**: `put_profiles_on_paths` on `/etc/antigravity-devbox/environment`; the `claude-sandbox-setup-script` check, which runs the platform's PATH rule on a fixture copy of that file before and after the rewrite.

#### Scenario: A person opens a terminal

- **WHEN** a person opens a new terminal in an environment the install step set up, and runs `which nix just sd gh`
- **THEN** `nix`, `just` and `sd` resolve from the profile's directories and `gh` from `/opt/antigravity/bin`

### Requirement: The install runs sandbox-setup from main against the two caches

(R5) The script SHALL run `nix run` of `git+https://github.com/cameronraysmith/vanixiets?ref=main&shallow=1#sandbox-setup` with the two caches and their keys from `lib/caches.nix` and `accept-flake-config false`, never from the local clone.

**Relies on**: A184, A616.

**Discharged by**: the `claude-sandbox-setup-script` check, which fails when the script's `nix run` command differs from the lines it generates.

#### Scenario: `lib/caches.nix` changes a key

- **WHEN** a commit changes either cache's URL or key in `lib/caches.nix` without changing the script
- **THEN** the `claude-sandbox-setup-script` check fails evaluation naming `scripts/sandbox-bootstrap.sh`

### Requirement: sandbox-setup activates the named profile

(R6) `sandbox-setup` SHALL select the profile that `SANDBOX_PROFILE` names, or, when that is unset or empty, `antigravity` where `/opt/antigravity/bin` exists, or else the one named as the invoking user, and set it up exactly as `claude-sandbox-setup` does.

**Relies on**: A612, A175, A620.

**Discharged by**: `flake.lib.sandboxSetupProfiles`, `modules/apps/sandbox-setup-select.sh`.

#### Scenario: An Antigravity environment names nothing

- **WHEN** `sandbox-setup` runs with no `SANDBOX_PROFILE` where `/opt/antigravity/bin` exists
- **THEN** it selects `antigravity`, whatever the invoking user's name

### Requirement: sandbox-setup does nothing without a profile

(R12) When no profile is selected, `sandbox-setup` SHALL write one stderr line beginning `sandbox-setup: no sandbox profile` and listing the known profiles, and exit 0, doing nothing else.

**Discharged by**: the `case` that `modules/apps/sandbox-setup.nix` generates.

#### Scenario: An unknown name

- **WHEN** `sandbox-setup` runs with `SANDBOX_PROFILE=devbox`
- **THEN** it prints `sandbox-setup: no sandbox profile devbox; known profiles: antigravity claude-sandbox; nothing to do` on stderr and exits 0

### Requirement: Root selects the Claude profile only by name

(R11) No profile SHALL be named `root`, so `sandbox-setup` selects `claude-sandbox` only by `SANDBOX_PROFILE=claude-sandbox`, and `claude-sandbox-setup` SHALL keep its fixed profile, ignore `SANDBOX_PROFILE` and leave `/etc/environment` alone.

**Discharged by**: the `claude-sandbox-setup-script` check.

#### Scenario: A root-running platform names nothing

- **WHEN** `sandbox-setup` runs as `root` with no `SANDBOX_PROFILE`
- **THEN** it prints the no-profile line naming `root` and activates nothing

### Requirement: The install step streams the setup's output

(R10) The script SHALL print the output of `scripts/bootstrap/install-nix.sh` and of `sandbox-setup` and append it to `~/.local/state/sandbox-bootstrap/install.log` line by line as it is printed, still running when that directory cannot be made.

**Relies on**: A616.

**Discharged by**: the script.

#### Scenario: An Antigravity environment

- **WHEN** the script runs in an environment with `/opt/antigravity/bin` and `main`'s tip is published
- **THEN** `sandbox-setup` selects `antigravity`, activates `antigravity@x86_64-linux`'s closure as `USER=antigravity HOME=/home/antigravity`, and `/home/antigravity/.local/state/sandbox-bootstrap/setup.log` gains one marker line

#### Scenario: The platform stops a long setup

- **WHEN** the platform kills the install step while `sandbox-setup` runs
- **THEN** `install.log` already holds every line `sandbox-setup` printed before the kill

### Requirement: Nix is on an Antigravity PATH before sandbox-setup runs

(R14) Before running `sandbox-setup`, the script SHALL insert `/nix/var/nix/profiles/default/bin` directly after `/opt/antigravity/bin:` in each line of `/etc/environment` (or the file `ETC_ENVIRONMENT` names) that begins `PATH=/opt/antigravity/bin:`, optionally quoted, and lacks it, through `sudo -n`; this step SHALL NOT fail the script.

**Relies on**: A612, A615, A620.

**Discharged by**: the script; the `claude-sandbox-setup-script` check holds and runs it.

#### Scenario: sandbox-setup fails before its own rewrite

- **WHEN** `nix run` of `sandbox-setup` fails on a cache miss in a fresh Antigravity environment
- **THEN** the next agent command still finds `nix` in `/nix/var/nix/profiles/default/bin`

#### Scenario: Another PATH form

- **WHEN** no line begins `PATH=/opt/antigravity/bin:`, or every such line has the directory already
- **THEN** the step leaves `/etc/environment` unchanged, and `sandbox-setup`'s rewrite alone applies

#### Scenario: A quoted line

- **WHEN** the line is `PATH="/opt/antigravity/bin:/usr/bin"` or single-quoted
- **THEN** it becomes `PATH="/opt/antigravity/bin:/nix/var/nix/profiles/default/bin:/usr/bin"` with its quote kept, and a second run changes nothing

#### Scenario: No passwordless sudo

- **WHEN** a line needs the directory but `sudo -n true` fails
- **THEN** the script prints `sandbox-bootstrap: cannot write <path> without sudo`, leaves the file unchanged and runs `sandbox-setup`

#### Scenario: A symlinked /etc/environment

- **WHEN** `/etc/environment` is a symlink
- **THEN** the step edits its target and the symlink stays a symlink

### Requirement: Each profile's directories match its home configuration

(R7) Each entry of `flake.lib.sandboxSetupProfiles` SHALL name its home configuration's `home.username`, `home.homeDirectory` and `vanixiets.sandbox.bootstrapReport.directory`.

**Discharged by**: the `claude-sandbox-setup-script` check.

#### Scenario: A profile's report directory moves

- **WHEN** a profile's bootstrap report directory changes without its entry
- **THEN** the `claude-sandbox-setup-script` check fails evaluation naming the profile and both values

### Requirement: The platform's gh owns GitHub credentials

(R9) The antigravity profile SHALL NOT configure a git credential helper that runs its own `gh`, and `sandbox-setup` SHALL keep `/opt/antigravity/bin` ahead of the Nix directories on PATH, so `gh` and git's GitHub access go through the platform's launcher.

**Relies on**: A620.

**Discharged by**: `programs.gh.gitCredentialHelper.enable = lib.mkForce false` in the profile, `put_profiles_on_paths` in `sandbox-setup`.

#### Scenario: An agent command runs gh

- **WHEN** an agent command in an environment set up by the install step runs `gh`
- **THEN** `/opt/antigravity/bin/gh` runs, not the profile's `gh`

### Requirement: The platform's launcher keeps the profile's git author

(R13) The antigravity profile's activation SHALL make `~/.gitconfig`, when it is absent or a regular file, a regular file whose `user.name` and `user.email` are the profile's own git author, setting only those two keys, and SHALL leave a symlink or any other kind of file alone.

**Relies on**: A620, A621.

**Discharged by**: `home.activation.gitconfigAuthor` in the profile.

#### Scenario: The launcher probes the author

- **WHEN** an agent command in an environment set up by the install step runs `gh` with the platform's GitHub credential
- **THEN** the launcher's `git config --global` writes land in `~/.gitconfig` without a lock error, its probe finds the profile's `user.name` and `user.email` and writes no other identity, and git uses the launcher's credential helper

#### Scenario: The launcher wrote its identity earlier

- **WHEN** `~/.gitconfig` holds the launcher's credential section and a `[user]` block naming the account's noreply address
- **THEN** the next activation sets `user.name` and `user.email` to the profile's and leaves the credential section unchanged

### Requirement: The antigravity closure is published by CI

(R8) `checks.x86_64-linux.home-manager-antigravity` SHALL be the `antigravity@x86_64-linux` activation package, so nixbot builds it and the fleet's cache serves it.

**Relies on**: A175.

**Discharged by**: `modules/checks/home.nix`.

#### Scenario: A profile change lands on main

- **WHEN** a commit on `main` changes the antigravity profile and nixbot has built its checks
- **THEN** `cache.scientistexperience.net` serves the new activation package's narinfo, and the next conversation's `sandbox-setup` can accept it
