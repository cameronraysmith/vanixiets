# Fleet convergence on the host: comin following the branch of signed
# releases, behind fleet-converge-gate. Imported by every NixOS and
# darwin base; acts only where vanixiets.fleetConvergence.enrolled holds, by
# default on the machines in flake.lib.fleetConvergence.enrolled, with the
# settings flake.lib.fleetConvergence.failures judges there. comin's builds
# may only substitute: a path missing from the binary cache fails the build
# instead of compiling on the host, while the host's other builds keep their
# settings.
{
  config,
  inputs,
  lib,
  ...
}:
let
  inherit (config.flake.lib)
    activationOrder
    fleetConvergence
    fleetNix
    nixAwake
    nodeExporterTextfile
    otelCollectorSchema
    ;
  textfileWriter = "fleet-converge-gate";
  inherit (config.flake) modules;

  # What the NixOS and darwin halves share.
  common =
    {
      config,
      options,
      pkgs,
      ...
    }:
    let
      cfg = config.vanixiets.fleetConvergence;
      name = config.networking.hostName;
      gate = lib.getExe pkgs.fleet-converge-gate;
      node = config.services.prometheus.exporters.node;
      # node_exporter's directory for textfiles, from its own flags; null on a
      # host that collects none.
      textfileFlag = lib.findFirst (lib.hasPrefix "${nodeExporterTextfile.flag}=") null node.extraFlags;
      textfileDirectory =
        if node.enable && textfileFlag != null then
          lib.removePrefix "${nodeExporterTextfile.flag}=" textfileFlag
        else
          null;
    in
    {
      options.vanixiets.fleetConvergence = {
        enrolled = lib.mkOption {
          type = lib.types.bool;
          default = lib.elem name fleetConvergence.enrolled;
          defaultText = lib.literalExpression "lib.elem config.networking.hostName flake.lib.fleetConvergence.enrolled";
          internal = true;
          description = "Whether this machine pulls releases from the deploy branch and deploys them with comin.";
        };
        signers = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = fleetConvergence.signers;
          defaultText = lib.literalExpression "flake.lib.fleetConvergence.signers";
          internal = true;
          description = "The SSH public keys whose signatures comin accepts on a release; it accepts no others.";
        };
        health = lib.mkOption {
          type = lib.types.nullOr lib.types.package;
          default = pkgs.fleet-converge-health;
          defaultText = lib.literalExpression "pkgs.fleet-converge-health";
          internal = true;
          description = "fleet-converge-health, run by comin after each deployment; null runs nothing.";
        };
        ntfySend = lib.mkOption {
          type = lib.types.package;
          default = pkgs.ntfy-send;
          defaultText = lib.literalExpression "pkgs.ntfy-send";
          internal = true;
          description = "The ntfy client that sends notifications about convergence.";
        };
        notifyTokenFile = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = config.vanixiets.secrets.ntfy-alerter.files.token.path or null;
          defaultText = lib.literalExpression "the ntfy-alerter token's path, which every collecting host of flake.lib.observabilityHosts has";
          internal = true;
          description = "Path of the ntfy access token for these notifications; the file is readable by root only.";
        };
      };

      config = lib.mkIf cfg.enrolled {
        assertions = [
          {
            assertion = cfg.notifyTokenFile != null;
            message = "fleet-convergence: ${name} is enrolled without the ntfy alerter token; only a collecting host of flake.lib.observabilityHosts has it.";
          }
          {
            assertion =
              textfileDirectory == null
              || lib.elem fleetConvergence.waitingSeries (
                if pkgs.stdenv.hostPlatform.isDarwin then
                  otelCollectorSchema.darwinNodeExporterKeep
                else
                  otelCollectorSchema.nodeExporterKeep
              );
            message = "fleet-convergence: the collector's allow-list of node_exporter series must keep ${fleetConvergence.waitingSeries}, or nobody sees why ${name} waits.";
          }
        ];

        # The gate starts it before it accepts a release.
        vanixiets.fleetDeployWatch.enable = true;

        services.comin = {
          enable = true;
          package = pkgs.comin;
          repositorySubdir = fleetConvergence.source.directory;
          remotes = [
            {
              name = "origin";
              url = fleetConvergence.source.address;
              auth = fleetConvergence.cominAuth;
              branches = {
                main = {
                  name = fleetConvergence.releaseBranch;
                  inherit (fleetConvergence) operation;
                };
                # comin prefers a signed testing head over the main branch;
                # an empty name turns testing off.
                testing.name = "";
              };
            }
          ];
          # comin reads the file once, when it starts. Named by store path, a
          # changed list changes comin's unit or job, for which
          # fleet-converge-signers restarts comin.
          sshAllowedSignersPath = "${config.environment.etc.${fleetConvergence.allowedSignersEtc}.source}";
          deployConfirmer.mode = "manual";
          postBuildCommand = gate;
          postDeploymentCommand = lib.mkIf (cfg.health != null) (lib.getExe cfg.health);
          # comin's default socket lets the `users` group confirm or suspend
          # around the gate; root alone may.
          grpc = {
            unix_socket_mode = fleetConvergence.grpcSocket.mode;
            unix_socket_group = fleetConvergence.grpcSocket.group;
          };
          # comin's default listens on every interface.
          exporter = {
            listen_address = fleetConvergence.exporter.address;
            inherit (fleetConvergence.exporter) port;
          };
        };

        environment.etc = {
          ${fleetConvergence.gateConfigEtc}.text = builtins.toJSON (
            fleetConvergence.gateConfigOf name config.sops.age.keyFile
            // {
              waitingMetric =
                if textfileDirectory == null then null else "${textfileDirectory}/${textfileWriter}.prom";
            }
            // lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
              # Kept where a restart leaves it, unlike /run.
              unsettled = "/var/lib/fleet-converge/unsettled";
              # A home with an agent in the desktop session's domain fails its
              # activation, and with it the system's, without that session.
              sessionUsers = lib.optionals (options ? home-manager) (
                lib.attrNames (
                  lib.filterAttrs (
                    _: home: lib.any (agent: agent.enable && agent.domain == "gui") (lib.attrValues home.launchd.agents)
                  ) config.home-manager.users
                )
              );
            }
          );
          ${fleetConvergence.healthConfigEtc}.text = builtins.toJSON (
            fleetConvergence.healthConfigOf name (
              if pkgs.stdenv.hostPlatform.isDarwin then "darwin" else "nixos"
            )
          );
          ${fleetConvergence.allowedSignersEtc}.text = fleetConvergence.allowedSignersText cfg.signers;
          # Where the rollback watcher and the gate post a convergence
          # outcome.
          ${fleetConvergence.postConfigEtc}.text = builtins.toJSON {
            command = lib.getExe cfg.ntfySend;
            tokenFile = cfg.notifyTokenFile;
            inherit (fleetConvergence) topic;
          };
        };
      };
    };

  noBuilds = ''
    max-jobs = 0
    builders =
  '';

  nixos =
    { config, pkgs, ... }:
    let
      cfg = config.vanixiets.fleetConvergence;
      # What the gate and fleet-converge-health run besides their own tools:
      # comin, the rollback watcher, the deploy record's helper and nix-env.
      gateTools = [
        config.services.comin.package
        pkgs.fleet-deploy-watch
        pkgs.deploy-record-append
        config.nix.package
      ];
    in
    {
      imports = [
        (lib.modules.importApply "${inputs.comin}/nix/module.nix" { self = inputs.comin; })
        modules.nixos.fleet-deploy-watch
        modules.nixos.node-exporter-textfile
        common
      ];

      options.vanixiets.fleetConvergence.memoryMax = lib.mkOption {
        type = lib.types.str;
        default = "4G";
        internal = true;
        description = "MemoryMax of comin's unit, whose largest process is the `nix` evaluating the host; above the documented peak of one host evaluation until the peaks measured on pyrite and cinnabar set it.";
      };

      config = lib.mkIf cfg.enrolled {
        services.nixEvalLock.enable = true;
        vanixiets.nodeExporter.textfileWriters = lib.mkIf config.services.prometheus.exporters.node.enable [
          textfileWriter
        ];
        # Covers the evaluation and its wait for the host evaluation lock.
        services.comin.evalTimeout = 7200;

        # nix-eval-locked queues comin's evaluations behind nixbot's on the
        # host evaluation lock and runs its builds at once.
        systemd.services.comin = {
          path = lib.mkMerge [
            (lib.mkBefore [ pkgs.nix-eval-locked ])
            gateTools
          ];
          # The system derivation forbids substitution, so without the
          # override comin would have to build it.
          environment.NIX_CONFIG = noBuilds + ''
            always-allow-substitutes = true
          '';
          serviceConfig = {
            MemoryMax = cfg.memoryMax;
            # A list, whose element the identity can be computed without.
            Environment = [
              "${fleetConvergence.cominUnitVariable}=${fleetConvergence.cominUnitIdentity config.systemd.services.comin}"
            ];
          };
        };

        # A switch leaves comin running as it started, and comin restarts
        # itself only after one of its own that it records as done. Every
        # switch starts this unit, or restarts it when comin's unit changed;
        # Type=exec keeps the switch from waiting for it, since it waits for
        # the switch.
        systemd.services.fleet-converge-signers = {
          description = "Restart comin when its unit changed";
          wantedBy = [ "multi-user.target" ];
          after = [ "comin.service" ];
          path = [ config.services.comin.package ];
          serviceConfig = {
            Type = "exec";
            ExecStart = "${lib.getExe pkgs.fleet-converge-health.signers} ${fleetConvergence.cominUnitIdentity config.systemd.services.comin}";
          };
        };

        systemd.services.fleet-converge-gate = {
          restartIfChanged = false;
          description = "Decide whether comin may deploy its pending generation";
          path = gateTools;
          serviceConfig = {
            Type = "oneshot";
            ExecStart = lib.getExe pkgs.fleet-converge-gate;
          };
        };
        # The gate itself ends a start at which nothing waits, but every fifth
        # (fleetConvergence.gateConfigOf, `idle`), as on darwin.
        systemd.timers.fleet-converge-gate = {
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnBootSec = "5min";
            OnUnitActiveSec = "1min";
            AccuracySec = "5s";
          };
        };
      };
    };

  darwin =
    { config, pkgs, ... }:
    let
      cfg = config.vanixiets.fleetConvergence;
      cominLabel = config.launchd.daemons.comin.serviceConfig.Label;
      cominPlist = "/Library/LaunchDaemons/${cominLabel}.plist";
      identity = fleetConvergence.cominJobIdentity config.launchd.daemons.comin environment;
      environment = {
        PATH = path;
        NIX_CONFIG = noBuilds;
      };
      # First the `nix` comin evaluates and downloads a release with, which
      # keeps the Mac awake, and the other programs of Nix. Then what the gate
      # runs: comin, the rollback watcher, the deploy record's helper, and from
      # the system ioreg, pmset, sysctl and vm_stat.
      path =
        lib.makeBinPath [
          (nixAwake pkgs)
          (fleetNix pkgs)
          pkgs.git
          pkgs.openssh
          config.services.comin.package
          pkgs.fleet-deploy-watch
          pkgs.deploy-record-append
        ]
        + ":/usr/bin:/bin:/usr/sbin:/sbin";
    in
    {
      imports = [
        (lib.modules.importApply "${inputs.comin}/nix/darwin-module.nix" { self = inputs.comin; })
        modules.darwin.fleet-deploy-watch
        common
      ];

      config = lib.mkIf cfg.enrolled {
        launchd.daemons.comin.serviceConfig.EnvironmentVariables = lib.mkForce (
          environment // { ${fleetConvergence.cominUnitVariable} = identity; }
        );

        # comin runs the activation as its child, and launchd ends a job's
        # children with the job. nix-darwin unloads a changed job, so comin's
        # is installed and left running, and fleet-converge-signers loads it
        # anew. A shell function stands in for launchctl in nix-darwin's text;
        # the assertion fails when that text calls it in another form.
        system.activationScripts.launchd.text = lib.mkMerge [
          (lib.mkOrder activationOrder.launchd.cominStays ''
            launchctl() {
              if [[ ''${!#} == ${cominPlist} ]] && command launchctl print system/${cominLabel} &>/dev/null; then
                echo "${cominLabel} stays loaded; fleet-converge-signers reloads it once no deployment is running" >&2
                return 0
              fi
              command launchctl "$@"
            }
          '')
          (lib.mkOrder activationOrder.launchd.cominStaysEnd "unset -f launchctl")
        ];
        assertions = [
          {
            assertion =
              let
                inherit (config.system.activationScripts.launchd) text;
              in
              lib.all (call: lib.hasInfix call text) [
                "\n    launchctl unload '${cominPlist}' || true\n"
                "\n  launchctl load -w '${cominPlist}'\n"
              ]
              && !lib.hasInfix "/launchctl" text;
            message = "fleet-convergence: nix-darwin's activation script reloads comin's launchd job with commands that this module does not intercept, so a release that changes the job would stop its own activation";
          }
        ];

        # Its command changes with comin's job, so nix-darwin starts it anew.
        launchd.daemons.fleet-converge-signers = {
          command = "${lib.getExe pkgs.fleet-converge-health.signers} ${identity}";
          serviceConfig = {
            RunAtLoad = true;
            EnvironmentVariables.PATH = path;
            StandardOutPath = "/var/log/fleet-converge-signers.log";
            StandardErrorPath = "/var/log/fleet-converge-signers.log";
          };
        };

        launchd.daemons.fleet-converge-gate = {
          command = lib.getExe pkgs.fleet-converge-gate;
          serviceConfig = {
            # launchd has one interval for a job; the gate itself ends a start
            # at which nothing waits, but every fifth.
            StartInterval = 60;
            EnvironmentVariables.PATH = path;
            StandardErrorPath = "/var/log/fleet-converge-gate.log";
          };
        };
      };
    };
in
{
  flake.modules.nixos.fleet-convergence = nixos;
  flake.modules.darwin.fleet-convergence = darwin;
}
