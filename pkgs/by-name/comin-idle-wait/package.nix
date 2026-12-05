# comin-idle-wait: the one read of whether comin on a host is idle, shared by
# the fleet deployer's comin wait (pkgs/by-name/fleet-deploy-request) and the
# hand deploy's (pkgs/by-name/clan-update-ask). It runs where its caller runs
# and reads the host through the command it is given.
{
  lib,
  writers,
}:
(writers.writePython3Bin "comin-idle-wait" {
  flakeIgnore = [ "E501" ];
} (builtins.readFile ./comin_idle_wait.py)).overrideAttrs
  {
    meta = {
      description = "Wait until comin on a host has no evaluation, build or deployment in progress";
      license = lib.licenses.mit;
      mainProgram = "comin-idle-wait";
    };
  }
