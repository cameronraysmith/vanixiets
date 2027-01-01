# comin-idle-wait: the one read of whether a host's rollback watcher has ended,
# its comin is idle and no switch-to-configuration runs there, shared by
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
      description = "Wait until comin on a host has nothing in progress and no rollback watcher or switch runs there";
      license = lib.licenses.asl20;
      mainProgram = "comin-idle-wait";
    };
  }
