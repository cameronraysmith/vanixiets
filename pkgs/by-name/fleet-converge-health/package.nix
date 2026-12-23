# fleet-converge-health: comin's post-deployment command on a converging
# host (modules/system/fleet-convergence.nix). Its configuration is rendered
# from flake.lib.fleetConvergence.healthConfigOf. comin, fleet-deploy-watch,
# deploy-record-append, systemctl and launchctl come from the PATH of comin's
# unit or job. passthru.signers is fleet-converge-signers, the module's unit
# or job that restarts comin when its allowed-signers list changed; comin,
# systemctl and launchctl come from its PATH likewise.
{
  lib,
  writers,
  writeShellApplication,
  coreutils,
  flock,
  gnugrep,
  gnused,
  jq,
}:
(writers.writePython3Bin "fleet-converge-health" {
  flakeIgnore = [ "E501" ];
} (builtins.readFile ./fleet_converge_health.py)).overrideAttrs
  {
    passthru.signers = writeShellApplication {
      name = "fleet-converge-signers";
      runtimeInputs = [
        coreutils
        flock
        gnugrep
        gnused
        jq
      ];
      text = builtins.readFile ./fleet-converge-signers.sh;
      meta = {
        description = "Restart comin, once it deploys nothing, when it read another allowed-signers list than the activated system's";
        license = lib.licenses.mit;
        mainProgram = "fleet-converge-signers";
      };
    };
    meta = {
      description = "Confirm or reject a converging host's new generation by the fleet deployer's health check";
      license = lib.licenses.mit;
      mainProgram = "fleet-converge-health";
    };
  }
