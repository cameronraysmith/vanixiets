# Removes the build directories Nix leaves behind when a host resets or a
# worker is killed. Nix keeps each local build's directory in the builds
# directory as nix-<pid>-<n>, <pid> being the process running the build.
# nix-sandbox-reaper removes one when no Nix process holds <pid>: at boot
# before nix-daemon.socket, and every 10 minutes once it is an hour old; so
# any run keeps a live build's, which a tmpfiles `D!` line would not. The
# nix-builders role imports this for every NixOS builder.
#
# The tmpfiles line renders into 00-nixos.conf, which sorts before the Nix
# package's nix-daemon.conf (7d), so per tmpfiles.d(5) its 1d age wins. It
# removes what the reaper keeps, such as a directory whose pid another Nix
# process took; nixbot's builds time out long before that age.
{
  flake.modules.nixos.nix-sandbox-reaper =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      dir = config.services.nixSandboxReaper.buildsDirectory;
      reaper = lib.getExe pkgs.nix-sandbox-reaper;
      # It reads /proc in the host's pid namespace and writes only below the
      # builds directory, as root with the capabilities that remove a build
      # user's files.
      hardening = {
        Type = "oneshot";
        TimeoutStartSec = "30min";
        ProtectSystem = "strict";
        ReadWritePaths = [ "-${dir}" ];
        ProtectHome = true;
        PrivateDevices = true;
        PrivateNetwork = true;
        RestrictAddressFamilies = "none";
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectKernelLogs = true;
        ProtectControlGroups = true;
        ProtectClock = true;
        ProtectHostname = true;
        RestrictNamespaces = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
        LockPersonality = true;
        MemoryDenyWriteExecute = true;
        NoNewPrivileges = true;
        SystemCallArchitectures = "native";
        SystemCallFilter = [ "@system-service" ];
        CapabilityBoundingSet = [
          "CAP_DAC_OVERRIDE"
          "CAP_DAC_READ_SEARCH"
          "CAP_FOWNER"
        ];
      };
    in
    {
      options.services.nixSandboxReaper.buildsDirectory = lib.mkOption {
        type = lib.types.strMatching "/.+";
        default = config.nix.settings.build-dir or "/nix/var/nix/builds";
        defaultText = lib.literalExpression ''config.nix.settings.build-dir or "/nix/var/nix/builds"'';
        description = "The directory Nix creates local builds' directories in.";
      };

      config = {
        systemd.services = {
          nix-sandbox-reaper-boot = {
            description = "Remove Nix build directories left by an earlier boot";
            wantedBy = [
              "nix-daemon.socket"
              "nix-daemon.service"
            ];
            before = [
              "nix-daemon.socket"
              "nix-daemon.service"
              "shutdown.target"
            ];
            after = [
              "local-fs.target"
              "systemd-tmpfiles-setup.service"
            ];
            conflicts = [ "shutdown.target" ];
            unitConfig = {
              DefaultDependencies = false;
              RequiresMountsFor = [ dir ];
            };
            serviceConfig = hardening // {
              ExecStart = "${reaper} --builds-dir ${dir} --min-age 0";
            };
          };
          nix-sandbox-reaper = {
            description = "Remove Nix build directories whose building process is gone";
            restartIfChanged = false;
            startAt = "*:0/10";
            unitConfig.RequiresMountsFor = [ dir ];
            serviceConfig = hardening // {
              ExecStart = "${reaper} --builds-dir ${dir}";
              Nice = 10;
              IOSchedulingClass = "idle";
            };
          };
        };

        systemd.tmpfiles.rules = [ "d ${dir} 0755 root root 1d -" ];
      };
    };
}
