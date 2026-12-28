# checks.x86_64-linux.timed-job-restarts: the rule of
# modules/nixos/timed-job-restarts.nix on fixture services, one for each of
# its conditions, each beside the service that differs in that condition alone.
{ self, lib, ... }:
let
  service =
    limit: more:
    {
      restartIfChanged = true;
      serviceConfig = {
        Type = "oneshot";
      }
      // lib.optionalAttrs (limit != null) { TimeoutStartSec = limit; };
    }
    // more;
  names = self.lib.timedJobsRestarted {
    services = {
      over = service "6min" { };
      overInSeconds = service 301 { };
      byTimeoutSec = service null {
        serviceConfig = {
          Type = "oneshot";
          TimeoutSec = "6min";
        };
      };
      hours = service "8h" { };
      endless = service "infinity" { };
      startedByAnotherName = service "6min" { };
      atTheLimit = service "5min" { };
      withoutALimit = service null { };
      logrotate = service null { };
      acme-order-renew-a = service null { };
      leftAlone = service "6min" { restartIfChanged = false; };
      withoutATimer = service "6min" { };
      running = service "6min" {
        serviceConfig = {
          Type = "simple";
          TimeoutStartSec = "6min";
        };
      };
    };
    timers =
      lib.genAttrs
        [
          "over"
          "overInSeconds"
          "byTimeoutSec"
          "hours"
          "endless"
          "atTheLimit"
          "withoutALimit"
          "logrotate"
          "acme-order-renew-a"
          "leftAlone"
          "running"
        ]
        (_: {
          timerConfig = { };
        })
      // {
        another.timerConfig.Unit = "startedByAnotherName.service";
      };
  };
in
{
  perSystem =
    { pkgs, system, ... }:
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.timed-job-restarts.class = "small";
      checks.timed-job-restarts = self.lib.mkStructuralCheck pkgs {
        name = "timed-job-restarts";
        actual.refused = names;
        expected.refused = [
          "byTimeoutSec"
          "endless"
          "hours"
          "over"
          "overInSeconds"
          "startedByAnotherName"
          "withoutALimit"
        ];
      };
    };
}
