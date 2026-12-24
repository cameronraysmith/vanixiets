---
linear_story_id: CAM-154
linear_story_identifier: CAM-154
linear_story_title: "Draw the planning diagrams in LikeC4 built from source"
linear_story_url: https://linear.app/cameronraysmith/issue/CAM-154/draw-the-planning-diagrams-in-likec4-built-from-source
linear_story_state: In Progress
linear_team: CAM
last_synced_state: In Progress
last_synced_at: "2026-12-03T05:27:14Z"
review_round: 0
max_review_rounds: 3
attempt_log:
  - { at: "2026-12-03T05:27:05Z", transition: "Backlog->Todo", outcome: "posted", note: "Created CAM-154 in Todo (team CAM, no project, no label) on proposal.md; no existing CAM story covered LikeC4 or the planning diagrams; description seeded from proposal.md's Why and What Changes; bind comment posted. No linear_project bound by decision (team-only), as for CAM-148, so the archive-time spec mirror will be skipped; CAM-114's project, nixbot-herculesci-cicd, is the earlier diagram-tooling precedent" }
  - { at: "2026-12-03T05:27:14Z", transition: "Todo->In Progress", outcome: "posted", note: "The change records work already implemented on its branch and its implementation tasks are checked; moved to In Progress with a comment and read back" }
---

## Why

The devshell has no tool to check, view or render architecture models kept as text.
LikeC4 describes a model and its views as text, checks the model, serves it as live diagrams and exports views as images, d2 and mermaid, but it is published only to npm, so nixpkgs has no package for it and its `export` command downloads its own Playwright browsers at run time.
Building it from its tagged source with pnpm, as the repository's other source-built packages are built from their lockfiles, gives a `likec4` whose version Renovate proposes and `realize-pin` realizes, and whose exports use the browsers of the `playwright-web-flake` input that the documentation tests already use.

## What Changes

**A `pnpm` dependency hash for pins**
- From: a `sourceBuild` artifact's `depsHash` in `pin.json` is `npm`, `cargo`, `go` or `none`.
- To: it may also be `pnpm`, the hash of the package's `pnpmDeps` (`fetchPnpmDeps`); `lib/pins.nix` accepts the tag, and `realize-pin` parses it and recomputes it through nix-update on the `pnpmDeps` attribute, as it does the `npm` hash on `npmDeps`.
- Reason: LikeC4 is a pnpm monorepo; no existing tag names its dependency fetch.
- Impact: the other tags and `realize-pin`'s command line are unchanged.

**LikeC4 built from source**
- From: no `likec4` package.
- To: `pkgs/by-name/likec4` builds likec4 from the tagged source with pnpm and upstream's lockfile through turbo, installs the published files of `likec4`, `@likec4/icons` and `@likec4/log` beside their production dependencies, and wraps `bin/likec4.mjs` with the `playwright-web-flake` browsers. One patch: Vite's dependency cache moves out of the read-only package into `$LIKEC4_CACHE_DIR`, else the user cache directory. Upstream pins the fork's Playwright, 1.65.1, and the build fails while the Playwright upstream's pnpm catalog pins differs from the `playwright-web-flake` driver's. `node_modules` is neither stripped nor shebang-patched.
- Reason: a source build is the only way to a package that does not download browsers, and the Playwright version selects which browser builds Playwright looks for.
- Impact: a LikeC4 release that pins another Playwright fails to build, so the fork is rebased onto that Playwright and tagged, or the catalog and lockfile are patched to the fork's version, before likec4 is bumped.

**LikeC4 in the devshell**
- From: nothing.
- To: the default devshell carries `likec4`. The repository itself holds no LikeC4 model: its own map of the fleet is generated from the inventory (`diagram-fleet-topology`).
- Reason: the models it is used on belong to other repositories, and a hand-drawn model of the fleet would repeat the generated map.
- Impact: a new check `package-likec4` on x86_64-linux and aarch64-darwin, with a test size class.

## Capabilities

### New Capabilities
- `likec4-package` (stratum: behavioral): a person in the repository's devshell has a `likec4` that the repository builds from source and that downloads no browser at run time, and a new release arrives through its pin.
- `likec4-package-interface` (stratum: interface): the `likec4` package, the `pnpm` dependency-hash tag, the Playwright version check, and the size class of the package check. Trust boundary: evaluated attributes and builds; not that every view renders.

## Impact

- Code: `lib/pins.nix`, `pkgs/by-name/realize-pin`, `pkgs/by-name/likec4` (new), `modules/devshells/default.nix`, `modules/checks/packages.nix`.
- Hosts and homes: none; no host or home configuration takes the package.
- Specs: `automate-package-version-bumps`, still open, lists the `depsHash` tags in its `package-version-refresh-interface` delta without `pnpm`; that list gains `pnpm` when the change archives.
