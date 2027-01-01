# ironstar's stage: always the last version that the build server found good,
# with made-up data that may be deleted at any time.
#
# It needs its client at Rauthy beside it, which declares the secret that this
# instance reads.
{ config, ... }:
let
  inherit (config.flake.lib) books hosts;
  ironstar = config.flake.modules.nixos.ironstar;
in
{
  flake.modules.nixos.ironstar-stage = { config, ... }: {
    imports = [ ironstar ];

    vanixiets.otelCollector.apps.ironstar-staging = {
      port = 4322;
      environment = "staging";
    };

    vanixiets.ironstar.stage = {
      # The root link that the build server keeps for the last good build of this
      # check on the main branch, never for one of a pull request.
      followsLink = "${books.roots}/checks.x86_64-linux.stage-ironstar";
      port = 8172;
      collector = "http://127.0.0.1:${toString config.vanixiets.otelCollector.apps.ironstar-staging.port}";
      madeUpData = true;
      # Rauthy's nginx. The other sites of this address answer it too.
      reachesOnly = hosts.magnetite.address;
      signIn = {
        domain = "ironstar.sciexp.internal";
        issuer = "https://auth.scientistexperience.net/auth/v1/";
        client = "ironstar-stage";
        clientSecret = "rauthy-main-client-ironstar-stage";
        accountPage = "https://auth.scientistexperience.net/auth/v1/account";
        # cinnabar's Caddy ends TLS, and a server of its own admits cinnabar.
        nginx = false;
      };
    };
  };
}
