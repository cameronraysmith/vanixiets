# vmTests.x86_64-linux.ntfy-restart: ntfy as flake.modules.nixos.ntfy-server
# configures it, killed once with SIGKILL. systemd starts it again, and an
# alert published afterwards reaches an anonymous subscriber, beside the one
# published before the kill. An anonymous message to the same topic is
# refused with 403. The token and password hash are made here, since
# the test has no clan vars.
# A container: nothing here needs a kernel, boot or a VLAN topology.
{ config, lib, ... }:
let
  inherit (config.flake.modules.nixos) ntfy-server secrets;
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
      credentials =
        pkgs.runCommand "ntfy-restart-credentials" { nativeBuildInputs = [ fleetPkgs.ntfy-sh ]; }
          ''
            mkdir $out
            token="$(ntfy token generate)"
            hash="$(printf 'test\ntest\n' | ntfy user hash)"
            printf 'Authorization: Bearer %s\n' "$token" > $out/header
            printf 'NTFY_AUTH_USERS=alerter:%s:user\nNTFY_AUTH_TOKENS=alerter:%s\n' "$hash" "$token" > $out/ntfy-env
          '';
    in
    {
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        ntfy-restart = {
          class = "medium";
          measured = false;
        };
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        ntfy-restart = pkgs.testers.runNixOSTest {
          name = "ntfy-restart";
          requiredFeatures = {
            nixos-test = true;
            uid-range = true;
          };
          node.pkgs = lib.mkForce fleetPkgs;
          containers.server =
            { pkgs, ... }:
            {
              imports = [
                secrets
                ntfy-server
              ];
              services.ntfy-sh.environmentFile = lib.mkForce "${credentials}/ntfy-env";
              environment.systemPackages = [ pkgs.curl ];
            };
          testScript = ''
            import json

            url = "http://[::1]:2586"

            def show(prop):
                return server.succeed(f"systemctl show -P {prop} ntfy-sh.service").strip()

            def publish(message):
                server.succeed(f"curl -sSf -H @${credentials}/header -d '{message}' {url}/fleet-alerts")

            def received():
                lines = server.succeed(f"curl -sSf '{url}/fleet-alerts/json?poll=1'").splitlines()
                return [json.loads(line)["message"] for line in lines]

            server.start()
            server.wait_until_succeeds(f"curl -sf {url}/v1/health")
            with subtest("an alert arrives before the kill"):
                publish("before")
                assert received() == ["before"], received()
            with subtest("an anonymous message to the alert topic is refused"):
                code = server.succeed(f"curl -s -o /dev/null -w '%{{http_code}}' -d anonymous {url}/fleet-alerts")
                assert code == "403", code
            with subtest("ntfy killed with SIGKILL comes back and carries the next alert"):
                killed = show("MainPID")
                server.succeed("systemctl kill --signal=SIGKILL ntfy-sh.service")
                server.wait_until_succeeds("test $(systemctl show -P NRestarts ntfy-sh.service) = 1")
                server.wait_until_succeeds(f"curl -sf {url}/v1/health")
                assert show("MainPID") != killed, killed
                publish("after")
                assert received() == ["before", "after"], received()
          '';
        };
      };
    };
}
