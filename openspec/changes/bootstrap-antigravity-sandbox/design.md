## Context

The `claude-sandbox-setup` app (`bootstrap-claude-sandbox`, `track-main-in-claude-sandbox`) walks `main`'s 5 newest commits, accepts the first whose `claude-sandbox@x86_64-linux` activation package `cache.scientistexperience.net` serves, realises it with `--max-jobs 0 --option builders ''`, activates it as root and appends a marker to `/var/log/claude-sandbox-bootstrap/setup.log`.
An Antigravity remote environment (A611 to A619) has no Nix, runs every agent command as the unprivileged `antigravity` with passwordless sudo, reads `/etc/environment` for every command, and runs `.agents/environment.json`'s `install` from the repository root at the start of each conversation.
Cursor Cloud Agents read an `install` key of the same shape from `.cursor/environment.json`, whose schema forbids unknown keys.

## Goals / Non-Goals

**Goals:**
- An Antigravity conversation starts with the `antigravity` profile activated from `main`'s newest published closure, never built in the environment.
- One setup sidecar for every sandbox profile, with `claude-sandbox-setup` and its activation package unchanged.
- An install shim whose file and command would also be valid for Cursor.

**Non-Goals:**
- A Cursor or Namespace devbox profile, or a `.cursor/` file.
- Secrets in the `antigravity` profile.
- Delivering skills or context to paths agy reads beyond what the shared home modules already write (`~/.gemini/GEMINI.md`, `~/.gemini/config/skills.json`).

## Decisions

### D1: Parameterise the sidecar, build two apps from it

- **Choice**: `modules/apps/sandbox-setup.sh` reads `A` (activation package attribute), `L` (log directory), `U` (activating user) and `H` (home), which `modules/apps/sandbox-setup.nix` defines above it beside `R`, `C`, `S` and `K`. `claude-sandbox-setup` sets them for claude-sandbox; `sandbox-setup` sets them in a `case` on `id -un` over `flake.lib.sandboxSetupProfiles`, and for any other user writes one line to stderr and exits 0.
- **Rationale**: the walk, the realise and the marker are the same for every profile; only the four values differ. Selecting by user keeps the interface open to a later platform (a `devbox` or Cursor user) by adding a profile entry.
- **Alternatives considered**: a second sidecar for Antigravity (two copies of the walk drift); an argument naming the profile (the Claude bootstrap's argument is already the pin, and the shim would then need to know the profile).
- **Boundary**: source versus delivered: the app is evaluated from `main` by the environment, so a change here reaches an environment only once it lands.

### D2: The profile table is flake data the check holds to the homes

- **Choice**: `flake.lib.sandboxSetupProfiles.<profile>` holds `user`, `home` and `logDirectory`; the antigravity profile reads its bootstrap report directory from it, and the `claude-sandbox-setup-script` check fails when any entry differs from its home configuration's `home.username`, `home.homeDirectory` or `vanixiets.sandbox.bootstrapReport.directory`.
- **Rationale**: the setup script and the activation's report must write the same directory, and the script must activate as the profile's own user.
- **Alternatives considered**: reading the values from the home configuration inside the app (the environment would evaluate the whole home to build the app).

### D3: The antigravity log directory is `~/.local/state/sandbox-bootstrap`

- **Choice**: `/home/antigravity/.local/state/sandbox-bootstrap` holds `setup.log`, `run.log`, `report.json` and the shim's `install.log`.
- **Rationale**: the activating user is unprivileged and owns its home; XDG state is the right class of file.

### D4: The antigravity profile duplicates claude-sandbox's small content rather than sharing it

- **Choice**: the profile's `meta.nix` and `default.nix` repeat the aggregate list (less `claude-code-hooks`) and the handful of settings (`ghq` root, openspec, uv, five packages).
- **Rationale**: moving those definitions into a shared module changes their definition order in claude-sandbox, and with it the order of `home.packages`, which can change claude-sandbox's activation package; the duplication is about 25 lines and the two are expected to diverge.

### D5: The shim installs Nix only through `make install-nix`

- **Choice**: `scripts/sandbox-bootstrap.sh` sources the daemon profile, runs `make install-nix` when `nix` is still absent (logging and exiting 0 when `make` is), prepends `~/.nix-profile/bin` and `/nix/var/nix/profiles/default/bin` to the last `PATH=` line of `/etc/environment` when it can act as root, and runs `nix run` of `sandbox-setup` from `git+https://github.com/cameronraysmith/vanixiets?ref=main&shallow=1` with the two caches, their keys and `accept-flake-config false`, also enabling `nix-command` and `flakes` for an image whose Nix lacks them.
- **Rationale**: the Makefile's pin is the fleet's Nix, and its `trusted-users` includes `@sudo`, so the `antigravity` user may pass the caches to the daemon. Running from `main` rather than the clone matches the Claude bootstrap and never builds from a dirty tree. `~/.nix-profile/bin` is where a standalone home-manager activation's packages appear here, since no profile enables `nix.useXdg` (`home.profileDirectory` evaluates to `/root/.nix-profile` for claude-sandbox).
- **Alternatives considered**: editing `~/.bashrc` or `~/.profile` (the platform owns them, and `cmdlauncher` reads `/etc/environment` for every command, A615).

### D6: Only `.agents/environment.json` is tracked under `.agents/`

- **Choice**: `.gitignore` ignores `/.agents/*` except `!/.agents/environment.json`, and every nested `.agents/` directory with `*/**/.agents/`.
- **Rationale**: git cannot re-include a file under an ignored directory; the stamp files and `.agents/skills/` stay generated state.

## Risks / Trade-offs

- [Risk] A non-zero install might block the conversation (A617, unverified) → Mitigation: the shim exits 0 on every path and logs instead.
- [Risk] The setup runs every conversation (A616), costing the Nix install plus an evaluation and a fetch each time → accepted until a snapshot mechanism is observed.
- [Risk] agy in the remote environment may not read `~/.gemini/GEMINI.md` or `~/.gemini/config/skills.json` (A619, unverified) → the bootstrap report and a first conversation show what was delivered; delivery is left to the shared modules.
- [Trade-off] `/etc/environment` gains the invoking user's profile for every user of the environment → the environment has one agent user.

## Migration Plan

N/A — this change does not involve a deployment change. Stored Claude setup boxes keep working, since the app name and behaviour are unchanged; an Antigravity environment picks the shim up from the repository's `main` at its next conversation.

## Open Questions

- Does a non-zero install block an Antigravity conversation (A617)?
- Which network allowlist an Antigravity environment applies, if any; the profile's README lists the hosts the install needs.
- Whether agy reads the user-level context and skill manifest the profile writes (A619).
