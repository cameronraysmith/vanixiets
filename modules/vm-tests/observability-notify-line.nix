# vmTests.x86_64-linux.observability-notify-line: the notice of a failed unit
# under a real systemd and journal, which name the failed run and hold its
# last line, and the timer that reports a suppressed failure later. Units,
# hooks and scripts are flake.modules.nixos.observability-notify's; only the
# sending is the test's, which writes each notice to a file.
# A container: nothing here needs a kernel, boot or a VLAN topology.
{ config, lib, ... }:
let
  inherit (config.flake.modules.nixos) observability-notify;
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
        observability-notify-line = {
          class = "medium";
          measured = false;
        };
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        observability-notify-line = pkgs.testers.runNixOSTest {
          name = "observability-notify-line";
          requiredFeatures = {
            nixos-test = true;
            uid-range = true;
          };
          node.pkgs = lib.mkForce (
            fleetPkgs.extend (
              final: _: {
                ntfy-send = final.writeShellScriptBin "ntfy-send" ''
                  printf '%s\n--\n' "$1" >> /var/lib/observability-notify/sent
                '';
              }
            )
          );
          containers.machine =
            let
              failing = text: {
                serviceConfig.Type = "oneshot";
                script = ''
                  ${text}
                  exit 1
                '';
              };
              offNetwork =
                setting:
                let
                  reach = pkgs.writeShellScript "reach" ''
                    : </dev/tcp/127.0.0.1/8099 && : >"/run/reached-by-$1"
                  '';
                in
                {
                  serviceConfig = setting // {
                    Type = "oneshot";
                    ExecStart = "-${reach} %p-itself";
                    # Run as the module runs its hooks.
                    ExecStartPost = "-+${reach} %p-hook";
                  };
                };
            in
            {
              imports = [ observability-notify ];
              services.observability-notify.units = [
                "queue-delivery-probe"
                "greptimedb-schema"
                "devloop-reconcile"
                "stopped-by-hand"
              ];
              systemd.sockets.listener.socketConfig.ListenStream = "127.0.0.1:8099";
              systemd.services = {
                queue-delivery-probe = failing ''
                  [ ! -e /run/repaired ] || exit 0
                  echo "queue-delivery-probe: journalctl exited $(cat /run/status)" >&2
                '';
                greptimedb-schema = failing ''
                  echo "greptimedb-schema: an earlier line" >&2
                  echo "planted by another program" >&2
                '';
                # What the resolve hooks reach from a unit that is kept off the
                # network in one way or the other. Each leaves a file if so.
                families-restricted = offNetwork { RestrictAddressFamilies = "none"; };
                network-private = offNetwork { PrivateNetwork = true; };
                listener.serviceConfig.ExecStart = "${pkgs.coreutils}/bin/sleep infinity";
                devloop-reconcile = failing "echo 'devloop-reconcile: planted' >&2";
                stopped-by-hand = lib.recursiveUpdate (failing "") {
                  serviceConfig = {
                    Restart = "on-failure";
                    RestartSec = 600;
                  };
                };
              };
            };
          testScript = ''
            SENT = "/var/lib/observability-notify/sent"

            def notice_of(unit):
                """The notice of one failed run of unit."""
                machine.succeed(f"rm -rf {SENT} /var/lib/observability-notify/last-failed /var/lib/observability-notify/{unit}.service")
                machine.fail(f"systemctl start {unit}.service")
                machine.wait_until_succeeds(f"grep -qx -- -- {SENT}", timeout=30)
                return machine.succeed(f"cat {SENT}").removesuffix("\n--\n")

            machine.wait_for_unit("multi-user.target")
            with subtest("the notice has the last line of the run that failed"):
                for status in ("2", "3"):
                    machine.succeed(f"echo {status} > /run/status")
                    got = notice_of("queue-delivery-probe")
                    assert got == f"FAILED queue-delivery-probe.service on machine\nqueue-delivery-probe: journalctl exited {status}", got
            with subtest("a resolve hook has the network where only address families are restricted"):
                machine.succeed("systemctl start listener.socket", "systemctl start families-restricted.service network-private.service")
                got = machine.succeed("ls /run | grep '^reached-by-'").split()
                assert got == ["reached-by-families-restricted-hook"], got
            with subtest("a last line that is not the program's own is not sent, nor an earlier one"):
                got = notice_of("greptimedb-schema")
                assert got == "FAILED greptimedb-schema.service on machine", got
            with subtest("a unit that is not listed has no line"):
                got = notice_of("devloop-reconcile")
                assert got == "FAILED devloop-reconcile.service on machine", got
            with subtest("a suppressed failure is reported when the 15 minutes are over, if the unit is still failed"):
                STATE = "/var/lib/observability-notify"
                TIMERS = "systemctl list-units --all --plain --no-legend 'observability-notify-recheck-*.timer'"

                def suppressed(unit, runs):
                    """One failed run of unit, the given one of its episode, which is suppressed."""
                    machine.succeed(f"systemctl start --no-block {unit}.service")
                    machine.wait_until_succeeds(f"grep -qx 'suppressed [0-9]* {runs}' {STATE}/{unit}.service", timeout=30)
                    # A start would join a notifier that still runs.
                    machine.wait_until_succeeds(f"test $(systemctl show -P ActiveState observability-notify@{unit}.service.service) = inactive", timeout=30)

                # As if each unit's last FAILED were posted 800 s ago, which
                # leaves 100 s for the failures below.
                machine.succeed(
                    f"rm -f {SENT} {STATE}/queue-delivery-probe.service",
                    f"mkdir -p {STATE}/last-failed",
                    f"for unit in queue-delivery-probe stopped-by-hand; do echo $(($(date +%s) - 800)) > {STATE}/last-failed/$unit.service; done",
                )
                suppressed("stopped-by-hand", 1)
                machine.succeed("systemctl stop stopped-by-hand.service")
                for runs, status in ((1, "4"), (2, "5")):
                    machine.succeed(f"echo {status} > /run/status")
                    suppressed("queue-delivery-probe", runs)
                timers = machine.succeed(TIMERS).splitlines()
                assert len(timers) == 2, timers
                machine.fail(f"test -e {SENT}")
                machine.wait_until_succeeds(f"grep -qx -- -- {SENT}", timeout=150)
                machine.wait_until_succeeds(f"test -z \"$({TIMERS})\"", timeout=30)
                machine.wait_until_succeeds(f"grep -qx 'posted [0-9]* 2' {STATE}/queue-delivery-probe.service", timeout=30)
                machine.succeed("touch /run/repaired", "systemctl start queue-delivery-probe.service")
                got = machine.succeed(f"cat {SENT}")
                assert got == (
                    "FAILED queue-delivery-probe.service on machine\nqueue-delivery-probe: journalctl exited 5\n--\n"
                    "RESOLVED queue-delivery-probe.service on machine\n--\n"
                ), got
          '';
        };
      };
    };
}
