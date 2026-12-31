# Runs the Nix daemon and each build in separate cgroups and gives the daemon a
# higher CPU weight. The daemon forks one worker process per connection. In a
# cgroup shared with many builds, a worker competes with every build thread for
# CPU time, although it needs little, and its client waits for it.
#
# With `use-cgroups`, Nix moves itself into the child cgroup `nix-daemon` of its
# service's cgroup and each build into a sibling, `nix-build-uid-<n>`.
# nix-daemon-groups.service enables the cpu controller for these cgroups after
# each start of the daemon, because systemd (262) resets cgroup.subtree_control
# on start. Nix newer than 2.35 enables the controllers itself; repeating it is
# harmless, and once the packaged Nix does so, only the weight is needed here.
# Builds keep the default cpu.weight of 100 and have no CPU limit.
#
# This is a separate unit so that an error shows up as a failed unit while the
# daemon keeps running. Tested by vmTests.x86_64-linux.nix-build-groups.
{
  flake.modules.nixos.nix-build-groups =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      program = pkgs.writeShellApplication {
        name = "nix-daemon-groups";
        runtimeInputs = [
          config.systemd.package
          pkgs.coreutils
        ];
        text = ''
          group=$(systemctl show --property=ControlGroup --value nix-daemon.service)
          directory=/sys/fs/cgroup$group
          for _ in {1..200}; do
            daemon=$(systemctl show --property=MainPID --value nix-daemon.service)
            # Wait until the daemon has moved into its child cgroup. Enabling cpu, a
            # threaded controller, while the daemon is still in the parent makes the
            # parent a threaded domain, and the move then fails with EOPNOTSUPP.
            if [ "$(cat "/proc/$daemon/cgroup" 2>/dev/null)" = "0::$group/nix-daemon" ]; then
              # Processes left in the service's cgroup by a daemon without
              # use-cgroups, including builds, block enabling the controller (cgroup
              # v2's "no internal processes" rule), so move them to a child cgroup.
              while read -r pid; do
                mkdir -p "$directory/earlier"
                { echo "$pid" >"$directory/earlier/cgroup.procs"; } 2>/dev/null || true
              done <"$directory/cgroup.procs"
              if { echo +cpu >"$directory/cgroup.subtree_control"; } 2>/dev/null; then
                echo ${toString weight} >"$directory/nix-daemon/cpu.weight"
                exit 0
              fi
            fi
            sleep 0.1
          done
          echo "nix-daemon-groups: could not enable the cpu controller in $directory/cgroup.subtree_control within 20 s. The daemon keeps running without CPU priority over builds; run systemctl restart nix-daemon to retry." >&2
          exit 1
        '';
      };
      weight = 1000;
    in
    {
      nix.settings = {
        use-cgroups = true;
        experimental-features = [ "cgroups" ];
      };

      systemd.services.nix-daemon = {
        restartTriggers = [ program ];
        # Nix's upstream unit sets an empty Delegate=, which delegates no
        # controllers; cpu would then be available only while another unit in
        # system.slice sets a CPU weight.
        serviceConfig.Delegate = "cpu";
      };
      systemd.services.nix-daemon-groups = {
        description = "Set the CPU weight of the Nix daemon's cgroup";
        wantedBy = [ "nix-daemon.service" ];
        after = [ "nix-daemon.service" ];
        # Restart this unit with the daemon, even while it is still running.
        partOf = [ "nix-daemon.service" ];
        serviceConfig = {
          Type = "oneshot";
          ExecStart = lib.getExe program;
        };
      };
    };
}
