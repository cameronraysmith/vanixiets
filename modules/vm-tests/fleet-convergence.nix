# vmTests.x86_64-linux.fleet-convergence, fleet-convergence-returns and
# fleet-convergence-logins: comin,
# fleet-converge-gate, fleet-converge-health and the rollback watcher on a
# converging NixOS
# `target`, which evaluates each signed `deploy` head of the `deployer`'s
# forge from this flake's source, offline, and may only substitute from the
# deployer's signed cache; the deployer's requests hold and release it,
# logging in with the RSA key fleet-deployer-keys generates while the target
# authorizes the Ed25519 key beside it. The target also restarts, into the
# system GRUB would start by default, once before a release was confirmed,
# loses the health check between the start-up step and the convergence line,
# has a confirmation refused after the watcher's window ended, goes back one
# release by hand, confirms a release in whose switch a unit failed and
# recovered, and takes and refuses heads signed by a
# key that releases, a rollback and a push deploy add to and remove from its
# allowed-signers file, with nothing in the script restarting comin. One
# release names a machine key the target gets only later, and one carries a
# secret the target cannot decrypt although it holds the key the release names.
# Last, deployer and target move to a source that refuses an anonymous read and
# holds the flake in a directory, whose top names another machine key.
# In fleet-convergence-logins a person logs in just before a switch and out in
# the middle of one, early while their manager reloads and late, also of one whose release has a broken service, and a
# session is killed at its end.
# Only the remote, poller period, signer, windows, settle, probes and the
# recording ntfy-send are the test's; the gate's timer is off, so every
# judgement comes from comin's post-build command or a case starting it. Two
# cases hold one call of a program back by a bind mount over it.
{ self, ... }:
let
  moved = self.lib.movedSource {
    address = "http://deployer:8177/forge.git";
    credential = "/var/lib/source-token";
  };
