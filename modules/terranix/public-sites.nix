# The bucket sciexp-public-sites at Cloudflare R2, which holds public static
# websites, and the rules that lead each address to its own folder there.
{ config, lib, ... }:
let
  inherit (config.flake.lib) books;

  # The addresses. Other names of the zone must stay out of the rules: the build
  # cache answers there too.
  publicSites = [ "docs.ironstar.scientistexperience.net" ];
  isPublicSite = "lower(http.host) in {${
    lib.concatMapStringsSep " " (host: ''"${host}"'') publicSites
  }}";
in
{
  flake.modules.terranix.cloudflare =
    { config, lib, ... }:
    {
      # Made by hand together with its key, which needs it to exist.
      import = [
        {
          to = "cloudflare_r2_bucket.sciexp-public-sites";
          id = "1ece4a9a8f092f8cbdd679d22b9ecb1f/sciexp-public-sites/default";
        }
      ];

      # The public static websites. nixbot fills the bucket, each site into a
      # folder with the name of its address, with a key that reaches nothing
      # else. An attached address is what makes a site public.
      resource.cloudflare_r2_bucket.sciexp-public-sites = {
        account_id = config.data.cloudflare_zone.scientistexperience "account.id";
        name = "sciexp-public-sites";
        location = "enam";
        lifecycle.prevent_destroy = true;
      };

      # Cloudflare's own address for the bucket (r2.dev) knows neither our
      # headers nor the folders.
      resource.cloudflare_r2_managed_domain.sciexp-public-sites = {
        account_id = config.data.cloudflare_zone.scientistexperience "account.id";
        bucket_name = config.resource.cloudflare_r2_bucket.sciexp-public-sites "name";
        enabled = false;
      };

      # A zone has one ruleset for each phase. This one alone keeps an address
      # to its own folder: it puts the address in front of every path.
      resource.cloudflare_ruleset.site-folders = {
        zone_id = config.data.cloudflare_zone.scientistexperience "id";
        name = "Folders of the public sites";
        description = "An address shows its own folder of sciexp-public-sites";
        kind = "zone";
        phase = "http_request_transform";
        rules = [
          {
            description = "A path that ends in / is that folder's index.html";
            expression = ''(${isPublicSite} and ends_with(http.request.uri.path, "/"))'';
            action = "rewrite";
            action_parameters.uri.path.expression = ''concat("/", lower(http.host), http.request.uri.path, "index.html")'';
          }
          {
            description = "Every other path";
            expression = ''(${isPublicSite} and not ends_with(http.request.uri.path, "/"))'';
            action = "rewrite";
            action_parameters.uri.path.expression = ''concat("/", lower(http.host), http.request.uri.path)'';
          }
        ];
      };

      resource.cloudflare_ruleset.site-headers = {
        zone_id = config.data.cloudflare_zone.scientistexperience "id";
        name = "Response headers of the public sites";
        description = "The headers that the books have inside the mesh too";
        kind = "zone";
        phase = "http_response_headers_transform";
        rules = [
          {
            description = "What a browser may do with a page";
            expression = "(${isPublicSite})";
            action = "rewrite";
            action_parameters.headers = lib.mapAttrs (_: value: {
              operation = "set";
              inherit value;
            }) books.headers;
          }
        ];
      };

      # The zone's one ruleset for caching is in cloudflare.nix. Without this rule
      # the zone tells a browser to keep a style or a script for four hours,
      # whatever the file itself says, and a new page would get an old style.
      resource.cloudflare_ruleset.nix-cache-settings.rules = [
        {
          description = "A browser asks again as each file of a public site says";
          expression = "(${isPublicSite})";
          action = "set_cache_settings";
          action_parameters.browser_ttl.mode = "respect_origin";
        }
      ];

      # Cloudflare would replace each mail address in a page with a script.
      resource.cloudflare_zone_setting.mail-addresses = {
        zone_id = config.data.cloudflare_zone.scientistexperience "id";
        setting_id = "email_obfuscation";
        value = "off";
      };

      # Attached last, so that no page is ever shown without its folder and
      # headers. An address that is attached by hand has neither.
      resource.cloudflare_r2_custom_domain = lib.listToAttrs (
        map (
          host:
          lib.nameValuePair (lib.replaceStrings [ "." ] [ "-" ] host) {
            account_id = config.data.cloudflare_zone.scientistexperience "account.id";
            bucket_name = config.resource.cloudflare_r2_bucket.sciexp-public-sites "name";
            domain = host;
            zone_id = config.data.cloudflare_zone.scientistexperience "id";
            enabled = true;
            min_tls = "1.2";
            depends_on = [
              "cloudflare_ruleset.site-folders"
              "cloudflare_ruleset.site-headers"
            ];
          }
        ) publicSites
      );
    };
}
