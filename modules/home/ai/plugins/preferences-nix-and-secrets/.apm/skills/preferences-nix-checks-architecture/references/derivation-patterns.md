# Derivation patterns by category

This reference provides nix expression skeletons for each check category, illustrating the structure, source filtering, and cacheability properties of each pattern.

## Formatting (treefmt-nix)

treefmt-nix integrates with flake-parts to produce a check derivation that fails if any file would be reformatted.
Formatters are declared in the treefmt module configuration.

```nix
# checks/treefmt.nix (flake-parts module)
{ inputs, ... }:
{
  imports = [ inputs.treefmt-nix.flakeModule ];

  perSystem = { pkgs, ... }: {
    treefmt = {
      projectRootFile = "flake.nix";
      programs = {
        nixfmt.enable = true;
        rustfmt = {
          enable = true;
          # Use the project's rust toolchain for edition-aware formatting
          package = pkgs.rust-bin.stable.latest.rustfmt;
        };
        ruff-format.enable = true;
        ruff-check.enable = true;
        biome.enable = true;
        taplo.enable = true;
      };
    };
  };
}
```

treefmt-nix automatically produces a `checks.<system>.treefmt` derivation and sets `formatter.<system>` to the wrapped treefmt binary.
The check derivation runs all configured formatters in check mode and fails if any file differs from the formatted output.

Cacheability: the derivation depends on the full source tree, so it invalidates on any source change.
However, treefmt is fast enough that this is acceptable for most repositories.


## Security scanning (gitleaks)

gitleaks runs as a `pkgs.runCommand` derivation wrapping the scanner over the source tree.

```nix
# checks/gitleaks.nix (flake-parts module)
{ self, ... }:
{
  perSystem = { pkgs, ... }: {
    checks.gitleaks = pkgs.runCommand "gitleaks-check" {
      nativeBuildInputs = [ pkgs.gitleaks ];
      src = builtins.path {
        path = self;
        name = "source";
      };
    } ''
      gitleaks detect --no-git --source "$src" --verbose
      touch $out
    '';
  };
}
```

The `--no-git` flag is necessary because the nix store copy has no `.git` directory.
The `builtins.path` with a fixed `name` ensures the store path is content-addressed.

Cacheability: depends on `self` (the entire repository source), so the derivation invalidates on any file change.
This is inherent to the nature of secrets scanning, which must examine the full tree.
The scan itself is fast, so cache invalidation is acceptable.


## Rust (crate2nix)

crate2nix generates `Cargo.nix`, in which every crate is a derivation of its own.
Commit the file and regenerate it with `crate2nix generate` whenever `Cargo.lock` or any `Cargo.toml` changes.
The examples here were read against and built with crate2nix at commit `9dbade9` (2026-12-08); an older version may refuse `featureUnification` or other arguments.

```nix
# checks/rust.nix (flake-parts module)
{ inputs, ... }:
{
  perSystem =
    { pkgs, lib, ... }:
    let
      importCargoNix =
        crateConfig:
        import ../Cargo.nix {
          inherit pkgs crateConfig;
          release = false;
          # One feature set for the whole workspace, so that no dependency is
          # built once per member.
          featureUnification = "workspace";
          # Needed for clippy to check binaries as well as libraries.
          buildRustCrateForPkgs = inputs.crate2nix.lib.buildRustCrateForPkgs;
        };

      members = (importCargoNix { }).workspaceMembers;

      # Settings for workspace members only: a setting for every crate would
      # rebuild every dependency.
      linted =
        (importCargoNix (
          crate:
          lib.optionalAttrs (members ? ${crate.crateName}) {
            useClippy = true;
            # The default, "allow", silences every lint, clippy's included.
            capLints = "forbid";
            extraRustcOpts = [ "-D" "warnings" ];
          }
        )).workspaceMembers;
    in
    {
      checks = lib.concatMapAttrs (name: member: {
        "${name}-build" = member.build;
        "${name}-test" = member.build.override { runTests = true; };
        "${name}-clippy" = linted.${name}.build;
      }) members;
    };
}
```

Add a check that `Cargo.nix` is current: regenerate it inside a derivation, compare the result with the committed file, and fail with the regeneration command when they differ.
`generatedCargoNix` in crate2nix's `tools.nix` runs `crate2nix generate` in the sandbox from the crates that `Cargo.lock` lists; it is import-from-derivation only when evaluation imports its output, which this check never does.
Use the crate2nix version, options and formatter that generate the committed file, and leave the header comment out of the comparison, because it records the command line.
Where regeneration cannot run in the sandbox, compare the package names and versions in `Cargo.lock` with those in `Cargo.nix` instead, and fail when the check parses no packages at all, or a change of format turns it into a check that always passes.
That weaker check misses changes that leave names and versions alone, such as a dependency's features, a new binary or the edition.

