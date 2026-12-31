# checks.x86_64-linux.fleet-convergence-obligations: the judges of
# flake.lib.fleetConvergence (modules/lib/fleet-convergence.nix) over
# fixtures. The accepted fixtures yield no problem; each mutant yields
# exactly one, naming its host.
#
# Per-host facts are read from each configuration by the machine checks
# (modules/checks/machines.nix); no fleet host is evaluated here.
{
  config,
  self,
  lib,
  inputs,
  withSystem,
  ...
}:
let
  moved = self.lib.movedSource { };
  movedFacts =
    moved.convergence.factsOf "pyrite"
      (self.lib.convergingHost {
        inherit signers;
        module =
          (import ../system/fleet-convergence.nix {
            inherit (moved) config;
            inherit inputs lib self;
          }).flake.modules.nixos.fleet-convergence;
      }).config
    // {
      activationFiles = [ ];
    };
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
  # The activation files need the host's clan vars, which the minimal
  # configuration has none of; other cases judge them.
  builtFacts =
    name: hostConfig: self.lib.fleetConvergence.factsOf name hostConfig // { activationFiles = [ ]; };
  # Minimal converging hosts built from flake.modules.<class>.fleet-convergence,
  # enrolled with the fixture signers; their facts are read as the machine
  # checks read a host's.
  builtConfigs = {
    pyrite = (self.lib.convergingHost { inherit signers; }).config;
    argentum = builtMac.config;
  };
  builtMac = inputs.nix-darwin.lib.darwinSystem {
    modules = [
      self.modules.darwin.fleet-convergence
      self.modules.darwin.base-launchd-wait4path
      enrolledFixture
      {
        nixpkgs.pkgs = withSystem "aarch64-darwin" ({ fleetPkgs, ... }: fleetPkgs);
        system.stateVersion = 6;
        networking.hostName = "argentum";
        vanixiets.fleetConvergence.notifyTokenFile = "/fixture/token";
      }
    ];
  };
  builtStibnite = builtMac.extendModules {
    modules = [ { networking.hostName = lib.mkForce "stibnite"; } ];
  };
  unwatchedStibnite = builtStibnite.extendModules {
    modules = [ { vanixiets.fleetDeployWatch.enable = lib.mkForce false; } ];
  };
  # The assertions a configuration fails, which stop its evaluation.
  failedAssertions =
    hostConfig: map (a: a.message) (lib.filter (a: !a.assertion) hostConfig.assertions);
  # A job started at load whose executable is a store path.
  unguardedSigners = builtMac.extendModules {
    modules = [
      {
        launchd.daemons.fleet-converge-signers.serviceConfig.ProgramArguments = lib.mkForce (
          lib.splitString " " builtMac.config.launchd.daemons.fleet-converge-signers.command
        );
      }
    ];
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
    {
      pkgs,
      self',
      system,
      ...
    }:
    let
      d = self.lib.fleetConvergence;
      # The text of the program an app module's app runs, rendered with the
      # changed source.
      programOf =
        module: app:
        (
          (import module {
            inherit (moved) config;
            inherit lib;
          }).perSystem
            {
              inherit system;
              config = self';
              pkgs = pkgs // {
                writeShellApplication = args: {
                  type = "derivation";
                  outPath = args.text;
                  meta.mainProgram = args.name;
                };
              };
            }
        ).apps.${app}.program;
      movedReaders = {
        "the health check" = builtins.toJSON (moved.convergence.healthConfigOf "pyrite" "nixos").probes;
        "the deployer" = builtins.toJSON moved.deployer.requestConfig.source;
        "the release command" = programOf ../apps/release-deploy.nix "release-deploy";
        "the advance-deploy effect" =
          programOf ../effects/vanixiets/advance-deploy.nix "advance-deploy-effect";
      };
      other = "sk-ssh-ed25519@openssh.com AAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tFixtureOther other steering";
      software = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFixtureSoftwareKeyFixtureSoftwareKeyF software";
      signersRestart = "/nix/store/33333333333333333333333333333333-fleet-converge-signers/bin/fleet-converge-signers";
      unitIdentity = "fixture-identity";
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
        enrolled = [ ];
        observeOnly = hosts;
        inherit signers;
        steeringKeys = signers;
        inherit (d) source;
      };
      # The setting with a credential, at an address.
      credentialTo = address: {
        source = d.source // {
          inherit address;
          credential = "/run/token";
        };
      };
      planCase = names: overrides: {
        inherit names;
        problems = if names == null then 0 else 1;
        judge = _: d.planProblems (planArgs // overrides);
      };

      cominOf =
        class:
        {
          remotes = [
            {
              url = d.source.address;
              credentials = [ ];
              branch = d.releaseBranch;
              inherit (d) operation;
              testing = "";
            }
          ];
          directory = ".";
          confirmer = "manual";
          inherit (d) exporter grpcSocket;
          gpgKeys = [ ];
          allowedSignersPath = signersFile;
          allowedSignersFile = signersFile;
          allowedSigners = map d.allowedSignersLine signers;
          signersRestart = [
            signersRestart
            unitIdentity
          ];
          unitIdentity = {
            computed = unitIdentity;
            named = unitIdentity;
          };
          postBuild = gate;
          postDeployment = health;
          gateScheduled = true;
          gateFindsWatcher = true;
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
              nix = "awake";
              memoryMax = null;
              evalLock = false;
              inherit watcher;
              watcherEtc = self.lib.fleetDeployer.watcherEtc watcher;
            }
        );
      watcher = {
        domain = "system";
        job = {
          Label = "org.vanixiets.fleet-deploy-watch";
          ProgramArguments = [
            "/nix/store/55555555555555555555555555555555-fleet-deploy-watch/bin/fleet-deploy-watch"
            "--run"
          ];
          KeepAlive = false;
        };
      };
      hostsFacts = {
        magnetite = {
          class = "nixos";
        };
        pyrite = {
          class = "nixos";
        };
        cinnabar = {
          class = "nixos";
        };
        rosegold = {
          class = "darwin";
        };
      };
      factsOf = name: {
        inherit (hostsFacts.${name}) class;
        configurationRevision = null;
        comin = cominOf hostsFacts.${name}.class;
        activationFiles = [ ];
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
              facts =
                let
                  facts = edit (factsOf name);
                in
                if comin == null then facts else facts // { comin = comin facts.comin; };
            };
        };
      setComin = attrs: c: c // attrs;
      # Pyrite, not enrolled, with one generator whose secret file is needed for
      # `phase`, read by `filesFrom`.
      phaseCase =
        names: phase: filesFrom:
        hostCase "pyrite" names {
          isEnrolled = false;
          edit =
            f:
            f
            // {
              comin = null;
              activationFiles = filesFrom "pyrite" {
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
      activationCase = phaseCase (self.lib.vars.relPath {
        generator = "disk";
        file = "passphrase";
        machine = "pyrite";
      }) "activation";

      cases = {
        plan-accepted = planCase null { };
        plan-credential-https = planCase null (credentialTo "https://forge.example/o/r.git");
        plan-credential-ssh = planCase null (credentialTo "git@forge.example:o/r.git");
        plan-credential-ssh-url = planCase null (credentialTo "ssh://git@forge.example/o/r.git");
        plan-credential-in-clear = planCase "http://forge.example/o/r.git" (
          credentialTo "http://forge.example/o/r.git"
        );
        plan-enrolled-not-converging = planCase "stibnite" { enrolled = [ "stibnite" ]; };
        plan-signer-apart-from-steering-keys = planCase "meta.steeringKeys" {
          signers = signers ++ [ other ];
        };
        plan-steering-key-left-out = planCase "meta.steeringKeys" {
          signers = [ steeringKey ];
        };
        plan-enrolled-accepted = planCase null {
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
        comin-lets-the-mac-sleep = hostCase "rosegold" "not flake.lib.nixAwake" {
          comin = setComin { nix = "/nix/store/22222222222222222222222222222222-nix-2.35/bin"; };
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
        # A list whose change would leave comin's unit or job as it was.
        signers-fixed-path-nixos = hostCase "pyrite" "pyrite" {
          comin = setComin { allowedSignersPath = "/etc/${d.allowedSignersEtc}"; };
        };
        signers-fixed-path-darwin = hostCase "rosegold" "rosegold" {
          comin = setComin { allowedSignersPath = "/etc/${d.allowedSignersEtc}"; };
        };
        signers-restart-missing = hostCase "pyrite" "pyrite" {
          comin = setComin { signersRestart = null; };
        };
        comin-job-without-identity = hostCase "rosegold" "rosegold" {
          comin = setComin {
            unitIdentity = {
              computed = unitIdentity;
              named = null;
            };
          };
        };
        # The unit restarts comin for another identity than its unit's, and
        # comin's unit does not carry the one it has.
        comin-restart-other-unit = hostCase "pyrite" "pyrite" {
          comin = setComin {
            signersRestart = [
              signersRestart
              signersFile
            ];
          };
        };
        comin-unit-without-identity = hostCase "pyrite" "pyrite" {
          comin = setComin {
            unitIdentity = {
              computed = unitIdentity;
              named = null;
            };
          };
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
          comin = c: c // { remotes = map (r: r // { credentials = [ "/run/other-token" ]; }) c.remotes; };
        };
        remote-address = hostCase "pyrite" "pyrite" {
          comin = c: c // { remotes = map (r: r // { url = "https://forge.example/other.git"; }) c.remotes; };
        };
        repository-directory = hostCase "pyrite" "pyrite" {
          comin = setComin { directory = "elsewhere"; };
        };
        wrong-branch = hostCase "rosegold" "rosegold" {
          comin = c: c // { remotes = map (r: r // { branch = "deploy-wave-3"; }) c.remotes; };
        };
        operation-switch-darwin = hostCase "rosegold" "rosegold" {
          comin = c: c // { remotes = map (r: r // { operation = "switch"; }) c.remotes; };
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
        # What the gate needs to start the rollback watcher.
        watcher-not-in-path-nixos = hostCase "pyrite" "fleet-deploy-watch in its PATH" {
          comin = setComin { gateFindsWatcher = false; };
        };
        watcher-not-in-path-darwin = hostCase "rosegold" "fleet-deploy-watch in its PATH" {
          comin = setComin { gateFindsWatcher = false; };
        };
        watcher-not-declared = hostCase "rosegold" "launchd job is not declared" {
          comin = setComin {
            watcher = null;
            watcherEtc = { };
          };
        };
        watcher-in-user-domain = hostCase "rosegold" "system domain" {
          comin =
            c:
            let
              watcher = c.watcher // {
                domain = "user/501";
              };
            in
            c
            // {
              inherit watcher;
              watcherEtc = self.lib.fleetDeployer.watcherEtc watcher;
            };
        };
        watcher-file-missing = hostCase "rosegold" "/etc/fleet-deploy-watch/domain" {
          comin = c: c // { watcherEtc = removeAttrs c.watcherEtc [ "fleet-deploy-watch/domain" ]; };
        };
        watcher-file-of-another-job = hostCase "rosegold" "/etc/fleet-deploy-watch/label" {
          comin =
            c:
            c
            // {
              watcherEtc = c.watcherEtc // {
                "fleet-deploy-watch/label" = "org.example.other";
              };
            };
        };
        observed-without-watcher = hostCase "rosegold" null {
          isObserveOnly = true;
          comin = setComin {
            gateFindsWatcher = false;
            watcher = null;
            watcherEtc = { };
          };
        };
        no-signer = signedBy [ ];
        gate-without-machine-key-wait = hostCase "pyrite" "pyrite" { gateWaits = [ "needs-push" ]; };
        observed-gate-without-machine-key-wait = hostCase "pyrite" null {
          isObserveOnly = true;
          gateWaits = [ "needs-push" ];
        };
        activation-file = activationCase d.activationFilesFrom;
        partitioning-file-accepted = phaseCase null "partitioning" d.activationFilesFrom;

        # The units a build needs, over a build host whose nixbot asks for what
        # magnetite's does, and for ASKED besides.
        build-needs-accepted = needsCase null { };
        # A unit that is not nixbot's asks for what it wants.
        build-needs-of-another-unit = needsCase null {
          asked.services."acme-nixbot.example".unitConfig.Requires = "redis.service";
        };
        build-needs-required = needsCase "nixbot-extra.service depends on redis.service" {
          asked.services.nixbot-extra.unitConfig.Requires = "postgresql.service redis.service";
        };
        build-needs-wanted = needsCase "nixbot.socket depends on redis.service" {
          asked.sockets.nixbot.unitConfig.Wants = [ "redis.service" ];
        };
        build-needs-bound = needsCase "nixbot-sweep.timer depends on redis.service" {
          asked.timers.nixbot-sweep.unitConfig.BindsTo = "redis.service";
        };
        build-needs-reason-missing = needsCase "nixbot.service depends on postgresql.target" {
          leftOut = removeAttrs d.buildNeedsLeftOut [ "postgresql.target" ];
        };

        # What the fleet itself declares.
        declared-signers = {
          names = null;
          problems = 0;
          judge = _: d.problems;
          expected = [ ];
        };

        built-pyrite = builtCase "pyrite" built.pyrite [ ];
        built-argentum = builtCase "argentum" built.argentum [ ];
        # A Mac outside the fleet deployer's targets, as the module builds it.
        built-stibnite = builtCase "stibnite" (builtFacts "stibnite" builtStibnite.config) [ ];
        built-stibnite-without-watcher =
          builtCase "stibnite" (builtFacts "stibnite" unwatchedStibnite.config)
            [ "stibnite: the darwin rollback watcher's launchd job is not declared" ];
        built-remote-agent-socket = builtCase "pyrite" agentSocketFacts [
          "pyrite's comin remote carries the credential /run/fixture-agent.sock, which is not the source's"
        ];
        # The source setting changed in one place: the host module, built with
        # it, satisfies its judge, and a host of today's source does not.
        moved-pyrite = movedCase movedFacts [ ];
        moved-source-old-host = movedCase built.pyrite [
          "pyrite's comin remote is ${d.source.address}, not ${moved.source.address}"
          "pyrite's comin remote lacks the source's credential ${moved.source.credential}"
          "pyrite's comin evaluates the repository's directory ., not ${moved.source.directory}"
        ];
      }
      # One unit gone from the build host.
      // lib.listToAttrs (
        map (
          unit:
          lib.nameValuePair "build-needs-without-${unit}" (
            needsCase "no ${unit}," { units = lib.remove unit d.buildNeeds; }
          )
        ) d.buildNeeds
      );
      needsCase =
        names:
        {
          asked ? { },
          leftOut ? d.buildNeedsLeftOut,
          units ? d.buildNeeds,
        }:
        {
          inherit names;
          problems = if names == null then 0 else 1;
          judge =
            _:
            d.buildNeedsProblems {
              inherit (d) buildNeeds;
              inherit leftOut units;
              asks = d.nixbotAsks {
                systemd = lib.recursiveUpdate {
                  services.nixbot.unitConfig = {
                    Requires = "nixbot.socket postgresql.target";
                    Wants = "network-online.target unclean-boot.service";
                  };
                  sockets = { };
                  timers = { };
                } asked;
              };
            };
        };
      movedCase = facts: expected: builtCaseBy moved.convergence "pyrite" facts expected;
      # A built host judged as the machine checks judge an enrolled host,
      # with the fixture signers in place of flake.lib.fleetConvergence.signers.
      builtCase = builtCaseBy d;
      builtCaseBy =
        convergence: name: facts: expected:
        let
          packages = withSystem self.lib.machineSystems.${name} ({ config, ... }: config.packages);
        in
        {
          names = null;
          problems = lib.length expected;
          judge =
            _:
            convergence.hostProblems {
              inherit name;
              inherit facts signers;
              isEnrolled = true;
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
              assertion = (activationCase (_: _: [ ])).judge null == [ ];
              message = "activation-file: a judge that reads no file finds the problem too";
            }
            {
              assertion =
                (builtins.fromJSON builtConfigs.pyrite.environment.etc.${d.gateConfigEtc}.text).keyFile
                == "/fixture/key.txt";
              message = "the gate's key file is not the one the host's configuration gives sops-nix";
            }
            {
              assertion = failedAssertions builtMac.config == [ ];
              message = "an enrolled Mac does not evaluate: ${builtins.toJSON (failedAssertions builtMac.config)}";
            }
            {
              assertion =
                failedAssertions unguardedSigners.config == [
                  "launchd jobs start a store-path executable without /bin/wait4path /nix/store: launchd.daemons.fleet-converge-signers"
                ];
              message = "a Mac's signers job started without /bin/wait4path gives ${builtins.toJSON (failedAssertions unguardedSigners.config)}";
            }
          ]
          # The source tree is told apart in a string's context when the flake
          # lies in a directory of it too, and from self.outPath alone: a flake
          # that another one composes has no self.sourceInfo.
          ++ [
            {
              assertion =
                (import ../lib/source-context-obligations.nix {
                  inherit lib;
                  self.outPath = "${self.lib.sourceTree}/fleet/flake";
                }).flake.lib.sourceContextObligations.failures
                  ""
                  { sops.defaultSopsFile = "${self.lib.sourceTree}/fleet/flake/secrets.yaml"; } != [ ];
              message = "a flake in a directory: a file named through the source tree is not found";
            }
          ]
          # Every other reader of the source setting, rendered with the changed one.
          ++ lib.mapAttrsToList (reader: said: {
            assertion = lib.hasInfix moved.source.address said && !lib.hasInfix d.source.address said;
            message = "${reader} does not take the repository's address from the source setting: ${said}";
          }) movedReaders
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
