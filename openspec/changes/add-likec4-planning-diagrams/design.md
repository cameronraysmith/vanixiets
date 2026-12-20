## Context

LikeC4 is an architecture-as-code tool: `.c4` files describe a model and its views, and the `likec4` command validates them, serves them as live diagrams through a Vite dev server, exports views to PNG through Playwright, and generates d2 and mermaid. Upstream publishes it only as the npm package `likec4`, built from the pnpm monorepo `github.com/likec4/likec4`; nixpkgs has no package. The published package downloads Playwright's browsers on first export.

The repository pins source-built packages in `pkgs/by-name/<name>/pin.json`, read by `lib/pins.nix`, proposed by Renovate and realized by `realize-pin`, whose `sourceBuild` artifacts carry a `depsHash` tagged `npm`, `cargo`, `go` or `none`. The `playwright-web-flake` input is the repository's only Playwright browser set.

## Decisions

### D1. Build likec4 from the tagged source with pnpm

- **Choice**: `fetchFromGitHub` at the tag `v<version>`, `fetchPnpmDeps` over the workspace `likec4...` with upstream's lockfile, `pnpm exec turbo run build --filter=likec4`, then install what `npm pack --dry-run` lists for `likec4`, `@likec4/icons` and `@likec4/log`, with `pnpm install --offline --prod` for their production dependencies in the workspace's own layout, and wrap `node` on `bin/likec4.mjs`.
- **Boundary**: first-party derivation over upstream's lockfile; npm's packlist decides the published files because nixpkgs' pnpm 12.9 packs only the top level of a package whose `.npmignore` re-includes directories after `*`.
- **Why**: the npm tarball would need its own lockfile and would still fetch browsers. The install phase fails if likec4 gains a run-time workspace dependency other than `@likec4/icons` and `@likec4/log`, so a release that adds one cannot install a broken package.

### D2. A `pnpm` dependency-hash tag

- **Choice**: `depsHash.pnpm.hash` in `lib/pins.nix`; in `realize-pin`, `PnpmDepsHash` and the fixed-output attribute `PnpmDeps`, recomputed by nix-update with `--no-src` on `pnpmDeps`, as `npm` is on `npmDeps`.
- **Why**: the pin then drives the source hash and the dependency hash together, and Renovate's pull request for a LikeC4 release is realized like any other pin.

### D3. Playwright is the fork's, checked at build

- **Choice**: upstream's pnpm catalog and lockfile pin Playwright 1.65.1, the version of `playwright-web-flake`'s driver, and no patch changes them; the package's `postPatch` reads the version the catalog pins and fails unless it equals the driver's version; the wrapper sets `PLAYWRIGHT_BROWSERS_PATH` to that driver's browsers and `PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1`, and on Linux a default `FONTCONFIG_FILE`, without which headless Chromium renders zero-height text.
- **Why**: Playwright looks for the browser builds of its own version, so any other version finds none. The check turns a mismatch into a build error that names both versions and the fix: rebase and tag the fork for the Playwright LikeC4 needs, or patch the catalog and lockfile to the fork's version. The version upstream pins is in the fetched source, so reading it at evaluation would be import from derivation.

### D4. One more patch, and no fixup over `node_modules`

- **Choice**: `vite-cache-dir.patch` moves Vite's dependency cache to `$LIKEC4_CACHE_DIR`, else `$XDG_CACHE_HOME/likec4`, else `~/.cache/likec4`, per version, because the package is read-only; it sets `cacheDir` in the Vite configuration the CLI's app source shares with every build, the dev server and the preview. Upstream emits TypeScript declarations with tsrs, a prebuilt executable that on Linux is patched for the Nix dynamic linker and `libgcc_s` before the build. `dontStrip` and `dontPatchShebangs` are set.
- **Why**: with tsrs the turbo build of likec4 1.62.0 took 41 s on stibnite, declarations included, so they are no longer suppressed; stripping and shebang patching over `node_modules` made most of a 394 s fixup in a 753 s build. Nothing under `node_modules` runs through its shebang, since the wrapper runs `node` on the entry point.

### D5. One package for the planning commands, and recipes that only call it

- **Choice**: `pkgs/by-name/planning-diagrams` is a `writeShellApplication` with `likec4`, `coreutils`, `git`, ImageMagick and qpdf in `runtimeInputs` and `inheritPath = false`, finding the workspace from `git rev-parse --show-toplevel`. `validate` and `serve` (port 5173, `BROWSER=none`) act on the whole workspace; `pdf` exports the `plan` project's views to PNG, titles six of them in a fixed order with Liberation Sans, joins them with qpdf into `docs/notes/planning/build/big-picture.pdf`, assembled in a temporary directory and moved into place so an open viewer reloads it whole; `gen` writes d2 and mermaid per project, because `likec4 gen` refuses a workspace of several projects. `modules/apps/planning-diagrams.nix` exposes it as an app, and `justfiles/planning.just` holds four one-line recipes that run the app.
- **Boundary**: the justfile's entry-point rule (`repository-shape-interface`, "Recipe bodies are entry points"; "Recipe logic is a package that declares its commands").

### D6. Two LikeC4 projects in one workspace

- **Choice**: `docs/notes/planning/diagrams/` holds `plan` and `stack`, each with its own `likec4.config.json`; the README states that the diagrams are planning material, how to validate, serve and render them, which names are written as placeholders because the repository is public, and how a private repository binds the real names in a third project.
- **Why**: LikeC4 finds every config under the workspace, so one command covers both while each project keeps its own names.

### D7. Size classes

- **Choice**: `package-likec4` is `medium` on both systems, from one uncached build each (237 s on stibnite; a 37 s turbo build with every other phase under 30 s on magnetite); `package-planning-diagrams` is `medium` with `measured = false`, having no nixbot runs.
- **Why**: `declare-test-size-classes` requires every gated check to carry a class, and classes from fewer than three runs are revisited once nixbot has three.

## Risks / Trade-offs

- On x86_64-linux the package has only run `likec4 --version` in its install check; `planning-diagrams validate`, `pdf` and `gen` were run on aarch64-darwin only, and `serve` was not run here.
- Each size class rests on one build.
- The PDF's six pages are named in `planning-diagrams.sh`; a view renamed in the `plan` project fails `pdf` until the list is updated.
- A LikeC4 release that pins another Playwright, or whose changes break `vite-cache-dir.patch`, needs the fork or the patch updated by hand before Renovate's pull request can be realized.
