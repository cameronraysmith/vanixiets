# antigravity

The home-manager configuration `antigravity@x86_64-linux` gives an Antigravity remote environment's agent the operator's user context, skill corpus and command-line tools.
It runs as the unprivileged `antigravity` with home `/home/antigravity`, declares no secrets, and imports the shared `sandbox` aggregate (`modules/home/sandbox/`) that `claude-sandbox` also uses, with the same aggregates less the Claude Code hooks.
The design and the environment's measured facts are in the OpenSpec change `bootstrap-antigravity-sandbox`.

## How an environment gets the profile

Antigravity runs a repository's `.agents/environment.json` `install` command from the repository's root before the agent starts.
This repository's is `bash scripts/sandbox-bootstrap.sh || true` (`make sandbox-bootstrap` runs the same script), which:

- installs Nix with `bash scripts/bootstrap/install-nix.sh` when `nix` is absent and `/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh` does not exist, which pins the fleet's Nix, starts its daemon and trusts the `sudo` group, so `antigravity` may pass the fleet's caches; nothing on this path needs `make`;
- when a line of `/etc/environment` begins `PATH=/opt/antigravity/bin:`, bare or quoted, without `/nix/var/nix/profiles/default/bin`, inserts that directory directly after `/opt/antigravity/bin:` through `sudo -n` (printing `cannot write … without sudo` and going on when that fails), so an agent command can run `nix` even when `sandbox-setup` fails before its own rewrite;
- runs the flake app `sandbox-setup` from `git+https://github.com/cameronraysmith/vanixiets?ref=main&shallow=1`, with `cache.nixos.org` and `cache.scientistexperience.net` and their keys, never from the clone.

All three steps' output goes to the install command's output and is appended to `~/.local/state/sandbox-bootstrap/install.log` as it comes.

`sandbox-setup` (`modules/apps/sandbox-setup.{nix,sh}` and `sandbox-setup-select.sh`) selects the profile `SANDBOX_PROFILE` names, else `antigravity` when `/opt/antigravity/bin` exists, else the one named as the invoking user.
For `antigravity` it then puts `~/.nix-profile/bin` and `/nix/var/nix/profiles/default/bin` on the last `PATH=` line of each file the platform takes PATH from, directly after its leading `/opt/antigravity/bin`, changing no other line and neither `~/.bashrc` nor `~/.profile`.
It then runs the claude-sandbox setup step for that profile: it walks `main`'s 5 newest commits, accepts the first whose activation package `cache.scientistexperience.net` serves, realises it without building, and activates it as `antigravity`.
CI publishes that closure through `checks.x86_64-linux.home-manager-antigravity`.
When no profile is selected it prints one line on stderr listing the known profiles and does nothing.

The script exits with the first failing step's status, and `|| true` keeps that from failing the platform's setup; the agent then starts without the profile.

## Operator notes

- The setup runs at the start of every conversation, since each conversation starts a fresh environment: the Nix install, an evaluation of about a minute and the closure's fetch each time.
- If the environment restricts the network, allow `github.com` and `*.githubusercontent.com` (the clone, the Nix installer's release and the shallow fetch of `main`), `*.nixos.org` and `*.scientistexperience.net` (input sources, the app's wrapper inputs and the closure).
- Nothing is secret: the profile declares no sops secrets and the environment needs no variables.
- `/opt/antigravity/bin/gh` is the platform's launcher holding its GitHub plugin's credentials, so it stays first on PATH ahead of the profile's `gh`, and the profile sets no git credential helper naming its own `gh`, which would bypass the launcher.
  The launcher writes its own credential helper with `git config --global`, and, when `git config --global --get user.name` or `user.email` prints nothing, writes the connected account's name and noreply address there, which would then override the profile's author.
  `~/.config/git/config` is a read-only store link, so the profile's activation keeps `~/.gitconfig` a regular file holding the profile's `user.name` and `user.email` and nothing else: those writes then succeed, and the launcher's probe, which with git 2.56.1 reads only `~/.gitconfig` once it exists, finds the profile's author.
- A root-running platform, or a user named as no profile, gets a profile only by setting `SANDBOX_PROFILE` to its name; `claude-sandbox` is never selected by being root.
- `sandbox-setup` rewrites two files: `/etc/environment`, from which the platform takes every agent command's environment, and `/etc/antigravity-devbox/environment`, from which `/etc/profile.d/antigravity-devbox.sh` sets a terminal's PATH when `/opt/antigravity/bin` is not yet on it.
  A file that does not exist is skipped, and one without a `PATH=` line is left alone and named in `install.log`.
- Two limits remain in a terminal a person opens: `NIX_PROFILES` and `XDG_DATA_DIRS` there still name `/root/.nix-profile`, which the user cannot read and on which no tool lookup depends, and an interactive shell sources neither the home's session variables nor any home-managed shell configuration, so only PATH comes from the profile.

## What a conversation sees

`~/.local/state/sandbox-bootstrap/` holds `install.log` (the Nix installer's output and that of every `sandbox-setup` run, including its lines for each PATH file), `setup.log` (one marker line per run, as described in `modules/home/users/claude-sandbox/README.md`), `run.log` (the walk, fetch and activation output) and `report.json` (the generation, closure size and tools).
The profile writes the agent context to `~/.gemini/GEMINI.md` and the skill manifest `~/.gemini/config/skills.json`, which names the skill copies in `~/.agents/skills`; whether the remote environment's agent reads them is not yet observed.
