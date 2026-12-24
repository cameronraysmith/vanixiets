# fleet-converge-gate: decides when comin may deploy the pending generation on
# a converging host. Its configuration is rendered from
# flake.lib.fleetConvergence.gateConfigOf.
{
  lib,
  writers,
  makeWrapper,
  runCommand,
  symlinkJoin,
  deploy-record-append,
  fleet-converge-health,
  git,
  age,
  coreutils,
}:
let
  unwrapped = writers.writePython3Bin "fleet-converge-gate" {
    flakeIgnore = [ "E501" ];
  } (builtins.readFile ./fleet_converge_gate.py);
  # What the gate runs besides the host's own programs.
  tools = [
    git
    age
    coreutils
    deploy-record-append.held
  ];
  # The `waiting` values the gate's judge of the deploy record accepts. It takes
  # them from here; flake.lib.fleetConvergence reads them during evaluation.
  waitingValues = [
    "needs-push"
    "machine-key"
  ];
  # What finishes a confirmed release, shared with fleet-converge-health, and
  # the read of the running rollback watchers, shared with a deploy's wait.
  modules = runCommand "fleet-converge-gate-modules" { } ''
    mkdir $out
    cp ${fleet-converge-health.startUp}/start_up.py $out/
    cp ${../comin-idle-wait/comin_idle_wait.py} $out/comin_idle_wait.py
    echo ${lib.escapeShellArg "WAITING = ${builtins.toJSON waitingValues}"} >$out/waiting_values.py
  '';
in
symlinkJoin {
  name = "fleet-converge-gate";
  paths = [ unwrapped ];
  nativeBuildInputs = [ makeWrapper ];
  # comin, fleet-deploy-watch, nix-env, loginctl, systemctl, systemd-run, ioreg,
  # pmset, sysctl and vm_stat are the host's own and come from its PATH.
  postBuild = ''
    wrapProgram $out/bin/fleet-converge-gate \
      --prefix PYTHONPATH : ${modules} \
      --suffix PATH : ${lib.makeBinPath tools}
  '';
  passthru = { inherit modules tools waitingValues; };
  meta = {
    description = "Decide when a converging host may deploy its pending generation";
    license = lib.licenses.mit;
    mainProgram = "fleet-converge-gate";
  };
}
