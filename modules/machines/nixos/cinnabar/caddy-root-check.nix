# caddy-root-check on cinnabar (CAM-87 design D6): weekly, verify the chain
# caddy serves for ntfy.<fleet domain> against the public value of the
# vanixiets.secrets entry caddy-root-ca, and fail 180 days before that root
# expires. cinnabar's notifiedUnits lists it, so a failure posts one FAILED
# notice per episode through observability-notify.
{ config, ... }:
let
  flakeLib = config.flake.lib;
in
{
  flake.modules.nixos.caddy-root-check =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      systemd.services.caddy-root-check = {
        description = "Verify the chain caddy serves for ntfy.${flakeLib.fleet.domain} against caddy's root";
        after = [
          "caddy.service"
          "network-online.target"
        ];
        wants = [ "network-online.target" ];
        serviceConfig = {
          Type = "oneshot";
          TimeoutStartSec = "1min";
          DynamicUser = true;
          ExecStart = lib.getExe (
            flakeLib.caddyRootCheck pkgs {
              bundle = "${config.vanixiets.secrets.caddy-root-ca.files."root.crt".path}";
              connect = "ntfy.${flakeLib.fleet.domain}:443";
              servername = "ntfy.${flakeLib.fleet.domain}";
            }
          );
        };
      };
      systemd.timers.caddy-root-check = {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "Mon *-*-* 14:00:00 UTC";
          Persistent = true;
        };
      };
    };
}
