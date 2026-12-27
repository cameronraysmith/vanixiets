# Deploy targets of the fleet deployer (openspec change
# delegate-fleet-deploys, design D3, D8, D10). Imported by every NixOS and
# darwin base; acts only on a machine in flake.lib.fleetDeployer.targets.
#
# - Installs fleet-deploy-watch, the rollback watcher the deployer starts
#   before each deploy. On darwin it also declares the watcher's launchd job
#   as data (vanixiets.fleetDeployWatch), rendered to /etc/fleet-deploy-watch:
#   `fleet-deploy-watch --arm`, run as root, bootstraps that job into the
#   domain named there. It must be launchd's system domain, so the watcher
#   runs as root whichever user armed it; a job submitted with sudo from an
#   SSH session lands in that user's domain and cannot roll back (F84).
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
  provisioned = fleetDeployer.keys != null;

  target =
    { config, pkgs, ... }:
    let
      name = config.networking.hostName;
      isTarget = lib.elem name fleetDeployer.targets;
      deployUser = hosts.${name}.deployUser or null;
    in
    lib.mkIf isTarget {
      environment.systemPackages = [ pkgs.fleet-deploy-watch ];
      users.users = lib.mkIf provisioned {
        ${deployUser}.openssh.authorizedKeys.keys = map (fleetDeployer.targetKeyLine (
          name == fleetDeployer.deployerHost
        )) fleetDeployer.sshPublicKeys;
      };
    };

  # The darwin watcher's launchd job. Not a nix-darwin daemon: activation
  # reloads a daemon whose plist changed, which would end the watcher in the
  # middle of the deploy it watches, while a bootstrapped job is outside what
  # activation manages.
  darwinWatcher =
    { config, pkgs, ... }:
    let
      cfg = config.vanixiets.fleetDeployWatch;
      isTarget = lib.elem config.networking.hostName fleetDeployer.targets;
    in
    {
      options.vanixiets.fleetDeployWatch = {
        domain = lib.mkOption {
          type = lib.types.str;
          default = "system";
          internal = true;
          description = "The launchd domain `fleet-deploy-watch --arm` bootstraps the job into.";
        };
        job = lib.mkOption {
          type = lib.types.attrsOf lib.types.anything;
          default = { };
          internal = true;
          description = "The watcher's launchd job, written to /etc/fleet-deploy-watch/job.plist.";
        };
      };
      config = lib.mkIf isTarget {
        vanixiets.fleetDeployWatch.job = {
          Label = "org.vanixiets.fleet-deploy-watch";
          ProgramArguments = [
            (lib.getExe pkgs.fleet-deploy-watch)
            "--run"
          ];
          RunAtLoad = true;
          KeepAlive = false;
          StandardOutPath = "/var/log/fleet-deploy-watch.log";
          StandardErrorPath = "/var/log/fleet-deploy-watch.log";
        };
        environment.etc = {
          "fleet-deploy-watch/job.plist".text = lib.generators.toPlist { escape = true; } cfg.job;
          "fleet-deploy-watch/domain".text = cfg.domain;
          "fleet-deploy-watch/label".text = cfg.job.Label;
        };
      };
    };
in
{
  flake.modules.nixos.fleet-deploy-target = target;

  flake.modules.darwin.fleet-deploy-target.imports = [
    target
    darwinWatcher
  ];
}
