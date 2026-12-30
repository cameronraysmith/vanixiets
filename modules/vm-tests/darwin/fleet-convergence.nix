# darwinVmTests.aarch64-darwin.fleet-convergence: a Mac that takes signed
# releases by itself, with comin, fleet-converge-gate, fleet-converge-health
# and the rollback watcher as the fleet's modules configure them.
#
# The clone follows the branch `deploy` of a repository on its own disk. A
# release is a copy of one of the systems below with an output path of its own,
# which the script builds before it signs the release, since comin itself may
# build nothing. Until the restart nobody is logged in; after it the primary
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
              { config, pkgs, ... }:
              {
                options.sops.age.keyFile = lib.mkOption { default = "/var/lib/sops-nix/key.txt"; };
                config = {
                  nixpkgs.pkgs = fleetPkgs;
                  nix.package = self.lib.fleetNix pkgs;
                  nix.settings.experimental-features = self.lib.fleetNixExperimentalFeatures;
                  system.stateVersion = 6;
                  system.primaryUser = "admin";
                  # A target of the fleet, whose watcher and key file the
                  # modules know.
                  networking.hostName = "argentum";
                  vanixiets.fleetConvergence = {
                    enrolled = true;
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
                  # The host's own configuration, except that it may take a
                  # release.
                  environment.etc.${fleetConvergence.gateConfigEtc}.source = lib.mkForce (
                    pkgs.writeText "gate.json" (
                      builtins.toJSON (
                        builtins.fromJSON config.environment.etc.${fleetConvergence.gateConfigEtc}.text
                        // {
                          observeOnly = false;
                        }
                      )
                    )
                  );
                  environment.etc.${fleetConvergence.healthConfigEtc}.text = lib.mkForce (
                    builtins.toJSON (
                      fleetConvergence.healthConfigOf "argentum" "darwin"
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
                  users.users.admin.home = "/Users/admin";
                  users.users.other.home = "/Users/other";
                  home-manager.useGlobalPkgs = true;
                  home-manager.users = lib.genAttrs [ "admin" "other" ] (_: {
                    home.stateVersion = "25.11";
                    launchd.agents.fixture = {
                      enable = true;
                      domain = "user";
                      config = {
                        ProgramArguments = [
                          "/bin/sleep"
                          "1000000"
                        ];
                        RunAtLoad = true;
                      };
                    };
                  });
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
      releases = {
        job = macWith {
          modules = [
            agents
            changesComin
          ];
        };
        # A job that fails, which the health check rejects.
        broken = macWith {
          modules = [
            agents
            changesComin
            {
              launchd.daemons.broken = {
                command = "/usr/bin/false";
                serviceConfig.RunAtLoad = true;
              };
            }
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
      toplevels = lib.mapAttrs (_: mac: mac.config.system.build.toplevel);
      # The flake every commit of the source holds: the system system.json
      # names, copied to an output path that also depends on its mark.
      flake = pkgs.writeText "flake.nix" ''
        {
          outputs = _:
            let
              s = builtins.fromJSON (builtins.readFile ./system.json);
              of = builtins.appendContext s.system { ''${s.system}.path = true; };
            in {
              darwinConfigurations.argentum.config = {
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
    in
    {
      darwinVmTests = lib.optionalAttrs (system == "aarch64-darwin") {
        fleet-convergence = {
          configuration = first;
          exercised = toplevels releases // {
            source = pkgs.linkFarm "fleet-convergence-source" {
              "flake.nix" = flake;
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
          script = ''
            FORGE = "${forge}"
          ''
          + builtins.readFile ./fleet-convergence.py;
        };
      };
      testSizes = lib.optionalAttrs (system == "aarch64-darwin") {
        darwinVmTests.fleet-convergence = {
          class = "large";
          reason = "a macOS clone that takes five releases, each with its settle, and restarts once";
        };
        checks.darwin-vm-test-evaluates-fleet-convergence.class = "small";
      };
    };
}
