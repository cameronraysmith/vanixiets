# vmTests.x86_64-linux.host-sampler: a sampled QEMU VM running the sender
# and a receiver VM, on a link with IPv6 addresses only and addressed by
# names that resolve only to them, as the mesh names do. Cases:
#   - samples and echo replies arrive;
#   - a paused sender is a stall while echoes keep the host from silence;
#   - a receiver restart records no boot twice;
#   - a crashed host goes silent, then its next boot is recorded unclean, with
#     echoes stopped with the samples, and posted;
#   - a clean reboot is recorded clean.
# The post reaches no ntfy here: the test sees the posting process.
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
        host-sampler.class = "medium";
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        host-sampler = pkgs.testers.runNixOSTest {
          name = "host-sampler";
          requiredFeatures = {
            kvm = true;
            nixos-test = true;
          };
          node.pkgs = lib.mkForce fleetPkgs;
          defaults =
            { nodes, ... }:
            {
              networking.interfaces.eth1.ipv4.addresses = lib.mkForce [ ];
              networking.hosts = lib.mapAttrs' (
                name: node: lib.nameValuePair node.networking.primaryIPv6Address [ "${name}.mesh" ]
              ) nodes;
            };
          nodes.sampled = {
            imports = [ self.modules.nixos.host-sampler-sender ];
            services.hostSampler.sender.to = "receiver.mesh:47919";
          };
          nodes.receiver = {
            imports = [ self.modules.nixos.host-sampler-receiver ];
            services.hostSampler.receiver = {
              hosts.sampled.echoAddress = "sampled.mesh";
              firewallInterfaces = [ "eth1" ];
              topic = "host-sampler-test";
              tokenFile = null;
            };
          };
          testScript = ''
            import json

            state = "/var/lib/host-sampler/sampled"

            def records(kind):
                out = receiver.succeed(f"cat {state}/*.jsonl")
                return [r for r in map(json.loads, out.splitlines()) if r["k"] == kind]

            def boots():
                out = receiver.succeed(f"cat {state}/boots.jsonl 2>/dev/null || true")
                return [json.loads(line) for line in out.splitlines()]

            def status():
                return json.loads(receiver.succeed("cat /run/host-sampler/sampled.json"))

            start_all()
            receiver.wait_for_unit("host-sampler-receiver.service")
            sampled.wait_for_unit("host-sampler-sender.service")

            with subtest("the link and the names are IPv6 only"):
                for node, peer in ((receiver, "sampled.mesh"), (sampled, "receiver.mesh")):
                    node.fail("ip -4 -o addr show dev eth1 | grep inet >/dev/null")
                    addresses = node.succeed(f"getent ahosts {peer} | cut -d' ' -f1 | sort -u").split()
                    assert addresses and all(":" in a for a in addresses), addresses

            with subtest("samples and echo replies arrive"):
                receiver.wait_until_succeeds(f"test $(grep -c '\"k\":\"s\"' {state}/*.jsonl) -ge 3", timeout=30)
                receiver.wait_until_succeeds(f"test $(grep -c '\"k\":\"e\"' {state}/*.jsonl) -ge 3", timeout=30)
                s = records("s")[-1]
                assert s["h"] == "sampled" and s["psi"]["memory"] is not None and s["mem"][0] > 0, s
                assert s["late"] < 1000 and s["free"] > 0 and (s["ping"] is None or s["ping"] >= 0), s
                assert status()["silent"] is False

            with subtest("a paused sender is a stall, and echoes keep the host from silence"):
                sampled.succeed("systemctl kill -s STOP host-sampler-sender.service")
                sampled.sleep(8)
                sampled.succeed("systemctl kill -s CONT host-sampler-sender.service")
                receiver.wait_until_succeeds(f"grep '\"k\":\"stall\"' {state}/*.jsonl | grep late >/dev/null", timeout=10)
                assert records("silent") == [], records("silent")

            with subtest("a receiver restart records no boot twice"):
                before = len(records("s"))
                receiver.succeed("systemctl restart host-sampler-receiver.service")
                receiver.wait_until_succeeds(f"test $(grep -c '\"k\":\"s\"' {state}/*.jsonl) -ge {before + 3}", timeout=30)
                assert boots() == [], boots()

            with subtest("a crashed host goes silent, then its next boot is unclean and posted"):
                old = records("s")[-1]["b"]
                sampled.crash()
                receiver.wait_until_succeeds(
                    "grep -q '\"silent\": true' /run/host-sampler/sampled.json", timeout=40
                )
                silent = records("silent")[-1]
                assert silent["lastEcho"] - silent["lastSample"] < 5, silent
                sampled.start()
                sampled.wait_for_unit("host-sampler-sender.service")
                receiver.wait_until_succeeds(f"test -s {state}/boots.jsonl", timeout=60)
                r = boots()[-1]
                assert r["previous"] == old and r["end"] == "unclean" and r["samples"], r
                assert r["echoAfterSample"] < 5, r
                # The receiver records a boot at once, but writes its status
                # file once a second.
                receiver.wait_until_succeeds(
                    "grep -q '\"silent\": false' /run/host-sampler/sampled.json", timeout=10
                )
                receiver.wait_until_succeeds("pgrep -f 'host-sampler-post.*ended without a clean stop'", timeout=10)

            with subtest("a clean reboot is recorded clean"):
                sampled.shutdown()
                sampled.start()
                sampled.wait_for_unit("host-sampler-sender.service")
                receiver.wait_until_succeeds(f"test $(wc -l < {state}/boots.jsonl) -eq 2", timeout=60)
                assert boots()[-1]["end"] == "clean", boots()[-1]
          '';
        };
      };
    };
}
