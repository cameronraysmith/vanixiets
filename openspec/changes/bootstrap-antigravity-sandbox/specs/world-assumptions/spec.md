## ADDED Requirements

### Requirement: A611 — An Antigravity remote environment is an x86_64 Ubuntu host with systemd

It is true of an Antigravity remote environment, independent of what this fleet builds, that it runs Ubuntu 24.04.5 on x86_64 with 2 vCPUs, 7 GiB of memory and about 85 GB free, with `/sbin/init` (systemd) as PID 1.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Measured on 2026-12-05

- **WHEN** a fresh conversation's agent inspected its environment
- **THEN** it reported Ubuntu 24.04.5 x86_64, 2 vCPUs, 7 GiB, 85 GB free and PID 1 `/sbin/init`, with a `nix-daemon` unit present but inactive

#### Scenario: The platform changes its image

- **WHEN** an environment runs another architecture, or boots without systemd
- **THEN** this assumption is void, and the requirements relying on it lose their discharge

### Requirement: A612 — Agent commands run as antigravity, a passwordless sudoer

It is true of an Antigravity remote environment, independent of what this fleet builds, that every agent command runs as the user `antigravity`, uid 1001, home `/home/antigravity`, in the groups `sudo` and `docker`, and that `sudo -n true` succeeds for it.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Measured on 2026-12-05

- **WHEN** a fresh conversation's agent ran `id` and `sudo -n true`
- **THEN** it was uid 1001 `antigravity` in `sudo` and `docker`, and `sudo -n true` exited 0

#### Scenario: The platform changes its user

- **WHEN** an agent command runs as another user, or `sudo -n true` fails
- **THEN** this assumption is void, and the requirements relying on it lose their discharge

### Requirement: A613 — A conversation starts with no Nix

It is true of an Antigravity remote environment, independent of what this fleet builds, that a conversation starts with no Nix installed: no `/nix/var/nix/profiles` and no `nix` on the PATH.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Measured on 2026-12-05

- **WHEN** a fresh conversation's agent looked for Nix
- **THEN** `/nix/var/nix/profiles` did not exist and `nix` was not found

#### Scenario: The image ships Nix

- **WHEN** a conversation starts with Nix already installed
- **THEN** this assumption is void, and the install step's Nix installation is skipped rather than relied on

### Requirement: A614 — The platform clones the repository before setup

It is true of an Antigravity remote environment, independent of what this fleet builds, that the platform clones this repository at `origin/main` to `/home/antigravity/cameronraysmith/vanixiets` before any setup runs.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Measured on 2026-12-05

- **WHEN** a fresh conversation's agent listed its home
- **THEN** `/home/antigravity/cameronraysmith/vanixiets` held a clone at `origin/main`

#### Scenario: The clone moves

- **WHEN** the platform clones elsewhere, or after setup
- **THEN** this assumption is void, and the profile's workspace directory and the install step lose their discharge

### Requirement: A615 — Every agent command reads /etc/environment through cmdlauncher

It is true of an Antigravity remote environment, independent of what this fleet builds, that every agent command runs through `/usr/local/bin/cmdlauncher` as a `bash -l -c` login shell, and that `cmdlauncher` takes each command's environment from `/etc/environment`, whose last `PATH=` line sets PATH.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Measured on 2026-12-05

- **WHEN** a fresh conversation's agent read its process tree, `/etc/environment` and `/etc/profile.d/antigravity-devbox.sh`
- **THEN** each command ran as `/usr/local/bin/cmdlauncher … -u antigravity -w /home/antigravity /bin/bash -l -c <cmd>`, `cmdlauncher` parsed `/etc/environment` as plain `KEY=VALUE` lines without expansion for every command, the last `PATH=` line was a fully expanded PATH beginning `/opt/antigravity/bin:`, and `antigravity-devbox.sh` replaced PATH only when `/opt/antigravity/bin` was absent from it

#### Scenario: The launcher stops reading /etc/environment

- **WHEN** an edit to the last `PATH=` line of `/etc/environment` does not reach the next agent command's PATH
- **THEN** this assumption is void, and the requirement that the Nix profiles reach the PATH loses its discharge

### Requirement: A616 — Each conversation runs the repository's install command in a fresh environment

It is assumed, unverified, of an Antigravity remote environment, independent of what this fleet builds, that each new conversation starts a fresh environment in which the platform first runs each repository's `.agents/environment.json` `install` from that repository's root, with no snapshot carrying one conversation's install into the next.
Any requirement whose discharge depends on this assumption SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Read on 2026-12-05

