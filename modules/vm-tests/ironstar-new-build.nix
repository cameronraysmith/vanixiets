# On-demand test of how a new build of ironstar comes to the data on a machine
# with a boot loader: the unit, the start-up system of
# modules/nixos/start-up-system.nix and the command `restore`. Programs that
# stand in for ironstar are the builds. The orders of events themselves are in
# checks.x86_64-linux.ironstar-instance-serve.
#
# It does not establish: that ironstar's own `try` and data behave as the
# stand-in's; that the machine boots by GRUB, whose menu is only written here.
{ self, ... }:
{
  perSystem =
    {
      pkgs,
      lib,
      system,
      fleetPkgs,
      ...
    }:
    let
      build =
        name: form:
        pkgs.writeShellApplication {
          inherit name;
          text = ''
            export IRONSTAR_FORM=${toString form}
            exec ${lib.getExe pkgs.python3} ${../../pkgs/by-name/ironstar-instance/stand_in.py} "$@"
          '';
        };
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        vm-test-evaluates-ironstar-new-build = {
          class = "medium";
          measured = false;
        };
      };
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        ironstar-new-build = {
          class = "medium";
          measured = false;
          guestMemoryMiB = 1024;
        };
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        ironstar-new-build = pkgs.testers.runNixOSTest {
          name = "ironstar-new-build";
          node.pkgs = lib.mkForce fleetPkgs;
          nodes.machine =
            { config, ... }:
            {
              imports = [ self.modules.nixos.ironstar ];
              vanixiets.ironstar.example.package = lib.mkDefault (build "old" 1);
              specialisation.new.configuration.vanixiets.ironstar.example.package = build "new" 2;
              environment.systemPackages = [ pkgs.curl ];
              # Every switch writes GRUB's menu, and nothing installs GRUB.
              boot.loader.grub.device = lib.mkOverride 5 "nodev";
              virtualisation.additionalPaths = [ config.system.build.toplevel ];
            };
          testScript =
            { nodes, ... }:
            let
              old = nodes.machine.system.build.toplevel;
            in
            ''
              OLD = "${old}"
              NEW = "${old}/specialisation/new"
              UNIT = "ironstar-example"


              def switch(system: str) -> None:
                  machine.succeed(f"{system}/bin/switch-to-configuration test")


              def accept(system: str) -> None:
                  machine.succeed(f"nix-env -p /nix/var/nix/profiles/system --set {system}")
                  machine.succeed(f"{system}/bin/switch-to-configuration boot")


              def shows(text: str) -> None:
                  machine.wait_until_succeeds(f"curl -sf http://127.0.0.1:8170/ | grep -x '{text}'", timeout=60)


              def serves_nothing() -> None:
                  machine.succeed(f"systemctl is-active {UNIT}")
                  machine.sleep(3)
                  machine.fail("curl -sf http://127.0.0.1:8170/")


              machine.wait_for_unit("multi-user.target")
              accept(OLD)
              machine.wait_until_succeeds(f"grep -x $(realpath {OLD}) /run/start-up-system/path", timeout=10)
              machine.succeed("curl -sf -X POST http://127.0.0.1:8170/a")
              shows("form 1: a")

              with subtest("a new build with a later form waits, and the switch does not fail"):
                  switch(NEW)
                  serves_nothing()

              with subtest("while it waits nobody restores, and the nightly copy leaves the data alone"):
                  said = machine.fail(f"{UNIT} restore /var/lib/{UNIT}/versions/kept/1/ironstar.db 2>&1")
                  assert "waits until this release is accepted" in said, said
                  machine.succeed(f"systemctl start {UNIT}-copy.service")
                  machine.fail(f"ls /var/lib/{UNIT}/backups/*.db")

              with subtest("taken back, the former build goes on with everything"):
                  switch(OLD)
                  shows("form 1: a")

              with subtest("a power cut before the host starts from it brings the former build"):
                  switch(NEW)
                  serves_nothing()
                  machine.crash()
                  machine.start()
                  machine.wait_for_unit("multi-user.target")
                  shows("form 1: a")

              with subtest("it gets the data once a restart of the host brings it"):
                  switch(NEW)
                  serves_nothing()
                  accept(NEW)
                  shows("form 2: a")
                  machine.succeed("curl -sf -X POST http://127.0.0.1:8170/b")

              with subtest("the way back counts as started and names the command, which brings the former data"):
                  switch(OLD)
                  serves_nothing()
                  accept(OLD)
                  serves_nothing()
                  command = machine.succeed(f"journalctl -u {UNIT} -o cat | grep -oE '{UNIT} restore [^`]+' | tail -n 1").strip()
                  print(machine.succeed(f"{command} 2>&1"))
                  shows("form 1: a")
            '';
        };
      };
    };
}
