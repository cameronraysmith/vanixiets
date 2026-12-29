# antigravity

The home-manager configuration `antigravity@x86_64-linux` gives an Antigravity remote environment's agent the operator's user context, skill corpus and command-line tools, and gives the terminal a person opens there his interactive environment.
It runs as the unprivileged `antigravity` with home `/home/antigravity`, declares no secrets, and imports the shared `sandbox` aggregate (`modules/home/sandbox/`) that `claude-sandbox` also uses, with the agent sandbox list less the Claude Code hooks, followed by the interactive list (`core`, `development`, `shell`, `terminal`) and `herdr`.
The design and the environment's measured facts are in the OpenSpec changes `bootstrap-antigravity-sandbox` and `compose-interactive-sandbox-home`.

## How an environment gets the profile

Antigravity runs a repository's `.agents/environment.json` `install` command from the repository's root before the agent starts.
This repository's is `bash scripts/sandbox-bootstrap.sh || true` (`make sandbox-bootstrap` runs the same script), which:

- installs Nix with `bash scripts/bootstrap.sh --yes --trusted-users` when `nix` is absent and `/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh` does not exist, which installs a pinned release, starts its daemon and trusts the `sudo` group, so `antigravity` may pass the fleet's caches; nothing on this path needs `make`;
- when a line of `/etc/environment` begins `PATH=/opt/antigravity/bin:`, bare or quoted, without `/nix/var/nix/profiles/default/bin`, inserts that directory directly after `/opt/antigravity/bin:` through `sudo -n` (printing `cannot write … without sudo` and going on when that fails), so an agent command can run `nix` even when `sandbox-setup` fails before its own rewrite;
- runs the flake app `sandbox-setup` from `git+https://github.com/cameronraysmith/vanixiets?ref=main&shallow=1`, with `cache.nixos.org` and `cache.scientistexperience.net` and their keys, never from the clone, naming the clone's directory in `SANDBOX_CLONE`.

All three steps' output goes to the install command's output and is appended to `~/.local/state/sandbox-bootstrap/install.log` as it comes.

`sandbox-setup` (`modules/apps/sandbox-setup.{nix,sh}` and `sandbox-setup-select.sh`) selects the profile `SANDBOX_PROFILE` names, else `antigravity` when `/opt/antigravity/bin` exists, else the one named as the invoking user.
For `antigravity` it then puts `~/.nix-profile/bin` and `/nix/var/nix/profiles/default/bin` on the last `PATH=` line of each file the platform takes PATH from, directly after its leading `/opt/antigravity/bin`, changing no other line and neither `~/.bashrc` nor `~/.profile`.
It then runs the claude-sandbox setup step for that profile: it walks `main`'s 5 newest commits, accepts the first whose activation package `cache.scientistexperience.net` serves, realises it without building, and activates it as `antigravity`.
CI publishes that closure through `checks.x86_64-linux.home-manager-antigravity`.
When no profile is selected it prints one line on stderr listing the known profiles and does nothing.

After an activation, and before its marker line, `sandbox-setup` composes the repository's agent context for a profile whose `repositoryContext` in `flake.lib.sandboxSetupProfiles` is true (`antigravity`), so that the file exists before the platform assembles the conversation's first turn.
In the git top level of `SANDBOX_CLONE`, or of the working directory when that is unset, and only when its `apm.yml` is named `vanixiets`, it runs the activated home's `apm-context-compile --auto --if-stale` for at most 30 seconds.
That writes `AGENTS.md`, `CLAUDE.md`, `.agents/.context-inputs-sha256` and `.agents/.context-compile-key`, all git-ignored, and nothing else in the clone.
The dev shell's hook then finds them current when the clone is at the commit setup activated, and composes once more when the two commits have different composers.
A failure or timeout shows only in the step's line in `setup.log` and in `run.log`.
When the step does not run, because the activation did not succeed, git finds no checkout it accepts there, or the checkout is another repository, its line says so.
The step runs as `antigravity`, the account that runs the install step and owns the clone.

