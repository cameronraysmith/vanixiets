# The real ironstar, for the members of the mesh. Its entry in
# flake.fleet.webServices decides who may reach it. The commit in flake.nix is
# its version, which a person raises to what the stage runs.
{ config, inputs, ... }:
let
  inherit (config.flake.lib) hosts;
  ironstar = config.flake.modules.nixos.ironstar;
in
{
  flake.modules.nixos.ironstar-main =
    { config, pkgs, ... }:
    let
      inherit (config.vanixiets.ironstar) main;
    in
    {
      imports = [ ironstar ];

      vanixiets.otelCollector.apps.ironstar-production = {
        port = 4323;
        environment = "production";
      };

      vanixiets.ironstar.main = {
        package = inputs.ironstar.packages.${pkgs.stdenv.hostPlatform.system}.ironstar-release;
        port = 8170;
        announceTo = "fleet-releases";
        announcement =
          let
            inherit (inputs.ironstar) rev;
          in
          "https://ironstar.scientistexperience.net runs ironstar ${builtins.substring 0 12 rev} now. What is new: https://github.com/sciexp/ironstar/commit/${rev}";
        collector = "http://127.0.0.1:${toString config.vanixiets.otelCollector.apps.ironstar-production.port}";
        # Rauthy's nginx. The host's other services answer everybody on loopback.
        reachesOnly = hosts.magnetite.address;
        signIn = {
          domain = "ironstar.scientistexperience.net";
          issuer = "https://auth.scientistexperience.net/auth/v1/";
          client = "ironstar";
          clientSecret = "rauthy-main-client-ironstar";
          admin = config.vanixiets.rauthy.main.administratorId;
          accountPage = "https://auth.scientistexperience.net/auth/v1/account";
        };
      };

      vanixiets.rauthy.main.clients.${main.signIn.client} = main.registration;
    };
}
