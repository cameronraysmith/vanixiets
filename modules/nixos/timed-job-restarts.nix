# base-timed-job-restarts: refuses a host on which a switch would stop and
# repeat a long job. Such a job is a oneshot started by a timer, with
# restartIfChanged and a TimeoutStartSec, or TimeoutSec, above 5 minutes. With
# `restartIfChanged = false` a run goes on through the switch, and the
# timer's next one has the new unit. A job without either is not
# seen, since nothing in its configuration says how long it runs.
# checks.x86_64-linux.timed-job-restarts runs the rule on fixtures.
{ lib, ... }:
let
  limit = 300;
  units = {
    "" = 1;
    s = 1;
    sec = 1;
    m = 60;
    min = 60;
    h = 3600;
    d = 86400;
  };
  # Whether a time as systemd reads it is over the limit. One in a form not
  # listed above, "infinity" too, counts as over it.
  overLimit =
    time:
    let
      parts = builtins.match "([0-9]+) ?([a-z]*)" (toString time);
      unit = units.${lib.elemAt parts 1} or null;
    in
    parts == null || unit == null || lib.toInt (lib.head parts) * unit > limit;

  # The names, among `services`, of those the rule refuses.
  refused =
    { services, timers }:
    let
      started = lib.mapAttrsToList (name: timer: timer.timerConfig.Unit or "${name}.service") timers;
    in
    lib.attrNames (
      lib.filterAttrs (
        name: service:
        service.restartIfChanged
        && (service.serviceConfig.Type or "") == "oneshot"
        && lib.any overLimit (
          lib.attrValues (
            lib.intersectAttrs {
              TimeoutStartSec = null;
              TimeoutSec = null;
            } service.serviceConfig
          )
        )
        && lib.elem "${name}.service" started
      ) services
    );
in
{
  flake.lib.timedJobsRestarted = refused;

  flake.modules.nixos.base-timed-job-restarts =
    { config, ... }:
    let
      names = refused { inherit (config.systemd) services timers; };
    in
    {
      assertions = [
        {
          assertion = names == [ ];
          message = "timed-job-restarts: a switch on ${config.networking.hostName} would cut and repeat a run of ${lib.concatStringsSep ", " names}, each started by a timer and allowed over ${toString limit} s, and wait for its end. Set `restartIfChanged = false` on it, or lower its TimeoutStartSec.";
        }
      ];
    };
}
