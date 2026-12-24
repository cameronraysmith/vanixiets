# checks.x86_64-linux.tern-remote: flake.lib.ternRemote.problems
# (modules/nixos/tern-remote.nix) finds nothing in a minimal NixOS host that
# enables the module, and exactly one problem in each mutant of that host's
# facts, one per judged property. A relay other than none must fail evaluation.
# One system is evaluated; the mutants change its facts only.
{
  self,
  inputs,
  lib,
  withSystem,
  ...
}:
{
  perSystem =
    { pkgs, system, ... }:
    let
      inherit (self.lib.ternRemote)
        factsOf
        problems
        meshInterface
        rootRoutesOf
        ;
      inherit (self.lib.tern) attachLinesOf keyBody sharedAttachKeys;

      # The hosts where a login key also attaches, named here so that a record
      # setting acceptsLoginKey on another host fails. On these, sshd's record
      # of logins no longer shows every use of that key: one through Tern is
      # only in Tern's own log.
      loginKeyHosts = [
        "pyrite"
        "stibnite"
      ];
      loginKeyAttaches =
        record:
        record.sessionHost != null
        &&
          lib.intersectLists (map keyBody (attachLinesOf self.users.crs58.meta record.sessionHost)) (
            map keyBody self.users.crs58.meta.sshKeys
          ) != [ ];

      fixtureMeta = rec {
        loginKeys = {
          previous = "ssh-rsa AAAAprevious login";
          current = "ssh-rsa AAAAcurrent login";
          phones = [ "ssh-rsa AAAAphonelogin phone" ];
        };
        attachKeys.phones = [ "ssh-ed25519 AAAAphoneattach phone" ];
        sshKeys = [ loginKeys.previous ] ++ loginKeys.phones ++ [ loginKeys.current ];
      };

      hostWith =
        extra:
        (inputs.nixpkgs.lib.nixosSystem {
          modules = [
            self.modules.nixos.tern-remote
            {
              nixpkgs.pkgs = withSystem "x86_64-linux" ({ fleetPkgs, ... }: fleetPkgs);
              boot.isContainer = true;
              system.stateVersion = "25.11";
              networking.hostName = "fixture";
              users.users.person = {
                isNormalUser = true;
                uid = 1000;
              };
              vanixiets.ternRemote = {
                enable = true;
                user = "person";
                reachesRoot = false;
                authorizedKeysFile = "/etc/tern/authorized_keys";
                memoryMax = "8G";
              };
            }
            extra
          ];
        }).config;

      facts = factsOf (hostWith { });
      mutant = change: {
        facts = lib.recursiveUpdate facts change;
        problems = 1;
      };
      service = change: mutant { serviceConfig = change; };
      replaced =
        from: to: mutant { execStart = builtins.replaceStrings [ from ] [ to ] facts.execStart; };

      # One stub host per route to root, and one with none.
      routes =
        {
          extraGroups ? [ ],
          members ? [ ],
          extraRules ? [ ],
          trusted ? [ "root" ],
        }:
        rootRoutesOf {
          users.users.person = {
            group = "users";
            inherit extraGroups;
          };
          users.groups.docker.members = members;
          security.sudo.extraRules = extraRules;
          nix.settings.trusted-users = trusted;
        } "person";
      ruleFor =
        change:
        {
          users = [ ];
          groups = [ ];
        }
        // change;
      rooted = {
        wheel = {
          extraGroups = [ "wheel" ];
        };
        sudoUser = {
          extraRules = [ (ruleFor { users = [ "person" ]; }) ];
        };
        sudoGroup = {
          extraRules = [ (ruleFor { groups = [ "users" ]; }) ];
        };
        trustedUser = {
          trusted = [ "person" ];
        };
        trustedGroup = {
          trusted = [ "@users" ];
        };
        everyoneTrusted = {
          trusted = [ "*" ];
        };
        dockerMember = {
          members = [ "person" ];
        };
      };

      relayed = builtins.tryEval (
        (hostWith { vanixiets.ternRemote.relay = "https://relay.example/"; }).vanixiets.ternRemote.relay
      );
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.tern-remote = {
        class = "medium";
        measured = false;
      };
      checks.tern-remote = self.lib.mkJudgeCheck pkgs {
        name = "tern-remote";
        judge = case: problems case.facts;
        cases = {
          asWritten = {
            inherit facts;
            problems = 0;
          };
          otherProgram = replaced facts.program "/bin/tern";
          everyAddress = replaced "[${facts.meshAddress}]" "[::]";
          noKeysFile = replaced "--authorized-keys" "--state-dir";
          keysInHome = mutant { authorizedKeysFile = "/home/person/.config/tern/authorized_keys"; };
          asRoot = service { User = "root"; };
          otherRuntimeDir = mutant { runtimeDir = null; };
          noOwnerTest = mutant { execStartPre = ""; };
          otherLanguage = mutant { lang = "de_DE.UTF-8"; };
          defaultKillMode = service { KillMode = "control-group"; };
          stopFirst = mutant { stopIfChanged = true; };
          defaultStartLimit = mutant { startLimitIntervalSec = 10; };
          noMemoryMax = service { MemoryMax = null; } // {
            problems = 2;
          };
          swapAllowed = service { MemorySwapMax = "infinity"; } // {
            problems = 2;
          };
          partialKill = service { OOMPolicy = "continue"; };
          windowDaemonUnlimited = mutant { dropInText = ""; };
          sandboxed = service { NoNewPrivileges = true; };
          secondInterface = mutant { interfacePorts.ztfixture = [ facts.port ]; };
          everyInterface = mutant { globalPorts = [ facts.port ]; };
          meshClosed = mutant { interfacePorts.${meshInterface} = [ ]; };
          rootUnstated = mutant { rootRoutes = [ "wheel" ]; };
        };
        assertions = [
          {
            assertion = !relayed.success;
            message = "a relay other than none evaluates";
          }
          {
            assertion = lib.hasInfix "--relay none" (builtins.replaceStrings [ "\"" ] [ "" ] facts.execStart);
            message = "the unit does not turn the relay off: ${facts.execStart}";
          }
          {
            assertion = lib.all (person: sharedAttachKeys person.meta == [ ]) (lib.attrValues self.users);
            message = "a key declared for attaching alone is also a login key";
          }
          {
            assertion =
              lib.attrNames (lib.filterAttrs (_: loginKeyAttaches) self.lib.tern.hosts) == loginKeyHosts;
            message = "the hosts where a login key attaches are not exactly ${lib.concatStringsSep ", " loginKeyHosts}";
          }
          {
            assertion =
              attachLinesOf fixtureMeta { acceptsLoginKey = true; }
              == [ fixtureMeta.loginKeys.current ] ++ fixtureMeta.attachKeys.phones;
            message = "a host accepting the login key does not list exactly the current one and the phones' attach keys";
          }
          {
            assertion = attachLinesOf fixtureMeta { acceptsLoginKey = false; } == fixtureMeta.attachKeys.phones;
            message = "a host not accepting the login key lists more than the phones' attach keys";
          }
          {
            assertion = routes { extraRules = [ (ruleFor { groups = [ "wheel" ]; }) ]; } == [ ];
            message = "an account with no route to root is given one";
          }
          {
            assertion = lib.all (host: lib.length (routes host) == 1) (lib.attrValues rooted);
            message = "a route to root is missed: ${builtins.toJSON (lib.mapAttrs (_: routes) rooted)}";
          }
          {
            assertion =
              sharedAttachKeys (fixtureMeta // { attachKeys.phones = [ "ssh-rsa AAAAcurrent attach" ]; })
              == [ "AAAAcurrent" ];
            message = "a key held to attach and to log in is not found";
          }
        ];
      };
    };
}
