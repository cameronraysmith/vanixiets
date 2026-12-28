# Which of ZeroTier's two ports a neighbor reaches, on each firewall backend.
# `exposed` lacks the module under test and shows that the peer's probe can
# get an answer. UDP is asked by ZeroTier: the peer orbits a server as a moon.
# A server knows nothing of the peer before its first packet, so an answer
# shows that the firewall accepted that packet.
{ config, lib, ... }:
let
  inherit (config.flake.modules.nixos) zerotier-control-port;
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
        zerotier-control-port.class = "small";
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        zerotier-control-port = pkgs.testers.runNixOSTest (
          { config, ... }:
          let
            node =
              { pkgs, ... }:
              {
                services.zerotierone.enable = true;
                environment.systemPackages = [
                  pkgs.curl
                  pkgs.jq
                ];
              };
            server = {
              imports = [ node ];
              networking.firewall = {
                allowedTCPPorts = [ 9993 ];
                allowedUDPPorts = [ 9993 ];
              };
            };
            addressesOf =
              name:
              let
                inherit (config.containers.${name}) networking;
              in
              {
                ipv4 = networking.primaryIPAddress;
                ipv6 = networking.primaryIPv6Address;
              };
          in
          {
            name = "zerotier-control-port";
            requiredFeatures = {
              nixos-test = true;
              uid-range = true;
            };
            node.pkgs = lib.mkForce fleetPkgs;
            containers = {
              closed.imports = [
                server
                zerotier-control-port
              ];
              closednft = {
                imports = [
                  server
                  zerotier-control-port
                ];
                networking.nftables.enable = true;
                # Its rule needs a kernel module that a container cannot load.
                networking.firewall.checkReversePath = false;
              };
              exposed.imports = [ server ];
              peer.imports = [ node ];
            };
            testScript = ''
              import json

              addresses = json.loads("""${
                builtins.toJSON (
                  lib.genAttrs [
                    "closed"
                    "closednft"
                    "exposed"
                  ] addressesOf
                )
              }""")
              closed_servers = (closed, closednft)


              def ask(node, host, path="/health"):
                  """curl's exit code and the HTTP status of the control port."""
                  code, out = node.execute(
                      f"curl -s --max-time 3 -o /dev/null -w '%{{http_code}}' 'http://{host}:9993{path}'"
                  )
                  return code, out.strip()


              def hosts(node):
                  own = addresses[node.name]
                  return own["ipv4"], f"[{own['ipv6']}]"


              start_all()
              for node in (closed, closednft, exposed, peer):
                  node.wait_for_unit("zerotierone.service")
                  node.wait_until_succeeds("zerotier-cli info", timeout=60)
              for node in (closed, closednft, exposed):
                  own = addresses[node.name]
                  peer.wait_until_succeeds(f"ping -c 1 -W 1 {own['ipv4']}", timeout=30)
                  peer.wait_until_succeeds(f"ping -c 1 -W 1 {own['ipv6']}", timeout=30)

              with subtest("without the module the control port answers a neighbor"):
                  for host in hosts(exposed):
                      assert ask(peer, host) == (0, "401"), ask(peer, host)

              with subtest("with it a neighbor gets no answer"):
                  for node in closed_servers:
                      for host in hosts(node):
                          # The daemon listens there: the server itself is answered.
                          assert ask(node, host) == (0, "401"), ask(node, host)
                          # 28: no answer within the time, as from a dropped packet.
                          assert ask(peer, host) == (28, "000"), ask(peer, host)

              with subtest("the control port answers on loopback"):
                  for node in closed_servers:
                      for host in ("127.0.0.1", "[::1]"):
                          assert ask(node, host) == (0, "200"), ask(node, host)
                      node.succeed("zerotier-cli info", "zerotier-cli listpeers")

              with subtest("ZeroTier answers a neighbor over UDP"):
                  for node in closed_servers:
                      endpoint = f"{addresses[node.name]['ipv4']}/9993"
                      node.succeed(
                          "zerotier-idtool initmoon /var/lib/zerotier-one/identity.public"
                          f" | jq '.roots[0].stableEndpoints = [\"{endpoint}\"]' > /tmp/moon.json",
                          "cd /tmp && zerotier-idtool genmoon moon.json",
                      )
                      moon = node.succeed("jq -r .id /tmp/moon.json").strip()
                      name = node.succeed("basename /tmp/*.moon").strip()
                      world = node.succeed(f"base64 -w0 /tmp/{name}").strip()
                      peer.succeed(
                          "mkdir -p /var/lib/zerotier-one/moons.d",
                          f"base64 -d <<< '{world}' > /var/lib/zerotier-one/moons.d/{name}",
                          f"zerotier-cli orbit {moon} {moon}",
                      )
                      peer.wait_until_succeeds(
                          "zerotier-cli -j listpeers | jq -e"
                          f" 'any(.[]; .address == \"{moon}\" and .latency >= 0"
                          f" and any(.paths[]; .active and .address == \"{endpoint}\"))'",
                          timeout=90,
                      )
            '';
          }
        );
      };
    };
}
