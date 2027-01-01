# fleet-deploy-watch: the rollback watcher the fleet deployer starts on a
# target before it deploys (openspec change delegate-fleet-deploys, design
# D10). modules/system/fleet-deploy-watch.nix installs it on every deploy
# target and every host that takes releases, at
# /run/current-system/sw/bin/fleet-deploy-watch, and on darwin declares the
# launchd job `--arm` bootstraps into the system domain.
# launchctl is macOS's own /bin/launchctl. fleet-converge-gate arms it before
# comin deploys, and fleet-converge-health gives it its verdict.
{
  lib,
  writeShellApplication,
  coreutils,
  deploy-record-append,
  gnugrep,
  jq,
  nix,
}:
writeShellApplication {
  name = "fleet-deploy-watch";
  runtimeInputs = [
    coreutils
    deploy-record-append
    gnugrep
    jq
    nix
  ];
  # The script handles every error path itself (see its header).
  bashOptions = [ "nounset" ];
  text = builtins.readFile ./switching.sh + builtins.readFile ./fleet-deploy-watch.sh;
  passthru.switching = ./switching.sh;
  meta = {
    description = "Roll a host back to its previous system unless the deployment is confirmed in time";
    license = lib.licenses.asl20;
    mainProgram = "fleet-deploy-watch";
  };
}
