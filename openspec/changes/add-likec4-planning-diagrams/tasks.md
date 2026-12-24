## 1. Pins

- [x] 1.1 Add the `pnpm` tag to `depsHash` in `lib/pins.nix`, and `PnpmDepsHash` and the fixed-output attribute `PnpmDeps` (`pnpmDeps`, nix-update `--no-src`) to `realize-pin` — verify: `realize-pin`'s unit and scenario tests cover the tag (`test_pnpm_deps_hash_from_the_hasher`, `nix_update_selection(PnpmDeps())`, `fod_attr_path(PnpmDeps())`), run by `checks.x86_64-linux.realize-pin-tests`

## 2. LikeC4

- [x] 2.1 Add `pkgs/by-name/likec4` with `pin.json` (1.61.1, `depsHash.pnpm`) and the four patches; assert the patched Playwright equals the `playwright-web-flake` driver's — verify: built uncached on stibnite in 237 s, from 753 s before `dontStrip` and `dontPatchShebangs`, and on magnetite, whose install check ran `likec4 --version` (the description of the commit that adds the package)
- [x] 2.2 Declare `package-likec4` `medium` on x86_64-linux and aarch64-darwin with the build each rests on — verify: `checks.<system>.test-size-classes` builds
- [x] 2.3 Restate the Playwright requirement, D3, D4 and the proposal to match the package at likec4 1.62.0: the build fails in `postPatch` while upstream's catalog Playwright differs from the driver's, there is no `playwright-version.patch`, the dependency fetch applies no patch, and `vite-cache-dir.patch` is the only patch — verify: a build with the catalog's Playwright set to 1.64.1 fails naming 1.64.1 and 1.65.1; `checks.<system>.package-likec4`, `package-planning-diagrams` and `pin-realized` build on aarch64-darwin and x86_64-linux

## 3. Planning diagrams

- [x] 3.1 Add the `plan` and `stack` LikeC4 projects under `docs/notes/planning/diagrams/` and the README — verify: `likec4 validate` passes on the workspace
- [x] 3.2 Add `pkgs/by-name/planning-diagrams`, the `planning-diagrams` app, `justfiles/planning.just` and its `mod` line, `likec4` in the default devshell, `/docs/notes/planning/build/` in `.gitignore`, the `planning` section of the recipe reference page, and `package-planning-diagrams` `medium`, `measured = false` — verify: `checks.<system>.package-planning-diagrams` builds and `planning-diagrams validate`, `pdf` and `gen` run on aarch64-darwin
- [x] 3.3 Remove `docs/notes/planning/`, `pkgs/by-name/planning-diagrams` with its app and size classes, and the `planning` recipes, keeping `likec4` in the default devshell — verify: the recipe reference page equals its generator's output, and `checks.aarch64-darwin.test-size-classes` builds

## 4. Checks

- [x] 4.1 Compare drvPaths at the chain's base and at this change's commit with `just drv-diff`, against `drv-delta.txt` — verify: exit 0, no host or home configuration differs — evidence: on stibnite with stock Nix 2.35.6 and nix-eval-jobs 2.35.4 (2 workers, 4096 MiB each), base `61f727a881b9` (main) against `b898fcd18fd5`, 1535 s: every nixos (6), darwin (4) and home (21) toplevel identical; 50 checks and VM tests differ, each declared in `drv-delta.txt`, and the re-judgement against it passes (`logs/drv-diff-61f727a881b9-b898fcd18fd5-20261203T053615Z/report.20261203T060321Z`). `test-size-classes` did not change on either system. `vmTests.x86_64-linux.fleet-convergence` and `checks.x86_64-linux.vm-test-evaluates-fleet-convergence` differ because the test writes the whole flake source into its driver's `flake.nix`, which the base allow-list does not list
- [x] 4.2 Build `checks.aarch64-darwin.{package-likec4,package-planning-diagrams,test-size-classes}` on stibnite and evaluate the same checks' x86_64-linux drvPaths — verify: the builds pass; the Linux drvPaths evaluate — evidence: at `b898fcd18fd5` the three, with `package-realize-pin` and `pin-realized`, built (likec4 and `test-size-classes` were already in the store at the same drvPaths); `planning-diagrams validate`, `gen` and `pdf` succeeded on an export of that commit, the PDF had 6 pages, `git status` showed nothing under `docs/notes/planning/build/`, and an unknown subcommand exited 2 with the usage line. The x86_64-linux drvPaths of `package-likec4`, `package-planning-diagrams`, `test-size-classes`, `realize-pin-tests`, `pin-contract` and `pin-realized` evaluated; none was built on stibnite
- [x] 4.3 `just comment-gate` on each commit of the change and `prek run --files` over the changed paths — verify: both pass — evidence: comment-gate passed on all four commits after the size-class comments and the header of `pkgs/by-name/likec4/package.nix` were shortened and their measurements moved to the commit message; prek (gitleaks, treefmt, comment-gate) passed on the 37 paths as of `b898fcd18fd5`
- [x] 4.4 `openspec validate add-likec4-planning-diagrams --strict` — verify: valid

## 5. Landing and archive

- [ ] 5.1 Land the change as one pull request through nixbot and gitea-mq — verify: `nixbot/nix-eval`, `nixbot/nix-build` and `nixbot/effects` pass, including `checks.x86_64-linux.package-likec4`, `package-planning-diagrams`, `realize-pin-tests` and `test-size-classes`
- [ ] 5.2 Archive the change after `automate-package-version-bumps`, adding `pnpm` to the `depsHash` tags its `package-version-refresh-interface` lists if it has not — verify: `openspec archive add-likec4-planning-diagrams` succeeds and `openspec validate --specs --strict` passes
