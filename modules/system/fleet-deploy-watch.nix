# The rollback watcher (pkgs/by-name/fleet-deploy-watch) on every machine
# something deploys to by itself: imported and enabled by fleet-deploy-target
# on the fleet deployer's targets and by fleet-convergence on every enrolled
# host, so a host has the watcher whichever of the two needs it.
#
# - Installs the program.
# - On darwin it also declares the watcher's launchd job as data, rendered to
#   /etc/fleet-deploy-watch: `fleet-deploy-watch --arm`, run as root,
#   bootstraps that job into the domain named there. It must be launchd's
#   system domain, so the watcher runs as root whichever user armed it; a job
#   submitted with sudo from an SSH session lands in that user's domain and
#   cannot roll back (F84).
#
# flake.lib.fleetDeployer.watcherProblems judges the job, on every target and
# on every host that takes releases by itself.
{ config, lib, ... }:
let
  inherit (config.flake.lib) fleetDeployer;

  program =
    { config, pkgs, ... }:
    {
      options.vanixiets.fleetDeployWatch.enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        internal = true;
        description = "Whether the machine has the rollback watcher.";
      };
      config = lib.mkIf config.vanixiets.fleetDeployWatch.enable {
        environment.systemPackages = [ pkgs.fleet-deploy-watch ];
      };
    };

  # Not a nix-darwin daemon: activation reloads a daemon whose plist changed,
  # which would end the watcher in the middle of the deploy it watches, while
  # a bootstrapped job is outside what activation manages.
  darwinJob =
    { config, pkgs, ... }:
    let
      cfg = config.vanixiets.fleetDeployWatch;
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
      config = lib.mkIf cfg.enable {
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
        environment.etc = lib.mapAttrs (_: text: { inherit text; }) (fleetDeployer.watcherEtc cfg);
      };
    };
in
{
  flake.modules.nixos.fleet-deploy-watch = program;
  flake.modules.darwin.fleet-deploy-watch.imports = [
    program
    darwinJob
  ];
}
