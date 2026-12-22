# Tern roles per host, flake.lib.tern.hosts, keyed by name so a machine
# without a configuration here can hold one. A fingerprint is recorded only
# as read on the host's console or a pinned SSH session; null until then.
{ config, lib, ... }:
let
  inherit (lib) types;
in
{
  options.flake.fleet.tern.hosts = lib.mkOption {
    type = types.attrsOf (
      types.submodule {
        options = {
          viewer = lib.mkOption {
            type = types.bool;
            description = "Whether the host runs Tern's window; its primary account's home then takes the tern aspect.";
          };
          sessionHost = lib.mkOption {
            type = types.nullOr (
              types.submodule {
                options.fingerprint = lib.mkOption {
                  type = types.nullOr (types.strMatching "SHA256:[A-Za-z0-9+/]{43}");
                  description = "The host's Tern host-key fingerprint, or null until read out of band.";
                };
              }
            );
            description = "Null, or the host's session-host record.";
          };
        };
      }
    );
    description = "Each host's Tern roles, keyed by host name.";
  };

  config.flake.fleet.tern.hosts = {
    pyrite = {
      viewer = true;
      sessionHost.fingerprint = null;
    };
    stibnite = {
      viewer = true;
      sessionHost = null;
    };
  };

  config.flake.lib.tern = {
    inherit (config.flake.fleet.tern) hosts;
  };
}
