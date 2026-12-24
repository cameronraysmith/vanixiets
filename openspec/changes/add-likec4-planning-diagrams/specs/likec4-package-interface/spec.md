## ADDED Requirements

### Requirement: likec4 is built from its tagged source

`pkgs/by-name/likec4` SHALL build likec4 from `fetchFromGitHub` at the tag of `pin.json`'s `version`, with `fetchPnpmDeps` hashed by `depsHash.pnpm.hash` and applying no patch, and SHALL install the files `npm pack` publishes for `likec4`, `@likec4/icons` and `@likec4/log` beside their production dependencies, with `dontStrip` and `dontPatchShebangs` set.

Trust boundary: build results; not that a later LikeC4 release still builds with these patches.

#### Scenario: The package is built

- **WHEN** `checks.<system>.package-likec4` is built on aarch64-darwin or x86_64-linux
- **THEN** it succeeds and its install check finds `likec4 --version` equal to the pin's version

#### Scenario: A run-time workspace dependency is added upstream

- **WHEN** `packages/likec4/package.json` depends at run time on a workspace package other than `@likec4/icons` and `@likec4/log`
- **THEN** the install phase fails and names the dependencies

### Requirement: likec4 uses the flake's Playwright browsers

The `likec4` wrapper SHALL set `PLAYWRIGHT_BROWSERS_PATH` to the `playwright-web-flake` driver's browsers and `PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1`, and on Linux a default `FONTCONFIG_FILE`.
The build SHALL fail while the Playwright version upstream's pnpm catalog pins differs from the version of that driver; no patch changes upstream's Playwright.

Trust boundary: build results; not that a browser of that version renders every view.

#### Scenario: Upstream's Playwright and the fork's disagree

- **WHEN** upstream's pnpm catalog pins a Playwright version other than `inputs.playwright-web-flake.packages.<system>.playwright-driver.version`
- **THEN** building `packages.<system>.likec4` fails in `postPatch` with a message naming both versions and the fix

### Requirement: pin.json accepts a pnpm dependency hash

`lib/pins.nix` SHALL accept `depsHash.pnpm.hash`, an SRI hash, on a `sourceBuild` artifact, and `realize-pin` SHALL parse it as `PnpmDepsHash` and recompute it through nix-update with `--no-src` on the `pnpmDeps` attribute, leaving the `npm`, `cargo`, `go` and `none` tags and its command line unchanged.

Trust boundary: the pin's type and the realizer's unit and scenario tests; not nix-update's handling of `pnpmDeps` on a live release.

#### Scenario: The realizer meets a pnpm hash

- **WHEN** `realize-pin` realizes a pin whose `src` artifact carries `depsHash.pnpm`
- **THEN** it asks the hasher for `Src` and then `PnpmDeps` and writes the new hash under `depsHash.pnpm.hash`, as `checks.x86_64-linux.realize-pin-tests` exercises

### Requirement: The default devshell carries likec4

The default devshell SHALL carry `packages.<system>.likec4`.

Trust boundary: evaluated attributes; not that `likec4` runs in every shell.

#### Scenario: A person enters the devshell

- **WHEN** a person enters the default devshell on aarch64-darwin or x86_64-linux
- **THEN** `likec4 --version` prints the pin's version

### Requirement: The package check carries a size class

`modules/checks/packages.nix` SHALL declare `package-likec4` as `medium` on x86_64-linux and aarch64-darwin, each with the uncached build it rests on.

Trust boundary: one uncached build per system.

#### Scenario: The size-class check is built

- **WHEN** `checks.<system>.test-size-classes` is built on aarch64-darwin or x86_64-linux
- **THEN** it passes with the check declared
