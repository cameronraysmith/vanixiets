# checks.x86_64-linux.ironstar-instances: two instances of
# flake.modules.nixos.ironstar share nothing on a host, and the module refuses
# those that would; one signs people in at a Rauthy on the same host, which
# takes ironstar's own description of its client; settings that must have no
# spelling are refused, each beside a legal twin. The modules are evaluated
# beside stubs of the options they write.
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
      evaluate =
        host:
        (lib.evalModules {
          specialArgs.pkgs = fleetPkgs;
          modules = [
            self.modules.nixos.ironstar
            self.modules.nixos.rauthy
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
                networking = {
                  hostName = "stub";
                  nftables = {
                    enable = lib.mkDefault false;
                    flushRuleset = true;
                  };
                };
                systemd.package = fleetPkgs.systemd;
                boot.loader.grub = {
                  enable = true;
                  default = "0";
                  extraEntriesBeforeNixOS = false;
                };
              };
            }
            host
          ];
        }).config;

      # Any program: the check reads what is written about it, never runs it.
      package = fleetPkgs.hello;
      elsewhere = {
        inherit package;
        signIn = {
          domain = "ironstar.example.net";
          issuer = "https://auth.example.net/auth/v1/";
        };
      };
      alone = {
        inherit package;
        port = 8171;
      };
      ironstars = instances: evaluate { vanixiets.ironstar = instances; };

      # Two ironstars and their Rauthy on a host: the host names each client's
      # entry once, and the client is declared where ironstar is. One is behind
      # a proxy that this host does not run.
      together = evaluate (
        { config, ... }:
        {
          vanixiets.rauthy.main = {
            domain = "auth.example.org";
            administrator = "ada@example.org";
            clients = {
              ironstar = config.vanixiets.ironstar.main.registration;
              ironstar-trial = config.vanixiets.ironstar.trial.registration;
            };
          };
          vanixiets.ironstar = {
            main = {
              inherit package;
              signIn = {
                domain = "ironstar.example.org";
                issuer = "https://auth.example.org/auth/v1/";
                clientSecret = "rauthy-main-client-ironstar";
                admin = "abc123";
                accountPage = "https://auth.example.org/auth/v1/account";
              };
            };
            trial = {
              followsLink = "/var/lib/builds/trial";
              port = 8172;
              madeUpData = true;
              reachesOnly = "192.0.2.1";
              signIn = {
                domain = "ironstar.example.internal";
                issuer = "https://auth.example.org/auth/v1/";
                client = "ironstar-trial";
                clientSecret = "rauthy-main-client-ironstar-trial";
                nginx = false;
              };
            };
          };
        }
      );
      failed = config: map (a: a.message) (lib.filter (a: !a.assertion) config.assertions);
      registered = together.vanixiets.rauthy.main.clients;
      environment = together.systemd.services.ironstar-main.environment;
      trialEnvironment = together.systemd.services.ironstar-trial.environment;

      # What an instance occupies on its host, as names.
      occupied =
        instances:
        let
          config = ironstars instances;
          # The others are the host's own, once for all of them.
          unit = removeAttrs config.systemd.services [
            "observability-notify@"
            "start-up-system"
          ];
        in
        {
          units = lib.attrNames unit;
          accounts = lib.attrNames config.users.users;
          directories = lib.concatMap lib.attrNames (lib.attrValues config.systemd.tmpfiles.settings);
          sockets = lib.catAttrs "SocketBindAllow" (lib.catAttrs "serviceConfig" (lib.attrValues unit));
        };
      other = elsewhere // {
        port = 8172;
      };
      both = occupied { inherit elsewhere alone; };
      apart = lib.zipAttrs [
        (occupied { inherit elsewhere; })
        (occupied { inherit alone; })
      ];
      mixed = lib.filterAttrs (
        kind: sides:
        lib.intersectLists (lib.head sides) (lib.last sides) != [ ]
        || lib.sort lib.lessThan (lib.concatLists sides) != lib.sort lib.lessThan both.${kind}
      ) apart;

      followed = {
        package = null;
        madeUpData = true;
        inherit (together.vanixiets.ironstar.trial) followsLink reachesOnly;
      };
      judge =
        case:
        failed (evaluate {
          vanixiets.ironstar = case.instances;
          networking.nftables.enable = case.flushes or false;
          services.observability-notify.units = case.reported or [ "ironstar-other-announce" ];
        });
      case = problems: change: {
        inherit problems;
        instances = {
          inherit elsewhere;
          other =
            other
            // {
              signIn = other.signIn // {
                domain = "other.example.net";
                client = "other";
              };
            }
            // change;
        };
      };

      # Each `bad` fails to evaluate, and its twin, which differs in that one
      # thing, does not.
      evaluates =
        change:
        let
          instance = (ironstars { one = elsewhere // change; }).vanixiets.ironstar.one;
        in
        (builtins.tryEval (
          builtins.deepSeq [
            instance.signIn
            instance.collector
            instance.package.name
          ] true
        )).success;
      signIn = change: { signIn = elsewhere.signIn // change; };
      illegal = {
        signInWithoutServer = {
          bad.signIn = removeAttrs elsewhere.signIn [ "issuer" ];
          good.signIn = elsewhere.signIn;
        };
        signInWithoutName = {
          bad.signIn = removeAttrs elsewhere.signIn [ "domain" ];
          good.signIn = null;
        };
        nameWithScheme = {
          bad = signIn { domain = "https://ironstar.example.net"; };
          good = signIn { domain = "ironstar.example.net"; };
        };
        serverWithoutEncryption = {
          bad = signIn { issuer = "http://auth.example.net/auth/v1/"; };
          good = signIn { issuer = "https://auth.example.net/auth/v1/"; };
        };
        nobodyByEmptyName = {
          bad = signIn { admin = ""; };
          good = signIn { admin = null; };
        };
        encryptedCollector = {
          bad.collector = "https://collector.example.org:4320";
          good.collector = "http://collector.example.org:4320";
        };
      };
      spelled = lib.filterAttrs (_: case: evaluates case.bad || !evaluates case.good) illegal;
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.ironstar-instances = {
        class = "medium";
        measured = false;
      };
      checks.ironstar-instances = self.lib.judgeCases {
        name = "ironstar-instances";
        inherit judge;
        cases = {
          apart = case 0 { };
          samePort = case 1 { port = 8170; };
          sameDirectory = case 1 { stateDirectory = "/var/lib/ironstar-elsewhere"; };
          sameDomain = case 1 {
            signIn = elsewhere.signIn // {
              client = "other";
            };
          };
          sameClient = case 1 {
            signIn = elsewhere.signIn // {
              domain = "other.example.net";
            };
          };
          undeclaredSecret = case 1 {
            signIn = elsewhere.signIn // {
              domain = "other.example.net";
              client = "other";
              clientSecret = "rauthy-main-client-ironstar";
            };
          };
          neitherPackageNorLink = case 1 { package = null; };
          linkWithRealData = case 1 (followed // { madeUpData = false; });
          onlyLink = case 0 followed;
          announcedRelease = case 0 {
            announceTo = "fleet-releases";
            reachesOnly = "192.0.2.1";
          };
          announcedInTheOpen = case 1 { announceTo = "fleet-releases"; };
          announcedAndUnreported =
            case 1 {
              announceTo = "fleet-releases";
              reachesOnly = "192.0.2.1";
            }
            // {
              reported = [ ];
            };
          announcedLink = case 1 (followed // { announceTo = "fleet-releases"; });
          deletedRule = case 1 followed // {
            flushes = true;
          };
          noRuleToDelete = case 0 { } // {
            flushes = true;
          };
          longName = {
            problems = 1;
            instances.abcdefghijklmnop = elsewhere;
          };
        };
        assertions = [
          {
            assertion = spelled == { };
            message = "accepted although illegal, or refused although legal: ${toString (lib.attrNames spelled)}";
          }
          {
            assertion = mixed == { };
            message = "two instances share something, or one lacks its own: ${toString (lib.attrNames mixed)}";
          }
          {
            assertion =
              let
                withoutSignIn = ironstars { inherit alone; };
              in
              !(withoutSignIn.services ? nginx.virtualHosts)
              && lib.hasSuffix " --local" withoutSignIn.systemd.services.ironstar-alone.serviceConfig.ExecStart;
            message = "an instance without sign-in has a virtual host, or the program is not told to do without";
          }
          {
            assertion =
              together.services.nginx.virtualHosts ? "ironstar.example.org"
              && !(together.services.nginx.virtualHosts ? "ironstar.example.internal");
            message = "`signIn.nginx` does not decide whether there is a virtual host";
          }
          {
            assertion = failed together == [ ];
            message = "two ironstars and one Rauthy on a host: ${toString (failed together)}";
          }
          {
            assertion =
              lib.all
                (
                  { client, address }:
                  registered.${client}.redirect_uris == [ "${address}/callback" ]
                  && registered.${client}.backchannel_logout_uri == "${address}/sign-out/server"
                  && registered.${client}.force_mfa
                  && registered.${client}.confidential
                )
                [
                  {
                    client = "ironstar";
                    address = "https://ironstar.example.org";
                  }
                  {
                    client = "ironstar-trial";
                    address = "https://ironstar.example.internal";
                  }
                ];
            message = "Rauthy does not get each ironstar's client as ironstar describes it";
          }
          {
            assertion =
              let
                restarts =
                  client:
                  lib.naturalSort together.vanixiets.secrets."rauthy-main-client-${client}".files.secret.restartUnits;
              in
              restarts "ironstar" == [
                "ironstar-main.service"
                "rauthy-main.service"
              ]
              && restarts "ironstar-trial" == [ "rauthy-main.service" ];
            message = "a new client secret does not restart Rauthy and the ironstar that has it, or a switch would start one that follows a link";
          }
          {
            assertion = trialEnvironment ? IRONSTAR_NOTICE && !(environment ? IRONSTAR_NOTICE);
            message = "`madeUpData` does not decide whether the pages say that this is a trial copy";
          }
          {
            assertion =
              !(together.vanixiets.secrets ? ironstar-main-client)
              && (ironstars { inherit elsewhere; }).vanixiets.secrets.ironstar-elsewhere-client.prompts ? secret;
            message = "the client's secret is not declared exactly once";
          }
          {
            assertion =
              environment.IRONSTAR_SIGN_IN_ADMIN == "abc123"
              && environment.IRONSTAR_ADDRESS == "https://ironstar.example.org"
              && environment.IRONSTAR_SIGN_IN_SECRET_FILE == "%d/client";
            message = "the program does not get the settings for signing in";
          }
          {
            assertion =
              environment.IRONSTAR_SIGN_IN_ACCOUNT_PAGE == "https://auth.example.org/auth/v1/account"
              && !(trialEnvironment ? IRONSTAR_SIGN_IN_ACCOUNT_PAGE);
            message = "the account page is not exactly where it is set";
          }
          {
            assertion = lib.all (client: lib.elem "profile" client.scopes && lib.elem "email" client.scopes) [
              registered.ironstar
              registered.ironstar-trial
            ];
            message = "ironstar may not ask its server for name and email address";
          }
          {
            assertion =
              let
                inherit
                  ((ironstars {
                    one = alone // {
                      programs.row-counter = package;
                    };
                  }).systemd.services.ironstar-one
                  )
                  environment
                  serviceConfig
                  ;
              in
              lib.hasPrefix builtins.storeDir environment.IRONSTAR_PROGRAMS
              && !serviceConfig.MemoryDenyWriteExecute
              && !(together.systemd.services.ironstar-main.environment ? IRONSTAR_PROGRAMS)
              && together.systemd.services.ironstar-main.serviceConfig.MemoryDenyWriteExecute;
            message = "the analysis programs are not optional, ironstar is not told of them, or they may not compile code";
          }
          {
            assertion =
              !(builtins.tryEval (
                builtins.deepSeq
                  (ironstars {
                    one = alone // {
                      programs."../escape" = package;
                    };
                  }).systemd.services.ironstar-one.environment
                  true
              )).success;
            message = "a program's name can lead out of its folder";
          }
          {
            assertion =
              environment.IRONSTAR_BUNDLED_DATASETS == "true"
              && !(
                (ironstars {
                  one = alone // {
                    bundledDatasets = false;
                  };
                }).systemd.services.ironstar-one.environment
                  ? IRONSTAR_BUNDLED_DATASETS
              );
            message = "the datasets that come with ironstar are not brought in, or cannot be left out";
          }
        ];
      } (pkgs.runCommand "ironstar-instances" { } "touch $out");
    };
}