- **WHEN** the platform's own environment-setup skill text was read, the only source for this assumption
- **THEN** it said that the platform runs the `install` command, verifying it with `bash -e -c -- "<install>"`, and then a project-scoped `/home/antigravity/env-setup.sh`, and mentioned no snapshot

#### Scenario: A conversation starts without running the install

- **WHEN** a conversation's `~/.local/state/sandbox-bootstrap/install.log` gains no line at its start
- **THEN** this assumption is void, and the requirements relying on it lose their discharge

### Requirement: A617 — Whether a failed install blocks the conversation is unknown

It is assumed, unverified, of an Antigravity remote environment, that a non-zero install command may stop the conversation from starting; nothing observed on 2026-12-05 says either way.
Any requirement whose discharge depends on this assumption SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: The platform's behaviour is observed

- **WHEN** a conversation is observed to start, or not, after a non-zero install
- **THEN** this assumption is replaced by the observed fact

### Requirement: A618 — The environment holds no secret variables

It is true of an Antigravity remote environment, independent of what this fleet builds, that no secret variable is present in an agent command's environment.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Measured on 2026-12-05

- **WHEN** a fresh conversation's agent listed its environment variables
- **THEN** none held a credential or key

#### Scenario: The platform offers secrets

- **WHEN** the platform provides a secret variable to the environment
- **THEN** this assumption is void, and a profile declaring secrets becomes possible

### Requirement: A619 — Whether agy reads the user-level context and skill manifest is unknown

It is assumed, unverified, of an Antigravity remote environment, that its agent reads `~/.gemini/GEMINI.md` as user context and `~/.gemini/config/skills.json` as its personal skill manifest, as the Antigravity app and agy do on the operator's workstations.
Any requirement whose discharge depends on this assumption SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: The agent does not see the delivered context

- **WHEN** a conversation whose bootstrap report lists `.gemini/GEMINI.md` and `.gemini/config/skills.json` shows no sign of either in the agent's context or skill list
- **THEN** this assumption is void, and delivering the profile's context to that agent needs its own change

### Requirement: A620 — The platform's gh launcher holds its GitHub plugin's credentials and writes git's global configuration

It is true of an Antigravity remote environment that `/opt/antigravity/bin/gh` is the platform's launcher, first on the agent's PATH, which supplies the connected GitHub credential to `gh`, writes git's credential helper with `git config --global`, and writes the account's identity there when the global author is unset.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Measured on 2026-12-05

- **WHEN** an environment's `/etc/environment` and `/opt/antigravity/bin/gh` were read, and `gh` was run in an environment set up with the profile
- **THEN** the last `PATH=` line began `/opt/antigravity/bin:`; the launcher exported the credential as `GH_TOKEN` from a token file the platform's proxy writes, and, when the token came from that file and `git` existed, ran `git config --global --replace-all` on git's credential helper key with an empty value, then `git config --global --add` of its own helper on that key; with `~/.config/git/config` a read-only store link and no `~/.gitconfig`, each call printed `error: could not lock config file /home/antigravity/.config/git/config: Permission denied` and git got no credential helper

#### Scenario: The launcher's identity rule, measured on 2026-12-05

- **WHEN** the launcher ran with the token from the proxy's file and `git` present
- **THEN** it probed `git config --global --get user.name` and `git config --global --get user.email`, and when either printed nothing it wrote the connected account's name and `<id>+<login>@users.noreply.github.com` with `git config --global`, which then took precedence over the profile's author for git

#### Scenario: The platform drops the launcher

- **WHEN** `/opt/antigravity/bin/gh` is absent, no longer supplies credentials, or no longer writes git's credential helper with `git config --global`
- **THEN** this assumption is void, and the requirement that the platform's gh owns GitHub credentials loses its discharge

### Requirement: A621 — git's global scope is ~/.gitconfig alone once it exists

It is true of git 2.56.1, independent of what this fleet builds, that `git config --global` writes to `~/.gitconfig` when that file exists and otherwise to `~/.config/git/config`, that `git config --global --get` then reads only `~/.gitconfig`, and that git's own lookups read `~/.gitconfig` after the XDG file, so a value there takes precedence.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Writes, measured on 2026-12-05

- **WHEN** git 2.56.1 ran `git config --global` under a `HOME` whose `~/.config/git/config` was read-only, first with no `~/.gitconfig` and then with an empty one
- **THEN** the first write failed with `could not lock config file …/.config/git/config: Permission denied`, the two credential-helper writes the launcher makes then landed in `~/.gitconfig`, and `git config --get user.name` returned the `~/.gitconfig` value over the XDG file's

