# Building a Cargo workspace with crate2nix

Read this when setting up a Cargo workspace that Nix builds with crate2nix, or when its checks are slow or pass when they should fail.
It is for crate2nix 0.16.0 with nixpkgs 26.11 or later; an older crate2nix does not have these options.
The simplest complete set of checks is in the Rust section of `preferences-nix-checks-architecture`'s `references/derivation-patterns.md`.
This page says how to keep third-party crates cached, what the built-in checks do not notice, and what to add when a build is still slow.

## Set it up

Generate `Cargo.nix`, commit it, and leave it out of the formatter:

```bash
crate2nix generate --no-embed-lib --no-crate2nix-lib-default
```

With `--no-embed-lib` the file takes crate2nix's library from the flake input, and with it crate2nix's own builder, which the clippy and doctest checks need.
With the default, an embedded library, those checks stop the evaluation with an error until you pass `buildRustCrateForPkgs`.

```nix
# rust.nix (flake-parts module, next to Cargo.nix)
{ inputs, ... }:
{
  imports = [ inputs.crate2nix.flakeModules.default ];

  perSystem =
    { config, pkgs, lib, ... }:
    let
      cargoNix = config.crate2nix.cargoNixResult;
    in
    {
      crate2nix = {
        cargoNix = ./Cargo.nix;
        checks.enable = true;
        upToDateCheck.enable = true;
        config = {
          # Profiles, `[lints]`, one feature set for the workspace, and tests.
          baseConfig = "0.16";
          # Lints then share their dependencies with the tests.
          cargoProfile = "dev";
          # Otherwise rustc runs dsymutil after every link on macOS.
          # Name every profile that the checks use, if you choose another one.
          cargoProfiles = lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin (
            lib.genAttrs [ "dev" "test" ] (_: { split-debuginfo = "unpacked"; })
          );
          toolchain = {
            file = ./rust-toolchain.toml;
            rustOverlay = inputs.rust-overlay;
          };
          # Editing a member's documentation rebuilds no code.
          localCratesFileset =
            { src, ... }@crate:
            lib.fileset.difference
              (cargoNix.defaultLocalCratesFileset crate)
              (lib.fileset.fileFilter (file: file.hasExt "md") src);
          localCrates = {
            checks = {
              clippy.enable = true;
              clippy.tests = true;
              doctests.enable = true;
              fmt.enable = true;
            };
          };
        };
      };

      packages.example = cargoNix.workspaceMembers.example-cli.build.override {
        cargoProfile = "release";
      };
    };
}
```

- **`baseConfig = "0.16"`** builds with cargo's profiles and their defaults, applies the `[lints]` of `Cargo.toml` and `.cargo/config.toml`, and enables the `tests` check.
  It resolves features once for the workspace, so no dependency is built once per member; in return each member is compiled with the union of the features that all members need, and crates whose features conflict can fail.
- **`cargoProfile = "dev"`** makes every plain `build` a development build, so give each package you ship `cargoProfile = "release"` as above.
- **`toolchain`** needs the `clippy` and `rustfmt` components in `rust-toolchain.toml`.
  Without this option the crates build with nixpkgs' toolchain, and nothing warns you.
- **The Markdown filter** is safe only while no member reads a Markdown file at compile time, as `include_str!("../README.md")` does.

Use cargo in the development shell while editing, because Nix compiles a changed crate from the start; run the flake checks before publishing.

## Keep third-party crates cached

Each crate is a derivation of its own, and a third-party one reads nothing from the repository.
What rebuilds them is a setting that reaches them:

| Change | Third-party crates |
|---|---|
| a source file of a member | none rebuilt |
| `localCrates.*`, `crates.<member>.*`, or `cargoProfiles.<profile>.package.<member>` | none rebuilt |
| `allCrates.*`, or a setting for a whole profile, such as `cargoProfiles.dev.debug` | all rebuilt, once |
| the toolchain, nixpkgs, or crate2nix's builder | all rebuilt, once |
| a version in `Cargo.lock`, or a setting for one dependency | that crate and those above it |
| a feature that one member turns on | that crate and those above it, for all members |

