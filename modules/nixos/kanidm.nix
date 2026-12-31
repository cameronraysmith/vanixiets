# kanidm IdP for magnetite: server scaffold + nginx-fronted TLS + OAuth2 synapse client.
#
# Shape: nginx terminates public TLS via ACME (enableACME = true on the kanidm
# vhost) and reverse-proxies to kanidm bound on 127.0.0.1:8443. kanidm reads the
# same cert material from the filesystem at ${certs.directory}/{fullchain,key}.pem.
# Access to it is granted by adding the kanidm service to the cert's ACL group via
# SupplementaryGroups = [ certs.group ]. This matches the canonical pattern in
# clan-infra/modules/web02/kanidm.nix and
# jfly-clan-snow/machines/fflewddur/kanidm/default.nix. Reading cert material from
# the filesystem rather than via LoadCredential avoids two nixpkgs ACME assertions
# that LoadCredential alone failed at deploy time. Reading it from the filesystem
# has no rotation downside, since kanidm holds the TLS chain in process memory and
# requires restart for rotation either way. Hostname is a literal FQDN; the
# package is the 1.12 release with secret provisioning.
#
# `vanixiets.secrets` entries (admin-password, idm-admin-password, oauth2-synapse)
# declared inline below; admin passwords are wired into
# services.kanidm.provision.{admin,idmAdmin}PasswordFile, and the oauth2 secret
# is bound to services.kanidm.provision.systems.oauth2.synapse.basicSecretFile.
# The oauth2-synapse generator declares restartUnits = [ "kanidm.service"
# "matrix-synapse.service" ], because LoadCredential copies a secret only when
# the unit starts. Both restarts are required: kanidm re-runs provision to
# update the OAuth2 RS database,
# matrix-synapse re-reads the secret via LoadCredential.
#
# Cameron's kanidm account is intentionally not declared via provision.persons
# (declarative person records are destructive on re-provision); creation is
# operational.
{
  config,
  lib,
  ...
}:
let
  inherit (config.flake.lib) vars;
  brandLogo = config.flake.brand.logo;
  inherit (config.flake.lib) fleet webServices;

  # A card on Kanidm's page of applications for a service that keeps its own
  # sign-in. Kanidm lists only OAuth2 clients, so the card is an unused one. A
  # person outside perses_users neither sees nor can use it.
  #
  # What it could give: Kanidm sends a code to `url` alone and asks the person
  # first. It exchanges the code only with the PKCE verifier, which it always
  # demands of a public client. The token then says who the person is and opens
  # nothing, because Kanidm's own API takes only tokens signed with the domain's
  # key. `link` is a scope without a meaning, so Kanidm refuses a request for
  # `openid` or `email`.
  linkCard =
    {
      displayName,
      url,
      imageFile ? null,
    }:
    {
      public = true;
      inherit displayName imageFile;
      originUrl = url;
      originLanding = url;
      scopeMaps.perses_users = [ "link" ];
    };
