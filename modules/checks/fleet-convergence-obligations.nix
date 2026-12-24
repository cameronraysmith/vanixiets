# checks.x86_64-linux.fleet-convergence-obligations: the judges of
# flake.lib.fleetConvergence (modules/lib/fleet-convergence.nix) over
# fixtures. The accepted fixtures yield no problem; each mutant yields
# exactly one, naming its host.
#
# Per-host facts are read from each configuration by the machine checks
# (modules/checks/machines.nix); no fleet host is evaluated here.
{
  self,
  lib,
  inputs,
  withSystem,
  ...
}:
let
  steeringKey = "sk-ssh-ed25519@openssh.com AAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tFixtureSteering fixture steering";
  signers = [
    steeringKey
    "sk-ssh-ed25519@openssh.com AAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tFixtureSecond fixture steering second"
  ];
  enrolledFixture = {
    vanixiets.fleetConvergence = {
      enrolled = true;
      inherit signers;
    };
  };
  # The pushOnly facts need the host's clan vars, which the minimal
  # configuration has none of; the other cases judge that list.
  builtFacts =
    name: hostConfig: self.lib.fleetConvergence.factsOf name hostConfig // { pushOnly = null; };
  # Minimal converging hosts built from flake.modules.<class>.fleet-convergence,
  # enrolled with the fixture signers; their facts are read as the machine
  # checks read a host's.
  builtConfigs = {
    pyrite =
      (import ./_converging-host.nix {
        inherit
          self
          inputs
          withSystem
          signers
          ;
      }).config;
    argentum =
      (inputs.nix-darwin.lib.darwinSystem {
        modules = [
          self.modules.darwin.fleet-convergence
          enrolledFixture
          {
            nixpkgs.pkgs = withSystem "aarch64-darwin" ({ fleetPkgs, ... }: fleetPkgs);
            system.stateVersion = 6;
            networking.hostName = "argentum";
          }
        ];
      }).config;
  };
  built = lib.mapAttrs builtFacts builtConfigs;
  # The built pyrite with its remote's agent socket set over the evaluated
  # value, which costs no second system. mapAttrs sets only an option comin
  # declares, so the case fails if comin renames it.
  agentSocketFacts =
    let
      config = builtConfigs.pyrite;
      inherit (config) services;
      withSocket = lib.mapAttrs (
        option: value: if option == "ssh_agent_sock_path" then "/run/fixture-agent.sock" else value
      );
    in
    builtFacts "pyrite" (
      config
      // {
        services = services // {
          comin = services.comin // {
            remotes = map (r: r // { auth = withSocket r.auth; }) services.comin.remotes;
          };
        };
      }
    );
