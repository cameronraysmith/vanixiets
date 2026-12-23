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

crate2nix generates `Cargo.nix`, in which every crate is a derivation of its own, so a member's build, tests and lints share their dependencies.
Commit the file, leave it out of the formatter, and regenerate it whenever `Cargo.lock` or a `Cargo.toml` changes:

```bash
crate2nix generate --no-embed-lib --no-crate2nix-lib-default
```

The examples are for crate2nix 0.16.0 with nixpkgs 26.11 or later; an older crate2nix does not have these options.
Without `--no-embed-lib`, the clippy checks stop the evaluation until you pass crate2nix's `buildRustCrateForPkgs`.

```nix
# checks/rust.nix (flake-parts module)
{ inputs, ... }:
{
  imports = [ inputs.crate2nix.flakeModules.default ];

  perSystem.crate2nix = {
    cargoNix = ../Cargo.nix;
    checks.enable = true;
    # Fails when Cargo.nix is not what `crate2nix generate` writes now.
    upToDateCheck.enable = true;
    config = {
      # cargo's profiles, `[lints]` of Cargo.toml, one feature set for the
      # workspace, and a test check for each member.
      baseConfig = "0.16";
      # Lints then share their dependencies with the tests.
      cargoProfile = "dev";
      # `tests` lints the test code too.
      localCrates.checks.clippy = {
        enable = true;
        tests = true;
      };
    };
  };
}
```

This gives the checks `<member>-tests`, `<member>-clippy`, `<member>-clippyTests` and `cargo-nix-up-to-date`; `doctests`, `fmt` and others are enabled the same way.
The packages are in `config.crate2nix.cargoNixResult.workspaceMembers.<member>.build`; with this profile, build what you ship with `.override { cargoProfile = "release"; }`.

- **`Cargo.nix` is current.** `cargo-nix-up-to-date` repeats the command in the file's header inside the sandbox and compares the results.
  It needs a committed `Cargo.lock`.
- **With a git dependency in `Cargo.lock`, leave `upToDateCheck` off.** Its evaluation then uses import-from-derivation, which `preferences-nix-development` forbids; under `allow-import-from-derivation = false` it fails with an error that names that option.
  Compare the names and versions in `Cargo.lock` with those in `Cargo.nix` instead, and fail when the check parses no packages at all.
  That misses a changed feature, binary or edition.
- **Clippy can fail.** A clippy check that stops linting still passes, so prove it with a deliberate lint error in a library, one in a binary and one in a test, when you write it and after each crate2nix update.
  Setting `checks.clippy.args` replaces the default `-Dwarnings`, after which warnings pass.
  An error fails only the lint checks of its own member, not those of the members that depend on it.
- **A custom toolchain** goes in through the option `toolchain` of `config`.
- **An edit** rebuilds the member and the members above it.
  Every file in a member's directory counts, its README included; `localCratesFileset` narrows that.

`preferences-nix-development`, `references/crate2nix-workspaces.md`, has what the built-in checks do not notice and how to make them fast; read it when setting up a workspace too.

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

```nix
# checks/python.nix (flake-parts module), beside checks/rust.nix.
# The bindings are the workspace member `py`, with `[lib] name = "example"`,
# `crate-type = ["cdylib"]` and pyo3's features `extension-module` and `abi3-py311`.
{ ... }:
{
  perSystem =
    { config, pkgs, lib, ... }:
    let
      inherit (pkgs.stdenv.hostPlatform) system isDarwin extensions;
      bindings =
        (config.crate2nix.cargoNixResult.workspaceMembers.py.build.override {
          cargoProfile = "release";
        }).lib;
      platformTags = {
        aarch64-darwin = "macosx_11_0_arm64";
        x86_64-linux = "linux_x86_64";
      };
      tag = "cp311-abi3-${platformTags.${system} or (throw "no wheel platform tag for ${system}")}";
    in
    {
      # Python's symbols come from the interpreter that loads the module, so on
      # macOS the linker must accept them as undefined.
      crate2nix.config.crates.py.extraRustcOpts = lib.optionals isDarwin [
        "-C" "link-arg=-undefined"
        "-C" "link-arg=dynamic_lookup"
      ];

      packages.python-example = pkgs.python3Packages.buildPythonPackage {
        pname = "example";
        version = "0.1.0";
        format = "wheel";
        src = pkgs.runCommand "example-0.1.0-${tag}.whl" { nativeBuildInputs = [ pkgs.python3Packages.wheel ]; } ''
          mkdir -p out tree/example-0.1.0.dist-info
          cp ${bindings}/lib/libexample${extensions.sharedLibrary} tree/example.abi3.so
          printf 'Metadata-Version: 2.1\nName: example\nVersion: 0.1.0\n' > tree/example-0.1.0.dist-info/METADATA
          printf 'Wheel-Version: 1.0\nGenerator: nix\nRoot-Is-Purelib: false\nTag: ${tag}\n' > tree/example-0.1.0.dist-info/WHEEL
          wheel pack tree --dest-dir out
          cp out/*.whl $out
        '';
        pythonImportsCheck = [ "example" ];
      };
    };
}
```

- The metadata is written by hand, so add Python dependencies, entry points and Python source files to it.
- This was tried with a small PyO3 module, not with a large dependency graph or a crate that links C libraries.
- The linker flags are part of `crate2nix.config`, so the checks of "Rust (crate2nix)" get them too; without them the member's tests fail to link on macOS.
  The test check runs Rust tests that do not call Python; test the Python side through the wheel.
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
