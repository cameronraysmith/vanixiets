# vmTests.x86_64-linux.nix-build-groups: the Nix daemon stays responsive
# under build load (flake.modules.nixos.nix-build-groups), also after restarts.
#
# One machine boots without the module and is switched to it and back, each time
# during a build that must succeed. In between, the test verifies:
# - the cgroups and CPU weights of builds, the daemon and its worker processes
#   after the switch, after restarts with and without a running build, after
#   SIGKILL and socket activation, and after a daemon-reload;
# - that a client sending many small requests waits far less than before while
#   more CPU-bound builds run than there are CPUs;
# - that uid-range builds succeed, including a NixOS container test in which
#   systemd starts a service with a CPU weight, and a local build as root without
#   the daemon;
# - that the daemon keeps serving requests, and nix-daemon-groups.service fails,
#   if the cpu controller cannot be enabled.
#
# Not covered: remote builds, which reach the daemon through its socket like
# the local clients here.
{ config, lib, ... }:
let
  inherit (config.flake.modules.nixos) base-nix-package nix-build-groups;
in
{
  perSystem =
    {
      pkgs,
      system,
      fleetPkgs,
      ...
    }:
    let
      # A NixOS container test. Its systemd would enable the cpu controller for
      # the CPU weight of `weighted` if the controller were delegated to the build.
      containerTest = pkgs.testers.runNixOSTest {
        name = "weighted";
        node.pkgs = lib.mkForce fleetPkgs;
        containers.inner.systemd.services.weighted = {
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            ExecStart = "${fleetPkgs.coreutils}/bin/sleep infinity";
            CPUWeight = 400;
          };
        };
        testScript = ''
          inner.wait_for_unit("multi-user.target")
          inner.wait_for_unit("weighted.service")
          controllers = inner.succeed("cat /sys/fs/cgroup/cgroup.controllers").split()
          assert controllers == [], controllers
        '';
      };
      # The attributes of the test's derivation. The closure of this file contains
      # all inputs that the machine needs to build the test.
      containerBuild = pkgs.writeText "container-build.json" (
        builtins.toJSON containerTest.config.rawTestDerivation.drvAttrs
      );
      # A build named `name`; the name is also an argument of its builder, so that
      # pgrep finds it. `held` waits for the file /hold/<name>, `busy` runs two
      # busy loops until killed, `range` requires the uid-range feature, and
      # `container` runs containerTest.
      builds = pkgs.writeText "builds.nix" ''
        { mode, name }:
        let bash = builtins.storePath "${fleetPkgs.bash}"; in
        if mode == "container" then
          derivation (builtins.fromJSON (builtins.unsafeDiscardStringContext (builtins.readFile "${containerBuild}")) // {
            inherit name;
            inputs = builtins.storePath "${containerBuild}";
          })
        else
        derivation {
          inherit name;
          system = "${system}";
          PATH = "''${builtins.storePath "${fleetPkgs.coreutils}"}/bin";
          requiredSystemFeatures = if mode == "range" then [ "uid-range" ] else [ ];
          builder = "''${bash}/bin/bash";
          args = [ "-c" (builtins.getAttr mode {
            held = "until [ -e /hold/$name ]; do sleep 0.2; done; echo built >$out";
            busy = "while :; do :; done & while :; do :; done";
            range = "read -r _ _ count </proc/self/uid_map; echo $(id -u) $count >$out; mkdir /sys/fs/cgroup/own; ! echo +cpu >/sys/fs/cgroup/cgroup.subtree_control";
          }) name ];
        }
      '';
      # Queries the daemon for the validity of every path in /tmp/paths and samples
      # /proc/<pid>/schedstat of its worker process into /tmp/schedstat. The last
      # sample is taken less than 0.1 s before the worker exits.
      ask = pkgs.writeShellScript "ask" ''
        export PATH=/run/current-system/sw/bin NIX_REMOTE=daemon
        start=$EPOCHREALTIME
        nix-store --check-validity --print-invalid $(cat /tmp/paths) >/tmp/invalid &
        client=$!
        until pid=$(pgrep -P "$1" -f "^nix-daemon $client *$"); do sleep 0.01; done
        while cat /proc/$pid/schedstat >>/tmp/schedstat 2>/dev/null; do sleep 0.05; done
        wait $client
        end=$EPOCHREALTIME
        echo $((''${end/./} - ''${start/./}))
      '';
    in
    {
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        nix-build-groups = {
          class = "medium";
          guestMemoryMiB = 3072;
        };
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        nix-build-groups = pkgs.testers.runNixOSTest {
          name = "nix-build-groups";
          requiredFeatures = {
            kvm = true;
            nixos-test = true;
          };
          qemu.forceAccel = true;
          node.pkgs = lib.mkForce fleetPkgs;
          nodes.machine = {
            imports = [ base-nix-package ];
            virtualisation.memorySize = 3072;
            virtualisation.cores = 2;
            nix.daemonCPUSchedPolicy = "batch";
            nix.settings = {
              auto-allocate-uids = true;
              experimental-features = [
                "nix-command"
                "auto-allocate-uids"
                "cgroups"
              ];
              extra-system-features = [ "uid-range" ];
              extra-sandbox-paths = [ "/hold" ];
              max-jobs = 32;
              substituters = lib.mkForce [ ];
            };
            systemd.tmpfiles.rules = [ "d /hold 0755 root root -" ];
            environment.etc."builds.nix".source = builds;
            environment.etc."ask".source = ask;
            system.extraDependencies = [
              fleetPkgs.bash
              fleetPkgs.coreutils
            ];
            specialisation.groups.configuration.imports = [ nix-build-groups ];
          };
          testScript = ''
            UNIT = "/system.slice/nix-daemon.service"
            FILES = f"/sys/fs/cgroup{UNIT}"


            def start_build(name: str, mode: str, store: str = "daemon") -> None:
                machine.succeed(
                    f"systemd-run --collect --unit build-{name} --setenv=NIX_REMOTE={store} --setenv=HOME=/root"
                    f" $(type -P nix-build) --no-out-link --argstr name {name} --argstr mode {mode} /etc/builds.nix"
                )


            def builder(name: str) -> str:
                """The first process of the build NAME."""
                return machine.wait_until_succeeds(f"pgrep -o -f '[ ]{name}$'", timeout=60).split()[0]


            def finish(name: str) -> None:
                """Release the build NAME and assert that it succeeds."""
                machine.succeed(f"touch /hold/{name}")
                machine.wait_until_fails(f"systemctl is-active build-{name}", timeout=60)
                machine.succeed(f"NIX_REMOTE=daemon nix-build --no-out-link --argstr name {name} --argstr mode held /etc/builds.nix --option max-jobs 0")


            def group(pid: str) -> str:
                return machine.succeed(f"cat /proc/{pid}/cgroup").strip().removeprefix("0::")


            def main_pid() -> str:
                return machine.succeed("systemctl show -P MainPID nix-daemon.service").strip()


            def worker(name: str) -> str:
                """PID of the daemon's worker process for the client of build NAME."""
                client = machine.succeed(f"systemctl show -P MainPID build-{name}.service").strip()
                return machine.succeed(f"pgrep -f '^nix-daemon {client} *$'").strip()


            def set_up() -> None:
                """Assert the cgroup layout and CPU weight that the module configures."""
                # systemctl returns once the daemon has started, before
                # nix-daemon-groups.service has finished.
                machine.wait_until_succeeds(f"grep -x 1000 {FILES}/nix-daemon/cpu.weight", timeout=30)
                machine.wait_until_succeeds("systemctl show -P ActiveState nix-daemon-groups.service | grep -x inactive >/dev/null", timeout=30)
                result = machine.succeed("systemctl show -P Result nix-daemon-groups.service").strip()
                assert result == "success", result
                assert group(main_pid()) == f"{UNIT}/nix-daemon", group(main_pid())
                controllers = machine.succeed(f"cat {FILES}/cgroup.subtree_control").split()
                assert "cpu" in controllers, controllers


            def apart(name: str) -> None:
                """Assert that build NAME has its own cgroup and its worker runs in the daemon's."""
                place = group(builder(name))
                assert place.startswith(f"{UNIT}/nix-build-uid-"), place
                assert machine.succeed(f"cat /sys/fs/cgroup{place}/cpu.weight").strip() == "100"
                assert group(worker(name)) == f"{UNIT}/nix-daemon", group(worker(name))


            def switch(target: str) -> None:
                machine.succeed(f"/run/booted-system/{target}bin/switch-to-configuration test >&2")


            def ask(label: str) -> dict[str, float]:
                """Send the daemon 20,000 small requests during 8 CPU-bound builds and
                return the elapsed time and the worker's CPU and run-queue wait time."""
                for number in range(8):
                    start_build(f"busy-{label}-{number}", "busy")
                for number in range(8):
                    builder(f"busy-{label}-{number}")
                machine.succeed(
                    "for i in $(seq 100000 119999); do echo /nix/store/00000000000000000000000000$i-none; done >/tmp/paths",
                    "rm -f /tmp/schedstat",
                )
                # The client has the same CPU weight as nixbot.service.
                seconds = float(machine.succeed(f"systemd-run --wait --collect --pipe -p CPUWeight=400 /etc/ask {main_pid()}").strip()) / 1e6
                assert machine.succeed("wc -l </tmp/invalid").strip() == "20000"
                computed, waited, timeslices = (int(field) for field in machine.succeed("grep . /tmp/schedstat | tail -n 1").split())
                machine.succeed("systemctl stop 'build-busy-*'")
                machine.wait_until_fails("pgrep -f '[ ]busy-'", timeout=60)
                got = {
                    "seconds": seconds,
                    "cpu time": computed / 1e9,
                    "run-queue wait": waited / 1e9,
                    "timeslices": timeslices,
                    "wait per timeslice in ms": waited / timeslices / 1e6,
                }
                machine.log(f"{label}: {got}")
                return got


            machine.wait_for_unit("multi-user.target")

            with subtest("without the module, builds and the daemon share one cgroup"):
                start_build("before", "held")
                assert group(builder("before")) == UNIT, group(builder("before"))
                assert group(worker("before")) == UNIT, group(worker("before"))
                plain = ask("plain")

            with subtest("enable the module while a build runs"):
                switch("specialisation/groups/")
                set_up()
                assert group(builder("before")) == f"{UNIT}/earlier", group(builder("before"))
                start_build("first", "held")
                apart("first")
                finish("before")

            with subtest("restart the daemon while a build runs"):
                machine.succeed("systemctl restart nix-daemon.service")
                set_up()
                place = group(builder("first"))
                assert machine.succeed(f"cat /sys/fs/cgroup{place}/cpu.weight").strip() == "100"
                start_build("second", "held")
                apart("second")
                finish("first")

            with subtest("socket activation restarts the daemon after SIGKILL"):
                machine.succeed("kill -KILL " + main_pid())
                machine.wait_until_fails("systemctl is-active nix-daemon.service", timeout=30)
                machine.succeed("NIX_REMOTE=daemon nix store info")
                set_up()
                finish("second")

            with subtest("restart without running builds, and daemon-reload"):
                machine.succeed("systemctl restart nix-daemon.service")
                set_up()
                machine.succeed("systemctl daemon-reload")
                set_up()

            with subtest("the daemon responds faster under build load"):
                groups = ask("groups")
                assert groups["seconds"] < plain["seconds"] / 2, (plain, groups)
                assert groups["run-queue wait"] < plain["run-queue wait"] / 4, (plain, groups)

            with subtest("a uid-range build succeeds and cannot enable the cpu controller itself"):
                out = machine.succeed("NIX_REMOTE=daemon nix-build --no-out-link --argstr name range --argstr mode range /etc/builds.nix").strip()
                assert machine.succeed(f"cat {out}").strip() == "0 65536", machine.succeed(f"cat {out}")

            with subtest("a container test succeeds"):
                machine.succeed("NIX_REMOTE=daemon nix-build --no-out-link --argstr name container --argstr mode container /etc/builds.nix >&2")

            with subtest("a local build as root, without the daemon"):
                start_build("alone", "held", store="local")
                place = group(builder("alone"))
                assert place.startswith("/system.slice/build-alone.service/nix-build-uid-"), place
                finish("alone")

            with subtest("if the cpu controller cannot be enabled, the unit fails and the daemon keeps serving"):
                machine.succeed(
                    f"echo -cpu >{FILES}/cgroup.subtree_control",
                    "touch /tmp/read-only",
                )
                start_build("third", "held")
                builder("third")
                machine.succeed(
                    f"mount --bind /tmp/read-only {FILES}/cgroup.subtree_control",
                    f"mount -o remount,bind,ro {FILES}/cgroup.subtree_control",
                    "systemctl restart nix-daemon.service",
                )
                machine.wait_until_succeeds("systemctl is-failed nix-daemon-groups.service", timeout=60)
                machine.succeed("journalctl -b -u nix-daemon-groups.service | grep 'without CPU priority over builds'")
                start_build("fourth", "held")
                builder("fourth")
                finish("third")
                machine.succeed(f"umount {FILES}/cgroup.subtree_control", "systemctl restart nix-daemon.service")
                set_up()

            with subtest("disable the module while a build runs"):
                switch("")
                machine.succeed("NIX_REMOTE=daemon nix store info")
                assert group(main_pid()) == UNIT, group(main_pid())
                finish("fourth")
          '';
        };
      };
    };
}
