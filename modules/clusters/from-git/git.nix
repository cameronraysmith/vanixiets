# packages.<system>.cluster-<name>-files: the cluster's manifests, in `git/` what
# its repository holds, but for its encrypted Secrets. The package check builds
# it, so a rendering that fails is seen before Flux meets it.
{ config, ... }:
let
  inherit (config) flake;
  name = baseNameOf ./.;
in
{
  perSystem =
    {
      fleetPkgs,
      lib,
      system,
      ...
    }:
    {
      packages = lib.optionalAttrs (system == "x86_64-linux") {
        "cluster-${name}-files" =
          (flake.lib.evalCluster {
            pkgs = fleetPkgs;
            modules = [
              flake.modules.kubernetes."clusters/${name}"
              # A host names the repository; here nothing reads it.
              { git.url = "https://git.example.invalid/fleet.git"; }
            ];
          }).rendered;
      };
    };
}
