## ADDED Requirements

### Requirement: A660 — A person's terminal is an interactive login bash

It is true of an Antigravity remote environment, independent of what this fleet builds, that the shell of a terminal a person opens is bash started as an interactive login shell (`$-` holding `himBHs`) under `timeout --foreground -s HUP 3600 bash -l`, with `SHELL=/bin/bash` and `BASH_ENV` unset.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: reported from inside one environment on 2026-12-05 and 2026-12-06 by reading the terminal's process tree and `$-`; one environment only.

#### Scenario: Measured on 2026-12-05 and 2026-12-06

- **WHEN** a person's terminal printed `$-`, `$SHELL`, `$BASH_ENV` and its parent process
- **THEN** it printed `himBHs`, `/bin/bash`, nothing, and `timeout --foreground -s HUP 3600 bash -l`

#### Scenario: The terminal's shell changes

- **WHEN** a terminal starts a non-login bash, a shell other than bash, or sets `BASH_ENV`
- **THEN** this assumption is void, and the requirement that a person's terminal has the home's environment loses its discharge

### Requirement: A661 — The skel shell files are present and untouched by the platform's setup

It is true of an Antigravity remote environment that `~/.bashrc` and `~/.profile` are Ubuntu's skel files owned by `antigravity`, that `~/.profile` sources `~/.bashrc`, that no `~/.bash_profile` exists, and that the platform's own setup does not change them; what its agent does to them later is A662.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: one environment inspected on 2026-12-05 and 2026-12-06, after setup had run.

#### Scenario: Measured on 2026-12-05 and 2026-12-06

- **WHEN** an agent inspected `~/.bashrc`, `~/.profile` and `~/.bash_profile` after setup
- **THEN** the first two were Ubuntu's skel files and `~/.bash_profile` did not exist

#### Scenario: The platform ships its own shell files

- **WHEN** an environment starts with `~/.bash_profile` present, or `~/.profile` not sourcing `~/.bashrc`, or `~/.bashrc` a symlink
- **THEN** this assumption is void, and the line added to `~/.bashrc` may not be read by a person's terminal

### Requirement: A662 — The platform leaves ~/.bashrc to the user, and its agent may append to it

It is assumed of an Antigravity remote environment that the platform does not own `~/.bashrc` after setup, and that its agent, following the platform's own setup skill, persists exports by appending to `~/.bashrc` and removes its non-interactive guard with `sed -i '/case \$- in/,/esac/d' ~/.bashrc`.
Any requirement whose discharge depends on this assumption SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: one environment observed, plus the text of the platform's setup skill read on 2026-12-06; not a documented contract.

#### Scenario: The platform takes over ~/.bashrc

- **WHEN** an environment's `~/.bashrc` is replaced, linked, or made unwritable by the platform after setup
- **THEN** this assumption is void, and the requirement that `~/.bashrc` stays a writable regular file with one added line loses its discharge

### Requirement: A663 — A terminal inherits NIX_PROFILES naming root's profile

It is true of an Antigravity remote environment that a person's terminal inherits `__ETC_PROFILE_NIX_SOURCED=1` and `NIX_PROFILES="/nix/var/nix/profiles/default /root/.nix-profile"` from the platform's wrapper shell, which A624 explains.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: printed in a person's terminal on 2026-12-06; whether `XDG_DATA_DIRS` also names `/root/.nix-profile` there was not observed.

#### Scenario: Measured on 2026-12-06

- **WHEN** a person's terminal printed `__ETC_PROFILE_NIX_SOURCED` and `NIX_PROFILES`
- **THEN** it printed `1` and `/nix/var/nix/profiles/default /root/.nix-profile`

#### Scenario: The wrapper stops leaking

- **WHEN** a terminal's `NIX_PROFILES` names the user's own profile, or is unset
- **THEN** this assumption is void, and the correction of it becomes a no-op rather than wrong

### Requirement: A664 — An Antigravity environment has no user service manager

It is true of an Antigravity remote environment, independent of what this fleet builds, that systemd runs as PID 1 but no systemd user manager runs for `antigravity`, so no user unit starts.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: one environment inspected on 2026-12-05 and 2026-12-06 (A611 records PID 1).

#### Scenario: A user manager appears

- **WHEN** `systemctl --user` reaches a running manager in an environment
- **THEN** this assumption is void, and the setting that turns user services off in sandbox homes may be revisited

### Requirement: A665 — Agent commands run as non-interactive login shells

It is true of an Antigravity remote environment, independent of what this fleet builds, that the platform runs each agent command as `/usr/local/bin/cmdlauncher … -u antigravity -w /home/antigravity /bin/bash -l -c <cmd>`: a login bash that is not interactive.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: measured on 2026-12-05 from an agent command's process tree; `shopt -q login_shell` succeeded in it. That `$-` lacks `i` there was not printed and is an acceptance item.

#### Scenario: Measured on 2026-12-05

- **WHEN** an agent command read its own command line and ran `shopt -q login_shell`
- **THEN** it was `/bin/bash -l -c <cmd>` under `/usr/local/bin/cmdlauncher` as `antigravity` in `/home/antigravity`, and `shopt -q login_shell` exited 0

#### Scenario: Agent commands become interactive

- **WHEN** an agent command's `$-` contains `i`, or the platform starts agent commands with `-i` or under a terminal that makes bash interactive
- **THEN** this assumption is void, and the requirement that agent commands do not gain the person's environment loses its discharge

### Requirement: A666 — The Antigravity app's terminal draws no private-use glyphs and offers no font setting

