# Records what the kernel does while memory is reclaimed, in files of up to
# about 4 MB in /var/lib/reclaim-recorder. When most attempts have freed
# nothing for 5 seconds, it writes unfinished-*.txt, and again every 10 seconds.
# A host that never recovers leaves its last one. Once the state is over,
# capture-*.txt replaces it, or other-*.txt with the verdict "other", at most
# one an hour. It keeps the newest five of each kind.
{
  flake.modules.nixos.reclaim-recorder =
    { lib, pkgs, ... }:
    {
      systemd.services.reclaim-recorder = {
        description = "Record what the kernel does while memory is reclaimed";
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
          # The dash: a recorder that cannot run, for instance on a new kernel,
          # says so in the journal and never leaves a failed unit.
          ExecStart = "-${lib.getExe pkgs.reclaim-recorder} /var/lib/reclaim-recorder";
          StateDirectory = "reclaim-recorder";
          StateDirectoryMode = "0750";
          LimitMEMLOCK = "infinity";
          OOMScoreAdjust = -900;
          MemoryMax = "64M";
          CapabilityBoundingSet = [
            "CAP_BPF"
            "CAP_PERFMON"
            "CAP_IPC_LOCK"
            "CAP_SYS_NICE"
            "CAP_SYSLOG"
          ];
          NoNewPrivileges = true;
          PrivateNetwork = true;
          PrivateTmp = true;
          ProtectSystem = "strict";
          ProtectHome = true;
          ProtectKernelModules = true;
        };
      };
    };
}