#### Scenario: Reads, measured on 2026-12-05

- **WHEN** git 2.56.1 ran on the platform with `~/.config/git/config` setting `user.email`, first with no `~/.gitconfig` and then with an empty one
- **THEN** `git config --global --get user.email` printed the address in the first case and nothing in the second, while `git config --get user.email` printed it in both; git's documentation describes `--global` as reading both files, and this measurement differs from it

#### Scenario: git changes its global file

- **WHEN** `git config --global` writes to the XDG file although `~/.gitconfig` exists, or `--global --get` reads the XDG file beside an existing `~/.gitconfig`
- **THEN** this assumption is void, and the profile's seeded `~/.gitconfig` must be re-examined

### Requirement: A622 — The install runs from the repository root under bash

It is true of an Antigravity remote environment, independent of what this fleet builds, that `bash` is on the PATH of a fresh conversation, and that the platform runs `.agents/environment.json`'s `install` in the repository root with `bash -e -c`.
The install step does not rely on `make`, which the image also had when measured.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Measured on 2026-12-05

- **WHEN** the platform's install invocation was read
- **THEN** the install ran as `bash -e -c "<install>"` from the repository root

#### Scenario: The platform changes its install invocation

- **WHEN** a conversation's `install.log` gains no line although the platform reports running the install, or the install runs outside the repository root
- **THEN** this assumption is void, and the install command loses its discharge

### Requirement: A623 — A terminal's login shell takes PATH from /etc/antigravity-devbox/environment

It is true of an Antigravity remote environment that a terminal's login shell takes PATH from `/etc/antigravity-devbox/environment` through `/etc/profile.d/antigravity-devbox.sh`, which applies that file's PATH only when `/opt/antigravity/bin` is not yet on PATH, and does not read `/etc/environment`.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: `/etc/antigravity-devbox/environment` is root-owned, mode 0644, with one bare `PATH=/opt/antigravity/bin:…` line; `/etc/profile.d/antigravity-devbox.sh` exports each of its `KEY=VALUE` lines only as a default, and for PATH runs `case ":${PATH:-}:" in *:/opt/antigravity/bin:*) return ;; esac` and then exports the file's value; its header says "Caller-supplied variables keep their value. PATH is replaced only when /opt/antigravity/bin is not yet present".

#### Scenario: Measured on 2026-12-05 and 2026-12-06

- **WHEN** a terminal's start was simulated with `env -i HOME=/home/antigravity USER=antigravity __ETC_PROFILE_NIX_SOURCED=1 PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin bash -lc 'which nix just sd gh'`
- **THEN** `nix`, `just` and `sd` were not found while `/etc/antigravity-devbox/environment` held the platform's line alone, and resolved from the profiles once `/home/antigravity/.nix-profile/bin:/nix/var/nix/profiles/default/bin:` followed its leading `/opt/antigravity/bin:`, with `gh` resolving to `/opt/antigravity/bin/gh`

#### Scenario: A terminal lacks the tools that agent commands have

- **WHEN** an agent command finds the profile's tools on PATH but a login shell a person opens in a terminal of the same environment does not, although `/etc/antigravity-devbox/environment` names the two Nix directories
- **THEN** this assumption is void, and the requirement that a person's terminal finds the profile's tools loses its discharge

### Requirement: A624 — A terminal's login shell inherits the nix-daemon guard from its wrapper

It is assumed, unverified, of an Antigravity remote environment, that a terminal's login shell inherits `__ETC_PROFILE_NIX_SOURCED=1`, and `NIX_PROFILES` and `XDG_DATA_DIRS` naming `/root/.nix-profile`, from a root wrapper shell that sourced `nix-daemon.sh`, so the login shell's own `nix-daemon.sh` returns at its guard without adding Nix to PATH.
Any requirement whose discharge depends on this assumption SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: reported by the agent inside an environment on 2026-12-06 from reading the image's files, and not verified by this fleet: the terminal is tmux under dropbear, whose root wrapper shell sources `/etc/bash.bashrc`, into which nix-installer put the source of `nix-daemon.sh`, and exports those three variables to its children.

#### Scenario: A terminal's shell adds Nix itself

- **WHEN** a login shell a person opens in a terminal has `/nix/var/nix/profiles/default/bin` on PATH although `/etc/antigravity-devbox/environment` does not name it, or lacks `__ETC_PROFILE_NIX_SOURCED`
- **THEN** this assumption is void, and the limits the design records for a terminal's environment must be re-examined
