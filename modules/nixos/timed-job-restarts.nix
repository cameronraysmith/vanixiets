# base-timed-job-restarts: refuses a host on which a switch would stop and
# repeat a job that may be long: a oneshot started by a timer, with
# restartIfChanged and no TimeoutStartSec or TimeoutSec up to 5 minutes.
# systemd gives a oneshot no limit of its own. With `restartIfChanged = false`
# a run goes on through the switch, and the timer's next one has the new unit.
# A job that is not running is started by a switch only when an active target
# wants it, whatever restartIfChanged says.
# The jobs in `fromNixpkgs` are let through, so a switch can still wait for one.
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

  fromNixpkgs = name: name == "logrotate" || lib.hasPrefix "acme-order-renew-" name;

  limitsOf =
    service:
    lib.attrValues (
      lib.intersectAttrs {
        TimeoutStartSec = null;
        TimeoutSec = null;
      } service.serviceConfig
    );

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
        && !fromNixpkgs name
        && (limitsOf service == [ ] || lib.any overLimit (limitsOf service))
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
          message = "timed-job-restarts: activating a new configuration on ${config.networking.hostName} could interrupt a run of ${lib.concatStringsSep ", " names}, start it again and wait for it to finish. These oneshot services are started by a timer and have no start timeout of at most ${toString limit} s. Set `restartIfChanged = false` on each, or a TimeoutStartSec of at most ${toString limit} s.";
        }
      ];
    };
}
