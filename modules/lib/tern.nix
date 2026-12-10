# Tern roles per host, flake.lib.tern.hosts, keyed by name so a machine
# without a configuration here can hold one. A fingerprint is recorded only
# as read on the host's console or a pinned SSH session; null until then.
# ternInNoPackageList judges declared package lists, not closures: the
# end-to-end backstop is the requireFile source, which no builder holds, so a
# closure taking Tern fails to build on nixbot. It reads only each listed
# package's pname, so an overridden copy is still recognised, a wrapper with
# its own pname is left to that backstop, and the judge forces no derivation.
{
  config,
  lib,
  withSystem,
  ...
}:
let
  inherit (lib) types;

  packageListFailures =
    name: hostConfig:
    let
      holds = lib.any (p: (p.pname or null) == "stencil-tern");
      lists = [
        {
          where = "environment.systemPackages";
          packages = hostConfig.environment.systemPackages or [ ];
        }
      ]
      ++ lib.mapAttrsToList (user: u: {
        where = "users.users.${user}.packages";
        packages = u.packages or [ ];
      }) (hostConfig.users.users or { })
      ++ lib.mapAttrsToList (user: h: {
        where = "home-manager.users.${user}.home.packages";
        packages = h.home.packages or [ ];
      }) (hostConfig.home-manager.users or { });
    in
    map (
      l: "${name}: ${l.where} holds stencil-tern, a closed-beta build no closure nixbot builds may hold"
    ) (lib.filter (l: holds l.packages) lists);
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
    version = withSystem "x86_64-linux" ({ config, ... }: config.packages.stencil-tern.version);
    inherit (config.flake.fleet.tern) hosts;
    inherit packageListFailures;
  };

  config.fleetObligations.ternInNoPackageList.failures = packageListFailures;
}