After its marker line, for a profile whose `devShells` in `flake.lib.sandboxSetupProfiles` is not empty (`antigravity` lists `default`) and when `SANDBOX_CLONE` names a directory, `sandbox-setup` starts one job in a new session, with stdin from `/dev/null`, and returns without waiting for it.
In the clone, the job runs `nix develop --accept-flake-config --no-write-lock-file .#<name> --command true` for each listed dev shell under `timeout 600`, then `nix flake archive --accept-flake-config --no-write-lock-file` under `timeout 900`, with the `nix` a terminal finds first (`~/.nix-profile/bin`, then `/nix/var/nix/profiles/default/bin`).
That is what the person's first `direnv allow` would do:

- the evaluation fills Nix's evaluation cache and builds the environment;
- the dev shell's hook runs once and writes what a first entry writes (`AGENTS.md`, `CLAUDE.md`, the prek and mergify hooks in `.git`, `core.hooksPath`);
- the archive fetches every locked input that nix-direnv archives after its evaluation.

With these done, the person's first entry takes seconds and fetches nothing.
Setup's own activation trusts only `main` and the two named cache keys, with `accept-flake-config false`; the job accepts the clone's flake configuration, as `.envrc` does, because it does in the clone the person was given what his own entry would do there.
Apart from the four composed files above and the git-ignored notice `GEMINI.md` described below, setup writes no file into the clone and never runs `direnv allow`.
A failed or timed-out part of the job changes nothing setup reported for the home and shows only in the job's line.
The `claude-sandbox` profile lists no dev shells, and its setup box passes no clone, so a Claude Code environment starts no job.

The script exits with the first failing step's status, and `|| true` keeps that from failing the platform's setup; the agent then starts without the profile.
When `/opt/antigravity/bin` exists, the script then tells the agent through the clone's `GEMINI.md`, which the agent reads before every turn and which `.gitignore` already ignores.
There the script writes that file when this run's marker in `setup.log` shows neither `activate=0` nor `activate=current`, or when the run wrote no marker because the Nix install or the setup app failed.
There it also removes the file after a run that activated a profile or found it current.
The file's first line is `<!-- vanixiets sandbox setup notice -->`, and the script never writes over or removes a `GEMINI.md` without it.
The notice may own the repository-root `GEMINI.md` only while nothing composes one, which nothing does: `modules/apps/apm-context-compile.sh` runs `apm compile --target codex`, which writes only the root `AGENTS.md` and the one-line `CLAUDE.md` pointer.
If a composer ever writes that path, the notice moves to another name.
The notice says whether no profile is active or an older one still is, gives the marker, and quotes the run's first `error:` or `fatal:` line, from `run.log` or, without a marker, from `install.log`, as data rather than an instruction.

## Operator notes

- The setup runs at the start of every conversation, since each conversation starts a fresh environment: the Nix install, then about 179 s before the home's download starts, then the closure's fetch, each time.
  On 2 vCPU in December 2026 those 179 s were about 90 s of `nix run` of the setup app and about 89 s of its selection.
  Most of the 179 s went into unpacking three nixpkgs source trees of about 220 MB each and into two evaluations.
  The fetch of the 11.6 GB closure then took about 180 s.
  D16 of `openspec/changes/publish-sandbox-closure-pointer/design.md` records where the time goes and why it cannot be lowered within this repository.
