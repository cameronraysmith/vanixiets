# How people in the mesh reach ironstar's stage, the second ironstar, with
# made-up data: cinnabar's Caddy ends TLS for its name in the private zone and
# asks magnetite here. The server below joins the port of modules/nixos/books.nix
# and, like every server there, admits cinnabar alone (modules/lib/stages.nix).
{ config, ... }:
let
  inherit (config.flake.lib) stages vars;
in
{
  flake.modules.nixos.ironstar-stage-address =
    { config, lib, ... }:
    let
      stage = config.vanixiets.ironstar.stage;
    in
    {
      services.nginx.virtualHosts.${stage.signIn.domain} = lib.mkMerge [
        (stages.virtualHost {
          app = "ironstar";
          inherit (stage) port;
          everySeconds = 15;
        })
        # It answers everybody, and says which version runs.
        { locations."/health".return = "404"; }
      ];

      vanixiets.ironstar.stage.signIn.admin = config.vanixiets.rauthy.main.administratorId;

      vanixiets.rauthy.main = {
        clients.${stage.signIn.client} = stage.registration;
        # Rauthy tells ironstar through cinnabar's Caddy that somebody signed
        # out. Only Rauthy trusts the fleet's own root, not the host. cinnabar
        # holds that root's key. What this allows is in the description of
        # `settings`; today Rauthy calls only its apps, to sign people out.
        settings.http_client.root_ca_bundle = vars.public {
          machine = "cinnabar";
          generator = "caddy-root-ca";
          file = "root.crt";
        };
      };
    };
}
