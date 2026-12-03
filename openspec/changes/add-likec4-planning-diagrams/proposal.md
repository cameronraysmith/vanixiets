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

The repository has no place for working diagrams of what is being built and in what order, and no tool to check, view or render such diagrams.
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
- To: `pkgs/by-name/likec4` builds likec4 1.61.1 from the tagged source with pnpm and upstream's lockfile through turbo, installs the published files of `likec4`, `@likec4/icons` and `@likec4/log` beside their production dependencies, and wraps `bin/likec4.mjs` with the `playwright-web-flake` browsers. Four patches: Vite's dependency cache moves out of the read-only package into `$LIKEC4_CACHE_DIR`, else the user cache directory; tsdown emits no TypeScript declaration files; Playwright in the pnpm catalog and lockfile moves to the fork's version, 1.65.1; the dev server pre-bundles `likec4/core` instead of the absent `@likec4/core`. Evaluation fails while the patched Playwright version differs from the `playwright-web-flake` driver's. `node_modules` is neither stripped nor shebang-patched.
- Reason: a source build is the only way to a package that does not download browsers, and the Playwright version selects which browser builds Playwright looks for.
- Impact: a LikeC4 release that moves upstream's Playwright breaks the lockfile patch, and one that needs a newer Playwright than the fork's fails evaluation, so the fork is rebased onto that Playwright and tagged before likec4 is bumped.

**Planning diagrams and their recipes**
- From: nothing.
- To: `docs/notes/planning/` holds one LikeC4 workspace of two projects, `plan` (repositories, runtime, servers and services, order of work) and `stack` (continuous mechanistic compilation), and a README saying they are planning material rather than a source of truth. `pkgs/by-name/planning-diagrams`, run as the `planning-diagrams` app and by `just planning validate|serve|pdf|gen`, validates and serves both projects, renders the `plan` views into a titled six-page PDF, and writes d2 and mermaid copies under the ignored `docs/notes/planning/build/`. The default devshell carries `likec4`, and the recipe reference page lists the four recipes.
- Reason: one command per action, whose dependencies the package declares, as the justfile's entry-point rule requires.
- Impact: new checks `package-likec4` and `package-planning-diagrams` on x86_64-linux and aarch64-darwin, each with a test size class.

## Capabilities

### New Capabilities
- `planning-diagrams` (stratum: behavioral): a person in the repository can check, view and render the planning diagrams with one command each, from source the repository builds, with no browser downloaded at run time.
- `planning-diagrams-interface` (stratum: interface): the `likec4` and `planning-diagrams` packages, the `planning-diagrams` app and the `planning` recipe module, the `pnpm` dependency-hash tag, the Playwright version assertion, and the size classes of the two package checks. Trust boundary: evaluated attributes, builds, and the commands' output on a fleet Mac; not that the diagrams are correct.

## Impact

- Code: `lib/pins.nix`, `pkgs/by-name/realize-pin`, `pkgs/by-name/likec4` (new), `pkgs/by-name/planning-diagrams` (new), `modules/apps/planning-diagrams.nix` (new), `justfiles/planning.just` (new) and its `mod` line in `justfile`, `modules/devshells/default.nix`, `modules/checks/packages.nix`, `.gitignore`.
- Docs: `docs/notes/planning/` (new), `packages/docs/src/content/docs/reference/justfile-recipes.md`.
- Hosts and homes: none; no host or home configuration takes either package.
- Specs: `automate-package-version-bumps`, still open, lists the `depsHash` tags in its `package-version-refresh-interface` delta without `pnpm`; that list gains `pnpm` when the change archives.
