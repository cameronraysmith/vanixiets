---
title: Home-manager aspects
created: 2026-09-04
---

## Home-manager aspects

Every `.nix` file under this directory is a flake-parts module that contributes `deferredModule` values to `flake.modules.homeManager.<aggregate>`.
A directory is an aggregate: one user-facing capability, named for what a user gets (`shell`, `development`, `herdr`), never for how it is declared.
A part of an aggregate that some homes cannot take, because it needs a secret, a user service or a display, is its own aggregate named `<aggregate>-<part>`, with its files in the aggregate's directory: `development-radicle`, `development-gui`, `development-vcs-personal`.
A user is composed by listing aggregates in `flake.users.<name>.aggregates` (`users/<name>/meta.nix`); `configurations.nix` and `mk-home.nix` turn that list into one `homeConfigurations` output per declared system, and a host's attachment (`flake.fleet.hosts.<host>.users.<account>`, `modules/lib/host-users.nix`) gives the account a home on that host through the `home-manager-integration` aspect.

A standalone home (`homeConfigurations."<user>@<system>"`) is built for each system in its user's `systems` (`users/lib.nix`), which defaults to the flake's `config.systems`: `modules/systems.nix` imports the `systems` input, `github:nix-systems/default`, whose revision locked in `flake.lock` lists `aarch64-darwin`, `aarch64-linux` and `x86_64-linux` (no `x86_64-darwin`).
`users/claude-sandbox/meta.nix` and `users/antigravity/meta.nix` narrow `systems` to `x86_64-linux`, and `users/runner/meta.nix` narrows it to `aarch64-darwin`; every other user keeps the default, the alias `cameron` takes crs58's systems (`users/aliases.nix`, `users/aliases-fold.nix`), and a user with no aggregates gets no home (`configurations.nix`).
That gives 18 standalone homes: crs58, cameron, christophersmith, janettesmith and raquel on the three systems each, claude-sandbox and antigravity on `x86_64-linux`, and runner on `aarch64-darwin`, the list `structure-home-configurations` pins in `modules/checks/structure/flake-shape.nix`.
runner is the profile of stibnite's test account (`modules/lib/test-accounts.nix`), a profile that belongs to no person.
It has the default aggregates and `mac-defaults`, canary secrets read with runner's own key, no signing key, and no gui-domain agent (`deploysWithoutScreenSession`).
No host attaches it, and only runner's own standalone activation writes its home.

A home's `flake` argument is its own `_module.args.flake`, set by what composes it: `flake.lib.homeFlake` for host and standalone homes, and the omnigent worker aspect's restricted value for worker homes.
No `extraSpecialArgs.flake` exists.
A module that needs the flake inside `imports` reads its flake-parts scope (`inputs`, `config.flake`), because `_module.args` cannot be read while imports are collected.

The files under this directory follow the dendritic pattern from `github:mightyiam/dendritic`: a file is one feature across every configuration that wants it, the path names the feature, and a file joins most aggregates by assigning into the aggregate's name.
`ai` is instead an explicit list of named parts, `flake.lib.homeAiParts` in `ai/default.nix`, whose order is the order its parts' list-option definitions merge in.
A module exported under an aggregate and under its own name (`jq` in `terminal` and as `jq`) is exported with `flake.lib.exportAs` (`modules/lib/export-as.nix`).
That function gives the module the key `vanixiets/<name>`, so a home importing both names applies it once.
The key is set on the module itself, because an extra import level would move its definitions in every list option (the module system collects imports breadth-first).

## Conventions

One aggregate, one capability, one secret posture.
If part of an aggregate needs a sops secret and part does not, split it, so that a user who lacks the secret can still import the secret-free part.
`ai` needs secrets and `herdr` does not, so `herdr` is its own aggregate although the tool is used alongside AI agents.

Prefer the home-manager module to the raw package.
`home.packages = [ pkgs.x ]` records only that `x` is installed; `programs.x` records its configuration surface, shell integration, and environment.
A raw package is acceptable only when no `programs.*` or `services.*` module exists for it.
It then lives in the aggregate that consumes it, in a file named for the package or for the small group that shares a purpose, such as one language's toolchain.

