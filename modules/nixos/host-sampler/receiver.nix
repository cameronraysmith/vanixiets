# host-sampler-receiver.service records the samples host-sampler senders
# (sender.nix) send it, and echo replies from each sampled host, on this
# host, so a reset of a sampled host cannot take them. It posts the record
# of a boot that ended without a clean stop; the silence of a sampled host
# is posted by the fleet dead-man from statusFiles
# (services.fleet-alert.deadman.samplerStatusFiles). Samples are
# unauthenticated UDP on the mesh interfaces, so any mesh member, which is
# a fleet host, could send as a sampled host.
{ config, ... }:
let
  flakeConfig = config;
  runtimeDirectory = "/run/host-sampler";
in
{
  flake.modules.nixos.host-sampler-receiver =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.services.hostSampler.receiver;
      post = pkgs.writeShellApplication {
        name = "host-sampler-post";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.ntfy-send
        ];
        text = ''
          ${lib.optionalString (
            cfg.tokenFile != null
          ) ''export NTFY_TOKEN_FILE="$CREDENTIALS_DIRECTORY/alerter-token"''}
          for _ in $(seq 30); do
            if ntfy-send "$1" ${lib.escapeShellArg cfg.topic} -H "Title: unclean boot" -H "Priority: ${cfg.priority}"; then
              exit 0
            fi
            sleep 20
          done
          echo "host-sampler-post: posting failed: $1" >&2
          exit 1
        '';
      };
    in
    {
      imports = [ flakeConfig.flake.modules.nixos.observability-notify ];

      options.services.hostSampler.receiver = {
        port = lib.mkOption {
          type = lib.types.port;
          default = 47919;
          description = "UDP port the samples arrive on.";
        };
        hosts = lib.mkOption {
          type = lib.types.attrsOf (
            lib.types.submodule {
              options.echoAddress = lib.mkOption {
                type = lib.types.nullOr lib.types.str;
                default = null;
                description = "Name or address the receiver sends one ICMP echo a second to, or null for none.";
              };
            }
          );
          description = "Sampled hosts by the host name their samples carry; samples from any other name are dropped.";
        };
        firewallInterfaces = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = flakeConfig.flake.lib.meshInterfaces config;
          defaultText = lib.literalExpression "flake.lib.meshInterfaces config";
          description = "Interfaces the UDP port is opened on.";
        };
        silentAfter = lib.mkOption {
          type = lib.types.ints.positive;
          default = 15;
          description = "Seconds without a sample or an echo reply after which a sampled host is silent.";
        };
        stallAfter = lib.mkOption {
          type = lib.types.ints.positive;
          default = 5;
          description = "Seconds of sender lateness, or of gap between samples of one boot, recorded as a stall.";
        };
        keepDays = lib.mkOption {
          type = lib.types.ints.positive;
          default = 14;
          description = "Days of samples and echo replies kept.";
        };
        topic = lib.mkOption {
          type = lib.types.str;
          default = "fleet-alerts";
          description = "ntfy topic the record of an unclean boot is posted to.";
        };
        priority = lib.mkOption {
          type = lib.types.enum [
            "min"
            "low"
            "default"
            "high"
            "urgent"
          ];
          default = "default";
          description = "ntfy priority of the record of an unclean boot, which carries the analysis; the sampled host's own notice is the alarm.";
        };
        tokenFile = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = config.services.observability-notify.tokenFile;
          defaultText = lib.literalExpression "config.services.observability-notify.tokenFile";
          description = "File holding the ntfy token the records are posted with, or null to post anonymously.";
        };
        statusFiles = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          readOnly = true;
          default = map (host: "${runtimeDirectory}/${host}.json") (lib.attrNames cfg.hosts);
          defaultText = lib.literalExpression ''map (host: "${runtimeDirectory}/''${host}.json") (attrNames hosts)'';
          description = "Files, readable by every user, holding each sampled host's current silence, rewritten every second.";
        };
      };

      config = {
        assertions = [
          {
            assertion = !(lib.hasPrefix "fleet-" cfg.topic) || cfg.tokenFile != null;
            message = "host-sampler-receiver: ntfy accepts posts to ${cfg.topic} only with the alerter token; set services.hostSampler.receiver.tokenFile.";
          }
          {
            assertion = cfg.hosts != { };
            message = "host-sampler-receiver: services.hostSampler.receiver.hosts names no sampled host.";
          }
        ];

        networking.firewall.interfaces = lib.genAttrs cfg.firewallInterfaces (_: {
          allowedUDPPorts = [ cfg.port ];
        });

        systemd.services.host-sampler-receiver = {
          description = "Record host-sampler samples and echo replies of sampled hosts";
          wantedBy = [ "multi-user.target" ];
          after = [ "network.target" ];
          environment = lib.optionalAttrs (cfg.tokenFile != null) {
            NTFY_TOKEN_FILE = "%d/alerter-token";
          };
          serviceConfig = {
            ExecStart = lib.escapeShellArgs (
              [
                (lib.getExe pkgs.host-sampler)
                "receive"
                "--port"
                (toString cfg.port)
                "--state-dir"
                "/var/lib/host-sampler"
                "--status-dir"
                runtimeDirectory
                "--silent-after"
                (toString cfg.silentAfter)
                "--stall-after"
                (toString cfg.stallAfter)
                "--keep-days"
                (toString cfg.keepDays)
                "--post"
                (lib.getExe post)
              ]
              ++ lib.concatMap (host: [
                "--host"
                (
                  host
                  + lib.optionalString (cfg.hosts.${host}.echoAddress != null) "=${cfg.hosts.${host}.echoAddress}"
                )
              ]) (lib.attrNames cfg.hosts)
            );
            Restart = "always";
            RestartSec = 1;
            DynamicUser = true;
            StateDirectory = "host-sampler";
            RuntimeDirectory = "host-sampler";
            RuntimeDirectoryMode = "0755";
            UMask = "0022";
            LoadCredential = lib.optional (cfg.tokenFile != null) "alerter-token:${cfg.tokenFile}";
            NoNewPrivileges = true;
            PrivateTmp = true;
            ProtectSystem = "strict";
            ProtectHome = true;
            RestrictAddressFamilies = [
              "AF_UNIX"
              "AF_INET"
              "AF_INET6"
            ];
          };
        };
      };
    };
}