It is true of the Google Antigravity desktop app that its terminal renders with a font list fixed in the app, offers no terminal or editor font setting, and draws Unicode private-use characters (U+E000 to U+F8FF and planes 15 and 16) as empty boxes while it draws emoji and standard symbols.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: the list `--sw-mono: var(--editor-font-family, "Google Sans Code", ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, "Liberation Mono", monospace)`, with nothing setting `--editor-font-family`, was read from the app bundle on 2026-12-06; the boxes were seen in a person's terminal on 2026-12-06, for U+E0A0 and U+F07B among others. Nerd Font and Powerline icons are private-use characters.

#### Scenario: A font installed under the name the app asks for, on 2026-12-06

- **WHEN** Symbols Nerd Font Mono 3.5.0, renamed to the family "Liberation Mono", was installed in `~/Library/Fonts` and the app restarted, in one run
- **THEN** private-use glyphs still drew as empty boxes, and the run did not show why, so it is not repeated without a new idea of the cause

#### Scenario: The app gains a font setting

- **WHEN** the app offers a terminal or editor font setting, or sets `--editor-font-family`, or draws a private-use glyph from an installed font
- **THEN** this assumption is void, C7's false setting in the `antigravity` profile loses its discharge, and the profile's line setting `vanixiets.terminal.drawsPrivateUseGlyphs` false is removed

### Requirement: A667 — A person's terminal tab runs the first tmux on the platform's PATH

It is assumed of an Antigravity remote environment that the platform starts each terminal tab a person opens as a tmux session on its own socket (`tmux -L agy`), which the desktop app attaches to in control mode, and calls `tmux` by name, so after setup it runs the interactive home's tmux from `~/.nix-profile/bin` rather than `/usr/bin/tmux`.
Any requirement whose discharge depends on this assumption SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: measured on 2026-12-06 from an agent command, in one environment, as the first scenario below records. Which binary the running tmux servers execute was not established: reading their `/proc/<pid>/exe` returned nothing. That the platform finds tmux through the PATH the profile rewrites (A623) is inferred from the bare name, not observed.
**Relies on**: A623, and the profile's PATH rewrite putting `~/.nix-profile/bin` ahead of `/usr/bin` in both platform PATH files.
**Commentary**: `-f /dev/null` keeps the home's tmux configuration out of these sessions but not its binary, so a change to tmux in the repository's packages changes what the app's terminal transport runs on.

#### Scenario: Measured on 2026-12-06

- **WHEN** an agent command read the running tmux processes' command lines, listed `/opt/antigravity/bin`, and ran `command -v tmux`, `tmux -V` and `/usr/bin/tmux -V`
- **THEN** it read `tmux -L agy -f /dev/null new-session …` running `timeout --foreground -s HUP 3600 bash -l` and `tmux -C attach-session`, found no `tmux` in `/opt/antigravity/bin`, and printed `/home/antigravity/.nix-profile/bin/tmux`, `tmux 3.8` and `tmux 3.4`

#### Scenario: A tmux update breaks a person's terminal

- **WHEN** after nixpkgs moves tmux, a terminal tab in a fresh conversation fails to open while agent commands keep working
- **THEN** the home's tmux is the likely cause, and since setup runs from `main` in every conversation the remedy is a commit that keeps the profile's tmux off the platform's PATH for this profile, not a repair inside an environment and not a tmux pin for every home

#### Scenario: The platform stops taking tmux from PATH

- **WHEN** the platform calls tmux by a fixed path, ships its own tmux in `/opt/antigravity/bin`, or the running servers are shown to execute `/usr/bin/tmux`
- **THEN** this assumption is void, and the check of a terminal tab after each tmux update is no longer needed

### Requirement: Designations for the interactive sandbox shell

The corpus SHALL provide one designation record for each term the `sandbox-interactive-shell` requirements introduce, recording the term, the phenomenon it denotes and whether that phenomenon is world-only, shared or machine-only, in addition to the records of the requirement `Grounded vocabulary for behavioral requirements`.

#### Scenario: The added designation records are read

- **WHEN** the designation records this requirement adds are read
- **THEN** they are the rows of this table

| Term | Sense | Phenomenon it denotes | Status |
|---|---|---|---|
| person's terminal | sandbox | the shell a person gets by opening a terminal in a sandbox environment, as opposed to a command the platform runs for its agent | world-only |
| agent command | sandbox | a command the platform runs for its agent in a sandbox environment; on Antigravity a non-interactive login shell (A665) | shared |
| sandbox environment | — | one hosted environment a platform starts for a conversation, discarded after it | world-only |
| interactive environment | home | the prompt, shell history, shell tools, editor, aliases and session variables a person's own homes give his interactive shell | shared |
| session variables | home | the environment variables a home declares for every shell of its user | shared |
| shell startup file | — | `~/.bashrc`, a file in the person's home that bash reads at the start of an interactive shell | world-only |
| platform launcher | sandbox | the platform's own program first on the search path, such as its `gh` | world-only |
| person's own home | — | a home configuration of a person's account on a fleet host or as a standalone home, which a sandbox's home takes its aggregate lists from | shared |
| interactive sandbox home | — | a sandbox's home configured to serve a person's terminal as well as the agent, with his interactive environment and a shell startup mode its profile names | shared |
| agent-only home | — | a sandbox's home that serves only the agent and leaves the person's terminal unconfigured | shared |
| setup | sandbox | the step at the start of a conversation that fetches the home and activates it | shared |
| home's startup line | — | the one line activation adds to the shell startup file, which reads the home's entry file when it is readable | shared |
| opt-out variable | — | `SANDBOX_NO_FISH`, an environment variable a person sets to keep his terminal in bash | world-only |
