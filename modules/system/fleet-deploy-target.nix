# Deploy targets of the fleet deployer (openspec change
# delegate-fleet-deploys, design D3, D8, D10). Imported by every NixOS and
# darwin base; acts only on a machine in flake.lib.fleetDeployer.targets.
#
# - Enables the rollback watcher the deployer starts before each deploy
#   (modules/system/fleet-deploy-watch.nix).
# - Once the deployer's keys are committed (flake.lib.fleetDeployer.keys is
#   not null), adds one line per declared SSH key (keys.ssh.current, and
#   keys.ssh.previous while it is set) to the deploy account's authorized
#   keys. The deploy account is root on NixOS and
#   flake.lib.hosts.<name>.deployUser on darwin. Each line is restricted to
#   the deployer's addresses, and on the deployer host also to loopback.
#
# The deployer reads none of a target's secrets: a deploy uploads nothing,
# and checks.x86_64-linux.sops-correspondence fails on any secret that names
# the sops group fleet-deployers or the deployer's age key.
#
# flake.lib.fleetDeployer.failures, asserted by modules/checks/machines.nix,
# fails, among others:
# - a target whose deploy account lacks exactly those lines;
# - a machine that is not a target and whose accounts carry one of the keys;
# - a darwin target whose watcher job is not a root job in the system domain
#   that runs the watcher once.
{ config, lib, ... }:
let
  inherit (config.flake.lib) fleetDeployer hosts;
  inherit (config.flake) modules;
  provisioned = fleetDeployer.keys != null;

  target =
    { config, ... }:
    let
      name = config.networking.hostName;
      isTarget = lib.elem name fleetDeployer.targets;
      deployUser = hosts.${name}.deployUser or null;
    in
    lib.mkIf isTarget {
      vanixiets.fleetDeployWatch.enable = true;
      users.users = lib.mkIf provisioned {
        ${deployUser}.openssh.authorizedKeys.keys = map (fleetDeployer.targetKeyLine (
          name == fleetDeployer.deployerHost
        )) fleetDeployer.sshPublicKeys;
      };
    };
in
{
  flake.modules = lib.genAttrs [ "nixos" "darwin" ] (class: {
    fleet-deploy-target.imports = [
      modules.${class}.fleet-deploy-watch
      target
    ];
  });
}
