# k3d-full.nix - Local-k3d lifecycle: down, up, deploy, or all three in order.
#
# The `k3d up`, `k3d down` and `k3d deploy` recipes run its subcommands. Stock
# pkgs.nix builds the cluster config ctlptl reads (checks/deploy-stock-nix.nix);
# k3d and docker, which ctlptl drives, come from the invoking dev shell's PATH
# (writeShellApplication prepends runtimeInputs to $PATH without stripping it).
{ ... }:
{
  perSystem =
    {
      pkgs,
      lib,
      config,
      ...
    }:
    {
      apps.k3d-full = {
        type = "app";
        program = lib.getExe (
          pkgs.writeShellApplication {
            name = "k3d-full";
            runtimeInputs = [
              pkgs.bash
              pkgs.coreutils
              pkgs.ctlptl
              pkgs.git
              config.packages.vanixiets-root
              pkgs.kubectl
              pkgs.nix
            ];
            text = builtins.readFile ./k3d-full.sh;
          }
        );
      };
    };
}
