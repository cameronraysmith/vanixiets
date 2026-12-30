# vmTests.x86_64-linux.headscale; what it establishes stands in README.md.
# VLAN 1 is the internet, with documentation addresses, because the server's
# unit refuses private ones; VLAN 2 is in the place of the tincr mesh. Caddy
# serves one site per label cinnabar has, as its own module does.
{ inputs, config, ... }:
let
  inherit (config.flake.lib) fleet hosts;
  production = config.flake.lib.tailnet;
  nixosLib = import (inputs.nixpkgs + "/nixos/lib") { };
  public = {
    cinnabar = "203.0.113.1";
    pyrite = "203.0.113.2";
    phone = "203.0.113.3";
    acme = "203.0.113.4";
  };
in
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
      onInternet = name: {
        virtualisation.vlans = lib.mkDefault [ 1 ];
        networking = {
          useDHCP = false;
          interfaces.eth1.ipv4.addresses = lib.mkForce [
            {
              address = public.${name};
              prefixLength = 24;
            }
          ];
          interfaces.eth1.ipv6.addresses = lib.mkForce [ ];
          hosts = {
            ${public.cinnabar} = [ production.hostName ];
            ${public.acme} = [ "acme.test" ];
          };
        };
      };
      onMesh = name: {
        virtualisation.vlans = [
          1
          2
        ];
        networking.interfaces.eth2.ipv6.addresses = [
          {
            inherit (hosts.${name}) address;
            prefixLength = 64;
          }
        ];
      };
      directory = "${lib.fileset.toSource {
        root = ./.;
        fileset = ./headscale.nix;
      }}";
      # pebble makes its root at each start, so clients get it at run time.
      trustsPebble = {
        systemd.services.tailscaled.environment.SSL_CERT_FILE = "/var/lib/pebble-root.pem";
      };
    in
    {
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        headscale.class = "medium";
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        headscale = nixosLib.runTest {
          imports = [ inputs.clan-core.modules.nixosTest.clanTest ];
          hostPkgs = pkgs;
          node.pkgs = fleetPkgs;
          defaults = {
            _module.args.clan-core = inputs.clan-core;
            # The harness merges generated secrets into the directory, which
            # evaluation would have to build; no node here has a secret.
            clan.core.settings.directory = lib.mkForce directory;
          };
          name = "headscale";
          requiredFeatures = {
            kvm = true;
            nixos-test = true;
          };
          qemu.forceAccel = true;
          extraPythonPackages = lib.mkForce (_: [ ]);

          clan = {
            inherit directory;
            test.useContainers = false;
            modules.headscale = config.flake.clan.modules.headscale;
            inventory = {
              machines = lib.genAttrs [
                "cinnabar"
                "pyrite"
                "phone"
                "acme"
              ] (_: { });
              instances.tailnet = {
                module = {
                  name = "headscale";
                  input = "self";
                };
                roles.server.machines.cinnabar.settings = production // {
                  listenAddress = public.cinnabar;
                  # One with iptables and one with nftables, as in the fleet.
                  sshTargets = [
                    "cinnabar"
                    "pyrite"
                  ];
                };
                roles.peer.machines = {
                  cinnabar = { };
                  pyrite = { };
                  acme = { };
                };
              };
            };
          };

          nodes = {
            acme = {
              imports = [
                (inputs.nixpkgs + "/nixos/tests/common/acme/server")
                (onInternet "acme")
                trustsPebble
              ];
              # A host of the fleet that is no ssh target.
              services.openssh.enable = true;
            };
            cinnabar =
              { nodes, pkgs, ... }:
              {
                imports = [
                  (onInternet "cinnabar")
                  (onMesh "cinnabar")
                  trustsPebble
                ];
                # As on the real host, where `lo` carries the resolver too.
                networking.useNetworkd = true;
                system.switch.enable = true;
                # As modules/machines/nixos/cinnabar/caddy.nix sets them.
                boot.kernel.sysctl = {
                  "net.ipv4.ip_nonlocal_bind" = 1;
                  "net.ipv6.ip_nonlocal_bind" = 1;
                };
                services.headscale.settings.acme_url = "https://acme.test/dir";
                security.pki.certificateFiles = [ nodes.acme.test-support.acme.caCert ];
                services.caddy = {
                  enable = true;
                  virtualHosts = lib.listToAttrs (
                    map (
                      label:
                      lib.nameValuePair "${label}.${fleet.domain}" {
                        serverAliases = lib.tail (fleet.namesOf label);
                        listenAddresses = [ hosts.cinnabar.address ];
                        extraConfig = ''
                          tls internal
                          respond "${label}"
                        '';
                      }
                    ) hosts.cinnabar.services
                  );
                };
                # Hermes' dashboard, on the port it has on cinnabar.
                systemd.services.loopback-service = {
                  wantedBy = [ "multi-user.target" ];
                  serviceConfig.ExecStart = "${lib.getExe pkgs.python3} -m http.server --bind 127.0.0.1 18790";
                };
                services.openssh.enable = true;
                environment.systemPackages = [
                  pkgs.curl
                  pkgs.dig
                  pkgs.jq
                  pkgs.openssl
                  pkgs.python3
                  # Runs a command under the unit's address rules.
                  (pkgs.writeShellScriptBin "in-headscale-unit" ''
                    echo $$ > /sys/fs/cgroup/system.slice/headscale.service/cgroup.procs
                    exec "$@"
                  '')
                ];
              };
            pyrite =
              { pkgs, ... }:
              {
                imports = [
                  (onInternet "pyrite")
                  (onMesh "pyrite")
                  trustsPebble
                ];
                systemd.services.listener = {
                  wantedBy = [ "multi-user.target" ];
                  serviceConfig.ExecStart = "${lib.getExe pkgs.python3} -m http.server --bind :: 8000";
                };
                networking.nftables.enable = true;
                services.openssh.enable = true;
                # Open on every interface, the tailnet's included.
                networking.firewall.allowedTCPPorts = [ 8000 ];
                environment.systemPackages = [
                  pkgs.curl
                  pkgs.jq
                ];
              };
            phone =
              { pkgs, ... }:
              {
                imports = [
                  (onInternet "phone")
                  trustsPebble
                ];
                services.tailscale.enable = true;
                services.resolved.enable = true;
                environment.systemPackages = [
                  pkgs.curl
                  pkgs.dig
                  pkgs.jq
                  pkgs.netcat-openbsd
                ];
              };
          };

          testScript = ''
            import json

            server = "${public.cinnabar}"
            url = "https://${production.hostName}"
            service = "${production.serviceAddress}"
            mesh = "${hosts.cinnabar.address}"
            zone = "${fleet.domain}"
            zones = ${builtins.toJSON fleet.domains}
            labels = ${builtins.toJSON hosts.cinnabar.services}
            admitted = ${builtins.toJSON production.admitted}
            root = "/var/lib/caddy/.local/share/caddy/pki/authorities/local/root"


            def members():
                nodes = json.loads(cinnabar.succeed("headscale nodes list -o json")) or []
                return sorted(node["name"] for node in nodes)


            def site(machine, name, address):
                rc, out = machine.execute(
                    f"curl -s --max-time 5 --cacert /tmp/root.crt --resolve '{name}.{zone}:443:[{address}]' https://{name}.{zone}/"
                )
                print(f"{machine.name} {name} at {address}: rc={rc} {out}")
                return out if rc == 0 else None


            start_all()
            acme.wait_for_unit("pebble.service")
            acme.wait_for_open_port(15000)
            cinnabar.wait_for_unit("headscale.service")
            cinnabar.wait_for_open_port(443, server)
            cinnabar.wait_for_unit("caddy.service")
            pebble_root = acme.succeed("curl -sk https://127.0.0.1:15000/roots/0")
            for node in (cinnabar, pyrite, phone, acme):
                node.wait_for_unit("tailscaled.service")
                node.succeed(f"cat > /var/lib/pebble-root.pem <<'EOF'\n{pebble_root}\nEOF")
                node.succeed("systemctl restart tailscaled.service")

            with subtest("the certificate comes over 443 alone, without CAP_CHOWN"):
                phone.wait_until_succeeds(f"curl -sf --cacert /var/lib/pebble-root.pem {url}/health", timeout=60)
                caps = cinnabar.succeed("systemctl show -P CapabilityBoundingSet headscale.service").strip()
                assert caps == "cap_net_bind_service", caps

            with subtest("only 443 and 3478 answer from outside"):
                phone.succeed(f"nc -z -w 2 {server} 443")
                for port in (80, 9098, 18790, 50443):
                    phone.fail(f"nc -z -w 2 {server} {port}")
                udp = cinnabar.succeed("ss -Hlun 'sport = :3478'")
                assert f"{server}:3478" in udp, udp

            with subtest("headscale's user cannot read caddy's root key"):
                cinnabar.wait_until_succeeds(f"test -s {root}.key")
                cinnabar.succeed(f"runuser -u caddy -- cat {root}.key > /dev/null")
                cinnabar.fail(f"runuser -u headscale -- cat {root}.key")

            with subtest("headscale's unit reaches neither loopback nor the mesh"):
                cinnabar.succeed("in-headscale-unit curl -skf --max-time 3 -o /dev/null https://acme.test/dir")
                for target in ("http://127.0.0.1:18790/", "http://[${hosts.pyrite.address}]:8000/"):
                    ask = f"curl -sf --max-time 3 -o /dev/null '{target}'"
                    cinnabar.wait_until_succeeds(ask, timeout=30)
                    cinnabar.fail(f"in-headscale-unit {ask}")

            with subtest("asking to join makes nobody a member"):
                joins = {node.name: node.succeed("tailnet-join").splitlines()[-1] for node in (cinnabar, pyrite)}
                assert members() == [], members()

            with subtest("a registration under the wrong name is undone"):
                wrong = joins["pyrite"].replace("host pyrite", "host cinnabar")
                cinnabar.fail(wrong)
                assert members() == [], members()

            with subtest("hosts join, find each other and open no port"):
                cinnabar.succeed(joins["cinnabar"])
                pyrite.succeed("systemctl restart tailscaled.service")
                pyrite.wait_until_succeeds("tailscale status --json --peers=false | jq -e '.BackendState == \"NeedsLogin\"'", timeout=30)
                cinnabar.succeed(pyrite.succeed("tailnet-join").splitlines()[-1])
                assert members() == ["cinnabar", "pyrite"], members()
                for node, peer in ((cinnabar, "pyrite"), (pyrite, "cinnabar")):
                    node.wait_until_succeeds(f"tailscale ping -c 3 {peer}", timeout=60)
                pyrite_tailnet = pyrite.succeed("tailscale ip -4").strip()
                pyrite.succeed(f"curl -sf --max-time 3 -o /dev/null http://{pyrite_tailnet}:8000/")
                cinnabar.succeed(f"ping -c 1 -W 5 {pyrite_tailnet}")
                cinnabar.fail(f"curl -sf --max-time 3 -o /dev/null http://{pyrite_tailnet}:8000/")

            with subtest("no tailscale firewall rule and no forwarding on a host"):
                for node in (cinnabar, pyrite):
                    rules = node.succeed("(iptables-save; ip6tables-save; nft list ruleset) 2>/dev/null || true")
                    assert "tailnet-guard" in rules, rules
                    assert "ts-input" not in rules, rules
                    for family in ("ipv4", "ipv6"):
                        node.succeed(f"grep -qx 0 /proc/sys/net/{family}/conf/all/forwarding")

            root_crt = cinnabar.succeed(f"cat {root}.crt")
            for node in (phone, pyrite):
                node.succeed(f"cat > /tmp/root.crt <<'EOF'\n{root_crt}\nEOF")

            def phone_login(flags=""):
                phone.execute(f"tailscale up --login-server {url} --accept-routes {flags} > /tmp/up 2>&1 &")
                phone.wait_until_succeeds("tailscale status --json | jq -er '.AuthURL | select(. != \"\")'", timeout=60)
                return phone.succeed("tailscale status --json | jq -r .AuthURL").strip()

            with subtest("a phone cannot take the server's tag"):
                auth = phone_login("--advertise-tags=tag:server")
                rc, out = cinnabar.execute(f"tailnet-register phone ${lib.head production.operators} {auth} 2>&1")
                print(f"registering a phone that asks for tag:server: rc={rc} {out}")
                nodes = json.loads(cinnabar.succeed("headscale nodes list -o json"))
                tagged = [node["name"] for node in nodes if "tag:server" in (node.get("tags") or [])]
                assert tagged == ["cinnabar"], nodes
                for node in nodes:
                    if node["name"] not in ("cinnabar", "pyrite"):
                        cinnabar.succeed(f"headscale nodes delete --force --identifier {node['id']}")
                phone.succeed(
                    "systemctl stop tailscaled.service",
                    "find /var/lib/tailscale -mindepth 1 -delete",
                    "systemctl start tailscaled.service",
                )

            with subtest("a phone reaches the admitted services and nothing else"):
                auth = phone_login()
                cinnabar.fail(f"tailnet-register phone somebody {auth}")
                cinnabar.succeed(f"tailnet-register phone ${lib.head production.operators} {auth}")
                # By name through the system's resolver, as an app asks.
                for name in [f"{label}.{z}" for label in admitted for z in zones]:
                    phone.wait_until_succeeds(
                        f"curl -sf --max-time 5 --cacert /tmp/root.crt https://{name}/", timeout=60
                    )
                for label in labels:
                    # Caddy answers a host it has no site for with an empty page.
                    got = site(phone, label, service) or ""
                    assert got == (label if label in admitted else ""), f"{label}: {got}"
                    # The same site, asked for over the mesh.
                    assert site(pyrite, label, mesh) == label, label
                    assert site(phone, label, mesh) is None, label
                # A device keeps one name whichever network it is on.
                for label in admitted:
                    name = f"{label}.{zones[0]}"
                    pyrite.succeed(
                        f"curl -sf --max-time 5 --cacert /tmp/root.crt --resolve '{name}:443:[{mesh}]' https://{name}/"
                    )
                for name in [f"{label}.{z}" for label in admitted for z in zones]:
                    answer = phone.succeed(f"dig +short AAAA {name} @100.100.100.100").strip()
                    assert answer == service, answer
                phone.fail(f"curl -sf --max-time 3 -o /dev/null http://{pyrite_tailnet}:8000/")
                for port in (22, 80):
                    phone.fail(f"nc -z -w 2 {service} {port}")

            with subtest("a phone without UDP reaches the services through the relay"):
                cinnabar_tailnet = cinnabar.succeed("tailscale ip -4").strip()
                phone.wait_until_succeeds(f"tailscale ping -c 1 {cinnabar_tailnet} | grep -F 'via ${public.cinnabar}:'", timeout=60)
                phone.succeed(f"iptables -I OUTPUT -d {server} -p udp -j DROP", f"iptables -I INPUT -s {server} -p udp -j DROP")
                phone.wait_until_succeeds(
                    f"tailscale ping --until-direct=false -c 1 {cinnabar_tailnet} | grep -F 'via DERP'", timeout=90
                )
                phone.succeed(f"curl -sf --max-time 10 --cacert /tmp/root.crt https://ntfy.{zones[0]}/")
                phone.succeed(f"iptables -D OUTPUT -d {server} -p udp -j DROP", f"iptables -D INPUT -s {server} -p udp -j DROP")

            everyone = ["cinnabar", "phone", "pyrite"]
            with subtest("members stay members when headscale restarts"):
                assert members() == everyone, members()
                cinnabar.succeed("systemctl stop headscale.service")
                pyrite.succeed("tailscale ping -c 3 cinnabar")
                cinnabar.succeed("systemctl start headscale.service")
                cinnabar.wait_for_open_port(443, server)
                assert members() == everyone, members()
                pyrite.wait_until_succeeds("tailscale ping -c 3 cinnabar", timeout=60)

            with subtest("members stay members when cinnabar reboots"):
                cinnabar.shutdown()
                cinnabar.start()
                cinnabar.wait_for_unit("headscale.service")
                cinnabar.wait_for_open_port(443, server)
                cinnabar.wait_for_unit("caddy.service")
                # networkd owns `lo` for the phones' address; what stood there stays.
                cinnabar.succeed("ip -o addr show dev lo | grep -F 127.0.0.1/8", f"ip -o addr show dev lo | grep -F {service}/128")
                cinnabar.wait_until_succeeds("curl -sf --max-time 3 -o /dev/null http://127.0.0.1:18790/", timeout=30)
                assert cinnabar.succeed("dig +short A localhost @127.0.0.53").strip() == "127.0.0.1"
                for label in labels:
                    assert site(pyrite, label, mesh) == label, label
                assert members() == everyone, members()
                pyrite.wait_until_succeeds("tailscale ping -c 3 cinnabar", timeout=120)
                phone.wait_until_succeeds(
                    f"curl -sf --max-time 5 --cacert /tmp/root.crt https://ntfy.{zones[0]}/", timeout=120
                )

            with subtest("headscale can be closed by hand, against a release too"):
                switch = "/run/current-system/bin/switch-to-configuration test"
                answers = f"nc -z -w 3 {server} 443"
                dropin = "/run/systemd/system/headscale.service.d"
                # The commands of the runbook, development/operations/tailnet.md.
                close = (
                    f"mkdir -p {dropin}",
                    f"printf '[Unit]\\nConditionPathExists=/run/headscale-may-run\\n' > {dropin}/closed.conf",
                    "systemctl daemon-reload",
                    "systemctl stop headscale.service",
                )
                cinnabar.succeed("systemctl stop headscale.service")
                phone.fail(answers)
                cinnabar.succeed(switch)
                phone.wait_until_succeeds(answers, timeout=30)
                cinnabar.succeed(*close)
                cinnabar.succeed("systemctl start headscale.service", switch)
                cinnabar.fail("systemctl is-active headscale.service")
                phone.fail(answers)
                assert site(pyrite, "ntfy", mesh) == "ntfy"
                cinnabar.succeed(f"rm {dropin}/closed.conf", "systemctl daemon-reload", "systemctl start headscale.service")
                phone.wait_until_succeeds(answers, timeout=30)
                assert members() == everyone, members()

            with subtest("a host reaches sshd on the targets alone, a phone nowhere"):
                cinnabar.succeed(acme.succeed("tailnet-join").splitlines()[-1])
                for node in (cinnabar, pyrite, acme):
                    node.wait_for_open_port(22)

                # As an ordinary user, whom tailscaled has to let dial, and by the
                # full name, since these nodes' hosts files know the short one.
                def banner(source, target):
                    rc, out = source.execute(f"(sleep 3 | timeout 5 runuser -u nobody -- tailscale nc {target}.${production.baseDomain} 22) 2>/dev/null")
                    return out[:7]

                for source, target in ((acme, "cinnabar"), (acme, "pyrite"), (cinnabar, "pyrite"), (pyrite, "cinnabar")):
                    source.wait_until_succeeds(f"tailscale ping -c 3 {target}", timeout=60)
                    assert banner(source, target) == "SSH-2.0", f"{source.name} to {target}"
                cinnabar.succeed("tailscale ping -c 3 acme")
                assert banner(cinnabar, "acme") == ""
                for target in ("cinnabar", "pyrite", "acme"):
                    assert banner(phone, target) == "", target
                # By address too; the one for phones answers ssh to nobody.
                for address in (cinnabar_tailnet, pyrite_tailnet, service):
                    phone.fail(f"nc -z -w 3 {address} 22")
                acme.fail(f"timeout 5 bash -c 'exec 3<>/dev/tcp/{service}/22'")
                pyrite.succeed(f"curl -sf --max-time 3 -o /dev/null http://{pyrite_tailnet}:8000/")
                acme.fail("curl -sf --max-time 3 -o /dev/null http://$(tailscale ip -4 pyrite):8000/")

            with subtest("a policy that allows everything opens sshd on the targets and nothing else"):
                unit = cinnabar.succeed("systemctl show -P ExecStart headscale.service")
                script = unit.split("path=")[1].split(" ")[0]
                conf = cinnabar.succeed(f"grep -o '/nix/store/[^ ]*headscale.yaml' {script}").strip()
                policy = cinnabar.succeed(f"grep -o '/nix/store/[^ \"]*headscale-policy.json' {conf}").strip()
                cinnabar.succeed(
                    "mkdir -p /run/open /run/systemd/system/headscale.service.d",
                    f"jq '.acls = [{{action: \"accept\", src: [\"*\"], dst: [\"*:*\"]}}]' {policy} > /run/open/policy.json",
                    f"sed 's|{policy}|/run/open/policy.json|' {conf} > /run/open/headscale.yaml",
                    f"sed 's|{conf}|/run/open/headscale.yaml|' {script} > /run/open/start",
                    "chmod 755 /run/open/start",
                    "printf '[Service]\\nExecStart=\\nExecStart=/run/open/start\\n' > /run/systemd/system/headscale.service.d/open.conf",
                    "systemctl daemon-reload",
                    "systemctl restart headscale.service",
                )
                cinnabar.wait_for_open_port(443, server)
                cinnabar_tailnet = cinnabar.succeed("tailscale ip -4").strip()
                # A listener on 443 at another address of cinnabar.
                cinnabar.succeed(f"systemd-run --unit=other443 python3 -m http.server --bind {cinnabar_tailnet} 443")
                cinnabar.wait_until_succeeds(f"curl -sf --max-time 3 -o /dev/null http://{cinnabar_tailnet}:443/", timeout=30)
                # The policy has reached the hosts: their filters name every address.
                for node in (cinnabar, pyrite):
                    node.wait_until_succeeds("tailscale debug netmap | jq -e '[.PacketFilterRules[]?.DstPorts[]?.IP] | index(\"*\")'", timeout=60)
                phone.succeed(f"nc -z -w 3 {server} 22")
                phone.wait_until_succeeds(f"ping -c 1 -W 3 {cinnabar_tailnet}", timeout=60)
                # The guard cannot tell who asks, so the target's sshd is what
                # stands between a stranger and this port.
                assert banner(phone, "cinnabar") == "SSH-2.0"
                phone.fail(f"nc -z -w 3 {cinnabar_tailnet} 443")
                phone.fail(f"nc -z -w 3 {service} 22")
                pyrite.succeed(f"curl -sf --max-time 3 -o /dev/null http://{pyrite_tailnet}:8000/")
                cinnabar.fail(f"curl -sf --max-time 3 -o /dev/null http://{pyrite_tailnet}:8000/")
                assert site(phone, "ntfy", service) == "ntfy"

            with subtest("the certificate check tells untrusted, trusted and expiring apart"):
                check = "systemctl start headscale-certificate-check.service"
                journal = "journalctl -u headscale-certificate-check.service -o cat | tail -n 40"
                cinnabar.fail(check)
                assert "no certificate the system's roots vouch for" in cinnabar.succeed(journal)
                cinnabar.succeed("mount --bind /var/lib/pebble-root.pem $(readlink -f /etc/ssl/certs/ca-certificates.crt)")
                cinnabar.succeed(check)
                assert ": trusted, notAfter=" in cinnabar.succeed(journal)
                # Last, because it leaves the clock wrong.
                end = cinnabar.succeed(
                    f"openssl s_client -connect {server}:443 -servername ${production.hostName} < /dev/null 2>/dev/null"
                    " | openssl x509 -noout -enddate"
                ).strip().split("=")[1]
                cinnabar.succeed(f"date -s \"$(date -d '{end} - 10 days')\"")
                cinnabar.fail(check)
                assert "has not renewed its certificate" in cinnabar.succeed(journal)
          '';
        };
      };
    };
}
