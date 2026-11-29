---
linear_story_id: CAM-148
linear_story_identifier: CAM-148
linear_story_title: "Keep justfile recipes to entry points over checked packages"
linear_story_url: https://linear.app/cameronraysmith/issue/CAM-148/keep-justfile-recipes-to-entry-points-over-checked-packages
linear_story_state: Done
linear_team: CAM
last_synced_state: Done
last_synced_at: "2026-11-29T05:41:06Z"
review_round: 0
max_review_rounds: 3
attempt_log:
  - { at: "2026-11-28T21:30:00Z", transition: "Backlog->Todo", outcome: "posted", note: "Created CAM-148 in Todo (team CAM, no project) on proposal.md; a new story was asked for; description seeded from proposal.md's Why and What Changes" }
  - { at: "2026-11-28T21:41:44Z", transition: "Todo (description sync)", outcome: "posted", note: "Description re-seeded from the revised proposal; comment posted that the proposal's questions are resolved (design D14) and plan.md is written; state stays Todo" }
  - { at: "2026-11-29T05:35:53Z", transition: "Todo->In Review", outcome: "posted", note: "Catch-up on verify.md: Linear was at Todo (the In Progress crossing was never written); one transition to In Review with a reconciliation comment" }
  - { at: "2026-11-29T05:41:06Z", transition: "archive->mirror", outcome: "posted", note: "No linear_project bound; the two capability documents openspec/linear.yaml lists under den-ready-fleet (OpenSpec: repository-shape, OpenSpec: repository-shape-interface) updated in place from the synced main specs" }
  - { at: "2026-11-29T05:41:06Z", transition: "In Review->Done", outcome: "posted", note: "Archived as 2026-11-29-reduce-justfile-to-entry-points; closing comment posted" }
---

## Why

The `justfile` holds 182 recipes in one 2,144-line file, and 36 of them are shebang scripts (842 lines) that no shellcheck reads, that declare none of the commands they run, and that no test exercises; several call tools the dev shell does not provide. Sixteen recipes are already broken against files, workflows or secrets that are gone, and 61 have neither a reference nor a use in 60 days. Every recipe edit lands in the same file of a working copy that several agents share. Recipes are what people and agents type, so their failures surface at the moment someone needs them.

## What Changes

Decisions tagged `D<n>` are developed in `design.md`; the measured state is in `logs/justfile-inventory-20261128-161612.md`.

**What a recipe may be**
- From: a recipe may hold any shell script, inline, with no declared commands.
- To: a recipe is an entry point of at most three lines that runs one flake app or package, or one dev-shell command, with no shell control; anything that decides moves to `pkgs/by-name/<name>/` as `writeShellApplication` (every command in `runtimeInputs`, shellcheck at build) or `writers.writePython3Bin`, with a check where its behaviour can go wrong (D1, D2). Code that acts outside the working tree or judges the change under review runs from `origin/main`, as `publish` does (D3).
- Reason: logic in a package is linted, its dependencies are declared, and it can be tested; logic in a recipe is none of these.
- Impact: breaking for recipe internals only; the names people and agents type keep working through the module rename below.

**A check that holds the rule**
- From: nothing reads the justfile.
- To: `checks.x86_64-linux.justfile-entry-points` reads `just --dump --dump-format json` and fails on a shebang or `[script]` recipe, a body over three lines, or shell control, unless the recipe is in an exception list whose entries must still violate and pin their body; a sibling check fails when live docs, skills, agent context, CI, renovate configuration or Nix code name a recipe that does not exist, or when a flake app or package calls `just` (D4, D7).
- Reason: no other check, build or evaluation observes recipe bodies or recipe names.
- Impact: non-breaking; small, x86_64-linux only.

**Dead recipes deleted first**
- From: 182 recipes, including 16 broken, 3 for retired cachix, and duplicates of flake apps or of other recipes.
- To: 62 recipes deleted, with the references that name them: 42 broken, retired, duplicate or stale ones, 7 more without use, and the 13 `container-*` recipes, whose workflow does not need them (D5, D14).
- Reason: migrating, renaming or documenting a recipe nobody runs is wasted work.
- Impact: breaking for those names; none has a live reference that the same commit does not remove, and none was used in 60 days.

**Modules**
- From: one file, 19 groups.
- To: a root `justfile` of eleven most-used entry points and a module table, eleven namespaced modules under `justfiles/` (`just docs build`), one shared import for `nix_cmd` and `nix_stock`; every rename updates every live reference in the same commit, with root aliases only for names delivered to hosts by activation or read by Renovate, removed once every host has activated or Renovate has switched; no `import?` of untracked files (D6, D7).
- Reason: entry points are found by topic, and family edits stop colliding in one file.
- Impact: breaking for about 109 recipe names; references move in the same commits.

**The prototype and migration**
- From: `clan-update-ask`, landed in PR 4565, is the only recipe in the target shape.
- To: what it taught becomes rule: packages that drive clan act on a throwaway clone at `origin/main`, commands run on another host declare a fallback, remote builds run on the target (D12); the inline scripts then move to packages family by family, longest and most used first (D8). Its planned extension (secrets, unit, boot and account diffs, hard stops) is a follow-up change seeded here (D13).
- Reason: the spike found failure modes (clan acting on the live tree, missing `dix` on servers, a 15-minute remote build) that every later package of its kind would meet.
- Impact: non-breaking.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `repository-shape` (stratum: `behavioral`): the one placement rule per kind of addition gains a kind, a command, whose rule is that its logic lives with the fleet's other tools and its name is only a way in.
- `repository-shape-interface` (stratum: `interface`): adds the entry-point rule and its check, the package shape and revision rule for recipe logic, the clone and remote-fallback rules from the prototype, the module layout, and the reference check. Trust boundary: the checks read the tracked justfile tree through `just --dump` and the tracked text of the named reference locations; they judge a recipe's form and a reference's target name, not whether a recipe or package does the right thing, not references written without `just `, not untracked files, and they cannot stop an exception being added, only make it a reviewable diff.

## Impact

- `justfile`, new `justfiles/*.just`, new packages under `pkgs/by-name/`, new checks under `modules/checks/` with `testSizes` entries.
- References: `packages/docs` (including `reference/justfile-recipes.md`), READMEs, skills and agent-context fragments under `modules/home/ai/plugins/**`, `.github/workflows/test-cluster.yaml`, `.github/renovate.json` with `modules/nixos/renovate.nix`'s allowlist (magnetite deploy), `modules/apps/cluster/*.sh`, `modules/apps/apm-skills-install.sh`, `modules/devshells/default.nix`, and the living specs `repository-shape-interface`, `secret-custody-interface` and `skill-marketplace-publication-interface` with their satisfaction rows.
- Hosts: skills and agent context with new recipe names reach each host at its next activation; renovate's allowlist reaches magnetite at its next deploy.