in
{
  perSystem =
    { pkgs, system, ... }:
    let
      d = self.lib.fleetConvergence;
      other = "sk-ssh-ed25519@openssh.com AAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tFixtureOther other steering";
      software = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFixtureSoftwareKeyFixtureSoftwareKeyF software";
      signersRestart = "/nix/store/33333333333333333333333333333333-fleet-converge-signers/bin/fleet-converge-signers";
      signersFile = "/nix/store/44444444444444444444444444444444-etc-comin-allowed-signers";
      gate = "/nix/store/00000000000000000000000000000000-fleet-converge-gate/bin/fleet-converge-gate";
      health = "/nix/store/11111111111111111111111111111111-fleet-converge-health/bin/fleet-converge-health";

      hosts = [
        "argentum"
        "cinnabar"
        "magnetite"
        "pyrite"
        "rosegold"
      ];
      planArgs = {
        inherit hosts;
        inherit (d) plan lastHost;
        waves = d.plan;
        enrolled = [ ];
        observeOnly = hosts;
        pushOnlyHosts = hosts;
        inherit signers;
        steeringKeys = signers;
      };
      planCase = names: overrides: {
        inherit names;
        problems = if names == null then 0 else 1;
        judge = _: d.planProblems (planArgs // overrides);
      };

      cominOf =
        class: wave:
        {
          remotes = [
            {
              url = d.remote;
              credential = false;
              branch = d.branchOf wave;
              operation = if class == "nixos" then "test" else "switch";
              testing = "";
            }
          ];
          confirmer = "manual";
          inherit (d) exporter grpcSocket;
          gpgKeys = [ ];
          allowedSignersPath = if class == "nixos" then signersFile else "/etc/${d.allowedSignersEtc}";
          allowedSignersFile = signersFile;
          allowedSigners = map d.allowedSignersLine signers;
          signersRestart = [
            signersRestart
            signersFile
          ];
          postBuild = gate;
          postDeployment = health;
          gateScheduled = true;
        }
        // (
          if class == "nixos" then
            {
              nixConfig = d.parseNixConfig ''
                max-jobs = 0
                builders =
                always-allow-substitutes = true
              '';
              nix = "locked";
              memoryMax = "3G";
              evalLock = true;
            }
          else
            {
              nixConfig = d.parseNixConfig ''
                max-jobs = 0
                builders =
              '';
              nix = "stock";
              memoryMax = null;
              evalLock = false;
            }
        );
      # Paths spelt without clan's layout: the judge compares lists only.
      pushOnly = name: {
        listed = [
          "fixture/${name}/zfs/key"
          "sops/machines/${name}"
        ];
        declared = [
          "fixture/${name}/zfs/key"
          "sops/machines/${name}"
        ];
      };
      hostsFacts = {
        magnetite = {
          class = "nixos";
          wave = 4;
        };
        pyrite = {
          class = "nixos";
          wave = 1;
        };
        cinnabar = {
          class = "nixos";
          wave = 2;
        };
        rosegold = {
          class = "darwin";
          wave = 3;
        };
      };
      factsOf = name: {
        inherit (hostsFacts.${name}) class;
        configurationRevision = null;
        comin = cominOf hostsFacts.${name}.class hostsFacts.${name}.wave;
        pushOnly = pushOnly name;
      };
      hostSigners = signers;
      # A pyrite whose declared signers and allowed-signers file are both
      # `list`.
      signedBy =
        list:
        hostCase "pyrite" "pyrite" {
          signers = list;
          comin = setComin { allowedSigners = map d.allowedSignersLine list; };
        };
      # A host case: `edit` maps the accepted facts to the mutant's.
      hostCase =
        name: names:
        {
          isEnrolled ? true,
          signers ? hostSigners,
          isObserveOnly ? false,
          gateWaits ? [
            "needs-push"
            "machine-key"
          ],
          edit ? facts: facts,
          comin ? null,
        }:
        {
          inherit names;
          problems = if names == null then 0 else 1;
          judge =
            _:
            d.hostProblems {
              inherit
                name
                isEnrolled
                signers
                gate
                health
                signersRestart
                isObserveOnly
                gateWaits
                ;
              inherit (hostsFacts.${name}) wave;
              facts =
                let
                  facts = edit (factsOf name);
                in
                if comin == null then facts else facts // { comin = comin facts.comin; };
            };
        };
      setComin = attrs: c: c // attrs;
      # Pyrite with its machine key alone listed, and as declared what the
      # push-only derivation reads from one generator whose secret file is
      # needed for `phase`.
      phaseCase =
        names: phase:
        hostCase "pyrite" names {
          edit =
            f:
            f
            // {
              pushOnly = {
                listed = [
                  "sops/machines/pyrite"
                  "sops/secrets/pyrite-age.key"
                ];
                declared = d.pushOnlyPathsFrom "pyrite" {
                  disk = {
                    share = false;
                    files.passphrase = {
                      secret = true;
                      neededFor = phase;
                    };
                  };
                };
              };
            };
        };

      cases = {
        plan-accepted = planCase null { };
        plan-magnetite-not-alone-last = planCase "magnetite" {
          waves = [
            [
              "argentum"
              "pyrite"
            ]
            [ "cinnabar" ]
            [
              "magnetite"
              "rosegold"
            ]
          ];
        };
        plan-magnetite-earlier = planCase "magnetite" {
          waves = [
            [
              "argentum"
              "pyrite"
            ]
            [ "magnetite" ]
            [ "cinnabar" ]
            [ "rosegold" ]
          ];
        };
        plan-argentum-after-cinnabar = planCase "argentum" {
          waves = [
            [ "pyrite" ]
            [ "cinnabar" ]
            [
              "argentum"
              "rosegold"
            ]
            [ "magnetite" ]
          ];
        };
        plan-rosegold-first = planCase "rosegold" {
          waves = [
            [
              "argentum"
              "pyrite"
              "rosegold"
            ]
            [ "cinnabar" ]
            [ "magnetite" ]
          ];
        };
        plan-host-in-two-waves = planCase "pyrite" {
          waves = [
            [
              "argentum"
              "pyrite"
            ]
            [
              "cinnabar"
              "pyrite"
            ]
            [ "rosegold" ]
            [ "magnetite" ]
          ];
        };
        plan-host-in-none = planCase "cinnabar" {
          waves = [
            [
              "argentum"
              "pyrite"
            ]
            [ "rosegold" ]
            [ "magnetite" ]
          ];
        };
        plan-enrolled-not-converging = planCase "stibnite" { enrolled = [ "stibnite" ]; };
        plan-signer-apart-from-steering-keys = planCase "meta.steeringKeys" {
          signers = signers ++ [ other ];
        };
        plan-steering-key-left-out = planCase "meta.steeringKeys" {
          signers = [ steeringKey ];
        };
        plan-converging-after-empty-wave = planCase "cinnabar" {
          enrolled = [
            "argentum"
            "cinnabar"
          ];
          observeOnly = lib.remove "cinnabar" hosts;
        };
        plan-converging-first-wave = planCase null {
          enrolled = [
            "cinnabar"
            "pyrite"
          ];
          observeOnly = lib.subtractLists [
            "cinnabar"
            "pyrite"
          ] hosts;
        };

        magnetite-accepted = hostCase "magnetite" null { };
        pyrite-accepted = hostCase "pyrite" null { };
        rosegold-accepted = hostCase "rosegold" null { };
        not-enrolled-accepted = hostCase "pyrite" null {
          isEnrolled = false;
          edit = f: f // { comin = null; };
        };
        enrolled-without-comin = hostCase "pyrite" "pyrite" { edit = f: f // { comin = null; }; };
        comin-not-enrolled = hostCase "pyrite" "pyrite" { isEnrolled = false; };
        magnetite-unwrapped-nix = hostCase "magnetite" "magnetite" {
          comin = setComin { nix = "nix-2.35.0"; };
        };
        magnetite-without-memory-max = hostCase "magnetite" "magnetite" {
          comin = setComin { memoryMax = null; };
        };
        magnetite-without-eval-lock = hostCase "magnetite" "magnetite" {
          comin = setComin { evalLock = false; };
        };
        configuration-revision = hostCase "pyrite" "pyrite" {
          edit = f: f // { configurationRevision = "0123456789abcdef0123456789abcdef01234567"; };
        };
        max-jobs-not-zero = hostCase "pyrite" "pyrite" {
          comin = setComin {
            nixConfig = d.parseNixConfig ''
              max-jobs = 4
              builders =
              always-allow-substitutes = true
            '';
          };
        };
        builders-not-empty = hostCase "rosegold" "rosegold" {
          comin = setComin {
            nixConfig = d.parseNixConfig ''
              max-jobs = 0
              builders = ssh://magnetite
            '';
          };
        };
        always-allow-substitutes-missing = hostCase "pyrite" "pyrite" {
          comin = setComin {
            nixConfig = d.parseNixConfig ''
              max-jobs = 0
              builders =
            '';
          };
        };
        comin-nix-classic = hostCase "rosegold" "rosegold" {
          comin = setComin { nix = "/nix/store/22222222222222222222222222222222-nix-classic/bin"; };
        };
        exporter-every-interface = hostCase "pyrite" "pyrite" {
          comin = setComin {
            exporter = d.exporter // {
              address = "0.0.0.0";
            };
          };
        };
        second-allowed-signer = hostCase "pyrite" "pyrite" {
          comin = c: c // { allowedSigners = c.allowedSigners ++ [ (d.allowedSignersLine other) ]; };
        };
        missing-allowed-signer = hostCase "rosegold" "rosegold" {
          comin = c: c // { allowedSigners = [ (lib.head c.allowedSigners) ]; };
        };
        empty-allowed-signers = hostCase "pyrite" "pyrite" {
          comin = setComin { allowedSigners = [ ]; };
        };
        other-principal = hostCase "pyrite" "pyrite" {
          comin =
            c:
            c
            // {
              allowedSigners = map (lib.replaceStrings [ "release@" ] [ "deploy@" ]) c.allowedSigners;
            };
        };
        software-signer = signedBy (signers ++ [ software ]);
        # A list whose change would leave comin's NixOS unit as it was, and
        # one whose change would unload comin's launchd job.
        signers-fixed-path-nixos = hostCase "pyrite" "pyrite" {
          comin = setComin { allowedSignersPath = "/etc/${d.allowedSignersEtc}"; };
        };
        signers-store-path-darwin = hostCase "rosegold" "rosegold" {
          comin = setComin { allowedSignersPath = signersFile; };
        };
        signers-restart-missing = hostCase "pyrite" "pyrite" {
          comin = setComin { signersRestart = null; };
        };
        signers-restart-other-file = hostCase "rosegold" "rosegold" {
          comin = setComin {
            signersRestart = [
              signersRestart
              gate
            ];
          };
        };
        gpg-key = hostCase "rosegold" "rosegold" {
          comin = setComin { gpgKeys = [ "/etc/comin/deploy.asc" ]; };
        };
        second-remote = hostCase "pyrite" "pyrite" {
          comin = c: c // { remotes = c.remotes ++ c.remotes; };
        };
        remote-credential = hostCase "pyrite" "pyrite" {
          comin = c: c // { remotes = map (r: r // { credential = true; }) c.remotes; };
        };
        wrong-branch = hostCase "rosegold" "rosegold" {
          comin = c: c // { remotes = map (r: r // { branch = "deploy"; }) c.remotes; };
        };
        operation-switch = hostCase "pyrite" "pyrite" {
          comin = c: c // { remotes = map (r: r // { operation = "switch"; }) c.remotes; };
        };
        testing-branch = hostCase "pyrite" "pyrite" {
          comin = c: c // { remotes = map (r: r // { testing = "testing-pyrite"; }) c.remotes; };
        };
        grpc-socket-users = hostCase "rosegold" "rosegold" {
          comin = setComin {
            grpcSocket = {
              mode = "0770";
              group = "users";
            };
          };
        };
        confirmer-not-manual = hostCase "pyrite" "pyrite" {
          comin = setComin { confirmer = "without"; };
        };
        post-build-not-gate = hostCase "pyrite" "pyrite" { comin = setComin { postBuild = null; }; };
        post-deployment-not-health = hostCase "rosegold" "rosegold" {
          comin = setComin { postDeployment = gate; };
        };
        gate-not-scheduled = hostCase "rosegold" "rosegold" {
          comin = setComin { gateScheduled = false; };
        };
        no-signer = signedBy [ ];
        gate-without-machine-key-wait = hostCase "pyrite" "pyrite" { gateWaits = [ "needs-push" ]; };
        observed-gate-without-machine-key-wait = hostCase "pyrite" null {
          isObserveOnly = true;
          gateWaits = [ "needs-push" ];
        };
        push-path-missing = hostCase "pyrite" "pyrite" {
          edit =
            f:
            f
            // {
              pushOnly = f.pushOnly // {
                listed = [ "sops/machines/pyrite" ];
              };
            };
        };
        push-path-undeclared = hostCase "cinnabar" "cinnabar" {
          isEnrolled = false;
          edit =
            f:
            f
            // {
              comin = null;
              pushOnly = f.pushOnly // {
                listed = f.pushOnly.listed ++ [ "fixture/cinnabar/retired/key" ];
              };
            };
        };

        push-partitioning-file-accepted = phaseCase null "partitioning";
        # The same file counted, as a derivation that counted
        # partitioning-phase files would count the one above.
        push-activation-file-counted = phaseCase (self.lib.vars.relPath {
          generator = "disk";
          file = "passphrase";
          machine = "pyrite";
        }) "activation";

        # What the fleet itself declares.
        declared-signers = {
          names = null;
          problems = 0;
          judge = _: d.problems;
          expected = [ ];
        };

        built-pyrite = builtCase "pyrite" built.pyrite [ ];
        built-argentum = builtCase "argentum" built.argentum [ ];
        built-remote-agent-socket = builtCase "pyrite" agentSocketFacts [
          "pyrite's comin remote carries a credential"
        ];
      };
      # A built host judged as the machine checks judge an enrolled host,
      # with the fixture signers in place of flake.lib.fleetConvergence.signers.
      builtCase =
        name: facts: expected:
        let
          packages = withSystem self.lib.machineSystems.${name} ({ config, ... }: config.packages);
        in
        {
          names = null;
          problems = lib.length expected;
          judge =
            _:
            d.hostProblems {
              inherit name;
              inherit facts signers;
              isEnrolled = true;
              wave = d.waveOf d.waves name;
              gate = lib.getExe packages.fleet-converge-gate;
              health = lib.getExe packages.fleet-converge-health;
              signersRestart = lib.getExe packages.fleet-converge-health.signers;
              isObserveOnly = lib.elem name d.observeOnly;
              gateWaits = packages.fleet-converge-gate.waitingValues;
            };
          inherit expected;
        };
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        fleet-convergence-obligations.class = "small";
      };
      checks.fleet-convergence-obligations = self.lib.mkJudgeCheck pkgs {
        name = "fleet-convergence-obligations";
        judge = _: [ ];
        cases = lib.mapAttrs (_: case: removeAttrs case [ "names" ]) cases;
        assertions =
          lib.mapAttrsToList (case: c: {
            assertion = c.names == null || lib.all (lib.hasInfix c.names) (c.judge null);
            message = "${case}: a problem does not name ${toString c.names}: ${builtins.toJSON (c.judge null)}";
          }) cases
          ++ lib.mapAttrsToList (case: c: {
            assertion = c.judge null == c.expected;
            message = "${case}: the judge gave ${builtins.toJSON (c.judge null)}, not ${builtins.toJSON c.expected}";
          }) (lib.filterAttrs (_: c: c ? expected) cases)
          ++ [
            {
              assertion =
                (builtins.fromJSON builtConfigs.pyrite.environment.etc.${d.gateConfigEtc}.text).keyFile
                == "/fixture/key.txt";
              message = "the gate's key file is not the one the host's configuration gives sops-nix";
            }
          ]
          ++ map (
            name:
            let
              inherit (d.gateConfigOf name "") keyJson;
            in
            {
              assertion = builtins.pathExists (self + "/${keyJson}");
              message = "the gate reads ${name}'s machine keys in ${keyJson}, which the repository lacks";
            }
          ) d.hosts;
      };
    };
}
