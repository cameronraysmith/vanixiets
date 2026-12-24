# fleet-converge-observations.timer runs pkgs/by-name/fleet-converge-observations
# on the store's host as `regulator`, writing advance-waves' observations into
# `directory`, which nixbot binds read-only into every effect's sandbox
# (modules/nixos/nixbot.nix). On exactly when vanixiets.effects declares
# advance-waves; flake.lib.fleetConvergeObservationsConfigOf renders the
# queries from the converging hosts, so
# checks.x86_64-linux.fleet-converge-observations runs the same rendering.
{ config, lib, ... }:
let
  flakeLib = config.flake.lib;
  effectDeclared = config.vanixiets.effects ? advance-waves;
  directory = "/var/lib/fleet-converge-observations";
  file = "${directory}/observations.json";
  # Convergence lines and reports older than this are not read;
  # ConvergenceBehind reads the same 30 days, which is all the store keeps of
  # the reports. advance-waves must know when a silent host last reported,
  # however long ago, to tell whether it was off before a release. Rejections are read whatever their age, since one that
  # dropped out would let a commit descending from it pass while its
  # rejecter is silent.
  windowDays = 30;

  configOf =
    {
      converging,
      silentSeconds,
      sentinel,
      storeUrl,
      output,
    }:
    let
      convergingHosts = lib.naturalSort (lib.unique converging);
      reportingHosts = lib.naturalSort (lib.unique (converging ++ [ sentinel ]));
      # `false` when empty, as ConvergenceBehind renders its IN lists.
      inList =
        column: values:
        if values == [ ] then
          "false"
        else
          "${column} IN (${lib.concatMapStringsSep ", " (v: "'${v}'") values})";
    in
    assert lib.assertMsg (lib.all (n: builtins.match "[a-z0-9-]+" n != null) reportingHosts)
      "fleetConvergeObservationsConfigOf: host names must match [a-z0-9-]+, so the IN lists need no escape; got ${builtins.toJSON reportingHosts}";
    assert lib.assertMsg (windowDays * 86400 > silentSeconds)
      "fleetConvergeObservationsConfigOf: reports are read for ${toString windowDays} days, not longer than the silence of ${toString silentSeconds} s, so no silent host's last report would be known";
    {
      inherit storeUrl output;
      user = "regulator";
      mode = "0640";
      queryTimeoutSec = 10;
      # RuleSignalMissing's 10 min: the store's own host reports every
      # minute, so an older newest report means the store is not current.
      sentinel = {
        host = sentinel;
        maxAgeSeconds = 600;
      };
      queries = {
        # Only converging hosts: an observing host never converges through
        # comin, so its rejection would wait for a convergence that cannot
        # come; its watcher announces it instead.
        records = {
          database = "devloop";
          columns = [
            "host"
            "kind"
            "converged"
            "rejected"
            "commit"
            "ts"
          ];
          timestamps = [ "ts" ];
          sql = ''SELECT CAST(host AS STRING) AS host, kind, converged, rejected, "commit", ts FROM deploy_record WHERE ${inList "host" convergingHosts} AND (kind = 'rejected' OR (kind = 'converged' AND ts >= now() - INTERVAL '${toString windowDays} days')) ORDER BY host, ts'';
        };
        # A host with no report in the window is listed as null, which
        # advance-waves takes as silent since ever.
        reporting = {
          database = "fleet";
          hosts = reportingHosts;
          columns = [
            "host"
            "ts"
          ];
          timestamps = [ "ts" ];
          sql = "SELECT host, max(ts) AS ts FROM (SELECT CAST(host_name AS STRING) AS host, greptime_timestamp AS ts FROM system_memory_usage_bytes WHERE ${inList "host_name" reportingHosts} AND greptime_timestamp >= now() - INTERVAL '${toString windowDays} days') AS r GROUP BY host ORDER BY host";
        };
      };
    };
in
{
  flake.lib = {
    fleetConvergeObservations = { inherit directory file; };
    fleetConvergeObservationsConfigOf = configOf;
  };

  flake.modules.nixos.fleet-converge-observations =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.services.fleet-converge-observations;
      waves = flakeLib.advanceWavesConfig;
      writerConfig = pkgs.writeText "fleet-converge-observations.json" (
        builtins.toJSON (configOf {
          inherit (waves) converging silentSeconds;
          sentinel = config.networking.hostName;
          inherit (cfg) storeUrl;
          output = file;
        })
      );
      periodSec = 300;
      timeoutSec = 60;
      reader = config.users.users.nixbot.group;
    in
    {
      options.services.fleet-converge-observations = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = effectDeclared;
          defaultText = lib.literalExpression "flake.vanixiets.effects ? advance-waves";
          description = "Write advance-waves' observations every 5 min; on by default exactly when the advance-waves effect is declared.";
        };
        storeUrl = lib.mkOption {
          type = lib.types.str;
          default = "http://127.0.0.1:4000";
          description = "Base URL of the store's HTTP API.";
        };
      };

      config = lib.mkIf cfg.enable {
        assertions = [
          {
            # One missed run leaves the file at most two periods and a run
            # old, which advance-waves must still accept.
            assertion = 2 * periodSec + timeoutSec < waves.maxAgeSeconds;
            message = "fleet-converge-observations: two timer periods and a run (${
              toString (2 * periodSec + timeoutSec)
            } s) must stay under advance-waves' maxAgeSeconds (${toString waves.maxAgeSeconds} s).";
          }
        ];

        users.users.fleet-converge-observations = {
          isSystemUser = true;
          group = "fleet-converge-observations";
        };
        users.groups.fleet-converge-observations = { };

        # Written only by the writer; the setgid bit gives each file nixbot's
        # group, which reads it through the mode the writer sets.
        systemd.tmpfiles.settings.fleet-converge-observations.${directory}.d = {
          mode = "2750";
          user = "fleet-converge-observations";
          group = reader;
        };

        systemd.services.fleet-converge-observations = {
          description = "Write advance-waves' observations from the telemetry store";
          after = [
            "greptimedb.service"
            "greptimedb-schema.service"
          ];
          # fleet-alert's hardening with a static user, the directory's owner.
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${lib.getExe pkgs.fleet-converge-observations} ${writerConfig}";
            User = "fleet-converge-observations";
            Group = "fleet-converge-observations";
            UMask = "0077";
            NoNewPrivileges = true;
            PrivateTmp = true;
            ProtectSystem = "strict";
            ProtectHome = true;
            ProtectKernelTunables = true;
            ProtectKernelModules = true;
            ProtectKernelLogs = true;
            ProtectControlGroups = true;
            RestrictSUIDSGID = true;
            RestrictAddressFamilies = [
              "AF_UNIX"
              "AF_INET"
              "AF_INET6"
            ];
            ReadWritePaths = [ directory ];
            LoadCredential = [
              "regulator-password:${config.vanixiets.secrets.greptimedb-users.files.regulator-password.path}"
            ];
            MemoryMax = "64M";
            TimeoutStartSec = "${toString timeoutSec}s";
          };
        };

        systemd.timers.fleet-converge-observations = {
          description = "Write advance-waves' observations every 5 min";
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnCalendar = "*:0/5 UTC";
            AccuracySec = "1s";
          };
        };
      };
    };
}
