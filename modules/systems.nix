{
  config,
  inputs,
  lib,
  ...
}:
let
  # The systems the pull-request gate builds. nixbot evaluates and builds
  # these (modules/nixos/nixbot.nix) and the size rule classes their checks
  # (checks/test-sizes.nix, checks/test-size-classes.nix). The flake
  # publishes `checks` for them alone: every other system's perSystem
  # checks stay unpublished, so no check set exists that nothing builds.
  gatedSystems = [
    "x86_64-linux"
    "aarch64-darwin"
  ];
in
{
  systems = import inputs.systems;

  flake.lib.gatedSystems = gatedSystems;

  # mkForce replaces every other definition of flake.checks, flake-parts'
  # own included, so a check defined directly under flake.checks by any
  # module is dropped; checks belong under perSystem.
  flake.checks = lib.mkForce (lib.genAttrs gatedSystems (system: config.allSystems.${system}.checks));
}