The clippy check covers each member's library and binaries, not its tests, and an error in one member also fails the check of every member that depends on it.
A clippy check that stops linting still passes.
Prove that it can fail, with a deliberate lint error in a library and one in a binary, when you write it and after each crate2nix update.
The `[lints]` table of `Cargo.toml` is not copied into `Cargo.nix`; pass those settings through the builder's `lints` argument.

A custom toolchain goes in through `buildRustCrateForPkgs`: override `rustc`, `cargo` and `clippy` together, because any one left out stays nixpkgs' own and does not match the others.

Cacheability: a dependency's derivation reads nothing from the repository, so it changes only with its version, its features, the crates below it, the toolchain, nixpkgs or crate2nix's builder.
An edit to a member rebuilds that member and the members above it.


## Python (uv2nix / pyproject-nix)

uv2nix with pyproject-nix is the preferred Python packaging approach, not nixpkgs' `buildPythonPackage`.
The workflow loads a workspace from a `uv.lock` file and produces a virtual environment.

```nix
# checks/python.nix (flake-parts module)
{ inputs, ... }:
{
  perSystem = { pkgs, system, ... }:
    let
      python = pkgs.python312;

      workspace = inputs.uv2nix.lib.workspace.loadWorkspace {
        workspaceRoot = ../.;
      };

      overlay = workspace.mkPyprojectOverlay {
        sourcePreference = "wheel";
      };

      editableOverlay = workspace.mkEditablePyprojectOverlay {
        root = "$REPO_ROOT";
      };

      pythonSet = (pkgs.callPackage inputs.pyproject-nix.build.packages {
        inherit python;
      }).overrideScope (lib.composeManyExtensions [
        inputs.pyproject-build-systems.overlays.default
        overlay
      ]);

      editablePythonSet = pythonSet.overrideScope editableOverlay;

      virtualenv = pythonSet.mkVirtualEnv "myproject-env" workspace.deps.default;

      testVirtualenv = pythonSet.mkVirtualEnv "myproject-test-env" (
        workspace.deps.default // workspace.deps.groups.dev or {}
      );
    in
    {
      packages.default = virtualenv;

      checks = {
        python-typecheck = pkgs.runCommand "basedpyright-check" {
          nativeBuildInputs = [ testVirtualenv pkgs.basedpyright ];
          src = builtins.path {
            path = ../.;
            name = "python-source";
          };
        } ''
          cd "$src"
          basedpyright
          touch $out
        '';

        python-test = pkgs.runCommand "pytest-check" {
          nativeBuildInputs = [ testVirtualenv ];
          src = builtins.path {
            path = ../.;
            name = "python-source";
          };
        } ''
          cd "$src"
          pytest --tb=short -q
          touch $out
        '';
      };
    };
}
```

The federated monorepo pattern uses independent `uv.lock` files per package, with overlays composed via `lib.composeManyExtensions` at the repository level.
Each package maintains its own dependency resolution while sharing a common Python version and build system overlay.

`mkPyprojectOverlay` produces the production overlay.
`mkEditablePyprojectOverlay` produces an editable overlay for the devshell where source changes are reflected without rebuilding.
`pyproject-build-systems.overlays.default` provides build system packages (setuptools, hatchling, maturin, etc.) that pyproject-nix needs.

Reference repos: `pyproject-nix/pyproject.nix`, `pyproject-nix/uv2nix`.


## Rust/Python interop (PyO3 wheels)

crate2nix builds the `cdylib` of a PyO3 crate but makes no wheel, so assemble the wheel around the built library.
Every crate then stays its own derivation: in the workspace this was tried on, an edit to the bindings rebuilt that crate and the wheel, and none of the other 20 crates.

```nix
# The bindings are the workspace member `py`, with `[lib] name = "example"`,
# `crate-type = ["cdylib"]` and pyo3's features `extension-module` and `abi3-py311`.
let
  # Python's symbols come from the interpreter that loads the module, so on
  # macOS the linker must accept them as undefined.
  pyo3Flags = crate:
    lib.optionals (crate.crateName == "py" && pkgs.stdenv.hostPlatform.isDarwin) [
      "-C" "link-arg=-undefined"
      "-C" "link-arg=dynamic_lookup"
      "-C" "split-debuginfo=unpacked"
    ];

  # The workspace's one release import: take the release packages from it too.
  cargoNix = import ../Cargo.nix {
    inherit pkgs;
    release = true;
    featureUnification = "workspace";
    buildRustCrateForPkgs = inputs.crate2nix.lib.buildRustCrateForPkgs;
    crateConfig = crate: { extraRustcOpts = pyo3Flags crate; };
  };
  bindings = cargoNix.workspaceMembers.py.build.lib;

  inherit (pkgs.stdenv.hostPlatform) system;
  platformTags = {
    aarch64-darwin = "macosx_11_0_arm64";
    x86_64-linux = "linux_x86_64";
  };
  tag = "cp311-abi3-${platformTags.${system} or (throw "no wheel platform tag for ${system}")}";
in
pkgs.python3Packages.buildPythonPackage {
  pname = "example";
  version = "0.1.0";
  format = "wheel";
  src = pkgs.runCommand "example-0.1.0-${tag}.whl" { nativeBuildInputs = [ pkgs.python3Packages.wheel ]; } ''
    mkdir -p out tree/example-0.1.0.dist-info
    cp ${bindings}/lib/libexample${pkgs.stdenv.hostPlatform.extensions.sharedLibrary} tree/example.abi3.so
    printf 'Metadata-Version: 2.1\nName: example\nVersion: 0.1.0\n' > tree/example-0.1.0.dist-info/METADATA
    printf 'Wheel-Version: 1.0\nGenerator: nix\nRoot-Is-Purelib: false\nTag: ${tag}\n' > tree/example-0.1.0.dist-info/WHEEL
    wheel pack tree --dest-dir out
    cp out/*.whl $out
  '';
  pythonImportsCheck = [ "example" ];
}
```