in
{
  flake.modules.nixos.kanidm =
    {
      config,
      pkgs,
      lib,
      ...
    }:
    let
      domain = "accounts.scientistexperience.net";
      certs = config.security.acme.certs."${domain}";
    in
    {
      assertions = [
        {
          assertion = lib.any (
            client:
            webServices.${domain}.visit.path == "/oauth2/openid/${client}/.well-known/openid-configuration"
          ) (lib.attrNames config.services.kanidm.provision.systems.oauth2);
          message = "kanidm: flake.fleet.webServices.\"${domain}\".visit asks for the discovery document of a client that Kanidm does not have, so WebSiteUnreachable would fire; name one of services.kanidm.provision.systems.oauth2.";
        }
      ];

      # Admin password: auto-generated via xkcdpass at >80 bits entropy
      # (7 words × ~12.82 bits/word ≈ 89.7 bits, well above the 80-bit floor for
      # passphrases with any online attack surface). restartUnits propagates
      # secret rotation into a kanidm.service restart, so the postStartScript's
      # `kanidmd scripting recover-account` re-runs with the new file contents
      # at deploy time rather than waiting for the next reboot. Without this,
      # `clan machines update magnetite` would leave the new password on disk
      # while the running kanidm still has the old password in its database.
      vanixiets.secrets.kanidm-admin-password = {
        files."password" = {
          secret = true;
          owner = "kanidm";
          group = "kanidm";
          mode = "0440";
          restartUnits = [ "kanidm.service" ];
        };
        runtimeInputs = [ pkgs.xkcdpass ];
        script = ''
          xkcdpass --numwords 7 --delimiter - > "$out/password"
        '';
      };

      # idm_admin password: auto-generated via xkcdpass at >80 bits entropy
      # (7 words × ~12.82 bits/word ≈ 89.7 bits). idm_admin is the operator-tier
      # account used by kanidm-provision (kanidm.service ExecStartPost) for
      # declarative entity management (oauth2 systems, groups). restartUnits
      # ensures rotation re-runs provision against the new credential.
      vanixiets.secrets.kanidm-idm-admin-password = {
        files."password" = {
          secret = true;
          owner = "kanidm";
          group = "kanidm";
          mode = "0440";
          restartUnits = [ "kanidm.service" ];
        };
        runtimeInputs = [ pkgs.xkcdpass ];
        script = ''
          xkcdpass --numwords 7 --delimiter - > "$out/password"
        '';
      };

      # Synapse OAuth2 client basic-auth secret: openssl-random hex. Owned by
      # kanidm:kanidm because kanidm-provision (kanidm.service ExecStartPost)
      # reads the file directly as the kanidm user to upload the basic_secret
      # to the OAuth2 resource server. The matrix-synapse OIDC client consumes
      # the same file via LoadCredential in modules/nixos/matrix.nix;
      # LoadCredential is staged by systemd as root before privilege drop, so
      # the source-file ownership does not constrain the client side.
      # restartUnits propagates secret rotation through two channels. The restart
      # of kanidm.service makes kanidm-provision (ExecStartPost) re-upload the new
      # basic_secret to kanidm's OAuth2 resource server database. The restart of
      # matrix-synapse.service makes the synapse OIDC client pick up the new secret
      # via LoadCredential (which snapshots at unit-start). Without the
      # kanidm.service restart, the rotated secret reaches matrix-synapse but
      # kanidm's database still holds the old secret, breaking OAuth2 token exchange
      # with invalid_client.
      vanixiets.secrets.kanidm-oauth2-synapse = {
        files."secret" = {
          secret = true;
          owner = "kanidm";
          group = "kanidm";
          mode = "0400";
          restartUnits = [
            "kanidm.service"
            "matrix-synapse.service"
          ];
        };
        runtimeInputs = [ pkgs.openssl ];
        script = ''
          openssl rand -hex 32 > "$out/secret"
        '';
      };

      vanixiets.secrets.kanidm-oauth2-omnigent = {
        files = {
          secret = {
            secret = true;
            owner = "kanidm";
            group = "kanidm";
            mode = "0400";
            restartUnits = [
              "kanidm.service"
              "omnigent.service"
            ];
          };
          env = {
            secret = true;
            owner = "omnigent";
            group = "omnigent";
            mode = "0400";
            restartUnits = [
              "kanidm.service"
              "omnigent.service"
            ];
          };
        };
        runtimeInputs = [ pkgs.openssl ];
        script = ''
          secret="$(openssl rand -hex 32)"
          printf '%s' "$secret" > "$out/secret"
          printf 'OMNIGENT_OIDC_CLIENT_SECRET=%s\n' "$secret" > "$out/env"
        '';
      };

      # The Perses client secret, read by Kanidm's provisioning and loaded by
      # perses.service as the credential kanidm-client-secret; written
      # without a newline so both read the same value.
      vanixiets.secrets.kanidm-oauth2-perses = {
        files.secret = {
          secret = true;
          owner = "kanidm";
          group = "kanidm";
          mode = "0400";
          restartUnits = [
            "kanidm.service"
            "perses.service"
          ];
        };
        runtimeInputs = [ pkgs.openssl ];
        script = ''
          printf '%s' "$(openssl rand -hex 32)" > "$out/secret"
        '';
      };

      # The Gitea client secret, read by Kanidm's provisioning and loaded by
      # gitea.service, which writes it to its database at each start.
      vanixiets.secrets.kanidm-oauth2-gitea = {
        files.secret = {
          secret = true;
          owner = "kanidm";
          group = "kanidm";
          mode = "0400";
          restartUnits = [
            "kanidm.service"
            "gitea.service"
          ];
        };
        runtimeInputs = [ pkgs.openssl ];
        script = ''
          printf '%s' "$(openssl rand -hex 32)" > "$out/secret"
        '';
      };

      services.kanidm = {
        package = pkgs.kanidmWithSecretProvisioning_1_12;

        server.enable = true;

        server.settings = {
          inherit domain;
          origin = "https://${domain}";

          # Loopback bind; nginx fronts public TLS.
          bindaddress = "127.0.0.1:8443";

          # See real client IPs through the nginx reverse-proxy hop on 127.0.0.1.
          # V2 schema (nixpkgs forces version = "2"): legacy boolean
          # trust_x_forward_for was removed; trust is now expressed as a list
          # of CIDRs from which X-Forwarded-For is honored.
          http_client_address_info = {
            x-forward-for = [ "127.0.0.1" ];
          };

          # Cert material read directly from the ACME state directory; access
          # granted via SupplementaryGroups on the kanidm unit (see below). This
          # matches clan-infra/web02 and jfly-clan-snow/fflewddur.
          tls_chain = "${certs.directory}/fullchain.pem";
          tls_key = "${certs.directory}/key.pem";

          # nixpkgs emits path and schedule, but defaults versions to 0, which the
          # module treats as "backups disabled" (nixos/modules/services/security/
          # kanidm.nix: enableServerBackup gates on versions != 0).
          online_backup.versions = 7;
          # restic-backups-postgresql uploads the newest backup at 02:30 UTC
          # (./postgresql-backup.nix), so this one must be finished by then.
          online_backup.schedule = "00 02 * * *";

          # nixpkgs sets this unconditionally to a derivation (the linkFarm of
          # entryManagement.migrations), and its own null filter
          # (filterAttrsRecursive) walks into that derivation's stdenv, raising
          # every deprecated stdenv.is* warning on each evaluation. The same
          # empty directory as a string renders the identical server.toml.
          # Declaring migrations lifts this and restores nixpkgs' value.
          migration_path = lib.mkIf (config.services.kanidm.server.entryManagement.migrations == { }) (
            lib.mkForce "${pkgs.linkFarm "kanidm-entry-management" [ ]}"
          );
        };

        provision = {
          enable = true;

          # Destructive removal of state-only entities is disabled until cameron's
          # account is migrated.
          autoRemove = false;

          # Admin / idm_admin passwords from the `vanixiets.secrets` entries above.
          adminPasswordFile = config.vanixiets.secrets.kanidm-admin-password.files."password".path;
          idmAdminPasswordFile = config.vanixiets.secrets.kanidm-idm-admin-password.files."password".path;

          groups = {
            # Group declared as a stub (members = [ ]) so it exists for
            # scopeMaps.matrix_users to reference. Membership is managed operationally via
            # `kanidm group add-members matrix_users <user>` because cameron's person record
            # is operational, so no declared person exists for `members` to name.
            # overwriteMembers = false preserves
            # operationally-added members across re-provisions. Reference patterns:
            # clan-infra/modules/web02/kanidm.nix:38-39 ("Don't declare any users here") and
            # jfly-clan-snow/fflewddur/kanidm:71 (overwriteMembers = false for imperative mgmt).
            matrix_users = {
              members = [ ];
              overwriteMembers = false;
            };
            omnigent_users = {
              members = [ ];
              overwriteMembers = false;
            };
            # Its members see the dashboards and the link cards, and may start
            # Gitea's sign-in, which opens an account only by its holder's link.
            perses_users = {
              members = [ ];
              overwriteMembers = false;
            };
          };

          systems.oauth2.synapse = {
            displayName = "Matrix";
            originUrl = "https://matrix.scientistexperience.net/_synapse/client/oidc/callback";
            # Direct matrix_users from the kanidm WebUI app tile to Cinny with
            # this homeserver pre-populated. Cinny documents a /login/<homeserver>
            # URL convention that selects the homeserver in one click (no manual
            # entry on first visit); the equivalent convention is not documented
            # for app.element.io. The client choice (Cinny) is decoupled from the
            # tile branding (see imageFile below) so the latter remains valid if
            # the landing target is later changed to a different matrix client.
            originLanding = "https://app.cinny.in/login/matrix.scientistexperience.net";
            # Client-agnostic matrix protocol logo for the tile: the tile name is
            # "Matrix" (the protocol) and the click destination is one specific
            # matrix client (Cinny today, possibly another later). Using the
            # protocol logo rather than a client-specific icon decouples the tile
            # branding from the client choice. Kanidm's page is light or dark by
            # the same browser setting that the file reads.
            imageFile = ./kanidm/matrix-logo.svg;
            preferShortUsername = true;
            scopeMaps.matrix_users = [
              "openid"
              "profile"
              "email"
            ];
            basicSecretFile = config.vanixiets.secrets.kanidm-oauth2-synapse.files."secret".path;
          };

          systems.oauth2.omnigent = {
            displayName = "Omnigent";
            originUrl = "https://omni.scientistexperience.net/auth/callback";
            originLanding = "https://omni.scientistexperience.net";
            # docs/images/omnigent-logo.svg is the 1024x1024 square mark.
            # The platform-assets 1734x454 wordmark renders poorly in a square tile;
            # favicon/vscode copies are only 32x32.
            imageFile = pkgs.fetchurl {
              url = "https://raw.githubusercontent.com/omnigent-ai/omnigent/ea89e38cb2488c003cec06ae123640be0c97eb5d/docs/images/omnigent-logo.svg";
              hash = "sha256-ugW4JnZsXeq4nd/MTxbQnLg/7b7lVLUmceNcicj52fs=";
            };
            preferShortUsername = true;
            scopeMaps.omnigent_users = [
              "openid"
              "profile"
              "email"
            ];
            basicSecretFile = config.vanixiets.secrets.kanidm-oauth2-omnigent.files.secret.path;
          };

          # The scope map is the group gate: Kanidm refuses an authorization
          # whose scopes no group of the person maps, so only perses_users
          # members reach Perses.
          systems.oauth2.perses = {
            displayName = "Observability";
            originUrl = "https://obs.scientistexperience.net/api/auth/providers/oidc/kanidm/callback";
            originLanding = "https://obs.scientistexperience.net/";
            # The cropped Perses mark at the v0.55.0 commit.
            imageFile = pkgs.fetchurl {
              url = "https://raw.githubusercontent.com/perses/perses/bfaf3ce26d8b36397efb41ce185197a6e22f28b1/docs/images/perses_logo_cropped.svg";
              hash = "sha256-8hLSMQekM6OfRq1SXh+fqdFaQcIH7jHEkqJfTfKfalo=";
            };
            preferShortUsername = true;
            scopeMaps.perses_users = [
              "openid"
              "profile"
              "email"
            ];
            basicSecretFile = config.vanixiets.secrets.kanidm-oauth2-perses.files.secret.path;
          };

          # `openid` alone: Gitea knows a linked person by the subject, and
          # needs neither name nor mail address from Kanidm. The tile starts
          # the sign-in. Kanidm takes originLanding as a second redirect
          # address beside originUrl, so both are Gitea's.
          systems.oauth2.gitea = {
            displayName = "Gitea";
            originUrl = "https://git.scientistexperience.net/user/oauth2/kanidm/callback";
            originLanding = "https://git.scientistexperience.net/user/oauth2/kanidm";
            # assets/logo.svg at the v28.5.0 commit.
            imageFile = pkgs.fetchurl {
              url = "https://raw.githubusercontent.com/go-gitea/gitea/e8593fc0200c32cf9a6511de73fe87d93f8fceb2/assets/logo.svg";
              hash = "sha256-RsC3Uwh+bWh9LKLVJn2aY15dIoWOWpnXZzkgGZxyJvM=";
            };
            preferShortUsername = true;
            # Gitea does not send a PKCE challenge when it signs people in through
            # another provider, and Kanidm refuses a request without one. The
            # client secret and the `state` value still protect the exchange.
            allowInsecureClientDisablePkce = true;
            scopeMaps.perses_users = [ "openid" ];
            basicSecretFile = config.vanixiets.secrets.kanidm-oauth2-gitea.files.secret.path;
          };

          systems.oauth2.portal-card = linkCard {
            displayName = "All sites";
            url = "https://portal.${fleet.siteDomain}/";
            imageFile = ./kanidm/portal.svg;
          };

          systems.oauth2.nixbot-card = linkCard {
            displayName = "nixbot";
            url = "https://nixbot.scientistexperience.net/";
            # The page icon at the commit of the nixbot input.
            imageFile = pkgs.fetchurl {
              name = "nixbot.svg";
              url = "https://raw.githubusercontent.com/Mic92/nixbot/21b4bfd2c669e576d98c4ebe7587671d1c4c59fc/nixbot/nixbot/web/static/favicon.svg";
              hash = "sha256-+pl+QaAkQYOgoQjV8FVxvoR5F8njticaP7PtCMFqbJ8=";
            };
          };

          # gitea-mq has no logo, so the card shows Kanidm's general picture.
          # Its page answers members of the mesh alone.
          systems.oauth2.merge-queue-card = linkCard {
            displayName = "Merge queue";
            url = "https://mq.scientistexperience.net/";
          };

          # The page answers members of the mesh alone. Without a sign-in it
          # shows the topics open to read, of which this is the alerts' one.
          systems.oauth2.ntfy-card = linkCard {
            displayName = "ntfy";
            url = "https://ntfy.${fleet.domain}/fleet-alerts";
            # web/src/img/ntfy.svg at the v2.39.0 commit.
            imageFile = pkgs.fetchurl {
              url = "https://raw.githubusercontent.com/binwiederhier/ntfy/052c966959cb0706943aed8359a0e627c2535d3e/web/src/img/ntfy.svg";
              hash = "sha256-16vwe1pkImEYVpn0wqadnGT/d0kuKhiSd4PpA5o/9l4=";
            };
          };
        };
      };

      # Single ACME cert serves both nginx (public leg) and kanidm (loopback leg).
      # postRun restarts kanidm so cert rotation is picked up by the in-process TLS
      # loop (LoadCredential snapshots cert material at unit-start).
      security.acme.certs.${domain} = {
        postRun = "systemctl restart kanidm.service";
      };

      # Order kanidm after the ACME cert unit; grant filesystem access to the
      # cert material via SupplementaryGroups (clan-infra/web02 pattern).
      systemd.services.kanidm = {
        after = [ "acme-${domain}.service" ];
        serviceConfig.SupplementaryGroups = [ certs.group ];
      };

      # Site-level branding (display name + logo) is not exposed by kanidm-provision,
      # so it's applied imperatively via the admin REST API after kanidm-provision
      # completes. The unit reads the admin password via systemd LoadCredential and
      # uses the kanidm CLI's KANIDM_PASSWORD env-var (non-interactive). Display name
      # is a single space to suppress the default "Kanidm <domain>" header text; the
      # logo carries the brand alone.
      systemd.services.kanidm-site-branding = {
        description = "Apply kanidm site-level branding (display name + logo)";
        after = [ "kanidm.service" ];
        wants = [ "kanidm.service" ];
        wantedBy = [ "multi-user.target" ];
        path = [
          # Upstream requires the CLI to match the server minor exactly, so this
          # derives from the server package rather than pinning independently.
          config.services.kanidm.package
          pkgs.curl
        ];
        environment = {
          KANIDM_URL = "https://${domain}";
          KANIDM_NAME = "admin";
          KANIDM_TOKEN_CACHE_PATH = "%t/kanidm-site-branding/tokens";
          KANIDM_CA_PATH = "${certs.directory}/fullchain.pem";
        };
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          LoadCredential = "admin-password:${
            config.vanixiets.secrets.kanidm-admin-password.files."password".path
          }";
          RuntimeDirectory = "kanidm-site-branding";
          RuntimeDirectoryMode = "0700";
        };
        script = ''
          export KANIDM_PASSWORD
          KANIDM_PASSWORD="$(< "$CREDENTIALS_DIRECTORY/admin-password")"

          for _ in $(seq 30); do
            if curl -sSf --max-time 1 --cacert "$KANIDM_CA_PATH" \
                "https://${domain}/status" >/dev/null 2>&1; then
              break
            fi
            sleep 1
          done

          kanidm login
          kanidm system domain set-displayname " "
          kanidm system domain set-image ${brandLogo}
        '';
      };

      services.nginx.virtualHosts.${domain} = {
        enableACME = true;
        forceSSL = true;
        locations."= /pkg/override.css" = {
          alias = "${./kanidm/look.css}";
          extraConfig = ''
            # Kanidm's pages add a number that changes with its version, not with this file.
            if_modified_since off;
            add_header Last-Modified "";
            add_header Cache-Control no-store always;
            add_header X-Content-Type-Options nosniff always;
          '';
        };
        locations."/" = {
          proxyPass = "https://127.0.0.1:8443";
          proxyWebsockets = true;
          extraConfig = ''
            # kanidm's loopback TLS uses an ACME cert valid only for the public
            # name; proxy_ssl_verify off avoids upstream-cert hostname checks
            # against 127.0.0.1.
            proxy_ssl_verify off;
          '';
        };
      };
    };

  # A secret that is declared but not committed evaluates all the same. Kanidm's
  # provisioning then fails on the missing file, and nobody signs in to any app.
  fleetObligations.kanidmSecrets = {
    classes = [ "nixos" ];
    failures =
      machine: hostConfig:
      lib.concatLists (
        lib.mapAttrsToList (
          generator: secret:
          lib.optional
            (
              hostConfig.services.kanidm.provision.enable
              && lib.hasPrefix "kanidm-" generator
              && !lib.all (file: vars.exists { inherit machine generator file; }) (lib.attrNames secret.files)
            )
            "`${generator}` is not in the repository; `clan vars generate ${machine} --generator ${generator}` makes it"
        ) hostConfig.vanixiets.secrets
      );
  };

  # accounts.scientistexperience.net is public, and each value below is
  # accepted there: the admin logins and the OAuth2 client secrets.
  flake.secretRotation.secrets = {
    "vars:kanidm-admin-password" = {
      origin = "generated";
      place = "clan";
      procedure = "regenerate";
      class = "service-shared";
      risk = "outside";
    };
    "vars:kanidm-idm-admin-password" = {
      origin = "generated";
      place = "clan";
      procedure = "regenerate";
      class = "service-shared";
      risk = "outside";
    };
    "vars:kanidm-oauth2-gitea" = {
      origin = "generated";
      place = "clan";
      procedure = "regenerate";
      class = "service-shared";
      risk = "outside";
    };
    "vars:kanidm-oauth2-omnigent" = {
      origin = "generated";
      place = "clan";
      procedure = "regenerate";
      class = "service-shared";
      risk = "outside";
    };
    "vars:kanidm-oauth2-perses" = {
      origin = "generated";
      place = "clan";
      procedure = "regenerate";
      class = "service-shared";
      risk = "outside";
    };
    "vars:kanidm-oauth2-synapse" = {
      origin = "generated";
      place = "clan";
      procedure = "regenerate";
      class = "service-shared";
      risk = "outside";
    };
  };
}