Configure at the consumer.
Fonts belong beside the terminal emulators that render them, and a wrapper's flags belong in the wrapper's module.
Nothing goes into a shared package list on the grounds that several aggregates might want it.

Per-user exceptions are overrides, not omissions.
A user who cannot run one module of an aggregate imports the aggregate and disables that module with `lib.mkForce` in `users/<name>/default.nix`, keeping the rest of the capability; an exception shared by several users is its own aggregate.
The `sandbox` aggregate does this for `programs.bash.enable` in `users/claude-sandbox` and `users/antigravity`, the profiles that run in a hosted agent sandbox, while the profile leaves `vanixiets.sandbox.startupFile` at `"none"`; under `"platform-append"`, which `users/antigravity` sets, it enables bash and retargets its files instead.

A fact about the home that several parts read is an option its owner declares, read with a default.
For example, `sandbox` declares `vanixiets.sandbox.userServiceManager`, false there by default.
The following parts that start a user service or timer read it as `config.vanixiets.sandbox.userServiceManager or true`, so a home without `sandbox` starts them as before: `ssh-agent` in `core`, `jj-pr-sync` in `development`, and `gpg-agent`, `home-manager-auto-expire` and the rclone remotes' `rclone-config` unit in `tools`.
`terminal` declares `vanixiets.terminal.drawsPrivateUseGlyphs`, true by default, which a home whose terminal draws Nerd Font and Powerline glyphs as empty boxes sets false.
Starship and the editor in `development`, yazi in `shell`, and lsd and nnn in `terminal` read it as `config.vanixiets.terminal.drawsPrivateUseGlyphs or true`.
Where it is false, they switch to a plain mode or plain strings of the tool's own settings, so every other home builds as before.

