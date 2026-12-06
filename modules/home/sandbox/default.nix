# Home configuration for a hosted agent sandbox: a container with no systemd
# user manager, no /run/user/<uid>, only the C.UTF-8 locale, and a shell setup
# the host owns. Imported by every profile that runs in one (`claude-sandbox`
# for Claude Code cloud sessions, `antigravity` for Antigravity remote
# environments), which also import `base-sops`, whose sops-nix module and
# `sopsInstallWithoutSystemd` option this sets.
{ ... }:
{
  flake.modules.homeManager.sandbox =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (config.vanixiets.sandbox) sopsDir;

      installScript = config.launchd.agents.sops-nix.config.Program;
      sopsEnvironment = lib.concatStringsSep " " (
        lib.mapAttrsToList (name: value: "'${name}=${value}'") config.sops.environment
      );
    in
    {
      key = "vanixiets/sandbox-home-module";

      options.vanixiets.sandbox.userServiceManager = lib.mkOption {
        type = lib.types.bool;
        description = ''
          Whether the account has any per-user service manager: a systemd
          user manager on Linux or launchd's per-user domain on a Mac, so it
          is not a statement about systemd alone. False here by default,
          because a hosted agent sandbox runs none; a profile whose platform
          runs one sets it true in its own home. Parts that start a user
          service, timer or socket read it as
          `config.vanixiets.sandbox.userServiceManager or true` and start
          none where it is false, so a home without `sandbox` keeps them.
        '';
      };

      options.vanixiets.sandbox.sopsDir = lib.mkOption {
        type = lib.types.str;
        example = "/dev/shm/claude-sandbox-sops";
        description = ''
          Directory on tmpfs holding the age key and every decrypted secret, so
          neither is ever in $HOME and so never in the sandbox's image or
          snapshot. The sandbox has no /run/user/<uid>, and /dev/shm is the
          writable tmpfs it does have. sops-install-secrets writes decrypted
          files under the mount point and only symlinks them from the paths
          consumers name, so the symlinks left in $HOME carry no plaintext and
          do not exist until an install runs.
        '';
      };

      options.vanixiets.sandbox.workspaceDirectory = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "/home/user";
        description = ''
          Directory the sandbox platform clones a session's repositories into,
          when that differs from $HOME. Claude Code cloud sessions run as root
          with HOME=/root, start their setup step in /home/user and clone each
          attached repository to /home/user/<repo> (measured 2026-11-21, CAM-118
          sessions 1 and 4); /home/user is not the home of the account the
          session runs as. Null where the platform has no separate workspace.
        '';
      };

      options.vanixiets.sandbox.bootstrapReport = {
        enable = lib.mkEnableOption ''
          a bootstrap report written at the end of every activation: the
          generation, the time, its closure size and what it delivered, as
          `report.json` (replaced) and one line of `run.log` (appended) under
          `directory`. For a sandbox whose setup step activates as root and
          whose controller reads the report back; the directory must be
          writable by the activating user
        '';
        directory = lib.mkOption {
          type = lib.types.str;
          default = "/var/log/claude-sandbox-bootstrap";
          description = "Directory holding `report.json` and `run.log`.";
        };
      };

      config = {
        # Whitelisted fields only: store paths, names, counts and the time; no
        # environment, no file content. Never fails the activation, and only
        # ever touches its own two files, so a second activation of the same
        # generation changes nothing else (R11).
        home.activation.vanixietsBootstrapReport =
          lib.mkIf config.vanixiets.sandbox.bootstrapReport.enable
            (
              lib.hm.dag.entryAfter
                [
                  "writeBoundary"
                  "linkGeneration"
                  "installPackages"
                  "sopsInstallWithoutSystemd"
                ]
                ''
                  vanixietsBootstrapReport() {
                    local dir=${lib.escapeShellArg config.vanixiets.sandbox.bootstrapReport.directory}
                    local files="$newGenPath/home-files" closure=null
                    mkdir -p "$dir" || return 1
                    if command -v nix-store >/dev/null; then
                      closure=$(nix-store --query --requisites "$newGenPath" \
                        | ${pkgs.findutils}/bin/xargs nix-store --query --size \
                        | ${pkgs.gawk}/bin/awk '{ s += $1 } END { print s + 0 }') || closure=null
                    fi
                    ${lib.getExe pkgs.jq} -n \
                      --arg time "$(date -u +%FT%TZ)" \
                      --arg generation "$newGenPath" \
                      --argjson closure_bytes "$closure" \
                      --argjson home_files "$(${pkgs.findutils}/bin/find "$files/" -mindepth 1 -maxdepth 2 -printf '%P\n' | sort | ${lib.getExe pkgs.jq} -R . | ${lib.getExe pkgs.jq} -s -c .)" \
                      --argjson skills "$(${pkgs.findutils}/bin/find "$files/.claude/skills" -mindepth 1 -maxdepth 1 2>/dev/null | wc -l)" \
                      --argjson bin "$(${pkgs.findutils}/bin/find "$newGenPath/home-path/bin" -mindepth 1 -maxdepth 1 -printf '%f\n' | sort | ${lib.getExe pkgs.jq} -R . | ${lib.getExe pkgs.jq} -s -c .)" \
                      '{time: $time, generation: $generation, closure_bytes: $closure_bytes,
                        activated: {home_files: $home_files, skills: $skills, bin: $bin}}' \
                      >"$dir/report.json.tmp" || return 1
                    mv "$dir/report.json.tmp" "$dir/report.json" || return 1
                    printf '%s activated generation=%s closure_bytes=%s\n' \
                      "$(date -u +%FT%TZ)" "$newGenPath" "$closure" >>"$dir/run.log"
                  }
                  if [[ -v DRY_RUN ]]; then
                    verboseEcho "Would write the bootstrap report"
                  else
                    vanixietsBootstrapReport || warnEcho "Could not write the bootstrap report"
                  fi
                  unset -f vanixietsBootstrapReport
                ''
            );

        # The host owns ~/.bashrc and ~/.bash_profile and may rewrite them at
        # session start, and agent shells are non-interactive, so home-manager's
        # bash configuration is unreachable here and only collides with them.
        programs.bash.enable = lib.mkForce false;

        vanixiets.sandbox.userServiceManager = lib.mkDefault false;

        # The sandbox image ships only the C.UTF-8 locale, so core's en_US.UTF-8
        # would make every shell warn from hm-session-vars.sh.
        home.sessionVariables = {
          LANG = lib.mkForce "C.UTF-8";
          LC_ALL = lib.mkForce "C.UTF-8";
          LC_CTYPE = lib.mkForce "C.UTF-8";
        };

        # Agent shells reach no systemd user manager, so sops-nix's user unit
        # never starts there and secrets are installed directly. A snapshot build
        # may run under one, with no key, and the same option keeps that
        # activation from failing on the unit.
        sopsInstallWithoutSystemd.enable = true;

        sops = {
          age.keyFile = lib.mkForce "${sopsDir}/age/keys.txt";

          # sops-install-secrets resolves the runtime directory before it inspects
          # any path, and on linux that is $XDG_RUNTIME_DIR with no fallback
          # (pkgs/sops-install-secrets/linux.go:14-20, main.go:1331-1336), so in a
          # sandbox that sets none it fails whatever the paths are. Pointing it at
          # the tmpfs directory both sets it and makes defaultSecretsMountPoint's
          # own default, %r/secrets.d, resolve there, so no path override is needed
          # to keep decrypted files off disk.
          environment.XDG_RUNTIME_DIR = sopsDir;
        };

        # Sourced at session start by whatever hook the sandbox's host offers
        # (see the profile importing this). A profile activated with no secret,
        # as a snapshot build is, still owes the install, and this is where it
        # happens. A profile declaring no secret has nothing to install, and
        # sops-nix then builds no install script.
        xdg.configFile."vanixiets/session-env.sh" = lib.mkIf (config.sops.secrets != { }) {
          text = ''
            # Generated by home-manager. A host may source it into every exec
            # shell, under `set -a`, so it sets no shell options, installs no
            # traps in the caller, changes no directory, never exits, and prints
            # nothing unless something actually went wrong.

            if [ -r /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh ]; then
              . /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
            fi
            # Absent until home-manager has installed a generation, which is why this
            # is guarded rather than assumed.
            if [ -r "$HOME/.nix-profile/etc/profile.d/hm-session-vars.sh" ]; then
              . "$HOME/.nix-profile/etc/profile.d/hm-session-vars.sh"
            fi

            __vanixiets_install_sops_secrets() {
              local dir=${sopsDir}
              local stamp=${sopsDir}/session-install.stamp
              local lock=${sopsDir}/session-install.lock
              local log=${sopsDir}/session-install.log
              # shellcheck disable=SC1007  # these are empty initializers
              local status= stamped= now= mtime= rc=0

              # Fast path, taken before any fork: the stamp records the key bytes this
              # hook last acted on and whether that attempt succeeded. Comparing raw
              # bytes rather than a hash keeps this to a stat, a read and a string
              # compare, which matters because this runs before every tool call; it
              # also keeps normalization solely in seed-age-key, so the two cannot
              # disagree about whether a key changed.
              if [ -r "$stamp" ]; then
                { read -r status; IFS= read -r -d "" stamped; } < "$stamp" || true
                if [ "$stamped" = "$SOPS_AGE_KEY" ]; then
                  if [ "$status" = ok ]; then
                    unset -v status stamped
                    return 0
                  fi
                  # A failure is retried, but at most once a minute, so a broken key
                  # or a broken sops file cannot make every tool call pay for an
                  # install attempt. EPOCHSECONDS is a bash builtin; date is the
                  # fallback and only ever runs on this path.
                  now=''${EPOCHSECONDS:-$(${pkgs.coreutils}/bin/date +%s)}
                  mtime=$(${pkgs.coreutils}/bin/stat -c %Y "$stamp" 2>/dev/null || echo 0)
                  if [ $((now - mtime)) -lt 60 ]; then
                    unset -v status stamped now mtime
                    return 0
                  fi
                fi
              fi
              # `set -a` exports every live variable into a forked child, so the
              # superseded key must not still be in scope when the install runs.
              unset -v status stamped now mtime

              # /dev/shm is world-writable and sticky, so the directory is created
              # rather than adopted, and an existing one is used only when this user
              # owns it and it is not a symlink.
              if [ -L "$dir" ]; then
                printf 'sops: %s is a symlink; refusing to use it\n' "$dir" >&2
                return 1
              elif [ -d "$dir" ]; then
                if [ ! -O "$dir" ]; then
                  printf 'sops: %s is not owned by this user; refusing to use it\n' "$dir" >&2
                  return 1
                fi
                # An adopted directory is tightened rather than trusted: it may
                # predate this hook at a looser mode, and the age key is about to be
                # written into it. Only reached on the miss path.
                chmod 700 "$dir" 2>/dev/null || true
              elif ! mkdir -m 0700 "$dir" 2>/dev/null; then
                printf 'sops: cannot create %s\n' "$dir" >&2
                return 1
              fi

              # The lock is held by the kernel on fd 9, so it is released when the
              # holder dies however it dies; a mkdir lock would survive a SIGKILL and
              # silently suppress the install for the rest of the session. 97 marks
              # "another shell holds it" so that case leaves the stamp alone.
              (
                ${pkgs.util-linux}/bin/flock -n 9 || exit 97
                ${lib.getExe pkgs.seed-age-key} --key-file ${config.sops.age.keyFile} \
                  && env ${sopsEnvironment} ${installScript}
              ) 9> "$lock" > "$log" 2>&1 || rc=$?

              if [ "$rc" -eq 97 ]; then
                return 0
              fi

              if [ "$rc" -eq 0 ]; then
                printf 'ok\n%s' "$SOPS_AGE_KEY" > "$stamp" 2>/dev/null || true
              else
                printf 'failed\n%s' "$SOPS_AGE_KEY" > "$stamp" 2>/dev/null || true
                printf 'sops: secret install failed; see %s\n' "$log" >&2
              fi
              chmod 600 "$stamp" 2>/dev/null || true
            }

            if [ -n "''${SOPS_AGE_KEY:-}" ]; then
              __vanixiets_install_sops_secrets || true
            fi
            unset -f __vanixiets_install_sops_secrets
          '';
        };
      };
    };
}
