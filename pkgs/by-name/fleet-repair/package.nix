# fleet-repair: the fleet deployer's activation, run by a person from a clone on
# their disk. It imports fleet-deploy-request's program, whose steps on the
# server it runs. checks.x86_64-linux.fleet-deploy-request runs it.
{
  lib,
  writers,
  makeWrapper,
  symlinkJoin,
  git,
  nixVersions,
  coreutils,
  comin-idle-wait,
  fleet-deploy-request,
}:
let
  unwrapped = writers.writePython3Bin "fleet-repair" {
    flakeIgnore = [ "E501" ];
  } (builtins.readFile ./fleet_repair.py);
in
symlinkJoin {
  name = "fleet-repair";
  paths = [ unwrapped ];
  nativeBuildInputs = [ makeWrapper ];
  # ssh is the host's own: macOS Local Network privacy can refuse a
  # Nix-built one an address in the local network, but never /usr/bin/ssh.
  postBuild = ''
    wrapProgram $out/bin/fleet-repair \
      --prefix PYTHONPATH : ${fleet-deploy-request.modules} \
      --prefix PATH : ${
        lib.makeBinPath [
          git
          nixVersions.nix_2_35
          coreutils
          comin-idle-wait
        ]
      }
  '';
  meta = {
    description = "Put a commit from a clone on this disk on one NixOS server, returning it when it is worse than before";
    license = lib.licenses.asl20;
    mainProgram = "fleet-repair";
  };
}
