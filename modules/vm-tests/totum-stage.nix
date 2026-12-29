# vmTests.x86_64-linux.totum-stage: magnetite's module for totum's stage, with a
# stand-in for totum. The unit starts once the build server's link is there,
# only cinnabar's address gets an answer, and the program can open a connection
# to port 443 of the sign-in server's address and to no other port of loopback.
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
      stub = pkgs.writers.writePython3Bin "totum" { } ''
        import os
        import pathlib
        import socket
        import sys
        from http.server import BaseHTTPRequestHandler, HTTPServer

        assert sys.argv[1:] == ["serve"], sys.argv
        assert os.environ["TOTUM_STAGE"] == "1"
        assert pathlib.Path(os.environ["TOTUM_SIGN_IN_SECRET_FILE"]).read_text()
        pathlib.Path(os.environ["TOTUM_DATABASE"]).touch()


        class Answer(BaseHTTPRequestHandler):
            def do_GET(self):
                said = "ready"
                if self.path != "/":
                    port, address = self.path[1:].split("/")
                    try:
                        socket.create_connection((address, int(port)), 5).close()
                        said = "open"
                    except OSError as error:
                        said = type(error).__name__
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
          reason = "three containers, one start of nginx and of a stand-in, and a few requests";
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

            with subtest("the program reaches the sign-in server and no other port of loopback"):
                magnetite.succeed(
                    "systemd-run --unit=other python3 -m http.server --bind 127.0.0.1 9000",
                    "systemd-run --unit=sign-in python3 -m http.server --bind ${hosts.magnetite.address} 443",
                )
                magnetite.wait_until_succeeds("curl -sf http://127.0.0.1:9000/", timeout=30)
                magnetite.wait_until_succeeds("curl -sf 'http://[${hosts.magnetite.address}]:443/'", timeout=30)
                assert tried(443, "${hosts.magnetite.address}") == "open"
                assert tried(9000, "127.0.0.1") != "open"
          '';
        };
      };
    };
}
