# k3d-bootstrap-secrets.nix - Bootstrap sops-age-key into a running k3d cluster.
#
# Idempotent: second invocation leaves the secret byte-identical.
{ config, ... }:
{
  perSystem =
    { pkgs, lib, ... }:
    {
      apps.k3d-bootstrap-secrets = {
        type = "app";
        program = lib.getExe (
          pkgs.writeShellApplication {
            name = "k3d-bootstrap-secrets";
            runtimeInputs = [
              pkgs.age
              pkgs.bash
              pkgs.coreutils
              pkgs.kubectl
            ];
            runtimeEnv.K3D_SOPS_RECIPIENT = config.flake.secretRotation.readerKeys.k3d-local.recipient;
            text = builtins.readFile ./k3d-bootstrap-secrets.sh;
          }
        );
      };
    };
}
