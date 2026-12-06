## Context

A standalone home is `flake.users.<name>.aggregates ++ [ contentPrivate identity ]` (`modules/home/users/lib.nix`), built by `mk-home.nix` with `package-order`, which sorts `home.packages` by name (`modules/system/package-order.nix`).
Three facts about the present lists shape this design:

- `flake.lib.defaultAggregates` (`modules/home/users/lib.nix`) is `base-sops agents bioinformatics compute core database development languages publishing security shell terminal tools agents-md`, without `herdr`. christophersmith, janettesmith, raquel and tara take it; `runner` takes it plus `mac-defaults`. `crs58` does not take it: its list is the same aggregates with `ai` and `herdr` interleaved.
- `claude-sandbox` and `antigravity` write out the same nineteen aggregates after `base-sops sandbox`, `claude-sandbox` adding `claude-code-hooks`.
- No value names the aggregates that give a person a shell, terminal, editor and tools. The removed `ubuntu` profile (deleted in `a658af0cc3`) listed `base-sops core development herdr sandbox shell terminal` for an interactive sandbox, with its own sops file.

`development` cannot be added to a sandbox profile as it stands.
Evaluating the present `antigravity` home extended with it fails twice over: `programs.git.package` is defined by both `git?full=true` (development's personal variant) and `git?full=false` (the agent variant the profile lists), which `exportAs` keeps as two modules on purpose (`modules/home/development/git.nix`); and with that conflict removed, `sops.defaultSopsFile` is accessed with no value, because `development/radicle.nix` sets `sops.secrets.ssh-signing-key.path`, declaring the secret.
`gh.nix` and `jujutsu.nix` have the same personal and agent variants, and the personal git variant names `~/.git-credentials`, which `crs58`'s own file renders from sops.

The home README states the rules this design applies:

> One aggregate, one capability, one secret posture.
> If part of an aggregate needs a sops secret and part does not, split it, so that a user who lacks the secret can still import the secret-free part.

> Per-user exceptions are overrides, not omissions.
> A user who cannot run one module of an aggregate imports the aggregate and disables that module with `lib.mkForce` in `users/<name>/default.nix`, keeping the rest of the capability; an exception shared by several users is its own aggregate.

> Configure at the consumer.
> Fonts belong beside the terminal emulators that render them.

`modules/README.md` §The unit adds that "a part of a concern is named `<name>-<part>` and lives in the concern's file or directory".
A fact about the home that a part reads follows one convention: the module that owns the fact declares an option, and readers use `config.<option> or <default>`. `deploysWithoutScreenSession` is declared by `core/launchd-domains.nix` and read by `jj-pr-sync` as `config.deploysWithoutScreenSession or false` (`development/jj-pr-tags.nix`); atuin deploys its key only when the home declares `atuin-key` (`shell/atuin.nix`), so atuin already runs unsynced in a home that declares no key.
Facts about a sandbox platform that the setup app reads outside home-manager already live in `flake.lib.sandboxSetupProfiles.<profile>` (`modules/apps/sandbox-setup.nix`), as `platformPathFiles` does.

What judges composition today:

- `structure-aspect-parts` (`checks/structure/aspect-parts.nix`) holds the NixOS and darwin `base` lists and the home `ai` list to their parts' files; it does not judge which aggregates a home takes.
- The `compositionRoutes` fleet obligation (`lib/composition.nix`) judges route kinds for the NixOS and darwin hosts only; `modules/README.md` §How a named module reaches a configuration says it "does not judge … homes, integrated or standalone", although every `homeConfigurations.<name>.graph` exists and `just nix composition <home>` renders it.
- `checks/home.nix` builds the activation package of `crs58` and of each standalone home no host attaches (including `claude-sandbox` and `antigravity`), so nixbot publishes them to `cache.scientistexperience.net`; building an activation package evaluates the home's `assertions`.
- `structure-home-configurations` (`checks/structure/flake-shape.nix`) pins the list of home configuration names; `structure-fleet` beside it shows the form of a witness: `flake.lib.machineCheckProblem` (`lib/hosts.nix`) returns the problem for one value, the registry's type calls it, and the check calls it on a synthetic record whose expected message it names.

## Evidence

All evaluated with `nix-stock` (Nix 2.35.6) on stibnite against trunk `8b62cec60d`, through `git+file://…?rev=` so no working-tree file entered; no other `nix-eval-jobs` or iets process was running.

**E1. The lists of D1 leave every person's x86_64-linux standalone home unchanged.**
A home rebuilt through `home-manager.lib.homeManagerConfiguration` with the same modules `mk-home.nix` adds gave the activation drvPath of `homeConfigurations` for each list as written.
Each home taken from D1's lists, with today's aggregates in the new order (`[ core development shell terminal ]` first, then the rest of `defaultAggregates`), gave its present drvPath: christophersmith `lifmf8lp…`, janettesmith `b2k56l40…`, raquel `q0s3rjc3…` and tara `9ywc3l8b…` on x86_64-linux taking the reordered `defaultAggregates`; `crs58@x86_64-linux` taking it `++ [ ai herdr ]` (`ln8ffmlk…`); `claude-sandbox@x86_64-linux` taking `[ base-sops sandbox ] ++` the shared agent list `++ [ claude-code-hooks ]` (`qrkvqm84…`); `antigravity@x86_64-linux` taking `[ base-sops sandbox ] ++` the shared agent list (`lrfn7dwf…`).
`runner` has no Linux home, and evaluating `runner@aarch64-darwin` on stibnite failed with `opening directory '/Users/runner/.config': Permission denied`, so it was not compared; the other darwin homes, the six aarch64-linux homes and the host-integrated homes were not evaluated either, and D6 compares them.
Moving a module between aggregates is not reordering, so `just drv-diff` remains the oracle for the split itself (D6).

**E2. home-manager can retarget its bash files.**
`modules/programs/bash.nix` writes `.bash_profile`, `.profile` and `.bashrc` as `home.file.<name>.source`, and `home.file.<name>.target` is an ordinary option whose default is the attribute name (`modules/lib/file-type.nix`).
The present `antigravity` home extended with `shell`, `programs.bash.enable` at priority 40, `.bashrc` and `.profile` retargeted under `.config/sandbox-shell/` and `.bash_profile` disabled evaluated; its bash-related targets were `.config/sandbox-shell/bashrc` and `.config/sandbox-shell/profile`, and the generated bashrc held `[[ $- == *i* ]] || return`, `alias -- e=nvim`, the fzf key bindings, `direnv-instant hook bash`, carapace, `bash-preexec` with `atuin init bash`, and `zoxide init bash` (starship is in `development`, not extended there).
Reading that text built one small text derivation (`bashrc`) on a remote builder; nothing else was built.
With the interactive list, `programs.bash.sessionVariables` evaluates to `{}` and `programs.bash.profileExtra` to `""`, so the generated `.profile` would hold nothing but the source of `hm-session-vars.sh`.

**E3. The interactive composition adds no session PATH entry.**
`home.sessionPath` is empty for the present home and for the home extended with `core shell development herdr`, so `hm-session-vars.sh` prepends nothing; the only PATH change is `shell/session-path.nix`'s append to the bash init, which keeps `/opt/antigravity/bin` first.
The extended home's session variables are `EDITOR FZF_CTRL_R_COMMAND FZF_DEFAULT_OPTS_FILE FZF_TMUX GIT_OPTIONAL_LOCKS GLAMOUR_STYLE LANG LC_ALL LC_CTYPE LG_CONFIG_FILE LOCALE_ARCHIVE_2_27 MANPAGER MANROFFOPT STARSHIP_CONFIG XDG_BIN_HOME XDG_CACHE_HOME XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME`.

**E4. Closure cost, measured without building.**
Method: evaluate the present `antigravity` home extended with each candidate (the git variant conflict and the missing sops file neutralised for measurement only), take the store paths of `home.packages` and of every `home.file` source, walk their closures through `.narinfo` files from `https://cache.nixos.org`, then `https://cache.scientistexperience.net`, and report what they add to the present home's closure.
The present home's activation package (`m9k0givz…-home-manager-generation`) is in the fleet cache with its whole closure: 679 paths, 5.81 GB uncompressed. `crs58@x86_64-linux`'s (`5gqh0lyk…`) is 2,355 paths, 33.32 GB.
Sizes are uncompressed (NAR). Realise seconds scale the measured 70-92 s for 5.81 GB (63-83 MB/s) and are estimates; the platform's real figures come from the acceptance run.
"The split development" is `development` less the roots of radicle, ghostty, wezterm, dino and the fonts, which D2 moves out.

| Added to the present home | GB added | Realise s added, estimated |
|---|---|---|
| (a) core, shell, the split development, without the editor | 3.23 | 39-51 |
| (b) the same with the editor (neovim with LazyVim and its plugins) | 5.74 | 69-91 |
| the editor alone, within (b) | 2.51 | 30-40 |
| (c) fish, within (a) | 0.045 | 1 |
| herdr, on top of (b) | 0.03 | 0-1 |
| the profile D7 takes: (b) and herdr | 5.78 | 70-92 |
| core, shell and development unsplit | 7.36 | 89-117 |
| security, alone | 0.24 | 3-4 |
| tools, alone | 1.47 | 18-23 |
| agents, alone | 2.14 | 26-34 |
| database, alone | 0.31 | 4-5 |
| publishing, alone | 2.12 | 26-34 |
| compute, alone | 4.41 | 53-70 |
| languages, alone | 7.54 | 91-120 |
| bioinformatics, alone | 0.02 | 0 |
| all of crs58's home | 27.45 | 331-436 |

The profile D7 takes is therefore about 11.6 GB against 5.8 GB today, an estimated 139-183 s of realise against 70-92 s.
Rows overlap and do not add up.
An earlier single row for `development` alone (4.40 GB, 2.78 GB split) understated it: without `core`, the editor's wrapper evaluates to a different derivation (`bnsxr32z…-neovim-0.12.6`), which is in neither cache, so its plugin closure was not walked; with `core` present, whose catppuccin theme enters the editor's configuration, the wrapper is `7353p0ik…`, the one CI published for `crs58`, and the closure is counted. `core` plus `development` unsplit adds 6.89 GB. The rows above are each measured as one composition that includes `core`.
Fish costs nothing extra to hand over to: `shell` already enables `programs.fish`, and the 0.045 GB is what leaving fish out of `shell` would save.
Within the unsplit composition, the largest exclusive contributions besides the editor's wrapper (2.27 GB) are the Monaspace fonts (761 MB and 406 MB), `dvc` (399 MB), `incus` (353 MB), helix (226 MB), the editor's generated `init.lua` (221 MB with what it references), `nix-prefetch-scripts` (219 MB), Cascadia Code (173 MB) and wezterm (165 MB).
About twenty paths of each composition are in neither cache, all small generated configuration files (for example `hm_.configzsh.zshrc`, `jujutsu-config`, `starship-config`), which CI builds and publishes with the profile.

**E5. What the posture rules cost to evaluate.**
The secret and unit rules are assertions of `sandbox` (D5), evaluated when each sandbox home's existing `home-manager-<profile>` check builds its activation package, so they add no evaluation beyond reading values that check already forces: the secrets' definitions with their files, and the names of the enabled user units.
The graphical rule is a check that forces each profile's `homeConfigurations.<profile>.graph`, the module system's import tree, which the activation package's evaluation also computes but which a separate check attribute may evaluate in a separate evaluator worker. Read as separate `nix-stock eval` processes with the evaluation cache off, each home's secret definitions, user units and graph together took 6.5 s for `antigravity@x86_64-linux` and 4.7 s for `claude-sandbox@x86_64-linux`, each including about 2.6-3.7 s of loading the flake (a minimal home's read took 2.6-3.7 s); so the graphical check costs at most about 11 s, and less when it shares a worker with the home checks. Its witness evaluates only synthetic graphs.
`claude-sandbox`'s secrets are defined in `users/claude-sandbox/default.nix` and its one user unit is `sops-nix`, which sops-nix declares for any home with secrets and `sandbox` replaces with `sopsInstallWithoutSystemd`; `sops.nix` of sops-nix itself also appears among the secret definitions' files. The rules exempt both.

**E6. What the Antigravity terminal showed, 2026-12-06.**
In a fresh conversation at the first step of D8, with Neovim in the app's terminal, mini.icons' ASCII style drew letters in the explorer (D, L, M, R, Y, J, N, T, P). Boxes remained on the dashboard's ten key icons; in the explorer, on the search prompt's icon and on the root directory line; and in the status line, before the branch name, beside the two diagnostic counts, before a count on the right, before the clock, and once in the middle section on the dashboard view. Completion menus, gutter signs, the fold column, notifications, the lazy.nvim window, noice's command line, bufferline and which-key were not yet looked at. Read against the packaged sources: the dashboard icons are LazyVim's nine keys (`plugins/ui.lua`) and the snacks picker extra's Projects key; the prompt is snacks' `picker.prompt`; the root line is an open directory, which snacks draws from `picker.icons.files.dir_open`; the branch icon is lualine's branch component default; the diagnostic icons are LazyVim's `icons.diagnostics`; the right-hand count is most likely the `diff` component with LazyVim's `icons.git`, lazy.nvim's update count being unlikely while its checker is off; the clock's icon is inside LazyVim's clock function; and the middle box is not identified. The same day `printf '🌱 main 🔖 x\n'` drew both emoji in that terminal.

## Goals / Non-Goals

**Goals:**
- A person's interactive terminal in an Antigravity environment has his prompt, history, shell tools, editor and aliases, from the same aggregate values his own homes take.
- Agent commands in that environment keep their PATH order, the platform's `gh`, their git author and their environment.
- Every person's home and `claude-sandbox`'s activation package stay byte-identical.
- What a sandbox home may contain is judged, not remembered.
- No fact about one sandbox platform is fixed inside the shared `sandbox` aggregate.

**Non-Goals:**
- Secrets in a sandbox profile, atuin sync, commit signing, radicle.
- GUI applications, user services or a user manager in a sandbox.
- Changing what the platform's agent does with `~/.bashrc`.
- A mode in which home-manager owns a sandbox's shell startup files; a platform that needs one adds it in its own change, with its measurement.

## Decisions

### D1: Name the interactive list and the agent list beside `defaultAggregates`

- **Choice**: `modules/home/users/lib.nix` defines `flake.lib.interactiveAggregates` (`core development shell terminal`, `development` after the split of D2), `flake.lib.defaultAggregates = interactiveAggregates ++ [ base-sops agents bioinformatics compute database languages publishing security tools agents-md ]` plus the aggregates D2 creates, and `flake.lib.agentSandboxAggregates`, the nineteen aggregates both sandbox profiles list after `base-sops sandbox`. `crs58` takes `defaultAggregates ++ [ ai herdr ]`; the other people keep `defaultAggregates`; `claude-sandbox` takes `[ base-sops sandbox ] ++ agentSandboxAggregates ++ [ claude-code-hooks ]`; `antigravity` takes `[ base-sops sandbox ] ++ agentSandboxAggregates ++ interactiveAggregates ++ [ herdr ]`. No person's home gains an aggregate. `modules/README.md` §Where an addition goes gains the row "A set of aggregates several users take: a `flake.lib` list in `home/users/lib.nix`, beside `defaultAggregates`, taken whole by each user and extended only by appending".
- **Rationale**: the registry already expresses "this user takes what most people take, plus one thing" as a shared value (`runner`). An alias is not that relation: `aliases-fold.nix` copies the target's meta, aggregates, systems and private content, so an alias is the same person in another account. A copy of crs58's list with items removed would restate it and drift. `herdr` is not in `defaultAggregates` today, so it stays an appended aggregate for crs58 and for the sandbox profile, which takes it because the removed `ubuntu` profile did and it costs 0.03 GB.
- **Evidence**: E1.
- **Boundary**: first-party source only.

### D2: Split `development` into parts some homes cannot take

- **Choice**: three parts of the `development` concern, named in its `<name>-<part>` form, with their files staying under `modules/home/development/` (no file moves): `development-radicle` (`radicle.nix`); `development-gui` (ghostty, wezterm, Zed's settings, dino and `fonts.nix`, keeping the fonts beside the emulators that render them); and `development-vcs-personal` (the personal git, gh and jujutsu variants with `vcs-signing`), while a sandbox keeps the agent variants of `agentSandboxAggregates`. `defaultAggregates` lists all three, so a person's home composes the same modules as before. The home README's naming rule gains the sentence "A part of an aggregate that some homes cannot take, because it needs a secret, a user service or a display, is its own aggregate named `<aggregate>-<part>`, with its files in the aggregate's directory: `development-radicle`, `development-gui`, `development-vcs-personal`." The editor (`development/neovim`, LazyVim) stays in `development`: it needs no secret, service or display, and the sandbox profile takes it; its measured cost is 2.51 GB (E4). The services that stay (`jj-pr-sync` in `development`; `gpg-agent`, `home-manager-auto-expire` and the `rclone-config` unit in `tools`) read the fact of D3.
- **Rationale**: radicle needs a sops secret and a user unit, the GUI parts need a display, and the personal variants carry the person's credentials and signing; each is a different posture from the rest of `development`, and the agent and personal variants cannot share a home. The split is what lets `interactiveAggregates` be a list rather than a list with exceptions.
- **Consequence**: a sandbox home keeps the agent version-control variants, so commits made from the person's terminal in an Antigravity environment carry the sandbox profile's author (`~/.gitconfig`'s `user.name` and `user.email`) and are unsigned.
- **Alternatives considered**: `lib.mkForce` overrides in the sandbox profile (they cannot remove a secret declaration or a package from `home.packages`, and the rule reserves them for one user's exception); moving dino to `linux-workstation` (that aggregate is imported per graphical host, never through `aggregates`, so `crs58@x86_64-linux` would lose it); guards on a username, `disabledModules`, or imports conditional on configuration (not done: each hides composition in values).
- **Boundary**: first-party source; `exportAs` keys keep each moved module's identity, so a home reaching it by two names applies it once.

### D3: The fact "this home has no per-user service manager", in the repository's convention

- **Choice**: `sandbox` declares `vanixiets.sandbox.userServiceManager` (bool) and sets it to `lib.mkDefault false`; its description says it states whether the account has any per-user service manager, a systemd user manager or launchd's per-user domain, so it is never set false on a Mac by misreading it as "no systemd". A sandbox platform whose user manager works sets it true in the profile's home without `lib.mkForce`. Service-bearing parts read it as `config.vanixiets.sandbox.userServiceManager or true`, the `deploysWithoutScreenSession` idiom: `jj-pr-sync`'s default becomes `(config.vanixiets.sandbox.userServiceManager or true) && !(config.deploysWithoutScreenSession or false)`, `core/ssh-identity.nix` starts `ssh-agent` only where it reads true (replacing `sandbox`'s own `lib.mkForce false`), and `tools`' three units follow it. The routes by which homes receive modules stay as they are.
- **Rationale**: the convention needs no module every home receives; a home that does not take `sandbox` lacks the option and reads the default. A misspelled read silently takes that default, but the unit assertion of D5 fails any sandbox home with an enabled user unit, so a part that misreads the fact is caught in the first sandbox home that reaches it.
- **Not reused**: `sopsInstallWithoutSystemd.enable` selects how sops installs secrets, and a home with no secrets would have no reason to set it.
- **Boundary**: first-party source; a vendored home-manager module that starts a unit by itself (as `programs.rclone` does with remotes) is turned off by the part that enables it, never by patching the vendored module.

### D4: Platform facts are the profile's; `sandbox` implements the modes they name

- **Choice**: no fact about one platform is fixed inside `sandbox`. A fact the setup app reads outside home-manager is a field of `flake.lib.sandboxSetupProfiles.<profile>`, as `platformPathFiles` is; this change adds none. A fact a home module reads is an option of `sandbox` that the profile's own home (`users/<profile>/default.nix`) sets:
  - `vanixiets.sandbox.startupFile`, enum `"none"` (default) or `"platform-append"`: who owns the shell startup file. `"none"` is today's behaviour, `programs.bash.enable = lib.mkForce false`. `"platform-append"` means the platform owns `~/.bashrc` and the home adds one line to it; it is the only other mode this change implements.
  - `vanixiets.sandbox.rewriteRootNixProfiles`, bool, default false: whether the entry file replaces `/root/.nix-profile` in `NIX_PROFILES` and `XDG_DATA_DIRS` (A663).
  - `vanixiets.sandbox.handOverShell`, null or `"fish"`, default null: the shell the entry file hands a terminal over to.
  - D3's `vanixiets.sandbox.userServiceManager`.

  `antigravity`'s default.nix sets `startupFile = "platform-append"`, `rewriteRootNixProfiles = true` and `handOverShell = "fish"`, and inherits `userServiceManager = false`; `claude-sandbox` sets none of them.
- **With `"platform-append"`**:
  - `programs.bash.enable` is true; `home.file.".bashrc".target` is `.config/sandbox-shell/bashrc`, and `.profile` and `.bash_profile` are disabled, so no `home.file` entry targets `~/.bashrc`, `~/.profile` or `~/.bash_profile` (E2), and every home-manager bash integration (starship, atuin, zoxide, fzf, direnv, carapace, aliases) is in the generated bashrc with no hand-written init. Atuin's bash integration, defaulted off in `shell/atuin.nix` for a darwin build failure, is turned on.
  - The generated `.profile` would hold only the source of `hm-session-vars.sh`, `programs.bash.sessionVariables` and `programs.bash.profileExtra`, both of which are empty with the interactive list (E2), so it is not generated and the entry file sources `hm-session-vars.sh` itself. An assertion fails evaluation if either becomes non-empty, so nothing set there is silently lost.
  - The activation step `sandboxStartupLine`, after `linkGeneration`, creates `~/.bashrc` only when absent, refuses with a warning when it is a symlink, and appends `[ -r "$HOME/.config/sandbox-shell/entry.sh" ] && . "$HOME/.config/sandbox-shell/entry.sh"` only when that exact line is absent; it never rewrites or links the file. Nothing removes the line: after a switch to a home without the entry file its `-r` test makes it a no-op, and an Antigravity environment is discarded with its conversation (A616); a person who wants it gone deletes that one line.
  - The entry file returns at once unless `$-` contains `i`, its own test, since the platform's agent may strip the skel guard; returns if the plain shell variable `__sandbox_shell_configured` is set, and sets it without exporting it, so a nested shell or a herdr pane, which inherits the environment but not that variable, configures itself again; when `rewriteRootNixProfiles` is set, replaces `/root/.nix-profile` with `$HOME/.nix-profile` in `NIX_PROFILES` and `XDG_DATA_DIRS` by string substitution, sourcing nothing that touches PATH; and sources `~/.nix-profile/etc/profile.d/hm-session-vars.sh` and the generated bashrc.
  - Then, when `handOverShell` is `"fish"`, it defines a one-shot function and puts it at the front of `PROMPT_COMMAND`, prepending an array element when `PROMPT_COMMAND` is an array (bash 5.1 and later, which the platform's `/bin/bash` 5.2.21 and the home's bash 5.3 both are) and a line otherwise, because the generated bashrc's direnv-instant hook sets it as a string, bash-preexec 0.7.0 under atuin turns it into an array and replaces it again at the first prompt, and zoxide appends to whichever form it finds; starship adds itself to bash-preexec's `precmd_functions`. The first time bash is about to draw a prompt, after the rest of `~/.bashrc` has run, the function removes its own entry from either form and its definition, then, when `SANDBOX_NO_FISH` is unset, stdin is a terminal and `fish` is on PATH, probes that fish starts with `timeout 5 fish -c exit`. If the probe succeeds it runs `SANDBOX_NO_FISH=1 fish` and then `exit` with fish's status, whatever it is, because fish's `exit` and Ctrl-D return the last command's status and a non-zero status there is not a failure to start; one `exit` in fish closes the terminal, and bash has drawn no prompt. If the probe fails or times out, the person stays in the configured bash with one line saying fish did not start, and the rest of `PROMPT_COMMAND`, bash-preexec's installation among it, runs as usual. Fish gets the same integrations from `shell`'s fish module, and `SANDBOX_NO_FISH` exported into fish keeps a bash started from fish in bash. A shell that draws no prompt, `bash -ic` included, never hands over.
  - Whether the platform's `timeout --foreground -s HUP 3600 bash -l` reaches fish, a grandchild of `timeout`, is unknown: `--foreground` does not time out the command's children. An acceptance task keeps a terminal open past the hour.
- **Rationale**: on Antigravity the platform owns `~/.bashrc`, its agent appends exports to it and strips its non-interactive guard (A662), and the person's terminal is an interactive login bash (A660) whose skel `.profile` sources `.bashrc`; one appended line survives both. Handing over while bash is still reading `~/.bashrc` would leave every line the agent appends after the home's line unread when fish starts, so the hand-over waits for the first prompt. Agent commands there are non-interactive login shells (A665), so the entry file's own test keeps them free of the person's variables, prompt hooks and DEBUG trap. Fish is the person's interactive shell elsewhere and costs nothing extra (E4). `exec fish` is not used, so a fish that passes the probe and fails later still returns to bash.
- **Alternatives considered**: home-managing `~/.bashrc` (the platform's agent appends to it and `sed`s it, so a store link breaks both); `BASH_ENV` (unset in the terminal, and it reaches non-interactive shells); `/etc/profile.d` (needs root on every activation and reaches agent shells); fixing these behaviours inside `sandbox` (they are one platform's facts, and `claude-sandbox` and other platforms take `sandbox` too).
- **Expected second consumer**: the burst-node change `attach-burst-nodes-over-ssh` will set these options for its own profile and must decide, with its own measurement: who owns the startup file and which file its shells read (an sshd login shell and herdr panes rather than a platform terminal); that agents run inside the person's panes, so S2's separation by interactivity does not apply there; whether `NIX_PROFILES` leaks there at all; whether a user service manager runs; whether the login shell can simply be set, making a hand-over unnecessary; and that a persistent disk does not rerun setup, so the startup line is not re-added each start. A mode it needs beyond these is added there.
- **Boundary**: source versus delivered: the entry file and the activation text are evaluated from `main` and reach an environment at its next setup.

### D5: Posture rules as assertions, with their predicates as functions

- **Choice**: two `flake.lib` functions from plain data to a list of problems: `sandboxSecretProblems` takes each secret name with the file that defines it and returns one problem per secret defined outside the profile's own directory `modules/home/users/<profile>/`, ignoring sops-nix's own `sops.nix`; `sandboxUnitProblems` takes the names of enabled user services, timers and sockets and returns one problem per name other than `sops-nix`. `sandbox`'s `assertions` call them on the home's own values (`options.sops.secrets.definitionsWithLocations`; the enabled entries of `systemd.user.{services,timers,sockets}`), so every sandbox home's existing activation check judges it at no added evaluation (E5). The witness that they can fail is a structure check, in the form of `structure-fleet` and `machineCheckProblem`: it calls each function on synthetic data, a clean case giving no problems and mutants each naming the problems they must give (the secret `ssh-signing-key` defined in `modules/home/development/radicle.nix`; the service `radicle-node`; the socket `gpg-agent`), and fails if any result differs. The graphical rule stays a check, because a module cannot see its own import graph: `sandboxGraphicalProblems` takes a graph's named modules and returns one problem per member of `flake.lib.graphicalHomeAggregates` (`development-gui`, `linux-workstation`); the check calls it on `homeConfigurations."<profile>@x86_64-linux".graph` for each name in `attrNames flake.lib.sandboxSetupProfiles`, on x86_64-linux only, and its witness calls it on synthetic graphs the same way. No fixture is an evaluated home.
- **Limit**: reach by aggregate sees a graphical aggregate reached, not a graphical part added to an aggregate that is not marked graphical. C2 forbids such a part, and nothing mechanical holds C2 for graphical parts; review does.
- **Cost**: E5; nothing added for the two assertions, at most about 11 s for the graphical check, and no build.
- **Rationale**: the ladder's first rung holds a fact about one configuration's values as a module `assertions` entry; the graph is the one fact a module cannot read. Naming the problems in each mutant makes a witness fail when the function finds the wrong problem, and synthetic data keeps the witness free of home evaluations and of the contracts of real units.
- **Boundary**: first-party; nothing is built.

### D6: The oracle for each step

- **Choice**: each step passes `just drv-diff <base> <change> <allow> "x86_64-linux aarch64-darwin aarch64-linux"`, so the six `@aarch64-linux` standalone homes, which the default systems leave out, are compared beside the x86_64-linux and darwin homes and every toplevel, whose integrated homes the toplevels carry. The committed base allow-list applies to every run. A step's own `allow` is the change's `drv-delta.txt`, which declares only the checks and VM tests whose derivation takes a source file that step edits, among them `gitleaks` and `treefmt` on aarch64-linux, which the base allow-list leaves out, and for the third step also `homeConfigurations."antigravity@x86_64-linux"`; in no step does it name another home, a toplevel or `claude-sandbox`'s activation package, which must be identical, except that a step adding or re-classing a check names a host whose toplevel renders the fleet-alert rules (today magnetite), with its machine check, through the rendered size table only: the deployed `CheckOutgrewItsClass` rule renders `flake.lib.checkSizes` (`nixos/fleet-alert.nix` calls `flake.lib.fleetAlertRules` with its default `checkSizes`, `nixos/fleet-alert/rules.nix`), and a comparison of the host's toplevel derivations at both commits shows nothing else moved. `just nix home-package-names` diffed across the two commits shows the antigravity home's package delta for review. `package-order` sorts `home.packages`, and E1 shows top-level reordering inert for the x86_64-linux standalone homes, but moving files between aggregates is new and only the drvPath comparison proves it.
- **Boundary**: first-party.

### D7: `antigravity` itself becomes the interactive home

- **Choice**: `antigravity` takes D1's list and sets D4's options, so every conversation activates the interactive home: about 11.6 GB and an estimated 139-183 s of realise against 5.8 GB and 70-92 s (E4). `tools`, `languages` and crs58's other aggregates are not taken.
- **Rationale**: the person uses the terminal in these conversations and accepts that cost; one profile keeps one setup path and one closure for CI to build.
- **Alternative recorded, not taken**: a second registry record for the same account, `antigravity-interactive` with `meta.username = "antigravity"` (the seam `claude-sandbox` uses for `root`), whose list would be the agent list plus the interactive list, with its own check, size class, `structure-home-configurations` entry and `flake.lib.sandboxSetupProfiles` record, activated from the terminal with `SANDBOX_PROFILE`. It would keep the agent's setup at today's cost, which matters only when nobody opens a terminal. Home-manager specialisations would not help either way: `modules/misc/specialisation.nix` links each specialisation's activation package into the base generation, so the base closure carries both.

### D8: One fact for a terminal that draws no private-use glyphs

- **Choice**: `terminal` declares `vanixiets.terminal.drawsPrivateUseGlyphs` (bool, default true) in `modules/home/terminal/private-use-glyphs.nix`, and `antigravity`'s own default.nix sets it false (A666). It is a fact about the display surface, so it belongs to `terminal`, not `sandbox`; a home whose terminal draws the glyphs sets nothing. Five parts read it as `config.vanixiets.terminal.drawsPrivateUseGlyphs or true`, so a part reached without `terminal` reads true, and where it is false each switches as follows:
  - starship (`development/starship.nix`): home-manager's `programs.starship.presets` gets `[ "no-nerd-font" ]`, which home-manager merges from the package's `share/starship/presets` at build time, with no import from derivation. That preset still leaves U+E0A0 on `git_branch` and `jj_bookmark`, both enabled by default (and on `fossil_branch`, `hg_branch`, `pijul_channel` and `os`'s Void symbol, all disabled by default), so those two symbols are set to emoji like the preset's other symbols: `"🌱 "`, starship's own documentation example for `git_branch.symbol`, and `"🔖 "`, which upstream uses as its example `git_commit.tag_symbol`, there being no upstream bookmark example. Both are single code points of East Asian Width W, so they take two cells everywhere, and `printf '🌱 main 🔖 x\n'` drew both in the Antigravity terminal on 2026-12-06. `plain-text-symbols` was not taken: it turns emoji and standard symbols such as `❯` into ASCII, and its `"git "` and `"jj "`, which the first version of this change used, read as words among the emoji. None of the repository's own starship settings, which merge over the preset and win, carries a private-use glyph.
  - lsd (`terminal/lsd.nix`): `icons.theme = "unicode"`, lsd's shipped emoji theme, with empty name and extension maps and one emoji per file type.
  - The editor (`development/neovim/default.nix`): one spec file, `development/neovim/plain-glyphs.lua`, read by `builtins.readFile` into `programs.lazyvim.plugins.plain-glyphs` under the fact, so the condition is written once. Every plugin change in it goes through a plugin spec's `opts`, lazy.nvim's documented place for changing a plugin's configuration, and none rewrites a plugin's live option table after its setup; Vim's own `fillchars` is set in a spec's `init`:
    - mini.icons `style = "ascii"`, its shipped mode for terminals without icon fonts, which replaces every glyph mini.icons resolves, LazyVim's custom ones included, with the upper first letter of its name: file icons in the snacks picker and explorer, bufferline's and lualine's file-type icons, and which-key.
    - LazyVim's own `icons` table, walked by the helper below in LazyVim's `opts` before its setup: diagnostics become `E`, `W`, `H` and `I` in the status line, bufferline and the sign column, and the completion-kind, file-type and copilot icons become letters. `fillchars` gets Vim's own fold marks `-` and `+` in LazyVim's spec `init`, which lazy.nvim runs at startup after LazyVim has set its options while the spec was read.
    - snacks: the picker's `prompt` is `"> "`, its `icons` (files, kinds, git, diagnostics, lsp, ui, undo) are the walked defaults, so the explorer's open directories show `D`; the notifier's five icons are `E`, `W`, `I`, `D` and `T`; the dashboard's key icons, LazyVim's nine and the Projects key of the snacks picker extra, are empty, since each key's letter is drawn beside it.
    - lualine: the component separators are `|` and the section separators empty; the branch component is `{ "branch", icons_enabled = false }`, the component's own switch, because an empty icon would leave a leading space and naming a mark would be a glyph choice, and the filetype letter stays because the switch is not set globally; the `diff` component takes lualine's own `+ ~ -`; and the clock, which LazyVim draws from a function with its icon inside, is found in `lualine_z` by what it draws and replaced by a plain `os.date("%R")`, the rest of the section staying as LazyVim built it.
    - blink.cmp draws its shipped `kind` text column in place of `kind_icon`; gitsigns' delete and topdelete signs take gitsigns' own `▁` and `▔`; noice's command-line icons are `:`, `/`, `?`, `lua`, `help`, `=` and `>`; which-key's `icons.mappings` is false; bufferline shows no close icons and `<` and `>` truncation markers; grug-far's `icons.enabled` is false; and todo-comments shows no signs.
  - nnn (`terminal/nnn.nix`): `withNerdIcons` follows the fact, so where it is false the package is nixpkgs' stock nnn, which has no icons and is cached.
  - yazi (`shell/yazi.nix`): yazi ships no plain mode. `programs.yazi.theme` empties the five icon rule lists (`globs`, `dirs`, `files`, `exts`, `conds`) and sets the 12 other private-use strings of the shipped `theme-dark.toml` preset to empty or plain characters: `tabs.sep_inner`, `tabs.sep_outer`, `indicator.padding`, `status.sep_left` and `status.sep_right` to empty separators, `which.separator`, the three `notify` icons and the three `cmp` icons. catppuccin/nix's yazi module writes the whole `theme.toml` as a path, with no option for further keys, so it conflicts with `programs.yazi.theme`; it is turned off under the fact, and yazi in that home keeps its preset colours. That also drops the `Catppuccin-mocha.tmTheme` file, which only catppuccin's `theme.toml` referenced as `syntect_theme`, so code previews use yazi's own highlighting theme.
- **Where no shipped plain mode exists**: a part may set a few of its tool's own documented keys to plain strings when they can be listed from the tool's shipped defaults and a key missed, or added upstream later, falls back to its shipped glyph, a box, never an error. A per-file-type or per-kind map would track upstream and is not built. starship's two symbols, yazi's keys and the editor's named keys meet this test. A helper that holds no glyph map is permitted only through a plugin's documented configuration hook: `plain-glyphs.lua`'s `plain` copies a plugin's own default table, removes the private-use characters (U+E000 to U+F8FF, U+F0000 to U+10FFFF) from each string, and where nothing printable is left puts the upper first letter of the nearest string key, so upstream additions are covered without a table here; it runs only inside `opts`, for LazyVim's `icons` and snacks' picker `icons`.
- **Where an element is replaced**: the lualine clock and branch entries are replaced inside sections LazyVim builds, so a later LazyVim change to those entries does not appear in that home until the replacement is looked at again.
- **What still draws boxes in that home**: lazy.nvim's interface and update count (`ui.icons`), which-key's key names (`icons.keys`) and trouble's icons, whose tables can be changed only after their setup; render-markdown's heading, callout and checkbox icons and neotest's icons; snacks' hard-coded marks (the terminal icon, the current branch and undo marks), its toggle icons and its profiler's status-line item, shown only while profiling; LazyVim's dap icons, unused while DAP is off; and the box in the status line's middle section on the dashboard view, reported on 2026-12-06 and not identified (E6). tmux's catppuccin window and status icons and herdr's own interface are out of scope and unchanged. Any tool not wired to the fact still emits such glyphs.
- **Alternatives considered**: a font the app would pick up instead (one run, A666, left the boxes); starship's `plain-text-symbols`, which drops emoji; merging catppuccin's yazi file with ours at build time under `lib.mkForce`, which keeps its colours but post-processes a file its module owns.
- **Boundary**: first-party source; every reader adds no definition, or the same value, where the fact is true, so a home that does not set it produces the definitions it produced before (C7's first scenario).
- **Oracle**: a targeted comparison, not `just drv-diff`. A change to what homes are composed of takes the full derivation diff; a leaf setting behind a default that keeps today's value takes a targeted comparison, provided the sample exercises every edited reader on every platform it is read on. Compared with `nix-stock eval --raw` at the parent and the change commit: the toplevels of `stibnite` (aarch64-darwin, with its integrated homes) and `magnetite` (x86_64-linux), and the activation packages of `crs58`, `christophersmith`, `janettesmith`, `raquel`, `tara` and `claude-sandbox` on x86_64-linux and `raquel` on aarch64-darwin, all equal; `antigravity@x86_64-linux` differs, with each reader's value before and after. The other hosts and the aarch64-linux homes were not compared.

## Parts that fail or mean nothing in a sandbox

| Part | Aggregate | Why | Handled by |
|---|---|---|---|
| radicle node and `ssh-signing-key` | development | sops secret, systemd user unit; fails evaluation with no sops file | `development-radicle` (D2) |
| personal git, gh, jujutsu variants, `vcs-signing` | development | person's credential file and signing; conflicts with the agent variants | `development-vcs-personal` (D2) |
| ghostty (and its unit drop-in), wezterm, dino, fonts | development | GUI, needs a display | `development-gui` (D2) |
| Zed settings and `zedSettingsActivation` | development | GUI editor's settings | `development-gui` (D2) |
| `jj-pr-sync` timer and service | development | systemd user timer | the fact (D3) |
| `gpg-agent` service and socket | tools | systemd user units | the fact (D3); `tools` is not taken |
| `home-manager-auto-expire` service and timer | tools | systemd user timer | the fact (D3); `tools` is not taken |
| `rclone-config` unit | tools | home-manager starts a unit to write the config | the fact (D3); `tools` is not taken |
| `ssh-agent` | core | systemd user unit | the fact (D3), replacing `sandbox`'s force |
| `incus` client | development | needs an incus daemon; 353 MB; not a failure | none; part of the measured cost |
| zsh configuration | development | his login shell elsewhere; unused by the bash or fish terminal here | none; a few files |
| launchd agents, Homebrew paths, macOS defaults | various | macOS only | already guarded by `isDarwin` in each part |
| `en_US.UTF-8` locale variables | core | the image has only C.UTF-8 | `sandbox`'s existing override, shared by the sandbox homes |
| atuin key | shell | needs `atuin-key` | already: deployed only when declared |
| `ai` | — | sops secrets, macOS paths; the platform owns the agent | not listed: its secret posture |

## Risks / Trade-offs

- Every conversation pays the interactive closure, whether or not the terminal is opened (D7).
- The split changes what `development` means; a list naming it directly elsewhere must be checked. `omnigent-worker` selects named modules, not `development` (home README).
- The entry file substitutes `NIX_PROFILES` and `XDG_DATA_DIRS` text, so a platform change to those variables can make the substitution a no-op; it never fails the shell.
- `~/.bashrc` may be rewritten by the platform's agent later in a conversation; the line is re-added at the next activation, which is every conversation (A616).
- Fish inherits only what bash exports when it starts, so the exports and PATH additions the platform's agent appends to `~/.bashrc` reach it, but an alias, function or shell option set there stays in bash.
- A line appended to `~/.bashrc` that assigns `PROMPT_COMMAND` outright, rather than adding to it, drops the one-shot, and the terminal opens at a configured bash prompt instead of fish; it is visible, and harmless otherwise.
- Whether atuin prints anything at a prompt with no key is settled by the acceptance run on the shipped version; it does not block. Its sync gate (`should_sync` returns false unless logged in, upstream `atuinsh/atuin` main at `532e3d46`) was read from source, not from the 18.26.0 release.
- The platform starts each terminal tab with `tmux` by name, which after setup most likely resolves to the interactive home's tmux (A667), so a tmux update in the repository's packages can stop a person's tabs from opening while agent commands keep working. When nixpkgs moves tmux, open one terminal tab in a fresh conversation; if it fails, the fix is a commit keeping the profile's tmux off the platform's PATH for this profile, not a tmux pin for every home.

## Migration Plan

Four commits, each its own pull request:

1. The shared lists (D1).
2. The `development-*` split and the fact option of D3 read by the service-bearing parts (D2, D3).
3. The sandbox shell options and modes, the assertions with their functions and structure-check witnesses, the graphical check, and the `antigravity` profile taking the interactive list plus `herdr` and setting its options (D4, D5, D7).
4. The fact `vanixiets.terminal.drawsPrivateUseGlyphs`, its five readers and `antigravity`'s false setting (D8), judged by D8's targeted comparison rather than `just drv-diff`.
5. The editor's plain marks through `plain-glyphs.lua` and the prompt's emoji branch and bookmark symbols (D8, E6), judged by the same targeted comparison.
6. The hand-over at the first prompt (D4), judged by the same targeted comparison and by a pseudo-terminal run of the terminal's start.

Each of the first three passes `just drv-diff` as D6 states, with no home or toplevel in its allow-list except `antigravity@x86_64-linux` in the third, and in the third a host whose toplevel renders the fleet-alert rules, through the rendered size table only (D6). Each of those steps' commit body carries its `just drv-diff` result, and the first step's body states that the darwin and aarch64-linux homes, which E1 did not evaluate, were compared by `just drv-diff` and not by hand. Rollback is a revert of the last step; nothing persists in an environment beyond one conversation.
