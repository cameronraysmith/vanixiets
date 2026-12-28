# vmTests.x86_64-linux.fleet-alert-switch: a switch that changes the fleet
# alert evaluator while a run of it is in progress. The unit and its timer are
# flake.modules.nixos.fleet-alert's; only the program is the test's, which
# takes 20 s and records its name as it begins and as it ends. The run must
# end by itself and the next minute's run must be the new program's. The last
# case switches to the unit as nixpkgs would leave it, which kills the run.
{ config, lib, ... }:
let
  inherit (config.flake.modules.nixos) fleet-alert;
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
      program =
        name:
        pkgs.writeShellScript "evaluator-${name}" ''
          echo "${name} began" >> "$STATE_DIRECTORY/runs"
          sleep 20
          echo "${name} ended" >> "$STATE_DIRECTORY/runs"
        '';
    in
    {
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        fleet-alert-switch = {
          class = "medium";
          measured = false;
        };
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        fleet-alert-switch = pkgs.testers.runNixOSTest {
          name = "fleet-alert-switch";
          requiredFeatures = {
            kvm = true;
            nixos-test = true;
          };
          qemu.forceAccel = true;
          node.pkgs = lib.mkForce fleetPkgs;
          nodes.machine = {
            imports = [ fleet-alert ];
            services.fleet-alert.evaluator = {
              enable = true;
              tokenFile = "${pkgs.writeText "token" "unused"}";
              regulatorPasswordFile = "${pkgs.writeText "password" "unused"}";
            };
            systemd.services.fleet-alert.serviceConfig.ExecStart = lib.mkOverride 60 (program "old");
            specialisation = {
              changed.configuration.systemd.services.fleet-alert.serviceConfig.ExecStart = lib.mkForce (
                program "new"
              );
              stopping.configuration.systemd.services.fleet-alert = {
                restartIfChanged = lib.mkForce true;
                serviceConfig.ExecStart = lib.mkForce (program "third");
              };
            };
          };
          testScript = ''
            def runs():
                return machine.succeed("cat /var/lib/fleet-alert/runs").splitlines()

            def switch_during(program, target):
                """Switch to target once a run of program has begun, and return the runs so far."""
                machine.wait_until_succeeds(f"tail -n 1 /var/lib/fleet-alert/runs | grep -qx '{program} began'", timeout=90)
                machine.succeed(f"/run/booted-system/specialisation/{target}/bin/switch-to-configuration test >&2")
                return runs()

            with subtest("a switch that changes the evaluator lets the run end"):
                before = switch_during("old", "changed")
                assert "new began" not in before, before
                machine.wait_until_succeeds("grep -qx 'old ended' /var/lib/fleet-alert/runs", timeout=30)
                assert machine.succeed("systemctl show -P Result fleet-alert.service").strip() == "success"
                machine.fail("journalctl -b -u fleet-alert.service | grep -E 'status=15|Failed with result'")
            with subtest("the next minute runs the new evaluator"):
                machine.wait_until_succeeds("grep -qx 'new began' /var/lib/fleet-alert/runs", timeout=90)
            with subtest("without restartIfChanged = false the switch kills the run"):
                machine.wait_until_succeeds("grep -qx 'new ended' /var/lib/fleet-alert/runs", timeout=30)
                got = switch_during("new", "stopping")
                at = len(got) - 1 - got[::-1].index("new began")
                assert got[at + 1 :] == ["third began"], got
          '';
        };
      };
    };
}
