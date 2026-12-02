# fleet-converge-health: comin's post-deployment command on a converging
# host (modules/system/fleet-convergence.nix). Its configuration is rendered
# from flake.lib.fleetConvergence.healthConfigOf. comin, fleet-deploy-watch,
# deploy-record-append, systemctl and launchctl come from the PATH of comin's
# unit or job.
{
  lib,
  writers,
}:
(writers.writePython3Bin "fleet-converge-health" {
  flakeIgnore = [ "E501" ];
} (builtins.readFile ./fleet_converge_health.py)).overrideAttrs
  {
    meta = {
      description = "Confirm or reject a converging host's new generation by the fleet deployer's health check";
      license = lib.licenses.mit;
      mainProgram = "fleet-converge-health";
    };
  }
