# vmTests.x86_64-linux.fleet-alert-switch: a switch that changes the fleet
# alert evaluator and its dead-man while a run of each is in progress. The
# units and timers are flake.modules.nixos.fleet-alert's; only the program is
# the test's, which takes 20 s and records its name as it begins and as it
# ends. Each run must end by itself and the next one must be the new
# program's. The last case switches to the units as nixpkgs would leave them,
# which kills the runs. ntfy is only configured, as the dead-man's assertions
# ask, and never started.
{ config, lib, ... }:
let
  inherit (config.flake.modules.nixos) fleet-alert ntfy-server secrets;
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
      both =
        unit:
        lib.genAttrs [
          "fleet-alert"
          "fleet-deadman"
        ] (_: unit);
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
            imports = [
              secrets
              ntfy-server
              fleet-alert
            ];
            services.fleet-alert = {
              evaluator = {
                enable = true;
                tokenFile = "${pkgs.writeText "token" "unused"}";
                regulatorPasswordFile = "${pkgs.writeText "password" "unused"}";
              };
              deadman = {
                enable = true;
                tokenFile = "${pkgs.writeText "token" "unused"}";
              };
            };
            services.ntfy-sh.environmentFile = lib.mkForce "${pkgs.writeText "ntfy-env" ""}";
            systemd.services = both { serviceConfig.ExecStart = lib.mkOverride 60 (program "old"); } // {
              ntfy-sh.wantedBy = lib.mkForce [ ];
            };
            # The test starts the dead-man itself, beside a run of the evaluator.
            systemd.timers.fleet-deadman.wantedBy = lib.mkForce [ ];
            specialisation = {
              changed.configuration.systemd.services = both {
                serviceConfig.ExecStart = lib.mkForce (program "new");
              };
              stopping.configuration.systemd.services = both {
                restartIfChanged = lib.mkForce true;
                serviceConfig.ExecStart = lib.mkForce (program "third");
              };
            };
          };
          testScript = ''
            UNITS = ("fleet-alert", "fleet-deadman")

            def runs(unit):
                return machine.succeed(f"cat /var/lib/{unit}/runs").splitlines()

            def begun(unit, program):
                machine.wait_until_succeeds(f"tail -n 1 /var/lib/{unit}/runs | grep -x '{program} began' >/dev/null", timeout=90)

            def switch_during(program, target):
                """Switch to target once both units run program, and return each unit's runs so far."""
                begun("fleet-alert", program)
                machine.succeed("systemctl start --no-block fleet-deadman.service")
                begun("fleet-deadman", program)
                machine.succeed(f"/run/booted-system/specialisation/{target}/bin/switch-to-configuration test >&2")
                return {unit: runs(unit) for unit in UNITS}

            with subtest("a switch that changes the evaluator and the dead-man lets their runs end"):
                before = switch_during("old", "changed")
                for unit in UNITS:
                    assert "new began" not in before[unit], (unit, before)
                    machine.wait_until_succeeds(f"grep -qx 'old ended' /var/lib/{unit}/runs", timeout=30)
                    machine.wait_until_succeeds(f"systemctl show -P Result {unit}.service | grep -x success >/dev/null", timeout=10)
                    machine.fail(f"journalctl -b -u {unit}.service | grep -E 'status=15|Failed with result'")
            with subtest("the next run of each is the new program"):
                machine.wait_until_succeeds("grep -qx 'new began' /var/lib/fleet-alert/runs", timeout=90)
                machine.succeed("systemctl start fleet-deadman.service")
                assert runs("fleet-deadman")[-2:] == ["new began", "new ended"], runs("fleet-deadman")
            with subtest("without restartIfChanged = false the switch kills the runs"):
                machine.wait_until_succeeds("grep -qx 'new ended' /var/lib/fleet-alert/runs", timeout=30)
                got = switch_during("new", "stopping")
                for unit in UNITS:
                    lines = got[unit]
                    at = len(lines) - 1 - lines[::-1].index("new began")
                    assert "new ended" not in lines[at + 1 :], (unit, got)
          '';
        };
      };
    };
}
