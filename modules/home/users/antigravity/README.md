# antigravity

The home-manager configuration `antigravity@x86_64-linux` gives an Antigravity remote environment's agent the operator's user context, skill corpus and command-line tools.
It runs as the unprivileged `antigravity` with home `/home/antigravity`, declares no secrets, and imports the shared `sandbox` aggregate (`modules/home/sandbox/`) that `claude-sandbox` also uses, with the same aggregates less the Claude Code hooks.
The design and the environment's measured facts are in the OpenSpec change `bootstrap-antigravity-sandbox`.

## How an environment gets the profile

Antigravity runs a repository's `.agents/environment.json` `install` command from the repository's root before the agent starts.
This repository's is `bash scripts/sandbox-bootstrap.sh`, which:

- installs Nix with `make install-nix` when `nix` is absent, which pins the fleet's Nix, starts its daemon and trusts the `sudo` group, so `antigravity` may pass the fleet's caches;
- prepends `~/.nix-profile/bin` and `/nix/var/nix/profiles/default/bin` to the last `PATH=` line of `/etc/environment`, which the platform reads for every agent command, changing no other line and neither `~/.bashrc` nor `~/.profile`;
- runs the flake app `sandbox-setup` from `git+https://github.com/cameronraysmith/vanixiets?ref=main&shallow=1`, with `cache.nixos.org` and `cache.scientistexperience.net` and their keys, never from the clone.

`sandbox-setup` (`modules/apps/sandbox-setup.{nix,sh}`) is the claude-sandbox setup step for the invoking user's profile: it walks `main`'s 5 newest commits, accepts the first whose activation package `cache.scientistexperience.net` serves, realises it without building, and activates it as `antigravity`.
CI publishes that closure through `checks.x86_64-linux.home-manager-antigravity`.
For a user with no profile it prints one line on stderr and does nothing.

The install always exits 0: a failed step is logged, and the agent starts without the profile.

## Operator notes

- The setup runs at the start of every conversation, since each conversation starts a fresh environment: the Nix install, an evaluation of about a minute and the closure's fetch each time.
- If the environment restricts the network, allow `github.com` and `*.githubusercontent.com` (the clone, the Nix installer's release and the shallow fetch of `main`), `*.nixos.org` and `*.scientistexperience.net` (input sources, the app's wrapper inputs and the closure).
- Nothing is secret: the profile declares no sops secrets and the environment needs no variables.

## What a conversation sees

`~/.local/state/sandbox-bootstrap/` holds `install.log` (the shim's own lines and the Nix installer's output), `setup.log` (one marker line per run, as described in `modules/home/users/claude-sandbox/README.md`), `run.log` (the walk, fetch and activation output) and `report.json` (the generation, closure size and tools).
The profile writes the agent context to `~/.gemini/GEMINI.md` and the skill manifest `~/.gemini/config/skills.json`, which names the skill copies in `~/.agents/skills`; whether the remote environment's agent reads them is not yet observed.
