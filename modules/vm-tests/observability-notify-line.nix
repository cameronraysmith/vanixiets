# vmTests.x86_64-linux.observability-notify-line: the notice of a failed unit
# under a real systemd and journal, which name the failed run and hold its
# last line. Units and hooks are flake.modules.nixos.observability-notify's;
# only the sending is the test's, which writes each notice to a file.
# A container: nothing here needs a kernel, boot or a VLAN topology.
{ config, lib, ... }:
let
  inherit (config.flake.modules.nixos) observability-notify;
  inherit (config.flake.lib) observabilityNotifyScripts;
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
          node.pkgs = lib.mkForce fleetPkgs;
          containers.machine =
            { config, pkgs, ... }:
            let
              scripts = observabilityNotifyScripts pkgs {
                ntfySend = pkgs.writeShellScript "ntfy-send-to-file" ''
                  printf '%s\n--\n' "$1" >> /var/lib/observability-notify/sent
                '';
                stampDir = "/var/lib/observability-notify";
                hostName = config.networking.hostName;
                journalctl = "${config.systemd.package}/bin/journalctl";
              };
              failing = text: {
                serviceConfig.Type = "oneshot";
                script = ''
                  ${text}
                  exit 1
                '';
              };
            in
            {
              imports = [ observability-notify ];
              services.observability-notify.units = [
                "queue-delivery-probe"
                "greptimedb-schema"
                "devloop-reconcile"
              ];
              systemd.services = {
                queue-delivery-probe = failing "echo 'queue-delivery-probe: journalctl exited '$(cat /run/status) >&2";
                greptimedb-schema = failing ''
                  echo "greptimedb-schema: an earlier line" >&2
                  echo "planted by another program" >&2
                '';
                devloop-reconcile = failing "echo 'devloop-reconcile: planted' >&2";
                "observability-notify@".serviceConfig.ExecStart = lib.mkForce "${scripts.failedRetry} %i";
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
            with subtest("a last line that is not the program's own is not sent, nor an earlier one"):
                got = notice_of("greptimedb-schema")
                assert got == "FAILED greptimedb-schema.service on machine", got
            with subtest("a unit that is not listed has no line"):
                got = notice_of("devloop-reconcile")
                assert got == "FAILED devloop-reconcile.service on machine", got
          '';
        };
      };
    };
}
