# On-demand test of flake.modules.nixos.rauthy with people who use a browser;
# each case in ./rauthy/cases.py and below says what it establishes. Run it on
# every change to the module and, before the deploy, on every new version of
# the package.
#
# It does not establish:
#   - a real provider, mail server, certificate or passkey;
#   - mail by default, with TLS from the first byte;
#   - another browser;
#   - an app that is down when somebody signs out;
#   - the backup's timer and its way off the host;
#   - load.
{ self, ... }:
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
      unit = "rauthy-example";
      names = {
        server = [ "auth.example.org" ];
        people = [ "people.example.org" ];
        world = [
          "app.example.org"
          "other.example.org"
          "strict.example.org"
          "closed.example.org"
          "accounts.example.net"
          "mail.example.org"
        ];
      };
      signInRefusals = pkgs.callPackage ../../pkgs/by-name/sign-in-refusals/package.nix { };
      material = pkgs.runCommand "rauthy-test-material" { nativeBuildInputs = [ pkgs.openssl ]; } ''
        mkdir $out && cd $out
        openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj "/CN=rauthy test authority" \
          -addext keyUsage=critical,keyCertSign,cRLSign -keyout $TMPDIR/ca.key -out ca.crt
        openssl req -newkey rsa:2048 -nodes -subj /CN=example -keyout tls.key -out $TMPDIR/tls.csr
        cat > $TMPDIR/extensions <<END
        subjectAltName=${lib.concatMapStringsSep "," (name: "DNS:${name}") (names.server ++ names.world)}
        extendedKeyUsage=serverAuth
        keyUsage=digitalSignature
        subjectKeyIdentifier=hash
        authorityKeyIdentifier=keyid
        END
        openssl x509 -req -in $TMPDIR/tls.csr -CA ca.crt -CAkey $TMPDIR/ca.key -CAcreateserial \
          -days 3650 -extfile $TMPDIR/extensions -out tls.crt
        openssl x509 -in tls.crt -pubkey -noout | openssl pkey -pubin -outform der \
          | openssl dgst -sha256 -binary | base64 > spki

        # Rauthy takes authorities as text; so does its environment.
        {
          printf 'HTTP_CUST_ROOT_CA_BUNDLE="%s"\n' "$(cat ca.crt)"
          printf 'SMTP_ROOT_CA="%s"\n' "$(cat ca.crt)"
        } > environment

        mkdir secrets
        for key in encryption-1 encryption-2; do openssl rand -base64 32 | tr -d '\n' > secrets/$key; done
        for secret in cluster cluster-new client-app client-other client-strict client-closed; do
          openssl rand -hex 32 | tr -d '\n' > secrets/$secret
        done
        printf 'mail-password' > secrets/smtp
        printf 'rauthy:mail-password\n' > mail-accounts
      '';
      certificate = {
        enableACME = false;
        forceSSL = true;
        sslCertificate = "${material}/tls.crt";
        sslCertificateKey = "${material}/tls.key";
      };
      python = pkgs.python3.withPackages (packages: [
        packages.cryptography
        packages.pyjwt
      ]);
      browserPython = pkgs.python3.withPackages (packages: [ packages.playwright ]);
      chromium = pkgs.playwright-driver.browsers.override {
        withChromium = false;
        withFirefox = false;
        withWebkit = false;
        withFfmpeg = false;
        withChromiumHeadlessShell = true;
      };

      common =
        { containers, ... }:
        {
          system.stateVersion = lib.trivial.release;
          networking.firewall.enable = false;
          networking.hosts = lib.mapAttrs' (
            name: lib.nameValuePair containers.${name}.networking.primaryIPAddress
          ) names;
          security.pki.certificateFiles = [ "${material}/ca.crt" ];
          environment.systemPackages = [ pkgs.curl ];
        };

      credentials = lib.mapAttrsToList (name: file: "${name}:${material}/secrets/${file}");
      clientAt = id: {
        redirect_uris = [ "https://${id}.example.org/${id}/callback" ];
        post_logout_redirect_uris = [ "https://${id}.example.org/bye" ];
        backchannel_logout_uri = "https://${id}.example.org/${id}/backchannel-logout";
        client_uri = "https://${id}.example.org";
      };
      open = {
        mail = {
          server = "mail.example.org";
          port = 587;
          username = "rauthy";
          from = "Example <no-reply@example.org>";
          operator = "operator@example.org";
          registration = "open";
        };
        # With an authority of one's own Rauthy speaks nothing but STARTTLS.
        settings.email.smtp_tls_mode = "starttls";
      };
      variants = {
        inherit open;
        rotated = open // {
          encryptionKey = "2";
          olderEncryptionKeys = [ "1" ];
          clients.other.enable = false;
        };
      };
      helperParts = pkgs.writeText "helper-parts.py" ''
        import importlib.machinery, importlib.util, os, sys

        loader = importlib.machinery.SourceFileLoader("helper", sys.argv[1])
        helper = importlib.util.module_from_spec(importlib.util.spec_from_loader("helper", loader))
        loader.exec_module(helper)
        os.setgroups([0, 1])
        with helper.as_server({"unit": "${unit}"}):
            print(os.getgroups())
        print(sorted(os.getgroups()))
        # The mail library refuses this address.
        instance = {"usedTag": "rauthy_used_example", "domain": "auth.example.org", "mail": {"from": "no-reply@example.org"}}
        helper.tell(instance, "link", [("ada\n@example.org", "en")], account="planted")
      '';
    in
    {
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        rauthy = {
          class = "large";
          reason = "a browser signs in several times and the server starts eight times; 268 s beside other work, too near the 300 s of a medium test";
        };
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        rauthy = pkgs.testers.runNixOSTest {
          name = "rauthy";
          requiredFeatures = {
            nixos-test = true;
            uid-range = true;
          };
          node.pkgs = lib.mkForce fleetPkgs;

          containers.server =
            { extendModules, ... }:
            {
              imports = [
                common
                self.modules.nixos.rauthy
              ];
              vanixiets.rauthy.example = {
                domain = "auth.example.org";
                displayName = "Example";
                administrator = "root@example.org";
                clients = {
                  app = clientAt "app";
                  other = clientAt "other";
                  strict = clientAt "strict" // {
                    force_mfa = true;
                  };
                  closed = clientAt "closed" // {
                    restricted = true;
                    scopes = [
                      "openid"
                      "profile"
                      "email"
                      "groups"
                    ];
                  };
                };
              };
              services.nginx.virtualHosts."auth.example.org" = removeAttrs certificate [ "forceSSL" ];
              # The script makes the first start itself.
              systemd.services.${unit} = {
                wantedBy = lib.mkForce [ ];
                serviceConfig = {
                  EnvironmentFile = [ "${material}/environment" ];
                  LoadCredential = lib.mkOverride 90 (
                    credentials (
                      lib.genAttrs [
                        "encryption-1"
                        "encryption-2"
                        "cluster"
                        "smtp"
                        "client-app"
                        "client-other"
                        "client-strict"
                        "client-closed"
                      ] lib.id
                    )
                  );
                };
              };
              # A drop-in per variant, with what the module gives the unit there,
              # and the command with that variant's description.
              environment.etc = lib.concatMapAttrs (
                name: variant:
                let
                  extended = (extendModules { modules = [ { vanixiets.rauthy.example = variant; } ]; }).config;
                  service = extended.systemd.services.${unit}.serviceConfig;
                in
                {
                  # A container has no secrets of the fleet, so the password's file is named here.
                  "rauthy-variants/${name}.command".source =
                    pkgs.runCommand "${unit}-${name}"
                      {
                        command = lib.getExe (
                          lib.findFirst (package: lib.getName package == unit) null extended.environment.systemPackages
                        );
                        outputs = [
                          "out"
                          "description"
                        ];
                      }
                      ''
                        given=$(grep -o '/nix/store/[^ ]*${unit}.json' $command)
                        sed 's#"mailPasswordFile": null#"mailPasswordFile": "${material}/secrets/smtp"#' $given > $description
                        ! cmp -s $given $description
                        sed "s#$given#$description#" $command > $out
                        chmod +x $out
                      '';
                  "rauthy-variants/${name}.conf".text = ''
                    [Service]
                    ExecStart=
                    ExecStart=${service.ExecStart}
                    ExecStartPost=
                    ExecStartPost=${service.ExecStartPost}
                    ${lib.optionalString (name == "rotated") "LoadCredential=cluster:${material}/secrets/cluster-new"}
                  '';
                }
              ) variants;
            };

          containers.world = {
            imports = [ common ];
            services.nginx = {
              enable = true;
              virtualHosts = {
                "app.example.org" = certificate // {
                  serverAliases = [
                    "other.example.org"
                    "strict.example.org"
                    "closed.example.org"
                  ];
                  locations."/".proxyPass = "http://127.0.0.1:8001";
                };
                "accounts.example.net" = certificate // {
                  locations."/".proxyPass = "http://127.0.0.1:8002";
                };
              };
            };
            systemd.services = {
              app = {
                wantedBy = [ "multi-user.target" ];
                environment.SSL_CERT_FILE = "/etc/ssl/certs/ca-certificates.crt";
                script = "exec ${lib.getExe python} ${./rauthy/web.py} app 8001 https://auth.example.org/auth/v1 ${material}/secrets";
              };
              provider = {
                wantedBy = [ "multi-user.target" ];
                script = "exec ${lib.getExe python} ${./rauthy/web.py} provider 8002 https://accounts.example.net";
              };
              mail = {
                wantedBy = [ "multi-user.target" ];
                script = ''
                  exec ${lib.getExe pkgs.mailpit} --listen 0.0.0.0:8025 --smtp 0.0.0.0:587 \
                    --smtp-tls-cert ${material}/tls.crt --smtp-tls-key ${material}/tls.key --smtp-require-starttls \
                    --smtp-auth-file ${material}/mail-accounts --disable-version-check
                '';
              };
            };
          };

          containers.people = {
            imports = [ common ];
            systemd.services.browser = {
              wantedBy = [ "multi-user.target" ];
              environment.HOME = "/root";
              script = ''
                exec ${lib.getExe browserPython} ${./rauthy/browser.py} serve \
                  "$(echo ${chromium}/chromium_headless_shell-*/*/chrome-headless-shell)" \
                  --no-sandbox --disable-gpu --disable-dev-shm-usage \
                  "--ignore-certificate-errors-spki-list=$(cat ${material}/spki)"
              '';
            };
            environment.systemPackages = [
              (pkgs.writeShellScriptBin "browse" ''
                exec ${lib.getExe browserPython} ${./rauthy/browser.py} run "$1"
              '')
            ];
          };

          testScript = ''
            import json
            import re
            import shlex
            import time
            import urllib.parse
            from collections.abc import Callable
            from typing import Any

            STATE = "/var/lib/${unit}"
            BACKUPS = f"{STATE}/state_machine/backups"
            DROP_IN = "/run/systemd/system/${unit}.service.d"
            PROVIDER = "https://accounts.example.net"


            def browse(expression: str) -> Any:
                return json.loads(people.succeed(f"browse {shlex.quote(expression)}"))


            read: set[str] = set()


            def mailed(address: str, pattern: str) -> str:
                """The newest mail to an address that has the pattern and was not read before."""
                url = "http://127.0.0.1:8025/api/v1"
                query = urllib.parse.quote(f'to:"{address}"')
                for _ in range(40):
                    for message in json.loads(world.succeed(f"curl -sf '{url}/search?query={query}'"))["messages"]:
                        if message["ID"] in read:
                            continue
                        text = json.loads(world.succeed(f"curl -sf {url}/message/{message['ID']}"))["Text"]
                        if re.search(pattern, text):
                            read.add(message["ID"])
                            return text
                    time.sleep(0.5)
                raise Exception(f"no mail to {address} with {pattern}")


            # The instance's command, which `configure` changes as a deploy would.
            commands = ["${unit}"]


            def command(arguments: str) -> str:
                return f"{commands[-1]} {arguments}"


            def at_terminal(arguments: str, typed: str = "") -> str:
                """What the command shows a person, who types one line."""
                run = f"script -qec {shlex.quote('SUDO_USER=carol ' + command(arguments))} /dev/null"
                return server.succeed(f"(sleep 1; echo {shlex.quote(typed)}; sleep 1) | {run}").replace("\r", "")


            def link(email: str) -> str:
                shown = at_terminal("link", email)
                found = re.search(r"https://\S+/reset/\S+", shown)
                assert found, shown
                return found.group(0)


            def uses() -> list[str]:
                return server.succeed("journalctl -q -t rauthy_used_example -o cat").splitlines()


            def configure(name: str) -> None:
                """Run a variant of the instance, as a deploy would."""
                server.succeed(
                    f"""
                    set -e
                    mkdir -p {DROP_IN}
                    cp -L /etc/rauthy-variants/{name}.conf {DROP_IN}/variant.conf
                    systemctl daemon-reload
                    systemctl restart ${unit}
                    """
                )
                commands.append(f"/etc/rauthy-variants/{name}.command")


            def sign_ins(since: str) -> tuple[int, int]:
                """How many the alert's counter finds refused, and how many let in."""
                server.succeed(f"${lib.getExe signInRefusals} /tmp/counts @{since} example=rauthy:${unit}.service")
                counts = re.findall(r'^vanixiets_sign_in_last_hour\{.*\} (\d+)$', server.succeed("cat /tmp/counts"), re.M)
                return int(counts[0]), int(counts[1])


            def restart() -> None:
                server.succeed("systemctl restart ${unit}")


            def upstream_person(email: str) -> None:
                world.succeed(f"curl -sf 'http://127.0.0.1:8002/person?email={email}'")


            def forged_address_is_ignored() -> None:
                seen = people.succeed(
                    "curl -sf -H 'X-Real-IP: 192.0.2.9' -H 'X-Forwarded-For: 192.0.2.9' "
                    "https://auth.example.org/auth/v1/whoami"
                )
                own = people.succeed("getent ahostsv4 people.example.org").split()[0]
                assert "192.0.2.9" not in seen and own in seen, f"{own}: {seen}"


            def copies() -> set[str]:
                _, listing = server.execute(f"ls {BACKUPS} | grep -E '^backup_node_1_[0-9]+\\.sqlite$'")
                return set(listing.split())


            def backup(start: Callable[[], Any]) -> str:
                """Have the server make a copy, and take it where the host's backup job would."""
                before = copies()
                start()
                for _ in range(60):
                    if made := copies() - before:
                        name = made.pop()
                        server.succeed(f"mkdir -p /root/copies && cp {BACKUPS}/{name} /root/copies/")
                        return f"/root/copies/{name}"
                    time.sleep(0.5)
                raise Exception("no copy was made")


            def deletions(since: int) -> list[str]:
                return server.succeed(command(f"deletions {since}")).splitlines()


            def record_deletions() -> None:
                """The nightly unit, and the host's backup taking its file along with the copy."""
                # Neither a forged line nor a broken one counts.
                server.succeed("logger -t rauthy_deleted_example 'abcdefabcdefabcdefabcdef owner'")
                server.succeed("logger -t rauthy_deleted_example 'nothing of the kind, at all'")
                server.succeed(
                    f"systemctl start ${unit}-deletions && cp {BACKUPS}/deletions.txt /root/copies/"
                )
                listed = server.succeed("cat /root/copies/deletions.txt")
                assert re.match(r"# written \d+\n", listed) and len(listed.splitlines()) == 3 and "@" not in listed, listed


            def leaks(value: str) -> set[str]:
                """Where a secret can be read: the journal, a unit, or a file of the instance a unit names."""
                quoted = shlex.quote(value)
                units = "/etc/systemd/system/ /run/systemd/system/"
                named = f"grep -RhoE '/nix/store/[^ ]*${unit}\\.(toml|json)' {units} | sort -u"
                found = {
                    "journal": f"journalctl -o cat | grep -F -- {quoted}",
                    "unit": f"grep -RF -- {quoted} {units}",
                    "file": f"grep -F -- {quoted} $({named})",
                }
                return {place for place, search in found.items() if server.execute(search)[0] == 0}


            def no_secret_leaked() -> None:
                for name in server.succeed("ls ${material}/secrets").split():
                    places = leaks(server.succeed(f"cat ${material}/secrets/{name}"))
                    assert not places, f"{name} is in {places}"


            def forget_journal() -> None:
                """As on a new host."""
                no_secret_leaked()
                server.succeed("journalctl --rotate && journalctl --vacuum-time=1s")
                server.fail("journalctl -q -t rauthy_deleted_example | grep .")


            def lose_state() -> None:
                server.succeed(f"systemctl stop ${unit} && rm -rf {STATE}")


            def restore(copy: str) -> str:
                return at_terminal(f"restore {copy}")


            def refuses_a_broken_copy() -> None:
                server.succeed("echo 'no database' > /root/copies/broken.sqlite")
                output = server.fail(command("restore --without-deletions /root/copies/broken.sqlite 2>&1"))
                assert "It runs again on the database it had before" in output, output
                server.fail(f"test -e {STATE}/before-restore")


            def stays_down(reason: str) -> None:
                """The start failed for a reason that is in the journal, and is not repeated."""
                time.sleep(7)
                assert server.execute("systemctl is-failed ${unit}")[0] == 0
                state = server.succeed("systemctl show -P ExecMainStatus ${unit}").strip()
                assert state == "78", state
                journal = server.succeed("journalctl -u ${unit} -o cat -n 60")
                assert reason in journal, journal


            def nothing_listens(seconds: int) -> None:
                for _ in range(seconds):
                    listening = server.succeed("ss -Hltn")
                    assert not re.search(r":818[0-2]\b", listening), listening
                    time.sleep(1)


            start_all()
            world.wait_for_open_port(8001)
            world.wait_for_open_port(8002)
            world.wait_for_open_port(587)
            people.wait_for_open_port(7000)
            server.wait_for_unit("nginx.service")

            with subtest("0. a first start whose second step fails leaves no server"):
                server.succeed(
                    f"""
                    set -e
                    mkdir -p {DROP_IN}
                    read -r helper _ description < <(sed -n 's/^ExecStartPost=//p' /etc/systemd/system/${unit}.service)
                    sed 's/"root@example.org"/"no address"/' "$description" > /run/planted.json
                    ! cmp -s "$description" /run/planted.json
                    printf '[Service]\\nExecStartPost=\\nExecStartPost=%s started /run/planted.json\\n' "$helper" \
                      > {DROP_IN}/planted.conf
                    chmod 0644 /run/planted.json
                    systemctl daemon-reload
                    """
                )
                server.fail("systemctl start ${unit}")
                nothing_listens(12)
                journal = server.succeed("journalctl -u ${unit} -o cat")
                assert "The first start failed. POST /users: 400" in journal, journal
                stays_down("so the server stays down")
                server.succeed(f"systemctl stop ${unit} && rm -rf {DROP_IN} {STATE}/* && systemctl daemon-reload")
                server.succeed("systemctl start ${unit}")
                server.fail(f"test -e {STATE}/first-start.json")

            ${builtins.readFile ./rauthy/cases.py}

            with subtest("11. an encryption key that replaced another of its number is refused"):
                server.succeed(
                    f"""
                    set -e
                    systemctl stop ${unit}
                    mkdir -p {DROP_IN}
                    printf '[Service]\\nLoadCredential=encryption-1:${material}/secrets/encryption-2\\n' \
                      > {DROP_IN}/planted.conf
                    systemctl daemon-reload
                    """
                )
                server.fail("systemctl start ${unit}")
                stays_down("The encryption key 1 is not the one this database was written with")
                server.succeed(f"systemctl stop ${unit} && rm {DROP_IN}/planted.conf && systemctl daemon-reload")
                server.succeed("systemctl start ${unit}")

            with subtest("12. an administrator who allows passwords stops the next start"):
                browse("root.sign_in()")
                policy = {"length_min": 8, "length_max": 64}
                browse(f"root.do('PUT', '/password_policy', {policy!r})")
                status, answer = browse(f"root.set_password('ada@example.org', {PASSWORD!r})")
                assert status == 200, f"{status}: {answer}"
                server.fail("systemctl restart ${unit}")
                stays_down("An administrator changed the password policy")
                assert "ada@example.org" in at_terminal("forbid-passwords")
                browse("root.sign_in()")
                refused_password(browse(f"root.set_password('ada@example.org', {PASSWORD!r})"))
                browse("ada.sign_in()")

            with subtest("13. each use of the command is in the journal and in a mail"):
                account = browse("ada.id()")
                # The page offers a link only to somebody without a passkey.
                browse("root.delete_passkeys('ada@example.org')")

                # To the server, a passkey that it has lost is one it refuses.
                time.sleep(1)
                since = server.succeed("date +%s").strip()
                assert sign_ins(since) == (0, 0)
                for _ in range(3):
                    browse("ada.refused('Passkey')")
                refused, worked = sign_ins(since)
                assert refused >= 3 and worked == 0, (refused, worked)
                browse("root.sign_in()")
                assert sign_ins(since) == (refused, 1)

                browse("ada.ask_for_link('ada@example.org')")
                newest_link("ada@example.org")
                made = link("ada@example.org")
                assert "delete every passkey there that is not yours" in mailed("ada@example.org", "one-time link for your account")
                assert uses()[-1] == f"link account={account} by=carol outcome=done mail=sent"
                mailed("root@example.org", "made passwords impossible again")
                mailed("root@example.org", r"restored a backup of auth.example.org on the server \(done\)")
                world.succeed("systemctl stop mail")
                assert link("ada@example.org") == made
                assert uses()[-1] == f"link account={account} by=carol outcome=done mail=failed"
                world.succeed("systemctl start mail")
                lines = uses()
                for found in ("link account=", "restore by=carol outcome=done", "forbid-passwords by=carol outcome=done"):
                    assert any(line.startswith(found) for line in lines), lines
                assert not [line for line in lines if "@" in line or "http" in line], lines
                # Without a terminal: no link, and nobody's address.
                before = len(lines)
                refusal = server.fail(f"echo ada@example.org | {command('link')} 2>&1")
                assert "works at a terminal only" in refusal and "https://" not in refusal, refusal
                assert len(uses()) == before
                listed = server.succeed(command("deletions"))
                assert "IS BACK" in listed and "@" not in listed, listed

            with subtest("14. the command is not led out of the server's directory, nor keeps root's groups there"):
                server.succeed(
                    f"""
                    set -e
                    systemctl stop ${unit}
                    mv {STATE} {STATE}.aside
                    install -d -o ${unit} -g ${unit} -m 0700 {STATE}
                    install -d -m 0755 /run/roots /run/roots/db
                    ln -s /run/roots {STATE}/state_machine
                    """
                )
                server.fail(command(f"restore --without-deletions {new_copy}"))
                server.succeed("test -d /run/roots/db")
                server.succeed(f"systemctl stop ${unit}; rm -rf {STATE} && mv {STATE}.aside {STATE}")
                server.succeed("systemctl start ${unit}")
                groups = server.succeed(
                    f"""
                    helper=$(grep -o '/nix/store/[^ ]*/bin/rauthy-instance' {commands[-1]})
                    ${lib.getExe pkgs.python3} ${helperParts} $helper
                    """
                )
                assert groups.split("\n")[:2] == ["[]", "[0, 1]"], groups
                assert uses()[-1] == "link account=planted by=unknown outcome=done mail=failed", uses()

            with subtest("15. no secret is in the journal, a unit or the configuration"):
                no_secret_leaked()
                server.succeed(
                    """
                    set -e
                    logger planted-secret
                    echo planted-secret > /run/planted
                    ln -s /run/planted /run/systemd/system/planted.service
                    """
                )
                assert leaks("planted-secret") == {"journal", "unit"}
                assert "file" in leaks("root@example.org")
          '';
        };
      };
    };
}
