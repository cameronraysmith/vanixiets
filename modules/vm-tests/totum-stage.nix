# vmTests.x86_64-linux.totum-stage: magnetite's module for totum's stage, with a
# stand-in for totum. The unit starts once the build server's link is there,
# only cinnabar's address gets an answer, and the program can open a connection
# to port 443 of the sign-in server's address and to no other port of loopback.
# The files beside questions have a name of their own, which no log follows.
#
# VLAN 2 stands in for the tincr mesh. It does not establish: totum itself, a
# sign-in, or cinnabar's Caddy, which vmTests.x86_64-linux.books covers.
{ config, lib, ... }:
let
  inherit (config.flake.lib) books hosts mesh;
  inherit (config.flake.modules.nixos) secrets totum-stage;
  serving = config.flake.modules.nixos.books;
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
      client =
        name:
        { pkgs, ... }:
        {
          imports = [ (onMesh name) ];
          environment.systemPackages = [ pkgs.curl ];
        };
      secret = pkgs.writeText "client" "made up";
      # It answers with the status of a connection it tries: /<port>/<address>.
      # What it was started with, and that it was asked for its health, it leaves
      # beside its database.
      stub = pkgs.writers.writePython3Bin "totum" { } ''
        import os
        import pathlib
        import shutil
        import socket
        import sys
        from http.server import BaseHTTPRequestHandler, HTTPServer

        if sys.argv[1] == "copy":
            shutil.copyfile(sys.argv[2], sys.argv[3])
            sys.exit()
        assert sys.argv[1:] == ["serve"], sys.argv
        assert os.environ["TOTUM_STAGE"] == "1"
        files = "files.totum.${books.zone}"
        assert os.environ["TOTUM_SCORES_ADDRESS"] == f"https://{files}"
        assert pathlib.Path(os.environ["TOTUM_SIGN_IN_SECRET_FILE"]).read_text()
        database = pathlib.Path(os.environ["TOTUM_DATABASE"])
        database.touch()
        says = os.environ["OTEL_RESOURCE_ATTRIBUTES"]
        database.with_name("reports").write_text(says)


        class Answer(BaseHTTPRequestHandler):
            def log_message(self, *_):
                pass

            def do_GET(self):
                said = "ready"
                if self.headers["Host"] == files:
                    said = "a file"
                elif self.path == "/health":
                    database.with_name("asked").touch()
                elif self.path != "/":
                    port, address = self.path[1:].split("/")
                    try:
                        socket.create_connection((address, int(port)), 5).close()
                        said = "open"
                    except OSError as error:
                        said = type(error).__name__
                self.send_response(200)
                self.end_headers()
                self.wfile.write(said.encode())

            def do_PUT(self):
                length = int(self.headers["Content-Length"])
                said = str(len(self.rfile.read(length)))
                self.send_response(200)
                self.end_headers()
                self.wfile.write(said.encode())


        address, port = os.environ["TOTUM_LISTEN"].split(":")
        HTTPServer((address, int(port)), Answer).serve_forever()
      '';
    in
    {
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        totum-stage = {
          class = "medium";
          measured = false;
          reason = "three containers, one start of nginx and of a stand-in, one copy, and a few requests";
        };
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        totum-stage = pkgs.testers.runNixOSTest {
          name = "totum-stage";
          requiredFeatures = {
            nixos-test = true;
            uid-range = true;
          };
          node.pkgs = lib.mkForce fleetPkgs;
          containers = {
            magnetite =
              { pkgs, ... }:
              {
                imports = [
                  secrets
                  serving
                  totum-stage
                  (onMesh "magnetite")
                  # What the stage's module reads and writes of Rauthy's.
                  { options.vanixiets.rauthy = lib.mkOption { type = lib.types.anything; }; }
                  # And of the collector's.
                  { options.vanixiets.otelCollector = lib.mkOption { type = lib.types.anything; }; }
                ];
                vanixiets.rauthy.main = {
                  domain = "auth.example.org";
                  administratorId = "somebody";
                };
                systemd.services.totum-stage.serviceConfig.LoadCredential = lib.mkForce [
                  "client:${secret}"
                ];
                networking.firewall.allowedTCPPorts = [ books.port ];
                environment.systemPackages = [
                  pkgs.curl
                  pkgs.python3
                ];
              };
            cinnabar = client "cinnabar";
            member = client "member";
          };
          testScript = ''
            import re

            link = "${books.roots}/checks.x86_64-linux.stage-totum"
            site = "-H 'Host: totum.${books.zone}' 'http://[${hosts.magnetite.address}]:${toString books.port}"


            def tried(port, address):
                """What became of a connection that the program itself tried."""
                return cinnabar.succeed(f"curl -sSf --max-time 10 {site}/{port}/{address}'")


            start_all()
            magnetite.wait_for_unit("nginx.service")

            with subtest("without a build the timer's service ends quietly and starts nothing"):
                magnetite.succeed("systemctl start totum-stage-follow.service")
                magnetite.fail("systemctl is-active totum-stage.service")

            with subtest("the link appears and the unit starts"):
                magnetite.succeed(
                    f"mkdir -p $(dirname {link}) && ln -s ${stub} {link}",
                    "systemctl start totum-stage-follow.service",
                )
                cinnabar.wait_until_succeeds(f"curl -sSf --max-time 2 {site}/' | grep -x ready", timeout=60)

            with subtest("another address than cinnabar's is refused"):
                member.wait_until_succeeds(f"curl -s --max-time 2 -o /dev/null -w '%{{http_code}}' {site}/' | grep -x 403", timeout=30)

            with subtest("the pages take a file of 64 MiB, and the files' own name only gives some"):
                files = site.replace("Host: totum", "Host: files.totum")
                cinnabar.succeed("truncate -s 64M /tmp/file")
                assert cinnabar.succeed(f"curl -sSf -T /tmp/file {site}/agent/file'") == str(64 << 20)
                assert cinnabar.succeed(f"curl -sSf {files}/told-to-nobody'") == "a file"
                put = f"curl -s -o /dev/null -w '%{{http_code}}' -X PUT -d x {files}/told-to-nobody'"
                assert cinnabar.succeed(put) == "403"
                assert "403" in member.succeed(f"curl -s -o /dev/null -w '%{{http_code}}' {files}/'")
                cinnabar.succeed(f"curl -sSf {site}/1/told-in-the-log'")
                logs = "(journalctl; cat /var/log/nginx/*) | grep -v grep"
                magnetite.wait_until_succeeds(f"{logs} | grep told-in-the-log", timeout=30)
                magnetite.fail(f"{logs} | grep told-to-nobody")

            with subtest("the program reaches the sign-in server and no other port of loopback"):
                magnetite.succeed(
                    "systemd-run --unit=other python3 -m http.server --bind 127.0.0.1 9000",
                    "systemd-run --unit=sign-in python3 -m http.server --bind ${hosts.magnetite.address} 443",
                    "systemd-run --unit=collector python3 -m http.server --bind 127.0.0.1 4324",
                )
                magnetite.wait_until_succeeds("curl -sf http://127.0.0.1:9000/", timeout=30)
                magnetite.wait_until_succeeds("curl -sf 'http://[${hosts.magnetite.address}]:443/'", timeout=30)
                assert tried(443, "${hosts.magnetite.address}") == "open"
                assert tried(9000, "127.0.0.1") != "open"
                magnetite.wait_until_succeeds("curl -sf http://127.0.0.1:4324/", timeout=30)
                assert tried(4324, "127.0.0.1") == "open"

            with subtest("it reports its build by the name in a release, and is asked once after the start"):
                state = "/var/lib/totum-stage"
                magnetite.wait_until_succeeds(f"test -e {state}/asked", timeout=30)
                name = magnetite.succeed(f"${lib.getExe fleetPkgs.chosen-build} name {link}").strip()
                reports = magnetite.succeed(f"cat {state}/reports")
                assert reports.endswith(f",vanixiets.build={name}"), reports
                assert "/nix/store" not in reports, reports

            with subtest("a copy of the data has its name only once it is whole, and old ones go"):
                magnetite.succeed(
                    f"mkdir -p {state}/scores && echo slides >{state}/scores/one && touch {state}/scores/two.new",
                    f"touch -d '9 days ago' {state}/scores {state}/scores/one && chown -R totum-stage {state}/scores",
                    "systemctl start totum-stage-copy.service",
                    f"touch -d '4 days ago' {state}/copies/totum_1.db {state}/copies/totum_2.db.new",
                    "sleep 1",
                    "systemctl start totum-stage-copy.service",
                )
                assert magnetite.succeed(f"ls {state}/copies/scores").split() == ["one"]
                # The backup refuses an old folder.
                magnetite.succeed(f"find {state}/copies/scores -maxdepth 0 -mmin -5 | grep .")
                copies = magnetite.succeed(f"ls {state}/copies | grep -v scores").split()
                assert len(copies) == 2, copies
                assert all(re.fullmatch(r"totum_[0-9]{10}\.db", copy) for copy in copies), copies
          '';
        };
      };
    };
}
