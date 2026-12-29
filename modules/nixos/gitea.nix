# Gitea self-hosted git forge for magnetite
#
# Declares `vanixiets.secrets` entries for Gitea credentials and configures
# the Gitea service with sign-in through Kanidm and GitHub, PostgreSQL
# database, and nginx reverse proxy.
# Generators define the credential slots; values are populated via:
#   - gitea-github-oauth: manual `clan vars set` (OAuth client credentials from GitHub)
#   - gitea-admin-password: auto-generated (initial admin account password)
#   - kanidm-oauth2-gitea: auto-generated, declared in ./kanidm.nix
#
# A sign-in through a source reaches an existing account only once the two are
# linked. The account's holder links them while signed in, in Settings >
# Security > Manage Linked Accounts. Names and addresses play no part.
{
  config,
  inputs,
  ...
}:
let
  flakeLib = config.flake.lib;
  giteaSshdKeys = config.flake.modules.nixos.gitea-sshd-keys;
in
{
  flake.modules.nixos.gitea =
    {
      config,
      pkgs,
      lib,
      ...
    }:
    let
      giteaExe = lib.getExe config.services.gitea.package;
    in
    {
      imports = [ giteaSshdKeys ];

      # GitHub OAuth credentials (populated manually via clan vars set)
      vanixiets.secrets.gitea-github-oauth = {
        files."client-id" = {
          owner = "gitea";
        };
        files."client-secret" = {
          owner = "gitea";
        };
        script = ''
          echo "Gitea GitHub OAuth: populate via clan vars set" >&2
          exit 1
        '';
      };

      # Admin account password (auto-generated, used for initial account creation)
      vanixiets.secrets.gitea-admin-password = {
        files."password" = {
          owner = "gitea";
        };
        runtimeInputs = [ pkgs.openssl ];
        script = ''
          openssl rand -hex 24 > $out/password
        '';
      };

      # Gitea service configuration
      services.gitea = {
        enable = true;

        # Gitea's own change that adds `--secret-file`, which keeps a client
        # secret out of the command's arguments, where every local account
        # reads it. Gitea 29.0.0 has it, and the assertion below ends this
        # override there.
        package = pkgs.gitea.overrideAttrs (old: {
          patches = (old.patches or [ ]) ++ [
            (pkgs.fetchpatch {
              url = "https://github.com/go-gitea/gitea/commit/c7f2314009e7d65b5f2a0535dc5689a3dba147ea.patch";
              includes = [
                "cmd/admin_auth_oauth.go"
                "cmd/helper.go"
              ];
              hash = "sha256-zY1bqMFCsgqjmiQqtOzBvI3NwmKtSESRLvoFvmsYaR8=";
            })
          ];
        });

        # PostgreSQL database (shared instance with nixbot and niks3)
        database = {
          type = "postgres";
          host = "/run/postgresql";
          port = 5432;
        };

        # Large file storage
        lfs.enable = true;

        settings = {
          server = {
            HTTP_PORT = 3002;
            ROOT_URL = "https://git.scientistexperience.net";
            LANDING_PAGE = "explore";
          };

          # On by default in Gitea; CI runs through nixbot.
          actions.ENABLED = false;

          # Minimal logging
          log.LEVEL = "Error";

          # The administrator creates the forge's accounts; Kanidm and GitHub
          # sign in to those linked to them. Gitea's automatic registration
          # does not read DISABLE_REGISTRATION, so both are set.
          service.DISABLE_REGISTRATION = true;

          # OAuth2 client settings (Gitea as OAuth2 consumer via Kanidm and GitHub)
          oauth2_client = {
            ENABLE_AUTO_REGISTRATION = false;
            ACCOUNT_LINKING = "login";
            USERNAME = "nickname";
          };

          # Disable OpenID (the older protocol, not OpenID Connect)
          openid = {
            ENABLE_OPENID_SIGNIN = false;
            ENABLE_OPENID_SIGNUP = false;
          };

          # Persistent sessions in PostgreSQL
          session = {
            PROVIDER = "db";
            COOKIE_SECURE = true;
          };

          # Prometheus metrics endpoint
          metrics.ENABLED = true;
        };
      };

      assertions = [
        {
          assertion = lib.versionOlder pkgs.gitea.version "29";
          message = "gitea.nix: Gitea ${pkgs.gitea.version} has `--secret-file` of its own; remove the patch in services.gitea.package";
        }
      ];

      # nginx reverse proxy with ACME TLS
      services.nginx.virtualHosts."git.scientistexperience.net" = {
        forceSSL = true;
        enableACME = true;
        locations = {
          "/".extraConfig = ''
            proxy_pass http://localhost:3002;
          '';
        }
        # Prometheus endpoint: loopback and ZeroTier mesh only
        // flakeLib.nginxMetricsLocation config.services.nginx.virtualHosts."git.scientistexperience.net";
      };

      # Write the Kanidm source before Gitea reads its sources, so that a new
      # client secret takes effect at a start. Gitea fetches Kanidm's metadata
      # to store the source, and keeps the former one when that fails. The forge
      # must start all the same, also when Kanidm accepts a connection and never
      # answers.
      systemd.services.gitea = {
        after = [
          "kanidm.service"
          "nginx.service"
        ];
        path = [ pkgs.gawk ];
        serviceConfig.LoadCredential = [
          "kanidm-client-secret:${config.vanixiets.secrets.kanidm-oauth2-gitea.files.secret.path}"
        ];
        preStart = lib.mkAfter ''
          kanidm_source() {
            local id action=(add-oauth)
            id=$(timeout 30 ${giteaExe} admin auth list | awk '$2 == "kanidm" { print $1 }')
            if [ -n "$id" ]; then
              action=(update-oauth --id "$id")
            fi
            timeout 30 ${giteaExe} admin auth "''${action[@]}" \
              --name kanidm \
              --provider openidConnect \
              --key gitea \
              --secret-file "$CREDENTIALS_DIRECTORY/kanidm-client-secret" \
              --auto-discover-url https://accounts.scientistexperience.net/oauth2/openid/gitea/.well-known/openid-configuration
          }
          kanidm_source || echo "the Kanidm sign-in source was not written; it stays as it was" >&2
        '';
      };

      # Post-start: create admin user and GitHub OAuth auth source (idempotent)
      systemd.services.gitea.serviceConfig.ExecStartPost =
        let
          clientIdFile = config.vanixiets.secrets.gitea-github-oauth.files."client-id".path;
          clientSecretFile = config.vanixiets.secrets.gitea-github-oauth.files."client-secret".path;
          adminPasswordFile = config.vanixiets.secrets.gitea-admin-password.files."password".path;
        in
        lib.mkAfter [
          (pkgs.writeShellScript "gitea-setup" ''
            # Wait for Gitea to be ready (up to 30 seconds)
            for i in $(seq 1 30); do
              ${giteaExe} admin auth list 2>/dev/null && break
              sleep 1
            done

            # Create admin user if not exists
            if ! ${giteaExe} admin user list | grep -q 'cameronraysmith'; then
              ${giteaExe} admin user create \
                --username cameronraysmith \
                --email cameron.ray.smith@gmail.com \
                --password "$(cat ${adminPasswordFile})" \
                --admin \
                --must-change-password=false
            fi

            # Create GitHub OAuth auth source if not exists
            if ! ${giteaExe} admin auth list | grep -q 'github'; then
              ${giteaExe} admin auth add-oauth \
                --name github \
                --provider github \
                --key "$(cat ${clientIdFile})" \
                --secret-file ${clientSecretFile}
            fi
          '')
        ];

      # Tolerate slow postgres recovery (2026-05-22 incident: postgres
      # PANICked on ENOSPC; gitea hit systemd's default 5-restarts-in-10s
      # cap and was marked permanently failed). Disabling the rate cap
      # and lengthening RestartSec lets gitea keep retrying while
      # postgres recovers; gitea is idempotent on restart.
      systemd.services.gitea.unitConfig.StartLimitIntervalSec = 0;
      systemd.services.gitea.serviceConfig.RestartSec = lib.mkForce "30s";
    };

  # Gitea runs no SSH server of its own: clients reach it as its account
  # through the system sshd, with the keys Gitea writes to that account's
  # ~/.ssh/authorized_keys at each start. That file is the account's only
  # key source, the one exception to the declared files every other account
  # is held to (modules/system/sshd-declared-keys.nix). A Match block runs to
  # the end of sshd_config, so it comes last.
  flake.modules.nixos.gitea-sshd-keys =
    { config, lib, ... }:
    {
      services.openssh.extraConfig = lib.mkIf config.services.gitea.enable (
        lib.mkAfter ''
          Match User ${config.services.gitea.user}
            AuthorizedKeysFile %h/.ssh/authorized_keys
        ''
      );
    };

  flake.secretRotation.secrets = {
    # The value is the admin account's password only when the account is
    # created: gitea-setup passes it to `gitea admin user create` while no
    # account exists, and never afterwards, so regenerating the var changes
    # no password. The password is changed in Gitea, and the new value is
    # then stored in the var.
    "vars:gitea-admin-password" = {
      origin = "generated";
      place = "gitea";
      procedure = "reissue-set";
      class = "service-shared";
      risk = "outside";
    };
    "vars:gitea-github-oauth" = {
      origin = "issued";
      place = "github-cameron";
      procedure = "reissue-set";
      class = "app-key";
    };
  };
}
