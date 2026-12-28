# The fleet deployer's record says who asked, in which session, with which
# words, and why a request ended as it did. That stays on its host. This unit
# copies only the columns of devloop.deploy_request into a file of its own, the
# one that the collector may read. It runs after each request, and once at boot
# for what was written before.
{ config, ... }:
let
  inherit (config.flake.lib) fleetDeployer;
in
{
  flake.modules.nixos.deploy-request-record =
    {
      config,
      lib,
      options,
      pkgs,
      ...
    }:
    let
      cfg = config.services.deploy-request-record;
      name = "deploy-request-record";
      file = "/var/log/${name}/requests.jsonl";
    in
    {
      options.services.deploy-request-record = {
        requests = lib.mkOption {
          type = lib.types.str;
          default = "${fleetDeployer.requestConfig.stateDir}/requests.jsonl";
          defaultText = lib.literalExpression "the fleet deployer's requests.jsonl";
          description = "The deployer's request record, which only `user` may read.";
        };
        user = lib.mkOption {
          type = lib.types.str;
          default = fleetDeployer.account;
          defaultText = lib.literalExpression "flake.lib.fleetDeployer.account";
          description = "The account that owns the request record.";
        };
      };

      config = lib.mkMerge [
        {
          # The group the collector reads the file with.
          users.groups.${name} = { };

          systemd.services.${name} = {
            description = "Copy the fleet deployer's ended deploys for the telemetry store";
            wantedBy = [ "multi-user.target" ];
            # A burst of refused requests starts it as often.
            startLimitIntervalSec = 0;
            serviceConfig = {
              Type = "oneshot";
              ExecStart = lib.escapeShellArgs [
                (lib.getExe pkgs.deploy-request-record)
                "--requests"
                cfg.requests
                "--out"
                file
                "--state"
                "/var/lib/${name}/state.json"
              ];
              User = cfg.user;
              Group = name;
              StateDirectory = name;
              StateDirectoryMode = "0700";
              LogsDirectory = name;
              LogsDirectoryMode = "0750";
              UMask = "0027";
              MemoryMax = "128M";
              TimeoutStartSec = "1min";
              NoNewPrivileges = true;
              PrivateNetwork = true;
              PrivateTmp = true;
              ProtectSystem = "strict";
              ProtectHome = true;
              ProtectKernelTunables = true;
              ProtectKernelModules = true;
              ProtectKernelLogs = true;
              ProtectControlGroups = true;
              RestrictSUIDSGID = true;
              RestrictAddressFamilies = [ "AF_UNIX" ];
            };
          };
          systemd.paths.${name} = {
            wantedBy = [ "paths.target" ];
            pathConfig.PathChanged = cfg.requests;
          };
        }
        # A host without the collector's agent role has no such option.
        (lib.optionalAttrs (options ? vanixiets.otelCollector.devloopRecordFiles) {
          vanixiets.otelCollector.devloopRecordFiles.deploy-request = {
            inherit file;
            table = "deploy_request";
            group = name;
          };
        })
      ];
    };
}
