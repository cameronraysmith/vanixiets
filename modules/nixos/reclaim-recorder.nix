# Records what the kernel does while memory is reclaimed. It writes only once
# most attempts have freed nothing for two seconds, keeps at most five files of
# about 4 MB in /var/lib/reclaim-recorder, one an hour, and then ends. Files
# with the verdict "other" are counted apart, at most five more.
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
