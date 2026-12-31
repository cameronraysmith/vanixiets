{ self, ... }:
{
  flake.modules.terranix.cloudflare =
    {
      config,
      pkgs,
      lib,
      ...
    }:
    let
      secret = self.lib.terranixSecret pkgs;
    in
    {
      # Required provider
      terraform.required_providers.cloudflare.source = "cloudflare/cloudflare";

      data.external.cloudflare-api-token = secret.source "cloudflare-api-token";

      # Configure provider
      provider.cloudflare.api_token = config.data.external.cloudflare-api-token "result.secret";

      # Zone data source for scientistexperience.net
      data.cloudflare_zone.scientistexperience = {
        filter = {
          name = "scientistexperience.net";
        };
      };

      # The plan shows it: a zone takes one ruleset for each phase, and one made
      # by hand is not in the state.
      data.cloudflare_rulesets.scientistexperience.zone_id = config.data.cloudflare_zone.scientistexperience "id";
      output.zone-rulesets.value = "\${[for r in data.cloudflare_rulesets.scientistexperience.rulesets : \"\${r.phase}: \${r.name}\" if r.kind == \"zone\"]}";

      # R2 bucket for nix binary cache (niks3)
      resource.cloudflare_r2_bucket.sciexp-nix-cache = {
        account_id = config.data.cloudflare_zone.scientistexperience "account.id";
        name = "sciexp-nix-cache";
        location = "enam";
      };

      # Shared R2 bucket `sciexp`, created outside terraform and adopted here.
      import = [
        {
          to = "cloudflare_r2_bucket.sciexp";
          id = "1ece4a9a8f092f8cbdd679d22b9ecb1f/sciexp/default";
        }
      ];

      resource.cloudflare_r2_bucket.sciexp = {
        account_id = config.data.cloudflare_zone.scientistexperience "account.id";
        name = "sciexp";
        location = "enam";
        lifecycle.prevent_destroy = true;
      };

      # Object lifecycle rules for `sciexp`. These rules are bucket-wide and this
      # resource owns ALL of them: any rule not listed here is removed on apply,
      # so other sciexp writers add their rules here. The API returns rules sorted
      # by id, so they are declared in that order to avoid a perpetual diff.
      resource.cloudflare_r2_bucket_lifecycle.sciexp = {
        account_id = config.data.cloudflare_zone.scientistexperience "account.id";
        bucket_name = config.resource.cloudflare_r2_bucket.sciexp "name";
        rules = lib.sort (a: b: a.id < b.id) (
          [
            {
              id = "Default Multipart Abort Rule";
              enabled = true;
              conditions.prefix = "";
              abort_multipart_uploads_transition.condition = {
                type = "Age";
                max_age = 604800; # 7 days
              };
            }
          ]
          ++
            map
              (
                { tier, max_age }:
                {
                  id = "vanixiets browser evidence ${tier}";
                  enabled = true;
                  conditions.prefix = "projects/vanixiets/browser-evidence/${tier}/";
                  delete_objects_transition.condition = {
                    type = "Age";
                    inherit max_age;
                  };
                }
              )
              [
                {
                  tier = "ttl-30d";
                  max_age = 2592000;
                }
                {
                  tier = "ttl-90d";
                  max_age = 7776000;
                }
                {
                  tier = "ttl-365d";
                  max_age = 31536000;
                }
              ]
          # Retired OmniGraph cluster roots, deleted a day after the rules
          # reach the bucket: their cluster state and graphs, and their
          # bootstrap markers (modules/lib/omnigraph-cluster-roots.nix).
          ++ ((import ../lib/omnigraph-cluster-roots.nix { inherit lib; }).flake.lib.omnigraphClusterRoots)
            .lifecycleRules
        );
      };

      # R2 bucket for nightly PostgreSQL backups (openspec change
      # back-up-postgresql-off-host, design D6, D7, D9): one restic repository
      # per host under the host's name. Each is written by
      # restic-backups-postgresql (modules/nixos/postgresql-backup.nix,
      # flake.lib.postgresqlBackup.bucket) with a token scoped to this bucket
      # alone, minted by hand. restic owns every deletion in it through its
      # prune, and deleting a pack behind restic's back corrupts the repository,
      # so no lifecycle rule that deletes objects by age may be added here.
      resource.cloudflare_r2_bucket.sciexp-postgresql-backup = {
        account_id = config.data.cloudflare_zone.scientistexperience "account.id";
        name = "sciexp-postgresql-backup";
        location = "enam";
        lifecycle.prevent_destroy = true;
      };

      # R2 bucket for nightly backups of local omnigraph roots (openspec
      # change serve-omnigraph-from-local-disk, design D5): one restic
      # repository per host under the host's name. Each is written by
      # restic-backups-omnigraph (modules/nixos/omnigraph-backup.nix,
      # flake.lib.omnigraphBackup.bucket) with a token scoped to this bucket
      # alone, minted by hand. restic owns every deletion in it through its
      # prune, so no lifecycle rule that deletes objects by age may be added
      # here.
      resource.cloudflare_r2_bucket.sciexp-omnigraph-backup = {
        account_id = config.data.cloudflare_zone.scientistexperience "account.id";
        name = "sciexp-omnigraph-backup";
        location = "enam";
        lifecycle.prevent_destroy = true;
      };

      # DNS CNAME record for niks3 cache endpoint (resolves to magnetite)
      resource.cloudflare_dns_record.niks3 = {
        zone_id = config.data.cloudflare_zone.scientistexperience "id";
        name = "niks3.scientistexperience.net";
        type = "CNAME";
        content = "magnetite.scientistexperience.net";
        ttl = 1; # automatic
        proxied = false;
      };

      # DNS CNAME record for nixbot CI endpoint (resolves to magnetite)
      resource.cloudflare_dns_record.nixbot = {
        zone_id = config.data.cloudflare_zone.scientistexperience "id";
        name = "nixbot.scientistexperience.net";
        type = "CNAME";
        content = "magnetite.scientistexperience.net";
        ttl = 1; # automatic
        proxied = false;
      };

      resource.cloudflare_dns_record.mq = {
        zone_id = config.data.cloudflare_zone.scientistexperience "id";
        name = "mq.scientistexperience.net";
        type = "CNAME";
        content = "magnetite.scientistexperience.net";
        ttl = 1;
        proxied = false;
      };

      # DNS CNAME record for Gitea forge endpoint (resolves to magnetite)
      resource.cloudflare_dns_record.git = {
        zone_id = config.data.cloudflare_zone.scientistexperience "id";
        name = "git.scientistexperience.net";
        type = "CNAME";
        content = "magnetite.scientistexperience.net";
        ttl = 1; # automatic
        proxied = false;
      };

      # DNS CNAME record for Matrix/Synapse homeserver endpoint (resolves to magnetite)
      resource.cloudflare_dns_record.matrix = {
        zone_id = config.data.cloudflare_zone.scientistexperience "id";
        name = "matrix.scientistexperience.net";
        type = "CNAME";
        content = "magnetite.scientistexperience.net";
        ttl = 1; # automatic
        proxied = false;
      };

      # DNS CNAME record for kanidm IdP endpoint (resolves to magnetite)
      # Uses literal FQDN per ADR-0023 service hostname convention.
      resource.cloudflare_dns_record.accounts = {
        zone_id = config.data.cloudflare_zone.scientistexperience "id";
        name = "accounts.scientistexperience.net";
        type = "CNAME";
        content = "magnetite.scientistexperience.net";
        ttl = 1; # automatic
        proxied = false;
      };

      resource.cloudflare_dns_record.omni = {
        zone_id = config.data.cloudflare_zone.scientistexperience "id";
        name = "omni.scientistexperience.net";
        type = "CNAME";
        content = "magnetite.scientistexperience.net";
        ttl = 1;
        proxied = false;
      };

      # The Perses dashboard service (CAM-73); unproxied, so nginx on
      # magnetite answers ACME HTTP-01 for obs. itself.
      resource.cloudflare_dns_record.obs = {
        zone_id = config.data.cloudflare_zone.scientistexperience "id";
        name = "obs.scientistexperience.net";
        type = "CNAME";
        content = "magnetite.scientistexperience.net";
        ttl = 1;
        proxied = false;
      };

      # The sign-in server. nginx refuses it to everybody outside the mesh,
      # which it can judge only while the record is unproxied; its ACME HTTP-01
      # challenge is answered to anyone.
      resource.cloudflare_dns_record.auth = {
        zone_id = config.data.cloudflare_zone.scientistexperience "id";
        name = "auth.scientistexperience.net";
        type = "CNAME";
        content = "magnetite.scientistexperience.net";
        ttl = 1;
        proxied = false;
      };

      # ironstar, refused to everybody outside the mesh as `auth` is.
      resource.cloudflare_dns_record.ironstar = {
        zone_id = config.data.cloudflare_zone.scientistexperience "id";
        name = "ironstar.scientistexperience.net";
        type = "CNAME";
        content = "magnetite.scientistexperience.net";
        ttl = 1;
        proxied = false;
      };

      # totum, refused to everybody outside the mesh as `auth` is.
      resource.cloudflare_dns_record.totum = {
        zone_id = config.data.cloudflare_zone.scientistexperience "id";
        name = "totum.scientistexperience.net";
        type = "CNAME";
        content = "magnetite.scientistexperience.net";
        ttl = 1;
        proxied = false;
      };

      # The files beside totum's questions, such as slides. They run in the
      # browser, so they need a host name apart from the pages'.
      resource.cloudflare_dns_record.totum-files = {
        zone_id = config.data.cloudflare_zone.scientistexperience "id";
        name = "files.totum.scientistexperience.net";
        type = "CNAME";
        content = "magnetite.scientistexperience.net";
        ttl = 1;
        proxied = false;
      };

      # headscale on cinnabar, whose devices need it before they are in its
      # network: open to everybody, and unproxied for its certificate.
      resource.cloudflare_dns_record.headscale = {
        zone_id = config.data.cloudflare_zone.scientistexperience "id";
        name = "headscale.scientistexperience.net";
        type = "A";
        content = config.resource.hcloud_server.cinnabar "ipv4_address";
        ttl = 1;
        proxied = false;
      };

      # A parked service has no record: the sso-gateway is off on magnetite.
      # Reviving it takes a CNAME (unproxied, so ACME issuance works) for the
      # name it is given then (modules/machines/nixos/magnetite/default.nix).

      # For every name that Cloudflare itself answers. Requests to renew a
      # certificate are not redirected.
      resource.cloudflare_zone_setting.always-https = {
        zone_id = config.data.cloudflare_zone.scientistexperience "id";
        setting_id = "always_use_https";
        value = "on";
      };

      # R2 custom domain for public cache access (Cloudflare auto-manages DNS CNAME)
      resource.cloudflare_r2_custom_domain.nix-cache = {
        account_id = config.data.cloudflare_zone.scientistexperience "account.id";
        bucket_name = "sciexp-nix-cache";
        domain = "cache.scientistexperience.net";
        zone_id = config.data.cloudflare_zone.scientistexperience "id";
        enabled = true;
        min_tls = "1.2";
      };

      # Cache rule: cache all nix binary cache objects at the CDN edge
      # .narinfo and nix-cache-info are not in Cloudflare's default cached extensions,
      # so without this rule every narinfo lookup hits R2 directly with no edge caching.
      resource.cloudflare_ruleset.nix-cache-settings = {
        zone_id = config.data.cloudflare_zone.scientistexperience "id";
        name = "Nix binary cache settings";
        description = "Cache all nix binary cache objects on cache.scientistexperience.net";
        kind = "zone";
        phase = "http_request_cache_settings";
        rules = [
          {
            description = "Cache everything for nix binary cache";
            expression = ''(http.host eq "cache.scientistexperience.net")'';
            action = "set_cache_settings";
            action_parameters = {
              edge_ttl = {
                mode = "override_origin";
                default = 86400;
                status_code_ttl = [
                  {
                    status_code_range = {
                      from = 400;
                      to = 499;
                    };
                    value = 60;
                  }
                ];
              };
              cache = true;
            };
          }
        ];
      };

    };

  flake.secretRotation.secrets."sops:cloudflare-api-token" = {
    origin = "issued";
    place = "cloudflare";
    procedure = "reissue-clan-secret";
    class = "cloud-admin";
    ends = "unknown";
    overlap = true;
  };
}