Count the sets of dependencies you build, because each profile adds a whole one:

- With `cargoProfile = "dev"`, tests and lints share one set, and release packages add a second.
- Without it, `clippy` uses the `release` profile and the tests use `test`, so the checks alone need two sets.
- A change to `cargoProfiles.dev` alone separates `dev` from `test` in the same way; change both.

A second import of `Cargo.nix`, or `.build.override { cargoProfile = …; }`, costs evaluation but no build of its own: the same settings give the same derivations.

After changing the Nix code, list the third-party derivations before and after and compare them:

```bash
nix-store -qR "$(nix path-info --derivation .#checks.<system>.<member>-tests)" | grep -- '-rust_'
```

A binary cache should serve them to a second machine of the same system; this was not tested.
Without a cache, garbage collection deletes the compiled crates and the full cost returns.

## What the built-in checks do not notice

These pass although something is wrong, so rule them out when you set up the checks:

- **Warnings, after `checks.clippy.args` was set.** Your list replaces the default `[ "-Dwarnings" ]`; repeat it in yours.
- **The workspace's `[lints]`, without `lints = "cargo"`.** The base config sets it for local crates.
- **A `clippy.toml` in the workspace root.** A member's source does not contain it. Point the members to it:

  ```nix
  localCrates.env.CLIPPY_CONF_DIR = lib.fileset.toSource { root = ./.; fileset = ./clippy.toml; };
  ```

- **Lints in test code, without `clippy.tests = true`**, and lints in build scripts, always.
- **An integration test outside `tests/`.** A `[[test]]` whose `path` is elsewhere is never built.
- **A test with `harness = false`.** It is compiled as an ordinary test, so its `main` does not run and it reports 0 tests.
- **A test file that a source filter left out.** `tests` runs what remains, or nothing at all; `testTargets` fails for the missing file.
- **Lints and formatting judged by another toolchain.** Without `toolchain`, they come from nixpkgs' version instead of the one in `rust-toolchain.toml`; set it as [above](#set-it-up).
- **A feature that only another member turns on.** With one feature set for the workspace, a member that uses such a feature passes every check, and fails for whoever builds it alone, with cargo in its own directory or as a published crate.
  Build each member that is meant to stand alone, and its tests, once more with its own features.
  This belongs inside the same `perSystem`, because `config.crate2nix.config` exists only there:

  ```nix
  checks =
    let
      alone =
        (pkgs.callPackage ./Cargo.nix {
          crate2nixLib = inputs.crate2nix.lib;
          crate2nixConfig = [
            config.crate2nix.config
            { featureUnification = "package"; }
          ];
        }).workspaceMembers.example-core;
    in
    {
      example-core-alone = alone.build;
      example-core-alone-tests = alone.checks.tests;
    };
  ```

  Keep both: the build does not see a feature that only a test borrows, and the member's own development dependencies can hide from the tests what its library lacks.
  Dependencies whose features differ are then built a second time.

`derivation-patterns.md` says how to prove that the clippy checks can fail.

## Choose how tests run

- **`tests`**, from the base config, runs all test executables of a member in one derivation.
- **`checks.testTargets.enable = true`** with `checks.tests.enable = false` gives each test executable its own derivation, from the same test build.
  Use it when one slow or failing target should not repeat the others, or when sources are filtered.
- **cargo-nextest** can run the executables of `testBuildOnly`, but crate2nix has no support for it: you write its `--binaries-metadata` document from `tests.json` yourself, and the settings under `test.run` do not apply.
  It is worth that only for a process per test, timeouts or retries.

Tests are compiled once to run and checked once more for lint.
The lint pass generates no code, so do not merge the two: with a merged build, a lint error also keeps the tests from running.

## When a build is still slow

