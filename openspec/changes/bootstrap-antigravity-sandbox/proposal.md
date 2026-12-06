---
linear_story_id: CAM-156
linear_story_identifier: CAM-156
linear_story_title: "Bootstrap Antigravity remote environments from vanixiets"
linear_story_url: https://linear.app/cameronraysmith/issue/CAM-156/bootstrap-antigravity-remote-environments-from-vanixiets
linear_story_state: In Progress
linear_team: CAM
linear_project: pi-agent-environment
last_synced_state: In Progress
last_synced_at: "2026-12-06T19:23:00Z"
review_round: 0
max_review_rounds: 3
attempt_log:
  - { at: "2026-12-06T19:22:50Z", transition: "Backlog->Todo", outcome: "posted", note: "Bound after the implementation had landed, at the operator's request. Issue CAM-156 created in Todo in project d7d743a19249 (Agent environment), team CAM, assigned to the workspace owner, no labels; description seeded from proposal.md and naming the landed pull requests; binding comment posted; related to CAM-157, the story of compose-interactive-sandbox-home" }
  - { at: "2026-12-06T19:23:00Z", transition: "Todo->In Progress", outcome: "posted", note: "Catch-up in one transition: tasks.md has checked tasks and the code has landed, no verify.md, not archived; reconciliation comment posted; state, project and assignee confirmed by read-only view" }
---

## Why

Claude Code cloud sessions start with the operator's agent environment because a setup step activates the `claude-sandbox` home profile from the fleet's cache.
An Antigravity remote environment starts with no Nix and no profile, so its agent lacks the user context, the skill corpus and the tools the skills call.
Antigravity runs a repository's `.agents/environment.json` install command at the start of every conversation, which is the hook this needs, and Cursor Cloud Agents read the same `install` key from `.cursor/environment.json`, so one install command serves both.

## What Changes

**One setup step for several sandbox platforms**
- From: the setup logic is the `claude-sandbox-setup` app, written for one profile activated as root.
- To: the app's sidecar is parameterised by profile (activation package, activating user, home, log directory) and builds two apps: `claude-sandbox-setup`, unchanged in name, arguments, marker and log directory, and `sandbox-setup`, which sets up the profile `SANDBOX_PROFILE` names, else `antigravity` in an Antigravity environment, else the one named as the invoking user, and does nothing, with one line on stderr listing the known profiles, when none is named.
- Reason: Antigravity needs the same walk, substitute-only realise and activation; a second copy would drift.
- Impact: non-breaking; stored Claude setup boxes keep naming `claude-sandbox-setup`, and the sidecar's path changes.

**An Antigravity profile and install step**
- A home profile `antigravity` for the user `antigravity`, with claude-sandbox's aggregates less the Claude hooks and no secrets, built by CI and published to the fleet's cache.
- `.agents/environment.json` runs `bash scripts/sandbox-bootstrap.sh || true`, which the Makefile's `sandbox-bootstrap` target wraps; the script installs Nix with the repository's pin when absent, puts the default Nix profile on an Antigravity `PATH=` line so `nix` is reachable even if setup fails, and runs `sandbox-setup` from `main`, logging all of it to `install.log`; `sandbox-setup` names the `antigravity` profile and puts the Nix profiles on the platform's PATH in `/etc/environment` behind the platform's own `/opt/antigravity/bin`; the install command always exits 0.
- The profile keeps a writable `~/.gitconfig` holding its git author, so the platform's `gh` launcher can write git's credential helper without replacing the author.
- `.gitignore` tracks `.agents/environment.json` and still ignores the rest of `.agents/`.

## Capabilities

### New Capabilities

- `antigravity-sandbox-interface` (interface): the contract between this repository and an Antigravity remote environment's install step: the file the platform reads, the commands the install script and `sandbox-setup` run, the store path it names and where it fetches it from.
  Trust boundary: it guarantees only that the install step installs the pinned Nix when none is present, edits only the last `PATH=` line of `/etc/environment`, and runs `sandbox-setup` from `main` against the two binary caches under their keys; it does not guarantee that the platform runs the install step, that the network allows the hosts, that the caches hold the closure, or that the agent reads what the profile delivers.

### Modified Capabilities

- `claude-sandbox-interface` (interface): R3's scenario and R4 name the setup app's files, which move to `modules/apps/sandbox-setup.{nix,sh}`; the bootstrap and the app's behaviour are unchanged.
- `world-assumptions` (world): the measured and unverified facts about an Antigravity remote environment that the new interface relies on.

## Impact

- `modules/apps/sandbox-setup.{nix,sh}` replace `modules/apps/claude-sandbox-setup.{nix,sh}`; `flake.lib.sandboxSetupProfiles` names each profile's user, home and log directory.
- `modules/home/users/antigravity/` adds the profile; `checks.x86_64-linux.home-manager-antigravity` and `package-sandbox-setup` are new checks with size classes.
- `modules/checks/claude-sandbox-setup-script.nix` holds both apps, the install script's `nix run` command and `/etc/environment` step, `.agents/environment.json`, the Makefile wrapper and the profiles' directories, and shellchecks the script.
- `scripts/sandbox-bootstrap.sh`, `Makefile` (`sandbox-bootstrap`), `.agents/environment.json` and `.gitignore`.
- The `claude-sandbox@x86_64-linux` activation package is unchanged.