Reusable options and shared data are named deferred modules or `flake.lib` values, never `_name.nix` files pulled in through `imports`; `core/catppuccin.nix` shows the pattern.
Neither Den (`github:denful/den`, an aspect framework over dendritic flake-parts, which drupol's infra uses) nor `flake-file` (generating `flake.nix` from modules) is adopted here; both are evaluated in `github:drupol/infra`.

## Mac preferences

`mac-defaults/` writes the per-account macOS preferences (Dock, Finder, keyboard, trackpad, screenshots, applications' update policy) into each person's own account with `targets.darwin.defaults`; the login window, macOS updates and the startup chime are the Mac's own and stay in `modules/darwin/system-defaults.nix`.
The one exception is a keyboard's modifier remaps, which macOS keeps only in the current-host store: `keyboard-modifier-mappings.nix` writes a person's `keyboardModifierMappings` to `NSGlobalDomain."com.apple.keyboard.modifiermapping.<VendorID>-<ProductID>-0"` with `targets.darwin.currentHostDefaults`, and `perUserMacDefaults` fails any other current-host key.
Change a mapping in the person's record, not in System Settings, because the next activation overwrites the stored value with the record's.
The keyboard takes up the stored value at the account's next login (re-attaching the keyboard is not tested as a trigger).

`mac-defaults` is selected by `flake.darwinHomeParts`, not by `aggregates`: `home-parts.nix` contributes its name, and the integration imports it into every attached home on a Mac, so a new attachment needs nothing else.
A standalone home may take it through its `aggregates`, as runner's does, and Omnigent worker homes do not take it.
`perUserMacDefaults` judges attached homes only; the `testAccounts` obligation judges a test account's Dock.
A feature directory may declare, beside its home modules, the person attribute it reads, its contribution to a home-parts list and its judge: here `person-options.nix` declares `flake.users.<account>.macDefaults`, `home-parts.nix` contributes to `flake.darwinHomeParts`, and `obligation.nix` registers the `perUserMacDefaults` fleet obligation.

A person's values live in `users/<account>/mac-defaults.nix`:

- `dockApps`: names from `flake.lib.macApplications` (`modules/lib/mac-applications.nix`).
- `preferences`: a module in the option space of home-manager's `targets.darwin.defaults`, whose declared options are type-checked and whose other domains and keys are not.
- `raycastIgnore`: described below.
- `keyboardModifierMappings`: keyed `"<VendorID>-<ProductID>-0"` in decimal, each a list of `{ Src; Dst; }` keyboard-page usages (`0x700000000` + usage, or Fn `0xFF00000003`) in the order macOS stores them.

Every Mac a person is attached to installs the casks of their Dock (`modules/darwin/mac-dock-apps.nix`).

Values are layered by priority, so each layer replaces the one below, lists included: the baseline at `lib.mkDefault` on each key, the person's `dockApps`, `preferences` and `keyboardModifierMappings` at `lib.mkOverride 900`, and the attachment's `overrides` at normal priority.
A person who sets a key to `null` leaves it unwritten, keeping whatever their account holds.
Two keys differ from home-manager's typed options.
`AppleMetricUnits` is stored as the integer `0`, which home-manager types as a bool, so it is written under the domain `"-g"`, the same store as `NSGlobalDomain`.
Finder's path bar is the key `ShowPathbar`, not home-manager's `ShowPathBar`, which names another key.

`raycast.nix` seeds Raycast's `com.raycast.macos` domain with crs58's interface choices and Raycast's own policy keys `SkipInitialSetup` and `ReplaceDefaultLauncher`.
Raycast v2 reads the seeded keys at its first launch in an account, skips its walkthrough and takes ⌘Space from Spotlight.
It then keeps its settings in its own database, so a later activation changes nothing a person has set in Raycast.
The keys are first-launch seeds that stay in the account's store without being the live setting, so a value in a person's record reaches only an account that has not launched Raycast yet.

`raycast-ignore.nix` declares `vanixiets.raycastIgnore`, which installs `~/.rayignore` so that Raycast's file search neither lists nor re-indexes folders named `node_modules` or `target`, nor what lies five or more folders deep in one named `logs`; reports nearer the top of a `logs` folder stay findable.
It is off by default because it hides files from a search.
A person turns it on for their homes on every Mac with `macDefaults.raycastIgnore = true` in their record, and a host for all its attached homes with `home-manager.sharedModules = [ { vanixiets.raycastIgnore.enable = true; } ]`.
The option's default decides for the rest.

Stays manual: the hotkey preset, the Window Management hotkeys, extensions, snippets, quicklinks and extension logins, which each person brings over with Raycast's own Export and Import Settings & Data.
On a Mac still running Raycast v1, the upgrade to v2 is manual too, and the seeded keys mean nothing before it.

## Browser profiles

`zen-browser/` declares a person's Zen profile as three layers, each beating the one below: the fleet baseline in the aspect at `lib.mkDefault` on each key, the person's record at `lib.mkOverride 900`, and the attachment's `overrides` at normal priority.
The baseline (`flake.lib.zenBrowserBaseline`) turns off the saving of passwords and form data, DNS over HTTPS, telemetry and the in-app updater.
It makes closing a tab select its neighbour rather than the most recently used or opener tab, and declares the seven baseline add-ons from AMO as `normal_installed`.
The feature declares the person's record, `flake.users.<account>.zenBrowser` (`zen-browser/person.nix`: add-ons beyond the baseline, prefs, search engines and keywords, containers, workspaces, shortcuts, userChrome, homepage), and a person writes it in `users/<account>/zen-browser.nix`; its `apply` refuses a malformed add-on id and any identity, sync or credential pref.
Search, containers, workspaces, shortcuts and userChrome are written only when the person declares them, so an adopter's own engines and containers stay.

A home takes the browser only through its attachment's `zenBrowser.profilePath` (`modules/lib/host-users.nix`), allowed on a host tagged `workstation`: `zen-browser/default.nix` contributes `flake.attachmentFieldParts.zenBrowser`, which imports the aspect and sets the profile directory, and the integration imports the parts of every non-null field.
On Linux the home installs the flake's wrapped `zen-beta` and writes `profiles.ini`, so the declared directory is the one Zen opens.
On a Mac the `zen` cask of `darwin.base-homebrew` is the application, and its policies reach it through the `app.zen-browser.zen` user defaults.
There, Zen selects its profile through `installs.ini` and rewrites `profiles.ini` itself.
The home therefore leaves both files to Zen, and the activation step `zenProfileGuard` (`pkgs/by-name/zen-profile-guard`) stops the activation when no install opens the declared directory.
A person new to Zen on a Mac launches it once, then records the directory it created.
The `zenBrowserObligations` fleet obligation (`zen-browser/obligations.nix`) judges every opted-in home in the machine checks.

Stays manual: Firefox Sync sign-in, logins, cookies, history, tabs, pins, essentials and folders, add-on data and whether an add-on is enabled, add-ons not on AMO, and the toolbar layout and mods.
The backup taken before a Mac's profile is first adopted is manual too, and so is deleting unused profiles, which only the person does, by hand.
A workspace is declared only under the id Zen stores it with; one stored without braces is left undeclared, because the vendored writer adds braces and would add a second workspace.
Declaring a workspace also replaces its stored theme (gradient colours, opacity, texture) with the vendored module's defaults and re-sorts the session's tabs by their `index`, and a person's record cannot yet declare a workspace theme.

## Development modules

`flake.modules.homeManager.repository-acquisition` supplies `ghq`, `ghq-sync`, `dependency-sources` and direct `zoxide` lookup without enabling interactive shell hooks.
It uses `programs.zoxide.package` directly when the program module is disabled; when that module is enabled, it owns both installation and shell integration.
This deliberate raw-package exception allows noninteractive lookup without changing the terminal aggregate's behavior.
The `ghq`, `ghq-sync` and `dependency-sources` constituent exports preserve the existing split: `development` selects only `ghq`, while `tools` selects the two wrappers.

`programs.ghq-shared.root`, declared by `ghq-shared-option` and imported by both `ghq` and `ghq-sync`, defaults to null and leaves both unchanged.
A host that shares one ghq tree (`services.shared-reference-tree`, `modules/system/shared-reference-tree.nix`) sets it for each participating account.
The account's home then sets `ghq.root`, one `safe.directory = <root>/*` and `safe.bareRepository = explicit`, and links `~/ghq` to the root once no directory is in the way.
It also swaps `ghq` for `pkgs.ghq-shared`'s wrapper, and `ghq-sync` for a build that hands `--deepen`, `--full` and `--hydrate` to the tree's writer.

That home also adds a `programs.git.includes` entry with condition `gitdir:<root>/`.
On darwin, a root under `/var/` gets a second one with `gitdir:/private<root>/`, because git matches the resolved path and macOS resolves `/var` to `/private/var`.
Each entry empties `filter.lfs.{process,clean,smudge}` and sets `filter.lfs.required = false` (`flake.lib.sharedReferenceTreeLfsPolicy`).
It does so because the shared tree holds LFS pointer files as committed and the writer's git runs no LFS filter.
Without these settings, the account's own git-lfs would see every smudged file as changed and fail writing an LFS cache it cannot write.
The same include sets `protocol.allow = never` (`flake.lib.sharedReferenceTreeTransportPolicy`), so the account's git starts no transport inside the shared tree.
There, a read needing content a blobless copy lacks fails at once with `transport '<scheme>' not allowed` instead of an on-demand fetch that cannot write the tree.
The host modules reject a participant whose includes lack this setting or whose git settings carry a `protocol.<name>.allow` key, which would outrank it.

`safe.bareRepository = explicit` applies to all of a participating account's git use, not only the shared tree, because git reads it before discovering a repository.
For such an account, entering a bare repository and running git there (`cd x.git && git log`, `git -C hub.git worktree add`) fails with "cannot use bare repository" until the repository is named with `git --git-dir=<path>` or `GIT_DIR=<path>`.

The `ghq` wrapper defers to the writer only when the caller's effective ghq root resolves to the shared root, and is plain nixpkgs `ghq` otherwise.
That is why the repository's development shell can carry the wrapper in place of `pkgs.ghq`.
The writer's update follows a change of the remote's default branch.
A lazy clone switches to the new branch at its depth.
A full clone moves `origin/HEAD`, and switches only when it was on the previous default with no local change.
The writer's update never deletes, renames or relocates a clone.
`ghq-sync --audit [QUERY]`, run as a participating account with that account's own `gh` token, reports renamed, transferred, deleted, archived, letter-case-only and default-branch drift against GitHub's API.
It prints the commands an administrator runs as the writer to retire or relocate a clone, and changes nothing itself.

`engineering-tools` groups recipe execution, edit checking and structured-output inspection through `just`, `uncomment` (from `uncomment-bin`), `ratchet`, `jc`, `jaq` and `yq`, and imports `cli-host-inspection` (`modules/system/cli-tools/host-inspection.nix`), so every home that selects it, directly or through `development`, can inspect the host it runs on.
It also imports `language-servers` (`development/language-servers.nix`), the language servers agents and editors find on PATH (nixd, bash-language-server with `shellcheck` and `shfmt`, yaml-language-server, tombi, markdown-oxide, basedpyright, TypeScript 7's `tsc`, vscode-langservers-extracted, likec4, just-lsp, lua-language-server, texlab and tinymist) and `deno` (from `deno-fmt`) for `deno fmt`, the same list the development shell carries.
The servers that must match a compiler are in `languages/` beside it: rust-analyzer, ocaml-lsp, gopls and `lean-language-server`, which runs the `lake serve` of the Lean version a project pins; a project's dev shell, first on PATH, supplies its own instead.
`languages/haskell.nix` installs no haskell-language-server, which would add 6.1 GB to every home; a Haskell project's dev shell supplies it.
`checks.x86_64-linux.language-servers` starts each server omp is configured for from the `crs58` home's PATH and requires its answer to `initialize`.

`nix-development` exposes the group in `development/nix-tools.nix`, less `nixd`, which moved to `language-servers`.
`development` imports both groups without moving its other domain, diagram or clipboard tools into them.
These Home Manager exports use consumer packages and stable module identities, so importing a named capability alongside its aggregate does not duplicate its contribution.
They require neither personal secrets nor `osConfig`, and selecting them confers no credentials or host authority.

`nix-development` installs the `nix-eval-jobs` its host chose, and on a host that evaluates with iets, `nix-eval-jobs-stock` beside it, so the user profile, which precedes the system profile on PATH, never shadows the host's evaluator.
The host's memory in `flake.lib.hosts` makes the choice, and so does nothing in the home (`modules/lib/README.md`, Evaluators).
On NixOS the home takes the lock-wrapped packages of `services.nixEvalLock`, and on darwin those of `vanixiets.nixEvalJobs`.
A standalone home, and a home on a NixOS host without the evaluation lock, gets stock `nix-eval-jobs`.

`neovim` supplies plain Home Manager Neovim without personal plugins or language-provider hooks; the human `development` aggregate keeps its LazyVim configuration.
The Git feature owns `git-xet` when Git LFS uses the configured xet transfer, rather than relying on the general development package list.
`omnigent-worker` selects these editor and Git dependencies alongside repository acquisition, engineering tools, Nix development, OpenSpec and Mergify.
Workers explicitly enable OpenSpec's existing configuration and both schema bundles.
Mergify installation is not authenticated workflow readiness: credential-adapter review and publication authorization remain separate.
`pandoc`, `typst` and `worktrunk` are likewise exported from `tools` and `ai` with stable identities; `users/claude-sandbox` selects them with the Git, Jujutsu, GitHub, Linear, ghq, jq, ripgrep and fd modules rather than importing `development`, whose radicle module needs a sops secret and a systemd user unit.

## Common pitfalls

Adding a file activates it on the next evaluation; there is no registration step.
An untracked file is invisible to `nix flake check`, so run `git add` before evaluating.

A user's evaluated package set is a contract for that user.
Moving a declaration between files must not change `home.packages` for any user unless the change is the point.
No check pins these sets, because a committed manifest would need regenerating on every package change.
Instead, `just nix home-package-names` prints the sorted package names of every configuration for one system, the current one by default; run it on the base and on the change and diff the two outputs to review a relocation.

The `<aggregate>/tools.nix` files hold raw packages that no home-manager module owns yet; they are split into per-program files as modules are adopted.

`users/claude-sandbox` is activated as root inside a Claude Code cloud session's container, which has no systemd user manager, and `users/antigravity` as the user antigravity inside an Antigravity remote environment, through the same `sandbox` aggregate.
Modules that read sops secrets fail there and are their own aggregates, which the sandbox profiles do not take.
Modules that start user services start none there, through `vanixiets.sandbox.userServiceManager`.
An activation must also succeed under a user manager with no key present, which is what `base/sops-install-without-systemd.nix` provides.

On a Mac a home's sops secrets live on a RAM disk under the account's `DARWIN_USER_TEMP_DIR` (`secrets.d`), so a restart erases them.
A system LaunchDaemon `org.nixos.sops-nix-<user>` from `modules/darwin/sops-boot-install.nix` recreates them at boot.
Each activation restarts the per-user LaunchAgent.
That agent no longer runs when it is loaded, so that it cannot race the daemon at boot.

A launchd agent of a darwin home sets `launchd.agents.<name>.domain` where it is defined, which `core/launchd-domains.nix` asserts.
home-manager's default, `gui`, bootstraps into the account's graphical session and fails the whole activation with `Bootstrap failed: 125` when the account has no screen session on that Mac; `user` agents load into `user/<uid>` at activation and, through home-manager's `launchd-primer` daemon, at every boot.
`jj-pr-sync` stays `gui` because `gh` keeps its token in the login keychain, which processes outside the graphical session cannot read.
An account deployed while it has no screen session on its Mac sets `deploysWithoutScreenSession = true` in its attachment's `overrides` in `modules/lib/host-users.nix`, and `core/launchd-domains.nix` then rejects any enabled `gui` agent in that home; `jj-pr-sync` defaults to off in such a home.

## Verification

```bash
direnv exec . nix flake check --accept-flake-config
direnv exec . just nix home-package-names
direnv exec . nix eval --accept-flake-config --json .#lib.homePackageNames --apply 'f: (f "aarch64-darwin")."raquel@aarch64-darwin"'
direnv exec . nix eval --accept-flake-config --json '.#homeConfigurations."crs58@x86_64-linux".config.home.packages' --apply 'ps: builtins.sort builtins.lessThan (map (p: p.name) ps)'
direnv exec . nix build --accept-flake-config '.#homeConfigurations."claude-sandbox@x86_64-linux".activationPackage'
```

The first is the closure operator every change must pass.
The second prints the per-user package names on this host; the diff of its output between base and change is the delta a reviewer reads.
The third produces one user's entry for another system from a host that can evaluate that configuration.
The fourth shows one user's versioned package names, for the case where a relocation could change a version rather than a name.
The fifth builds the `claude-sandbox` profile, which runs in a hosted agent sandbox.

## Directory structure

- `agents/`: agent CLIs (apm, droid, gemini-cli, claudebox, claude-monitor, golem, hindsight, ouroboros); secret-free like `herdr/`, because the harness supplies credentials at run time, whereas `ai/` reads sops secrets.
  Distinct from the `agents-md` module under `modules/`, which generates the per-harness context files (`AGENTS.md`, `CLAUDE.md`, and others).
- `ai/`: agent tooling that needs sops secrets (opencode, moshi); indexed by its own README.
- `base/`: sops-nix wiring, including activation without systemd.
- `bioinformatics/`: sequence alignment and SRA retrieval (minimap2, STAR, xsra).
- `compute/`: cloud, container, and Kubernetes command-line tools (gcloud, kubectl, helm, argo, crane, lima, and others).
- `core/`: fontconfig, XDG, Catppuccin, session variables, SSH, Bitwarden; imported by every user.
- `database/`: database engines and clients (PostgreSQL, SQLite, DuckDB, DataFusion, Turso, Supabase).
- `development/`: editors (LazyVim neovim, helix), version control (git, jujutsu, radicle), terminal emulators (ghostty, wezterm) and the fonts they render, general and Nix development tools, and their configuration; agent CLIs live in `agents/`.
  Its parts some homes cannot take are their own aggregates.
  `development-radicle` is a Radicle node with its key `radicle-key`; a home that takes it gets a running node.
  It is in no shared list, so such a home appends it.
  `development-gui` has ghostty, wezterm, Zed's settings, dino and the fonts.
  `development-vcs-personal` has the personal git, gh and jujutsu variants and `vcs-signing`.
- `herdr/`: the herdr terminal multiplexer, `browser-terminal`, its ttyd front end for the sandbox, and the `htab` and `osc52-pane` helpers; secret-free.
- `languages/`: one file per language toolchain (Rust, TypeScript, Go, Scala, Python, Haskell, OCaml, Elixir, proof assistants) at the latest stable version nixpkgs ships.
  For quick experiments with other versions, use proto as a dynamic version manager or a reproducible language-specific flake instead of editing these files.
- `linux-workstation/`: GUI applications for graphical Linux homes (Zed, Calibre, Zathura, gdu, Delta, Antigravity Hub), plus the on-demand `calibre-library-sync` mirror and `rclone-gdrive`.
  The mirror and `rclone-gdrive` read a read-only Google Drive rclone config that sops-nix renders from the user's secrets.
  The directory's module is imported per host by machines with a graphical session, never by headless homes or through `aggregates`.
  Zed is nixpkgs' plain `zed-editor` here, whose downloaded language servers and agent binaries run through the host's nix-ld (`modules/nixos/generic-linux-binaries.nix`), and the `zed` cask of the base cask list (`modules/darwin/homebrew.nix`) on every Mac; `development/zed` holds its settings for both.
  Its command is `zeditor` on both, from nixpkgs' package here and from our package `zeditor` through the darwin aspect `modules/darwin/zeditor.nix` that `darwin-workstation` imports, because ZFS's event daemon is `zed` on a ZFS host's system PATH.
  Delta is `pkgs.zed-delta` from an overlay here and the `zed-delta` cask on every Mac, through the `zed-delta` darwin aspect (`modules/darwin/zed-delta.nix`) that `darwin-workstation` imports; its command is `zed-delta` on both, because `delta` is the git diff pager that git, jj and lazygit call.
  On Linux the overlay's wrapper runs Delta, its desktop entries included, with `safe.bareRepository=all` through `GIT_CONFIG_COUNT`, so git accepts the bare repositories Delta manages under `~/.local/share/delta` while the account's own setting stays `explicit`.
- `mac-defaults/`: each person's macOS preferences and Dock on every Mac they are attached to, selected by `flake.darwinHomeParts` (Mac preferences, above).
- `modules/`: option-declaring home-manager modules consumed by aggregates: `agents-md`, and `managed-configs`, which writes configuration files an application also rewrites at runtime as declared settings plus app-owned keys kept from the existing file.
- `publishing/`: document and media production (Quarto, ImageMagick, PDF tools, SVG tools, mermaid, asciinema).
- `security/`: secrets and key handling (age, sops, ssh-to-age, Bitwarden CLI, YubiKey, gitleaks, aws-vault).
- `shell/`: bash, fish, atuin, tmux, zellij, yazi, session path, shell aliases.
- `terminal/`: terminal utilities with `programs.*` modules (bat, btop, fzf, zoxide, and others) and the raw Unix, I/O, and compression tools.
- `tern/`: Tern's viewer settings, read-only paths to Tern's directories, and on Linux viewers the launcher for the installed profile; its README covers restarting Tern's sessions after an update on a Mac.
- `tern-carly/`: links Carly's memory (`vanixiets.tern.carlyDir`) into a clone's `carly/` and commits that `carly/` every 15 minutes, on viewer hosts where the directory is known.
  With `vanixiets.ternCarly.copySessions`, off by default, a Mac also copies Carly's session files every hour to `~/.local/share/carly-sessions/`, masked by the telemetry collector's credential rules, so that agents can search them: `--harness omp --path ~/.local/share/carly-sessions` in the `meta-search-sessions` skill's keyword search.
  agentsview does not read that folder, but it does read the sessions of agents that quote it.
  Deleting a session at the source does not delete its copy, which then stays masked by the rules of its last run and is not masked again when they change.
- `tools/`: operator tooling (nix helpers, gpg, awscli, k9s, texlive, typst, repository sync), and `ntfy-send`, which the agent hooks post through and which reaches ntfy as `ntfy.sciexp.internal` on every platform (`pkgs/by-name/ntfy-send/package.nix`).
- `users/`: identity, aggregate lists, and per-user overrides; `lib.nix` declares `flake.users`.

Top-level files: `app.nix` (the `home` app, an `nh`-based `home-switch`), `configurations.nix`, `mk-home.nix`; `home-bootstrap` lives in `modules/apps/bootstrap/`.

## References

`github:mightyiam/dendritic` states the pattern.
`github:drupol/infra` shows feature ownership carried through: nearly every tool is enabled through its `programs.*` or `services.*` module, and each of the few raw packages sits inside the feature that uses it.
`github:GaetanLePage/nix-config` injects `core` into every home host and keeps each secret inside the feature that reads it.
To read them locally, acquire each with `ghq` as the `dependency-source-acquisition` skill describes.