Measure first: `nix build --log-format internal-json -v` writes an event for each build and phase, to which you add the arrival time.
Discard a run during which anything else was built.
What remains after the settings above is mostly a chain, in which each member waits for the library below it; fewer layers of members shorten it.

The two times below are from one Mac, one run each, on a workspace with several hundred third-party crates, with crate2nix at commit `9dbade9`, before 0.16.0.
They show where time goes, not what you will gain.

**Linking on macOS.** `split-debuginfo=unpacked` took a rebuild after a one-line edit from 183 to 127 seconds.
It costs the checks nothing: a backtrace names your functions without their lines either way, because the test build does not keep the `.dSYM` directories.
Set it for the profiles of the checks only, as above, because a program you ship would lose its `.dSYM` too.
A release build has no debug information by default, so this matters only once you turn it on.
Its backtraces then still lack your line numbers until you also set `dontStrip = true` with `overrideAttrs`, because nixpkgs strips the `.dSYM` as well.

**The configure phase on macOS.** For each transitive dependency, crate2nix starts two `ln` processes, and up to two `cat` processes where the dependency has link flags.
Doing this inside bash took the same rebuild from 117 to 43 seconds; two smaller settings, of about 5 seconds each, had come between the two measurements.
Add it only when the members' configure phase takes seconds, by listing this file under `imports` in `crate2nix.config`:

```nix
# configure-hooks.nix
{
  localCrates = {
    preConfigure = ''
      if [[ -e "''${BASH%/bin/*}/lib/bash/ln" ]]; then
        enable -f "''${BASH%/bin/*}/lib/bash/ln" ln
        ln() {
          if [[ "$1 $2" == "-s -f" ]]; then builtin ln "$@"; else env ln "$@"; fi
        }
      fi
      cat() {
        local lines
        if [[ $# == 1 && -f $1 ]]; then
          mapfile lines < "$1" && printf '%s' "''${lines[@]}"
        else
          env cat "$@"
        fi
      }
    '';
    postConfigure = ''
      unset -f cat
      if [[ $(type -t ln) == function ]]; then
        unset -f ln
        enable -d ln
      fi
    '';
  };
}
```

The functions handle `ln -s -f <files> <directory>` and `cat <file>` on text files, and pass every other call to the program.
`cat` would damage a binary file; in 0.16.0 the phase reads only text this way.
After a crate2nix update, look at `nix/build-rust-crate/vendored/configure-crate.nix`: remove the hooks when it no longer starts these processes, or when it reads a binary file with `cat`.
This check, inside `perSystem`, fails when the calls change:

```nix
checks.configure-calls = pkgs.runCommand "configure-calls" { } ''
  grep -wE 'ln|cat' ${inputs.crate2nix}/nix/build-rust-crate/vendored/configure-crate.nix \
    | sed 's/^ *//' | diff ${./configure-calls.txt} -
  touch $out
'';
```

Write `configure-calls.txt` with the same `grep` and `sed`; for 0.16.0 it has two `ln` and three `cat` lines.
When the check fails, compare the new calls with what the functions handle before you record them.
Removing the hooks is always safe.

## What this was tried with

Everything here was tried with crate2nix 0.16.0 and the nixpkgs revision it locks, in a workspace of three members and 31 third-party crates, on aarch64-darwin without a sandbox and on x86_64-linux in the Nix sandbox.
Only what concerns macOS alone, such as `split-debuginfo`, was built on the Mac only.

- **Built:** every Nix fragment, and each case under "What the built-in checks do not notice".
- **Compared as derivations:** the table, except for a new nixpkgs, a new crate2nix and a changed version in `Cargo.lock`, which follow from how the derivations are made.
- **Only read,** in crate2nix's sources and documentation: that `.cargo/config.toml` is applied, what conflicting features do, and that `test.run` does not reach nextest.
- **The configure hooks** left the same links as the programs they replace, and `cat` gave the same text in a separate script.
  Their gain in a build was not measured again with 0.16.0.
