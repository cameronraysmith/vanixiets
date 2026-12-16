# host-sampler-sender.service sends one sample a second of this host to a
# host-sampler receiver (receiver.nix) on another host. It locks its memory
# and is among the last processes the OOM killer picks, so it keeps sending
# while this host's userspace is starved; its samples stop when the host
# does, and a stop at shutdown sends the datagram that marks a clean end.
{
  flake.modules.nixos.host-sampler-sender =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.services.hostSampler.sender;
      optional =
        flag: value:
        lib.optionals (value != null) [
          flag
          value
        ];
    in
    {
      options.services.hostSampler.sender = {
        to = lib.mkOption {
          type = lib.types.strMatching ".+:[0-9]+";
          example = "receiver.example.internal:47919";
          description = "The receiver's address and UDP port, as HOST:PORT; a name is resolved again every minute.";
        };
        store = lib.mkOption {
          type = lib.types.str;
          default = builtins.storeDir;
          description = "Path whose file system's free space each sample carries.";
        };
        buildsDirectory = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = "/nix/var/nix/builds";
          description = "Directory whose entries each sample counts as builds in progress, or null.";
        };
        daemonCgroup = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = "/sys/fs/cgroup/system.slice/nix-daemon.service";
          description = "cgroup whose memory, swap, `high` events and processes each sample carries, or null.";
        };
      };

      config.systemd.services.host-sampler-sender = {
        description = "Send one sample a second of this host to its host-sampler receiver";
        wantedBy = [ "multi-user.target" ];
        after = [ "network.target" ];
        # busctl reads PID 1's last watchdog ping.
        path = [ config.systemd.package ];
        serviceConfig = {
          ExecStart = lib.escapeShellArgs (
            [
              (lib.getExe pkgs.host-sampler)
              "send"
              "--to"
              cfg.to
              "--host"
              config.networking.hostName
              "--store"
              cfg.store
            ]
            ++ optional "--builds" cfg.buildsDirectory
            ++ optional "--daemon-cgroup" cfg.daemonCgroup
          );
          Restart = "always";
          RestartSec = 1;
          DynamicUser = true;
          LimitMEMLOCK = "infinity";
          OOMScoreAdjust = -900;
          MemoryMax = "128M";
          NoNewPrivileges = true;
          PrivateTmp = true;
          ProtectSystem = "strict";
          ProtectHome = true;
          ProtectKernelModules = true;
          RestrictAddressFamilies = [
            "AF_UNIX"
            "AF_INET"
            "AF_INET6"
          ];
        };
      };
    };
}
