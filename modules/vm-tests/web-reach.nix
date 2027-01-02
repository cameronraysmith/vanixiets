# vmTests.x86_64-linux.web-reach: who gets an answer from an invented mesh
# service app.test beside an open one. VLAN 1 is the public network; VLAN 2
# stands in for the tincr mesh with addresses from its real prefix, so
# nothing here shows that tincr delivers only members' packets
# (vmTests.x86_64-linux.tincr-mesh does). The frame policy is also asked for
# at every location of magnetite's services that send none themselves, with a
# stub behind them.
{
  config,
  lib,
  self,
  ...
}:
let
  inherit (config.flake.lib) mesh webReach webReachProbe;
  inherit (config.flake.modules.nixos) base-web-reach;
  meshAddressOf = mesh.addressOf mesh.instance;
  meshInterface = name: {
    virtualisation.vlans = [
      1
      2
    ];
    networking.interfaces.eth2.ipv6.addresses = [
      {
        address = meshAddressOf name;
        prefixLength = 64;
      }
    ];
  };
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
        web-reach.class = "medium";
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        web-reach = pkgs.testers.runNixOSTest (
          { config, ... }:
          let
            server = config.containers.server.networking;
            stub = "http://127.0.0.1:9000";
            # magnetite's locations, each in front of the stub.
            framedHosts =
              lib.mapAttrs
                (_: vhost: {
                  enableACME = true;
                  forceSSL = true;
                  locations = lib.mapAttrs (_: location: {
                    inherit (location) return alias extraConfig;
                    proxyPass = lib.mapNullable (_: stub) location.proxyPass;
                  }) vhost.locations;
                })
                (
                  lib.getAttrs [
                    "mq.scientistexperience.net"
                    "nixbot.scientistexperience.net"
                    "obs.scientistexperience.net"
                    "omni.scientistexperience.net"
                  ] self.nixosConfigurations.magnetite.config.services.nginx.virtualHosts
                );
            framedPaths = lib.mapAttrs (
              _: vhost:
              map (path: if lib.hasPrefix "~ ^/metrics" path then "/metrics" else lib.removePrefix "= " path) (
                lib.attrNames vhost.locations
              )
            ) framedHosts;
            public4 = server.primaryIPAddress;
            public6 = server.primaryIPv6Address;
            probeConfig = pkgs.writeText "web-reach-probe.json" (
              builtins.toJSON (
                webReachProbe.config {
                  # The first gives no answer.
                  publicResolvers = [
                    "192.0.2.53"
                    public4
                  ];
                  meshResolvers = [ public4 ];
                  meshOnly =
                    map
                      (name: {
                        inherit name;
                        publicName = "server.test";
                        publicIPv6 = public6;
                      })
                      [
                        "app.test"
                        "open.test"
                      ];
                  sites =
                    lib.mapAttrs
                      (name: reach: {
                        inherit reach;
                        visit = {
                          path = "/";
                          text = "This is ${name}";
                        };
                        authority = if name == "own.test" then "${own}/cert.pem" else null;
                      })
                      {
                        "app.test" = "everyone";
                        "down.test" = "everyone";
                        "expired.test" = "everyone";
                        "inside.test" = "mesh";
                        "nameless.test" = "everyone";
                        "open.test" = "everyone";
                        "outside.test" = "everyone";
                        "own.test" = "mesh";
                        "untrusted.test" = "mesh";
                        "words.test" = "everyone";
                      };
                }
              )
            );
            # It is trusted like the others, so only its end is wrong.
            expired = pkgs.runCommand "expired.test" { nativeBuildInputs = [ pkgs.openssl ]; } ''
              mkdir $out
              openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes \
                -subj /CN=expired.test -addext subjectAltName=DNS:expired.test \
                -not_before 20200101000000Z -not_after 20200201000000Z \
                -keyout $out/key.pem -out $out/cert.pem
            '';
            # No client trusts it, and the probe takes it as the authority.
            own = pkgs.runCommand "own.test" { nativeBuildInputs = [ pkgs.openssl ]; } ''
              mkdir $out
              openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 36500 \
                -subj /CN=own.test -addext subjectAltName=DNS:own.test,DNS:untrusted.test \
                -keyout $out/key.pem -out $out/cert.pem
            '';
            signedByOwn = name: {
              onlySSL = true;
              sslCertificate = "${own}/cert.pem";
              sslCertificateKey = "${own}/key.pem";
              locations."/".return = ''200 "This is ${name}"'';
            };
            says = text: {
              enableACME = true;
              forceSSL = true;
              locations."/".return = "200 \"${text}\"";
            };
          in
          {
            name = "web-reach";
            requiredFeatures = {
              nixos-test = true;
              uid-range = true;
            };
            node.pkgs = lib.mkForce fleetPkgs;
            containers = {
              server = {
                imports = [
                  base-web-reach
                  (meshInterface "server")
                ];
                vanixiets.webReach.meshOnly = {
                  "app.test" = [ ];
                  "inside.test" = [ ];
                };
                security.acme = {
                  acceptTerms = true;
                  defaults = {
                    email = "test@example.org";
                    server = "https://127.0.0.1:1/directory";
                  };
                };
                services.nginx = {
                  enable = true;
                  recommendedProxySettings = true;
                  virtualHosts = framedHosts // {
                    "app.test".locations = {
                      "/".proxyPass = "http://127.0.0.1:9000";
                      "/returns".return = "200 returned";
                      "/down".proxyPass = "http://127.0.0.1:9";
                      "/allows" = {
                        proxyPass = "http://127.0.0.1:9000";
                        extraConfig = "allow all;";
                      };
                    };
                    "open.test" = says "open";
                    "inside.test".locations."/".return = ''200 "This is inside.test"'';
                    "outside.test" = says "This is outside.test";
                    "own.test" = signedByOwn "own.test";
                    "untrusted.test" = signedByOwn "untrusted.test";
                    "words.test" = says "Down for maintenance";
                    "down.test" = {
                      enableACME = true;
                      forceSSL = true;
                      locations."/".proxyPass = "http://127.0.0.1:9";
                    };
                    "expired.test" = {
                      onlySSL = true;
                      sslCertificate = "${expired}/cert.pem";
                      sslCertificateKey = "${expired}/key.pem";
                      locations."/".return = ''200 "This is expired.test"'';
                    };
                    backend = {
                      listen = [
                        {
                          addr = "127.0.0.1";
                          port = 9000;
                        }
                      ];
                      # The stub answers as a service without the frame policy.
                      extraConfig = "add_header_inherit off;";
                      locations = {
                        "/".return = "200 app";
                        "/own".extraConfig = ''
                          add_header Content-Security-Policy "frame-ancestors 'none'";
                          return 200 own;
                        '';
                        "/deny".extraConfig = ''
                          add_header X-Frame-Options DENY;
                          return 200 deny;
                        '';
                        "/anybody".extraConfig = ''
                          add_header X-Frame-Options ALLOWALL;
                          return 200 anybody;
                        '';
                        "/sameorigin".extraConfig = ''
                          add_header X-Frame-Options SAMEORIGIN;
                          return 200 sameorigin;
                        '';
                      };
                    };
                  };
                };
                services.dnsmasq = {
                  enable = true;
                  resolveLocalQueries = false;
                  settings = {
                    no-resolv = true;
                    no-hosts = true;
                    address = [
                      "/server.test/${public4}"
                      "/app.test/${public4}"
                      # Another server's address, as a proxy's record would be.
                      "/open.test/192.0.2.1"
                      "/inside.test/${meshAddressOf "server"}"
                    ]
                    ++ map (name: "/${name}/${public4}") [
                      "down.test"
                      "expired.test"
                      "outside.test"
                      "own.test"
                      "untrusted.test"
                      "words.test"
                    ];
                  };
                };
                networking.firewall = {
                  allowedTCPPorts = [
                    53
                    80
                    443
                  ];
                  allowedUDPPorts = [ 53 ];
                };
              };
              member =
                { pkgs, ... }:
                {
                  imports = [ (meshInterface "member") ];
                  environment.systemPackages = [
                    pkgs.curl
                    pkgs.web-reach-probe
                  ];
                };
              stranger =
                { pkgs, ... }:
                {
                  virtualisation.vlans = [ 1 ];
                  environment.systemPackages = [ pkgs.curl ];
                };
            };
            testScript = ''
              refusal = ${builtins.toJSON webReach.refusal}
              public4 = "${public4}"
              public6 = "[${public6}]"
              overlay = "[${meshAddressOf "server"}]"
              forged = "${meshAddressOf "forged"}"


              def get(node, address, path="/", name="app.test", options=""):
                  """The status and body of one request, 000 without an answer."""
                  _, out = node.execute(
                      f"curl -sk --max-time 5 -w '\n%{{http_code}}' {options} "
                      f"--resolve '{name}:443:{address}' 'https://{name}{path}'"
                  )
                  body, _, status = out.rpartition("\n")
                  return status.strip(), body


              def policies(node, address, path="/", name="app.test"):
                  """The Content-Security-Policy headers of one answer, one to a line."""
                  return node.succeed(
                      f"curl -sk --max-time 5 -o /dev/null -D - --resolve '{name}:443:{address}' "
                      f"'https://{name}{path}' | tr -d '\r' | sed -n 's/^content-security-policy: //Ip'"
                  ).strip()


              def refused(answer):
                  assert answer == ("403", refusal), answer


              start_all()
              server.wait_for_unit("nginx.service")
              server.wait_for_unit("dnsmasq.service")
              server.wait_for_open_port(443)
              for node in (member, stranger):
                  node.wait_for_unit("multi-user.target")
                  node.wait_until_succeeds(f"curl -sk --max-time 2 'https://{public6}/'", timeout=30)
              member.wait_until_succeeds(f"curl -sk --max-time 2 'https://{overlay}/'", timeout=30)

              with subtest("a member is served over the mesh"):
                  assert get(member, overlay) == ("200", "app")
                  assert get(member, overlay, "/returns") == ("200", "returned")

              with subtest("anyone is served by the open service"):
                  for address in (public4, public6):
                      assert get(stranger, address, name="open.test") == ("200", "open")

              with subtest("a stranger is refused by every address and at every location"):
                  stranger.succeed("ip -6 route add ${mesh.prefixOf mesh.instance} via ${public6}")
                  for address in (public4, public6, overlay):
                      for path in ("/", "/returns", "/allows", "/.well-known/acme-challenge/token"):
                          refused(get(stranger, address, path))

              with subtest("a stranger's forged X-Forwarded-For changes nothing"):
                  refused(get(stranger, public4, options=f"-H 'X-Forwarded-For: {forged}'"))

              with subtest("the name is refused whatever name the connection was opened for"):
                  for name in ("unknown.test", "open.test"):
                      refused(get(stranger, public4, name=name, options="-H 'Host: app.test'"))

              with subtest("a stranger is refused on an open service's HTTP/2 connection"):
                  opened, reused = stranger.succeed(
                      f"curl -sk --http2 -w ' %{{http_code}} %{{http_version}} %{{num_connects}}\n' --resolve 'open.test:443:{public4}' https://open.test/"
                      f" --next -sk --http2 -w ' %{{http_code}} %{{http_version}} %{{num_connects}}\n' --resolve 'open.test:443:{public4}' -H 'Host: app.test' https://open.test/"
                  ).splitlines()
                  assert opened == "open 200 2 1", opened
                  assert reused == f"{refusal} 403 2 0", reused

              with subtest("the ACME challenge on port 80 stays open to a stranger"):
                  server.succeed(
                      "mkdir -p /var/lib/acme/acme-challenge/.well-known/acme-challenge",
                      "echo token > /var/lib/acme/acme-challenge/.well-known/acme-challenge/token",
                      "chmod -R a+rX /var/lib/acme/acme-challenge",
                  )
                  got = stranger.succeed(
                      f"curl -sf --resolve 'app.test:80:{public4}' http://app.test/.well-known/acme-challenge/token"
                  )
                  assert got == "token\n", got

              with subtest("a mesh source address on the public side gets no answer"):
                  stranger.succeed(f"ip -6 address add {forged}/128 dev eth1 nodad")
                  assert get(stranger, public6, name="open.test") == ("200", "open")
                  for name in ("app.test", "open.test"):
                      got = get(stranger, public6, name=name, options=f"--interface {forged}")
                      assert got[0] == "000", got

              frame = "frame-ancestors 'self'"
              framed = ${builtins.toJSON framedPaths}

              with subtest("no answer of magnetite's services, and none nginx gives itself, can be framed"):
                  for name, paths in framed.items():
                      assert len(paths) > 1, (name, paths)
                      for path in paths:
                          assert policies(member, overlay, path, name) == frame, (name, path)
                  assert policies(stranger, public4) == frame
                  assert get(member, overlay, "/down")[0] == "502"
                  assert policies(member, overlay, "/down") == frame

              with subtest("a service's own refusal to be framed stays as it is"):
                  assert policies(member, overlay, "/own") == "frame-ancestors 'none'"
                  assert policies(member, overlay, "/deny") == ""

              with subtest("only a service that says so itself can be framed by anybody"):
                  assert policies(member, overlay, "/anybody") == ""
                  assert policies(member, overlay, "/sameorigin") == frame

              with subtest("the probe tells a refusing service from an open one"):
                  ca = server.succeed("cat /var/lib/acme/.minica/cert.pem")
                  journal = member.succeed(
                      f"cat - ${expired}/cert.pem > /tmp/ca.pem <<'EOF'\n{ca}\nEOF",
                      "CURL_CA_BUNDLE=/tmp/ca.pem web-reach-probe ${probeConfig} /tmp/web-reach.prom",
                  ).splitlines()
                  prom = member.succeed("cat /tmp/web-reach.prom").splitlines()
                  series = [line for line in prom if line.startswith("vanixiets_web_reach") and line.endswith(" 1")]
                  assert sorted(series) == sorted(
                      [
                          'vanixiets_web_reach{site="app.test",way="ipv4",answer="refused"} 1',
                          'vanixiets_web_reach{site="app.test",way="ipv6",answer="refused"} 1',
                          'vanixiets_web_reach{site="open.test",way="ipv4",answer="served"} 1',
                          'vanixiets_web_reach{site="open.test",way="ipv6",answer="served"} 1',
                          'vanixiets_web_reach_record{site="app.test",record="own"} 1',
                          'vanixiets_web_reach_record{site="open.test",record="other"} 1',
                      ]
                  ), series

              with subtest("the probe gets a site as its visitors do, and says what is wrong with one they do not get"):
                  wrong = {
                      "app.test": "status 403",
                      "down.test": "status 502",
                      "expired.test": "certificate has expired",
                      "nameless.test": "no resolver gave an address",
                      "open.test": "at 192.0.2.1: curl: ",
                      "untrusted.test": "certificate",
                      "words.test": "status 200 without the text: This is words.test",
                  }
                  visits = [line for line in prom if line.startswith("vanixiets_web_visit_success{")]
                  assert sorted(visits) == sorted(
                      [f'vanixiets_web_visit_success{{site="{name}"}} 0' for name in wrong]
                      + [f'vanixiets_web_visit_success{{site="{name}"}} 1' for name in ("inside.test", "outside.test", "own.test")]
                  ), visits
                  assert not [line for line in prom if "expiry" in line and "own.test" in line], prom
                  for name, reason in wrong.items():
                      said = [line for line in journal if line.startswith(f"https://{name}/ ")]
                      assert len(said) == 1 and reason in said[0], (name, journal)
                  for name in ("inside.test", "outside.test"):
                      ends = server.succeed(
                          f"${lib.getExe pkgs.openssl} x509 -noout -enddate -in /var/lib/acme/{name}/cert.pem"
                      ).strip().removeprefix("notAfter=")
                      end = server.succeed(f"date +%s -d '{ends}'").strip()
                      line = f'vanixiets_web_certificate_expiry_timestamp_seconds{{site="{name}"}} {end}'
                      assert line in prom, (line, prom)

              with subtest("without the policy no answer has it, without its inheritance the refusal lacks it"):
                  conf = server.succeed(
                      "systemctl show nginx -p ExecStart --value | grep -o '/[^ ;]*nginx.conf' | sed -n 1p"
                  ).strip()
                  server.succeed("systemctl stop nginx.service")
                  for line, kept in (("add_header Content-Security-Policy [$]", ""), ("add_header_inherit merge", frame)):
                      server.succeed(
                          f"grep '{line}' {conf}",
                          f"sed '/{line}/d' {conf} > /tmp/mutant.conf",
                          "systemd-run --unit mutant -p RuntimeDirectory=nginx ${lib.getExe pkgs.nginx} -c /tmp/mutant.conf",
                      )
                      server.wait_for_open_port(443)
                      for name in framed:
                          assert policies(member, overlay, name=name) == kept, (line, name)
                      assert policies(stranger, public4) == "", line
                      server.succeed("systemctl stop mutant.service")
            '';
          }
        );
      };
    };
}
