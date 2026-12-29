# vmTests.x86_64-linux.gitea-sign-in: people sign in to Gitea
# (flake.modules.nixos.gitea) through Kanidm (flake.modules.nixos.kanidm),
# with a real browser in one container. The secrets are made there at the
# start by the modules' own generator scripts, so none is in the store.
#
# It does not establish a sign-in through GitHub, for the test uses the
# account's password instead. Nor does it establish a passkey, ACME's
# certificate, or how the secrets reach the host.
{ self, ... }:
let
  forge = "git.scientistexperience.net";
  accounts = "accounts.scientistexperience.net";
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
      material = pkgs.runCommand "gitea-sign-in-material" { nativeBuildInputs = [ pkgs.openssl ]; } ''
        mkdir $out && cd $out
        openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj "/CN=sign-in test authority" \
          -addext keyUsage=critical,keyCertSign,cRLSign -keyout $TMPDIR/ca.key -out ca.crt
        openssl req -newkey rsa:2048 -nodes -subj /CN=${forge} -keyout tls.key -out $TMPDIR/tls.csr
        cat > $TMPDIR/extensions <<END
        subjectAltName=DNS:${forge},DNS:${accounts}
        extendedKeyUsage=serverAuth
        keyUsage=digitalSignature
        subjectKeyIdentifier=hash
        authorityKeyIdentifier=keyid
        END
        openssl x509 -req -in $TMPDIR/tls.csr -CA ca.crt -CAkey $TMPDIR/ca.key -CAcreateserial \
          -days 3650 -extfile $TMPDIR/extensions -out tls.crt
        openssl x509 -in tls.crt -pubkey -noout | openssl pkey -pubin -outform der \
          | openssl dgst -sha256 -binary | base64 > spki
      '';
      certificate = {
        enableACME = lib.mkForce false;
        forceSSL = true;
        sslCertificate = "${material}/tls.crt";
        sslCertificateKey = "${material}/tls.key";
      };
      browserPython = pkgs.python3.withPackages (packages: [
        packages.pillow
        packages.playwright
      ]);
      chromium = pkgs.playwright-driver.browsers.override {
        withChromium = false;
        withFirefox = false;
        withWebkit = false;
        withFfmpeg = false;
        withChromiumHeadlessShell = true;
      };
      secretsDirectory = "/run/test-secrets";
      # `vanixiets.secrets` without clan: each file at a path where
      # test-secrets.service puts what the entry's script makes.
      runtimeSecrets =
        { config, ... }:
        {
          options.vanixiets.secrets = lib.mkOption {
            default = { };
            type = lib.types.attrsOf (
              lib.types.submodule (
                { name, ... }:
                let
                  directory = "${secretsDirectory}/${name}";
                in
                {
                  options = {
                    script = lib.mkOption { type = lib.types.lines; };
                    runtimeInputs = lib.mkOption {
                      type = lib.types.listOf lib.types.package;
                      default = [ ];
                    };
                    files = lib.mkOption {
                      type = lib.types.attrsOf (
                        lib.types.submodule (
                          { name, ... }:
                          {
                            freeformType = lib.types.attrsOf lib.types.anything;
                            options.path = lib.mkOption {
                              type = lib.types.str;
                              default = "${directory}/${name}";
                            };
                          }
                        )
                      );
                    };
                  };
                }
              )
            );
          };
          config.systemd.services.test-secrets = {
            before = [
              "gitea.service"
              "kanidm.service"
            ];
            requiredBy = [
              "gitea.service"
              "kanidm.service"
            ];
            serviceConfig = {
              Type = "oneshot";
              RemainAfterExit = true;
            };
            script = lib.concatStrings (
              lib.mapAttrsToList (name: secret: ''
                (
                  out=${secretsDirectory}/${name}
                  mkdir -p "$out"
                  PATH=${lib.makeBinPath secret.runtimeInputs}:$PATH
                  ${secret.script}
                )
                ${lib.concatStrings (
                  lib.mapAttrsToList (_: file: ''
                    chown ${file.owner or "root"}:${file.group or "root"} ${file.path}
                    chmod ${file.mode or "0400"} ${file.path}
                  '') secret.files
                )}
              '') config.vanixiets.secrets
            );
          };
        };
    in
    {
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        gitea-sign-in = {
          class = "medium";
          measured = false;
          reason = "one container starts PostgreSQL, Kanidm and Gitea, the last one four times, and a browser for each step";
        };
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        gitea-sign-in = pkgs.testers.runNixOSTest {
          name = "gitea-sign-in";
          requiredFeatures = {
            nixos-test = true;
            uid-range = true;
          };
          node.pkgs = lib.mkForce fleetPkgs;

          containers.server =
            { config, ... }:
            {
              imports = [
                runtimeSecrets
                self.modules.nixos.gitea
                self.modules.nixos.kanidm
              ];
              system.stateVersion = lib.trivial.release;
              networking.hosts."127.0.0.1" = [
                forge
                accounts
              ];
              security.pki.certificateFiles = [ "${material}/ca.crt" ];

              # The one secret a person enters.
              vanixiets.secrets.gitea-github-oauth.script = lib.mkForce ''
                echo invented-id > $out/client-id
                echo invented-secret > $out/client-secret
              '';
              # A container's sshd runs without PAM and refuses a locked
              # account; "*" is no password and does not lock it.
              users.users.gitea.hashedPassword = "*";
              # The owner of one of Kanidm's client secrets.
              users.users.omnigent = {
                isSystemUser = true;
                group = "omnigent";
              };
              users.groups.omnigent = { };

              services = {
                postgresql.enable = true;
                openssh.enable = true;
                nginx = {
                  enable = true;
                  recommendedProxySettings = true;
                  virtualHosts = {
                    ${forge} = certificate;
                    ${accounts} = certificate;
                  };
                };
                kanidm.server.settings = {
                  tls_chain = lib.mkForce "${material}/tls.crt";
                  tls_key = lib.mkForce "${material}/tls.key";
                };
              };
              security.acme = {
                acceptTerms = true;
                defaults.email = "test@example.org";
                certs.${accounts}.webroot = "/var/lib/acme/acme-challenge";
              };
              systemd.services = {
                "acme-${accounts}".enable = false;
                "acme-order-renew-${accounts}".enable = false;
                kanidm-site-branding.enable = false;
              };

              environment.systemPackages = [
                config.services.kanidm.package
                config.services.gitea.package
                pkgs.curl
                pkgs.git
                pkgs.jq
                (pkgs.writeShellScriptBin "browse" ''
                  export HOME=/root
                  exec ${lib.getExe browserPython} ${./gitea-sign-in/browser.py} \
                    "$(echo ${chromium}/chromium_headless_shell-*/*/chrome-headless-shell)" \
                    "$(cat ${material}/spki)" "$@"
                '')
                # Notes, while it runs, each process that has a Kanidm client
                # secret among its arguments, and each that is given the file.
                (pkgs.writeShellScriptBin "watch-arguments" ''
                  secret=$(cat ${secretsDirectory}/kanidm-oauth2-gitea/secret)
                  while :; do
                    for process in /proc/[0-9]*/cmdline; do
                      { IFS= read -r -d "" -n 100000 arguments < <(tr '\0' ' ' < "$process"); } 2>/dev/null
                      case "$arguments" in
                        *"$secret"*) echo exposed >> /root/arguments ;;
                        *--secret-file*kanidm-client-secret*) echo file >> /root/arguments ;;
                      esac
                    done
                  done
                '')
              ];
              environment.variables = {
                KANIDM_URL = "https://${accounts}";
                KANIDM_NAME = "idm_admin";
              };
            };

          testScript = ''
            import json
            import shlex
            import urllib.parse
            from typing import Any

            GITEA = "https://${forge}"
            KANIDM = "https://${accounts}"
            SECRETS = "${secretsDirectory}"
            SECRET = f"{SECRETS}/kanidm-oauth2-gitea/secret"
            OWNER = "cameronraysmith"
            CALLBACK = f"{GITEA}/user/oauth2/kanidm/callback"
            # The cards of a person in every app's group, and where each goes.
            CARDS = {
                "All sites": "https://portal.${self.lib.fleet.siteDomain}/",
                "Gitea": f"{GITEA}/user/oauth2/kanidm",
                "Matrix": "https://app.cinny.in/login/matrix.scientistexperience.net",
                "Merge queue": "https://mq.scientistexperience.net/",
                "nixbot": "https://nixbot.scientistexperience.net/",
                "ntfy": "https://ntfy.${self.lib.fleet.domain}/fleet-alerts",
                "Observability": "https://obs.scientistexperience.net/",
                "Omnigent": "https://omni.scientistexperience.net/",
            }


            def browse(*words: str) -> Any:
                return json.loads(server.succeed(shlex.join(["browse", *words])))


            def gitea(arguments: str) -> str:
                environment = "GITEA_WORK_DIR=/var/lib/gitea GITEA_CUSTOM=/var/lib/gitea/custom HOME=/var/lib/gitea"
                return server.succeed(f"cd /var/lib/gitea && runuser -u gitea -- env {environment} gitea {arguments}")


            def sources() -> dict[str, str]:
                """The sign-in sources' numbers by name."""
                rows = [line.split() for line in gitea("admin auth list").splitlines()]
                return {row[1]: row[0] for row in rows if len(row) == 4 and row[0].isdigit()}


            def sql(query: str) -> str:
                return server.succeed(f"runuser -u postgres -- psql -d gitea -Atc {shlex.quote(query)}").strip()


            def people() -> list[str]:
                return sql('SELECT name FROM "user" WHERE type = 0 ORDER BY id').split()


            def links() -> str:
                """Each link, as the account's name and the source's."""
                return sql(
                    'SELECT u.name || \' \' || s.name FROM external_login_user e JOIN "user" u ON u.id = e.user_id '
                    "JOIN login_source s ON s.id = e.login_source_id ORDER BY 1"
                )


            def access_goes_on() -> None:
                """The token and the SSH key made before the Kanidm source was there."""
                name = server.succeed(
                    f"curl -sS --fail -H @/root/token-header {GITEA}/api/v1/user | jq -r .login"
                ).strip()
                assert name == OWNER, name
                server.succeed("rm -rf /root/work && git -c http.extraHeader=\"$(cat /root/token-header)\" "
                               f"clone -q {GITEA}/{OWNER}/demo.git /root/work")
                server.succeed(
                    "cd /root/work && git -c user.name=t -c user.email=t@example.org commit -q --allow-empty -m more "
                    "&& git -c http.extraHeader=\"$(cat /root/token-header)\" push -q origin HEAD"
                )
                ssh = "ssh -F /dev/null -i /root/key -o StrictHostKeyChecking=accept-new -o BatchMode=yes"
                heads = server.succeed(f"GIT_SSH_COMMAND='{ssh}' git ls-remote gitea@localhost:{OWNER}/demo.git HEAD")
                assert heads.split()[0] == server.succeed("git -C /root/work rev-parse HEAD").strip(), heads


            def restart_gitea() -> None:
                server.succeed("systemctl restart gitea.service")
                server.wait_until_succeeds(f"curl -sS --fail -o /dev/null {GITEA}/user/login")


            server.wait_for_unit("kanidm.service")
            server.wait_for_unit("gitea.service")
            server.wait_for_unit("nginx.service")

            with subtest("the owner has an account, a token and an SSH key before there is a Kanidm source"):
                assert people() == [OWNER], people()
                gitea(f"admin auth delete --id {sources()['kanidm']}")
                assert list(sources()) == ["github"], sources()
                api = f"curl -sS --fail -H 'Content-Type: application/json' {GITEA}/api/v1"
                server.succeed(
                    f"{api}/users/{OWNER}/tokens --netrc-file <(printf 'machine ${forge} login {OWNER} password %s' "
                    f"\"$(cat {SECRETS}/gitea-admin-password/password)\") "
                    "-d '{\"name\":\"before\",\"scopes\":[\"all\"]}' "
                    "| jq -r '\"Authorization: token \" + .sha1' > /root/token-header"
                )
                server.succeed("ssh-keygen -q -t ed25519 -N \"\" -f /root/key")
                server.succeed(
                    "jq -n --rawfile key /root/key.pub '{title: \"key\", key: $key}' "
                    f"| {api}/user/keys -H @/root/token-header -d @- > /dev/null"
                )
                server.succeed(
                    f"{api}/user/repos -H @/root/token-header -d '{{\"name\":\"demo\",\"auto_init\":true}}' > /dev/null"
                )
                access_goes_on()

            with subtest("a start adds the source, and no process has the secret among its arguments"):
                server.succeed("systemd-run --unit watch-arguments --setenv=PATH=$PATH $(command -v watch-arguments)")
                restart_gitea()
                server.succeed("systemctl stop watch-arguments.service")
                assert sorted(sources()) == ["github", "kanidm"], sources()
                seen = set(server.succeed("sort -u /root/arguments").split())
                assert seen == {"file"}, seen
                stored = sql("SELECT md5(cfg::json->>'ClientSecret') FROM login_source WHERE name = 'kanidm'")
                assert stored == server.succeed(f"md5sum {SECRET}").split()[0], "the source has another secret"
                access_goes_on()

            with subtest("Kanidm has four people, two of them in Gitea's group"):
                server.succeed(
                    f"KANIDM_PASSWORD=$(cat {SECRETS}/kanidm-idm-admin-password/password) kanidm login",
                    "mkdir -p -m 700 /root/passwords",
                )
                for person in ("ada", "stranger", "guest", "reader"):
                    server.succeed(f"kanidm person create {person} {person}")
                    server.succeed(
                        "umask 077; config=$(systemctl cat kanidm | sed -n 's/^ExecStart=.* -c \\(.*\\)$/\\1/p'); "
                        f"kanidmd scripting recover-account -c $config {person} 2>/dev/null "
                        f"| jq -r .output > /root/passwords/{person}"
                    )
                for person in ("ada", "guest"):
                    server.succeed(f"kanidm group add-members perses_users {person}")

            with subtest("before the link, Kanidm opens no account, although the person may sign in"):
                got = browse("ada", "button")
                assert got["offered"] == ["/user/oauth2/github", "/user/oauth2/kanidm"], got
                assert (got["kanidm"], got["path"], got["account"]) == ("sent on", "/user/link_account", None), got
                assert (people(), links()) == ([OWNER], ""), (people(), links())
                server.succeed("rm /root/ada.json")

            with subtest("the owner links Kanidm while signed in to his account"):
                got = browse("ada", "password", OWNER, f"{SECRETS}/gitea-admin-password/password")
                assert got == OWNER, got
                got = browse("ada", "link")
                assert got == {
                    "before": [],
                    "kanidm": "sent on",
                    "path": "/user/settings/security",
                    "links": ["kanidm"],
                }, got
                assert (people(), links()) == ([OWNER], f"{OWNER} kanidm"), (people(), links())
                server.succeed("rm /root/ada.json")

            with subtest("the card has Gitea's logo, and a click on it ends signed in to that account"):
                logo = server.succeed("sha256sum ${fleetPkgs.gitea.src}/assets/logo.svg").split()[0]
                got = browse("ada", "cards")
                assert got["Gitea"] == {
                    "picture": "/ui/images/oauth2/gitea",
                    "sha256": logo,
                    "drawn": True,
                    "goes to": f"{GITEA}/user/oauth2/kanidm",
                }, got
                server.succeed("rm /root/ada.json")
                got = browse("ada", "card")
                assert (got["kanidm"], got["account"]) == ("sent on", OWNER), got
                assert not got["path"].startswith("/user/"), got
                assert (people(), links()) == ([OWNER], f"{OWNER} kanidm"), (people(), links())
                administrator = sql("SELECT is_admin FROM \"user\" WHERE name = '" + OWNER + "'")
                assert administrator == "t", administrator

            with subtest("a stranger without the group sees no card and is refused by Kanidm"):
                assert browse("stranger", "cards") == {}
                got = browse("stranger", "button")
                assert (got["kanidm"], got["account"]) == ("refused", None), got

            with subtest("a member of the group without a Gitea account gets none"):
                got = browse("guest", "card")
                assert (got["path"], got["account"]) == ("/user/link_account", None), got
                got = browse("guest", "register", "guest")
                assert (got["path"], got["status"], got["account"]) == ("/user/link_account", 403, None), got
                assert (people(), links()) == ([OWNER], f"{OWNER} kanidm"), (people(), links())

            with subtest("the page of applications holds one card for each service, and none for a stranger"):
                for group in ("matrix_users", "omnigent_users", "perses_users"):
                    server.succeed(f"kanidm group add-members {group} reader")
                got = browse("reader", "cards")
                assert {name: card["goes to"] for name, card in got.items()} == CARDS, got
                assert all(card["drawn"] for card in got.values()), got
                general = [name for name, card in got.items() if not card["picture"].startswith("/ui/images/")]
                assert general == ["Merge queue"], got
                # Of the three groups, Gitea and the link cards need the one alone.
                server.succeed("kanidm group remove-members perses_users reader", "rm /root/reader.json")
                hidden = CARDS.keys() - browse("reader", "cards").keys()
                assert hidden == {"All sites", "Gitea", "Merge queue", "nixbot", "ntfy", "Observability"}, hidden
                server.succeed("kanidm group add-members perses_users reader", "rm /root/reader.json")
                assert browse("stranger", "cards") == {}

            with subtest("the Matrix logo is black on Kanidm's light page and white on its dark one"):
                server.succeed("mkdir /root/pages")
                got = browse("reader", "shades", "/root/pages")
                light, dark = got["light"], got["dark"]
                assert light["page"] > 250 and light["logo"][0] < 10, got
                assert dark["page"] < 50 and dark["logo"][1] > 250 and dark["logo"][0] >= dark["page"] - 5, got
                for setting in ("light", "dark"):
                    server.copy_from_machine(f"/root/pages/{setting}.png")

            with subtest("a link card's client gives no more than a code for its own address, and asks first"):
                changes: list[tuple[dict[str, str | None], str]] = [
                    ({}, "asks"),
                    ({"scope": "openid"}, "refused"),
                    ({"scope": "link email"}, "refused"),
                    ({"redirect_uri": f"{GITEA}/"}, "error"),
                    ({"redirect_uri": "http://localhost/"}, "error"),
                    ({"code_challenge": None, "code_challenge_method": None}, "error"),
                ]
                for client, name in {
                    "portal-card": "All sites",
                    "nixbot-card": "nixbot",
                    "merge-queue-card": "Merge queue",
                    "ntfy-card": "ntfy",
                }.items():
                    asked = {
                        "client_id": client,
                        "response_type": "code",
                        "scope": "link",
                        "state": "x",
                        "redirect_uri": CARDS[name],
                        "code_challenge": "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM",
                        "code_challenge_method": "S256",
                    }
                    queries = [
                        urllib.parse.urlencode({key: value for key, value in (asked | change).items() if value})
                        for change, _ in changes
                    ]
                    got = browse("reader", "authorize", *queries)
                    assert got == [answer for _, answer in changes], (client, got)

            with subtest("Kanidm sends a sign-in to Gitea's callback and to the card's landing, and nowhere else"):
                for address, taken in {
                    CALLBACK: True,
                    f"{GITEA}/user/oauth2/kanidm": True,
                    f"{GITEA}/user/oauth2/kanidm/": False,
                    CALLBACK + "/": False,
                    f"{GITEA}/user/oauth2/github/callback": False,
                    f"{GITEA}/": False,
                }.items():
                    query = urllib.parse.urlencode(
                        {
                            "client_id": "gitea",
                            "response_type": "code",
                            "scope": "openid",
                            "state": "x",
                            "redirect_uri": address,
                        }
                    )
                    page = server.succeed(f"curl -sS '{KANIDM}/ui/oauth2?{query}'")
                    assert ("/ui/login/begin" in page) == taken, (address, page[:1500])

            with subtest("Gitea starts while Kanidm is down, and signs in again once it is back"):
                server.succeed("systemctl stop kanidm.service")
                restart_gitea()
                access_goes_on()
                server.succeed("systemctl start kanidm.service")
                server.succeed("rm /root/ada.json")
                got = browse("ada", "card")
                assert got["account"] == OWNER, got

            with subtest("a new client secret takes effect with the restarts its generator names"):
                server.succeed(
                    f"printf %s $(od -An -N32 -tx1 /dev/urandom | tr -d ' \\n') > {SECRET}",
                    "systemctl restart kanidm.service gitea.service",
                )
                server.wait_until_succeeds(f"curl -sS --fail -o /dev/null {GITEA}/user/login")
                server.succeed("rm /root/ada.json")
                got = browse("ada", "card")
                assert got["account"] == OWNER, got

            with subtest("the GitHub source can go once no account is linked to it"):
                github = sources()["github"]
                sql(
                    "INSERT INTO external_login_user (external_id, user_id, login_source_id, provider) "
                    f"SELECT '1', id, {github}, 'github' FROM \"user\" WHERE name = '{OWNER}'"
                )
                delete = "cd /var/lib/gitea && runuser -u gitea -- env GITEA_WORK_DIR=/var/lib/gitea "
                delete += f"GITEA_CUSTOM=/var/lib/gitea/custom HOME=/var/lib/gitea gitea admin auth delete --id {github}"
                server.fail(delete)
                assert browse("ada", "unlink", "github") == ["kanidm"], links()
                server.succeed(delete)
                assert list(sources()) == ["kanidm"], sources()
                server.succeed("rm /root/ada.json")
                assert browse("ada", "card")["account"] == OWNER

            with subtest("access without a browser goes on, and no journal holds the secret"):
                access_goes_on()
                assert people() == [OWNER], people()
                lines = server.succeed(f"journalctl -o cat | {{ grep -c -F -f {SECRET} || true; }}").strip()
                assert lines == "0", f"{lines} lines"
          '';
        };
      };
    };
}
