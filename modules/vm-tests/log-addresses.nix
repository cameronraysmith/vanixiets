# vmTests.x86_64-linux.log-addresses: a marked word in an address, in the
# request's headers Referer and X-Message and in the answer's Location gets into
# no log of cinnabar's Caddy (`caddy-logs`) or of magnetite's nginx
# (`nginx-logs`), while the path does. The request is answered, then the program
# behind nginx is stopped, then nginx. The site is totum's stage as both hosts
# have it; a small program stands in for totum. Further:
# - the address of a file beside totum's questions is in no log of Caddy, also
#   when nginx does not answer;
# - queue-delivery-probe finds a delivery in nginx's lines;
# - Caddy's files of more than 30 days go, also those of a site that is gone.
# It does not show that Caddy begins a new file each midnight.
#
# log-addresses-unfiltered is the same without the two modules and with nginx's
# own level of errors. Each of the four logs must then have each word that the
# server writes there.
{ config, lib, ... }:
let
  inherit (config.flake.lib)
    books
    mesh
    stages
    vmTestMutantScript
    ;
  inherit (config.flake.modules.nixos) books-front caddy-logs nginx-logs;
  addressOf = mesh.addressOf mesh.instance;
  onMesh = name: {
    virtualisation.vlans = [ 2 ];
    networking.interfaces.eth1.ipv6.addresses = [
      {
        address = addressOf name;
        prefixLength = 64;
      }
    ];
  };
  word = "told-nobody";
  appPort = 8001;
  # A server that sets nothing about its logs.
  plainPort = 9001;
  site = "totum.${books.zone}";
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
      app = pkgs.writers.writePython3 "app" { flakeIgnore = [ "E501" ]; } ''
        from http.server import BaseHTTPRequestHandler, HTTPServer


        class Answer(BaseHTTPRequestHandler):
            def log_message(self, *_):
                pass

            def do_GET(self):
                self.send_response(302)
                self.send_header("Location", "https://from.test/back?state=${word}-back")
                self.end_headers()

            def do_POST(self):
                self.send_response(200)
                self.end_headers()


        HTTPServer(("127.0.0.1", ${toString appPort}), Answer).serve_forever()
      '';

      testScript = ''
        import re

        site = "-k --resolve '${site}:443:[${addressOf "cinnabar"}]' https://${site}"
        plain = "http://[${addressOf "magnetite"}]:${toString plainPort}"
        caddy_files = "grep -rhF -e {} /var/log/caddy"
        caddy_journal = "journalctl -u caddy -o cat | grep -F -e {}"
        nginx_lines = "(journalctl -u nginx -o cat; cat /var/log/nginx/* 2>/dev/null || true) | grep -F -e {}"
        logs = [
            (cinnabar, "Caddy's files", caddy_files),
            (cinnabar, "Caddy's journal", caddy_journal),
            (magnetite, "nginx's access log", nginx_lines + " | grep -v 'while connecting to upstream'"),
            (magnetite, "nginx's error log", nginx_lines + " | grep 'while connecting to upstream'"),
        ]


        def ask(server, path, more=""):
            """The status of the answer and where it leads."""
            return cinnabar.succeed(
                f"curl -sg --max-time 20 -o /dev/null -w '%{{http_code}} %{{redirect_url}}' {more} "
                f"-H 'Referer: https://from.test/page?q=${word}-from' -H 'X-Message: ${word}-said' "
                f"{server}'{path}?datastar=${word}-asked'"
            ).strip()


        start_all()
        magnetite.wait_for_unit("nginx.service")
        magnetite.wait_for_unit("app.service")
        magnetite.wait_for_open_port(${toString appPort})
        cinnabar.wait_for_unit("caddy.service")
        cinnabar.wait_until_succeeds(f"curl -sg --max-time 2 {plain}/", timeout=30)
        cinnabar.wait_until_succeeds(f"curl -s --max-time 2 {site}/", timeout=30)

        with subtest("a reader asks while everything answers, without the program and without nginx"):
            answer = "302 https://from.test/back?state=${word}-back"
            for server in (site, plain):
                assert ask(server, "/all-answer") == answer, ask(server, "/all-answer")
            magnetite.succeed("systemctl stop app.service")
            assert ask(site, "/program-is-down") == "502"
            magnetite.succeed("systemctl stop nginx.service")
            assert ask(site, "/nginx-is-down") == "502"

        with subtest("the logs have the paths"):
            for path in ("/all-answer", "/program-is-down", "/nginx-is-down"):
                cinnabar.wait_until_succeeds(caddy_files.format(path), timeout=30)
            cinnabar.wait_until_succeeds(caddy_journal.format("/nginx-is-down"), timeout=30)
            for path in ("/all-answer", "/program-is-down", "https://from.test/page"):
                magnetite.wait_until_succeeds(nginx_lines.format(path), timeout=30)

        with subtest("no log has what follows the question mark"):
            for machine in (cinnabar, magnetite):
                machine.succeed("journalctl --sync")
            found = {name: machine.execute(lines.format("${word}"))[1] for machine, name, lines in logs}
            marks = {name: sorted(set(re.findall("${word}-([a-z]+)", lines))) for name, lines in found.items()}
            kept = "; ".join(f"{name} ({', '.join(words)})" for name, words in marks.items() if words)
            assert not kept, f"kept: {kept}. {found}"

        with subtest("no log of Caddy has the address of a file, also when nginx is down"):
            files = site.replace("${site}", "files.${site}")
            assert ask(files, "/file-of-somebody") == "502"
            assert ask(site, "/after-the-file") == "502"
            for lines in (caddy_files, caddy_journal):
                cinnabar.wait_until_succeeds(lines.format("/after-the-file"), timeout=30)
                cinnabar.fail(lines.format("file-of-somebody"))

        with subtest("the search would find an error line, which other servers still write whole"):
            magnetite.succeed("systemctl start nginx.service")
            # The unit counts as started before nginx listens.
            cinnabar.wait_until_succeeds(f"curl -sg --max-time 2 {plain}/", timeout=30)
            assert ask(plain, "/plain-and-down") == "502"
            magnetite.wait_until_succeeds(logs[3][2].format("${word}"), timeout=30)

        with subtest("queue-delivery-probe finds a delivery in nginx's lines"):
            request = "POST /webhook/github"
            probe = f"${lib.getExe fleetPkgs.queue-delivery-probe} '{request}' /tmp/queue.prom && grep '_seconds [1-9]' /tmp/queue.prom"
            magnetite.fail(probe)
            magnetite.succeed("systemctl start app.service")
            magnetite.wait_for_open_port(${toString appPort})
            assert cinnabar.succeed(f"curl -sg -o /dev/null -w '%{{http_code}}' -d x {plain}/webhook/github") == "200"
            magnetite.wait_until_succeeds(probe, timeout=30)

        with subtest("a file of more than 30 days goes, whether or not its site is still there"):
            cinnabar.succeed(
                "cd /var/log/caddy && touch -d '31 days ago' access-gone.test.log access-gone.test-rolled.log.gz"
                " && touch -d '29 days ago' access-rare.test.log",
                "systemd-tmpfiles --clean --prefix=/var/log/caddy",
                "test -e /var/log/caddy/access-rare.test.log -a -e /var/log/caddy/access-${site}.log",
            )
            cinnabar.fail("ls /var/log/caddy | grep gone")
      '';

      logTest =
        {
          name,
          testScript,
          caddyParts ? [ ],
          nginxParts ? [ ],
        }:
        pkgs.testers.runNixOSTest {
          inherit name testScript;
          requiredFeatures = {
            nixos-test = true;
            uid-range = true;
          };
          node.pkgs = lib.mkForce fleetPkgs;
          containers = {
            magnetite = {
              imports = [ (onMesh "magnetite") ] ++ nginxParts;
              networking.firewall.allowedTCPPorts = [
                books.port
                plainPort
              ];
              systemd.services.app = {
                wantedBy = [ "multi-user.target" ];
                serviceConfig.ExecStart = app;
              };
              services.nginx = {
                enable = true;
                virtualHosts = {
                  ${site} = stages.virtualHost {
                    app = "totum";
                    port = appPort;
                    everySeconds = 15;
                  };
                  plain = {
                    listen = [
                      {
                        addr = "[::]";
                        port = plainPort;
                      }
                    ];
                    locations."/".proxyPass = "http://127.0.0.1:${toString appPort}";
                  };
                };
              };
            };
            cinnabar = {
              imports = [
                books-front
                (onMesh "cinnabar")
              ]
              ++ caddyParts;
              boot.kernel.sysctl."net.ipv6.ip_nonlocal_bind" = 1;
              environment.systemPackages = [ pkgs.curl ];
            };
          };
        };
    in
    {
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") (
        lib.genAttrs [ "log-addresses" "log-addresses-unfiltered" ] (_: {
          class = "small";
          measured = false;
          reason = "two containers, one start of caddy and two of nginx, and a few requests";
        })
      );
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        log-addresses = logTest {
          name = "log-addresses";
          inherit testScript;
          caddyParts = [ caddy-logs ];
          nginxParts = [ nginx-logs ];
        };
        log-addresses-unfiltered = logTest {
          name = "log-addresses-unfiltered";
          testScript = vmTestMutantScript {
            subtest = "no log has what follows the question mark";
            failure = "kept: ${
              lib.concatStringsSep "; " [
                "Caddy's files (asked, back, from, said)"
                "Caddy's journal (asked, from, said)"
                "nginx's access log (asked, from)"
                "nginx's error log (asked, from)"
              ]
            }.";
          } testScript;
          nginxParts = [ { services.nginx.virtualHosts.${site}.extraConfig = lib.mkForce ""; } ];
        };
      };
    };
}
