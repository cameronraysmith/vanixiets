{ config, inputs, ... }:
let
  flakeConfig = config;
in
{
  flake.modules.darwin.omnigent-host =
    {
      config,
      lib,
      pkgs,
      options,
      ...
    }:
    let
      cfg = config.services.omnigent-host;
      userHome = config.users.users.${cfg.user}.home;
      logDirectory = "${userHome}/.omnigent/logs/host";
      explicitPath =
        lib.makeBinPath (inputs.self.lib.omnigentRuntimePackages pkgs ++ cfg.extraPackages)
        + ":/usr/bin:/bin:/usr/sbin:/sbin";
      workers = cfg.workers;
      enabledWorkers = lib.filterAttrs (_: worker: worker.enable) workers;
      account = worker: config.users.users.${worker.user};
      homeFor = worker: toString (account worker).home;
      keychains = lib.filterAttrs (_: worker: worker.keychainEnable) workers;
      keychainGenerator = worker: "${worker.user}-keychain";
      keychainPassword = worker: config.vanixiets.secrets.${keychainGenerator worker}.files.password.path;
      keychainHelpers = lib.mapAttrs (
        _: worker:
        let
          policy = pkgs.writeText "omnigent-keychain-policy.json" (
            builtins.toJSON {
              inherit (worker) user;
              home = homeFor worker;
              passwordFile = keychainPassword worker;
            }
          );
        in
        pkgs.writeShellScriptBin "omnigent-worker-keychain" ''
          exec ${lib.getExe pkgs.python3} ${../home/ai/omnigent/keychain.py} ${policy}
        ''
      ) keychains;
      # The worker's own private group, by its primary gid. Membership-derived
      # groups (groupsFor) sort by name, so a shared group such as _ghq would
      # otherwise sort first and become the group of the worker's secrets.
      primaryGroup =
        worker:
        lib.findFirst (name: config.users.groups.${name}.gid == (account worker).gid)
          (throw "Omnigent worker ${worker.user}: no declared group carries its primary gid")
          (lib.attrNames config.users.groups);
      groupsFor =
        worker:
        lib.attrNames (
          lib.filterAttrs (
            _: group: group.gid == (account worker).gid || lib.elem worker.user group.members
          ) config.users.groups
        );
      deliveries = lib.mapAttrs (
        _: worker:
        flakeConfig.flake.lib.mkOmnigentWorkerCredentials {
          inherit pkgs worker;
          osConfig = config;
          home = homeFor worker;
          group = primaryGroup worker;
          serverUrl = cfg.serverUrl;
        }
      ) workers;
      credentialDeliveries = lib.filterAttrs (
        name: delivery: delivery.enabled || workers.${name}.keychainEnable
      ) deliveries;
      receiptPolicies = lib.mapAttrs (
        name: delivery:
        delivery.policy
        // {
          requiredFiles =
            delivery.policy.requiredFiles
            ++ lib.optional workers.${name}.keychainEnable (keychainPassword workers.${name});
        }
      ) credentialDeliveries;
      receiptPolicyFiles = lib.mapAttrs (
        _: policy: pkgs.writeText "omnigent-receipt-policy.json" (builtins.toJSON policy)
      ) receiptPolicies;
      deliveryState = "/var/run/omnigent-worker-credentials";
      deliveryDeclaration = pkgs.writeText "omnigent-credential-delivery.json" (
        builtins.toJSON {
          workers = lib.mapAttrsToList (name: delivery: {
            user = workers.${name}.user;
            files = receiptPolicies.${name}.requiredFiles;
          }) credentialDeliveries;
        }
      );
      receiptReadiness = name: ''
        ${lib.getExe pkgs.python3} ${../home/ai/omnigent/delivery.py} ready ${deliveryState} ${receiptPolicyFiles.${name}} ${config.system.build.sops-nix-manifest}
        ${deliveries.${name}.readiness}
      '';
      matchesUser =
        worker: entry:
        entry == "*"
        || entry == worker.user
        || (lib.hasPrefix "@" entry && lib.elem (lib.removePrefix "@" entry) (groupsFor worker));
      reservedEnvironment = flakeConfig.flake.lib.omnigentReservedEnvironment { isDarwin = true; };
      workerHomes = lib.mapAttrs (
        name: worker:
        inputs.home-manager.lib.homeManagerConfiguration {
          inherit pkgs;
          # The worker aspect sets the home's own (restricted) `flake`.
          extraSpecialArgs.osConfig = null;
          modules = [
            flakeConfig.flake.modules.homeManager.omnigent-worker
            flakeConfig.flake.modules.homeManager.package-order
            deliveries.${name}.homeModule
            flakeConfig.flake.lib.sourceContextObligations.homeModule
            { vcs.author = flakeConfig.flake.lib.vcsAuthor flakeConfig.flake.users.${worker.owner}.meta; }
            # The worker home has no osConfig, so it takes the host's flag
            # (set by the otel-collector role from the host's row) and its
            # owner as the person (darwin-agent-session-telemetry design D10).
            {
              agentTelemetry = {
                enable = config.vanixiets.otelCollector.agentTelemetry or false;
                person = worker.owner;
              };
            }
            ({ lib, ... }: {
              home = {
                username = worker.user;
                uid = (account worker).uid;
                homeDirectory = homeFor worker;
                stateVersion = lib.mkDefault "25.11";
                activation.omnigentWorkspace = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
                  run ${pkgs.coreutils}/bin/install -d -m 0700 ${lib.escapeShellArg worker.workspaceRoot}
                '';
                activation.omnigentCredentialReadiness = lib.mkIf (builtins.hasAttr name credentialDeliveries) (
                  lib.hm.dag.entryBefore [ "writeBoundary" ] (receiptReadiness name)
                );
                activation.omnigentKeychain = lib.mkIf worker.keychainEnable (
                  lib.hm.dag.entryBetween [ "writeBoundary" ] [ "omnigentCredentialReadiness" ] ''
                    run ${lib.getExe keychainHelpers.${name}}
                  ''
                );
                packages = lib.optional worker.keychainEnable keychainHelpers.${name};
              };
              programs.omnigent = {
                package = cfg.package;
                settings.host.name = worker.hostName;
              };
              programs.direnv.config.whitelist.prefix = lib.mkIf worker.autoApproveDirenv [
                worker.workspaceRoot
              ];
              # HM otherwise performs LaunchAgent reconciliation even with launchd.enable=false.
              launchd.enable = false;
              home.activation.setupLaunchAgents = lib.mkForce (lib.hm.dag.entryAfter [ "writeBoundary" ] "");
              targets.darwin.copyApps.enable = false;
              targets.darwin.linkApps.enable = false;
            })
          ]
          ++ lib.optional (
            (config.services ? shared-reference-tree)
            && lib.elem worker.user config.services.shared-reference-tree.participants
          ) { programs.ghq-shared.root = config.services.shared-reference-tree.root; }
          ++ worker.extraHomeModules;
        }
      ) workers;
      workerEnvironment =
        name: worker:
        worker.environment
        // {
          HOME = homeFor worker;
          USER = worker.user;
          LOGNAME = worker.user;
          SHELL = "${pkgs.bash}/bin/bash";
          XDG_CONFIG_HOME = "${homeFor worker}/.config";
          XDG_CACHE_HOME = "${homeFor worker}/.cache";
          XDG_DATA_HOME = "${homeFor worker}/.local/share";
          XDG_STATE_HOME = "${homeFor worker}/.local/state";
          PATH =
            (inputs.self.lib.omnigentWorkerPath {
              inherit pkgs;
              home = workerHomes.${name}.config;
              inherit (worker) extraPackages;
            })
            + ":/usr/bin:/bin:/usr/sbin:/sbin";
        };
      prepareHome = pkgs.writeShellScript "omnigent-prepare-darwin-home" ''
        set -eu
        user="$1" uid="$2" gid="$3" home="$4"
        test "$(${pkgs.coreutils}/bin/id -u "$user")" = "$uid"
        test "$(${pkgs.coreutils}/bin/id -g "$user")" = "$gid"
        for directory in "$home" "$home/.omnigent" "$home/.omnigent/logs" "$home/.omnigent/logs/host"; do
          test ! -L "$directory"
          if test -e "$directory"; then
            test -d "$directory"
            test "$(${pkgs.coreutils}/bin/stat -c %u "$directory")" = "$uid"
            ${pkgs.coreutils}/bin/chmod 0700 "$directory"
          else
            ${pkgs.coreutils}/bin/install -d -m 0700 -o "$uid" -g "$gid" "$directory"
          fi
        done
      '';
      launcher =
        name: worker:
        pkgs.writeShellScript "omnigent-${name}-start" ''
          set -eu
          umask 077
          unset SSH_AUTH_SOCK SSH_AGENT_PID ATOMIC_CODING_AGENT_DIR OMP_CODING_AGENT_DIR
          test "$(${pkgs.coreutils}/bin/id -u)" = "$(${pkgs.coreutils}/bin/id -u ${lib.escapeShellArg worker.user})"
          for directory in "$HOME" "$HOME/.omnigent" "$HOME/.omnigent/logs" "$HOME/.omnigent/logs/host"; do
            test ! -L "$directory"
            test "$(${pkgs.coreutils}/bin/stat -c %u "$directory")" = "$(${pkgs.coreutils}/bin/id -u)"
            test "$(${pkgs.coreutils}/bin/stat -c %a "$directory")" = 700
          done
          ${lib.optionalString (builtins.hasAttr name credentialDeliveries) (receiptReadiness name)}
          ${workerHomes.${name}.activationPackage}/activate
          ${
            # launchd has no ordering, so where the agent-session daemon runs
            # the worker waits, bounded, for its receiver before the host emits
            # startup telemetry (darwin-agent-session-telemetry task 15.5).
            lib.optionalString (config.vanixiets.otelCollector.agentTelemetry or false) (
              toString (flakeConfig.flake.lib.agentSessionReceiverWait pkgs)
            )
          }
          exec ${
            lib.escapeShellArgs [
              (lib.getExe cfg.package)
              "host"
              "--server"
              cfg.serverUrl
            ]
          }
        '';
    in
    {
      imports = [
        flakeConfig.flake.modules.darwin.omnigent-worker-options
        flakeConfig.flake.modules.darwin.secrets
      ];
      options.services.omnigent-host.workers = lib.mkOption {
        type = lib.types.attrsOf (
          lib.types.submodule {
            options.keychainEnable = lib.mkEnableOption "a private, automatically unlocked Darwin worker Keychain";
          }
        );
      };
      options.sops.package = lib.mkOption {
        apply =
          original:
          if credentialDeliveries == { } then
            original
          else
            pkgs.writeShellScriptBin "sops-install-secrets" ''
              exec ${lib.getExe pkgs.python3} ${../home/ai/omnigent/delivery.py} install ${deliveryState} ${deliveryDeclaration} ${original}/bin/sops-install-secrets "$@"
            '';
      };
      options.services.omnigent-host = {
        enable = lib.mkEnableOption "the foreground Omnigent host";
        package = lib.mkPackageOption pkgs "omnigent" { };
        serverUrl = lib.mkOption {
          type = lib.types.str;
          description = "HTTPS URL of the Omnigent server.";
        };
        user = lib.mkOption {
          type = lib.types.str;
          default = config.system.primaryUser;
          description = "Existing Home Manager account holding runner and vendor credentials.";
        };
        hostName = lib.mkOption {
          type = lib.types.str;
          default = config.networking.hostName;
          description = "Fleet name merged into host.name in ~/.omnigent/config.yaml.";
        };
        extraPackages = lib.mkOption {
          type = lib.types.listOf lib.types.package;
          default = [ ];
          description = "Additional packages on the host and runner PATH.";
        };
        environment = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          default = { };
          description = "Non-secret environment values forwarded to the foreground host.";
        };
        workerHomes = lib.mkOption {
          type = lib.types.attrsOf lib.types.raw;
          internal = true;
          readOnly = true;
          default = lib.mapAttrs (_: home: home.config) workerHomes;
          description = "Each worker's evaluated standalone Home Manager configuration, for checks that read its rendered files (agent-telemetry-emitters).";
        };
      };

      config = lib.mkMerge [
        (lib.mkIf cfg.enable {
          assertions = [
            {
              assertion =
                config.system.primaryUser != null
                && config.system.primaryUser != ""
                && builtins.hasAttr config.system.primaryUser config.users.users;
              message = "Omnigent requires a configured primary user.";
            }
            {
              assertion = cfg.user != "" && builtins.hasAttr cfg.user config.users.users;
              message = "Omnigent requires an existing selected account.";
            }
            {
              assertion =
                builtins.hasAttr cfg.user config.home-manager.users
                && config.home-manager.users.${cfg.user}.home.username == cfg.user
                && config.home-manager.users.${cfg.user}.home.homeDirectory == userHome;
              message = "Omnigent requires a Home Manager user matching the selected account and home.";
            }
          ];

          home-manager.users.${cfg.user} =
            { lib, ... }:
            {
              programs.omnigent = {
                enable = true;
                package = cfg.package;
                settings.host.name = cfg.hostName;
              };

              home.activation.omnigentHostLogDirectory =
                lib.hm.dag.entryBetween
                  [ "setupLaunchAgents" ]
                  [
                    "writeBoundary"
                    "managedConfigs"
                  ]
                  ''
                    run ${pkgs.coreutils}/bin/install -d -m 0700 ${lib.escapeShellArg logDirectory}
                  '';

              launchd.agents.omnigent-host = {
                enable = true;
                domain = "user";
                waitForNixStore = true;
                config = {
                  ProgramArguments = [
                    (lib.getExe cfg.package)
                    "host"
                    "--server"
                    cfg.serverUrl
                  ];
                  EnvironmentVariables = cfg.environment // {
                    HOME = userHome;
                    PATH = explicitPath;
                  };
                  WorkingDirectory = userHome;
                  RunAtLoad = true;
                  KeepAlive.SuccessfulExit = false;
                  ThrottleInterval = 5;
                  ProcessType = "Standard";
                  StandardOutPath = "${logDirectory}/service.log";
                  StandardErrorPath = "${logDirectory}/service.log";
                };
              };
            };
        })
        (lib.mkIf (workers != { }) {
          assertions = [
            {
              assertion =
                lib.length (lib.unique (map (w: w.user) (lib.attrValues workers)))
                == lib.length (lib.attrNames workers);
              message = "Omnigent workers require distinct accounts.";
            }
          ]
          ++ lib.concatMap (delivery: delivery.assertions) (lib.attrValues credentialDeliveries)
          ++ lib.concatLists (
            lib.mapAttrsToList (name: worker: [
              {
                assertion = builtins.match "[a-z0-9][a-z0-9-]*" name != null;
                message = "Omnigent worker ${name}: invalid instance name.";
              }
              {
                assertion =
                  worker.user != "root"
                  && (account worker).name == worker.user
                  && (account worker).uid > 0
                  && worker.user != config.system.primaryUser
                  && lib.elem worker.user config.users.knownUsers
                  && lib.all (other: other.name == worker.user || other.uid != (account worker).uid) (
                    lib.attrValues config.users.users
                  );
                message = "Omnigent worker ${name}: requires a dedicated non-root managed account.";
              }
              {
                assertion =
                  (account worker).createHome
                  && (account worker).home != null
                  && lib.hasPrefix "/" (homeFor worker)
                  && homeFor worker != "/"
                  && homeFor worker != "/var/empty"
                  && lib.all (part: part != ".." && part != ".") (lib.splitString "/" (homeFor worker))
                  && lib.all (other: other.name == worker.user || other.home != (account worker).home) (
                    lib.attrValues config.users.users
                  )
                  && lib.hasPrefix "${homeFor worker}/" worker.workspaceRoot
                  && lib.all (part: part != ".." && part != ".") (lib.splitString "/" worker.workspaceRoot);
                message = "Omnigent worker ${name}: requires a distinct home and home-local workspace.";
              }
              {
                assertion =
                  !lib.elem (account worker).gid [
                    0
                    80
                  ]
                  && lib.intersectLists [ "root" "wheel" "admin" "sudo" "nixbld" "docker" ] (groupsFor worker) == [ ];
                message = "Omnigent worker ${name}: administrative groups are prohibited.";
              }
              {
                assertion = !lib.any (matchesUser worker) config.nix.settings.trusted-users;
                message = "Omnigent worker ${name}: Nix trusted-user authority is prohibited.";
              }
              {
                assertion = lib.any (matchesUser worker) config.nix.settings.allowed-users;
                message = "Omnigent worker ${name}: ordinary Nix daemon access is required.";
              }
              {
                assertion = lib.all (key: !reservedEnvironment key) (lib.attrNames worker.environment);
                message = "Omnigent worker ${name}: environment cannot override identity, state or authority selectors.";
              }
              {
                assertion = !(builtins.hasAttr worker.user (config.home-manager.users or { }));
                message = "Omnigent worker ${name}: standalone Home Manager must be the only activation owner.";
              }
              {
                assertion = lib.all (agent: !agent.enable) (
                  lib.attrValues workerHomes.${name}.config.launchd.agents
                );
                message = "Omnigent worker ${name}: worker Home Manager must not require a user launchd domain.";
              }
              {
                assertion =
                  !workerHomes.${name}.config.targets.darwin.copyApps.enable
                  && !workerHomes.${name}.config.targets.darwin.linkApps.enable;
                message = "Omnigent worker ${name}: worker Home Manager must not require desktop application activation.";
              }
              {
                assertion =
                  workerHomes.${name}.config.programs.omnigent.workerCredentials
                  == (if deliveries.${name}.enabled then deliveries.${name}.policy else null);
                message = "Omnigent worker ${name}: Home Manager credential paths must match the host adapter's allow-list.";
              }
              {
                assertion =
                  let
                    sharing = config.services.shared-reference-tree;
                    home = workerHomes.${name}.config;
                    participant = lib.elem worker.user sharing.participants;
                  in
                  !(config.services ? shared-reference-tree)
                  || (
                    (
                      !participant
                      || (
                        home.programs.ghq-shared.root == sharing.root
                        && (home.programs.git.settings.safe.bareRepository or null) == "explicit"
                        && flakeConfig.flake.lib.sharedReferenceTreeRefusesTransport sharing.rootForms home
                      )
                    )
                    && flakeConfig.flake.lib.sharedReferenceTreeSafeDirectoriesConform {
                      roots = sharing.rootForms;
                      inherit participant;
                    } (lib.toList (home.programs.git.settings.safe.directory or [ ]))
                  );
                message = "Omnigent worker ${name}: a shared-reference-tree participant must read ${
                  config.services.shared-reference-tree.root or "the shared root"
                } with safe.directory exactly that root's /* and safe.bareRepository explicit, its git refusing every transport there (protocol.allow never under each gitdir: form, no protocol.<name>.allow), and no worker's safe.directory may be * or enclose it.";
              }
            ]) workers
          );
          environment.etc = lib.mapAttrs' (
            name: _:
            lib.nameValuePair "omnigent/workers/${name}" {
              source = workerHomes.${name}.activationPackage;
            }
          ) workers;
          # launchd opens log files before invoking the worker's unprivileged launcher.
          system.activationScripts.launchd.text =
            lib.mkOrder flakeConfig.flake.lib.activationOrder.launchd.omnigentHost
              (
                lib.concatStringsSep "\n" (
                  lib.mapAttrsToList (
                    _: worker:
                    lib.escapeShellArgs [
                      "/usr/bin/sudo"
                      "-u"
                      worker.user
                      "--set-home"
                      "--"
                      (toString prepareHome)
                      worker.user
                      (toString (account worker).uid)
                      (toString (account worker).gid)
                      (homeFor worker)
                    ]
                  ) workers
                )
                + lib.optionalString (credentialDeliveries != { }) (
                  "\n" + config.launchd.daemons.sops-install-secrets.command + " || exit 1\n"
                )
              );
          launchd.daemons = lib.mapAttrs' (
            name: worker:
            lib.nameValuePair "omnigent-host-${name}" {
              command = launcher name worker;
              environment = workerEnvironment name worker;
              serviceConfig = {
                UserName = worker.user;
                SessionCreate = lib.mkIf worker.keychainEnable true;
                WorkingDirectory = homeFor worker;
                Umask = 63;
                RunAtLoad = true;
                KeepAlive.SuccessfulExit = false;
                ThrottleInterval = 5;
                ProcessType = "Standard";
                StandardOutPath = "${homeFor worker}/.omnigent/logs/host/service.log";
                StandardErrorPath = "${homeFor worker}/.omnigent/logs/host/service.log";
              };
            }
          ) enabledWorkers;
        })
        (lib.mkIf (credentialDeliveries != { }) {
          vanixiets.secrets = lib.mkMerge (
            map (delivery: delivery.generators) (lib.attrValues credentialDeliveries)
            ++ [
              (lib.mapAttrs' (
                _: worker:
                lib.nameValuePair (keychainGenerator worker) {
                  share = false;
                  files.password = {
                    secret = true;
                    neededFor = "services";
                    owner = worker.user;
                    group = primaryGroup worker;
                    mode = "0400";
                  };
                  runtimeInputs = [ pkgs.openssl ];
                  script = ''openssl rand -hex 32 > "$out/password"'';
                }
              ) keychains)
            ]
          );
        })
        (lib.optionalAttrs (options ? sops.templates) (
          lib.mkIf (credentialDeliveries != { }) {
            sops.templates = lib.mkMerge (
              map (delivery: delivery.templates) (lib.attrValues credentialDeliveries)
            );
          }
        ))
      ];
    };

  flake.secretRotation.secrets."vars:omnigent-cameron-keychain" = {
    origin = "generated";
    place = "clan";
    procedure = "event-only";
    class = "data-key";
  };
}
