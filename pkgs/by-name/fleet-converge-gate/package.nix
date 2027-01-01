# fleet-converge-gate: decides when comin may deploy the pending generation on
# a converging host. Its configuration is rendered from
# flake.lib.fleetConvergence.gateConfigOf.
{
  lib,
  inputs,
  writers,
  makeWrapper,
  runCommand,
  symlinkJoin,
  deploy-record-append,
  fleet-converge-health,
  git,
  age,
  coreutils,
  grpcurl,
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
    grpcurl
    deploy-record-append.held
  ];
  # The `waiting` values the gate's judge of the deploy record accepts. It takes
  # them from here; flake.lib.fleetConvergence reads them during evaluation.
  waitingValues = [
    "needs-push"
    "machine-key"
  ];
  # comin's interface, for the call that confirms one named generation, which
  # comin's own command does not take. The build fails when comin's pin no
  # longer has the call.
  cominApi = runCommand "comin-api" { nativeBuildInputs = [ grpcurl ]; } ''
    mkdir $out
    cp ${inputs.comin}/pkg/protobuf/services.proto $out/
    describe() { grpcurl -import-path $out -proto services.proto describe "$1"; }
    describe protobuf.Comin.Confirm | grep -F '.protobuf.ConfirmRequest'
    describe protobuf.ConfirmRequest >request
    grep -F 'string generationUuid =' request
    grep -F 'string for =' request
    # An empty id clears a confirmation only while comin's confirmer stores
    # whatever id it is given and takes none that is empty.
    confirmer=${inputs.comin}/internal/manager/confirmer.go
    sed -n '/case "confirm":/,/case "cancel":/p' "$confirmer" | grep -F 'c.state.Confirmed = command.uuid'
    grep -F 'c.state.Confirmed != "" && c.state.Confirmed == c.state.Submitted' "$confirmer"
  '';
  # What finishes a confirmed release, shared with fleet-converge-health, and
  # the read of the running rollback watchers, shared with a deploy's wait.
  modules = runCommand "fleet-converge-gate-modules" { } ''
    mkdir $out
    cp ${fleet-converge-health.startUp}/start_up.py $out/
    cp ${../comin-idle-wait/comin_idle_wait.py} $out/comin_idle_wait.py
    echo ${lib.escapeShellArg "WAITING = ${builtins.toJSON waitingValues}"} >$out/waiting_values.py
    echo ${lib.escapeShellArg "COMIN_API = ${builtins.toJSON "${cominApi}"}"} >$out/comin_api.py
  '';
in
symlinkJoin {
  name = "fleet-converge-gate";
  paths = [ unwrapped ];
  nativeBuildInputs = [ makeWrapper ];
  # comin, fleet-deploy-watch, nix-env, loginctl, systemctl, systemd-run, ioreg,
  # pmset, sysctl and vm_stat are the host's own and come from its PATH.
  #
  # Python would write its compiled modules beside them, into the store, which
  # on a Mac is writable for root; nix then takes that path for damaged.
  postBuild = ''
    wrapProgram $out/bin/fleet-converge-gate \
      --prefix PYTHONPATH : ${modules} \
      --set PYTHONDONTWRITEBYTECODE 1 \
      --suffix PATH : ${lib.makeBinPath tools}
  '';
  passthru = { inherit modules tools waitingValues; };
  meta = {
    description = "Decide when a converging host may deploy its pending generation";
    license = lib.licenses.asl20;
    mainProgram = "fleet-converge-gate";
  };
}
