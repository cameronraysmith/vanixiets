# fleet-converge-gate: decides when comin may deploy the pending generation on
# a converging host (openspec change converge-fleet-to-main-by-pull, design
# D5, D6, D7, D9, D11, D13, D15). Its configuration is rendered from
# flake.lib.fleetConvergence.gateConfigOf. checks.x86_64-linux.fleet-converge-gate
# runs its decision over fixtures.
{
  lib,
  writers,
  makeWrapper,
  symlinkJoin,
  git,
  coreutils,
}:
let
  unwrapped = writers.writePython3Bin "fleet-converge-gate" {
    flakeIgnore = [ "E501" ];
  } (builtins.readFile ./fleet_converge_gate.py);
in
symlinkJoin {
  name = "fleet-converge-gate";
  paths = [ unwrapped ];
  nativeBuildInputs = [ makeWrapper ];
  # comin, fleet-deploy-watch, deploy-record-append, loginctl, systemd-run,
  # ioreg, pmset, sysctl and vm_stat are the host's own and come from its PATH.
  postBuild = ''
    wrapProgram $out/bin/fleet-converge-gate \
      --suffix PATH : ${
        lib.makeBinPath [
          git
          coreutils
        ]
      }
  '';
  meta = {
    description = "Decide when a converging host may deploy its pending generation";
    license = lib.licenses.mit;
    mainProgram = "fleet-converge-gate";
  };
}
