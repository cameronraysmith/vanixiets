# checks.x86_64-linux.fleet-deployer-obligations: the judges of
# flake.lib.fleetDeployer (modules/lib/fleet-deployer.nix) over literal
# fixtures, each mutant expected to yield exactly one problem.
#
# - targetsFrom keeps only enabled, non-excluded NixOS and darwin machines.
# - policyProblems fails a disabled, excluded or non-system target and a
#   reach outside the role policy (shared server: operators; personal
#   machine: its primary user and the admin).
# - steeringProblems fails a steering key that is also a session key,
#   another steering key (once per holder, the same person's included), or
#   a login or signing key.
# - hostProblems fails a missing primary-user account, a non-target or a
#   second account carrying one of the deployer's keys or a line with the
#   deployer's options, a target whose deploy account does not carry exactly
#   one restricted line per declared key (on the deployer host, the line
#   that also admits loopback; elsewhere, the line that does not): a
#   declared key missing, a line twice, or a deployer line with an
#   undeclared key, with one key declared and with two during a key's
#   replacement; a deployer account whose keys are not the
#   requesters' forced-command lines, a deployer host whose key
#   directory or key generation is declared wider, and a darwin target whose
#   rollback watcher job is undeclared, bootstrapped outside launchd's system
#   domain, run as another user, kept alive or running another program (F84).
#
# Per-host facts are asserted by modules/checks/machines.nix on every
# nixos-<host> and darwin-<host> check, which already evaluates the
# configuration; no host is evaluated here.
{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      d = self.lib.fleetDeployer;
      key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFixtureDeployerKeyFixtureDeployerKeyFix deployer";
      other = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOtherOtherOtherOtherOtherOtherOtherOthe other";
      reqKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIRequesterRequesterRequesterRequesterReq req";
      line = d.targetKeyLine false key;
      deployerLine = d.targetKeyLine true key;
      # The key a replacement adds beside `key`, and a deployer line with a
      # key nobody declared.
      newKey = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQFixtureNewDeployerKeyFixtureNewDeployerKeyFixtur deployer-new";
      newLine = d.targetKeyLine false newKey;
      strayLine = d.targetKeyLine false other;
      requesterLines = [ (d.requestKeyLine "cameron" reqKey) ];
      deployerUnit = {
        keysUMask = d.keyUMask;
        tmpfiles = [ "d /var/lib/${d.account}/keys ${d.keyDirMode} ${d.account} ${d.account} -" ];
      };

      # policy fixtures
      inventory = {
        a = "nixos";
        b = "darwin";
        off = "nixos";
        ws = "darwin";
        phone = "android";
      };
      primaries = {
        a = null;
        b = "pat";
        off = null;
        ws = "op";
        phone = null;
      };
      policyArgs = {
        targets = [
          "a"
          "b"
        ];
        enabledOf = name: name != "off";
        excluded = [ "ws" ];
        classOf = name: inventory.${name};
        primaryUserOf = name: primaries.${name};
        operators = [
          "op"
          "ops2"
        ];
        admin = "op";
        reach = {
          op = [
            "a"
            "b"
          ];
          ops2 = [ "a" ];
          pat = [ "b" ];
        };
      };
      policyCases = {
        accepted = {
          args = policyArgs;
          problems = 0;
        };
        disabledTarget = {
          args = policyArgs // {
            targets = policyArgs.targets ++ [ "off" ];
          };
          problems = 1;
        };
        excludedTarget = {
          args = policyArgs // {
            targets = policyArgs.targets ++ [ "ws" ];
          };
          problems = 1;
        };
        phoneTarget = {
          args = policyArgs // {
            targets = policyArgs.targets ++ [ "phone" ];
          };
          problems = 1;
        };
        operatorOnPersonal = {
          args = policyArgs // {
            reach = policyArgs.reach // {
              ops2 = [
                "a"
                "b"
              ];
            };
          };
          problems = 1;
        };
        primaryOnShared = {
          args = policyArgs // {
            reach = policyArgs.reach // {
              pat = [
                "a"
                "b"
              ];
            };
          };
          problems = 1;
        };
      };
      derivedTargets =
        d.targetsFrom {
          inherit (policyArgs) enabledOf excluded classOf;
        } (lib.attrNames inventory) == [
          "a"
          "b"
        ];

      # steering key fixtures
      steerKeyMaterial = "sk-ssh-ed25519@openssh.com AAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tSteerSteerSteerSteerSte";
      steerKey = "${steerKeyMaterial} op";
      secondSteerKey = "sk-ssh-ed25519@openssh.com AAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tSecondSecondSecondSecond op second";
      otherSteerKey = "sk-ssh-ed25519@openssh.com AAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tOtherOtherOtherOtherOth pat";
      steeringArgs = {
        requesters = {
          op = {
            sshPublicKey = reqKey;
            steeringKeys = [
              steerKey
              secondSteerKey
            ];
          };
          pat = {
            sshPublicKey = other;
            steeringKeys = [ otherSteerKey ];
          };
        };
        others = [ key ];
      };
      steeringCases = {
        steeringApart = {
          args = steeringArgs;
          problems = 0;
        };
        steeringIsSessionKey = {
          args = lib.recursiveUpdate steeringArgs {
            requesters.op.steeringKeys = [
              steerKey
              "${other} as-steering"
            ];
          };
          problems = 1;
        };
        steeringIsLoginOrSigningKey = {
          args = steeringArgs // {
            others = [ "${steerKey} login" ];
          };
          problems = 1;
        };
        steeringShared = {
          args = lib.recursiveUpdate steeringArgs { requesters.pat.steeringKeys = [ steerKey ]; };
          problems = 2;
        };
        # The second copy has no comment, so its message names it by position.
        steeringRepeated = {
          args = lib.recursiveUpdate steeringArgs {
            requesters.op.steeringKeys = [
              steerKey
              steerKeyMaterial
            ];
          };
          problems = 2;
        };
      };
      steeringNamed =
        d.steeringProblems steeringCases.steeringRepeated.args == [
          "op's steering key \"op\" is also a session, login, signing or other steering key"
          "op's steering key 2 is also a session, login, signing or other steering key"
        ];

      # host fixtures
      host = {
        name = "h";
        isTarget = true;
        isDarwin = false;
        deployUser = "root";
        primaryUser = null;
        sshPublicKeys = [ key ];
        inherit requesterLines;
        isDeployer = false;
        facts = {
          users = {
            root = [ line ];
            alice = [ other ];
          };
          deployerUnit = null;
          localSecrets = [
            {
              path = "sops/secrets/h-age.key";
              readable = true;
            }
            {
              path = "vars/per-machine/h/activation/key";
              readable = true;
            }
          ];
          watcher = null;
        };
      };
      # A target during a key's replacement: both keys declared and carried.
      overlap = host // {
        sshPublicKeys = [
          key
          newKey
        ];
        facts = host.facts // {
          users = host.facts.users // {
            root = [
              line
              newLine
            ];
          };
        };
      };
      overlapWithRoot = root: {
        args = overlap // {
          facts = overlap.facts // {
            users = overlap.facts.users // {
              inherit root;
            };
          };
        };
        problems = 1;
      };
      deployer = host // {
        isTarget = true;
        facts = host.facts // {
          users = host.facts.users // {
            root = [ deployerLine ];
            ${d.account} = requesterLines;
          };
          inherit deployerUnit;
        };
        isDeployer = true;
      };
      macJob = {
        Label = "org.vanixiets.fleet-deploy-watch";
        ProgramArguments = [
          "/nix/store/00000000000000000000000000000000-fleet-deploy-watch/bin/fleet-deploy-watch"
          "--run"
        ];
        RunAtLoad = true;
        KeepAlive = false;
      };
      mac = host // {
        isDarwin = true;
        deployUser = "op";
        facts = host.facts // {
          users = {
            op = [ line ];
            alice = [ other ];
          };
          watcher = {
            domain = "system";
            job = macJob;
          };
        };
      };
      macWith =
        watcher:
        mac
        // {
          facts = mac.facts // {
            inherit watcher;
          };
        };
      hostCases = {
        activationVarWithoutGroup = {
          args = host // {
            facts = host.facts // {
              localSecrets = host.facts.localSecrets ++ [
                {
                  path = "vars/per-machine/h/new-activation/key";
                  readable = false;
                }
              ];
            };
          };
          problems = 1;
        };
        machineKeyWithoutGroup = {
          args = host // {
            facts = host.facts // {
              localSecrets = [
                {
                  path = "sops/secrets/h-age.key";
                  readable = false;
                }
              ];
            };
          };
          problems = 1;
        };
        acceptedTarget = {
          args = host;
          problems = 0;
        };
        acceptedNonTarget = {
          args = host // {
            isTarget = false;
            facts = host.facts // {
              users = removeAttrs host.facts.users [ "root" ];
            };
          };
          problems = 0;
        };
        acceptedDeployer = {
          args = deployer;
          problems = 0;
        };
        unprovisionedTarget = {
          args = host // {
            sshPublicKeys = [ ];
            facts = host.facts // {
              users.root = [ ];
            };
          };
          problems = 0;
        };
        primaryWithoutAccount = {
          args = host // {
            primaryUser = "pat";
          };
          problems = 1;
        };
        nonTargetCarriesKey = {
          args = host // {
            isTarget = false;
          };
          problems = 1;
        };
        secondAccountCarriesKey = {
          args = host // {
            facts = host.facts // {
              users = host.facts.users // {
                alice = [ line ];
              };
            };
          };
          problems = 1;
        };
        unrestrictedLine = {
          args = host // {
            facts = host.facts // {
              users = host.facts.users // {
                root = [ key ];
              };
            };
          };
          problems = 1;
        };
        targetLacksKey = {
          args = host // {
            facts = host.facts // {
              users = host.facts.users // {
                root = [ ];
              };
            };
          };
          problems = 1;
        };
        strayDeployerLine = {
          args = host // {
            facts = host.facts // {
              users = host.facts.users // {
                root = [
                  line
                  strayLine
                ];
              };
            };
          };
          problems = 1;
        };
        secondAccountCarriesStrayLine = {
          args = host // {
            facts = host.facts // {
              users = host.facts.users // {
                alice = [ strayLine ];
              };
            };
          };
          problems = 1;
        };
        nonTargetCarriesStrayLine = {
          args = host // {
            isTarget = false;
            facts = host.facts // {
              users.alice = [ strayLine ];
            };
          };
          problems = 1;
        };
        overlapAccepted = {
          args = overlap;
          problems = 0;
        };
        overlapAcceptedDeployer = {
          args = deployer // {
            sshPublicKeys = overlap.sshPublicKeys;
            facts = deployer.facts // {
              users = deployer.facts.users // {
                root = [
                  (d.targetKeyLine true newKey)
                  deployerLine
                ];
              };
            };
          };
          problems = 0;
        };
        overlapLacksPrevious = overlapWithRoot [ newLine ];
        overlapLacksCurrent = overlapWithRoot [ line ];
        overlapLineTwice = overlapWithRoot [
          line
          newLine
          newLine
        ];
        overlapStrayDeployerLine = overlapWithRoot [
          line
          newLine
          strayLine
        ];
        overlapSecondAccountCarriesPrevious = {
          args = overlap // {
            facts = overlap.facts // {
              users = overlap.facts.users // {
                alice = [ line ];
              };
            };
          };
          problems = 1;
        };
        overlapNonTargetCarriesCurrent = {
          args = overlap // {
            isTarget = false;
            facts = overlap.facts // {
              users.alice = [ newLine ];
            };
          };
          problems = 1;
        };
        deployerLineWithoutLoopback = {
          args = deployer // {
            facts = deployer.facts // {
              users = deployer.facts.users // {
                root = [ line ];
              };
            };
          };
          problems = 1;
        };
        targetLineWithLoopback = {
          args = host // {
            facts = host.facts // {
              users = host.facts.users // {
                root = [ deployerLine ];
              };
            };
          };
          problems = 1;
        };
        deployerExtraKey = {
          args = deployer // {
            facts = deployer.facts // {
              users = deployer.facts.users // {
                ${d.account} = requesterLines ++ [ other ];
              };
            };
          };
          problems = 1;
        };
        deployerWideKeyDir = {
          args = deployer // {
            facts = deployer.facts // {
              deployerUnit = deployerUnit // {
                tmpfiles = [ "d /var/lib/${d.account}/keys 0755 ${d.account} ${d.account} -" ];
              };
            };
          };
          problems = 1;
        };
        deployerWideUMask = {
          args = deployer // {
            facts = deployer.facts // {
              deployerUnit = deployerUnit // {
                keysUMask = "0077";
              };
            };
          };
          problems = 1;
        };
        deployerOutsideHost = {
          args = host // {
            facts = host.facts // {
              inherit deployerUnit;
            };
          };
          problems = 1;
        };
        macAccepted = {
          args = mac;
          problems = 0;
        };
        macWatcherUndeclared = {
          args = macWith null;
          problems = 1;
        };
        macWatcherInUserDomain = {
          args = macWith {
            domain = "gui/502";
            job = macJob;
          };
          problems = 1;
        };
        macWatcherAsDeployUser = {
          args = macWith {
            domain = "system";
            job = macJob // {
              UserName = "op";
            };
          };
          problems = 1;
        };
        macWatcherKeptAlive = {
          args = macWith {
            domain = "system";
            job = macJob // {
              KeepAlive = true;
            };
          };
          problems = 1;
        };
        macWatcherOtherProgram = {
          args = macWith {
            domain = "system";
            job = macJob // {
              ProgramArguments = [
                "/bin/sh"
                "-c"
                "true"
              ];
            };
          };
          problems = 1;
        };
      };

      # One case set: the policy cases carry their own judge, the host cases
      # use the default one.
      cases =
        lib.mapAttrs (
          _: case:
          case
          // {
            judge = c: d.policyProblems c.args;
          }
        ) policyCases
        // lib.mapAttrs (
          _: case:
          case
          // {
            judge = c: d.steeringProblems c.args;
          }
        ) steeringCases
        // hostCases;
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        fleet-deployer-obligations.class = "small";
      };
      checks.fleet-deployer-obligations = self.lib.mkJudgeCheck pkgs {
        name = "fleet-deployer-obligations";
        judge = case: d.hostProblems case.args;
        inherit cases;
        assertions = [
          {
            assertion = derivedTargets;
            message = "targetsFrom misderives the targets";
          }
          {
            assertion = steeringNamed;
            message = "steeringProblems names a steering key neither by its comment nor by its position";
          }
        ];
      };
    };
}
