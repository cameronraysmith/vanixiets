# darwinVmTests.aarch64-darwin.fleet-convergence: a Mac that takes signed
# releases by itself, with comin, fleet-converge-gate, fleet-converge-health
# and the rollback watcher as the fleet's modules configure them.
# darwinVmTests.aarch64-darwin.fleet-convergence-stibnite: the same for the
# host name stibnite, which the fleet deployer does not deploy, with an agent
# that needs the desktop session of a person who is logged in. The settings
# that decide whether a release is taken must be stibnite's own, but for the
# ones listed in `differs`, or the test does not evaluate.
#
# Both hosts are enrolled by their names, as in the fleet.
#
# The clone follows the branch `deploy` of a repository on its own disk. A
# release is a copy of one of the systems below with an output path of its own,
# which the script builds before it signs the release, since comin itself may
# build nothing. In the first test, until the restart nobody is logged in; after it the primary
# user `admin` is, and `other`, whose home has an agent too, never is.
#
# Only the source, the signer, the poller's period, the settle and the probes
# are the test's.
{
  self,
  lib,
  inputs,
  ...
}:
{
  perSystem =
    {
      pkgs,
      system,
      fleetPkgs,
      ...
    }:
    let
      inherit (self.lib) fleetConvergence;
      keys = import (pkgs.path + "/nixos/tests/ssh-keys.nix") pkgs;
      forge = "/var/forge";
      macWith =
        {
          host ? "argentum",
          # The homes, each with the launchd domain of its agent.
          homes ? {
            admin = "user";
            other = "user";
          },
          settle ? 8,
          modules ? [ ],
        }:
        inputs.nix-darwin.lib.darwinSystem {
          modules = [
            self.modules.darwin.fleet-convergence
            self.modules.darwin.fleet-deploy-target
            self.modules.darwin.deploy-record
            self.modules.darwin.base-launchd-wait4path
            inputs.home-manager.darwinModules.home-manager
            (
              { pkgs, ... }:
              {
                options.sops.age.keyFile = lib.mkOption { default = "/var/lib/sops-nix/key.txt"; };
                config = {
                  nixpkgs.pkgs = fleetPkgs;
                  nix.package = self.lib.fleetNix pkgs;
                  nix.settings.experimental-features = self.lib.fleetNixExperimentalFeatures;
                  system.stateVersion = 6;
                  system.primaryUser = "admin";
                  networking.hostName = host;
                  vanixiets.fleetConvergence = {
                    signers = [ keys.snakeOilEd25519PublicKey ];
                    notifyTokenFile = "/dev/null";
                    ntfySend = pkgs.writeShellScriptBin "ntfy-send" ''echo "$*" >>/var/log/posts'';
                  };
                  services.comin.remotes = lib.mkForce [
                    {
                      name = "origin";
                      url = forge;
                      branches.main = {
                        name = fleetConvergence.releaseBranch;
                        inherit (fleetConvergence) operation;
                      };
                      branches.testing.name = "";
                      poller.period = 2;
                    }
                  ];
                  environment.etc.${fleetConvergence.healthConfigEtc}.text = lib.mkForce (
                    builtins.toJSON (
                      fleetConvergence.healthConfigOf host "darwin"
                      // {
                        inherit settle;
                        probes = {
                          forge = {
                            address = forge;
                            environment = { };
                          };
                          cache = "file:///etc/hosts";
                        };
                      }
                    )
                  );
                  # Stands in for the collector the health check requires.
                  launchd.daemons.otelcol = {
                    command = "/bin/sleep 1000000";
                    serviceConfig.RunAtLoad = true;
                    serviceConfig.KeepAlive = true;
                  };
                  launchd.user.agents.fixture = {
                    command = "/bin/sleep 1000000";
                    serviceConfig.RunAtLoad = true;
                  };
                  users.users = lib.mapAttrs (user: _: { home = "/Users/${user}"; }) homes;
                  home-manager.useGlobalPkgs = true;
                  home-manager.users = lib.mapAttrs (_: domain: {
                    home.stateVersion = "25.11";
                    launchd.agents.fixture = {
                      enable = true;
                      inherit domain;
                      config = {
                        ProgramArguments = [
                          "/bin/sleep"
                          "1000000"
                        ];
                        RunAtLoad = true;
                      };
                    };
                  }) homes;
                };
              }
            )
          ]
          ++ modules;
        };
      agents = self.modules.darwin.base-user-agents;
      # A changed job of comin's.
      changesComin.services.comin.debug = true;
      first = macWith { modules = [ agents ]; };
      # A job that fails, which the health check rejects.
      fails.launchd.daemons.broken = {
        command = "/usr/bin/false";
        serviceConfig.RunAtLoad = true;
      };
      releases = {
        job = macWith {
          modules = [
            agents
            changesComin
          ];
        };
        broken = macWith {
          modules = [
            agents
            changesComin
            fails
          ];
        };
        # A release whose health check outlasts the restart.
        unsettled = macWith {
          settle = 1800;
          modules = [
            agents
            {
              launchd.daemons.unsettled = {
                command = "/bin/sleep 1000000";
                serviceConfig.RunAtLoad = true;
              };
            }
          ];
        };
        agent = macWith {
          modules = [
            agents
            changesComin
            { launchd.user.agents.fixture.serviceConfig.StartInterval = 3600; }
          ];
        };
        # A new file in /etc/pam.d, where macOS lets no daemon write.
        pam = macWith {
          modules = [
            agents
            changesComin
            { environment.etc."pam.d/fixture".text = "auth required pam_deny.so\n"; }
          ];
        };
      };
      stibniteWith =
        modules:
        macWith {
          host = "stibnite";
          homes.admin = "gui";
          modules = [ agents ] ++ modules;
        };
      stibnite = stibniteWith [ ];
      # What decides whether a release is taken, and what the gate and comin
      # run with.
      deciding =
        config:
        let
          etc = file: config.environment.etc.${file}.text or null;
          job = name: config.launchd.daemons.${name}.serviceConfig;
        in
        {
          gate = builtins.fromJSON (etc fleetConvergence.gateConfigEtc);
          health = builtins.fromJSON (etc fleetConvergence.healthConfigEtc);
          watcher = lib.genAttrs [ "domain" "label" "job.plist" ] (file: etc "fleet-deploy-watch/${file}");
          gateJob = job "fleet-converge-gate";
          signersJob = job "fleet-converge-signers";
          cominJob = job "comin";
          comin = {
            inherit (config.services.comin)
              hostname
              repositorySubdir
              postBuildCommand
              postDeploymentCommand
              deployConfirmer
              grpc
              exporter
              ;
          };
        };
      leaves =
        value:
        lib.listToAttrs (
          lib.collect (leaf: leaf ? name) (
            lib.mapAttrsRecursive (path: value: {
              name = lib.concatStringsSep "." path;
              value = builtins.unsafeDiscardStringContext (builtins.toJSON value);
            }) value
          )
        );
      # The settings in which the test is not stibnite: its source and signer,
      # which are in comin's configuration file and so in the identity of
      # comin's job, its probes and settle, its own person, and the file in
      # which node_exporter finds why a release waits: no exporter runs here.
      differs = [
        "cominJob.EnvironmentVariables.FLEET_CONVERGE_COMIN_UNIT"
        "cominJob.ProgramArguments"
        "gate.sessionUsers"
        "gate.waitingMetric"
        "health.probes.cache"
        "health.probes.forge.address"
        "health.settle"
        "signersJob.ProgramArguments"
      ];
      differences =
        let
          real = leaves (deciding self.darwinConfigurations.stibnite.config);
          guest = leaves (deciding stibnite.config);
        in
        lib.filter (path: real.${path} or null != guest.${path} or null) (lib.attrNames (real // guest));
      asStibnite =
        lib.throwIf (differences != differs)
          "the test differs from stibnite in ${builtins.toJSON differences}, not in ${builtins.toJSON differs}";
      toplevels = lib.mapAttrs (_: mac: mac.config.system.build.toplevel);
      # The flake every commit of the source holds: the system system.json
      # names, copied to an output path that also depends on its mark.
      flakeOf =
        host:
        pkgs.writeText "flake.nix" ''
          {
            outputs = _:
              let
                s = builtins.fromJSON (builtins.readFile ./system.json);
                of = builtins.appendContext s.system { ''${s.system}.path = true; };
              in {
                darwinConfigurations.${host}.config = {
                  services.comin.machineId = null;
                  system.build.toplevel = derivation {
                    name = "darwin-system-''${s.mark}";
                    system = "${system}";
                    builder = "/bin/sh";
                    args = [ "-ec" "/bin/cp -R ''${of} $out; /bin/chmod -R u+w $out; for f in activate systemConfig; do /usr/bin/sed -i \"\" \"s|''${of}|$out|g\" $out/$f; done" ];
                  };
                };
              };
          }
        '';
      toolsOf = host: {
        source = pkgs.linkFarm "fleet-convergence-source" {
          "flake.nix" = flakeOf host;
          key = keys.snakeOilEd25519PrivateKey;
        };
        tools = pkgs.symlinkJoin {
          name = "fleet-convergence-tools";
          paths = [
            pkgs.age
            pkgs.git
            pkgs.openssh
          ];
        };
      };
      scriptOf =
        host: script:
        ''
          FORGE = "${forge}"
          HOST = "${host}"
        ''
        + builtins.readFile ./fleet-convergence-steps.py
        + "\n\n"
        + builtins.readFile script;
    in
    {
      darwinVmTests = lib.optionalAttrs (system == "aarch64-darwin") {
        fleet-convergence = {
          configuration = first;
          exercised = toplevels releases // toolsOf "argentum";
          mutants = {
            # nix-darwin's own steps: comin's job is loaded anew during the
            # activation comin runs, and an agent of a user without a session
            # is loaded.
            cominReloaded.exercised = toplevels {
              job = macWith {
                modules = [
                  agents
                  changesComin
                  {
                    system.activationScripts.launchd.text = lib.mkOrder 405 ''
                      # Called once, or shellcheck refuses the script.
                      launchctl version >/dev/null
                      launchctl() { command launchctl "$@"; }
                    '';
                  }
                ];
              };
            };
            agentsLoaded.configuration = macWith { };
          };
          script = scriptOf "argentum" ./fleet-convergence.py;
        };
        fleet-convergence-stibnite = {
          configuration = asStibnite stibnite;
          exercised =
            toplevels {
              job = stibniteWith [ changesComin ];
              broken = stibniteWith [
                changesComin
                fails
              ];
            }
            // toolsOf "stibnite";
          # A Mac whose gate finds no watcher to start.
          mutants.noWatcher.configuration = stibniteWith [
            {
              environment.etc =
                lib.genAttrs
                  [
                    "fleet-deploy-watch/domain"
                    "fleet-deploy-watch/label"
                    "fleet-deploy-watch/job.plist"
                  ]
                  (_: {
                    enable = lib.mkForce false;
                  });
            }
          ];
          script = scriptOf "stibnite" ./fleet-convergence-stibnite.py;
        };
      };
      testSizes = lib.optionalAttrs (system == "aarch64-darwin") {
        darwinVmTests.fleet-convergence = {
          class = "large";
          reason = "a macOS clone that takes five releases, each with its settle, and restarts once";
        };
        checks.darwin-vm-test-evaluates-fleet-convergence.class = "small";
        darwinVmTests.fleet-convergence-stibnite = {
          class = "large";
          reason = "a macOS clone that restarts once and takes two releases, each with its settle";
        };
        checks.darwin-vm-test-evaluates-fleet-convergence-stibnite.class = "small";
      };
    };
}
