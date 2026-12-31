# One Rauthy server as typed options, and what follows from them as values,
# with nothing of the place it runs in: ./nixos.nix renders it for a NixOS
# host. The design, with the reasons, is
# openspec/changes/add-rauthy-sign-in-server/design.md.
#
# Run vmTests.x86_64-linux.rauthy before deploying a new version: it alone
# shows that Rauthy still refuses every password and that the command `link`
# still understands the database.
_:
let
  module =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (lib) mkOption types;
      toml = pkgs.formats.toml { };
      json = pkgs.formats.json { };
      value =
        type: description: value:
        mkOption {
          inherit type description;
          readOnly = true;
          default = value;
          defaultText = lib.literalMD "computed from the other options";
        };

      clientOptions =
        { name, ... }:
        {
          freeformType = json.type;
          options = {
            secret = mkOption {
              type = types.nullOr (types.enum [ ]);
              default = null;
              visible = false;
              description = "Setting of Rauthy that this module rejects: the Nix store is world-readable, and `confidential` declares the secret instead.";
            };
            enable = mkOption {
              type = types.bool;
              default = true;
              description = "Whether the app is registered. `false` deletes it from the server; an entry removed from Nix without that stays registered.";
            };
            confidential = mkOption {
              type = types.bool;
              default = true;
              description = "Whether the app is a confidential client, which authenticates with the client secret in the file `secret` of `vanixiets.secrets.rauthy-<name>-client-<id>`. An app that runs in a browser or on a user's device cannot keep a secret.";
            };
            name = mkOption {
              type = types.str;
              default = name;
              description = "The name people see when they sign in.";
            };
            redirect_uris = mkOption {
              type = types.nonEmptyListOf types.str;
              description = "Addresses that may receive a sign-in code.";
            };
            backchannel_logout_uri = mkOption {
              # `nullOr` would let an app say nothing.
              type = types.either types.str (types.enum [ false ]);
              description = "Address where the app takes the server's message that a person's session ended, and ends its own. Without a default, because an app that says `false` keeps people signed in after they signed out elsewhere.";
              example = "https://app.example.org/backchannel-logout";
            };
            restricted = mkOption {
              type = types.bool;
              default = false;
              description = "Whether only people in a group `<id>:…` may sign in to the app. The server gets the group `<id>:member`, and an administrator puts people into it. Every group that begins with `<id>:` admits. Such an app's id has no dot and at most 57 characters, because a group's name has no dot and 64.";
            };
            restrict_group_prefix = mkOption {
              type = types.nullOr (types.enum [ ]);
              default = null;
              visible = false;
              description = "Setting of Rauthy that this module rejects: it grants access by a prefix of the group name, so `app` would also admit members of the groups of `app2`. `restricted` sets it with a trailing colon, which no ID contains.";
            };
            scim = mkOption {
              type = types.nullOr (types.enum [ ]);
              default = null;
              visible = false;
              description = "Setting of Rauthy that this module rejects: it sends the server's accounts to the app, including those that `restricted` excludes, and its token would be in the world-readable Nix store.";
            };
          };
          config = lib.mapAttrs (_: lib.mkDefault) {
            enabled = true;
            flows_enabled = [
              "authorization_code"
              "refresh_token"
            ];
            access_token_alg = "EdDSA";
            id_token_alg = "EdDSA";
            auth_code_lifetime = 60;
            access_token_lifetime = 1800;
            scopes = [
              "openid"
              "profile"
              "email"
            ];
            default_scopes = [ "openid" ];
            challenges = [ "S256" ];
            force_mfa = false;
          };
        };

      keyNumber = types.strMatching "[1-9][0-9]{0,2}";

      # Registration stands here because a person registers through a link that
      # is mailed: open without mail has no spelling.
      mailOptions = {
        options = {
          server = mkOption {
            type = types.str;
            description = "Name of the mail server that sends for this one.";
          };
          port = mkOption {
            type = types.port;
            default = 465;
          };
          username = mkOption { type = types.str; };
          from = mkOption {
            type = types.str;
            example = "Example <no-reply@example.org>";
          };
          operator = mkOption {
            type = types.str;
            description = "Address that gets the server's own warnings.";
          };
          registration = mkOption {
            type = types.enum [
              "closed"
              "open"
            ];
            default = "closed";
            description = "Whether people may make an account themselves, through a link sent to their address.";
          };
        };
      };

      builtInAdministrator = "built-in@invalid.example";

      # The client `rauthy`, whose sign-in opens the account page and the
      # administration, with every field but the name as Rauthy itself writes it
      # at each start (its anti_lockout.rs). Were one different, each start would
      # change it and change it back: vmTests.x86_64-linux.rauthy-mesh reads that
      # a later start changes nothing.
      builtInClient =
        if config.displayName == null then
          null
        else
          {
            id = "rauthy";
            name = config.displayName;
            enabled = true;
            redirect_uris = [ "https://${config.domain}/auth/v1/oidc/callback" ];
            flows_enabled = [ "authorization_code" ];
            access_token_alg = "EdDSA";
            id_token_alg = "EdDSA";
            auth_code_lifetime = 10;
            access_token_lifetime = 10;
            scopes = [ "openid" ];
            default_scopes = [ "openid" ];
            challenges = [ "S256" ];
            force_mfa = config.settings.mfa.admin_force_mfa;
            client_uri = "https://${config.domain}";
            contacts = lib.optional (
              config.settings.email ? rauthy_admin_email
            ) config.settings.email.rauthy_admin_email;
          };
      mail = config.mail != null;
      encryptionKeys = lib.unique ([ config.encryptionKey ] ++ config.olderEncryptionKeys);
      registered = lib.filterAttrs (_: client: client.enable) config.clients;
      confidentialClients = lib.attrNames (lib.filterAttrs (_: client: client.confidential) registered);

      # Everything Rauthy can do and this service does not use is set off here
      # by name, also where that is Rauthy's default, so that an update which
      # changes a default changes nothing. What stays on because no setting
      # turns it off: token exchange, the device flow, forward authentication
      # and SCIM, each of which a client must be allowed first.
      defaults = {
        access = {
          session_validate_ip = true;
          # Refuses what a page of another name sends with a person's session.
          sec_header_block = true;
          redirect_root_to_account = true;
        };
        atproto.enable = false;
        auth_headers.enable = false;
        cluster = {
          # 02:00 UTC, as `environment` sets that zone.
          backup_cron = "0 0 2 * * * *";
          backup_keep_for_local = "3d";
          # One server has nobody to copy a lost write from.
          log_sync = "immediate";
        };
        dynamic_clients.enable = false;
        email.sub_prefix = config.domain;
        ephemeral_clients = {
          enable = false;
          enable_web_id = false;
        };
        events = {
          # An administrator who changes somebody's address and then deletes
          # the passkey has that person's account, and Rauthy tells only the
          # new address about the passkey.
          level_user_email_change = "warning";
          level_rauthy_admin = "warning";
          # The version check asks GitHub; the package's pin is what updates.
          disable_app_version_check = true;
        };
        fedcm.experimental_enable = false;
        ldap.enable = false;
        mfa.admin_force_mfa = true;
        otp = {
          enable = false;
          email.enable = false;
        };
        pam.authorized_keys.authorized_keys_enable = false;
        server = {
          http_workers = 2;
          metrics_enable = false;
          swagger_ui_enable = false;
        };
        templates =
          lib.concatMap
            (typ: [
              {
                lang = "en";
                inherit typ;
                text = "On the page behind the link, choose Passkey. This server accepts no passwords.";
              }
              {
                lang = "de";
                inherit typ;
                text = "Bitte auf der Seite hinter dem Link Passkey wählen. Dieser Server nimmt keine Passwörter an.";
              }
            ])
            [
              "password_new"
              "password_reset"
            ];
        user_delete.enable_self_delete = true;
        user_pictures.storage_type = "disabled";
        user_registration = {
          allow_open_redirect = false;
        };
        webauthn = {
          rp_name = config.domain;
          # Only these work without typing an e-mail address first.
          passkey_reg_type = "resident_key";
          force_uv = true;
        };
      };

      # What the rest relies on; `settings` cannot change it. `place` is said at
      # the option `render`.
      fixed =
        place:
        {
          bootstrap = {
            admin_email = builtInAdministrator;
            # The hash of no known password. Without one Rauthy makes up a
            # password and prints it to its log.
            password_argon2id =
              "$argon2id$v=19$m=32768,t=3,p=2$cmF1dGh5LW5vLXBhc3N3b3Jk$"
              + lib.substring 0 43 (builtins.hashString "sha256" "no password has this hash");
            bootstrap_dir = "${place.runtimeDirectory}/bootstrap";
            reconcile = true;
          };
          cluster = {
            node_id = 1;
            nodes = [
              "1 127.0.0.1:${toString (place.port + 1)} 127.0.0.1:${toString (place.port + 2)}"
            ];
            listen_addr_raft = "127.0.0.1";
            listen_addr_api = "127.0.0.1";
            data_dir = place.stateDirectory;
            secret_raft = "$SECRETS";
            secret_api = "$SECRETS";
          };
          database.hiqlite = true;
          user_registration.enable = mail && config.mail.registration == "open";
          encryption = {
            keys = [ "$SECRETS" ];
            key_active = "$SECRETS";
          };
          server = {
            listen_address = place.address;
            port_http = place.port;
            scheme = "http";
            pub_url = config.domain;
            proxy_mode = true;
            trusted_proxies = place.trustedProxies;
          };
          webauthn = {
            rp_id = config.domain;
            rp_origin = "https://${config.domain}:443";
          };
        }
        // lib.optionalAttrs mail {
          email = {
            smtp_url = config.mail.server;
            smtp_port = config.mail.port;
            smtp_username = config.mail.username;
            smtp_from = config.mail.from;
            smtp_password = "$SECRETS";
          };
          events.email = config.mail.operator;
        };

      # The keys above, which `settings` must not hold.
      taken =
        lib.collect lib.isList (
          lib.mapAttrsRecursive (path: _: path) (fixed {
            port = 0;
            address = "";
            trustedProxies = "";
            stateDirectory = "";
            runtimeDirectory = "";
          })
        )
        ++
          map
            (key: [
              "email"
              key
            ])
            [
              "smtp_url"
              "smtp_port"
              "smtp_username"
              "smtp_from"
              "smtp_password"
            ]
        ++ [
          # Rauthy's default ties each cookie to this one name and to TLS; the
          # other values loosen it.
          [
            "access"
            "cookie_mode"
          ]
          # Keys and a password that would stand in the store.
          [
            "bootstrap"
            "api_key"
          ]
          [
            "bootstrap"
            "api_key_secret"
          ]
          [
            "bootstrap"
            "password_plain"
          ]
          [
            "events"
            "email"
          ]
        ];
      refuseTaken =
        settings:
        let
          found = lib.unique (lib.filter (path: lib.hasAttrByPath path settings) taken);
        in
        lib.throwIf (found != [ ])
          "vanixiets.rauthy, ${config.domain}: `settings` sets ${
            lib.concatMapStringsSep ", " lib.showOption found
          }, which the module or its options `mail`, `domain` and `encryptionKey` decide, or which would be a secret in the store."
          settings;

      # The ids Rauthy itself accepts at its start. A colon in one would let the
      # people of a restricted app into another.
      refuseIds =
        clients:
        let
          found = lib.attrNames (
            lib.filterAttrs (
              id: client:
              builtins.match (if client.restricted then "[a-zA-Z0-9_-]{2,57}" else "[a-zA-Z0-9._-]{2,256}") id
              == null
            ) clients
          );
        in
        lib.throwIf (found != [ ])
          "vanixiets.rauthy, ${config.domain}: the client ids ${lib.concatStringsSep ", " found} are not 2 to 256 letters, digits, `.`, `_` and `-`, or, where `restricted`, 2 to 57 without a dot."
          clients;

      render =
        place:
        let
          configFile = toml.generate "${place.name}.toml" (lib.recursiveUpdate config.settings (fixed place));
        in
        {
          inherit configFile;
          arguments = [
            "serve"
            "--config-file"
            "${configFile}"
            "--secrets-file"
            "${place.runtimeDirectory}/secrets.toml"
          ];
          description = {
            inherit (config) administrator domain;
            inherit (place) port stateDirectory;
            inherit
              builtInAdministrator
              builtInClient
              confidentialClients
              encryptionKeys
              ;
            mail =
              if mail then config.mail // { tls = config.settings.email.smtp_tls_mode or "tls"; } else null;
            clients = lib.mapAttrsToList (
              id: client:
              removeAttrs client [
                "enable"
                "confidential"
                "restricted"
                "scim"
                "secret"
              ]
              // {
                inherit id;
                backchannel_logout_uri =
                  if client.backchannel_logout_uri == false then null else client.backchannel_logout_uri;
                restrict_group_prefix = if client.restricted then "${id}:" else null;
              }
            ) registered;
            groups = map (id: "${id}:member") (
              lib.attrNames (lib.filterAttrs (_: client: client.restricted) registered)
            );
            removedClients = lib.attrNames (lib.filterAttrs (_: client: !client.enable) config.clients);
          };
        };
    in
    {
      options = {
        domain = mkOption {
          type = types.str;
          description = "The server's name. Choose the final one: passkeys are bound to it, so a change ends every one of them, and apps see a new issuer.";
          example = "auth.example.org";
        };
        displayName = mkOption {
          # Rauthy takes 2 to 128 characters; nginx writes it into a page.
          type = types.nullOr (types.strMatching "[[:alnum:]][[:alnum:] .-]{1,127}");
          default = null;
          description = "The name people see where they sign in to the server's own pages and in the browser's tab, in place of `Rauthy`. A new instance shows it on the sign-in page from its second start. Null leaves the name that is stored. The administration keeps the product's name in its titles, and passkeys keep the domain.";
          example = "Example";
        };
        administrator = mkOption {
          type = types.str;
          description = "E-mail address of the administrator the first start creates. `rauthy-<name> link` then prints the link to register a passkey.";
        };
        administratorId = mkOption {
          type = types.nullOr types.nonEmptyStr;
          default = null;
          description = "Id of that administrator's account, the `sub` in every sign-in. Rauthy makes it with the account and never changes it. The server does not read it here: it is for apps that must know their first administrator.";
        };
        encryptionKey = mkOption {
          type = keyNumber;
          default = "1";
          description = "Number of the encryption key in use, the secret `encryption-<number>`. To replace a key, choose the next number and add the former to `olderEncryptionKeys`.";
        };
        olderEncryptionKeys = mkOption {
          type = types.listOf keyNumber;
          default = [ ];
          description = "Numbers of the keys that only decrypt. Drop one only after an administrator migrated the values to the key in use and every backup made with it, off the host too, is gone.";
        };
        mail = mkOption {
          type = types.nullOr (types.submodule mailOptions);
          default = null;
          description = "The mail server, or null: then an administrator makes every account, and the command `link` prints its link.";
        };
        clients = mkOption {
          type = types.attrsOf (types.submodule clientOptions);
          default = { };
          apply = refuseIds;
          description = "Apps that sign people in here, by client id, in the format of Rauthy's `clients.json`. They are applied at every start.";
          example = lib.literalExpression ''{ app = { redirect_uris = [ "https://app.example.org/callback" ]; backchannel_logout_uri = "https://app.example.org/backchannel-logout"; client_uri = "https://app.example.org"; }; }'';
        };
        settings = mkOption {
          type = types.submodule { freeformType = toml.type; };
          default = { };
          apply = refuseTaken;
          description = "Further settings for Rauthy's config.toml; the config.toml in its repository documents every key. A key that this module or another option sets is rejected. The Nix store is world-readable, so do not put secrets here. Rauthy trusts a root certificate in `http_client.root_ca_bundle` for every server it connects to, not for a single name: anyone with that CA's private key could impersonate any of them, including an upstream identity provider.";
        };
        package = lib.mkPackageOption pkgs "rauthy" { };

        render = value (types.functionTo types.raw) ''
          Function from the runtime settings of a host, `{ name, address, port,
          trustedProxies, stateDirectory, runtimeDirectory }`, to its `configFile`,
          the `arguments` of the program, and the `description` that
          `rauthy-instance` reads. The two ports after `port` are its database's,
          on the loopback interface. `trustedProxies` are the networks whose word
          for a client's address counts. `runtimeDirectory` is made anew at each
          start and holds secrets.
        '' render;
        environment = value (types.attrsOf types.str) "Environment of the program." {
          # The hour of the backup is read in this zone.
          TZ = "UTC";
        };
        secrets =
          value (types.attrsOf types.raw)
            ''
              The secrets by the file name `rauthy-instance` expects. `replace` is
              `never` (it is never regenerated: the accounts and every backup need
              it), `regenerate` or `enter`; `generate` prints a new value, null
              where a person enters it.
            ''
            (
              lib.genAttrs' encryptionKeys (
                number:
                lib.nameValuePair "encryption-${number}" {
                  purpose = "Encrypts what is secret in the database and its backups.";
                  replace = "never";
                  generate = "openssl rand -base64 32";
                }
              )
              // {
                cluster = {
                  purpose = "The two halves of the server authenticate each other with it.";
                  replace = "regenerate";
                  generate = "openssl rand -hex 32";
                };
              }
              // lib.optionalAttrs mail {
                smtp = {
                  purpose = "Password at the mail server ${config.mail.server}, which sends the mail of ${config.domain}.";
                  replace = "enter";
                  generate = null;
                };
              }
              // lib.genAttrs' confidentialClients (
                id:
                lib.nameValuePair "client-${id}" {
                  purpose = "Client secret with which the app ${id} authenticates.";
                  replace = "regenerate";
                  generate = "openssl rand -hex 32";
                }
              )
            );
      };

      config.settings = lib.mapAttrsRecursive (_: lib.mkDefault) defaults;
    };
in
{
  flake.modules.service.rauthy = module;
}
