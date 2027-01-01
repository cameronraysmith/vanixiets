# fleet-deploy-request: the forced command of the deployer account on
# cinnabar (openspec change delegate-fleet-deploys, design D1-D12). The
# NixOS module modules/nixos/fleet-deployer.nix wraps it with clan on PATH
# and FLEET_DEPLOY_CONFIG, rendered from flake.lib.fleetDeployer.requestConfig.
# checks.x86_64-linux.fleet-deploy-request runs its parser over fixtures.
{
  lib,
  writers,
  makeWrapper,
  symlinkJoin,
  runCommand,
  git,
  openssh,
  nix,
  coreutils,
  comin-idle-wait,
  advance-deploy,
}:
let
  unwrapped = writers.writePython3Bin "fleet-deploy-request" {
    flakeIgnore = [ "E501" ];
  } (builtins.readFile ./fleet_deploy_request.py);
  # What fleet-repair imports, whose steps on the server are this program's.
  modules = runCommand "fleet-deploy-request-modules" { } ''
    mkdir $out
    cp ${./fleet_deploy_request.py} $out/fleet_deploy_request.py
    cp ${advance-deploy.branchModule}/deploy_branch.py $out/
  '';
in
symlinkJoin {
  name = "fleet-deploy-request";
  paths = [ unwrapped ];
  nativeBuildInputs = [ makeWrapper ];
  postBuild = ''
    install -Dm444 ${./notice.jq} $out/share/fleet-deploy-request/notice.jq
    wrapProgram $out/bin/fleet-deploy-request \
      --prefix PYTHONPATH : ${advance-deploy.branchModule} \
      --prefix PATH : ${
        lib.makeBinPath [
          git
          openssh
          nix
          coreutils
          comin-idle-wait
        ]
      }
  '';
  passthru = { inherit modules; };
  meta = {
    description = "Forced command of the fleet deployer: deploy a merged commit to one allowed host";
    license = lib.licenses.asl20;
    mainProgram = "fleet-deploy-request";
  };
}
