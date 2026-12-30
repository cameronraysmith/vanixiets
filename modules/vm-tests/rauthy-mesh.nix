# On-demand test of a Rauthy instance at a name with reach `mesh`: a member
# signs in with a passkey, everybody else gets the refusal and reaches nothing
# of Rauthy, and no log of the server holds a one-time link. VLAN 1 is the
# public network; VLAN 2 stands in for the tincr mesh with addresses from its
# real prefix.
#
# An app, a stand-in for ironstar, stands where ironstar's stage does: on the sign-in server's host, behind Caddy on another member, at a name
# of the private zone and so of another site for the browser. The member signs in
# to it, it sees the member's address and https, only that Caddy reaches it, and
# signing out at Rauthy ends the session there, by a message that goes through
# Caddy under its private root.
#
# It does not establish: ironstar itself; tincr itself, which vmTests.x86_64-linux.tincr-mesh
# covers; a public certificate; how a Mac or a phone resolves the name; or what
# Rauthy does beyond a sign-in, which vmTests.x86_64-linux.rauthy covers.
{ config, self, ... }:
let
  inherit (config.flake.lib) books mesh webReach;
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
      lib,
      system,
      fleetPkgs,
      ...
    }:
    let
      name = "auth.example.org";
      # For a browser the same site as `name`.
      sibling = "pages.example.org";
      unit = "rauthy-main";
      app = "ironstar.${books.zone}";
      appPort = 8001;
      python = pkgs.python3.withPackages (packages: [
        packages.cryptography
        packages.pyjwt
      ]);
      secrets = pkgs.runCommand "rauthy-mesh-secrets" { nativeBuildInputs = [ pkgs.openssl ]; } ''
        mkdir $out
        openssl rand -base64 32 | tr -d '\n' > $out/encryption-1
        openssl rand -hex 32 | tr -d '\n' > $out/cluster
        openssl rand -hex 32 | tr -d '\n' > $out/client-ironstar
        openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 3650 \
          -subj "/CN=private root" -addext basicConstraints=critical,CA:TRUE \
          -addext keyUsage=critical,keyCertSign,cRLSign -keyout $out/root.key -out $out/root.crt
        # It takes the place of the fleet's root, which the module gives Rauthy.
        printf 'HTTP_CUST_ROOT_CA_BUNDLE="%s"\n' "$(cat $out/root.crt)" > $out/environment
      '';
      browserPython = pkgs.python3.withPackages (packages: [ packages.playwright ]);
      chromium = pkgs.playwright-driver.browsers.override {
        withChromium = false;
        withFirefox = false;
        withWebkit = false;
        withFfmpeg = false;
        withChromiumHeadlessShell = true;
      };
    in
    {
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        rauthy-mesh = {
          class = "medium";
          measured = false;
          reason = "four containers; a browser registers a passkey and signs in three times, and the server starts four times";
        };
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        rauthy-mesh = pkgs.testers.runNixOSTest {
          name = "rauthy-mesh";
          requiredFeatures = {
            nixos-test = true;
            uid-range = true;
          };
          node.pkgs = lib.mkForce fleetPkgs;

          containers.server = {
            imports = [
              self.modules.nixos.base-web-reach
              self.modules.nixos.rauthy
              self.modules.nixos.books
              self.modules.nixos.ironstar-stage-address
              (meshInterface "server")
              # What the address's module reads of ironstar's.
              { options.vanixiets.ironstar = lib.mkOption { type = lib.types.anything; }; }
            ];
            vanixiets.ironstar.stage = {
              port = appPort;
              signIn = {
                domain = app;
                client = "ironstar";
              };
              registration = {
                redirect_uris = [ "https://${app}/ironstar/callback" ];
                backchannel_logout_uri = "https://${app}/ironstar/backchannel-logout";
                client_uri = "https://${app}";
                force_mfa = true;
              };
            };
            systemd.services.app = {
              wantedBy = [ "multi-user.target" ];
              environment.SSL_CERT_FILE = "/var/lib/acme/.minica/cert.pem";
              script = "exec ${lib.getExe python} ${./rauthy/web.py} app ${toString appPort} https://${name}/auth/v1 ${secrets} ${books.zone}";
            };
            networking.hosts = {
              ${meshAddressOf "server"} = [ name ];
              ${meshAddressOf "cinnabar"} = [ app ];
            };
            networking.firewall.interfaces.eth2.allowedTCPPorts = [ books.port ];
            system.stateVersion = lib.trivial.release;
            vanixiets.webReach.meshOnly.${name} = [ ];
            vanixiets.rauthy.main = {
              domain = name;
              displayName = "Example";
              administrator = "root@example.org";
              look = {
                inherit (config.flake.brand.marks) onLight onDark;
                clients.ironstar = config.flake.brand.marks.ironstar;
              };
            };
            systemd.services.${unit}.serviceConfig = {
              EnvironmentFile = [ "${secrets}/environment" ];
              LoadCredential = lib.mkOverride 90 [
                "encryption-1:${secrets}/encryption-1"
                "cluster:${secrets}/cluster"
                "client-ironstar:${secrets}/client-ironstar"
              ];
            };
            # Unreachable, so nginx keeps the certificate of the local authority.
            security.acme = {
              acceptTerms = true;
              defaults = {
                email = "test@example.org";
                server = "https://127.0.0.1:1/directory";
              };
            };
            services.nginx = {
              # As srvos sets it on the fleet's servers: every request a virtual
              # host does not log elsewhere is in the journal.
              commonHttpConfig = "access_log syslog:server=unix:/dev/log;";
              virtualHosts.other = {
                default = true;
                locations."/".return = "200 other";
              };
              virtualHosts.${sibling} = {
                enableACME = true;
                forceSSL = true;
                locations."/" = {
                  return = "200 '<body>written by a stranger'";
                  extraConfig = "default_type text/html;";
                };
              };
            };
            networking.firewall.allowedTCPPorts = [
              80
              443
            ];
            environment.systemPackages = [ pkgs.curl ];
          };

          containers.member = {
            imports = [ (meshInterface "member") ];
            system.stateVersion = lib.trivial.release;
            environment.systemPackages = [
              pkgs.curl
              pkgs.nssTools
              (pkgs.writeShellScriptBin "browse" ''exec ${lib.getExe browserPython} ${./rauthy/browser.py} run "$1"'')
            ];
            # Started once the authority is in its store.
            systemd.services.browser = {
              environment.HOME = "/root";
              environment.APPS_DOMAIN = books.zone;
              script = ''
                exec ${lib.getExe browserPython} ${./rauthy/browser.py} serve \
                  "$(echo ${chromium}/chromium_headless_shell-*/*/chrome-headless-shell)" \
                  --no-sandbox --disable-gpu --disable-dev-shm-usage \
                  "--host-resolver-rules=MAP ${name} [${meshAddressOf "server"}], MAP ${sibling} [${meshAddressOf "server"}], MAP ${app} [${meshAddressOf "cinnabar"}]"
              '';
            };
          };

          containers.cinnabar = {
            imports = [ (meshInterface "cinnabar") ];
            system.stateVersion = lib.trivial.release;
            boot.kernel.sysctl."net.ipv6.ip_nonlocal_bind" = 1;
            services.caddy = {
              enable = true;
              globalConfig = ''
                pki {
                  ca local {
                    root {
                      cert ${secrets}/root.crt
                      key ${secrets}/root.key
                    }
                  }
                }
              '';
              virtualHosts.${app} = {
                listenAddresses = [ (meshAddressOf "cinnabar") ];
                extraConfig = ''
                  tls internal
                  reverse_proxy [${meshAddressOf "server"}]:${toString books.port} {
                    flush_interval -1
                  }
                '';
              };
            };
            networking.firewall.allowedTCPPorts = [ 443 ];
          };

          containers.outsider = {
            virtualisation.vlans = [ 1 ];
            system.stateVersion = lib.trivial.release;
            environment.systemPackages = [ pkgs.curl ];
          };

          testScript =
            { containers, ... }:
            ''
              import ipaddress
              import json
              import re
              import shlex
              import time
              from typing import Any

              NAME = "${name}"
              REFUSAL = ${builtins.toJSON webReach.refusal}
              PUBLIC = [
                  "${containers.server.networking.primaryIPAddress}",
                  "[${containers.server.networking.primaryIPv6Address}]",
              ]
              OVERLAY = "[${meshAddressOf "server"}]"
              MEMBER = "${meshAddressOf "member"}"
              APP = "${app}"
              FRONT = "[${meshAddressOf "cinnabar"}]"
              BEHIND = ${toString books.port}


              def ask(node: Any, address: str, url: str, options: str = "") -> tuple[str, str]:
                  """The status and body of one request, 000 without an answer."""
                  _, out = node.execute(
                      f"curl -sk --max-time 10 -w '\n%{{http_code}}' {options} "
                      f"--resolve '{NAME}:443:{address}' --resolve '{NAME}:80:{address}' {shlex.quote(url)}"
                  )
                  body, _, status = out.rpartition("\n")
                  return status.strip(), body


              def refused(address: str, path: str, options: str = "") -> None:
                  answer = ask(outsider, address, f"https://{NAME}{path}", options)
                  assert answer == ("403", REFUSAL), f"{address} {path} {options}: {answer}"


              def browse(expression: str) -> Any:
                  return json.loads(member.succeed(f"browse {shlex.quote(expression)}"))


              def connections() -> int:
                  """How often anything opened a connection to Rauthy."""
                  return int(server.succeed("iptables -nvxL INPUT 1").split()[0])


              def in_logs(text: str) -> bool:
                  server.succeed("journalctl --sync")
                  quoted = shlex.quote(text)
                  return server.execute(f"journalctl -o cat | grep -F {quoted} >/dev/null || grep -rqsF {quoted} /var/log/nginx")[0] == 0


              start_all()
              server.wait_for_unit("nginx.service")
              server.wait_for_unit("${unit}.service")
              server.wait_for_open_port(443)
              for node in (member, outsider):
                  node.wait_for_unit("multi-user.target")
                  node.wait_until_succeeds(f"curl -sk --max-time 2 https://{PUBLIC[1]}/", timeout=30)
              member.wait_until_succeeds(f"curl -sk --max-time 2 https://{OVERLAY}/", timeout=30)

              shown = server.succeed(
                  "(sleep 1; echo root@example.org; sleep 1) | script -qec '${unit} link' /dev/null"
              ).replace("\r", "")
              found = re.search(r"https://\S+/reset/\S+", shown)
              assert found, shown
              link = found.group(0)
              assert link.startswith(f"https://{NAME}/"), link
              link_path = link.removeprefix(f"https://{NAME}")
              link_secret = link_path.split("/reset/")[1].split("?")[0]

              with subtest("an outsider is refused on every path, and nothing of it reaches Rauthy"):
                  server.succeed("iptables -I INPUT 1 -i lo -p tcp --dport 8180 --syn")
                  before = connections()
                  for address in PUBLIC:
                      for path in (
                          "/",
                          "/no-such-page",
                          "/auth/v1/",
                          "/auth/v1/no-such-page",
                          "/auth/v1/account",
                          "/auth/v1/admin",
                          "/auth/v1/health",
                          "/auth/v1/whoami",
                          "/auth/v1/oidc/authorize?client_id=rauthy",
                          "/auth/v1/oidc/certs",
                          "/auth/v1/theme/rauthy/1",
                          "/auth/v1/clients/ironstar/logo",
                          "/auth/v1/.well-known/openid-configuration",
                          "/.well-known/openid-configuration",
                          "/.well-known/oauth-authorization-server/auth/v1",
                          "/.well-known/webauthn",
                          "/.well-known/acme-challenge/token",
                          link_path,
                      ):
                          refused(address, path)
                      refused(address, "/auth/v1/oidc/token", "-d grant_type=password")
                      refused(address, "/auth/v1/users/x", "-X DELETE")

              with subtest("a member too is refused at the public address, which its own names must not lead to"):
                  for address in PUBLIC:
                      assert ask(member, address, f"https://{NAME}/auth/v1/account") == ("403", REFUSAL), address

              with subtest("an outsider's forged address lets nobody in"):
                  for address in PUBLIC:
                      for claimed in (MEMBER, "${meshAddressOf "server"}", "127.0.0.1", "::1"):
                          for header in ("X-Real-IP: ", "X-Forwarded-For: ", "Forwarded: for="):
                              refused(address, "/auth/v1/whoami", f"-H '{header}{claimed}'")
                  assert connections() == before, "an outsider's request reached Rauthy"
                  status, page = ask(member, OVERLAY, f"https://{NAME}/auth/v1/account")
                  assert status == "200" and REFUSAL not in page, status
                  assert connections() > before, "the count does not see a request that reaches Rauthy"

              with subtest("a member's address is the connection's, whatever the member claims"):
                  forged = "-H 'X-Real-IP: 192.0.2.9' -H 'X-Forwarded-For: 192.0.2.9'"
                  status, seen = ask(member, OVERLAY, f"https://{NAME}/auth/v1/whoami", forged)
                  assert status == "200" and "192.0.2.9" not in seen, seen
                  assert str(ipaddress.ip_address(MEMBER)) in seen, seen

              with subtest("a program on the server itself comes from the server's mesh address"):
                  status, seen = ask(server, OVERLAY, f"https://{NAME}/auth/v1/whoami")
                  assert status == "200" and str(ipaddress.ip_address(OVERLAY.strip("[]"))) in seen, seen

              with subtest("a member registers a passkey through the link the outsider tried, and signs in with it"):
                  authority = server.succeed("cat /var/lib/acme/.minica/cert.pem")
                  member.succeed(
                      f"cat > /tmp/ca.pem <<'EOF'\n{authority}\nEOF",
                      "mkdir -p /root/.pki/nssdb && certutil -d sql:/root/.pki/nssdb -N --empty-password",
                      "certutil -d sql:/root/.pki/nssdb -A -t C,, -n test -i /tmp/ca.pem",
                      "certutil -d sql:/root/.pki/nssdb -A -t C,, -n private -i ${secrets}/root.crt",
                      "systemctl start browser",
                  )
                  member.wait_for_open_port(7000)
                  assert browse(f"root.passkey_from_link({link!r})") == 201
                  browse("root.sign_in()")
                  assert browse("root.user('root@example.org')")["email"] == "root@example.org"
                  # A cookie sent to the other names of the domain has a leading dot.
                  cookies = browse("[[cookie['name'], cookie['domain']] for cookie in root.context.cookies()]")
                  assert "__Host-RauthySession" in [cookie for cookie, _ in cookies], cookies
                  assert all(domain == NAME for _, domain in cookies), cookies

              with subtest("the pages take marks and colors from our files, at the addresses they ask themselves"):
                  look = {
                      "colors": "${../services/rauthy/look/theme.css}",
                      "icon": "${config.flake.brand.marks.onDark}",
                      "mark": "${config.flake.brand.marks.ironstar}",
                  }
                  sign_in = (
                      f"https://{NAME}/auth/v1/oidc/authorize?client_id=ironstar&redirect_uri=https%3A%2F%2F{APP}%2Fironstar%2Fcallback"
                      "&response_type=code&scope=openid&state=x&nonce=y&code_challenge_method=S256"
                      "&code_challenge=E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"
                  )
                  asked = browse(f"other.shown_at({sign_in!r})")
                  assert set(asked) == set(look), asked
                  for what, url in asked.items():
                      status, body = ask(member, OVERLAY, url)
                      assert status == "200" and body == server.succeed(f"cat {look[what]}"), f"{what} {url}: {status}"

              with subtest("the instance's name stands in the pages' title and, from the second start, on the sign-in page"):
                  status, page = ask(member, OVERLAY, f"https://{NAME}/auth/v1/account", "-H 'Accept-Encoding: br'")
                  assert status == "200" and page.count("<title>Example</title>") == 1 and "<title>Rauthy</title>" not in page, page[:600]
                  # A start page of its own would show Rauthy's name.
                  start = f"curl -sk -o /dev/null -w '%{{redirect_url}}' --resolve '{NAME}:443:{OVERLAY}' https://{NAME}/auth/v1/"
                  assert member.succeed(start) == f"https://{NAME}/auth/v1/account"
                  # As in a database from before the instance had a name.
                  own = browse("root.do('GET', '/clients/rauthy')")
                  assert own["name"] == "Rauthy", own
                  for updated in (1, 0):
                      server.succeed("systemctl restart ${unit}")
                      counted = server.succeed("journalctl -u ${unit} -o cat | grep 'Reconciled clients' | tail -n 1")
                      assert f"0 created, {updated} updated" in counted, counted
                      now = browse("root.do('GET', '/clients/rauthy')")
                      assert now == own | {"name": "Example"}, f"{own} became {now}"
                  browse("other.page.goto(ISSUER + '/account') and None")
                  browse("other.page.wait_for_function('document.title == \"Login: Example\"') and None")
                  browse("root.sign_in()")
                  browse("root.page.goto(ISSUER + '/admin/clients') and None")
                  browse("root.see('ironstar')")

              with subtest("a page of another name of the domain changes nothing with the member's session"):
                  keys = "sorted(key['kid'] for key in root.do('GET', '/oidc/certs')['keys'])"
                  before_rotation = browse(keys)
                  for path in ("/oidc/rotate_jwk", "/oidc/logout"):
                      for way in ("form", "fetch"):
                          answer = browse(f"root.from_other_page('https://${sibling}/', {path!r}, {way!r})")
                          # The browser did send the session; the server refused.
                          assert answer == [400, True], f"{path} by {way}: {answer}"
                          assert browse("root.api('GET', '/users')")[0] == 200, f"{path} by {way} ended the session"
                          assert browse(keys) == before_rotation, f"{path} by {way} made new keys"
                  # From Rauthy's own page: refused without the page's token, done with it.
                  own = browse("root.from_other_page(ISSUER + '/account', '/oidc/rotate_jwk', 'fetch')")
                  assert own == [401, True] and browse(keys) == before_rotation, own
                  assert browse("root.api('POST', '/oidc/rotate_jwk')")[0] == 200
                  assert browse(keys) != before_rotation, "the control made no new keys"

              with subtest("the member signs in to an app of another site, behind another member's Caddy"):
                  cinnabar.wait_for_unit("caddy.service")
                  server.wait_for_open_port(${toString appPort})
                  assert not browse("root.signed_in_at('ironstar')")
                  shown = browse("root.app('ironstar', press=None)")
                  assert shown["claims"]["email"] == "root@example.org", shown
                  assert shown["claims"]["amr"] == ["mfa"], shown
                  assert browse("root.signed_in_at('ironstar')")
                  cookies = browse("[[cookie['name'], cookie['domain']] for cookie in root.context.cookies()]")
                  assert {domain for _, domain in cookies} == {NAME, APP}, cookies

              with subtest("the app sees the member's own address and https, whatever the member claims"):
                  claims = " ".join(
                      f"-H '{claim}'"
                      for claim in ("X-Forwarded-For: 192.0.2.9", "X-Forwarded-Proto: http", "Forwarded: for=192.0.2.9")
                  )
                  reach = f"--cacert ${secrets}/root.crt --resolve '{APP}:443:{FRONT}'"
                  got = json.loads(member.succeed(f"curl -sSf {reach} {claims} https://{APP}/ironstar/seen"))
                  assert ipaddress.ip_address(got["x-forwarded-for"]) == ipaddress.ip_address(MEMBER), got
                  assert got["x-forwarded-proto"] == "https" and got["host"] == APP and "forwarded" not in got, got

              with subtest("nobody but Caddy reaches the app past it"):
                  past = f"curl -s -o /dev/null --max-time 5 -w '%{{http_code}}' -H 'Host: {APP}' -H 'X-Forwarded-For: ${meshAddressOf "cinnabar"}'"
                  path = f":{BEHIND}/ironstar/seen"
                  assert cinnabar.succeed(f"{past} 'http://{OVERLAY}{path}'") == "200"
                  assert member.succeed(f"{past} 'http://{OVERLAY}{path}'") == "403"
                  for address in PUBLIC:
                      assert outsider.execute(f"{past} 'http://{address}{path}'")[1] == "000", address
                  for address in ("${containers.cinnabar.networking.primaryIPAddress}", "[${containers.cinnabar.networking.primaryIPv6Address}]"):
                      asked = f"curl -sk -o /dev/null --max-time 5 -w '%{{http_code}}' --resolve '{APP}:443:{address}' https://{APP}/"
                      assert outsider.execute(asked)[1] == "000", address

              with subtest("signing out at Rauthy ends the session in the app"):
                  browse("root.sign_out()")
                  for _ in range(20):
                      if not browse("root.signed_in_at('ironstar')"):
                          break
                      time.sleep(0.5)
                  else:
                      raise Exception("the app still has the member signed in")

              with subtest("on port 80 an outsider gets the ACME challenge, and for every other path one answer that names none"):
                  server.succeed(
                      "mkdir -p /var/lib/acme/acme-challenge/.well-known/acme-challenge",
                      "echo token > /var/lib/acme/acme-challenge/.well-known/acme-challenge/token",
                      "chmod -R a+rX /var/lib/acme/acme-challenge",
                  )
                  for address in PUBLIC:
                      got = ask(outsider, address, f"http://{NAME}/.well-known/acme-challenge/token")
                      assert got == ("200", "token\n"), got
                      target = "-o /dev/null -w '%{redirect_url}'"
                      for path in ("/", "/auth/v1/account", "/no-such-page", link_path):
                          sent = outsider.succeed(
                              f"curl -s {target} --resolve '{NAME}:80:{address}' 'http://{NAME}{path}'"
                          )
                          assert sent == f"https://{NAME}/", f"{path}: {sent}"

              with subtest("a one-time link is in no log, whoever opens it, with or without TLS, and with Rauthy down"):
                  planted = "/auth/v1/users/x/reset/planted-link"

                  def everybody_visits(member_status: str | None) -> None:
                      status, _ = ask(member, OVERLAY, f"https://{NAME}{planted}")
                      assert status not in ("000", "403") and member_status in (None, status), status
                      refused(PUBLIC[0], planted)
                      for node, address in ((member, OVERLAY), (outsider, PUBLIC[0])):
                          assert ask(node, address, f"http://{NAME}{planted}")[0] == "301"

                  everybody_visits(None)
                  server.succeed("systemctl stop ${unit}")
                  everybody_visits("502")
                  server.succeed("systemctl start ${unit}")
                  # A request nginx does log, after the ones above.
                  outsider.succeed(f"curl -sf http://{PUBLIC[0]}/planted-control")
                  server.wait_until_succeeds("journalctl -o cat | grep -F planted-control", timeout=30)
                  assert not in_logs("planted-link"), "a visited link is in a log"
                  assert not in_logs(link_secret), "the administrator's link is in a log"
            '';
        };
      };
    };
}
