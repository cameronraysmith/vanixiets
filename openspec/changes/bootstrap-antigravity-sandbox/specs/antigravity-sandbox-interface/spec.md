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

(R4) When `/etc/environment` exists, has a `PATH=` line and the shim can act as root, the shim SHALL prepend `$HOME/.nix-profile/bin` and `/nix/var/nix/profiles/default/bin`, each only when absent, to the value of the last `PATH=` line, keeping its quoting, and SHALL change no other line.
Relies on: A615; S: `update_etc_environment` in the shim.

#### Scenario: A second conversation in the same environment

- **WHEN** the last `PATH=` line already names both directories
- **THEN** `/etc/environment` is not rewritten

### Requirement: The install runs sandbox-setup from main against the two caches

(R5) The shim SHALL run `nix run` of `git+https://github.com/cameronraysmith/vanixiets?ref=main&shallow=1#sandbox-setup` with the two caches and their keys from `lib/caches.nix` and `accept-flake-config false`, never from the local clone.
Relies on: A184, A616; S: the `claude-sandbox-setup-script` check, which fails when the shim's `nix run` command differs from the lines it generates.

#### Scenario: `lib/caches.nix` changes a key

- **WHEN** a commit changes either cache's URL or key in `lib/caches.nix` without changing the shim
- **THEN** the `claude-sandbox-setup-script` check fails evaluation naming `scripts/sandbox-bootstrap.sh`

### Requirement: sandbox-setup activates the invoking user's profile

(R6) The `sandbox-setup` app SHALL select the profile from the invoking user, `root` taking `claude-sandbox` and `antigravity` taking `antigravity`, and SHALL then set it up exactly as `claude-sandbox-setup` does, as that profile's user and home and into that profile's `setup.log`.
For any other user it SHALL write one line to stderr and exit 0, doing nothing else.
Relies on: A612, A175; S: `flake.lib.sandboxSetupProfiles`, the `claude-sandbox-setup-script` check.

#### Scenario: An unknown user

- **WHEN** `sandbox-setup` runs as `devbox`
- **THEN** it prints `sandbox-setup: no sandbox profile for user devbox; nothing to do` on stderr and exits 0

#### Scenario: The antigravity user

- **WHEN** `sandbox-setup` runs as `antigravity` and `main`'s tip is published
- **THEN** it activates `antigravity@x86_64-linux`'s closure as `USER=antigravity HOME=/home/antigravity`, and `/home/antigravity/.local/state/sandbox-bootstrap/setup.log` gains one marker line

### Requirement: Each profile's directories match its home configuration

(R7) Each entry of `flake.lib.sandboxSetupProfiles` SHALL name its home configuration's `home.username`, `home.homeDirectory` and `vanixiets.sandbox.bootstrapReport.directory`.
Relies on: S: the `claude-sandbox-setup-script` check.

#### Scenario: A profile's report directory moves

- **WHEN** a profile's bootstrap report directory changes without its entry
- **THEN** the `claude-sandbox-setup-script` check fails evaluation naming the profile and both values

### Requirement: The antigravity closure is published by CI

(R8) `checks.x86_64-linux.home-manager-antigravity` SHALL be the `antigravity@x86_64-linux` activation package, so nixbot builds it and the fleet's cache serves it.
Relies on: A175; S: `modules/checks/home.nix`.

#### Scenario: A profile change lands on main

- **WHEN** a commit on `main` changes the antigravity profile and nixbot has built its checks
- **THEN** `cache.scientistexperience.net` serves the new activation package's narinfo, and the next conversation's `sandbox-setup` can accept it
