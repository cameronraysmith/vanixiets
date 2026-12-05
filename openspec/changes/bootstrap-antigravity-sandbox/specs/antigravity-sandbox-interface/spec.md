## ADDED Requirements

### Requirement: The repository declares one install command

(R1) The repository SHALL hold `.agents/environment.json` as a JSON object whose only key is `install`, with the value `bash scripts/sandbox-bootstrap.sh`, so that the same object is also a valid Cursor `environment.json`, whose schema rejects unknown keys.
`.agents/environment.json` SHALL be tracked while the rest of `.agents/` stays ignored.
Relies on: A616; S: the file, `.gitignore`.

#### Scenario: A conversation starts on the repository

- **WHEN** the platform clones `main` and reads `.agents/environment.json`
- **THEN** it finds exactly `{"install": "bash scripts/sandbox-bootstrap.sh"}`

### Requirement: The install step never fails the environment

(R2) `scripts/sandbox-bootstrap.sh` SHALL never prompt, SHALL change nothing on a second run that the first did not, SHALL append its output to `~/.local/state/sandbox-bootstrap/install.log`, and SHALL exit 0 on every path, including a failed Nix install, a refused `/etc/environment` edit and a failed `sandbox-setup` run.
It SHALL NOT edit `~/.bashrc` or `~/.profile`.
Relies on: A616, A617; S: the shim's final `exit 0` and its early exits.

#### Scenario: Nothing can be installed

- **WHEN** neither `nix` nor `make` is on the PATH
- **THEN** the shim logs that nothing was done and exits 0

### Requirement: Nix is installed only with the repository's pin

(R3) When `nix` is absent after sourcing `/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh`, the shim SHALL run `make install-nix` from the repository root and source that file again; it SHALL NOT install Nix any other way.
Relies on: A611, A612, A613; S: the Makefile's `install-nix` target, whose `trusted-users` includes `@sudo`.

#### Scenario: A fresh environment

- **WHEN** a conversation starts with no Nix, as the `antigravity` user with passwordless sudo
- **THEN** the shim installs the Makefile's pinned Nix with the daemon and runs the rest with it

### Requirement: The Nix profiles reach every agent command's PATH

(R4) When `/etc/environment` has a `PATH=` line and the shim can act as root, the shim SHALL put `$HOME/.nix-profile/bin` and then `/nix/var/nix/profiles/default/bin` in the last such line's value, directly after a leading `/opt/antigravity/bin` and first otherwise, removing them from elsewhere in it.
It SHALL keep the value's quoting, change no other line, and leave the file alone when the value already has that form.
Relies on: A615, A620; S: `update_etc_environment` in the shim.

#### Scenario: A fresh Antigravity environment

- **WHEN** the last `PATH=` line is `PATH=/opt/antigravity/bin:/usr/local/sbin:/usr/bin`
- **THEN** it becomes `PATH=/opt/antigravity/bin:/home/antigravity/.nix-profile/bin:/nix/var/nix/profiles/default/bin:/usr/local/sbin:/usr/bin`, so `/opt/antigravity/bin/gh` stays first on PATH

#### Scenario: A quoted value without the platform's directory

- **WHEN** the last `PATH=` line is `PATH='/usr/local/sbin:/usr/bin'`
- **THEN** it becomes `PATH='/home/antigravity/.nix-profile/bin:/nix/var/nix/profiles/default/bin:/usr/local/sbin:/usr/bin'`, and a double-quoted value keeps its double quotes the same way

#### Scenario: A file an earlier shim rewrote

- **WHEN** the last `PATH=` line begins with the two Nix directories followed by `/opt/antigravity/bin`
- **THEN** the two directories move to directly after `/opt/antigravity/bin`

#### Scenario: A second conversation in the same environment

- **WHEN** the last `PATH=` line already has that form
- **THEN** `/etc/environment` is not rewritten

### Requirement: The install runs sandbox-setup from main against the two caches

(R5) The shim SHALL run `nix run` of `git+https://github.com/cameronraysmith/vanixiets?ref=main&shallow=1#sandbox-setup` with the two caches and their keys from `lib/caches.nix` and `accept-flake-config false`, never from the local clone.
Relies on: A184, A616; S: the `claude-sandbox-setup-script` check, which fails when the shim's `nix run` command differs from the lines it generates.

#### Scenario: `lib/caches.nix` changes a key

