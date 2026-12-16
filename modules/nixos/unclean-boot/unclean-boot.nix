# At each boot unclean-boot.service records whether the previous boot ended
# with a clean shutdown: its stop at shutdown removes the marker its start
# writes, and a reset, a power cut or a panic skips that stop. It is not
# restarted at a switch, so a deploy leaves the marker alone. Its state is on
# the root file system, because the store's may be at its quota.
# unclean-boot-notice.service posts the notice, or the record's failure, to
# ntfy once the network is up, retrying for about ten minutes, which covers
# the mesh coming up and ntfy's per-host rate limit.
{ config, ... }:
let
  flakeConfig = config;
in
{
  flake.modules.nixos.unclean-boot =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.services.uncleanBoot;
      stateDir = "/var/lib/unclean-boot";
      noticeFile = "/run/unclean-boot/notice";
      guard = lib.getExe pkgs.unclean-boot-guard;
      host = config.networking.hostName;
      post = pkgs.writeShellApplication {
        name = "unclean-boot-notice";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.ntfy-send
          config.systemd.package
        ];
        text = ''
          if systemctl is-failed --quiet unclean-boot.service; then
            message="${host}: unclean-boot.service failed, so how the previous boot ended is unknown and no hold was created this boot. Read: journalctl -b -u unclean-boot.service"
          elif [ -s ${noticeFile} ]; then
            message=$(< ${noticeFile})
          else
            exit 0
          fi
          ${lib.optionalString (
            cfg.tokenFile != null
          ) ''export NTFY_TOKEN_FILE="$CREDENTIALS_DIRECTORY/alerter-token"''}
          for _ in $(seq 30); do
            if ntfy-send "$message" ${lib.escapeShellArg cfg.topic} -H "Priority: ${cfg.priority}"; then
              rm -f ${noticeFile}
              exit 0
            fi
            sleep 20
          done
          echo "unclean-boot-notice: posting failed: $message" >&2
          exit 1
        '';
      };
    in
    {
      imports = [ flakeConfig.flake.modules.nixos.observability-notify ];

      options.services.uncleanBoot = {
        topic = lib.mkOption {
          type = lib.types.str;
          default = "fleet-alerts";
          description = "ntfy topic the unclean-boot notice is posted to.";
        };
        priority = lib.mkOption {
          type = lib.types.enum [
            "min"
            "low"
            "default"
            "high"
            "urgent"
          ];
          default = "high";
          description = "ntfy priority of the unclean-boot notice.";
        };
        tokenFile = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = config.services.observability-notify.tokenFile;
          defaultText = lib.literalExpression "config.services.observability-notify.tokenFile";
          description = "File holding the ntfy token the notice is posted with, or null to post anonymously.";
        };
        guardArgs = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          internal = true;
          description = "Further arguments to `unclean-boot-guard boot`, set by unclean-boot-hold.";
        };
      };

      config = {
        assertions = [
          {
            assertion = !(lib.hasPrefix "fleet-" cfg.topic) || cfg.tokenFile != null;
            message = "unclean-boot: ntfy accepts posts to ${cfg.topic} only with the alerter token; set services.uncleanBoot.tokenFile.";
          }
        ];

        systemd.services.unclean-boot = {
          description = "Record whether the previous boot ended cleanly";
          wantedBy = [ "sysinit.target" ];
          after = [
            "local-fs.target"
            "systemd-journald.socket"
          ];
          before = [
            "sysinit.target"
            "shutdown.target"
          ];
          conflicts = [ "shutdown.target" ];
          restartIfChanged = false;
          unitConfig = {
            DefaultDependencies = false;
            RequiresMountsFor = [ stateDir ];
          };
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            StateDirectory = "unclean-boot";
            StateDirectoryMode = "0700";
            RuntimeDirectory = "unclean-boot";
            RuntimeDirectoryPreserve = true;
            ExecStart = lib.escapeShellArgs (
              [
                guard
                "boot"
                "--state-dir"
                stateDir
                "--host"
                host
                "--notice-file"
                noticeFile
              ]
              ++ cfg.guardArgs
            );
            ExecStop = lib.escapeShellArgs [
              guard
              "shutdown"
              "--state-dir"
              stateDir
            ];
          };
        };

        systemd.services.unclean-boot-notice = {
          description = "Post a notice when the previous boot ended uncleanly";
          wantedBy = [ "multi-user.target" ];
          wants = [ "network-online.target" ];
          after = [
            "network-online.target"
            "unclean-boot.service"
          ];
          # exec, not oneshot: multi-user.target would otherwise wait out
          # the retries.
          serviceConfig = {
            Type = "exec";
            ExecStart = lib.getExe post;
            LoadCredential = lib.optional (cfg.tokenFile != null) "alerter-token:${cfg.tokenFile}";
          };
        };
      };
    };
}
