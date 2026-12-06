## Context

The `claude-sandbox-setup` app (`bootstrap-claude-sandbox`, `track-main-in-claude-sandbox`) walks `main`'s 5 newest commits, accepts the first whose `claude-sandbox@x86_64-linux` activation package `cache.scientistexperience.net` serves, realises it with `--max-jobs 0 --option builders ''`, activates it as root and appends a marker to `/var/log/claude-sandbox-bootstrap/setup.log`.
An Antigravity remote environment (A611 to A622) has no Nix, runs every agent command as the unprivileged `antigravity` with passwordless sudo, reads `/etc/environment` for every command, and runs `.agents/environment.json`'s `install` from the repository root at the start of each conversation.
Cursor Cloud Agents read an `install` key of the same shape from `.cursor/environment.json`, whose schema forbids unknown keys.

## Goals / Non-Goals

**Goals:**
- An Antigravity conversation starts with the `antigravity` profile activated from `main`'s newest published closure, never built in the environment.
- One setup sidecar for every sandbox profile, with `claude-sandbox-setup` and its activation package unchanged.
- An install command whose file and value would also be valid for Cursor.

**Non-Goals:**
- A Cursor or Namespace devbox profile, or a `.cursor/` file.
- Secrets in the `antigravity` profile.
- Delivering skills or context to paths agy reads beyond what the shared home modules already write (`~/.gemini/GEMINI.md`, `~/.gemini/config/skills.json`).

## Decisions

### D1: Parameterise the sidecar, build two apps from it