- **WHEN** a commit changes either cache's URL or key in `lib/caches.nix` without changing the shim
- **THEN** the `claude-sandbox-setup-script` check fails evaluation naming `scripts/sandbox-bootstrap.sh`

### Requirement: sandbox-setup activates the named profile

(R6) `sandbox-setup` SHALL select the profile that `SANDBOX_PROFILE` names, or, when that is unset or empty, the one named as the invoking user, and set it up exactly as `claude-sandbox-setup` does.
When none is selected it SHALL write one stderr line beginning `sandbox-setup: no sandbox profile` and listing the known profiles, and exit 0, doing nothing else.
Relies on: A612, A175; S: `flake.lib.sandboxSetupProfiles`, the `claude-sandbox-setup-script` check.

#### Scenario: An unknown name

- **WHEN** `sandbox-setup` runs with `SANDBOX_PROFILE=devbox`
- **THEN** it prints `sandbox-setup: no sandbox profile devbox; known profiles: antigravity claude-sandbox; nothing to do` on stderr and exits 0

### Requirement: Root selects the Claude profile only by name

(R11) No profile SHALL be named `root`, so `sandbox-setup` selects `claude-sandbox` only by `SANDBOX_PROFILE=claude-sandbox`, and `claude-sandbox-setup` SHALL keep its fixed profile and ignore `SANDBOX_PROFILE`.
Relies on: S: the `claude-sandbox-setup-script` check.

#### Scenario: A root-running platform names nothing

- **WHEN** `sandbox-setup` runs as `root` with no `SANDBOX_PROFILE`
- **THEN** it prints the no-profile line naming `root` and activates nothing

### Requirement: The shim names the platform's profile

(R10) The shim SHALL run `sandbox-setup` with `SANDBOX_PROFILE=antigravity` where `/opt/antigravity/bin` exists and the environment sets none, else with the environment's value, and SHALL stream its output to `install.log` as it is printed.
When that output holds the no-profile line, the shim SHALL log `sandbox-setup selected no profile; nothing set up` instead of the exit code.
Relies on: A620; S: the `claude-sandbox-setup-script` check, which holds the no-profile prefix in both.

#### Scenario: An Antigravity environment

- **WHEN** the shim runs in an environment with `/opt/antigravity/bin` and `main`'s tip is published
- **THEN** `sandbox-setup` activates `antigravity@x86_64-linux`'s closure as `USER=antigravity HOME=/home/antigravity`, and `/home/antigravity/.local/state/sandbox-bootstrap/setup.log` gains one marker line

#### Scenario: The platform stops a long setup

- **WHEN** the platform kills the install step while `sandbox-setup` runs
- **THEN** `install.log` already holds every line `sandbox-setup` printed before the kill

### Requirement: Each profile's directories match its home configuration

(R7) Each entry of `flake.lib.sandboxSetupProfiles` SHALL name its home configuration's `home.username`, `home.homeDirectory` and `vanixiets.sandbox.bootstrapReport.directory`.
Relies on: S: the `claude-sandbox-setup-script` check.

#### Scenario: A profile's report directory moves

- **WHEN** a profile's bootstrap report directory changes without its entry
- **THEN** the `claude-sandbox-setup-script` check fails evaluation naming the profile and both values

### Requirement: The platform's gh owns GitHub credentials

(R9) The antigravity profile SHALL NOT configure a git credential helper that runs its own `gh`, and the shim SHALL keep `/opt/antigravity/bin` ahead of the Nix directories on PATH, so `gh` and git's GitHub access go through the platform's wrapper.
Relies on: A620; S: `programs.gh.gitCredentialHelper.enable = lib.mkForce false` in the profile, `update_etc_environment` in the shim.

#### Scenario: An agent command runs gh

- **WHEN** an agent command in an environment set up by the shim runs `gh`
- **THEN** `/opt/antigravity/bin/gh` runs, not the profile's `gh`

### Requirement: The antigravity closure is published by CI

(R8) `checks.x86_64-linux.home-manager-antigravity` SHALL be the `antigravity@x86_64-linux` activation package, so nixbot builds it and the fleet's cache serves it.
Relies on: A175; S: `modules/checks/home.nix`.

#### Scenario: A profile change lands on main

- **WHEN** a commit on `main` changes the antigravity profile and nixbot has built its checks
- **THEN** `cache.scientistexperience.net` serves the new activation package's narinfo, and the next conversation's `sandbox-setup` can accept it
