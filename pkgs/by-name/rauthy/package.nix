# nixpkgs' rauthy at the version pin.json names. Delete this directory once
# nixpkgs has 0.38.5 or later. Until then a person moves the pin, no bot: at
# once for a security fault or a repair we need, otherwise once a month
# (modules/README.md, "rauthy"). Linux only, as its one user is; to try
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
}:
let
  inherit ((import ../../../lib/pins.nix { inherit lib; }).load ./pin.json { name = "rauthy"; })
    pin
    pinPlan
    ;
  planned = (pinPlan pin.version).artifacts;
  inherit (pin.artifacts) src npmDeps;
  # Called by path: `rauthy` in this scope is this package.
  nixpkgsRauthy = callPackage (path + "/pkgs/by-name/ra/rauthy/package.nix") { };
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

      # Since 0.38.4 the translations have to be written before anything that
      # uses them compiles, a step nixpkgs' 0.38.3 does not have.
      #
      # At most 4 at a time, because memory grows with the count and the gate
      # builds this beside evaluations.
      #
      # Unlike upstream's releases, no whole-program link, to shorten the build.
      # The pages' modules are built before the two exports and stay as upstream
      # builds them.
      preBuild = ''
        NIX_BUILD_CORES=$((NIX_BUILD_CORES > 4 ? 4 : NIX_BUILD_CORES))
        cargo run --offline --locked --jobs "$NIX_BUILD_CORES" \
          --package rauthy-i18n-prep --features rauthy-i18n/__i18n-prep
      ''
      + old.preBuild
      + ''
        export CARGO_PROFILE_RELEASE_LTO=off CARGO_PROFILE_RELEASE_CODEGEN_UNITS=16
      '';

      meta = old.meta // {
        platforms = lib.platforms.linux;
      };

      passthru = old.passthru // {
        inherit pin pinPlan;
      };
    }
  )