- **Choice**: `modules/apps/sandbox-setup.sh` reads `A` (activation package attribute), `L` (log directory), `U` (activating user) and `H` (home), which `modules/apps/sandbox-setup.nix` defines above it beside `R`, `C`, `S` and `K`. `claude-sandbox-setup` sets them for claude-sandbox; `sandbox-setup` first runs `modules/apps/sandbox-setup-select.sh`, which takes the profile name from `SANDBOX_PROFILE`, else `antigravity` where `/opt/antigravity/bin` exists, else `id -un`, and sets them in a `case` over the profile names of `flake.lib.sandboxSetupProfiles`; for any other name it writes one line to stderr listing the known profiles and exits 0. No profile is named `root`, so root selects `claude-sandbox` only through `SANDBOX_PROFILE=claude-sandbox`.
- **Rationale**: the walk, the realise and the marker are the same for every profile; only the four values differ. An explicit name keeps a later root-running platform from activating the Claude profile, and the fallback to the user's name serves an environment that names nothing. A later platform adds a profile entry and either sets the name itself or gains a detection line in `sandbox-setup-select.sh`. Only `sandbox-setup` includes that file, so `claude-sandbox-setup`'s script stays byte-identical.
- **Alternatives considered**: a second sidecar for Antigravity (two copies of the walk drift); an argument naming the profile (the Claude bootstrap's argument is already the pin); selecting by user alone, with `root` taking `claude-sandbox` (any root-running platform would get the Claude profile).
- **Boundary**: source versus delivered: the app is evaluated from `main` by the environment, so a change here reaches an environment only once it lands.

### D2: The profile table is flake data the check holds to the homes

- **Choice**: `flake.lib.sandboxSetupProfiles.<profile>` holds `user`, `home`, `logDirectory` and `platformPathFiles`, the files the profile's platform takes PATH from (`/etc/environment` and `/etc/antigravity-devbox/environment` for antigravity, none for claude-sandbox); the antigravity profile reads its bootstrap report directory from it, and the `claude-sandbox-setup-script` check fails when any entry's first three differ from its home configuration's `home.username`, `home.homeDirectory` or `vanixiets.sandbox.bootstrapReport.directory`.
- **Rationale**: the setup script and the activation's report must write the same directory, and the script must activate as the profile's own user.
- **Alternatives considered**: reading the values from the home configuration inside the app (the environment would evaluate the whole home to build the app).

### D3: The antigravity log directory is `~/.local/state/sandbox-bootstrap`

- **Choice**: `/home/antigravity/.local/state/sandbox-bootstrap` holds `setup.log`, `run.log`, `report.json` and the install step's `install.log`.
- **Rationale**: the activating user is unprivileged and owns its home; XDG state is the right class of file.

### D4: The antigravity profile duplicates claude-sandbox's small content rather than sharing it

- **Choice**: the profile's `meta.nix` and `default.nix` repeat the aggregate list (less `claude-code-hooks`) and the handful of settings (`ghq` root, openspec, uv, five packages).
- **Rationale**: moving those definitions into a shared module changes their definition order in claude-sandbox, and with it the order of `home.packages`, which can change claude-sandbox's activation package; the duplication is about 25 lines and the two are expected to diverge.

### D5: The pre-Nix step is one bash script; everything past Nix is in the app

- **Choice**: `.agents/environment.json`'s `install` is `bash scripts/sandbox-bootstrap.sh || true`, and the Makefile's `sandbox-bootstrap` target is a one-line wrapper running the same script. The script runs under `set -euo pipefail` and prints its whole output while appending it to `install.log`: it runs `bash scripts/bootstrap/install-nix.sh` from its own repository when `nix` is not on the PATH and the daemon profile script does not exist, exiting with that script's status when it fails, and calls no `make`; inserts `/nix/var/nix/profiles/default/bin` directly after `/opt/antigravity/bin:` on a line of `/etc/environment` (or the file `ETC_ENVIRONMENT` names) beginning `PATH=/opt/antigravity/bin:`, bare or quoted, that lacks it, with `sudo -n sed -i --follow-symlinks`, printing one line and going on when `sudo -n true` fails; sources the daemon profile script when readable; and runs `nix run` of `sandbox-setup` from `git+https://github.com/cameronraysmith/vanixiets?ref=main&shallow=1` with the two caches, their keys and `accept-flake-config false`, also enabling `nix-command` and `flakes` for an image whose Nix lacks them. It exits with the first failing step's status, taken from `PIPESTATUS`; its steps run inside a pipeline's `&&` list, where errexit does not apply, so each step that must stop the run ends in `|| return`. `sandbox-setup` selects the profile and, for each file the profile's `platformPathFiles` lists, puts `$H/.nix-profile/bin` and `/nix/var/nix/profiles/default/bin` on the file's last `PATH=` line, directly after a leading `/opt/antigravity/bin` and first otherwise, writing it directly or through `sudo -n` (D8).
- **Rationale**: `scripts/bootstrap/install-nix.sh` pins the fleet's Nix, and its `trusted-users` includes `@sudo`, so the `antigravity` user may pass the caches to the daemon; it runs from any directory under plain bash, so the sandbox path needs no `make`. A Make recipe runs under `/bin/sh` without `pipefail` and is not shellchecked, and this repository's recipes call scripts; a bash script gets `pipefail`, `PIPESTATUS` and the `claude-sandbox-setup-script` check's shellcheck, and holds only the steps that must run before Nix exists. The PATH rewrite and the platform detection live in the Nix-built app, which an environment always takes from `main`. Running from `main` rather than the clone matches the Claude bootstrap and never builds from a dirty tree. `~/.nix-profile/bin` is where a standalone home-manager activation's packages appear here, since no profile enables `nix.useXdg` (`home.profileDirectory` evaluates to `/root/.nix-profile` for claude-sandbox). `|| true` keeps a failure from stopping the conversation (A617) while the script's own status stays honest.
- **Rationale (the script's own PATH step)**: when `nix run` fails before `sandbox-setup` starts (a cache miss, the network), the agent still needs `nix` on its PATH to diagnose it. The step is the narrowest that gives it: one directory, the measured Antigravity form with or without quotes, a `sed` address that skips a line already holding it, and `--follow-symlinks` so a symlinked file stays one; every other form, and `~/.nix-profile/bin`, stays with `sandbox-setup`, whose rewrite turns the step's result into its own form and is then a no-op. The installer's output goes to `install.log` because the install is the step most likely to fail on a changed image. The `claude-sandbox-setup-script` check copies the unmodified script into a fixture tree whose `scripts/bootstrap/install-nix.sh` is a stub, so the script finds the stub from its own location, and runs it against stub `nix` and `sudo` commands and fixture files, with each row's PATH holding only what that row needs; it also fails when the script mentions `make` or the real installer is missing.
- **Alternatives considered**: the whole step as a Make recipe (no `pipefail`, so the exit status needed a file-descriptor relay, no shellcheck, and `make -n` runs any line naming `$(MAKE)`); editing `~/.bashrc` or `~/.profile` (the platform owns them, and `cmdlauncher` reads `/etc/environment` for every command, A615); prepending the Nix directories (the profile's `gh` would then shadow `/opt/antigravity/bin/gh`, the platform's launcher holding its GitHub plugin's credentials, A620).

### D6: Only `.agents/environment.json` is tracked under `.agents/`

- **Choice**: `.gitignore` ignores `/.agents/*` except `!/.agents/environment.json`, and every nested `.agents/` directory with `*/**/.agents/`.
- **Rationale**: git cannot re-include a file under an ignored directory; the stamp files and `.agents/skills/` stay generated state.

### D7: The platform's gh owns GitHub credentials

- **Choice**: the antigravity profile forces `programs.gh.gitCredentialHelper.enable` off, `sandbox-setup` keeps `/opt/antigravity/bin` ahead of the Nix directories on PATH, and the profile's activation makes `~/.gitconfig`, when it is absent or a regular file, a regular file holding the profile's git `user.name` and `user.email` (the values `programs.git.settings.user` takes from the `vcs-author` module), setting only those two keys with `git config --file`; a symlink or any other kind of file is left alone.
- **Rationale**: `/opt/antigravity/bin/gh` is the launcher through which the platform supplies its GitHub plugin's credentials, and it writes its own git credential helper with `git config --global` (A620); a git credential helper naming the profile's `gh`, or that `gh` first on PATH, would bypass it. Home-manager links `~/.config/git/config` read-only into the store, so without `~/.gitconfig` those writes fail and git has no helper; with it, git writes there (A621). An empty `~/.gitconfig` is not enough: with git 2.56.1 `git config --global --get` then reads only that file (A621, measured; git's documentation describes `--global` as reading both files), so the launcher's probe of `user.name` and `user.email` finds nothing and writes the connected account's name and noreply address there (A620), which then overrides the profile's author. Seeding the two keys keeps the probe satisfied; signing and every other setting stay in the home-manager file, which git still reads at run time.
- **Alternatives considered**: giving the profile its own GitHub token (A618: the environment holds no secrets); a `home.file` `~/.gitconfig` (a store link, as read-only as the XDG file); an empty `~/.gitconfig` (the launcher's identity then overrides the profile's author); copying the whole git configuration into `~/.gitconfig` (two sources for every setting); a credential helper declared in the profile naming the launcher's helper (it would depend on the launcher's internals, which the launcher rewrites on each call anyway).

### D8: A terminal takes PATH from its own file

- **Choice**: `sandbox-setup` rewrites `/etc/antigravity-devbox/environment` with the same function and ordering as `/etc/environment`: the platform's directory first, then `$H/.nix-profile/bin`, then the default Nix profile. A listed file that does not exist is skipped with one line naming it, and none is ever created; a listed file with no `PATH=` line is left alone and reported as a shape not recognised, and setup continues. The install script's early step still edits `/etc/environment` alone, since it serves agent commands.
- **Rationale**: agent commands take their environment from `/etc/environment` (A615), but a login shell a person opens in a terminal takes PATH from `/etc/antigravity-devbox/environment` through `/etc/profile.d/antigravity-devbox.sh`, and only when `/opt/antigravity/bin` is not already on PATH (A623). The shell's own `nix-daemon.sh` adds nothing there (A624, reported), so before this decision the profile activated and agent commands found its tools while a terminal found no `nix`, `just` or `sd`.
- **Alternatives considered**: a script of the profile's own under `/etc/profile.d` (it would run after or before the platform's depending on name order, and the platform's replaces PATH); editing the platform's script (the platform owns it); `~/.profile` or `~/.bashrc` (the platform owns them, D5).
- **Known limits**: the variables the terminal's wrapper leaks (A624), `NIX_PROFILES` and `XDG_DATA_DIRS`, still name `/root/.nix-profile` in a person's shell, a directory the user cannot read; no tool resolution depends on it. A person's interactive shell sources neither the home's session variables (`hm-session-vars.sh`) nor any home-managed shell configuration, so settings the profile exports through them, beyond PATH, are absent from a terminal.
- **Observed on 2026-12-06**: in a new terminal tab of a fresh conversation at `main` `c5266dabdc51`, `which nix just sd gh` printed `/nix/var/nix/profiles/default/bin/nix`, `/home/antigravity/.nix-profile/bin/just`, `/home/antigravity/.nix-profile/bin/sd` and `/opt/antigravity/bin/gh`, and PATH's first three entries were `/opt/antigravity/bin`, `/home/antigravity/.nix-profile/bin` and `/nix/var/nix/profiles/default/bin`.

## Risks / Trade-offs

- [Risk] A non-zero install might block the conversation (A617, unverified) → Mitigation: the install command is `bash scripts/sandbox-bootstrap.sh || true`, and `sandbox-setup` exits 0 on its own failures and logs instead.
- [Risk] The setup runs every conversation (A616), costing the Nix install plus an evaluation and a fetch each time → accepted until a snapshot mechanism is observed.
- [Risk] agy in the remote environment may not read `~/.gemini/GEMINI.md` or `~/.gemini/config/skills.json` (A619, unverified) → the bootstrap report and a first conversation show what was delivered; delivery is left to the shared modules.
- [Trade-off] `/etc/environment` gains the invoking user's profile for every user of the environment → the environment has one agent user.

## Migration Plan

N/A — this change does not involve a deployment change. Stored Claude setup boxes keep working, since the app name and behaviour are unchanged; an Antigravity environment picks the install command up from the repository's `main` at its next conversation.

## Open Questions

- Does a non-zero install block an Antigravity conversation (A617)?
- Which network allowlist an Antigravity environment applies, if any; the profile's README lists the hosts the install needs.
- Whether agy reads the user-level context and skill manifest the profile writes (A619).
