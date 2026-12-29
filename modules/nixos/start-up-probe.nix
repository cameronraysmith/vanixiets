# start-up-probe: every minute, whether a restart would bring this host
# another system than the one it runs, with nothing under way that explains
# it. An active hold in the deploy record and a running rollback watcher
# explain it, since a deploy sets the start-up system only at its end. It
# compares with the system profile and does not read the boot loader's entry.
# checks.x86_64-linux.start-up-probe runs it on a fixture host.
{ config, lib, ... }:
let
  schema = config.flake.lib.otelCollectorSchema;
  seriesName = "vanixiets_restart_changes_system";
  writer = "start-up";

  probe =
    pkgs:
    {
      out,
      systemctl,
      current ? "/run/current-system",
      profile ? "/nix/var/nix/profiles/system",
      record ? "/var/log/deploy-record.jsonl",
    }:
    pkgs.writeShellApplication {
      name = "start-up-probe";
      runtimeInputs = [
        pkgs.coreutils
        pkgs.gnugrep
        pkgs.jq
      ];
      text = ''
        out=${lib.escapeShellArg out} record=${lib.escapeShellArg record}
        # A hold stands until its time, or until a later line releases it.
        held() {
          [ -r "$record" ] && jq -nRe --arg now "$(date -u +%Y-%m-%dT%H:%M:%S)" '
            [inputs | fromjson? | objects] as $lines
            | any(range($lines | length);
                . as $i | $lines[$i]
                | .kind == "hold" and ((.until // "") > $now)
                  and (.hold as $id | any($lines[$i + 1:][]; .kind == "release" and .release == $id) | not))
          ' "$record" >/dev/null
        }
        watched() {
          ${systemctl} list-units --no-legend --state=active,activating 'fleet-deploy-watch-*' | grep . >/dev/null
        }
        changes=0
        if [ "$(readlink -f ${lib.escapeShellArg current})" != "$(readlink -f ${lib.escapeShellArg profile})" ] &&
          ! held && ! watched; then
          changes=1
        fi
        {
          echo "# HELP ${seriesName} Whether a restart would bring the host another system than the one it runs, with no hold and no running deploy."
          echo "# TYPE ${seriesName} gauge"
          echo "${seriesName} $changes"
        } >"$out.tmp"
        mv -f -- "$out.tmp" "$out"
      '';
    };
in
{
  flake.lib.startUpProbe = { inherit seriesName probe; };

  flake.modules.nixos.start-up-probe =
    { config, pkgs, ... }:
    let
      node = config.services.prometheus.exporters.node;
      directory = config.vanixiets.nodeExporter.textfileDirectory;
    in
    {
      assertions = [
        {
          assertion = !node.enable || lib.elem seriesName schema.nodeExporterKeep;
          message = "start-up-probe: nodeExporterKeep must keep ${seriesName}, or RestartChangesSystem never sees a host.";
        }
      ];

      vanixiets.nodeExporter.textfileWriters = lib.mkIf node.enable [ writer ];

      systemd.services.start-up-probe = lib.mkIf node.enable {
        restartIfChanged = false;
        description = "Whether a restart would change the running system, for node_exporter's textfile collector";
        serviceConfig = {
          Type = "oneshot";
          ExecStart = lib.getExe (
            probe pkgs {
              out = "${directory}/${writer}.prom";
              systemctl = "${config.systemd.package}/bin/systemctl";
            }
          );
          User = node.user;
          Group = node.group;
          ReadWritePaths = [ directory ];
          UMask = "0022";
          MemoryMax = "64M";
          NoNewPrivileges = true;
          ProtectSystem = "strict";
          ProtectHome = true;
          PrivateTmp = true;
        };
      };

      systemd.timers.start-up-probe = lib.mkIf node.enable {
        description = "Every minute: whether a restart would change the running system";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnBootSec = "1min";
          OnUnitActiveSec = "60s";
          AccuracySec = "5s";
        };
      };
    };
}
