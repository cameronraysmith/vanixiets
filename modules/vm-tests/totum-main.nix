# On-demand test of how a release brings the real totum another build: the
# module of magnetite with a boot loader's menu, the build found by the SHA-256
# of its store path, the copy of the data, the notice, and nginx with a
# certificate of its own. Two programs stand in for totum, of which the second
# gives the data a form that the first refuses.
#
# It does not establish: totum itself, a sign-in, the refusal to strangers,
# which vmTests.x86_64-linux.web-reach covers, or that the machine boots by GRUB,
# whose menu is only written here. The orders of events in `chosen-build` are in
# its own test.
{ config, lib, ... }:
let
  inherit (config.flake.lib) books stages totumBuilds;
  inherit (config.flake.modules.nixos) secrets observability-notify totum-main;
  domain = "totum.scientistexperience.net";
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
      totum =
        name: form:
        pkgs.writers.writePython3Bin "totum" { } ''
          import os
          import pathlib
          import sys
          from http.server import BaseHTTPRequestHandler, HTTPServer

          if sys.argv[1] in ["copy", "put-back"]:
              assert os.getuid() != 0, "new code runs as root"
              with open("/proc/net/dev") as devices:
                  assert len(devices.readlines()) == 3, "it has a network"
              data = pathlib.Path(sys.argv[2]).read_bytes()
              if sys.argv[1] == "put-back":
                  if int(data.split()[0]) > ${toString form}:
                      sys.exit("the database was made by a later version")
                  if b"unreadable" in data:
                      sys.exit("an entry cannot be read")
              pathlib.Path(sys.argv[3]).write_bytes(data)
              sys.exit()
          assert sys.argv[1:] == ["serve"], sys.argv
          assert "TOTUM_STAGE" not in os.environ
          assert pathlib.Path(os.environ["TOTUM_SIGN_IN_SECRET_FILE"]).read_text()
          data = pathlib.Path(os.environ["TOTUM_DATABASE"])
          form = int(data.read_text().split()[0]) if data.exists() else 0
          if form > ${toString form}:
              sys.exit("the database was made by a later version of the program")
          data.write_text("${toString form} " + " ".join(
              (data.read_text().split()[1:] if form else []) + ["${name}"]
          ))


          class Answer(BaseHTTPRequestHandler):
              def log_message(self, *_):
                  pass

              def do_GET(self):
                  self.send_response(200)
                  self.end_headers()
                  self.wfile.write(f"{data.read_text()}\n".encode())


          address, port = os.environ["TOTUM_LISTEN"].split(":")
          HTTPServer((address, int(port)), Answer).serve_forever()
        '';
      one = totum "one" 1;
      two = totum "two" 2;
      nameOf = package: builtins.hashString "sha256" (builtins.unsafeDiscardStringContext "${package}");
      certificate = pkgs.runCommand "certificate" { nativeBuildInputs = [ pkgs.openssl ]; } ''
        mkdir $out
        openssl req -x509 -newkey ed25519 -nodes -days 3650 -subj /CN=${domain} \
          -addext subjectAltName=DNS:${domain},DNS:files.${domain} -keyout $out/key -out $out/crt
      '';
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        vm-test-evaluates-totum-main = {
          class = "medium";
          measured = false;
        };
      };
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        totum-main = {
          class = "medium";
          measured = false;
          guestMemoryMiB = 1024;
        };
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        totum-main = pkgs.testers.runNixOSTest {
          name = "totum-main";
          # Nobody answers under ntfy's name here, so posts go to a file.
          node.pkgs = lib.mkForce (
            fleetPkgs.extend (
              final: _: {
                ntfy-send = final.writeShellScriptBin "ntfy-send" ''
                  ${final.coreutils}/bin/printf '%s: %s\n' "$2" "''${1//$'\n'/ | }" >>/var/lib/posts/all
                '';
              }
            )
          );
          nodes.machine =
            { config, pkgs, ... }:
            {
              imports = [
                secrets
                observability-notify
                totum-main
                # What the module reads and writes of Rauthy's.
                { options.vanixiets.rauthy = lib.mkOption { type = lib.types.anything; }; }
                # And of the collector's.
                { options.vanixiets.otelCollector = lib.mkOption { type = lib.types.anything; }; }
              ];
              vanixiets.rauthy.main = {
                domain = "auth.example.org";
                administratorId = "somebody";
              };
              vanixiets.totum.build = lib.mkDefault (nameOf one);
              specialisation = {
                new.configuration.vanixiets.totum.build = nameOf two;
                missing.configuration.vanixiets.totum.build = builtins.hashString "sha256" "no build";
              };
              services.observability-notify.units = [ "totum-main-release" ];
              systemd.services.totum-main.serviceConfig.LoadCredential = lib.mkForce [
                "client:${pkgs.writeText "client" "made up"}"
              ];
              systemd.services.totum-main-release.serviceConfig = {
                ReadWritePaths = [ "/var/lib/posts" ];
                # In place of 25 minutes.
                TimeoutStartSec = lib.mkForce 40;
              };
              systemd.timers.totum-main-release.timerConfig.OnActiveSec = lib.mkForce "1s";
              systemd.tmpfiles.rules = [
                "d /var/lib/posts 1777"
                "f /var/lib/posts/all 0666"
              ];
              services.nginx.virtualHosts =
                lib.genAttrs
                  [
                    domain
                    "files.${domain}"
                  ]
                  (_: {
                    enableACME = lib.mkForce false;
                    sslCertificate = "${certificate}/crt";
                    sslCertificateKey = "${certificate}/key";
                  });
              environment.systemPackages = [
                pkgs.curl
                pkgs.chosen-build
                pkgs.sqlite
              ];
              # Every switch writes GRUB's menu, and nothing installs GRUB.
              boot.loader.grub.device = lib.mkOverride 5 "nodev";
              virtualisation.additionalPaths = [
                config.system.build.toplevel
                one
                two
              ];
            };
          testScript =
            { nodes, ... }:
            let
              old = nodes.machine.system.build.toplevel;
              reads = nodes.machine.systemd.services.totum-main.environment.CHOSEN_BUILD_READS;
            in
            ''
              OLD = "${old}"
              NEW = "${old}/specialisation/new"
              MISSING = "${old}/specialisation/missing"
              STAGE = "${books.roots}/checks.x86_64-linux.stage-totum"
              DATA = "/var/lib/totum-main"


              def switch(system: str) -> None:
                  machine.succeed(f"{system}/bin/switch-to-configuration test")


              def accept(system: str) -> None:
                  machine.succeed(f"nix-env -p /nix/var/nix/profiles/system --set {system}")
                  machine.succeed(f"{system}/bin/switch-to-configuration boot")


              def stage(program: str) -> None:
                  machine.succeed(f"mkdir -p $(dirname {STAGE}) && ln -sfn {program} {STAGE}")
                  # As the stage's unit does it, whose umask decides who may enter the folder.
                  machine.succeed(
                      "systemd-run --wait --pipe -p UMask=${stages.hardening.UMask} "
                      f"$(command -v chosen-build) keep ${totumBuilds} {STAGE}/bin/totum"
                  )


              def shows(text: str) -> None:
                  machine.wait_until_succeeds(
                      "curl -sSf --cacert ${certificate}/crt --resolve ${domain}:443:127.0.0.1 "
                      f"https://${domain}/ | grep -x '{text}'",
                      timeout=60,
                  )


              def posts() -> list[str]:
                  return machine.succeed("cat /var/lib/posts/all").splitlines()


              def posts_become(number: int, timeout: int = 90) -> None:
                  machine.wait_until_succeeds(f"test $(wc -l </var/lib/posts/all) = {number}", timeout=timeout)


              machine.wait_for_unit("multi-user.target")

              with subtest("without the build the machine starts, and it is told that nothing runs"):
                  machine.fail("systemctl is-active totum-main.service")
                  machine.succeed("test \"$(systemctl is-failed totum-main.service)\" = inactive")
                  accept(OLD)
                  posts_become(1)
                  assert posts()[0].startswith("fleet-alerts: FAILED totum-main-release.service"), posts()

              with subtest("the build that the release names starts"):
                  stage("${one}")
                  machine.succeed("systemctl start totum-main-release.service")
                  shows("1 one")
                  assert "fleet-releases: https://${domain} runs another version now, the build ${
                    lib.substring 0 12 (nameOf one)
                  }." in posts(), posts()
                  said = len(posts())

              with subtest("nginx hides the health page and answers no other name"):
                  machine.succeed("test $(curl -sk -o /dev/null -w '%{http_code}' --resolve ${domain}:443:127.0.0.1 https://${domain}/health) = 404")
                  machine.succeed("test $(curl -sk -o /dev/null -w '%{http_code}' https://127.0.0.1/) = 421")

              with subtest("the files beside questions have a name of their own, which no log follows"):
                  files = "curl -s --cacert ${certificate}/crt --resolve files.${domain}:443:127.0.0.1 https://files.${domain}"
                  assert "pages of totum" in machine.succeed(f"{files}/")
                  assert "one" in machine.succeed(f"{files}/told-to-nobody")
                  machine.succeed(f"test $({files}/told-to-nobody -X PUT -d x -o /dev/null -w '%{{http_code}}') = 403")
                  machine.succeed("curl -s --cacert ${certificate}/crt --resolve ${domain}:443:127.0.0.1 https://${domain}/told-in-the-log")
                  logs = "(journalctl; cat /var/log/nginx/*)"
                  machine.wait_until_succeeds(f"{logs} | grep told-in-the-log", timeout=30)
                  machine.fail(f"{logs} | grep told-to-nobody")

              with subtest("a release that is not accepted changes neither build nor data"):
                  stage("${two}")
                  switch(NEW)
                  shows("1 one one")
                  machine.fail("ls /var/lib/totum-main-copies/*")
                  job = "systemctl show -P ActiveState totum-main-release"
                  machine.wait_until_succeeds(f"{job} | grep -x activating", timeout=30)
                  switch(OLD)
                  shows("1 one one one")

              with subtest("a release job that is superseded exits without a failure"):
                  machine.wait_until_succeeds(f"{job} | grep -x inactive", timeout=30)

              with subtest("a database without a record is no reason to refuse a build, and one with is"):
                  ask = "rm -f /root/w/copy.db; ${reads} ${two} /root/w"
                  into = "sqlite3 /root/w/totum.db \"INSERT INTO events VALUES"
                  machine.succeed(
                      "chmod 711 /root; install -d -o totum-main /root/w",
                      "sqlite3 /root/w/totum.db 'CREATE TABLE events (aggregate_type TEXT)'",
                      "chown totum-main /root/w/totum.db",
                      ask,
                      f"{into} ('Account'), ('Key'), ('Rights'), ('Session')\"",
                      ask,
                      f"{into} ('Record')\"",
                  )
                  machine.fail(ask)

              with subtest("a build that cannot read the data does not come, and it is told"):
                  machine.succeed("systemctl stop totum-main", f"echo -n ' unreadable' >>{DATA}/totum.db")
                  switch(NEW)
                  shows("1 one one one unreadable one")
                  accept(NEW)
                  machine.wait_until_succeeds("journalctl -u totum-main -o cat | grep 'cannot read the data'", timeout=60)
                  shows("1 one one one unreadable one one")
                  machine.fail("ls -d /var/lib/totum-main-copies/* /var/lib/totum-main-copies.reads-*")
                  machine.wait_until_succeeds("systemctl is-failed totum-main-release", timeout=60)
                  machine.succeed(
                      "systemctl stop totum-main",
                      f"sed -i 's/ unreadable.*//' {DATA}/totum.db",
                  )
                  accept(OLD)
                  switch(OLD)
                  shows("1 one one one one")
                  # While it runs, the next release's start of it does nothing.
                  machine.succeed("systemctl start totum-main-release")

              with subtest("an accepted one brings the build, after a copy of the data"):
                  # The previous release job is still waiting for a different build.
                  switch(MISSING)
                  machine.wait_until_succeeds(f"{job} | grep -x activating", timeout=30)
                  switch(NEW)
                  accept(NEW)
                  # The first start may join the previous job, which is still activating.
                  machine.succeed(*["systemctl start totum-main-release"] * 2, timeout=120)
                  shows("2 one one one one one one two")
                  machine.succeed("grep -x '1 one one one one one one' /var/lib/totum-main-copies/*/totum.db")
                  machine.succeed("test $(stat -c %a:%U /var/lib/totum-main-copies) = 700:root")
                  machine.wait_until_succeeds("grep 'the build ${
                    lib.substring 0 12 (nameOf two)
                  }' /var/lib/posts/all", timeout=60)

              with subtest("the way back, as the module's header says it"):
                  switch(OLD)
                  accept(OLD)
                  machine.succeed("readlink ${totumBuilds}/production | grep -x ${two}")
                  shows("2 one one one one one one two.*")
                  machine.succeed(
                      "systemctl stop totum-main",
                      f"rm -f {DATA}/totum.db {DATA}/totum.db-*",
                      f"cp -a /var/lib/totum-main-copies/*-before-${lib.substring 0 12 (nameOf two)}/. {DATA}/",
                      "systemctl start totum-main",
                  )
                  shows("1 one one one one one one one")
                  machine.wait_until_succeeds("systemctl start totum-main-release", timeout=120)

              with subtest("a build that is not there leaves the old one running, and it is told"):
                  # Within 15 min the notifier sends no second failure of a unit.
                  machine.succeed("rm /var/lib/observability-notify/last-failed/*")
                  said = len(posts())
                  switch(MISSING)
                  accept(MISSING)
                  shows("1 one.*")
                  machine.wait_until_succeeds(
                      f"tail -n +{said + 1} /var/lib/posts/all | grep 'FAILED totum-main-release.service on machine | the release names the build .*, and ${
                        lib.substring 0 12 (nameOf one)
                      } runs'",
                      timeout=90,
                  )
                  machine.succeed("journalctl -u totum-main -o cat | grep 'is not on this machine'")
                  assert "/nix/store" not in "\n".join(posts()), posts()
            '';
        };
      };
    };
}
