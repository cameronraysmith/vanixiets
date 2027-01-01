# Renders ./instance.nix for a NixOS host, `vanixiets.rauthy.<name>`: unit,
# user, directory, secrets, nginx, the nightly list of deletions and the
# command `rauthy-<name>`.
{ config, lib, ... }:
let
  inherit (config.flake) modules;
  inherit (config.flake.lib) vars;

  unitOf = name: "rauthy-${name}";
  secretsOf = name: {
    encryption = number: "${unitOf name}-encryption-${number}";
    cluster = "${unitOf name}-cluster";
    smtp = "${unitOf name}-smtp";
    client = id: "${unitOf name}-client-${id}";
  };

  # The file of a secret's generator.
  fileOf =
    secret:
    {
      never = "key";
      regenerate = "secret";
      enter = "password";
    }
    .${secret.replace};

  # Once an encryption key is committed its generator makes no other: the
  # database and every backup made under the key can be read only with it.
  generatorScript =
    {
      file,
      generate,
      committed ? false,
    }:
    if committed then
      ''
        echo "This key is in use and is never regenerated: the accounts and every backup made with it need it. To replace it, choose a new number as vanixiets.rauthy.<name>.encryptionKey." >&2
        exit 1
      ''
    else
      ''
        value=$(${generate}) || exit 1
        printf '%s' "$value" > "$out/${file}"
      '';

  # The entries of one instance for flake.secretRotation.secrets, which the
  # host that has the instance adds.
  secretRotation =
    lib: name:
    {
      encryptionKeys ? [ "1" ],
      confidentialClients ? [ ],
      mail ? null,
    }:
    let
      secrets = secretsOf name;
      generated = class: procedure: {
        origin = "generated";
        place = "clan";
        inherit procedure class;
      };
    in
    lib.mapAttrs' (generator: lib.nameValuePair "vars:${generator}") (
      lib.genAttrs (map secrets.encryption encryptionKeys) (_: generated "data-key" "event-only")
      // lib.genAttrs (map secrets.client confidentialClients) (
        _: generated "service-shared" "regenerate" // { risk = "outside"; }
      )
      // {
        ${secrets.cluster} = generated "service-shared" "regenerate";
      }
      // lib.optionalAttrs (mail != null) { ${secrets.smtp} = mail; }
    );

  module =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (lib) mkOption types;
      cfg = config.vanixiets.rauthy;
      json = pkgs.formats.json { };

      hostOptions =
        { name, config, ... }:
        {
          options = {
            port = mkOption {
              type = types.port;
              default = 8180;
              description = "Loopback port of the server; the next two belong to its database.";
            };
            stateDirectory = mkOption {
              type = types.path;
              default = "/var/lib/${unitOf name}";
              defaultText = lib.literalExpression ''"/var/lib/rauthy-<name>"'';
              description = "The one directory with the server's state.";
            };
            look = mkOption {
              default = null;
              description = "Logos, as SVG files, for the server's pages. Setting this option also applies the organization's colors to them; without it the pages have Rauthy's default appearance.";
              type = types.nullOr (
                types.submodule {
                  options = {
                    onLight = mkOption {
                      type = types.path;
                      description = "The organization's logo for light pages, used for every app without its own logo.";
                    };
                    onDark = mkOption {
                      type = types.path;
                      description = "The organization's logo for dark pages, also used as the favicon.";
                    };
                    clients = mkOption {
                      type = types.attrsOf types.path;
                      default = { };
                      description = "Logos of individual apps, by client ID.";
                    };
                  };
                }
              );
            };
            backupDirectory = mkOption {
              type = types.str;
              readOnly = true;
              default = "${toString config.stateDirectory}/state_machine/backups";
              defaultText = lib.literalMD "a directory in `stateDirectory`";
              description = "Where Rauthy leaves its nightly copies, `backup_node_1_<unix time>.sqlite`, for three days, and `deletions.txt`, the accounts deleted so far, which the host's backup takes along. A copy has that name only once it is complete. It holds every account; what is secret in it needs the encryption key.";
            };
          };
        };

      # Rauthy keeps logos and colors in its database, where only an
      # administrator's session puts them, so nginx answers for it at the
      # addresses its pages ask. They are Rauthy's own and an update can move
      # them: vmTests.x86_64-linux.rauthy-mesh reads them from its pages. nginx
      # answers GET and HEAD alone, so uploading a logo or saving colors on the
      # administration page changes nothing that people see.
      lookLocations =
        look:
        let
          file = type: path: {
            alias = "${path}";
            extraConfig = ''
              types { }
              default_type ${type};
              # The files of the store all carry the same date.
              if_modified_since off;
              add_header Last-Modified "";
              add_header Cache-Control no-store always;
              add_header X-Content-Type-Options nosniff always;
              add_header Content-Security-Policy "connect-src 'none'; script-src 'none'; frame-ancestors 'none'; object-src 'none';" always;
            '';
          };
          image = file "image/svg+xml";
        in
        {
          # The number is the time of the last change in the database.
          "~ ^/auth/v1/theme/[^/]+/[0-9]+$" = file "text/css" ./look/theme.css;
          # The first is also the icon in the browser's tab.
          "= /auth/v1/assets/rauthy_light.svg" = image look.onDark;
          "= /auth/v1/assets/rauthy_dark.svg" = image look.onLight;
        }
        // lib.mapAttrs' (
          client: path: lib.nameValuePair "= /auth/v1/clients/${client}/logo" (image path)
        ) look.clients;

      renderFor =
        name: instance:
        instance.render {
          name = unitOf name;
          address = "127.0.0.1";
          inherit (instance) port;
          trustedProxies = [ "127.0.0.1/32" ];
          stateDirectory = toString instance.stateDirectory;
          runtimeDirectory = "/run/${unitOf name}";
        };
      descriptionOf =
        name: instance:
        json.generate "${unitOf name}.json" (
          (renderFor name instance).description
          // {
            inherit name;
            unit = unitOf name;
            restoreEnvironment = restoreEnvironment name;
            deletedTag = deletedTag name;
            usedTag = "rauthy_used_${name}";
          }
          // lib.optionalAttrs (instance.mail != null) {
            mailPasswordFile = config.vanixiets.secrets."${unitOf name}-smtp".files.password.path;
          }
        );
      restoreEnvironment = name: "/run/${unitOf name}-restore.env";
      deletedTag = name: "rauthy_deleted_${name}";
      helper = lib.getExe pkgs.rauthy-instance;

      credentialsOf =
        name: instance:
        lib.mapAttrsToList (
          credential: secret:
          "${credential}:${
            config.vanixiets.secrets."${unitOf name}-${credential}".files.${fileOf secret}.path
          }"
        ) instance.secrets;

      hardening = {
        CapabilityBoundingSet = "";
        LockPersonality = true;
        MemoryDenyWriteExecute = true;
        NoNewPrivileges = true;
        PrivateDevices = true;
        PrivateTmp = true;
        ProcSubset = "pid";
        ProtectClock = true;
        ProtectControlGroups = true;
        ProtectHome = true;
        ProtectHostname = true;
        ProtectKernelLogs = true;
        ProtectKernelModules = true;
        ProtectKernelTunables = true;
        ProtectProc = "invisible";
        ProtectSystem = "strict";
        RemoveIPC = true;
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
          "AF_UNIX"
        ];
        RestrictNamespaces = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
        SystemCallArchitectures = "native";
        SystemCallFilter = [
          "@system-service"
          "~@privileged"
          # The database asks for a higher thread priority and goes on without.
          "~@resources:EPERM"
        ];
        UMask = "0077";
      };

      perInstance = f: lib.mkMerge (lib.mapAttrsToList f cfg);
      portsOf = instance: [
        instance.port
        (instance.port + 1)
        (instance.port + 2)
      ];
      instances = lib.attrValues cfg;
    in
    {
      # Declares vanixiets.secrets on a host without the NixOS base.
      imports = [ modules.nixos.secrets ];

      options.vanixiets.rauthy = mkOption {
        type = types.attrsOf (
          types.submoduleWith {
            class = "service";
            specialArgs = { inherit pkgs; };
            modules = [
              modules.service.rauthy
              hostOptions
            ];
          }
        );
        default = { };
        description = "Sign-in servers, one per organisation, each with its own accounts, user, state directory, ports and secrets. The command `rauthy-<name>`, for root, prints the one-time link of the account whose address it asks for, lists deleted accounts, removes passwords an administrator made possible and restores a backup; whoever is root on the host can thereby sign in to anybody's account. Making a link, a restore and the removal of passwords each write a line to the journal, `rauthy_used_<name>`, and send a mail to the account's owner or the administrators. `link` works at a terminal only, since what an agent runs and reads leaves the host.";
      };

      config = lib.mkIf (cfg != { }) {
        assertions = [
          {
            # The journal tag nginx writes takes 32 characters.
            assertion = lib.all (name: builtins.match "[a-z][a-z0-9]{0,14}" name != null) (lib.attrNames cfg);
            message = "vanixiets.rauthy: an instance's name must be a lower-case letter followed by at most 14 lower-case letters and digits: ${toString (lib.attrNames cfg)}.";
          }
          {
            assertion = lib.allUnique (lib.concatMap portsOf instances);
            message = "vanixiets.rauthy: each instance uses its `port` and the next two, and two instances share one: ${toString (lib.concatMap portsOf instances)}.";
          }
          {
            assertion = lib.allUnique (map (instance: toString instance.stateDirectory) instances);
            message = "vanixiets.rauthy: two instances share a `stateDirectory`.";
          }
          {
            assertion = lib.allUnique (map (instance: instance.domain) instances);
            message = "vanixiets.rauthy: two instances share a `domain`.";
          }
          {
            assertion = lib.all (
              instance:
              let
                host = config.services.nginx.virtualHosts.${instance.domain};
              in
              host.onlySSL
            ) instances;
            message = "vanixiets.rauthy: an instance's virtual host answers without TLS. Passkeys and sessions need `onlySSL`; port 80 has a virtual host of its own.";
          }
        ];

        vanixiets.secrets = perInstance (
          name: instance:
          lib.mapAttrs' (
            credential: secret:
            let
              generator = "${unitOf name}-${credential}";
              file = fileOf secret;
            in
            lib.nameValuePair generator (
              {
                files.${file}.restartUnits = [ "${unitOf name}.service" ];
              }
              // (
                if secret.replace == "enter" then
                  {
                    prompts.${file} = {
                      description = secret.purpose;
                      type = "hidden";
                      persist = true;
                    };
                  }
                else
                  {
                    runtimeInputs = [ pkgs.openssl ];
                    script = generatorScript {
                      inherit file;
                      inherit (secret) generate;
                      committed =
                        secret.replace == "never"
                        && vars.exists {
                          machine = config.networking.hostName;
                          inherit generator file;
                        };
                    };
                  }
              )
            )
          ) instance.secrets
        );

        users.users = perInstance (
          name: _: {
            ${unitOf name} = {
              isSystemUser = true;
              group = unitOf name;
            };
          }
        );
        users.groups = perInstance (name: _: { ${unitOf name} = { }; });

        systemd.tmpfiles.settings = perInstance (
          name: instance: {
            ${unitOf name}.${toString instance.stateDirectory}.d = {
              user = unitOf name;
              group = unitOf name;
              mode = "0700";
            };
          }
        );

        systemd.services = perInstance (
          name: instance:
          let
            unit = unitOf name;
            description = descriptionOf name instance;
          in
          {
            ${unit} = {
              description = "Sign-in server ${instance.domain}";
              wantedBy = [ "multi-user.target" ];
              wants = [ "network-online.target" ];
              after = [ "network-online.target" ];
              inherit (instance) environment;
              # Rauthy stops when it cannot reach the mail server at start.
              startLimitIntervalSec = 0;
              serviceConfig = hardening // {
                # The helper becomes Rauthy, so its refusals are the unit's own.
                ExecStart = "${helper} serve ${description} ${lib.getExe instance.package} ${lib.concatStringsSep " " (renderFor name instance).arguments}";
                # Part of the start: when it fails, systemd stops the server.
                ExecStartPost = "${helper} started ${description}";
                User = unit;
                Group = unit;
                # Rauthy reads a .env file from here or any parent.
                WorkingDirectory = instance.stateDirectory;
                ReadWritePaths = [ instance.stateDirectory ];
                RuntimeDirectory = unit;
                RuntimeDirectoryMode = "0700";
                # Written by the restore command for one start.
                EnvironmentFile = "-${restoreEnvironment name}";
                LoadCredential = credentialsOf name instance;
                Restart = "always";
                RestartSec = 5;
                # What the helper refuses, only a person can put right.
                RestartPreventExitStatus = 78;
                MemoryMax = "512M";
              };
            };

            "${unit}-deletions" = {
              restartIfChanged = false;
              description = "Add the day's deleted accounts of ${instance.domain} to the list beside its backups, reading the host's journal as the server's user";
              # After the copy of 02:00 and before the host's encrypted run.
              startAt = "*-*-* 02:15:00 UTC";
              unitConfig.ConditionPathIsDirectory = instance.backupDirectory;
              serviceConfig = hardening // {
                Type = "oneshot";
                ExecStart = "${helper} record ${description}";
                User = unit;
                Group = unit;
                SupplementaryGroups = [ "systemd-journal" ];
                ReadWritePaths = [ instance.stateDirectory ];
              };
            };
          }
        );

        environment.systemPackages = lib.mapAttrsToList (
          name: instance:
          pkgs.writeShellApplication {
            name = unitOf name;
            runtimeInputs = [ config.systemd.package ];
            text = ''
              command=''${1:-}
              case $command in
                link | deletions | forbid-passwords | restore) shift ;;
                *)
                  echo "usage: ${unitOf name} link | deletions [<unix time>] | forbid-passwords | restore [--without-deletions] <backup file>" >&2
                  exit 2
                  ;;
              esac
              exec ${helper} "$command" ${descriptionOf name instance} "$@"
            '';
          }
        ) cfg;

        services.nginx = {
          enable = true;
          # 204 is the answer to a deletion that happened. The line carries
          # neither address nor person.
          commonHttpConfig = lib.mkMerge [
            (lib.mkIf (lib.any (instance: instance.displayName != null) instances) ''
              # Rauthy's scripts may come compressed; its pages come plain, so
              # that nginx can replace their title.
              map $uri $rauthy_accept_encoding {
                ~^/auth/v1/_app/ $http_accept_encoding;
                default "";
              }
            '')
            (perInstance (
              name: _: ''
                map "$request_method $status $uri" ${"$"}${deletedTag name} {
                  "~^DELETE 204 /auth/v1/users/(?<${deletedTag name}_id>[^/]+)$" "${"$"}${deletedTag name}_id administrator";
                  "~^DELETE 204 /auth/v1/users/(?<${deletedTag name}_own>[^/]+)/self/delete$" "${"$"}${deletedTag name}_own owner";
                  default "";
                }
                log_format ${deletedTag name} '${"$"}${deletedTag name}';
              ''
            ))
          ];
          virtualHosts = perInstance (
            name: instance: {
              ${instance.domain} = {
                enableACME = lib.mkDefault true;
                onlySSL = lib.mkDefault true;
                extraConfig = ''
                  # Below `crit`, nginx logs the address asked for whenever
                  # Rauthy does not answer, and that can be an unused link.
                  error_log stderr crit;
                  access_log syslog:server=unix:/dev/log,nohostname,tag=${deletedTag name} ${deletedTag name} if=${"$"}${deletedTag name};
                '';
                locations = lib.optionalAttrs (instance.look != null) (lookLocations instance.look) // {
                  "/" = {
                    proxyPass = "http://127.0.0.1:${toString instance.port}";
                    recommendedProxySettings = false;
                    extraConfig = ''
                      proxy_set_header Host $host;
                      proxy_set_header X-Forwarded-Proto $scheme;
                      # Rauthy limits, blocks and binds sessions by this address,
                      # so nothing the client sent may reach it.
                      proxy_set_header X-Real-IP $remote_addr;
                      proxy_set_header X-Forwarded-For $remote_addr;
                      proxy_set_header X-Forwarded-Host "";
                      proxy_set_header X-Forwarded-Port "";
                      proxy_set_header X-Forwarded-Server "";
                      proxy_set_header Forwarded "";
                      # The page of events is one long answer.
                      proxy_buffering off;
                    ''
                    + lib.optionalString (instance.displayName != null) ''
                      proxy_set_header Accept-Encoding $rauthy_accept_encoding;
                      # What the tab shows until the page has loaded.
                      sub_filter '<title>Rauthy</title>' '<title>${instance.displayName}</title>';
                    '';
                  };
                };
              };

              # Port 80 answers the ACME challenge and otherwise names nothing
              # but the server. The one that forceSSL would make returns the
              # address asked for and writes it, one-time links included, to
              # the host's access log.
              "${unitOf name}-http" = {
                serverName = instance.domain;
                extraConfig = ''
                  error_log stderr crit;
                  access_log off;
                '';
                locations."/".return = "301 https://${instance.domain}/";
                locations."^~ /.well-known/acme-challenge/".root =
                  config.services.nginx.virtualHosts.${instance.domain}.acmeRoot;
              };
            }
          );
        };
      };
    };
in
{
  flake.modules.nixos.rauthy = module;
  flake.lib.rauthy = { inherit generatorScript secretRotation; };

  # A secret declared but not committed evaluates all the same, and the server
  # then does not start: nobody can sign in to any app.
  fleetObligations.rauthySecrets = {
    classes = [ "nixos" ];
    failures =
      machine: hostConfig:
      lib.concatLists (
        lib.mapAttrsToList (
          name: instance:
          lib.concatMap (
            credential:
            let
              generator = "${unitOf name}-${credential}";
              file = fileOf instance.secrets.${credential};
            in
            lib.optional (!vars.exists { inherit machine generator file; })
              "${unitOf name} would not start: `${generator}` is not in the repository; `clan vars generate ${machine} --flake path:$PWD --no-regenerate --generator ${generator}` makes it, with a file of the root keys' public halves as SOPS_AGE_KEY_FILE"
          ) (lib.attrNames instance.secrets)
        ) (hostConfig.vanixiets.rauthy or { })
      );
  };
}