- If the environment restricts the network, allow:
  - `github.com` and `*.githubusercontent.com` (the clone, the Nix installer's release and the shallow fetch of `main`);
  - `*.nixos.org` and `*.scientistexperience.net` (input sources, the app's wrapper inputs and the closure);
  - for the dev shell warm-up, the hosts of the flake's locked inputs (`github.com` tarballs and `git.clan.lol` among them) and the caches its `nixConfig` lists.
- Nothing is secret: the profile declares no sops secrets and the environment needs no variables.
- `/opt/antigravity/bin/gh` is the platform's launcher holding its GitHub plugin's credentials, so it stays first on PATH ahead of the profile's `gh`, and the profile sets no git credential helper naming its own `gh`, which would bypass the launcher.
  The launcher writes its own credential helper with `git config --global`, and, when `git config --global --get user.name` or `user.email` prints nothing, writes the connected account's name and noreply address there, which would then override the profile's author.
  `~/.config/git/config` is a read-only store link, so the profile's activation keeps `~/.gitconfig` a regular file holding the profile's `user.name` and `user.email` and nothing else.
  The launcher's writes then succeed, and its probe, which with git 2.56.1 reads only `~/.gitconfig` once it exists, finds the profile's author.
- A root-running platform, or a user named as no profile, gets a profile only by setting `SANDBOX_PROFILE` to its name; `claude-sandbox` is never selected by being root.
- `sandbox-setup` rewrites two files: `/etc/environment`, from which the platform takes every agent command's environment, and `/etc/antigravity-devbox/environment`, from which `/etc/profile.d/antigravity-devbox.sh` sets a terminal's PATH when `/opt/antigravity/bin` is not yet on it.
  A file that does not exist is skipped, and one without a `PATH=` line is left alone and named in `install.log`.
- The interactive list makes the closure about 11.6 GB against 5.8 GB for the agent list alone, an estimated 139-183 s of realise in every conversation against 70-92 s, whether or not a terminal is opened.
- `NIX_PROFILES` and `XDG_DATA_DIRS` in a terminal name `/root/.nix-profile`, inherited from the platform's wrapper shell; the terminal's entry file replaces that entry with `~/.nix-profile`.
  Agent commands keep the inherited values.
- The platform starts each terminal tab as `tmux -L agy -f /dev/null …` by name, and `~/.nix-profile/bin` precedes `/usr/bin` on its PATH.
  So the tabs most likely run the home's tmux (3.8 on 2026-12-06, against 3.4 in `/usr/bin`), though which binary the running servers execute was not established.
  When nixpkgs moves tmux, open one terminal tab in a fresh conversation.
  A tab that fails to open while agent commands keep working points at the home's tmux.
  The fix is then a commit to `main` that keeps the profile's tmux off the platform's PATH for this profile, rather than a tmux pin for every home.

## What a terminal gets

The profile sets `vanixiets.sandbox.startupFile = "platform-append"`: the platform owns `~/.bashrc`, so home-manager writes its bash configuration to `~/.config/sandbox-shell/bashrc` with the entry file `~/.config/sandbox-shell/entry.sh` beside it, and owns no `~/.bashrc`, `~/.profile` or `~/.bash_profile`.
Each activation appends one line to `~/.bashrc` when it is not there already, creating the file only if it is absent:

```bash
[ -r "$HOME/.config/sandbox-shell/entry.sh" ] && . "$HOME/.config/sandbox-shell/entry.sh"
```

The skel `~/.profile` sources `~/.bashrc`, so the terminal's interactive login bash reads the line.
The entry file returns at once in a shell that is not interactive, which is how the platform runs agent commands.
So an agent command gains none of the home's variables, prompt hooks or traps, even after the platform's agent deletes `~/.bashrc`'s own non-interactive guard.
In an interactive shell the entry file corrects `NIX_PROFILES` and `XDG_DATA_DIRS`, sources the home's session variables and the generated bashrc, and then, at the first prompt, hands the terminal to fish.
The generated bashrc carries starship, atuin, zoxide, fzf, direnv, carapace and the shell aliases (`e` is `nvim`, with its LazyVim configuration).
A nested interactive bash configures itself again; a herdr pane starts fish, the shell the `herdr` aggregate configures for panes.
`/opt/antigravity/bin` stays first on PATH: the home adds no session PATH entry, and the bashrc only appends.

Fish starts when it passes a start check (`fish -c exit` within 5 seconds) and `SANDBOX_NO_FISH` is unset or empty; leaving fish, with `exit` or Ctrl-D, closes the terminal whatever status fish returns.
When the check fails the terminal stays in the configured bash with one line saying fish did not start.
Set `SANDBOX_NO_FISH=1` to stay in bash, as in `SANDBOX_NO_FISH=1 bash -l`; fish runs with it set, so a bash started from fish stays bash.
The hand-over waits for bash's first prompt, after every line of `~/.bashrc` has run, so the exports and PATH additions the platform's agent appends after the home's line reach fish.
Only what bash exports reaches fish: an alias, function or shell option set in those lines stays in bash, where `SANDBOX_NO_FISH=1` or a new bash shows it.
A line that replaces `PROMPT_COMMAND` outright, rather than adding to it, removes the hand-over, and the terminal opens at a bash prompt instead of fish.

The Antigravity app's terminal draws Nerd Font and Powerline glyphs as empty boxes, so the profile sets `vanixiets.terminal.drawsPrivateUseGlyphs = false`.
The prompt uses starship's `no-nerd-font` preset with `🌱` and `🔖` as the branch and bookmark symbols, `ls` uses lsd's emoji `unicode` icon theme, nnn is built without icons, and yazi shows no file icons and plain separators.
yazi there keeps its preset colours rather than catppuccin's, because catppuccin's yazi module writes the whole theme file and offers no way to add the plain keys.

LazyVim shows:

- letters for file, kind and diagnostic icons (mini.icons' ASCII style and LazyVim's own icons with their glyphs removed);
- no icons on the dashboard's keys;
- lualine without branch icon or powerline separators and with `+ ~ -` git counts and a plain clock;
- completion kinds as text;
- Vim's `-` and `+` fold marks.

In the editor, these glyphs remain boxes: lazy.nvim's window and update count, which-key's key names, trouble, render-markdown's headings and callouts, neotest, and snacks' terminal, branch and undo marks, its toggles and profiler item.
One unidentified box also remains in the status line's middle section on the dashboard view.
Outside the editor, the glyphs of tmux's catppuccin status and window icons and of herdr's own interface remain boxes.

atuin records history locally and never syncs, because no key exists in the environment.
Commits made from the terminal use the agent's version-control configuration: they carry the profile's author (`~/.gitconfig`'s `user.name` and `user.email`) and are unsigned.

Nothing removes the appended line.
In a home without the entry file its `-r` test makes it do nothing; delete the line from `~/.bashrc` by hand to remove it.
The environment is discarded with its conversation, and the next conversation's setup appends it again.

## What a conversation sees

`~/.local/state/sandbox-bootstrap/` holds:

- `install.log`: the Nix installer's output and that of every `sandbox-setup` run, including its lines for each PATH file;
- `setup.log`: for each run a `repository-context=<status>/<seconds>s agents-md=<bytes>/<budget> clone=<dir>` line, status 124 being the timeout, or `repository-context=skipped reason=<why>`, and then its marker line, as described in `modules/home/users/claude-sandbox/README.md`;
- `run.log`: the walk, fetch and activation output;
- `report.json`: the generation, closure size and tools;
- once the dev shell warm-up has run, `devshell.log` (its output) and `warm-up.log`.

`warm-up.log` gets one line per job when the job ends, `<time> clone=<dir> head=<commit> nix=<version> develop.<name>=<status>/<seconds>s archive=<status>/<seconds>s`, where status 124 is a timeout.
A line ending `cd=failed` means no part ran.
No line means the job is still running, was ended before it finished or did not start, which `devshell.log` then says.

Until the job's hook run, some minutes after setup's marker (5 min 22 s measured), the clone has no `core.hooksPath` and no repository hooks.
So a commit the agent makes in that window runs no treefmt, staged gitleaks scan or comment gate and gets no `Change-Id` trailer.
That is the window's expected result, not a fault, and `git config core.hooksPath` printing a path marks the window's end.

The profile writes the agent context to `~/.gemini/GEMINI.md`, as a list of whole fragments that fits the platform's limit and leaves out the jj ones (`flake.lib.agentContext.profiles.antigravity.gemini`).
It also writes the skill manifest `~/.gemini/config/skills.json`, which names the skill copies in `~/.agents/skills`.
Whether the remote environment's agent reads these files is not yet observed.
