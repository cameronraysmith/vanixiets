# That MGLRU is off after a start and after a switch without a restart.
{
  config,
  lib,
  ...
}:
let
  inherit (config.flake.modules.nixos) memory-pressure-guards mglru-off;
in
{
  perSystem =
    {
      pkgs,
      system,
      fleetPkgs,
      ...
    }:
    {
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        mglru-off = {
          class = "small";
          guestMemoryMiB = 2048;
        };
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        mglru-off = pkgs.testers.runNixOSTest {
          name = "mglru-off";
          requiredFeatures = {
            kvm = true;
            nixos-test = true;
          };
          qemu.forceAccel = true;
          node.pkgs = lib.mkForce fleetPkgs;
          nodes = {
            started.imports = [
              memory-pressure-guards
              mglru-off
            ];
            switched = {
              imports = [ memory-pressure-guards ];
              specialisation.off.configuration.imports = [ mglru-off ];
            };
          };
          testScript = ''
            enabled = "/sys/kernel/mm/lru_gen/enabled"


            def value(node):
                return node.succeed(f"cat {enabled}").strip()


            start_all()
            for node in (started, switched):
                node.wait_for_unit("multi-user.target")

            with subtest("it is off after a start"):
                assert value(started) == "0x0000", value(started)

            with subtest("without the module the kernel has it on"):
                assert value(switched) != "0x0000", value(switched)

            with subtest("a switch turns it off without a restart"):
                switched.succeed(
                    "/run/current-system/specialisation/off/bin/switch-to-configuration test"
                )
                assert value(switched) == "0x0000", value(switched)

            with subtest("it can be turned on again while the machine runs"):
                switched.succeed(f"echo y > {enabled}")
                assert value(switched) != "0x0000", value(switched)
          '';
        };
      };
    };
}
