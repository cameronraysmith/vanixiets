# How people in the mesh reach ironstar's stage, the second ironstar, with
# made-up data: cinnabar's Caddy ends TLS for its name in the private zone and
# asks magnetite here. The server below joins the port of modules/nixos/books.nix,
# which only the mesh reaches, and like every server there it admits cinnabar
# alone.
#
# ironstar gets Caddy's X-Forwarded-For and X-Forwarded-Proto as they came. Caddy
# writes both itself and drops what the browser claimed. nginx must not take the
# client's address from them: `allow` would then judge that address.
{ config, ... }:
let
  inherit (config.flake.lib) books hosts vars;
in
{
  flake.modules.nixos.ironstar-stage-address =
    { config, ... }:
    let
      stage = config.vanixiets.ironstar.stage;
    in
    {
      services.nginx.virtualHosts.${stage.signIn.domain} = {
        listen = [
          {
            addr = "[::]";
            inherit (books) port;
          }
        ];
        extraConfig = ''
          allow ${hosts.cinnabar.address};
          deny all;
        '';
        # It answers everybody, and says which version runs.
        locations."/health".return = "404";
        locations."/" = {
          proxyPass = "http://127.0.0.1:${toString stage.port}";
          recommendedProxySettings = false;
          extraConfig = ''
            proxy_http_version 1.1;
            proxy_set_header Host $host;
            proxy_set_header X-Forwarded-For $http_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto $http_x_forwarded_proto;
            # Not needed, and Caddy lets the first and the last through as the
            # browser wrote them.
            proxy_set_header X-Real-IP "";
            proxy_set_header X-Forwarded-Host "";
            proxy_set_header X-Forwarded-Server "";
            proxy_set_header Forwarded "";
            # An open page is one long answer, of which each part counts at
            # once. ironstar sends something every 15 seconds.
            proxy_buffering off;
            proxy_read_timeout 60s;
            gzip off;
          '';
        };
      };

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
