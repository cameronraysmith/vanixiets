# vmTests.x86_64-linux.tuwunel-server-name-guard: the one-shot reset that
# moves a database made for another server name aside before tuwunel starts,
# in the unit flake.modules.nixos.tuwunel-server-name-guard that cinnabar
# imports. The container runs tuwunel with cinnabar's evaluated server name
# and state directory, so the check judges the units as deployed, sandbox
# included; the script's own cases are in
# checks.x86_64-linux.matrix-server-name-reset.
#
# Cases, in one start of the container and in order:
#   - no state directory (first start);
#   - a marker naming the configured server (kept, on the marker the first
#     start wrote);
#   - data without a marker (a database made before the marker);
#   - a marker naming another server.
# Each case after the first stops tuwunel and lays down its own data first.
# Each retirement lands beside the state directory and tuwunel then starts on
# an empty one.
#
# Containers: the units need an init system and its sandbox, not a kernel,
# boot or a network.
{ self, lib, ... }:
let
  reference = self.nixosConfigurations.cinnabar.config;
  tuwunel = reference.services.matrix-tuwunel;
  serverName = tuwunel.settings.global.server_name;
  state = "/var/lib/private/${tuwunel.stateDirectory}";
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
        tuwunel-server-name-guard = {
          class = "small";
          reason = "one container starts tuwunel once per case";
        };
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        tuwunel-server-name-guard = pkgs.testers.runNixOSTest {
          name = "tuwunel-server-name-guard";
          requiredFeatures = {
            nixos-test = true;
            uid-range = true;
          };
          node.pkgs = lib.mkForce fleetPkgs;
          containers.machine =
            { config, ... }:
            {
              imports = [ self.modules.nixos.tuwunel-server-name-guard ];
              # The guard the container runs is the one cinnabar deploys.
              assertions = [
                {
                  assertion =
                    config.systemd.services.tuwunel-server-name-guard.serviceConfig.ExecStart
                    == reference.systemd.services.tuwunel-server-name-guard.serviceConfig.ExecStart;
                  message = "tuwunel-server-name-guard: the container's ExecStart differs from cinnabar's";
                }
              ];
              services.matrix-tuwunel = {
                enable = true;
                inherit (tuwunel) stateDirectory;
                settings.global = {
                  inherit (tuwunel.settings.global)
                    server_name
                    address
                    port
                    allow_federation
                    trusted_servers
                    ;
                };
              };
              # Started by the test script, after it lays down each case.
              systemd.services.tuwunel.wantedBy = lib.mkForce [ ];
              # tuwunel refuses to start without a name server in
              # /etc/resolv.conf, and the container has none; with federation
              # off it sends no query to this one.
              networking.resolvconf.enable = false;
              environment.etc."resolv.conf".text = "nameserver ::1\n";
            };
          testScript = ''
            state = "${state}"
            new = "${serverName}"

            def start():
                status, _ = machine.execute("systemctl start tuwunel.service")
                if status != 0:
                    machine.execute("journalctl -u tuwunel.service -o cat --no-pager >&2")
                    raise AssertionError("tuwunel.service did not start")
                machine.wait_for_unit("tuwunel.service", timeout=30)

            def marker():
                return machine.succeed(f"cat {state}/.server-name").strip()

            def retired(name):
                return machine.succeed(f"find {state}.retired-{name}-* -maxdepth 0 -type d 2>/dev/null || true").split()

            machine.wait_for_unit("multi-user.target", timeout=30)

            with subtest("first start creates the state directory and marks it"):
                start()
                assert marker() == new, f"marker names {marker()}"
                assert retired("*") == [], f"retired on a first start: {retired('*')}"

            with subtest("a marker naming the configured server keeps the database"):
                machine.succeed("systemctl stop tuwunel.service", f"touch {state}/kept")
                start()
                machine.succeed(f"test -e {state}/kept")
                assert retired("*") == [], f"retired the current database: {retired('*')}"

            with subtest("data without a marker is retired"):
                machine.succeed(
                    "systemctl stop tuwunel.service",
                    f"rm {state}/.server-name",
                    f"touch {state}/unmarked-data",
                )
                start()
                [dest] = retired("unmarked")
                machine.succeed(f"test -e {dest}/unmarked-data", f"test ! -e {state}/unmarked-data")
                assert marker() == new, f"marker names {marker()}"

            with subtest("a marker naming another server is retired"):
                machine.succeed(
                    "systemctl stop tuwunel.service",
                    f"echo matrix.old > {state}/.server-name",
                    f"touch {state}/old-data",
                )
                start()
                [dest] = retired("matrix.old")
                machine.succeed(f"test -e {dest}/old-data", f"test ! -e {state}/old-data")
                assert marker() == new, f"marker names {marker()}"
          '';
        };
      };
    };
}
