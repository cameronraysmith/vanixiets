# checks.x86_64-linux.rauthy-instances: two instances of
# flake.modules.nixos.rauthy share nothing on a host, and the module refuses
# those that would. The rotation entries name the module's secrets and never
# print a command that regenerates an encryption key, whose generator makes a
# key once. The module is evaluated beside stubs of the options it writes.
{ self, lib, ... }:
{
  perSystem =
    {
      pkgs,
      system,
      fleetPkgs,
      ...
    }:
    let
      evaluate = evaluateWith self.modules.nixos.rauthy { };
      evaluateWith =
        rauthy: more: instances:
        (lib.evalModules {
          specialArgs.pkgs = fleetPkgs;
          modules = [
            rauthy
            { config = more; }
            {
              options.assertions = lib.mkOption { type = lib.types.listOf lib.types.raw; };
              options.services.nginx = lib.mkOption {
                type = lib.types.submodule {
                  freeformType = lib.types.lazyAttrsOf lib.types.anything;
                  options.commonHttpConfig = lib.mkOption { type = lib.types.lines; };
                };
              };
              config = {
                _module.freeformType = lib.types.lazyAttrsOf lib.types.anything;
                networking.hostName = "stub";
                systemd.package = fleetPkgs.systemd;
                vanixiets.rauthy = instances;
              };
            }
          ];
        }).config;
      one = {
        domain = "auth.example.org";
        administrator = "ada@example.org";
        clients.app = {
          redirect_uris = [ "https://app.example.org/callback" ];
          backchannel_logout_uri = false;
        };
      };
      other = {
        domain = "auth.example.net";
        administrator = "ben@example.net";
        port = 8190;
        encryptionKey = "2";
        olderEncryptionKeys = [ "1" ];
        clients.app = {
          redirect_uris = [ "https://app.example.net/callback" ];
          backchannel_logout_uri = false;
        };
        mail = {
          server = "mail.example.net";
          username = "rauthy";
          from = "no-reply@example.net";
          operator = "op@example.net";
        };
      };
      # What an instance occupies on its host, as names.
      occupied =
        instances:
        let
          config = evaluate instances;
          unit = config.systemd.services;
        in
        {
          units = lib.attrNames unit;
          users = lib.unique (map (service: service.serviceConfig.User) (lib.attrValues unit));
          runtime = lib.concatMap (service: lib.toList (service.serviceConfig.RuntimeDirectory or [ ])) (
            lib.attrValues unit
          );
          accounts = lib.attrNames config.users.users;
          directories = lib.concatMap lib.attrNames (lib.attrValues config.systemd.tmpfiles.settings);
          hosts = lib.attrNames config.services.nginx.virtualHosts;
          upstreams = lib.catAttrs "proxyPass" (
            map (host: host.locations."/") (lib.attrValues config.services.nginx.virtualHosts)
          );
          tags = lib.concatLists (
            lib.filter lib.isList (
              builtins.split "log_format ([a-z0-9_]+)" config.services.nginx.commonHttpConfig
            )
          );
          secrets = lib.attrNames config.vanixiets.secrets;
        };
      both = occupied { inherit one other; };
      apart = lib.zipAttrs [
        (occupied { inherit one; })
        (occupied { inherit other; })
      ];
      shared = lib.filterAttrs (
        _: sides: lib.intersectLists (lib.head sides) (lib.last sides) != [ ]
      ) apart;
      missing = lib.filterAttrs (
        kind: sides: lib.sort lib.lessThan (lib.concatLists sides) != lib.sort lib.lessThan both.${kind}
      ) apart;

      entries = self.lib.rauthy.secretRotation lib "other" {
        encryptionKeys = [
          "2"
          "1"
        ];
        confidentialClients = [ "app" ];
        mail = { };
      };
      script =
        committed:
        self.lib.rauthy.generatorScript {
          file = "key";
          inherit committed;
          inherit ((evaluate { inherit one; }).vanixiets.rauthy.one.secrets.encryption-1) generate;
        };
      # The module on a host whose first encryption key is committed.
      committed =
        (evaluateWith
          (import ../services/rauthy/nixos.nix {
            inherit lib;
            config.flake = {
              inherit (self) modules;
              lib.vars = self.lib.vars // {
                exists = secret: secret.generator == "rauthy-one-encryption-1";
              };
            };
          }).flake.modules.nixos.rauthy
          { }
          { inherit one; }
        ).vanixiets.secrets;
      judge =
        case:
        map (a: a.message) (
          lib.filter (a: !a.assertion)
            (evaluateWith self.modules.nixos.rauthy (case.more or { }) case.instances).assertions
        );
      case = problems: change: {
        inherit problems;
        instances = {
          inherit one;
          other = other // change;
        };
      };
      # Settings that must have no spelling: each fails, and its corrected twin,
      # which differs in that one thing, does not.
      renders =
        change:
        let
          instance = (evaluate { one = one // change; }).vanixiets.rauthy.one;
        in
        (builtins.tryEval (
          builtins.deepSeq [
            instance.clients
            instance.mail
            instance.settings
            instance.encryptionKey
            instance.displayName
          ] true
        )).success;
      argumentsOf =
        change:
        ((evaluate { one = one // change; }).vanixiets.rauthy.one.render {
          name = "one";
          address = "127.0.0.1";
          port = 8180;
          trustedProxies = [ ];
          stateDirectory = "/var/lib/one";
          runtimeDirectory = "/run/one";
        }).arguments;
      illegal = {
        nameWithMarkup = {
          bad.displayName = "Example</title>";
          good.displayName = "Example";
        };
        openWithoutMail = {
          bad.settings.user_registration.enable = true;
          good.settings.user_registration.allow_open_redirect = false;
        };
        halfMail = {
          bad.mail = removeAttrs other.mail [ "from" ];
          good.mail = other.mail;
        };
        noActiveKey = {
          bad.encryptionKey = null;
          good.encryptionKey = "3";
        };
        noReturnAddress = {
          bad.clients.app = removeAttrs one.clients.app [ "redirect_uris" ];
          good.clients.app = one.clients.app;
        };
        silentAboutSignOut = {
          bad.clients.app = removeAttrs one.clients.app [ "backchannel_logout_uri" ];
          good.clients.app = one.clients.app;
        };
        groupOfAnotherApp = {
          bad.clients.app = one.clients.app // {
            restrict_group_prefix = "app";
          };
          good.clients.app = one.clients.app // {
            restricted = true;
          };
        };
        idWithColon = {
          bad.clients."app:member" = one.clients.app;
          good.clients."app.member" = one.clients.app;
        };
        restrictedIdWithDot = {
          bad.clients."app.one" = one.clients.app // {
            restricted = true;
          };
          good.clients.app-one = one.clients.app // {
            restricted = true;
          };
        };
        accountsSentToAnApp = {
          bad.clients.app = one.clients.app // {
            scim = {
              base_uri = "https://app.example.org/scim";
              bearer_token = "x";
              sync_groups = false;
            };
          };
          good.clients.app = one.clients.app // {
            scim = null;
          };
        };
        secretInStore = {
          bad.clients.app = one.clients.app // {
            secret.Plain = "x";
          };
          good.clients.app = one.clients.app // {
            confidential = true;
          };
        };
        apiKeyInStore = {
          bad.settings.bootstrap.api_key = "x";
          good.settings.bootstrap.generated_secrets_ttl = "1m";
        };
        apiKeySecretInStore = {
          bad.settings.bootstrap.api_key_secret = "x";
          good.settings.bootstrap.generated_secrets_ttl = "1m";
        };
        looserCookies = {
          bad.settings.access.cookie_mode = "danger-insecure";
          good.settings.access.session_validate_ip = true;
        };
        copies = {
          bad.settings.cluster.nodes = [ "1 a b" ];
          good.settings.cluster.log_sync = "immediate";
        };
      };
      spelled = lib.filterAttrs (_: case: renders case.bad || !renders case.good) illegal;
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.rauthy-instances = {
        class = "medium";
        measured = false;
      };
      checks.rauthy-instances =
        self.lib.judgeCases
          {
            name = "rauthy-instances";
            inherit judge;
            cases = {
              apart = case 0 { };
              samePort = case 1 { port = 8182; };
              sameDirectory = case 1 { stateDirectory = "/var/lib/rauthy-one"; };
              sameDomain = case 1 { domain = "auth.example.org"; };
              withoutTls = {
                problems = 1;
                instances = { inherit one; };
                more.services.nginx.virtualHosts."auth.example.org".onlySSL = false;
              };
              longName = {
                problems = 1;
                instances.abcdefghijklmnop = one;
              };
            };
            assertions = [
              {
                assertion =
                  lib.hasInfix "never regenerated" committed.rauthy-one-encryption-1.script
                  && !lib.hasInfix "never regenerated" committed.rauthy-one-cluster.script;
                message = "the module does not tell the generator of a committed encryption key that it is committed";
              }
              {
                assertion = spelled == { };
                message = "accepted although illegal, or refused although legal: ${toString (lib.attrNames spelled)}";
              }
              {
                assertion = argumentsOf { } == argumentsOf { displayName = "Example"; };
                message = "`displayName` changes Rauthy's configuration, which holds the name and id that passkeys are bound to";
              }
              {
                assertion = shared == { };
                message = "two instances share ${builtins.toJSON shared}";
              }
              {
                assertion = missing == { } && lib.all (names: names != [ ]) (lib.attrValues both);
                message = "one of two instances lacks something of its own: ${
                  builtins.toJSON { inherit both apart; }
                }";
              }
              {
                assertion =
                  lib.attrNames entries == map (secret: "vars:${secret}") (occupied { inherit other; }).secrets;
                message = "the rotation entries are ${builtins.toJSON (lib.attrNames entries)}, not the module's secrets";
              }
              {
                assertion =
                  lib.all (number: entries."vars:rauthy-other-encryption-${number}".procedure == "event-only")
                    [
                      "1"
                      "2"
                    ];
                message = "an encryption key's rotation entry would print a command that regenerates it";
              }
            ];
          }
          (
            pkgs.runCommand "rauthy-instances" { nativeBuildInputs = [ pkgs.openssl ]; } ''
              out=$PWD/first bash ${pkgs.writeText "first" "set -e\nmkdir $out\n${script false}"}
              [ "$(base64 -d first/key | wc -c)" = 32 ]
              if out=$PWD/none bash ${pkgs.writeText "failing" "mkdir $out\n${
                self.lib.rauthy.generatorScript {
                  file = "key";
                  generate = "false";
                }
              }"}; then
                echo "the generator hid that no key was made" >&2
                exit 1
              fi
              [ -z "$(ls none)" ]
              mkdir second
              if out=$PWD/second bash ${pkgs.writeText "second" (script true)}; then
                echo "the generator made a second key" >&2
                exit 1
              fi
              [ -z "$(ls second)" ]
              touch $out
            ''
          );
    };
}
