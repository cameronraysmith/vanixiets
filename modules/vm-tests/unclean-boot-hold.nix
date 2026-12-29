# vmTests.x86_64-linux.unclean-boot-hold: the unclean-boot modules across
# real boots of one QEMU VM whose disk outlives each boot, holding a
# socket-activated stand-in for nixbot. Cases:
#   - a clean first boot;
#   - one crash writes a notice and holds nothing;
#   - a second crash within the window holds the socket and service, whose
#     start then succeeds without running them;
#   - the notice's release command starts both;
#   - a clean reboot leaves no notice or hold.
# The notice's post is not judged: the VM reaches no ntfy.
{ self, ... }:
{
  perSystem =
    {
      lib,
      pkgs,
      system,
      fleetPkgs,
      ...
    }:
    {
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        unclean-boot-hold.class = "medium";
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        unclean-boot-hold = pkgs.testers.runNixOSTest {
          name = "unclean-boot-hold";
          requiredFeatures = {
            kvm = true;
            nixos-test = true;
          };
          node.pkgs = lib.mkForce fleetPkgs;
          nodes.machine = {
            imports = [ self.modules.nixos.unclean-boot-hold ];
            services.uncleanBoot.topic = "unclean-boot-test";
            services.uncleanBootHold.units = [
              "worker.socket"
              "worker.service"
            ];
            systemd.sockets.worker = {
              wantedBy = [ "sockets.target" ];
              socketConfig.ListenStream = "/run/worker.sock";
            };
            systemd.services.worker = {
              wantedBy = [ "multi-user.target" ];
              requires = [ "worker.socket" ];
              serviceConfig.ExecStart = "${pkgs.coreutils}/bin/sleep infinity";
            };
          };
          testScript = ''
            hold = "/var/lib/unclean-boot/hold"
            notice = "/run/unclean-boot/notice"

            def booted():
                machine.start()
                machine.wait_for_unit("unclean-boot.service")
                machine.wait_for_unit("multi-user.target")

            def crash():
                machine.succeed("sync")
                machine.crash()
                booted()

            def state(unit):
                return machine.succeed(f"systemctl show -P ActiveState {unit}").strip()

            with subtest("a first boot is clean and the held units run"):
                booted()
                machine.fail(f"test -e {notice}")
                machine.fail(f"test -e {hold}")
                machine.wait_for_unit("worker.service")
                assert state("worker.socket") == "active"

            with subtest("one unclean end writes a notice and holds nothing"):
                crash()
                machine.succeed(f"grep -q 'without a clean shutdown' {notice}")
                machine.fail(f"grep -q held {notice}")
                machine.fail(f"test -e {hold}")
                machine.wait_for_unit("worker.service")

            with subtest("a second unclean end within the window holds the units"):
                crash()
                machine.succeed(f"test -e {hold}")
                machine.succeed(f"grep -q 'Work is held' {notice}")
                assert state("worker.socket") == "inactive", state("worker.socket")
                assert state("worker.service") == "inactive", state("worker.service")
                machine.succeed("systemctl start worker.socket worker.service")
                assert state("worker.socket") == "inactive", state("worker.socket")
                assert state("worker.service") == "inactive", state("worker.service")

            with subtest("the release command from the notice starts the units"):
                release = machine.succeed(f"sed -n 's/.*Release: //p' {notice}").strip()
                machine.succeed(release)
                machine.wait_for_unit("worker.service")
                assert state("worker.socket") == "active"

            with subtest("a clean reboot writes no notice and keeps no hold"):
                machine.shutdown()
                booted()
                machine.fail(f"test -e {notice}")
                machine.fail(f"test -e {hold}")
                machine.wait_for_unit("worker.service")
                machine.succeed("tail -n1 /var/lib/unclean-boot/history | grep ' clean$' >/dev/null")
          '';
        };
      };
    };
}
