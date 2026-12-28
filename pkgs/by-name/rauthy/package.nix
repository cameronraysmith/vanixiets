# nixpkgs' rauthy at the version pin.json names. Delete this directory once
# nixpkgs has 0.38.5 or later. Until then a person moves the pin, no bot: at
# once for a security fault or a repair we need, otherwise once a month
# (modules/vm-tests/README.md, "rauthy"). Linux only, as its one user is; to try
# something on a Mac, nixpkgs' own 0.38.3 comes from its cache.
#
# update: nix run .#realize-pin -- rauthy <version>
# source: https://github.com/sebadob/rauthy
{
  lib,
  stdenv,
  path,
  callPackage,
  fetchFromGitHub,
  fetchNpmDeps,
  rust,
}:
let
  inherit
    ((import ../../../modules/lib/_pins.nix { inherit lib; }).load ./pin.json { name = "rauthy"; })
    pin
    pinPlan
    ;
  planned = (pinPlan pin.version).artifacts;
  inherit (pin.artifacts) src npmDeps;
  # Called by path: `rauthy` in this scope is this package.
  nixpkgsRauthy = callPackage (path + "/pkgs/by-name/ra/rauthy/package.nix") { };

  # The recipe's call for the tool that writes the passkey models' list. A
  # change of it has to be read before `cargoTool` may stand in its place.
  recipeTool = "cargo run --offline --locked --jobs \"$NIX_BUILD_CORES\" --profile dev --bin fido-mds-prep";
  cargoTool = "cargoTool fido-mds-prep";
  oldPreBuild =
    old:
    lib.throwIfNot (lib.length (lib.splitString recipeTool old.preBuild) == 2)
      "pkgs/by-name/rauthy: nixpkgs' recipe no longer builds fido-mds-prep with the line that package.nix replaces"
      (lib.replaceStrings [ recipeTool ] [ cargoTool ] old.preBuild);
in
if !stdenv.hostPlatform.isLinux then
  null
else
  nixpkgsRauthy.overrideAttrs (
    finalAttrs: old: {
      inherit (pin) version;

      src = fetchFromGitHub (
        planned.src.sourceBuild.fetchFromGitHub // { inherit (src.sourceBuild) hash; }
      );

      npmDeps = fetchNpmDeps {
        src = "${finalAttrs.src}/frontend";
        inherit (npmDeps.sourceBuild) hash;
      };

      cargoHash = src.sourceBuild.depsHash.cargo.hash;

      # Only the server; the recipe also installs the two tools below.
      cargoBuildFlags = [
        "--bin"
        "rauthy"
      ];

      # At most 6 at a time, because memory grows with the count and the gate
      # builds this beside evaluations.
      #
      # Unlike upstream's releases, no whole-program link, to shorten the build;
      # the pages' modules stay as upstream builds them.
      #
      # Two tools run during the build: one writes the translations, which since
      # 0.38.4 have to exist before what uses them compiles, the other the
      # passkey models' list. Both are called as cargoBuildHook calls cargo,
      # over the whole workspace, so that the server finds their dependencies
      # compiled; only Rauthy's own crates compile again, for the tools without
      # optimisation. Rauthy refuses a release build without the list, also of
      # the tool that writes it, hence the stand-in, which must not survive.
      preBuild = ''
        NIX_BUILD_CORES=$((NIX_BUILD_CORES > 6 ? 6 : NIX_BUILD_CORES))
        shorter=(CARGO_PROFILE_RELEASE_LTO=off CARGO_PROFILE_RELEASE_CODEGEN_UNITS=16)
        # By name: a rule for all others would also change what runs in the build.
        quick=()
        for crate in $(sed -n 's/^name = "\(rauthy[a-z0-9-]*\)"$/\1/p' src/*/Cargo.toml); do
          quick+=(--config "profile.release.package.$crate.opt-level=0")
        done
        # cargoTool <tool> [feature] [-- <argument>...]
        cargoTool() {
          local tool=$1 feature=()
          shift
          if [ $# -gt 0 ] && [ "$1" != -- ]; then
            feature=(--features "$1")
            shift
          fi
          [ $# = 0 ] || shift
          # Not `cargo run`, which takes the features of the tool's package alone.
          ${rust.envVars.setEnv} "''${shorter[@]}" CARGO_PROFILE_RELEASE_STRIP=false CARGO_TARGET_DIR=target \
            cargo build --workspace --bin "$tool" "''${feature[@]}" --offline --locked --profile release \
            --target ${stdenv.hostPlatform.rust.rustcTargetSpec} --jobs "$NIX_BUILD_CORES" "''${quick[@]}"
          target/${stdenv.hostPlatform.rust.cargoShortTarget}/release/"$tool" "$@"
        }
        # The server's build script writes the translations once more, for which
        # cargo would compile half of the dependencies a second time.
        substituteInPlace src/bin/Cargo.toml --replace-fail \
          'rauthy-i18n-prep = { path = "../i18n-prep" }' ""
        substituteInPlace src/bin/build.rs --replace-fail \
          'rauthy_i18n_prep::execute().unwrap();' ""
        sed -i '/^name = "rauthy"$/,/^$/{/^ "rauthy-i18n-prep",$/d}' Cargo.lock

        list=assets/fido_mds/dataset.bin
        mkdir -p assets/fido_mds
        echo stand-in > $list
        cargoTool rauthy-i18n-prep rauthy-i18n/__i18n-prep
        # The pages' modules are called with another linker setting, which would
        # make cargo compile the shared dependencies again.
        export CARGO_TARGET_DIR=$PWD/target/pages
      ''
      + oldPreBuild old
      + ''
        unset CARGO_TARGET_DIR
        [ "$(stat -c %s $list)" -gt 1000 ] || { echo "$list was not written" >&2; exit 1; }
        rm target/${stdenv.hostPlatform.rust.cargoShortTarget}/release/{fido-mds-prep,rauthy-i18n-prep}
        export "''${shorter[@]}"
      '';

      meta = old.meta // {
        platforms = lib.platforms.linux;
      };

      passthru = old.passthru // {
        inherit pin pinPlan;
      };
    }
  )
