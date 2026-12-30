# vmTests.x86_64-linux.tincr-mesh: the clan service `tincr` on QEMU nodes named
# after fleet members, so their addresses and names are the registry's.
# cinnabar is public (vlan 1) and answers the zone through
# flake.modules.nixos."mesh-dns/cinnabar", the fleet's own resolver module. The
# members pyrite and electrum sit behind separate MASQUERADE gateways (vlans 2
# and 3) on the pattern of tincr's nix/nixos-test-nat.nix, knowing only
# cinnabar's endpoint. mallory, on vlan 1, runs tincr with a key no host file
# declares and claims pyrite's address; electrum's own host file additionally
# claims magnetite's address, a subnet no peer's copy of electrum's host file
# grants. cinnabar and pyrite are `pq` peers and electrum a `default` one, so
# the mesh carries both key exchanges, as a fleet does whose servers take `pq`
# before its Macs.
# pixel11 joins by invitation with tincr's client. pixel7, a declared device
# on vlan 1, runs C tinc 1.1 (nixpkgs tinc_pre), as the Android app does. Its
# directory is as it is after the phone's join: tinc.conf and the other members'
# host files as pixel7's tincapp-network bundle holds them, and its own key and
# host file, which the bundle leaves to the join. The pq peers'
# files have their SPTPSCipher and SPTPSKex lines.
#
# Every machine's tincr-vanixiets var comes from the committed
# tincr-mesh/clan-vars (flake.lib.clanTestVarsFixture), written by the
# service's generator and regenerated with
# `nix run .#regenerate-clan-test-vars -- tincr-mesh`. The connections prove
# tincr loads keys that generator wrote when the directory was regenerated,
# not keys this build's generator writes. The generator still runs at build
# time in clanTest's vars-check and in the fixture's comparison, which fails
# the build when the committed files no longer match its declared files or
# the shape of its output.
#
# Non-gating, like every vmTest; it requires kvm, so it builds on pyrite.
{ inputs, config, ... }:
let
  inherit (config.flake.lib) mesh hosts;
  net = mesh.instance;
  nixosLib = import (inputs.nixpkgs + "/nixos/lib") { };
  snakeoil = import (inputs.tincr + "/nix/snakeoil-keys.nix");
  forgedSubnet = hosts.magnetite.address;

  gateway = lanVlan: {
    virtualisation.vlans = [
      1
      lanVlan
    ];
    # The firewall stays on, dropping unsolicited inbound as a home router
    # does. With it off, a probe from the other NAT that arrives first is
    # accepted by the gateway itself, and its conntrack entry takes the
    # gateway's port 655. The leaf's mapping then moves to another port, so
    # the punch aims at a port that is never mapped.
    networking = {
      useDHCP = false;
      nat = {
        enable = true;
        externalInterface = "eth1";
        internalInterfaces = [ "eth2" ];
      };
    };
  };

  behind =
    gatewayName: lanVlan:
    { nodes, pkgs, ... }:
    {
      virtualisation.vlans = [ lanVlan ];
      networking = {
        useDHCP = false;
        defaultGateway = {
          address = (builtins.head nodes.${gatewayName}.networking.interfaces.eth2.ipv4.addresses).address;
          interface = "eth1";
        };
      };
      environment.systemPackages = [ pkgs.dig ];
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
    {
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        tincr-mesh = {
          class = "medium";
          reason = "seven VMs boot before the first case, leaving too little of the small limit for the cases";
          # Measured peak of its QEMU processes, rounded up; the VMs are
          # configured with more than twice as much.
          guestMemoryMiB = 3584;
        };
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        tincr-mesh = nixosLib.runTest {
          imports = [
            inputs.clan-core.modules.nixosTest.clanTest
            config.flake.lib.clanTestVarsFixture
          ];
          hostPkgs = pkgs;
          node.pkgs = fleetPkgs;
          defaults._module.args.clan-core = inputs.clan-core;
          name = "tincr-mesh";
          requiredFeatures = {
            kvm = true;
            nixos-test = true;
          };
          qemu.forceAccel = true;
          # The harness adds clan-core's nixosTestLib, built against clan-core's
          # own nixpkgs, whose Python differs from this flake's; the script
          # uses none of it.
          extraPythonPackages = lib.mkForce (_: [ ]);

          clan = {
            directory = "${lib.fileset.toSource {
              root = ./.;
              fileset = ./tincr-mesh.nix;
            }}";
            test.useContainers = false;
            modules.tincr = config.flake.clan.modules.tincr;
            inventory = {
              machines = lib.genAttrs [
                "cinnabar"
                "pyrite"
                "electrum"
                "natpyrite"
                "natelectrum"
                "mallory"
                "pixel11"
                "pixel7"
              ] (_: { });
              instances.${net} = {
                module = {
                  name = "tincr";
                  input = "self";
                };
                roles.peer.settings.devices.pixel7.publicKey = snakeoil.beta.ed25519Public;
                roles.peer.machines = {
                  cinnabar.settings = {
                    endpoints = [ "cinnabar" ];
                    crypto = "pq";
                  };
                  pyrite.settings.crypto = "pq";
                  electrum = { };
                };
              };
            };
          };

          nodes = {
            cinnabar =
              { pkgs, ... }:
              {
                imports = [ config.flake.modules.nixos."mesh-dns/cinnabar" ];
                virtualisation.vlans = [ 1 ];
                environment.systemPackages = [ pkgs.tcpdump ];
              };
            natpyrite = gateway 2;
            natelectrum = gateway 3;
            pyrite = behind "natpyrite" 2;
            electrum = {
              imports = [ (behind "natelectrum" 3) ];
              services.tincr.networks.${net}.hosts.electrum = "Subnet = ${forgedSubnet}/128";
            };
            mallory =
              { config, nodes, ... }:
              {
                imports = [ inputs.tincr.nixosModules.tincr ];
                virtualisation.vlans = [ 1 ];
                services.tincr.networks.${net} = {
                  nodeName = "mallory";
                  ed25519PrivateKeyFile = "/etc/tincr-mallory/ed25519_key.priv";
                  connectTo = [ "cinnabar" ];
                  hosts = {
                    mallory = ''
                      Subnet = ${hosts.pyrite.address}/128
                      Ed25519PublicKey = ${snakeoil.gamma.ed25519Public}
                    '';
                    inherit (nodes.cinnabar.services.tincr.networks.${net}.hosts) cinnabar;
                  };
                };
                environment.etc."tincr-mallory/ed25519_key.priv" = {
                  text = snakeoil.gamma.ed25519Private;
                  mode = "0400";
                };
                # The script asks mallory's tincd to retry, as on the members.
                environment.systemPackages = [ config.services.tincr.package ];
              };
            pixel11 =
              { nodes, ... }:
              {
                virtualisation.vlans = [ 1 ];
                environment.systemPackages = [ nodes.cinnabar.services.tincr.package ];
              };
            # pixel7 is declared before it starts, so its directory is the
            # bundle's steady state after the phone's join: tinc.conf as
            # tincapp-network writes it, the key, and the rendered host files.
            # tinc-up stands in for tincapp's network.conf.
            pixel7 =
              {
                lib,
                nodes,
                pkgs,
                ...
              }:
              {
                virtualisation.vlans = [ 1 ];
                environment.systemPackages = [ pkgs.tinc_pre ];
                environment.etc = {
                  "tinc-pixel7/tinc.conf".text = ''
                    Name = pixel7
                    Mode = router
                    ExperimentalProtocol = yes
                    StrictSubnets = yes
                    AutoConnect = yes
                    Broadcast = no
                    LocalDiscovery = yes
                    ConnectTo = cinnabar
                  '';
                  "tinc-pixel7/tinc-up" = {
                    mode = "0755";
                    text = ''
                      #!/bin/sh
                      ${pkgs.iproute2}/bin/ip link set "$INTERFACE" up
                      ${pkgs.iproute2}/bin/ip -6 addr add ${hosts.pixel7.address}/64 dev "$INTERFACE"
                    '';
                  };
                  "tinc-pixel7/ed25519_key.priv" = {
                    text = snakeoil.beta.ed25519Private;
                    mode = "0400";
                  };
                }
                // lib.mapAttrs' (
                  name: text: lib.nameValuePair "tinc-pixel7/hosts/${name}" { inherit text; }
                ) nodes.cinnabar.services.tincr.networks.${net}.hosts;
                # The phone copies the bundle into tincapp's network directory.
                systemd.services.tincd-pixel7 = {
                  wantedBy = [ "multi-user.target" ];
                  after = [ "network.target" ];
                  serviceConfig = {
                    StateDirectory = "tinc-pixel7";
                    ExecStartPre = "${pkgs.coreutils}/bin/cp -rLT --remove-destination /etc/tinc-pixel7 /var/lib/tinc-pixel7";
                    ExecStart = "${pkgs.tinc_pre}/bin/tincd -c /var/lib/tinc-pixel7 --pidfile=/run/tincd-pixel7.pid -D -d 2";
                  };
                };
              };
          };

          testScript = ''
            import datetime
            import ipaddress
            import re
            from contextlib import contextmanager

            unit = "tincr-${net}.service"
            address = {
                "cinnabar": ipaddress.ip_address("${hosts.cinnabar.address}"),
                "pyrite": ipaddress.ip_address("${hosts.pyrite.address}"),
                "electrum": ipaddress.ip_address("${hosts.electrum.address}"),
                "pixel11": ipaddress.ip_address("${hosts.pixel11.address}"),
                "pixel7": ipaddress.ip_address("${hosts.pixel7.address}"),
            }
            forged = ipaddress.ip_address("${forgedSubnet}")

            @contextmanager
            def case(name):
                print(f"=== case {name}", flush=True)
                with subtest(name):
                    yield

            def subnets(node):
                """(address, owner) for every host subnet the node routes."""
                rows = []
                for line in node.succeed("tinc -n ${net} dump subnets").splitlines():
                    subnet, _, owner = line.partition(" owner ")
                    network = ipaddress.ip_network(subnet.split("#")[0])
                    if network.prefixlen == network.max_prefixlen:
                        rows.append((network.network_address, owner.strip()))
                return rows

            with case("the nodes start and the NATs isolate the members"):
                start_all()
                for node in (natpyrite, natelectrum):
                    node.wait_for_unit("multi-user.target")
                for node in (cinnabar, pyrite, electrum, mallory):
                    node.wait_for_unit(unit)
                pyrite.wait_until_succeeds("ping -4 -c1 -W2 cinnabar", timeout=60)
                electrum.wait_until_succeeds("ping -4 -c1 -W2 cinnabar", timeout=60)
                pyrite.fail("ping -4 -c1 -W1 electrum")
                # tincd backs off between attempts to reach cinnabar while the
                # gateways and cinnabar come up; now that both route, it tries
                # again at once.
                for node in (pyrite, electrum, mallory):
                    node.succeed("tinc -n ${net} retry")

            with case("members reach each other over the mesh with generated keys"):
                pyrite.wait_until_succeeds(f"ping -c1 -W2 {address['cinnabar']}", timeout=60)
                pyrite.wait_until_succeeds(f"ping -c1 -W2 {address['electrum']}", timeout=60)
                electrum.wait_until_succeeds(f"ping -c1 -W2 {address['pyrite']}", timeout=60)

            with case("the NATed members reach each other directly by UDP"):
                info: dict[str, str] = {}

                def direct(_: bool) -> bool:
                    pyrite.succeed(f"ping -c1 -W2 {address['electrum']}")
                    info["pyrite"] = pyrite.succeed("tinc -n ${net} info electrum")
                    info["electrum"] = electrum.succeed("tinc -n ${net} info pyrite")
                    return all("directly with UDP" in out for out in info.values())

                try:
                    retry(direct, timeout=datetime.timedelta(seconds=60))
                except Exception:
                    for gw in (natpyrite, natelectrum):
                        gw.execute("cat /proc/net/nf_conntrack >&2")
                    for node in (cinnabar, pyrite, electrum):
                        node.execute("tinc -n ${net} dump nodes >&2; ss -uanp >&2")
                    print(f"no direct UDP path: {info}", flush=True)
                    raise

            with case("the zone answers a member and a service name"):
                def aaaa(name):
                    out = pyrite.succeed(f"dig +short +tries=3 +time=5 AAAA {name} @{address['cinnabar']}").strip()
                    return ipaddress.ip_address(out)
                for domain in ${builtins.toJSON config.flake.lib.fleet.domains}:
                    assert aaaa(f"electrum.{domain}") == address["electrum"]
                    assert aaaa(f"ntfy.{domain}") == address["cinnabar"]

            with case("an undeclared key is refused at authentication"):
                cinnabar.wait_until_succeeds(f"journalctl -u {unit} | grep 'unknown identity' >/dev/null", timeout=60)
                for node in (cinnabar, pyrite, electrum):
                    owners = {owner for subnet, owner in subnets(node) if subnet == address["pyrite"]}
                    assert owners == {"pyrite"}, (node.name, owners)
                    assert "mallory" not in node.succeed("tinc -n ${net} dump nodes")

            with case("StrictSubnets: a declared node's undeclared subnet is ignored"):
                assert (forged, "electrum") in subnets(electrum), subnets(electrum)
                for node in (cinnabar, pyrite):
                    claimed = [owner for subnet, owner in subnets(node) if subnet == forged]
                    assert claimed == [], (node.name, claimed)

            with case("the invitation hook hands a device its derived address"):
                cinnabar.succeed("runuser -u tincr -- tinc -n ${net} invite pixel11")
                section = "/^Name = pixel11$/,/^Name = /{s/^Subnet = //p}"
                granted = cinnabar.succeed(f"cat /var/lib/tincr/${net}/invitations/* | sed -n '{section}'").split()
                assert [ipaddress.ip_network(s).network_address for s in granted] == [address["pixel11"]], granted

            with case("a device joins by invitation and cinnabar routes its address under StrictSubnets"):
                url = cinnabar.succeed("runuser -u tincr -- tinc -n ${net} invite pixel11").strip()
                pixel11.succeed(f"tinc -c /var/lib/pixel11 join {url} < /dev/null")
                pixel11.succeed("systemd-run --unit=tincd-pixel11 tincd -c /var/lib/pixel11 -D")
                cinnabar.wait_until_succeeds("grep -q '^Subnet' /var/lib/tincr/${net}/hosts/pixel11", timeout=30)
                # A redeploy restarts tincd (restartTriggers), which is when
                # StrictSubnets reads host files.
                cinnabar.systemctl(f"restart {unit}")
                cinnabar.wait_for_unit(unit)

                def routed(_: bool) -> bool:
                    reachable = cinnabar.succeed("tinc -n ${net} dump reachable nodes")
                    return "pixel11 " in reachable and (address["pixel11"], "pixel11") in subnets(cinnabar)

                retry(routed, timeout=datetime.timedelta(seconds=60))

            with case("a C tinc device reads the pq peers' host files and reaches every member"):
                c_tinc = "tinc -c /var/lib/tinc-pixel7 --pidfile=/run/tincd-pixel7.pid"
                pixel7.wait_for_unit("tincd-pixel7.service")
                pixel7.succeed(f"{c_tinc} retry")
                cinnabar.wait_until_succeeds("tinc -n ${net} dump edges | grep '^cinnabar to pixel7 ' >/dev/null", timeout=60)
                for node in (pyrite, electrum):
                    node.wait_until_succeeds(f"ping -c1 -W2 {address['pixel7']}", timeout=60)
                pixel7.succeed(f"ping -c1 -W2 {address['cinnabar']}")
                assert "SPTPSKex = x25519-mlkem768" in pixel7.succeed("cat /var/lib/tinc-pixel7/hosts/cinnabar")
                assert "SPTPSKex" not in pixel7.succeed("cat /var/lib/tinc-pixel7/hosts/pixel7")

            with case("a link between pq peers takes the hybrid exchange, a link to a default peer the classical one"):
                # The first two non-empty TCP segments each way carry the ID
                # line and the key exchange; the graph gossip that follows
                # them grows with the mesh and is left out. Only the hybrid
                # exchange puts the ML-KEM-768 encapsulation key, 1184 bytes,
                # or its ciphertext into them. The capture covers one
                # connection from the dial to cinnabar's edge to the node,
                # which cinnabar adds once the handshake completes.
                def largest_records(node, gateway, service) -> tuple[int, int]:
                    """Largest of the first two non-empty TCP segments the node sends cinnabar and receives from it."""
                    addresses = gateway.succeed("ip -o addr show dev eth1 scope global").splitlines()
                    sources = [line.split()[3].split("/")[0] for line in addresses]
                    hosts = " or ".join(f"host {source}" for source in sources)
                    edge = f"tinc -n ${net} dump edges | grep '^cinnabar to {node.name} ' >/dev/null"
                    capture = f"kex-{node.name}"
                    node.systemctl(f"stop {service}")
                    cinnabar.wait_until_fails(edge, timeout=30)
                    cinnabar.succeed(
                        f"systemd-run --unit={capture} --property=StandardOutput=file:/tmp/{capture}"
                        f" --property=StandardError=file:/tmp/{capture}.err"
                        f" /run/current-system/sw/bin/tcpdump --immediate-mode -nn -l -i eth1 'tcp port 655 and ({hosts})'"
                    )
                    cinnabar.wait_until_succeeds(f"grep -q 'listening on' /tmp/{capture}.err", timeout=30)
                    node.systemctl(f"start {service}")
                    cinnabar.wait_until_succeeds(edge, timeout=60)

                    def records() -> tuple[list[int], list[int]]:
                        sent: list[int] = []
                        received: list[int] = []
                        printed = cinnabar.succeed(f"cat /tmp/{capture}")
                        for src, size in re.findall(r" IP6? (\S+) > \S+: .*length (\d+)$", printed, re.M):
                            if int(size) > 0:
                                outgoing = any(src.startswith(f"{source}.") for source in sources)
                                (sent if outgoing else received).append(int(size))
                        return sent, received

                    # The edge follows the whole handshake, so its records are
                    # already captured; this waits only for tcpdump to print
                    # them.
                    retry(lambda _: all(len(r) >= 2 for r in records()), timeout=datetime.timedelta(seconds=10))
                    cinnabar.systemctl(f"stop {capture}")
                    sent, received = records()
                    return max(sent[:2]), max(received[:2])

                hybrid, _ = largest_records(pyrite, natpyrite, unit)
                classical, _ = largest_records(electrum, natelectrum, unit)
                device_sent, device_received = largest_records(pixel7, pixel7, "tincd-pixel7")
                segments = "largest of the first two non-empty TCP segments each way, which carry the ID line and the key exchange"
                print(f"{segments}: pyrite (pq) {hybrid} bytes, electrum (default) {classical} bytes", flush=True)
                print(f"{segments}: pixel7 (C tinc) sent {device_sent} bytes, received from cinnabar {device_received} bytes", flush=True)
                assert hybrid > 1184, f"pyrite to cinnabar, both pq: largest record {hybrid} bytes"
                assert classical < 1184, f"electrum to cinnabar, electrum default: largest record {classical} bytes"
                assert hybrid - classical > 1000, f"pq {hybrid} bytes against classical {classical} bytes"
                assert device_sent < 1184, f"pixel7 to cinnabar: largest record {device_sent} bytes"
                assert device_received < 1184, f"cinnabar to pixel7: largest record {device_received} bytes"

            with case("C tinc's fsck names only the pq peers' two lines it does not know"):
                # tincd reads every `Key = value` without checking names; only
                # the tinc CLI knows the variable table, so fsck shows what C
                # tinc makes of the pq peers' host files. Its one other notice
                # is the RSA key this Ed25519-only directory does not have.
                journal = pixel7.succeed("journalctl -u tincd-pixel7 -o cat")
                for line in journal.splitlines():
                    if re.search(r"(?i)sptps|unknown|invalid|error|warning|activated", line):
                        print(f"pixel7 tincd: {line}", flush=True)
                fsck = pixel7.succeed("tinc -c /var/lib/tinc-pixel7 --pidfile=/run/tincd-pixel7.pid fsck 2>&1")
                print(f"pixel7 tinc fsck:\n{fsck}", flush=True)
                unknown = re.findall(r"^WARNING: unknown variable (\S+) in \S+/hosts/(\S+) line \d+$", fsck, re.M)
                expected = [(line, peer) for peer in ("cinnabar", "pyrite") for line in ("SPTPSCipher", "SPTPSKex")]
                assert sorted(unknown) == sorted(expected), unknown
                others = [line for line in fsck.splitlines() if line and not line.startswith("WARNING: unknown variable ")]
                assert all(line.startswith("Unable to read RSA public key") for line in others), others
          '';
        };
      };
    };
}