in
{
  perSystem =
    {
      pkgs,
      lib,
      self',
      system,
      fleetPkgs,
      ...
    }:
    let
      nodePkgs = fleetPkgs;
      inherit (self.lib) fleetConvergence;
      keys = import (pkgs.path + "/nixos/tests/ssh-keys.nix") pkgs;
      stub =
        name: text:
        lib.getExe (
          pkgs.writeShellApplication {
            inherit name;
            runtimeInputs = [
              pkgs.coreutils
              pkgs.openssh
              pkgs.jq
            ];
            inherit text;
          }
        );
      privateForge = self'.packages.private-forge;
      recordingNtfySend = pkgs.writeShellApplication {
        name = "ntfy-send";
        text = ''
          printf '%s\t%s\t%s\n' "$1" "''${2:-}" "''${*:3}" >>/var/lib/fleet-deploy-notify/posts
        '';
      };
      # The target's ntfy-send: one JSON line per post, with its token file
      # and its curl arguments less `-H`.
      targetNtfySend = pkgs.writeShellApplication {
        name = "ntfy-send";
        runtimeInputs = [ pkgs.jq ];
        text = ''
          mkdir -p /var/lib/fleet-converge-posts
          headers=()
          for a in "''${@:3}"; do [ "$a" = -H ] || headers+=("$a"); done
          jq -nc --arg message "$1" --arg topic "$2" --arg token "''${NTFY_TOKEN_FILE:-}" \
            '{message: $message, topic: $topic, token: $token, args: $ARGS.positional}' --args "''${headers[@]}" \
            >>/var/lib/fleet-converge-posts/posts
        '';
      };
      # $1 must be `git+file://<worktree>?rev=<commit>`; sets $tree.
      worktreeOf = ''
        case "$1" in
          git+file://*\?rev=*) ;;
          *) echo "not a git flake reference pinned to a commit: $1" >&2; exit 93 ;;
        esac
        tree=''${1#git+file://}
        tree=''${tree%%\?*}
      '';
      # This flake's source, which the fixture flake takes as its one input,
      # locked at its narHash, so the target evaluates exactly what the host
      # evaluated: the whole copied tree, and the directory in it that holds
      # the flake, "" at its top.
      source = builtins.unsafeDiscardStringContext self.lib.sourceTree;
      sourceDir = lib.removePrefix "/" (
        lib.removePrefix source (builtins.unsafeDiscardStringContext (toString self.outPath))
      );
      inDir = lib.optionalAttrs (sourceDir != "") { dir = sourceDir; };
      # The fixture flake every commit carries: the target's toplevel is the
      # test target's specialisation system.json names, with the attribute
      # `fleetConvergenceFixture` set to its mark, evaluated from this
      # flake's source as the host evaluates it; comin.machineId is unset.
      # With `drv` in system.json it is that derivation, without evaluating
      # anything; the target has made it once from `evaluated`.
      fixtureFlake = pkgs.writeText "flake.nix" ''
        {
          inputs.vanixiets.url = "path:${source}${
            lib.optionalString (sourceDir != "") "?dir=${sourceDir}"
          }";
          outputs = { vanixiets, ... }:
            let
              s = builtins.fromJSON (builtins.readFile ./system.json);
              target = vanixiets.vmTests.x86_64-linux.fleet-convergence.nodes.target;
              evaluate = spec: mark: target.specialisation.''${spec}.configuration.system.build.toplevel.overrideAttrs {
                fleetConvergenceFixture = mark;
              };
            in {
              nixosConfigurations.target.config = {
                system.build.toplevel =
                  if s ? drv then {
                    type = "derivation";
                    name = "nixos-system-target-test";
                    outputName = "out";
                    outPath = builtins.appendContext s.out { ''${s.drv}.outputs = [ "out" ]; };
                    drvPath = builtins.appendContext s.drv { ''${s.drv}.allOutputs = true; };
                  } else evaluate s.spec s.mark;
                services.comin.machineId = null;
              };
              evaluated = spec: map (mark: (evaluate spec mark).drvPath);
            };
        }
      '';
      # This flake's own lock under the node `vanixiets`, the fixture's one
      # input: its root renamed, and each `follows` path, which a lock reads
      # from its root, prefixed with that node. The node's narHash is the
      # source's NAR hash computed at build time, which equals self.narHash.
      fixtureLock =
        let
          own = lib.importJSON ../../flake.lock;
          under = inputs: lib.mapAttrs (_: to: if lib.isList to then [ "vanixiets" ] ++ to else to) inputs;
          nodes = lib.mapAttrs (
            _: node: node // lib.optionalAttrs (node ? inputs) { inputs = under node.inputs; }
          ) (removeAttrs own.nodes [ own.root ]);
        in
        pkgs.runCommand "flake.lock"
          {
            nativeBuildInputs = [ pkgs.nix ];
            template = pkgs.writeText "flake.lock.in" (
              builtins.toJSON {
                nodes = nodes // {
                  root.inputs.vanixiets = "vanixiets";
                  vanixiets = {
                    inputs = under own.nodes.${own.root}.inputs;
                    locked = {
                      type = "path";
                      path = source;
                      narHash = "@narHash@";
                    }
                    // inDir;
                    original = {
                      type = "path";
                      path = source;
                    }
                    // inDir;
                  };
                };
                root = "root";
                version = 7;
              }
            );
          }
          ''
            substitute "$template" "$out" \
              --replace-fail @narHash@ "$(nix-hash --type sha256 --sri ${self.lib.sourceTree})"
          '';
      # Every locked input's source, registered in the target's store so
      # its evaluation finds each at its narHash and fetches nothing.
      inputSources = [
        self.lib.sourceTree
      ]
      ++ map (e: e.key) (
        builtins.genericClosure {
          startSet = map (i: {
            key = i.outPath;
            inherit i;
          }) (lib.attrValues self.inputs);
          operator =
            e:
            map (i: {
              key = i.outPath;
              inherit i;
            }) (lib.attrValues (e.i.inputs or { }));
        }
      );
      # Two throwaway age keys, the key.json naming each and a secret encrypted to the first alone.
      machineKeys =
        pkgs.runCommand "fleet-convergence-test-machine-keys"
          {
            nativeBuildInputs = [
              nodePkgs.age
              nodePkgs.sops
            ];
          }
          ''
            export HOME=$TMPDIR
            mkdir $out
            age-keygen -o $out/key.txt 2>/dev/null
            age-keygen -o $out/other.txt 2>/dev/null
            for name in key other; do
              printf '[{"publickey":"%s","type":"age"}]' "$(age-keygen -y $out/$name.txt)" >$out/$name.json
            done
            printf 'fixture: secret-value\n' >plain.yaml
            sops --config /dev/null encrypt --age "$(age-keygen -y $out/key.txt)" plain.yaml >$out/secret.yaml
          '';
      # The tests on the same machines, each with the systems that it releases.
      parts = {
        fleet-convergence = [
          "v1"
          "v2"
          "v3"
          "broken"
          "restart"
          "lockedOut"
        ];
        fleet-convergence-returns = [
          "v1"
          "v2"
          "v3"
          "slow"
          "renamed"
          "restart"
          "moved"
          "movedNext"
        ];
        fleet-convergence-logins = [
          "v1"
          "v2"
          "slow"
          "broken"
        ];
      };
      convergenceTest =
        part: used:
        pkgs.testers.runNixOSTest (
          { nodes, ... }:
          let
            specOf = name: nodes.target.specialisation.${name}.configuration.system.build.toplevel;
            spec = name: "${specOf name}";
            # A system comin converges to: specialisation `base`'s system with
            # the attribute `fleetConvergenceFixture` set to `mark`, so its
            # output is new while its references are the specialisation's. The
            # fixture flake evaluates the same expression on the target.
            variant = base: mark: (specOf base).overrideAttrs { fleetConvergenceFixture = mark; };
            marks = {
              v1 = "next";
              v2 = "next";
              v3 = "next";
              broken = "broken";
              restart = "addsSigner";
              lockedOut = "lockedOut";
              renamed = "renamed";
              moved = "moved";
              movedNext = "moved";
              slow = "held";
            };
            variants = lib.mapAttrs (mark: base: variant base mark) marks;
            # What the test script names; the outputs without their context,
            # so nothing the script references puts them in the target's view.
            systems = lib.mapAttrs (mark: v: {
              spec = marks.${mark};
              inherit mark;
              drv = builtins.unsafeDiscardStringContext v.drvPath;
              out = builtins.unsafeDiscardStringContext v.outPath;
            }) variants;
            # The deployer's harmonia signs with this key (nixos/tests/harmonia.nix's
            # test pair); the target trusts its public half alone.
            cacheKey = pkgs.writeText "cache-key" "cache.example.com-1:9FhO0w+7HjZrhvmzT1VlAZw4OSAlFGTgC24Seg3tmPl4gZBdwZClzTTHr9cVzJpwsRSYLTu7hEAQe3ljy92CWg==";
            cachePublicKey = "cache.example.com-1:eIGQXcGQpc00x6/XFcyacLEUmC07u4RAEHt5Y8vdglo=";
            cacheUrl = "http://deployer:5000";
            probe = "${cacheUrl}/nix-cache-info";
            signer = keys.snakeOilEd25519PublicKey;
            addedSigner = keys.snakeOilPublicKey;
            signersFile = fleetConvergence.allowedSignersText;
            # The deployer's configuration for the source the last case moves to.
            movedConfig = pkgs.writeText "fleet-deploy-moved.json" (
              builtins.toJSON (
                nodes.deployer.services.fleet-deployer.requestConfig
                // {
                  inherit (fleetConvergence.gateConfigOf "target" "") startUpTimeout startUpGrace;
                  agePackage = "${nodePkgs.age}";
                  inherit (moved.deployer.requestConfig) source;
                  resolveCommand = stub "resolve" ''
                    ${worktreeOf}
                    jq -n --arg c "$(cat "$tree/''${1##*&dir=}/closure")" '{closure: $c, targetHost: "root@target"}'
                  '';
                }
              )
            );
            gateConfigText =
              convergence: keyFile:
              builtins.toJSON (
                convergence.gateConfigOf "target" keyFile
                // {
                  activationWait = 120;
                  # The health check's verdict comes about 10 s after the
                  # activation; one case waits this window out.
                  confirmWindow = 30;
                }
              );
            healthConfigText =
              forge:
              builtins.toJSON (
                fleetConvergence.healthConfigOf "target" "nixos"
                // {
                  settle = 8;
                  # With the settle inside the gate's confirmWindow above.
                  recover = 8;
                  steady = 3;
                  probeInterval = 1;
                  probes = {
                    inherit forge;
                    cache = probe;
                  };
                }
              );
            # No route out: qemu's user-mode NIC (eth0) would get a default
            # route by DHCP and router advertisements.
            offline = {
              networking.defaultGateway = lib.mkForce null;
              networking.nameservers = lib.mkForce [ ];
              networking.useDHCP = lib.mkForce false;
              networking.dhcpcd.enable = lib.mkForce false;
              boot.kernel.sysctl."net.ipv6.conf.eth0.accept_ra" = 0;
            };
          in
          {
            name = part;
            requiredFeatures = {
              kvm = true;
              nixos-test = true;
            };
            qemu.forceAccel = true;
            node.pkgs = lib.mkForce nodePkgs;

            nodes.deployer = {
              imports = [
                self.modules.nixos.fleet-deployer
                offline
              ];
              services.openssh.enable = true;
              services.fleet-deployer = {
                ntfySend = recordingNtfySend;
                notifyTokenFile = "/dev/null";
                keys = null;
                requesterLines = [
                  ''restrict,command="/run/current-system/sw/bin/fleet-deploy-request op" ${keys.snakeOilPublicKey}''
                ];
                requestConfig = {
                  targets.target = {
                    class = "nixos";
                    deployUser = "root";
                    targetHost = "root@target";
                  };
                  machines = [ "target" ];
                  requesters.op = [ "target" ];
                  cacheStore = "file:///var/lib/test-cache";
                  requireRelease = false;
                  source = {
                    address = "/srv/forge.git";
                    directory = ".";
                    environment = { };
                  };
                  stateDir = "/var/lib/fleet-deployer";
                  runDir = "/run/fleet-deployer";
                  lockWait = 20;
                  slots = 2;
                  probeTimeout = 5;
                  settle = 2;
                  confirmWindow = 20;
                  activationWait = 120;
                  rollbackGrace = 60;
                  cominWait = 120;
                  # The deployer's stand-ins for clan read the closure a test
                  # commit names; the deploy sets the system profile, as the
                  # deployer's own does, and the switch runs in its own unit,
                  # waited for.
                  resolveCommand = stub "resolve" ''
                    ${worktreeOf}
                    jq -n --arg c "$(cat "$tree/closure")" '{closure: $c, targetHost: "root@target"}'
                  '';
                  varsCheckCommand = stub "vars-check" "true";
                  cacheCheckCommand = stub "cache-check" ''test -e "/var/lib/test-cache/$(basename "$1")"'';
                  deployCommand = stub "deploy" ''
                    ssh "$3" nix-env -p /nix/var/nix/profiles/system --set "$4"
                    ssh "$3" systemd-run --wait --collect "$4/bin/switch-to-configuration" switch
                  '';
                };
              };
              programs.ssh.extraConfig = "StrictHostKeyChecking no";
              programs.git = {
                enable = true;
                config.safe.directory = "*";
              };
              services.gitDaemon = {
                enable = true;
                basePath = "/srv";
                exportAll = true;
              };
              # The test's binary cache: the deployer's own store, signed, where
              # the variants are registered.
              services.harmonia.cache = {
                enable = true;
                signKeyPaths = [ cacheKey ];
              };
              virtualisation.additionalPaths = lib.attrValues variants;
              networking.firewall.allowedTCPPorts = [
                5000
                8177
                9418
              ];
              environment.systemPackages = [
                pkgs.git
                pkgs.jq
              ];
            };

            nodes.target =
              { config, pkgs, ... }:
              {
                imports = [
                  self.modules.nixos.deploy-record
                  self.modules.nixos.nix-eval-lock
                  self.modules.nixos.fleet-convergence
                  self.inputs.sops-nix.nixosModules.sops
                  offline
                ];
                vanixiets.fleetConvergence = {
                  enrolled = true;
                  signers = [ signer ];
                  ntfySend = targetNtfySend;
                  notifyTokenFile = "/run/fleet-converge-test-token";
                };
                services.comin.remotes = lib.mkForce [
                  {
                    name = "origin";
                    url = "git://deployer/forge.git";
                    branches = {
                      main = {
                        name = "deploy";
                        inherit (fleetConvergence) operation;
                      };
                      testing.name = "";
                    };
                    poller.period = 1;
                  }
                ];
                environment.etc.${fleetConvergence.gateConfigEtc}.text = lib.mkForce (
                  gateConfigText fleetConvergence config.sops.age.keyFile
                );
                environment.etc.${fleetConvergence.healthConfigEtc}.text = lib.mkForce (healthConfigText {
                  address = "git://deployer/forge.git";
                  environment = { };
                });
                # Every judgement in the test comes from comin's post-build
                # command or from a case starting the gate's unit.
                systemd.timers.fleet-converge-gate.wantedBy = lib.mkForce [ ];
                # Stands in for the collector the health check requires.
                systemd.services.opentelemetry-collector = {
                  wantedBy = [ "multi-user.target" ];
                  serviceConfig.ExecStart = "${pkgs.coreutils}/bin/sleep infinity";
                };
                services.openssh.enable = true;
                # A person who logs in and out, and does not linger.
                users.users.visitor = {
                  isNormalUser = true;
                  uid = 1500;
                  openssh.authorizedKeys.keys = [ keys.snakeOilPublicKey ];
                };
                # A service of theirs that releases change, so that the switch
                # restarts it as that person, and waits for it when told to.
                systemd.user.services.page = {
                  wantedBy = [ "default.target" ];
                  unitConfig.ConditionUser = "visitor";
                  environment.RELEASE = lib.mkDefault "held";
                  serviceConfig = {
                    Type = "oneshot";
                    RemainAfterExit = true;
                  };
                  script = ''
                    if [ -e /var/lib/page-held ]; then
                      touch "$XDG_RUNTIME_DIR/page-held"
                      sleep 60
                    fi
                    touch "$XDG_RUNTIME_DIR/page-ran"
                  '';
                };
                sops = {
                  age.keyFile = "/var/lib/sops-nix/key.txt";
                  age.sshKeyPaths = [ ];
                  gnupg.sshKeyPaths = [ ];
                };
                environment.systemPackages = [
                  pkgs.fleet-deploy-watch
                  pkgs.jq
                  pkgs.curl
                ];
                # Offline, and built from nothing: the test cache is the only
                # substituter and its key the only one trusted.
                nix.settings = {
                  substituters = lib.mkForce [ cacheUrl ];
                  trusted-public-keys = lib.mkForce [ cachePublicKey ];
                  max-jobs = 0;
                  # Stands in for what a real host would otherwise build
                  # locally: the derivations with allowSubstitutes = false (the
                  # toplevel, every writeText* and runCommandLocal output) are
                  # substituted only with it.
                  always-allow-substitutes = true;
                  builders = lib.mkForce [ ];
                  connect-timeout = 1;
                  hashed-mirrors = null;
                  flake-registry = "";
                  experimental-features = [
                    "nix-command"
                    "flakes"
                  ];
                };
                # QEMU's disk has no room for GRUB itself, and only a switch to
                # the base system, not to a specialisation, would install it;
                # `nodev` leaves GRUB's menu, which every switch writes.
                boot.loader.grub.device = lib.mkOverride 5 "nodev";
                virtualisation = {
                  # For two evaluations side by side before the first release.
                  cores = 2;
                  memorySize = 6144;
                  # The systems comin substituted outlive a restart, as on a
                  # host, instead of going with a tmpfs.
                  writableStoreUseTmpfs = false;
                  diskSize = 4096;
                  # The running system's closure, which the variants reference,
                  # and every locked input's source, which the target's
                  # evaluation reads; no build closure, so a missing output
                  # cannot be built here instead of substituted.
                  additionalPaths = [ config.system.build.toplevel ] ++ inputSources;
                };
                specialisation = {
                  next.configuration = {
                    environment.etc."deployed".text = "next";
                    systemd.user.services.page.environment.RELEASE = "next";
                    # Fails once when told to, and works at its automatic
                    # restart, after the settle.
                    systemd.services.flaky = {
                      wantedBy = [ "multi-user.target" ];
                      serviceConfig = {
                        Type = "oneshot";
                        RemainAfterExit = true;
                        Restart = "on-failure";
                        RestartSec = 10;
                      };
                      script = "if [ -e /var/lib/flaky ]; then rm /var/lib/flaky; exit 1; fi";
                    };
                  };
                  held.configuration = {
                    environment.etc."deployed".text = "held";
                    # Holds the switch that starts it open when told to.
                    systemd.services.slow = {
                      wantedBy = [ "multi-user.target" ];
                      serviceConfig = {
                        Type = "oneshot";
                        RemainAfterExit = true;
                      };
                      script = "if [ -e /var/lib/slow ]; then sleep 40; fi";
                    };
                  };
                  broken.configuration.systemd = {
                    user.services.page.environment.RELEASE = "broken";
                    services.broken = {
                      wantedBy = [ "multi-user.target" ];
                      serviceConfig.Type = "oneshot";
                      script = "exit 1";
                    };
                  };
                  lockedOut.configuration.services.openssh.settings.DenyUsers = [ "*" ];
                  # The same repository under another name.
                  renamed.configuration = {
                    services.comin.remotes = lib.mkOverride 40 [
                      {
                        name = "origin";
                        url = "git://deployer/renamed.git";
                        branches = {
                          main = {
                            name = "deploy";
                            inherit (fleetConvergence) operation;
                          };
                          testing.name = "";
                        };
                        poller.period = 1;
                      }
                    ];
                    environment.etc.${fleetConvergence.healthConfigEtc}.text = lib.mkOverride 40 (healthConfigText {
                      address = "git://deployer/renamed.git";
                      environment = { };
                    });
                  };
                  moved.configuration = {
                    services.comin = {
                      repositorySubdir = lib.mkForce moved.source.directory;
                      remotes = lib.mkOverride 40 [
                        {
                          name = "origin";
                          url = moved.source.address;
                          auth = moved.convergence.cominAuth;
                          branches = {
                            main = {
                              name = "deploy";
                              inherit (fleetConvergence) operation;
                            };
                            testing.name = "";
                          };
                          poller.period = 1;
                        }
                      ];
                    };
                    environment.etc = {
                      ${fleetConvergence.gateConfigEtc}.text = lib.mkOverride 40 (
                        gateConfigText moved.convergence config.sops.age.keyFile
                      );
                      ${fleetConvergence.healthConfigEtc}.text = lib.mkOverride 40 (
                        healthConfigText (moved.convergence.healthConfigOf "target" "nixos").probes.forge
                      );
                    };
                  };
                  # One system for two cases, since each costs an evaluation:
                  # it accepts a second signer, which changes comin's own unit,
                  # and installs a secret, which fails with the other key.
                  addsSigner.configuration = {
                    environment.etc.${fleetConvergence.allowedSignersEtc}.text = lib.mkForce (signersFile [
                      signer
                      addedSigner
                    ]);
                    sops = {
                      # The secret file is a build output; validating it would
                      # read it during evaluation.
                      validateSopsFiles = false;
                      secrets.fixture.sopsFile = "${machineKeys}/secret.yaml";
                    };
                  };
                };
              };

            testScript = ''
              import json, os, re, shlex

              systems = json.loads(r"""${builtins.toJSON (lib.getAttrs used systems)}""")
              HELD = "${spec "held"}"
              HELD_SYSTEM = {"spec": "held", "mark": None, "out": HELD, "drv": "${builtins.unsafeDiscardStringContext (specOf "held").drvPath}"}

              start_all()
              deployer.wait_for_unit("multi-user.target")
              deployer.wait_for_unit("fleet-deployer-keys.service")
              deployer.wait_for_unit("git-daemon.service")
              deployer.wait_for_unit("harmonia.socket")
              target.wait_for_unit("sshd.service")
              target.wait_for_unit("comin.service")
              # No route out: forge and cache are the deployer's.
              target.fail("ip route get 1.1.1.1")
              target.wait_until_succeeds("curl -sf ${probe}", timeout=60)
              # The variants are not valid in the target's store; pyrite's files
              # may show through the host-store mount, which Nix replaces.
              for s in systems.values():
                  target.fail(f"nix-store --check-validity {s['out']}")

              offered = deployer.succeed("ssh-keygen -l -E sha256 -f /var/lib/fleet-deployer/keys/id_rsa.pub").split()[1]
              target.succeed("mkdir -p /root/.ssh && chmod 700 /root/.ssh")
              for f in ("id_rsa", "id_ed25519"):
                  pub = deployer.succeed(f"cat /var/lib/fleet-deployer/keys/{f}.pub").strip()
                  target.succeed(f"echo {shlex.quote('restrict ' + pub)} >> /root/.ssh/authorized_keys")
              deployer.succeed("install -m 600 ${keys.snakeOilPrivateKey} /root/requester")
              deployer.succeed("install -m 600 ${keys.snakeOilEd25519PrivateKey} /root/deploy-key")
              deployer.succeed("install -m 600 ${keys.snakeOilPrivateKey} /root/added-key")
              # A PEM private key does not carry its public half in clear, which
              # `ssh-keygen -Y sign` looks for beside it.
              deployer.succeed("echo '${addedSigner}' > /root/added-key.pub")
              deployer.succeed(f"mkdir -p /var/lib/test-cache && touch /var/lib/test-cache/$(basename {HELD})")
              deployer.succeed(
                  "git init -q --bare -b main /srv/forge.git"
                  " && git init -q -b main /srv/work && cd /srv/work && git config user.email t@t && git config user.name t"
                  " && git remote add origin /srv/forge.git"
                  " && cp ${fixtureFlake} flake.nix && cp ${fixtureLock} flake.lock && chmod u+w flake.nix flake.lock"
                  " && mkdir -p sops/machines/target && cp ${machineKeys}/key.json sops/machines/target/key.json"
              )
              target.succeed("install -d -m 700 /var/lib/sops-nix && install -m 600 ${machineKeys}/key.txt /var/lib/sops-nix/key.txt")
              # The first system in the profile, as an installer leaves it.
              INSTALLED = target.succeed("readlink -f /run/current-system").strip()
              target.succeed(f"nix-env -p /nix/var/nix/profiles/system --set {INSTALLED}")

              # The directory of the work tree that holds the flake.
              flake_dir = "/srv/work"

              def main_commit(name, system, key=None, evaluated=False):
                  """A commit of main naming `system`: system.json for the
                  fixture flake, closure for the deployer's stand-ins, and with
                  `key` another machine key for the target from here on. comin
                  evaluates the system only with `evaluated`."""
                  wanted = ("spec", "mark") if evaluated else ("spec", "mark", "drv", "out")
                  spec = {k: system[k] for k in wanted}
                  deployer.succeed(
                      f"cd {flake_dir} && printf %s {shlex.quote(json.dumps(spec))} > system.json"
                      f" && printf %s {system['out']} > closure && printf %s {name} > name"
                      + (f" && cp ${machineKeys}/{key}.json sops/machines/target/key.json" if key else "")
                      + f" && git add -A && git commit -q -m {name} && git push -q origin HEAD:main"
                  )
                  return deployer.succeed("git -C /srv/work rev-parse HEAD").strip()

              deploy_head = None
              proposal_head = None

              def advance(main, trailers="", key="/root/deploy-key"):
                  """A deploy commit signed by `key` with main's tree, after the
                  current head, pushed with a proposal of main."""
                  global deploy_head, proposal_head
                  message = f"deploy: main {main}\n\nMain: {main}\n{trailers}"
                  parents = (f"-p {deploy_head} " if deploy_head else "") + f"-p {main}"
                  deploy_head = deployer.succeed(
                      f"cd /srv/work && printf %s {shlex.quote(message)} > /tmp/message"
                      f" && git -c gpg.format=ssh -c user.signingkey={key} commit-tree -S {main}^{{tree}} {parents} -F /tmp/message"
                  ).strip()
                  after = f"-p {proposal_head} " if proposal_head else ""
                  proposal_head = deployer.succeed(
                      f"git -C /srv/work commit-tree {main}^{{tree}} {after}-p {main} -m 'deploy: main {main}' -m 'Main: {main}'"
                  ).strip()
                  deployer.succeed(f"git -C /srv/work push -q origin {proposal_head}:refs/heads/deploy-proposed {deploy_head}:refs/heads/deploy")
                  return deploy_head

              def request(command, expect):
                  status, out = deployer.execute(
                      f"ssh -i /root/requester -o StrictHostKeyChecking=no fleet-deployer@localhost {shlex.quote(command)}"
                  )
                  print(out)
                  assert status == expect, (command, status, expect)
                  if command.startswith("deploy "):
                      await_watcher_end()
                  return out

              def record():
                  return [json.loads(l) for l in target.succeed("cat /var/log/deploy-record.jsonl").splitlines() if l.strip()]

              def kind(k):
                  return [l for l in record() if l.get("kind") == k]

              def target_posts():
                  text = target.succeed("cat /var/lib/fleet-converge-posts/posts 2>/dev/null || true")
                  return [json.loads(l) for l in text.splitlines() if l.strip()]

              def current():
                  return target.succeed("readlink -f /run/current-system").strip()

              def starts_from():
                  """The system the profile names, which GRUB starts by default too."""
                  system = target.succeed("readlink -f /nix/var/nix/profiles/system").strip()
                  default = grub_default()
                  assert system == default, (system, default)
                  return system

              def is_generation(system):
                  return system in target.succeed("readlink -f /nix/var/nix/profiles/system-*-link").split()

              def generation():
                  """The number of the system profile's current generation."""
                  return target.succeed("readlink /nix/var/nix/profiles/system").strip().split("-")[-2]

              def hold_back(program, when):
                  """Until let_through, the calls of the package's program that the
                  shell condition `when` matches wait for the file /run/through.
                  The mount is over the store path every unit runs."""
                  target.succeed(
                      f"path=$(readlink -f /run/current-system/sw/bin/{program})"
                      f" && cp $path /var/lib/held-back-{program}"
                      f" && printf '%s\n' '#!${pkgs.runtimeShell}' {shlex.quote(when + ' && { touch /run/held-back; while [ ! -e /run/through ]; do sleep 0.2; done; }')}"
                      f" 'exec /var/lib/held-back-{program} \"$@\"' > /var/lib/hold-back-{program}"
                      f" && chmod +x /var/lib/hold-back-{program} && rm -f /run/held-back /run/through"
                      f" && mount --bind /var/lib/hold-back-{program} $path"
                  )

              def let_through(program):
                  target.succeed(f"touch /run/through && umount -l $(readlink -f /run/current-system/sw/bin/{program})")

              def await_current(path, timeout=150):
                  target.wait_until_succeeds(f"test \"$(readlink -f /run/current-system)\" = {path}", timeout=timeout)

              def await_converged(main, timeout=150):
                  target.wait_until_succeeds(
                      f"jq -e -s 'any(.[]; .kind == \"converged\" and .commit == \"{main}\")' /var/log/deploy-record.jsonl",
                      timeout=timeout,
                  )
                  # Until then the gate puts the next release off to its timer,
                  # which is off here.
                  await_watcher_end()
                  return [l for l in kind("converged") if l["commit"] == main][-1]

              def refusals(main, code):
                  return int(target.succeed(f"grep -c 'main {main[:12]}) refused: {code}' /var/log/fleet-converge-gate.log || true").strip())

              def await_refused(main, code, timeout=120):
                  target.wait_until_succeeds(f"grep -q 'main {main[:12]}) refused: {code}' /var/log/fleet-converge-gate.log", timeout=timeout)

              def comin_status():
                  return json.loads(target.succeed("comin status --json"))

              def pending_uuid():
                  return (comin_status().get("deploy_confirmer") or {}).get("submitted") or ""

              def judge():
                  """One run of the gate's unit, as its timer would start it.

                  A run writes its line before it ends, and systemd joins a
                  start to a run that has not ended, which would leave one run.
                  """
                  await_watcher_end()
                  target.wait_until_succeeds("[ $(systemctl show -P ActiveState fleet-converge-gate.service) = inactive ]", timeout=60)
                  target.succeed("systemctl start fleet-converge-gate.service")

              def step_clocks(seconds):
                  for machine in (deployer, target):
                      machine.succeed(f"date -s @$(( $(date +%s) + {seconds} ))")

              # The journal of comin's running process alone.
              COMIN_LOG = "journalctl --no-pager _SYSTEMD_INVOCATION_ID=$(systemctl show -P InvocationID comin.service)"

              def comin_logged(text):
                  return int(target.succeed(f"{COMIN_LOG} | grep -cF {shlex.quote(text)} || true").strip())

              def await_comin_logged(text, timeout=120):
                  target.wait_until_succeeds(f"{COMIN_LOG} | grep -F {shlex.quote(text)}", timeout=timeout)

              def await_unsigned(head):
                  await_comin_logged(f"the commit {head} is not evaluated because it is not signed")

              def await_signers_read():
                  """Until the running comin was started with the running system's list."""
                  target.wait_until_succeeds(
                      "config=$(tr '\\0' '\\n' < /proc/$(systemctl show -P MainPID comin.service)/cmdline | grep -A1 -x -e --config | tail -n 1)"
                      " && grep -qF $(readlink -f /etc/${fleetConvergence.allowedSignersEtc}) $config"
                      " && comin status --json >/dev/null",
                      timeout=60,
                  )

              def await_watcher_end():
                  target.wait_until_succeeds("! systemctl list-units --no-legend --state=active,activating 'fleet-deploy-watch-*' | grep . >/dev/null", timeout=60)

              def grub_default():
                  """The system GRUB starts by default."""
                  menu = target.succeed("cat /boot/grub/grub.cfg")
                  first = re.search(r"^menuentry .*?\binit=(\S+)/init\b", menu, re.DOTALL | re.MULTILINE)
                  assert first and re.search(r"^\s*set default=0$", menu, re.MULTILINE), menu
                  return first.group(1)

              def stop_target(crash=False):
                  """Shut the target down, or cut its power; the system GRUB
                  starts by default."""
                  default = grub_default()
                  if crash:
                      target.succeed("sync")
                      target.crash()
                  else:
                      target.shutdown()
                  return default

              def start_target(system):
                  """Start the target into `system`: QEMU loads the kernel itself,
                  without GRUB, and the initrd follows the last init= it is given."""
                  os.environ["QEMU_KERNEL_PARAMS"] = f"init={system}/init"
                  target.start()
                  target.wait_for_unit("multi-user.target")
                  target.wait_for_unit("comin.service")
                  # The virtual machine's clock starts from the real time, behind
                  # the time the hold case stepped to.
                  now = deployer.succeed("date +%s").strip()
                  target.succeed(f"date -s @{now}")

              def login():
                  """ssh's exit status and output for a login as the deployer makes it."""
                  return deployer.execute(
                      "ssh -i /var/lib/fleet-deployer/keys/id_rsa -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=10 root@target true 2>&1"
                  )

              def accepted_logins():
                  return target.succeed("journalctl -u sshd --no-pager | grep -F ': Accepted ' || true").splitlines()

              # Enrolment: a push deploy attributes a commit to the target, as
              # on a host, since the gate keeps a host with none waiting.
              enrolled = main_commit("enrolled", HELD_SYSTEM, evaluated=${
                if part == "fleet-convergence" then "True" else "False"
              })
              with subtest("the target makes the derivation of every other system, the same as outside"):
                  target.succeed("mkdir /tmp/fixture && cp ${fixtureFlake} /tmp/fixture/flake.nix && cp ${fixtureLock} /tmp/fixture/flake.lock")
                  marks = {}
                  for s in (HELD_SYSTEM, *systems.values()):
                      marks.setdefault(s["spec"], {})[s["mark"]] = s["drv"]
                  for spec, of_mark in marks.items():
                      apply = f"f: f \"{spec}\" (builtins.fromJSON {json.dumps(json.dumps(list(of_mark)))})"
                      target.succeed(f"printf %s {shlex.quote(apply)} > /tmp/{spec}.apply")
                  target.succeed(
                      f"printf '%s\\n' {' '.join(marks)} | xargs -P 2 -I @ sh -c"
                      " 'nix eval --json path:/tmp/fixture#evaluated --apply \"$(cat /tmp/@.apply)\" > /tmp/@.made'"
                  )
                  for spec, of_mark in marks.items():
                      made = json.loads(target.succeed(f"cat /tmp/{spec}.made"))
                      assert made == list(of_mark.values()), (spec, made, of_mark)
              request("deploy target --session a", 0)
              request("release target --session a", 0)
              enrolment_releases = kind("release")

              with subtest("comin before the first release fetches, takes nothing and reports nothing"):
                  before = record()
                  target.succeed("systemctl restart comin.service")
                  target.wait_until_succeeds("comin status --json | jq -e '[.. | strings | select(contains(\"origin/deploy\"))] != []'", timeout=120)
                  judge()
                  target.succeed("systemctl is-active comin.service")
                  assert target.succeed("systemctl show -P NRestarts comin.service").strip() == "0"
                  failed = target.succeed("systemctl list-units --failed --no-legend --plain").strip()
                  assert failed == "", failed
                  assert record() == before and target_posts() == [] and current() == HELD, (record(), target_posts())

              with subtest("a first release that names the running system converges"):
                  d0 = advance(enrolled)
                  line = await_converged(enrolled)
                  assert line["converged"] == d0 and line["closure"] == HELD and "activated" not in line, line
                  assert current() == HELD and starts_from() == HELD
                  await_watcher_end()

            ''
            + lib.optionalString (part == "fleet-convergence") ''
              with subtest("a convergence substitutes the whole system and builds nothing, and a unit that fails in its switch and recovers does not return it"):
                  target.succeed("touch /var/lib/flaky")
                  v1 = systems["v1"]
                  m1 = main_commit("v1", v1)
                  # As a release that every server takes at once is written.
                  d1 = advance(m1, "Servers: all at once")
                  await_current(v1["out"])
                  line = await_converged(m1)
                  assert line["converged"] == d1 and line["closure"] == v1["out"], line
                  # Confirmed, it is the system the host starts from, and the
                  # line names its generation; comin sets no profile.
                  assert starts_from() == v1["out"] and line.get("generation") == generation(), (line, generation())
                  target.fail("test -e /nix/var/nix/profiles/system-profiles/comin")
                  generations = [g for g in comin_status()["store"]["generations"] if g.get("out_path") == v1["out"]]
                  # The target evaluated the drvPath the host did.
                  assert generations and all(g.get("drv_path") == v1["drv"] for g in generations), (generations, v1["drv"])
                  # The host's store shows through the mount, so comin takes the
                  # variant as already built (it stats the path) and the
                  # start-up step's profile change substitutes it; comin's own
                  # build call is
                  # left to the first enrolled host. This fails, and says so,
                  # if comin's check ever becomes the path's validity.
                  assert all(g.get("build_reason") == "already built" for g in generations), generations
                  # Substituted from the test cache, not built: it carries the
                  # cache's signature, it is not `ultimate`, and its drv has no
                  # build log.
                  info = json.loads(target.succeed(f"nix path-info --json {v1['out']}"))
                  info = info[v1["out"]] if isinstance(info, dict) else info[0]
                  assert not info.get("ultimate") and any(s.startswith("cache.example.com-1:") for s in info.get("signatures", [])), info
                  target.fail(f"nix-store --read-log {v1['drv']}")
                  # The gate's own unit, started by comin's post-build command,
                  # accepted it; the timer is off.
                  target.succeed(f"journalctl -u fleet-converge-gate --no-pager | grep 'main {m1[:12]}) accepted' >/dev/null")
                  assert kind("rejected") == [], kind("rejected")
                  target.fail("test -e /var/lib/flaky")
                  deployment = comin_status()["deployer"]["deployment"]
                  assert deployment["status"] == "failed" and deployment["error_msg"].endswith("exit status 4"), deployment

              with subtest("a release that leaves the system as it is gets a line that says nothing was activated"):
                  before = record()
                  same = main_commit("same-system", v1)
                  ds = advance(same)
                  line = await_converged(same)
                  assert line["converged"] == ds and line["closure"] == v1["out"] and line["activated"] is False, line
                  assert line.get("generation") == generation(), (line, generation())
                  await_comin_logged(f"out path {v1['out']} with operation ${fleetConvergence.operation} has already been deployed")
                  judge()
                  assert record() == before + [line], record()

              with subtest("a deployer hold blocks the next convergence"):
                  mh = main_commit("held", HELD_SYSTEM)
                  request("deploy target --session a", 0)
                  assert current() == HELD
                  hold = kind("hold")[-1]
                  assert hold["session"] == "a" and hold["commit"] == mh, hold
                  v2 = systems["v2"]
                  m2 = main_commit("v2", v2)
                  d2 = advance(m2)
                  await_refused(m2, "hold")
                  assert current() == HELD
                  assert pending_uuid() != "", comin_status()

              with subtest("a commit descending from the held one leaves the host held"):
                  before = refusals(m2, "hold")
                  judge()
                  assert refusals(m2, "hold") == before + 1
                  assert kind("release") == enrolment_releases, kind("release")
                  assert current() == HELD

              with subtest("only the holding session releases the hold"):
                  out = request("release target --session b", 3)
                  assert "only that session" in out, out
                  assert kind("release") == enrolment_releases
                  request("release target --session a", 0)
                  assert [l["release"] for l in kind("release")] == [l["release"] for l in enrolment_releases] + [hold["hold"]], kind("release")
                  judge()
                  await_current(v2["out"])
                  assert await_converged(m2)["converged"] == d2

              with subtest("an expired hold no longer blocks"):
                  main_commit("held-again", HELD_SYSTEM)
                  request("deploy target --hold 1 --session a", 0)
                  hold = kind("hold")[-1]
                  v3 = systems["v3"]
                  m3 = main_commit("v3", v3)
                  advance(m3)
                  await_refused(m3, "hold")
                  assert current() == HELD
                  # The hold is whole hours; both clocks step past its until.
                  step_clocks(7200)
                  judge()
                  await_current(v3["out"])
                  await_converged(m3)
                  assert not any(l.get("release") == hold["hold"] for l in kind("release"))

              with subtest("a head behind the host's newest commit is refused"):
                  mb = main_commit("held-ahead", HELD_SYSTEM)
                  request("deploy target --session a", 0)
                  request("release target --session a", 0)
                  # m2 is an ancestor of mb, which the host now runs.
                  advance(m2)
                  await_refused(m2, "backward")
                  assert current() == HELD

              with subtest("a head naming a machine key the host lacks waits until the key is there"):
                  mk = main_commit("other-key", v1, key="other")
                  dk = advance(mk)
                  await_refused(mk, "machine-key:")
                  judge()
                  assert refusals(mk, "machine-key:") == 2
                  waiting = [l for l in kind("waiting") if l["commit"] == mk]
                  assert len(waiting) == 1 and waiting[0]["waiting"] == "machine-key", kind("waiting")
                  assert current() == HELD
                  # As a replacement leaves the file: the new key first, then the
                  # earlier one, which later heads name again and which opens the
                  # secret one of them carries.
                  target.succeed("cat ${machineKeys}/other.txt ${machineKeys}/key.txt > /run/keys.txt && install -m 600 /run/keys.txt /var/lib/sops-nix/key.txt")
                  judge()
                  await_current(v1["out"])
                  assert await_converged(mk)["converged"] == dk
                  assert len([l for l in kind("waiting") if l["commit"] == mk]) == 1
                  target.fail("grep -r AGE-SECRET-KEY /var/log/fleet-converge-gate.log /var/log/deploy-record.jsonl")
                  target.fail("journalctl --no-pager | grep -F AGE-SECRET-KEY")
                  await_watcher_end()

              with subtest("a request during a convergence waits for comin to go idle"):
                  mc = main_commit("v2-again", v2, key="key")
                  advance(mc)
                  target.wait_until_succeeds("comin status --json | jq -e '.deployer.is_deploying == true'", timeout=120)
                  main_commit("held-mid", HELD_SYSTEM)
                  deployer.succeed(
                      "(ssh -i /root/requester -o StrictHostKeyChecking=no fleet-deployer@localhost 'deploy target --session a'"
                      " > /tmp/mid.out 2>&1; echo $? > /tmp/mid.status) >/dev/null 2>&1 &"
                  )
                  deployer.wait_until_succeeds("test -e /tmp/mid.status", timeout=180)
                  out = deployer.succeed("cat /tmp/mid.out")
                  print(out)
                  assert deployer.succeed("cat /tmp/mid.status").strip() == "0", out
                  assert "comin on target has a deployment" in out and "in progress; waiting" in out, out
                  lines = record()
                  held_at = max(i for i, l in enumerate(lines) if l.get("kind") == "hold")
                  converged_at = max(i for i, l in enumerate(lines) if l.get("kind") == "converged" and l["commit"] == mc)
                  activated_at = max(i for i, l in enumerate(lines) if l.get("closure") == HELD and l.get("kind", "activation") == "activation")
                  # The hold lands first, comin finishes, then the deployer activates.
                  assert held_at < converged_at < activated_at, lines[held_at:]
                  assert current() == HELD
                  await_watcher_end()
                  # The gate accepts nothing while that hold is active.
                  mn = main_commit("v1-during-hold", v1)
                  advance(mn)
                  await_refused(mn, "hold")
                  assert current() == HELD
                  request("release target --session a", 0)

              with subtest("a failing unit is rolled back with a rejected line"):
                  broken = systems["broken"]
                  mf = main_commit("broken", broken)
                  df = advance(mf)
                  target.wait_until_succeeds(
                      f"jq -e -s 'any(.[]; .closure == \"{broken['out']}\" and (.kind // \"activation\") == \"activation\")' /var/log/deploy-record.jsonl",
                      timeout=150,
                  )
                  # The activation writes its line before it relinks the running
                  # system, so the return shows only after the change.
                  await_current(broken["out"], timeout=30)
                  await_current(HELD, timeout=120)
                  # It never became a system generation, and the return left the
                  # system the host starts from alone.
                  assert starts_from() == HELD and not is_generation(broken["out"])
                  rejected = [l for l in kind("rejected") if l["commit"] == mf]
                  assert len(rejected) == 1 and rejected[0]["rejected"] == df, kind("rejected")
                  assert "not working again: broken.service" in rejected[0]["reason"], rejected
                  assert "failed unit broken.service" in rejected[0]["reason"], rejected
                  assert not any(l["commit"] == mf for l in kind("converged"))
                  # One high-priority post of it, naming the host and the commit.
                  target.wait_until_succeeds("test -s /var/lib/fleet-converge-posts/posts", timeout=30)
                  posts = target_posts()
                  assert len(posts) == 1, posts
                  post = posts[0]
                  assert post["topic"] == "${fleetConvergence.topic}" and post["token"] == "/run/fleet-converge-test-token", post
                  assert "Priority: high" in post["args"] and f"Title: target rejected main {mf[:12]}" in post["args"], post
                  assert f"main {mf[:12]}" in post["message"] and "failed unit broken.service" in post["message"], post
                  await_watcher_end()

              with subtest("a generation that changes comin's own unit"):
                  restart = systems["restart"]
                  pid = target.succeed("systemctl show -p MainPID --value comin.service").strip()
                  mr = main_commit("restart", restart)
                  advance(mr)
                  line = await_converged(mr)
                  target.wait_until_succeeds(f"test \"$(systemctl show -p MainPID --value comin.service)\" != {pid}", timeout=60)
                  target.wait_until_succeeds("systemctl is-active comin.service")
                  assert current() == restart["out"]
                  await_signers_read()
                  assert target.succeed("cat /run/secrets/fixture") == "secret-value"
                  # When comin exited for its restart, against the post-deployment
                  # command's convergence line.
                  exited = target.succeed(
                      "journalctl -u comin.service -o json --no-pager"
                      " | jq -r 'select(.MESSAGE | tostring | test(\"exiting comin to let the service manager restart it\")) | .__REALTIME_TIMESTAMP' | tail -n 1"
                  ).strip()
                  converged_us = int(target.succeed(f"date -u -d {shlex.quote(line['ts'])} +%s%6N").strip())
                  print(f"comin exited for its restart at {exited} us; the convergence line is stamped {converged_us} us")
                  assert exited and int(exited) > converged_us, (exited, converged_us)
                  print("comin's restart comes after its post-deployment command")
                  # The watcher's window ended on the health check's confirmation.
                  await_watcher_end()
                  target.succeed("journalctl --no-pager -t fleet-deploy-watch | tail -n 5 | grep ': confirmed$' >/dev/null")
                  assert not any(l["commit"] == mr for l in kind("rejected"))
                  assert current() == restart["out"]

              with subtest("the target posted the rejection alone"):
                  assert len(target_posts()) == 1, target_posts()

              with subtest("the deployer logs in with the RSA key alone"):
                  logins = target.succeed(
                      "journalctl -u sshd --no-pager | grep 'Accepted publickey for root ' | grep -o 'SHA256:[^ ]*' || true"
                  ).split()
                  print(f"root logins by key: {logins}; offered {offered}")
                  assert logins and set(logins) == {offered}, (logins, offered)

              with subtest("a restarted machine runs the released system and comin deploys nothing again"):
                  skipped = f"out path {restart['out']} with operation ${fleetConvergence.operation} has already been deployed"
                  await_comin_logged(skipped)
                  converged = kind("converged")
                  boot = target.succeed("cat /proc/sys/kernel/random/boot_id")
                  default = stop_target()
                  assert default == restart["out"], (default, restart["out"])
                  start_target(default)
                  assert target.succeed("cat /proc/sys/kernel/random/boot_id") != boot
                  assert target.succeed("readlink -f /run/booted-system").strip() == restart["out"]
                  assert current() == restart["out"]
                  await_comin_logged(skipped)
                  assert comin_logged("deployer: deploying generation") == 0
                  assert kind("converged") == converged, kind("converged")
                  assert current() == restart["out"]

              with subtest("a health check stopped after the start-up step leaves the line to the gate's next run"):
                  second = systems["v3"]
                  hold_back("deploy-record-append", "[[ $* == *'\"kind\": \"converged\"'* ]]")
                  mi = main_commit("line-lost", second)
                  di = advance(mi)
                  target.wait_until_succeeds("test -e /run/held-back", timeout=150)
                  assert current() == second["out"] and starts_from() == second["out"]
                  target.succeed("systemctl restart comin.service")
                  let_through("deploy-record-append")
                  target.wait_until_succeeds("comin status --json >/dev/null", timeout=60)
                  await_watcher_end()
                  assert not any(l["commit"] == mi for l in kind("converged"))
                  numbered = generation()
                  judge()
                  lines = [l for l in kind("converged") if l["commit"] == mi]
                  assert len(lines) == 1, kind("converged")
                  assert lines[0]["converged"] == di and lines[0]["closure"] == second["out"] and lines[0].get("generation") == numbered, lines
                  judge()
                  assert [l for l in kind("converged") if l["commit"] == mi] == lines and generation() == numbered
                  assert starts_from() == second["out"]

              with subtest("the start-up step's time over a hundred generations"):
                  # GRUB's menu holds at most 100; each is a link to a system.
                  profile = "/nix/var/nix/profiles/system"
                  step = f"{second['out']}/bin/switch-to-configuration boot"
                  few = target.succeed(f"ls -d {profile}-*-link | wc -l").strip()
                  timed = "s=$(date +%s%N); {} >/dev/null 2>&1 || exit 1; echo $(( ($(date +%s%N) - s) / 1000000 ))"
                  short = target.succeed(timed.format(step)).strip()
                  target.succeed(f"for i in $(seq 9001 9100); do ln -s {second['out']} {profile}-$i-link; done")
                  long = target.succeed(timed.format(step)).strip()
                  target.succeed(f"rm {profile}-9???-link && {step}")
                  print(f"switch-to-configuration boot took {short} ms over {few} generations and {long} ms over 100 more")
                  assert int(long) < 1000 * ${toString (fleetConvergence.gateConfigOf "target" "").startUpTimeout} / 2, long
                  assert starts_from() == second["out"]

              with subtest("a rollback by hand goes back one release"):
                  # What `nixos-rebuild switch --rollback` runs.
                  generations = target.succeed(f"nix-env -p {profile} --list-generations")
                  target.succeed(f"nix-env -p {profile} --rollback && {profile}/bin/switch-to-configuration switch")
                  landed = current()
                  print(f"system profile before the rollback:\n{generations}released {restart['out']}, then {second['out']}; rolled back to {landed}")
                  assert landed == restart["out"] and starts_from() == restart["out"], landed

              with subtest("a release that locks every SSH login out still takes the next one, which restores them"):
                  assert login()[0] == 0
                  locked = systems["lockedOut"]
                  ml = main_commit("locked-out", locked)
                  advance(ml)
                  await_converged(ml)
                  assert current() == locked["out"]
                  accepted = accepted_logins()
                  assert accepted
                  status, said = login()
                  print(f"login to the locked target: {status}: {said}")
                  assert status == 255 and "Permission denied" in said, (status, said)
                  restored = systems["v1"]
                  mo = main_commit("restored", restored)
                  advance(mo)
                  await_converged(mo)
                  assert current() == restored["out"]
                  assert accepted_logins() == accepted, accepted_logins()
                  assert login()[0] == 0

            ''
            + lib.optionalString (part == "fleet-convergence-returns") ''
              restored = systems["v1"]
              with subtest("two releases, the first of which an old generation names from now on"):
                  for name, released in (("v2", systems["v2"]), ("v1", restored)):
                      m = main_commit(name, released)
                      advance(m)
                      await_converged(m)
                      assert current() == released["out"]

              with subtest("a restart before the verdict starts the last confirmed system"):
                  unproven = systems["v2"]
                  # v2 was released before, so an old generation names it.
                  numbered = generation()
                  mz = main_commit("unproven", unproven)
                  advance(mz)
                  await_current(unproven["out"])
                  default = stop_target(crash=True)
                  assert default == restored["out"], (default, restored["out"])
                  start_target(default)
                  assert current() == restored["out"] and starts_from() == restored["out"]
                  await_comin_logged(f"out path {unproven['out']} with operation ${fleetConvergence.operation} has already been deployed")
                  judge()
                  assert comin_logged("deployer: deploying generation") == 0
                  assert not any(l["commit"] == mz for l in kind("converged") + kind("rejected")), record()
                  assert current() == restored["out"] and generation() == numbered

              with subtest("a confirmation refused after the window ended leaves the start-up system alone"):
                  late = systems["v3"]
                  numbered = generation()
                  hold_back("fleet-deploy-watch", "[[ $1 == --confirm ]]")
                  mw = main_commit("confirmed-late", late)
                  advance(mw)
                  # The health check passed and is about to confirm.
                  target.wait_until_succeeds("test -e /run/held-back", timeout=150)
                  assert current() == late["out"]
                  await_current(restored["out"], timeout=90)
                  let_through("fleet-deploy-watch")
                  target.wait_until_succeeds("comin status --json | jq -e '.deployer.is_deploying | not'", timeout=60)
                  await_watcher_end()
                  judge()
                  assert current() == restored["out"] and starts_from() == restored["out"] and generation() == numbered
                  assert not any(l["commit"] == mw for l in kind("converged")), kind("converged")
                  rejected = [l for l in kind("rejected") if l["commit"] == mw]
                  assert len(rejected) == 1 and rejected[0]["reason"].startswith("not confirmed within"), rejected

              with subtest("a release that arrives while the watcher is armed for another is judged by itself, and its window begins only when its switch, slower than the window, has ended"):
                  hold_back("systemd-run", "[[ $* == *fleet-deploy-watch-* ]]")
                  overtaken = main_commit("overtaken", systems["v2"])
                  advance(overtaken)
                  target.wait_until_succeeds("test -e /run/held-back", timeout=150)
                  first = pending_uuid()
                  slow = systems["slow"]
                  ms = main_commit("slow", slow)
                  advance(ms)
                  target.wait_until_succeeds(
                      f"u=$(comin status --json | jq -r '.deploy_confirmer.submitted // \"\"') && test -n \"$u\" && test \"$u\" != {first}",
                      timeout=150,
                  )
                  target.succeed("touch /var/lib/slow")
                  let_through("systemd-run")
                  await_current(slow["out"], timeout=60)
                  target.succeed(f"grep -q 'comin did not take generation {first}, since another one is pending by now' /var/log/fleet-converge-gate.log")
                  assert not any(l.get("commit") == overtaken for l in record()), record()
                  hold_back("fleet-deploy-watch", "[[ $1 == --confirm ]]")
                  # The unit runs for 40 s, longer than the window of 30 s.
                  target.wait_until_succeeds("test \"$(systemctl show -P ActiveState slow.service)\" = active", timeout=60)
                  assert not any(l["commit"] == ms for l in kind("rejected")), kind("rejected")
                  assert current() == slow["out"]
                  target.wait_until_succeeds("test -e /run/held-back", timeout=60)
                  await_current(restored["out"], timeout=90)
                  let_through("fleet-deploy-watch")
                  await_watcher_end()
                  target.succeed("rm /var/lib/slow")
                  target.wait_until_succeeds("comin status --json | jq -e '.deployer.is_deploying | not'", timeout=60)
                  assert starts_from() == restored["out"]
                  rejected = [l for l in kind("rejected") if l["commit"] in (overtaken, ms)]
                  assert len(rejected) == 1 and rejected[0]["reason"].startswith("not confirmed within"), rejected
                  assert not any(l["commit"] == ms for l in kind("converged")), kind("converged")
                  assert "returned to its previous system" in target_posts()[-1]["message"], target_posts()

              with subtest("a release that gives the repository another address is taken, and the next one from there"):
                  deployer.succeed("ln -s /srv/forge.git /srv/renamed.git")
                  renamed = systems["renamed"]
                  mr = main_commit("renamed", renamed)
                  advance(mr)
                  await_converged(mr)
                  assert current() == renamed["out"] and starts_from() == renamed["out"]
                  target.wait_until_succeeds("comin status --json | grep -F git://deployer/renamed.git", timeout=60)
                  mb = main_commit("named-as-before", restored)
                  advance(mb)
                  await_converged(mb)
                  assert current() == restored["out"]

              with subtest("a host down across two releases takes the next one signed by a key it already accepts"):
                  default = stop_target()
                  assert default == restored["out"], (default, restored["out"])
                  adds_signer = systems["restart"]
                  advance(main_commit("adds-signer-while-down", adds_signer))
                  by_added = advance(main_commit("signed-by-added-while-down", restored), key="/root/added-key")
                  start_target(default)
                  # Its list is the one of the system it was stopped in.
                  await_unsigned(by_added)
                  ms = main_commit("adds-signer", adds_signer)
                  advance(ms)
                  await_converged(ms)
                  assert current() == adds_signer["out"]

              with subtest("a release signed by the signer the last release added is taken"):
                  assert target.succeed("cat /etc/${fleetConvergence.allowedSignersEtc}") == """${
                    signersFile [
                      signer
                      addedSigner
                    ]
                  }"""
                  ma = main_commit("signed-by-added", restored)
                  advance(ma, key="/root/added-key")
                  await_converged(ma)
                  assert current() == restored["out"]
                  target.succeed("[ $(grep -c . /etc/${fleetConvergence.allowedSignersEtc}) = 1 ]")

              with subtest("a release signed by the signer the last release removed is refused"):
                  removed = main_commit("signed-by-removed", systems["v2"])
                  await_unsigned(advance(removed, key="/root/added-key"))
                  assert current() == restored["out"]
                  assert not any(l.get("commit") == removed for l in record()), record()

              with subtest("a release whose secrets the host cannot decrypt is rejected and rolled back"):
                  target.succeed("install -m 600 ${machineKeys}/other.txt /var/lib/sops-nix/key.txt")
                  failed_before = target.succeed("systemctl --failed --no-legend --plain")
                  mu = main_commit("undecryptable", adds_signer, key="other")
                  du = advance(mu)
                  target.wait_until_succeeds(
                      f"jq -e -s 'any(.[]; .kind == \"rejected\" and .commit == \"{mu}\")' /var/log/deploy-record.jsonl",
                      timeout=150,
                  )
                  await_current(restored["out"], timeout=120)
                  rejected = [l for l in kind("rejected") if l["commit"] == mu]
                  assert len(rejected) == 1 and rejected[0]["rejected"] == du, rejected
                  reason = rejected[0]["reason"]
                  assert "comin records the deployment as failed" in reason and "exit status 2" in reason, reason
                  # No unit failed: comin's verdict alone rejects it.
                  assert "failed unit" not in reason and failed_before == "", (reason, failed_before)
                  assert not any(l["commit"] == mu for l in kind("converged"))
                  assert starts_from() == restored["out"]

              with subtest("a signer only the rejected release added is refused"):
                  await_watcher_end()
                  await_signers_read()
                  unlisted = advance(main_commit("signed-by-rejected-signer", systems["v2"], key="key"), key="/root/added-key")
                  await_unsigned(unlisted)
                  assert current() == restored["out"]

              with subtest("a push deploy that changes comin's unit restarts comin, which reads the added signer"):
                  target.succeed("install -m 600 ${machineKeys}/key.txt /var/lib/sops-nix/key.txt")
                  deployer.succeed(f"touch /var/lib/test-cache/$(basename {adds_signer['out']})")
                  main_commit("pushed-signer", adds_signer)
                  request("deploy target --session a", 0)
                  assert current() == adds_signer["out"]
                  # The head refused above, which the hold keeps from deploying.
                  await_comin_logged(f"a generation is evaluating for commit {unlisted}")
                  assert current() == adds_signer["out"]

              with subtest("a source that refuses an anonymous read and holds the flake in a directory"):
                  forge = "${moved.source.address}"
                  flake_dir = "/srv/work/${moved.source.directory}"
                  deployer.succeed(
                      "mkdir /srv/moved && git clone -q --bare /srv/forge.git /srv/moved/forge.git"
                      f" && cd /srv/work && git remote set-url origin /srv/moved/forge.git && mkdir -p {flake_dir}"
                      f" && git mv flake.nix flake.lock system.json closure sops {flake_dir}/"
                      # A reader of the top finds another key there, and no flake.
                      " && mkdir -p sops/machines/target && cp ${machineKeys}/other.json sops/machines/target/key.json"
                  )
                  deployer.succeed(
                      "systemd-run --unit=private-forge ${lib.getExe privateForge} 8177 /srv/moved fixture-token"
                  )
                  deployer.wait_for_open_port(8177)
                  deployer.fail(f"GIT_TERMINAL_PROMPT=0 git ls-remote {forge}")
                  for machine, owner in ((deployer, "fleet-deployer"), (target, "root")):
                      machine.succeed(
                          f"install -m 600 -o {owner} /dev/null ${moved.source.credential}"
                          " && echo fixture-token > ${moved.source.credential}"
                      )

                  def moved_request(command):
                      print(deployer.succeed(
                          f"SSH_ORIGINAL_COMMAND={shlex.quote(command)} FLEET_DEPLOY_CONFIG=${movedConfig}"
                          " runuser -m -u fleet-deployer -- ${nodePkgs.fleet-deploy-request}/bin/fleet-deploy-request op 2>&1"
                      ))

                  first, following = systems["moved"], systems["movedNext"]
                  deployer.succeed(f"touch /var/lib/test-cache/$(basename {first['out']})")
                  main_commit("moved", first)
                  moved_request("deploy target --session a")
                  assert current() == first["out"]
                  moved_request("release target --session a")
                  await_watcher_end()
                  mn = main_commit("moved-next", following)
                  advance(mn)
                  await_converged(mn)
                  assert current() == following["out"] and starts_from() == following["out"]
            ''
            + lib.optionalString (part == "fleet-convergence-logins") ''
              REFUSED = "warning: user activation for visitor failed"

              def log_in(session, command="sleep infinity"):
                  deployer.succeed(
                      f"systemd-run --collect --unit={session} ssh -tt -i /root/requester"
                      f" -o StrictHostKeyChecking=no visitor@target {shlex.quote(command)}"
                  )

              def met_by_the_switch(before):
                  """Until the switch has met a visitor who was not there."""
                  target.wait_until_succeeds(f"[ $({COMIN_LOG} | grep -cF '{REFUSED}') -gt {before} ]", timeout=150)

              def leaves_in(name, session):
                  """Release `name`, whose switch waits for a service of the
                  visitor, and end the visitor's session meanwhile."""
                  target.wait_until_succeeds("test -e /run/user/1500/page-ran", timeout=60)
                  target.succeed("touch /var/lib/page-held")
                  before = comin_logged(REFUSED)
                  main = main_commit(name, systems[name])
                  advance(main)
                  target.wait_until_succeeds("test -e /run/user/1500/page-held", timeout=150)
                  assert comin_logged(REFUSED) == before
                  deployer.succeed(f"systemctl stop {session}")
                  met_by_the_switch(before)
                  target.succeed("rm /var/lib/page-held")
                  print(target.succeed(f"{COMIN_LOG} | grep -F -A 12 'reloading user units for visitor' | tail -n 13"))
                  return main

              def keeps(main, system):
                  line = await_converged(main)
                  assert line["closure"] == system["out"] == current() == starts_from(), line
                  assert kind("rejected") == [], kind("rejected")

              def switch_failed():
                  deployment = comin_status()["deployer"]["deployment"]
                  assert deployment["status"] == "failed" and deployment["error_msg"].endswith("exit status 4"), deployment

              with subtest("a login just before the switch keeps the release"):
                  target.succeed(
                      "mkdir -p /run/systemd/system/user@1500.service.d && touch /run/manager-held"
                      " && printf '[Service]\\nTimeoutStartSec=infinity\\nExecStartPre=+/bin/sh -c \"while [ -e /run/manager-held ]; do sleep 0.2; done\"\\n'"
                      " > /run/systemd/system/user@1500.service.d/held.conf && systemctl daemon-reload"
                  )
                  log_in("first")
                  target.wait_until_succeeds("test \"$(systemctl show -P ActiveState user@1500.service)\" = activating && test -d /run/user/1500", timeout=60)
                  before = comin_logged(REFUSED)
                  mb = main_commit("login-before", systems["v1"])
                  advance(mb)
                  met_by_the_switch(before)
                  target.succeed("rm /run/manager-held")
                  keeps(mb, systems["v1"])
                  switch_failed()
                  target.succeed("rm -r /run/systemd/system/user@1500.service.d && systemctl daemon-reload")

              with subtest("a logout in the middle of the switch keeps the release"):
                  keeps(leaves_in("slow", "first"), systems["slow"])
                  switch_failed()

              with subtest("a logout while the switch reloads the user manager keeps the release"):
                  target.wait_until_fails("test -e /run/user/1500", timeout=60)
                  log_in("second")
                  target.wait_until_succeeds("test -e /run/user/1500/page-ran", timeout=60)
                  # The switch has the manager execute itself anew and then reload,
                  # and each runs the generators. This one holds the second.
                  target.succeed(
                      "mkdir -p /run/systemd/user-generators && touch /run/reload-held"
                      " && cp ${pkgs.writeShellScript "hold-the-reload" ''
                        PATH=${lib.makeBinPath [ pkgs.coreutils ]}
                        [ "$(id -u)" = 1500 ] || exit 0
                        if [ -e /run/user/1500/reexecuted ]; then
                          touch /run/user/1500/reload-held
                          while [ -e /run/reload-held ]; do sleep 0.2; done
                        fi
                        touch /run/user/1500/reexecuted
                      ''} /run/systemd/user-generators/hold-the-reload"
                  )
                  before = comin_logged(REFUSED)
                  mr = main_commit("logout-in-reload", systems["v1"])
                  advance(mr)
                  target.wait_until_succeeds("test -e /run/user/1500/reload-held", timeout=150)
                  assert comin_logged(REFUSED) == before
                  deployer.succeed("systemctl stop second")
                  # systemd has told the manager to end, which hears it once it
                  # has reloaded.
                  target.wait_until_succeeds("test \"$(systemctl show -P SubState user@1500.service)\" = stop-sigterm", timeout=20)
                  target.succeed("rm /run/reload-held")
                  met_by_the_switch(before)
                  print(target.succeed(f"{COMIN_LOG} | grep -F -A 16 'reloading user units for visitor' | tail -n 17"))
                  keeps(mr, systems["v1"])
                  switch_failed()
                  # systemd logged the end of that stop and no beginning.
                  stops = [
                      job for job in map(json.loads, target.succeed(
                          "journalctl -b -o json --output-fields=JOB_ID,JOB_TYPE,JOB_RESULT _PID=1 UNIT=user@1500.service"
                      ).splitlines()) if job.get("JOB_TYPE") == "stop"
                  ]
                  assert [job.get("JOB_RESULT") for job in stops if job["JOB_ID"] == stops[-1]["JOB_ID"]] == ["done"], stops
                  target.succeed("rm /run/systemd/user-generators/hold-the-reload")

              with subtest("a broken service with the same logout is rolled back"):
                  target.wait_until_fails("test -e /run/user/1500", timeout=60)
                  log_in("third")
                  mx = leaves_in("broken", "third")
                  target.wait_until_succeeds(
                      f"jq -e -s 'any(.[]; .kind == \"rejected\" and .commit == \"{mx}\")' /var/log/deploy-record.jsonl",
                      timeout=150,
                  )
                  reason = kind("rejected")[-1]["reason"]
                  assert "not working again: broken.service" in reason and "visitor" not in reason, reason
                  await_current(systems["v1"]["out"], timeout=120)
                  assert starts_from() == systems["v1"]["out"]
                  await_watcher_end()

              with subtest("a session killed at its end keeps the release"):
                  target.wait_until_fails("test -e /run/user/1500", timeout=60)
                  target.succeed(
                      "mkdir -p /run/systemd/system.conf.d"
                      " && printf '[Manager]\\nDefaultTimeoutStopSec=4s\\n' > /run/systemd/system.conf.d/stop.conf"
                      " && systemctl daemon-reexec"
                  )
                  log_in("fourth", 'trap "" HUP TERM; while :; do sleep 1; done')
                  target.wait_until_succeeds("test -e /run/user/1500/page-ran", timeout=60)
                  session = target.succeed("loginctl list-sessions --no-legend | awk '$3 == \"visitor\" && $6 == \"user\" { print $1 }'").strip()
                  mk = main_commit("session-killed", systems["v2"])
                  advance(mk)
                  # The switch has forgotten earlier failures soon after this.
                  await_current(systems["v2"]["out"])
                  target.succeed(f"loginctl terminate-session {session}")
                  target.wait_until_succeeds(f"systemctl is-failed session-{session}.scope", timeout=30)
                  assert target.succeed(f"systemctl show -P Result session-{session}.scope").strip() == "timeout"
                  line = await_converged(mk)
                  assert line["closure"] == systems["v2"]["out"] == current() == starts_from(), line
                  target.succeed(f"systemctl is-failed session-{session}.scope")
            '';
          }
        );
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      # Large: each in-guest flake evaluation of a NixOS system takes most of a
      # minute on a busy builder. comin evaluates a system itself for the first
      # release of fleet-convergence; for every other one it finds a derivation
      # that the target made before from the same source.
      testSizes.vmTests = lib.genAttrs (lib.attrNames parts) (_: {
        class = "large";
        reason = "in-guest flake evaluations of up to seven NixOS systems, as comin evaluates on a host, and restarts of the machine";
        guestMemoryMiB = 7168;
      });
      vmTests = lib.mapAttrs convergenceTest parts;
    };
}
