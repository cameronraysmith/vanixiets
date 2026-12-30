# fleet-converge-health: comin's post-deployment command on a converging
# host (modules/system/fleet-convergence.nix). Its configuration is rendered
# from flake.lib.fleetConvergence.healthConfigOf. comin, fleet-deploy-watch,
# deploy-record-append, nix-env, systemctl and launchctl come from the PATH of
# comin's unit or job. passthru.startUp is the directory of start_up.py, the
# module that finishes a confirmed release, which fleet-converge-gate imports
# too. passthru.signers is fleet-converge-signers, the module's unit
# or job that restarts comin when what it started with changed; comin,
# systemctl and launchctl come from its PATH likewise.
{
  lib,
  writers,
  makeWrapper,
  runCommand,
  symlinkJoin,
  writeShellApplication,
  coreutils,
  flock,
  git,
  gnugrep,
  jq,
}:
let
  flakeIgnore = [ "E501" ];
  startUp = runCommand "fleet-converge-start-up-module" { } ''
    mkdir $out
    cp ${
      writers.writePython3 "start_up.py" { inherit flakeIgnore; } (builtins.readFile ./start_up.py)
    } $out/start_up.py
  '';
in
symlinkJoin {
  name = "fleet-converge-health";
  paths = [
    (writers.writePython3Bin "fleet-converge-health" { inherit flakeIgnore; } (
      builtins.readFile ./fleet_converge_health.py
    ))
  ];
  nativeBuildInputs = [ makeWrapper ];
  # Python would write its compiled modules beside them, into the store, which
  # on a Mac is writable for root; nix then takes that path for damaged.
  postBuild = ''
    wrapProgram $out/bin/fleet-converge-health \
      --prefix PYTHONPATH : ${startUp} \
      --set PYTHONDONTWRITEBYTECODE 1 \
      --suffix PATH : ${lib.makeBinPath [ git ]}
  '';
  passthru = {
    inherit startUp;
    signers = writeShellApplication {
      name = "fleet-converge-signers";
      runtimeInputs = [
        coreutils
        flock
        gnugrep
        jq
      ];
      text =
        builtins.readFile ../fleet-deploy-watch/switching.sh
        + builtins.readFile ./fleet-converge-signers.sh;
      meta = {
        description = "Restart comin, once it deploys nothing, when the activated system starts it with something else";
        license = lib.licenses.mit;
        mainProgram = "fleet-converge-signers";
      };
    };
  };
  meta = {
    description = "Confirm or reject a converging host's new generation by the fleet deployer's health check";
    license = lib.licenses.mit;
    mainProgram = "fleet-converge-health";
  };
}
