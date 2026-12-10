# Links vanixiets.tern.carlyDir into a clone's carly/ and commits the clone's
# carly/ and its to-do queue every 15 minutes, where the host is a viewer and
# carlyDir is known. Activation makes both links itself and never fails or
# moves anything: backupFileExtension would move a real directory aside while
# Tern keeps writing into the moved copy, so it warns and leaves one in place.
{ config, ... }:
let
  ternCarlyModule = config.flake.modules.homeManager.tern-carly;
in
{
  flake.attachmentFieldParts.primary = primary: if primary then [ ternCarlyModule ] else [ ];

  flake.modules.homeManager.tern-carly =
    {
      config,
      lib,
      pkgs,
      flake,
      osConfig ? null,
      ...
    }:
    let
      cfg = config.vanixiets.ternCarly;
      host = osConfig.networking.hostName;
      viewer = osConfig != null && (flake.lib.tern.hosts.${host}.viewer or false);
      carlyDir = config.vanixiets.tern.carlyDir;
      active = cfg.enable && cfg.repository != null && viewer && carlyDir != null;
      home = config.home.homeDirectory;
      repository = "${home}/${cfg.repository}";
      inherit (pkgs.stdenv.hostPlatform) isDarwin isLinux;
      coreutils = "${pkgs.coreutils}/bin";
      sync = [
        (lib.getExe pkgs.carly-memory-sync)
        repository
        host
      ];
      insideHome = carlyDir != null && lib.hasPrefix "${home}/" carlyDir;
    in
    {
      options.vanixiets.ternCarly = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Whether a viewer host's primary home links Carly's data directory into the clone at `repository` and commits that clone's carly/ (Carly's memory) and logs/todo/ every 15 minutes.";
        };
        repository = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          example = "projects/notes";
          description = "The clone holding carly/ and logs/todo/, relative to the home directory; required when `enable` is true.";
        };
      };

      config = lib.mkMerge [
        {
          assertions = [
            {
              assertion = !cfg.enable || cfg.repository != null;
              message = "tern-carly: vanixiets.ternCarly.enable is true but vanixiets.ternCarly.repository is unset; set it to the clone's path relative to the home directory.";
            }
          ];
        }
        (lib.mkIf active {
          assertions = [
            {
              assertion = insideHome;
              message = "tern-carly: vanixiets.tern.carlyDir is ${carlyDir}, outside ${home}; the carly link is made only inside the home directory.";
            }
          ];

          # Activation, not home.file, makes both links: carly/memory's target
          # differs per host, and nothing is linked before the clone exists.
          home.activation.ternCarlyLinks = lib.mkIf insideHome (
            lib.hm.dag.entryAfter [ "writeBoundary" ] ''
              ternCarlyRepository=${lib.escapeShellArg repository}
              ternCarlyDir=${lib.escapeShellArg carlyDir}
              if [[ ! -e $ternCarlyRepository/.git ]]; then
                warnEcho "tern-carly: $ternCarlyRepository is not a git clone; no carly link is made until it is cloned"
              else
                ternCarlyClone=$ternCarlyRepository/carly
                if [[ -L $ternCarlyDir && $(${coreutils}/readlink "$ternCarlyDir") == "$ternCarlyClone" ]]; then
                  :
                elif [[ -e $ternCarlyDir || -L $ternCarlyDir ]]; then
                  warnEcho "tern-carly: $ternCarlyDir is a real directory or file, or a link elsewhere; left unchanged"
                  warnEcho "tern-carly: quit Tern, copy its files into $ternCarlyClone, move $ternCarlyDir aside, then activate again"
                else
                  run ${coreutils}/mkdir -p "$(${coreutils}/dirname "$ternCarlyDir")"
                  run ${coreutils}/ln -s "$ternCarlyClone" "$ternCarlyDir"
                fi

                ternCarlyMemory=$ternCarlyClone/memory
                ternCarlyTarget=hosts/${lib.escapeShellArg host}/memory
                run ${coreutils}/mkdir -p "$ternCarlyClone/$ternCarlyTarget"
                if [[ -L $ternCarlyMemory && $(${coreutils}/readlink "$ternCarlyMemory") == "$ternCarlyTarget" ]]; then
                  :
                elif [[ -e $ternCarlyMemory || -L $ternCarlyMemory ]]; then
                  warnEcho "tern-carly: $ternCarlyMemory exists and is not a link to $ternCarlyTarget; left unchanged"
                else
                  run ${coreutils}/ln -s "$ternCarlyTarget" "$ternCarlyMemory"
                fi
              fi
            ''
          );

          launchd.agents.carly-memory-sync = lib.mkIf isDarwin {
            enable = true;
            domain = "user";
            config = {
              ProgramArguments = sync;
              StartInterval = 900;
              RunAtLoad = false;
              ProcessType = "Background";
              LowPriorityIO = true;
              EnvironmentVariables.HOME = home;
              StandardOutPath = "${home}/Library/Logs/carly-memory-sync.log";
              StandardErrorPath = "${home}/Library/Logs/carly-memory-sync.log";
            };
          };

          systemd.user = lib.mkIf isLinux {
            services.carly-memory-sync = {
              Unit.Description = "Commit Carly's memory and logs/todo/ in the local clone";
              Service = {
                Type = "oneshot";
                ExecStart = lib.escapeShellArgs sync;
                Nice = 19;
                IOSchedulingClass = "idle";
              };
            };
            timers.carly-memory-sync = {
              Unit.Description = "Commit Carly's memory and logs/todo/ in the local clone";
              Timer = {
                OnBootSec = "5min";
                OnUnitActiveSec = "15min";
              };
              Install.WantedBy = [ "timers.target" ];
            };
          };
        })
      ];
    };
}