The metadata is written by hand, so Python dependencies, entry points and Python source files have to be added to it.
This was tried with a small PyO3 module only, not with a large dependency graph or a crate that links C libraries.

The checks in "Rust (crate2nix)" need the same flags for this member, or its build, clippy and test checks fail to link on macOS.
Pass `crate: { extraRustcOpts = pyo3Flags crate; }` where that example passes `{ }`, and append `pyo3Flags crate` to the `extraRustcOpts` of its clippy import.
The test check then runs Rust tests that do not call Python; test the Python side through the wheel.

This wheel is for use inside Nix.
For a release to PyPI use maturin, which writes the metadata and the platform tags PyPI accepts.

nixpkgs' `rustPlatform.maturinBuildHook`, with `rustPlatform.cargoSetupHook` in a `buildPythonPackage`, is the simpler way when the dependency graph is small.
It caches less: the whole graph compiles in one derivation, so any change under `src` compiles every dependency again.
It also reuses nothing that crate2nix built, so keeping the bindings crate thin does not shorten it.
With `cargoDeps = rustPlatform.importCargoLock { lockFile = ../Cargo.lock; }`, git dependencies also need an `outputHashes` entry each.

The `nixpkgsPrebuilt` function from pyproject-nix's hacks module brings either package into a uv2nix package set without building it again.


## JavaScript/TypeScript (bun2nix)

bun2nix fetches dependencies from a `bun.lock` file and produces a reproducible `node_modules` directory.

```nix
# checks/js.nix (flake-parts module)
{ inputs, ... }:
{
  perSystem = { pkgs, ... }:
    let
      src = lib.fileset.toSource {
        root = ../.;
        fileset = lib.fileset.unions [
          ../src
          ../package.json
          ../bun.lock
          ../tsconfig.json
          ../biome.json
        ];
      };

      bunDeps = inputs.bun2nix.fetchBunDeps {
        inherit src;
        hash = "sha256-AAAA..."; # update via bun2nix
      };
    in
    {
      checks = {
        js-typecheck = pkgs.stdenv.mkDerivation {
          name = "tsc-check";
          inherit src;
          nativeBuildInputs = [ pkgs.bun pkgs.typescript ];
          configurePhase = ''
            cp -r ${bunDeps} node_modules
          '';
          buildPhase = ''
            tsc --noEmit
          '';
          installPhase = "touch $out";
        };

        js-test = pkgs.stdenv.mkDerivation {
          name = "vitest-check";
          inherit src;
          nativeBuildInputs = [ pkgs.bun ];
          configurePhase = ''
            cp -r ${bunDeps} node_modules
          '';
          buildPhase = ''
            bun run vitest run
          '';
          installPhase = "touch $out";
        };
      };
    };
}
```

`lib.fileset.toSource` with `lib.fileset.unions` precisely controls which files enter the derivation.
Changes to README files, CI configuration, or other unrelated files do not invalidate the check.

Playwright browser pinning uses the `playwright-web-flake` input to provide a browser binary whose version matches the npm package version.
See `preferences-typescript-nodejs-development` for the version parity constraint.


## `passthru.tests` wiring

Packages expose test derivations via `passthru.tests`, and the flake's `checks` output references them.

```nix
# In the package definition
packages.mypackage = pkgs.buildPackage {
  # ...
  passthru.tests = {
    unit = pkgs.runCommand "mypackage-unit-test" { /* ... */ } ''
      # run unit tests
      touch $out
    '';
    e2e = pkgs.runCommand "mypackage-e2e-test" { /* ... */ } ''
      # run e2e tests
      touch $out
    '';
  };
};

# In the checks module
checks = {
  mypackage-unit = config.packages.mypackage.passthru.tests.unit;
  mypackage-e2e = config.packages.mypackage.passthru.tests.e2e;
};
```

This pattern keeps the test definition co-located with the package it validates while making tests visible to `nix flake check` and CI fan-out.
The `config.packages` reference uses flake-parts' module system to access the package from the checks module without circular imports.
