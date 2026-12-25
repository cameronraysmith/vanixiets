# Derivation patterns

Each example is a flake-parts module or a part of one.

- [Formatting](#formatting)
- [Secrets scan](#secrets-scan)
- [Rust (crate2nix)](#rust-crate2nix)
- [Python (uv2nix)](#python-uv2nix)
- [Rust/Python interop (PyO3 wheels)](#rustpython-interop-pyo3-wheels)
- [JavaScript and TypeScript (bun2nix)](#javascript-and-typescript-bun2nix)
- [`passthru.tests`](#passthrutests)

## Formatting

Import `inputs.treefmt-nix.flakeModule` and declare the formatters under `perSystem.treefmt.programs`.
It defines `checks.<system>.treefmt` and `formatter.<system>`.
The check reads the whole tree and reruns on every change, which its speed allows.

## Secrets scan

```nix
checks.gitleaks = pkgs.runCommand "gitleaks-check" {
  nativeBuildInputs = [ pkgs.gitleaks ];
  src = builtins.path { path = self; name = "source"; };
} ''
  gitleaks detect --no-git --redact --source "$src" --verbose
  touch $out
'';
```

`--no-git` is needed because the store copy has no `.git`; the scan then covers every file of the tree, not only a staged diff.

## Rust (crate2nix)

crate2nix generates `Cargo.nix`, in which every crate is a derivation of its own, so a member's build, tests and clippy check share their dependencies.
Commit the file, and regenerate it with `crate2nix generate` whenever `Cargo.lock` or a `Cargo.toml` changes.
The examples were built with crate2nix at commit `9dbade9`, a development version between releases 0.15.0 and 0.16.0, and work with neither release unchanged.
Release 0.16.0 [refuses `crateConfig`](https://nix-community.github.io/crate2nix/0.16/90_reference/50_compatibility/#crateconfig-and-crate-confignix) and takes `featureUnification` only as an option of [`crate2nixConfig`](https://nix-community.github.io/crate2nix/0.16/30_building/20_crate2nix_config/): there, put both settings into `crate2nixConfig` and use its built-in [`checks`](https://nix-community.github.io/crate2nix/0.16/37_testing/10_checks/).
Release 0.15.0 refuses `featureUnification`, has no `lib.buildRustCrateForPkgs` and ignores `crateConfig`; once the first two are removed, the clippy check may pass there without linting, because its settings never reach the builder.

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

- **`Cargo.nix` is current.** Add a check that regenerates it inside a derivation, compares the result with the committed file, and fails with the regeneration command when they differ.
  `generatedCargoNix` in crate2nix's `tools.nix` runs `crate2nix generate` in the sandbox from the crates that `Cargo.lock` lists; that is import-from-derivation only when evaluation imports its output, which this check never does.
  Use the version, options and formatter that made the committed file, and leave out the header comment, which records the command line.
- Where regeneration cannot run in the sandbox, compare the names and versions in `Cargo.lock` with those in `Cargo.nix`, and fail when the check parses no packages at all.
  That misses a changed feature, binary or edition.
- **Clippy can fail.** A clippy check that stops linting still passes, so prove it with a deliberate lint error in a library and one in a binary, when you write it and after each crate2nix update.
  It covers libraries and binaries, not tests, and an error in one member also fails the members that depend on it.
- The `[lints]` table of `Cargo.toml` is not copied into `Cargo.nix`; pass it through the builder's `lints` argument.
- A custom toolchain goes in through `buildRustCrateForPkgs`: override `rustc`, `cargo` and `clippy` together, because one left out stays nixpkgs' own.
- An edit rebuilds the member and the members above it.
  Every file in a member's directory counts, its README included; `localCratesFileset` narrows that.


## Python (uv2nix)

Package with uv2nix and pyproject-nix, not with nixpkgs' `buildPythonPackage`.

```nix
{ inputs, lib, ... }:
let
  workspace = inputs.uv2nix.lib.workspace.loadWorkspace { workspaceRoot = ../.; };
in
{
  perSystem = { pkgs, ... }:
    let
      pythonSet = (pkgs.callPackage inputs.pyproject-nix.build.packages {
        python = pkgs.python3;
      }).overrideScope (lib.composeManyExtensions [
        inputs.pyproject-build-systems.overlays.wheel
        (workspace.mkPyprojectOverlay { sourcePreference = "wheel"; })
      ]);

      # deps.all adds the optional dependencies and the groups, such as dev.
      testEnv = pythonSet.mkVirtualEnv "myproject-test-env" workspace.deps.all;

      src = lib.fileset.toSource {
        root = ../.;
        fileset = lib.fileset.unions [ ../pyproject.toml ../src ../tests ];
      };
      check = name: tools: command: pkgs.runCommand name { nativeBuildInputs = [ testEnv ] ++ tools; } ''
        cp -r ${src} source && chmod -R u+w source && cd source
        ${command}
        touch $out
      '';
    in
    {
      packages.default = pythonSet.mkVirtualEnv "myproject-env" workspace.deps.default;
      checks.python-typecheck = check "basedpyright-check" [ pkgs.basedpyright ] "basedpyright";
      checks.python-test = check "pytest-check" [ ] "pytest --tb=short -q";
    };
}
```

- In a repository of several packages, each keeps its own `uv.lock`, and their overlays are composed with `lib.composeManyExtensions`.
- `mkEditablePyprojectOverlay` is for the dev shell only, where edits show without a rebuild.

## Rust/Python interop (PyO3 wheels)

crate2nix builds the `cdylib` of a PyO3 crate but makes no wheel, so assemble the wheel around the built library.
Every crate then stays its own derivation, and an edit to the bindings rebuilds that crate and the wheel only.
This example passes `crateConfig` and `featureUnification` too, so what "Rust (crate2nix)" says about releases holds for it.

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

- The metadata is written by hand, so add Python dependencies, entry points and Python source files to it.
- This was tried with a small PyO3 module, not with a large dependency graph or a crate that links C libraries.
- The checks in "Rust (crate2nix)" need the same flags for this member, or they fail to link on macOS: pass `crate: { extraRustcOpts = pyo3Flags crate; }` where that example passes `{ }`, and append `pyo3Flags crate` to the `extraRustcOpts` of its clippy import.
  The test check then runs Rust tests that do not call Python; test the Python side through the wheel.
- This wheel is for use inside Nix.
  For a release to PyPI use maturin, which writes the metadata and platform tags PyPI accepts.
- For a small dependency graph, nixpkgs' `rustPlatform.maturinBuildHook` with `cargoSetupHook` in a `buildPythonPackage` is simpler.
  It compiles the whole graph in one derivation, so any change under `src` compiles every dependency again, and it reuses nothing that crate2nix built.
  With `cargoDeps = rustPlatform.importCargoLock { lockFile = ../Cargo.lock; }`, each git dependency also needs an `outputHashes` entry.
- `nixpkgsPrebuilt` from pyproject-nix's hacks brings either package into a uv2nix package set without building it again.

## JavaScript and TypeScript (bun2nix)

The `bun2nix` command writes `bun.nix` from `bun.lock`; commit it.
The hook installs `node_modules` from it before the build phase.

```nix
let
  bun2nix = inputs.bun2nix.packages.${system}.default;
  check = name: command: pkgs.stdenv.mkDerivation {
    inherit name;
    src = lib.fileset.toSource {
      root = ../.;
      fileset = lib.fileset.unions [ ../src ../package.json ../bun.lock ../tsconfig.json ];
    };
    nativeBuildInputs = [ bun2nix.hook ];
    bunDeps = bun2nix.fetchBunDeps { bunNix = ../bun.nix; };
    buildPhase = command;
    dontUseBunCheck = true;
    installPhase = "touch $out";
  };
in
{
  checks.js-typecheck = check "tsc-check" "bun run tsc --noEmit";
  checks.js-test = check "vitest-check" "bun run vitest run";
}
```

Playwright's browsers must match the version of its npm package; `preferences-typescript-nodejs-development` has that constraint.

## `passthru.tests`

Keep a package's tests beside it in `passthru.tests`, and wire each into the checks, for example `checks.mypackage-unit = config.packages.mypackage.passthru.tests.unit;`.
Write the check's name as a literal, because names read from `passthru` force the package set (`SKILL.md`, "Key-set strictness").
