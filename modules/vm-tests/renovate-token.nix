# vmTests.x86_64-linux.renovate-token: no other account can read the token of
# the renovate unit (modules/nixos/renovate.nix) from the process list. Each
# machine runs the unit once with a planted token, against a stand-in for
# GitHub that wants it for every request of Git, while another account reads
# every command line. The run clones, looks a second repository up and pushes.
# The unit asks the stand-in for its token, and the request has to name the served
# repositories and nothing else. When the answer does not list exactly these,
# the unit fails, keeps no token and does not start Renovate.
# `service` is the unit as it is. `plain` has Renovate's own way with Git
# instead, where the account does find the token.
{ config, lib, ... }:
let
  inherit (config.flake.modules.nixos) renovate;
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
      planted = pkgs.runCommand "renovate-token-planted" { nativeBuildInputs = [ pkgs.openssl ]; } ''
        mkdir $out
        printf ghs_%s "$(openssl rand -hex 18)" >$out/token
        openssl req -x509 -newkey rsa:2048 -nodes -days 36500 -subj /CN=github.com \
          -addext subjectAltName=DNS:github.com,DNS:api.github.com \
          -keyout $out/key -out $out/certificate
      '';

      rules = pkgs.writeText "renovate.json" (
        builtins.toJSON {
          extends = [ ];
          customManagers = [
            {
              customType = "regex";
              managerFilePatterns = [ "/^pin$/" ];
              matchStrings = [
                "(?<depName>\\S+) (?<packageName>\\S+) (?<currentValue>\\S+) (?<currentDigest>[0-9a-f]{40})"
              ];
              datasourceTemplate = "git-refs";
            }
          ];
        }
      );

      repositories =
        pkgs.runCommand "renovate-token-repositories" { nativeBuildInputs = [ pkgs.git ]; }
          ''
            export HOME=$TMPDIR
            git init -q -b main work
            cp ${rules} work/renovate.json
            echo "ironstar https://github.com/sciexp/ironstar main ${lib.fixedWidthString 40 "0" "1"}" >work/pin
            git -C work add .
            git -C work -c user.name=test -c user.email=test@invalid commit -qm first
            mkdir -p $out/sciexp
            git clone -q --bare work $out/sciexp/ironstar.git
            git -C $out/sciexp/ironstar.git config http.receivepack true
          '';

      machine =
        { lib, pkgs, ... }:
        {
          imports = [
            {
              options.vanixiets.secrets = lib.mkOption { type = lib.types.attrsOf lib.types.anything; };
            }
            renovate
          ];
          virtualisation.memorySize = 3072;
          networking.hosts."127.0.0.1" = [
            "github.com"
            "api.github.com"
          ];
          users.users.onlooker.isNormalUser = true;

          # Any RSA key can sign, for the stand-in does not check it.
          vanixiets.secrets.renovate-github-app-secret-key.files."key.pem".path = "${planted}/key";
          services.renovate = {
            enable = lib.mkForce true;
            environment = {
              NODE_EXTRA_CA_CERTS = "${planted}/certificate";
              GIT_SSL_CAINFO = "${planted}/certificate";
              CURL_CA_BUNDLE = "${planted}/certificate";
              LOG_LEVEL = "debug";
            };
            settings.repositories = lib.mkForce [ "sciexp/ironstar" ];
          };
          systemd.timers.renovate.enable = false;
          systemd.services.github = {
            wantedBy = [ "multi-user.target" ];
            path = [ pkgs.git ];
            serviceConfig.StateDirectory = "github";
            preStart = "cp -rT --no-preserve=mode ${repositories} /var/lib/github";
            script = ''
              exec ${pkgs.python3.interpreter} ${./renovate-token/github.py} \
                443 ${planted}/certificate ${planted}/key /var/lib/github ${planted}/token
            '';
          };
          systemd.services.onlooker = {
            wantedBy = [ "multi-user.target" ];
            serviceConfig = {
              User = "onlooker";
              RuntimeDirectory = "onlooker";
            };
            script = "exec ${pkgs.python3.interpreter} ${./renovate-token/onlooker.py} ${planted}/token /run/onlooker/found";
          };
        };
    in
    {
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        renovate-token = {
          class = "medium";
          measured = false;
        };
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        renovate-token = pkgs.testers.runNixOSTest {
          name = "renovate-token";
          node.pkgs = lib.mkForce fleetPkgs;
          nodes.service = machine;
          nodes.plain =
            { lib, pkgs, ... }:
            {
              imports = [ machine ];
              services.renovate.settings.gitUrl = lib.mkForce "default";
              systemd.services.renovate.path = lib.mkOrder 400 [ pkgs.git ];
            };
          testScript = ''
            import json

            def look(machine):
                machine.wait_for_unit("onlooker.service")
                machine.wait_for_open_port(443)
                machine.succeed("systemctl start --wait renovate.service")
                machine.succeed("journalctl -u github.service | grep 'POST .*git-receive-pack HTTP/1.1. 200'")
                asked = machine.succeed("journalctl -u github.service -o cat | sed -n 's/^asked for a token: //p'")
                assert json.loads(asked) == {"repositories": ["ironstar"]}, asked
                return json.loads(machine.succeed("cat /run/onlooker/found"))

            start_all()
            with subtest("the look finds the token where Renovate has its own way"):
                found = look(plain)
                assert any("git-remote-https" in line for line in found["with token"]), found
            with subtest("no command of the service carries it"):
                found = look(service)
                assert found["git"], "the account saw no command of Git, so it proves nothing"
                assert not found["with token"], found
            unit = "journalctl -u renovate.service -o cat"
            service.succeed(f"{unit} | grep -Fx \"the GitHub token of this run can access: sciexp/ironstar\"")
            started = f"{unit} | grep -c 'Renovate started'"
            before = service.succeed(started)
            for case, opens, said in [
                ("one repository more", ["sciexp/ironstar", "sciexp/other"], "sciexp/ironstar, sciexp/other"),
                ("another repository", ["sciexp/other"], "sciexp/other"),
                ("no list", None, "none"),
            ]:
                with subtest(f"an answer with {case} ends the run"):
                    answer = json.dumps({"repositories": opens and [{"full_name": name} for name in opens]})
                    service.succeed(f"echo '{answer}' >/var/lib/github/other-answer")
                    service.fail("systemctl start --wait renovate.service")
                    service.succeed(f"{unit} | grep -F 'the GitHub token can access {said}, but must access exactly sciexp/ironstar'")
                    service.fail("test -e /run/renovate/token")
                    assert service.succeed(started) == before
            service.fail(f"{unit} | grep -Ff ${planted}/token")
          '';
        };
      };
    };
}
