---
linear_story_id: CAM-157
linear_story_identifier: CAM-157
linear_story_title: "Give Antigravity terminals the person's own shell, editor and tools"
linear_story_url: https://linear.app/cameronraysmith/issue/CAM-157/give-antigravity-terminals-the-persons-own-shell-editor-and-tools
linear_story_state: In Progress
linear_team: CAM
linear_project: pi-agent-environment
last_synced_state: In Progress
last_synced_at: "2026-12-06T19:23:01Z"
review_round: 0
max_review_rounds: 3
attempt_log:
  - { at: "2026-12-06T19:22:51Z", transition: "Backlog->Todo", outcome: "posted", note: "Bound after the implementation had landed, at the operator's request. Issue CAM-157 created in Todo in project d7d743a19249 (Agent environment), team CAM, assigned to the workspace owner, no labels; description seeded from proposal.md and naming the landed pull requests; binding comment posted; related to CAM-156, the story of bootstrap-antigravity-sandbox, which this change builds on" }
  - { at: "2026-12-06T19:23:01Z", transition: "Todo->In Progress", outcome: "posted", note: "Catch-up in one transition: tasks.md has checked tasks and the code has landed, no verify.md, not archived; reconciliation comment posted; state, project and assignee confirmed by read-only view" }
---

## Why

A person opening a terminal in an Antigravity remote environment finds the `antigravity` profile's tools but none of his own environment: no prompt, history, `zoxide`, LazyVim or `e` alias.
The profile was copied from the agent-only `claude-sandbox`, and the `sandbox` aggregate forces bash off because the platform owns `~/.bashrc`.
His `crs58` home cannot be listed there: `development` declares radicle's sops secret, its personal git variant conflicts with the agent variant, and parts of it need user services or a display.
The profiles also restate their aggregate lists by hand, and nothing names the aggregates that give a person his shell, terminal, editor and tools.

## What Changes

**Named aggregate lists**
- From: `flake.lib.defaultAggregates` is the only shared list; `crs58`, `claude-sandbox` and `antigravity` write theirs out.
- To: `flake.lib.interactiveAggregates` (`core development shell terminal`) names the aggregates of a person's interactive environment, `defaultAggregates` is that list plus the rest, and `flake.lib.agentSandboxAggregates` names the list the two sandbox profiles share; `crs58` takes `defaultAggregates ++ [ ai herdr ]`, and the sandbox profiles take the shared values. `modules/README.md` §Where an addition goes gains a row for a set of aggregates several users take.
- Reason: a person's home and an interactive sandbox home take the same value, and neither restates it.
- Impact: non-breaking; no person's home gains an aggregate, and the evaluated activation drvPaths of crs58, christophersmith, janettesmith, raquel, tara, claude-sandbox and antigravity on x86_64-linux were unchanged under the new lists (design, E1).

**`development` split into parts some homes cannot take**
- From: `development` carries radicle (a sops secret and a systemd user unit), ghostty, wezterm, dino and their fonts, Zed's settings, and the personal git, gh and jujutsu variants; it and `tools` carry user units.
- To: `development-radicle`, `development-gui` and `development-vcs-personal`, with their files staying under `modules/home/development/`, listed in `defaultAggregates` and not in a sandbox; the editor stays in `development`. `sandbox` declares a fact, "this home has no per-user service manager", at `lib.mkDefault false`, which service-bearing parts read with the repository's `or true` idiom.
- Reason: the home README's contract, "One aggregate, one capability, one secret posture".
- Impact: every person's home derivation is unchanged; commits made from the person's terminal in an Antigravity environment carry the sandbox profile's author and are unsigned, because a sandbox keeps the agent version-control variants.

**Platform facts belong to the profile**
- From: `sandbox` forces `programs.bash.enable` off for every sandbox.
- To: `sandbox` declares options for who owns the shell startup file (`"none"`, today's behaviour, or `"platform-append"`), whether to rewrite the leaked root profile in `NIX_PROFILES`, and the hand-over shell, and implements the mode each profile's own home sets. Under `"platform-append"` home-manager generates bash into a directory of its own, activation appends one line to the real `~/.bashrc`, and a generated entry file configures interactive shells only, then hands over to fish after probing that it starts, with `SANDBOX_NO_FISH` as the escape.
- Reason: the startup file's owner, the leaked variables and the hand-over are facts about one platform, and `claude-sandbox` and other platforms take `sandbox` too.
- Impact: with the defaults, `claude-sandbox`'s activation package is unchanged.

**`antigravity` becomes the interactive home**
- From: an agent-only profile of 5.8 GB, realised in 70-92 s per conversation.
- To: the agent list plus `interactiveAggregates` plus `herdr`, with `"platform-append"`, the `NIX_PROFILES` rewrite and fish hand-over set in its own home: about 11.6 GB, an estimated 139-183 s of realise; `tools`, `languages` and crs58's other aggregates are not taken.
- Reason: the person uses the terminal in these conversations and accepts the cost; a second, interactive-only record for the same account was considered and not taken.

**Sandbox posture is judged**
- `sandbox`'s assertions fail a home that defines a sops secret outside its own user file or enables a user unit, through `flake.lib` functions over plain data witnessed on synthetic mutants by a structure check; a check over the setup profiles' homes fails one that reaches an aggregate marked graphical.

## Capabilities

### New Capabilities

- `sandbox-interactive-shell` (behavioral): what a person's terminal in an interactive sandbox home gives him, and what an agent command keeps where the platform launches agent commands non-interactively.
- `home-aggregate-composition-interface` (interface): the named aggregate lists, the service-manager fact, the platform-fact options of `sandbox` and their modes, and the posture rules.
  Trust boundary: it guarantees what an evaluated home composes and what its generated files say; it does not guarantee that the platform starts the person's terminal as an interactive login bash or agent commands as non-interactive ones, leaves `~/.bashrc` writable, or that the binary caches hold the closure.

### Modified Capabilities

- `world-assumptions` (world): the facts about an Antigravity terminal, its shell files and how agent commands are launched that the interactive shell relies on.

## Impact

- `modules/home/users/lib.nix` (`defaultAggregates`, the new lists), `modules/home/users/{crs58,claude-sandbox,antigravity}/{meta,default}.nix`.
- `modules/home/development/`: radicle, the GUI parts and the personal version-control variants become `development-*` aggregates in place; service-bearing parts in `development`, `core` and `tools` read the fact.
- `modules/home/sandbox/default.nix`: the fact, the platform-fact options and the `"platform-append"` mode with its entry file, activation step and assertions.
- `modules/lib/`: the three posture functions; `modules/checks/`: their structure-check witness and the graphical check, with size classes; `home-manager-antigravity`'s class changes to medium, unmeasured.
- `modules/README.md`, `modules/home/README.md` (the naming rule and the Contract), `modules/home/users/antigravity/README.md`.
- Depends on `bootstrap-antigravity-sandbox`, whose assumptions A611 to A624 this change relies on; `attach-burst-nodes-over-ssh` is the expected second consumer of the platform-fact options.
