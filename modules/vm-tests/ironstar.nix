# On-demand test of flake.modules.nixos.ironstar with a real Rauthy on the same
# host and people who use a browser; each case in ./ironstar/cases.py and below
# says what it establishes. One ironstar is behind the module's own nginx, and a
# trial copy behind caddy on another host. The trial copy follows a link, sends
# its telemetry to the fleet's collector on the same host, and may reach only
# that and Rauthy. Run it on every change to the module and, before the deploy,
# on every new version of ironstar or Rauthy.
#
# It does not establish: a real certificate or passkey; another browser; the
# server on another host than ironstar; the real proxy in front of a trial copy;
# the copy's timer and its way off the host; load; the timer that looks at the
# link, whose unit is started by hand; a switch of the system; the telemetry
# store itself, for which a program stands in that writes down what it gets.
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
      # The program is in the repository that this directory is a part of, and the
      # public copy of this directory lacks it. The test has to be declared there
      # all the same: magnetite's alerts list every check, and a server takes only
      # the system that the build server made from the other repository.
      isThere = builtins.pathExists ../../../../apps/ironstar/flake.nix;
      lock = builtins.readFile ../../../../apps/ironstar/flake.lock;
      # The evaluator that nixbot uses has no getFlake for a directory in a tree. So
      # this is Nix's own program for it, from the source that the repository around
      # this directory pins in its lock.
      callFlake =
        let
          inherit (lib.importJSON ../../../../flake.lock) nodes root;
          source = builtins.fetchTree nodes.${nodes.${root}.inputs.nix-source}.locked;
        in
        import "${source}/src/libflake/call-flake.nix";
      ironstar = callFlake lock {
        ${(builtins.fromJSON lock).root} = {
          inherit (self) sourceInfo;
          dir = "apps/ironstar";
        };
      } builtins.fetchTree;
      package =
        if isThere then
          ironstar.packages.${system}.ironstar-release
        else
          pkgs.runCommand "ironstar-is-not-here" {
            meta.mainProgram = "ironstar";
          } "echo 'ironstar is not beside this repository' >&2; exit 1";
      # A second build, as a build server makes it of a new version.
      newBuild = pkgs.runCommand "ironstar-new" { } "cp -r --no-preserve=ownership ${package} $out";
      unit = "ironstar-example";
      trialPort = 8093;
      names = {
        server = [
          "auth.example.org"
          "ironstar.example.org"
        ];
        front = [ "ironstar.example.internal" ];
        people = [ "people.example.org" ];
      };
      material = pkgs.runCommand "ironstar-test-material" { nativeBuildInputs = [ pkgs.openssl ]; } ''
        mkdir $out && cd $out
        openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj "/CN=ironstar test authority" \
          -addext keyUsage=critical,keyCertSign,cRLSign -keyout $TMPDIR/ca.key -out ca.crt
        openssl req -newkey rsa:2048 -nodes -subj /CN=example -keyout tls.key -out $TMPDIR/tls.csr
        cat > $TMPDIR/extensions <<END
        subjectAltName=${lib.concatMapStringsSep "," (name: "DNS:${name}") (names.server ++ names.front)}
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
        printf 'HTTP_CUST_ROOT_CA_BUNDLE="%s"\n' "$(cat ca.crt)" > environment

        mkdir secrets
        openssl rand -base64 32 | tr -d '\n' > secrets/encryption-1
        for secret in cluster client trial; do openssl rand -hex 32 | tr -d '\n' > secrets/$secret; done
      '';
      certificate = {
        enableACME = false;
        sslCertificate = "${material}/tls.crt";
        sslCertificateKey = "${material}/tls.key";
      };
      row-counter = pkgs.writers.writePython3Bin "row-counter" {
        libraries = [ pkgs.python3Packages.pyarrow ];
        flakeIgnore = [ "E501" ];
      } (builtins.readFile ./ironstar/row_counter.py);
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
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        vm-test-evaluates-ironstar = {
          class = "medium";
          measured = false;
        };
      };
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        ironstar = {
          class = "large";
          measured = false;
          reason = "three containers; a browser signs in several times and the server starts more than a dozen times";
        };
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        ironstar = pkgs.testers.runNixOSTest {
          name = "ironstar";
          requiredFeatures = {
            nixos-test = true;
            uid-range = true;
          };
          node.pkgs = lib.mkForce fleetPkgs;

          containers.server =
            { config, containers, ... }:
            {
              imports = [
                common
                self.modules.nixos.ironstar
                self.modules.nixos.rauthy
                self.modules.nixos.otel-collector-ingress
              ];
              vanixiets.otelCollector = {
                caFile = "${material}/ca.crt";
                apps.ironstar-trial = {
                  port = 4322;
                  environment = "staging";
                };
              };
              services.opentelemetry-collector.settings = {
                receivers."otlp/mesh".protocols.http.endpoint = lib.mkForce "127.0.0.1:4319";
                # Without `forward`, which the collector's half for the host itself feeds.
                service.pipelines."metrics/ingress".receivers = lib.mkForce [ "otlp/mesh" ];
              };
              # A container has no boot loader. No build here changes the form of the
              # data, so none waits for the system that the host starts from.
              vanixiets.startUpSystem.enable = lib.mkForce false;
              vanixiets.ironstar = {
                example = {
                  inherit package;
                  programs = { inherit row-counter; };
                  signIn = {
                    domain = "ironstar.example.org";
                    issuer = "https://auth.example.org/auth/v1/";
                    clientSecret = "rauthy-example-client-ironstar";
                  };
                };
                trial = {
                  followsLink = "/var/lib/builds/ironstar";
                  port = 8172;
                  collector = "http://127.0.0.1:4322";
                  madeUpData = true;
                  reachesOnly = containers.server.networking.primaryIPAddress;
                  signIn = {
                    domain = "ironstar.example.internal";
                    issuer = "https://auth.example.org/auth/v1/";
                    client = "ironstar-trial";
                    clientSecret = "rauthy-example-client-ironstar-trial";
                    nginx = false;
                  };
                };
              };
              vanixiets.rauthy.example = {
                domain = "auth.example.org";
                administrator = "root@example.org";
                clients = {
                  ironstar = config.vanixiets.ironstar.example.registration;
                  # ironstar asks for two scopes more than this client may have.
                  ironstar-trial = config.vanixiets.ironstar.trial.registration // {
                    scopes = [ "openid" ];
                  };
                };
              };
              services.nginx.virtualHosts = {
                "auth.example.org" = certificate;
                # nginx's first host, which gets every name that no host has.
                "ironstar.example.org" = certificate // {
                  default = true;
                };
                # Stands in for what the host has for the proxy in front of the trial copy.
                "ironstar.example.internal" = {
                  listen = [
                    {
                      addr = "0.0.0.0";
                      port = trialPort;
                    }
                  ];
                  locations."/" = {
                    proxyPass = "http://127.0.0.1:8172";
                    recommendedProxySettings = false;
                    extraConfig = ''
                      proxy_set_header Host $host;
                      proxy_buffering off;
                    '';
                  };
                };
              };
              systemd.services = {
                opentelemetry-collector.serviceConfig.LoadCredential = [
                  "otel-cert:${material}/tls.crt"
                  "otel-key:${material}/tls.key"
                  "collector-password:${material}/secrets/client"
                ];
                ironstar-trial.environment.OTEL_METRIC_EXPORT_INTERVAL = "1000";
                planted = {
                  wantedBy = [ "multi-user.target" ];
                  script = "exec ${lib.getExe pkgs.python3} ${./ironstar/store.py} /var/lib/stored";
                };
                # Stands in for whatever else listens on the host.
                planted-6 = {
                  wantedBy = [ "multi-user.target" ];
                  script = "exec ${lib.getExe pkgs.python3} -m http.server --bind ::1 --directory /var/empty 4001";
                };
                rauthy-example.serviceConfig = {
                  EnvironmentFile = [ "${material}/environment" ];
                  LoadCredential = lib.mkOverride 90 [
                    "encryption-1:${material}/secrets/encryption-1"
                    "cluster:${material}/secrets/cluster"
                    "client-ironstar:${material}/secrets/client"
                    "client-ironstar-trial:${material}/secrets/trial"
                  ];
                };
                ${unit}.serviceConfig.LoadCredential = lib.mkOverride 90 [
                  "client:${material}/secrets/client"
                ];
                ironstar-trial.serviceConfig.LoadCredential = lib.mkOverride 90 [
                  "client:${material}/secrets/trial"
                ];
              };
            };

          containers.front =
            { containers, ... }:
            {
              imports = [ common ];
              services.caddy = {
                enable = true;
                virtualHosts."ironstar.example.internal" = {
                  logFormat = null;
                  extraConfig = ''
                    tls ${material}/tls.crt ${material}/tls.key
                    reverse_proxy ${containers.server.networking.primaryIPAddress}:${toString trialPort}
                  '';
                };
              };
            };

          containers.people = {
            imports = [ common ];
            systemd.services.browser = {
              wantedBy = [ "multi-user.target" ];
              environment = {
                HOME = "/root";
                PYTHONPATH = "${./rauthy}";
              };
              script = ''
                exec ${lib.getExe browserPython} ${./ironstar/people.py} \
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
            import base64
            import json
            import re
            import shlex
            import time
            from typing import Any

            STATE = "/var/lib/${unit}"


            def browse(expression: str) -> Any:
                return json.loads(people.succeed(f"browse {shlex.quote(expression)}"))


            def link(email: str) -> str:
                """The one-time link that the command shows a person at a terminal."""
                run = "script -qec 'rauthy-example link' /dev/null"
                shown = server.succeed(f"(sleep 1; echo {email}; sleep 1) | {run}").replace("\r", "")
                found = re.search(r"https://\S+/reset/\S+", shown)
                assert found, shown
                return found.group(0)


            def new_account(email: str) -> None:
                """While root is on a page of Rauthy's."""
                account = {"email": email, "given_name": "Ben", "language": "en", "roles": [], "groups": []}
                browse(f"root.do('POST', '/users', {account!r})['id']")


            def ask(url: str, arguments: str = "") -> tuple[int, str]:
                """What a program on another machine is answered."""
                said = people.succeed(f"curl -s -w '\\n%{{http_code}}' {arguments} {url}")
                page, status = said.rsplit("\n", 1)
                return int(status), page


            def token_for(answer: dict[str, str]) -> dict[str, Any]:
                """What Rauthy's token says that ironstar gets for this answer."""
                said = server.succeed(
                    "curl -sf https://auth.example.org/auth/v1/oidc/token"
                    " -d grant_type=authorization_code -d client_id=ironstar"
                    " --data-urlencode redirect_uri=https://ironstar.example.org/callback"
                    " --data-urlencode client_secret@${material}/secrets/client"
                    f" --data-urlencode code={shlex.quote(answer['code'])}"
                    f" --data-urlencode code_verifier={shlex.quote(answer['verifier'])}"
                )
                claims = json.loads(said)["id_token"].split(".")[1]
                return json.loads(base64.urlsafe_b64decode(claims + "=="))


            def signed_out(person: str, address: str) -> None:
                for _attempt in range(20):
                    if browse(f"{person}.status(at={address!r})") == 401:
                        return
                    time.sleep(0.5)
                raise Exception(f"{person} is still signed in at {address}")


            def direct_connection_is_refused(port: int) -> None:
                people.fail(f"curl -s --connect-timeout 5 http://ironstar.example.org:{port}/health")
                server.succeed(f"curl -sf http://127.0.0.1:{port}/health")


            def listens_only_on_its_port(unit: str, port: int) -> None:
                pid = server.succeed(f"systemctl show -P MainPID {unit}").strip()
                sockets = server.succeed(f"ss -Hlntup | grep pid={pid},").splitlines()
                assert len(sockets) == 1 and f"127.0.0.1:{port}" in sockets[0], sockets


            def drop_in(unit: str, name: str, lines: str) -> None:
                server.succeed(
                    f"mkdir -p /run/systemd/system/{unit}.service.d",
                    f"printf '[Service]\n%s\n' {shlex.quote(lines)} > /run/systemd/system/{unit}.service.d/{name}.conf",
                    "systemctl daemon-reload",
                )


            def name_admin(unit: str, account: str) -> None:
                """What a deploy with `signIn.admin` does."""
                drop_in(unit, "admin", f"Environment=IRONSTAR_SIGN_IN_ADMIN={account}")
                server.succeed(f"systemctl restart {unit}")


            BUILD, NEW_BUILD = "${package}", "${newBuild}"


            def follow(build: str) -> None:
                """Let the link lead to this build, and look at once in place of the timer."""
                server.succeed(
                    f"mkdir -p /var/lib/builds && ln -sfn {build} /var/lib/builds/ironstar",
                    # The subtests exceed the default start rate limit of the unit.
                    "systemctl reset-failed ironstar-trial-follow",
                    "systemctl start ironstar-trial-follow",
                )
                server.wait_until_succeeds(
                    f"readlink /proc/$(systemctl show -P MainPID ironstar-trial)/exe | grep -F {build}/"
                    " && curl -sf http://127.0.0.1:8172/health/ready",
                    timeout=60,
                )


            def trial_pid() -> str:
                return server.succeed("systemctl show -P MainPID ironstar-trial").strip()


            def in_trial(command: str) -> str:
                """The command as the program could give it: with its view of the files and its user."""
                pid = server.succeed("systemctl show -P MainPID ironstar-trial").strip()
                user = "--reuid=ironstar-trial --regid=ironstar-trial --clear-groups"
                return f"nsenter -t {pid} -m -- ${pkgs.util-linux}/bin/setpriv {user} ${pkgs.runtimeShell} -c {shlex.quote(command)}"


            def telemetry_arrives(build: str) -> None:
                """In the store's database for apps, each with app, environment, build and start."""
                version = build.removeprefix("/nix/store/").split("-")[0]
                start = server.succeed("systemctl show -P InvocationID ironstar-trial").strip()
                for signal in ("traces", "metrics"):
                    server.wait_until_succeeds(
                        f"grep '^/v1/otlp/v1/{signal} app ' /var/lib/stored | grep -F 'service.name'"
                        f" | grep -F 'deployment.environment.name' | grep -wF staging | grep -F {version} | grep -F {start}",
                        timeout=60,
                    )


            def trial_is_shut_in() -> None:
                curl = "${lib.getExe pkgs.curl} -sk -o /dev/null --max-time 5"
                own = server.succeed("getent ahostsv4 auth.example.org").split()[0]
                server.succeed(
                    in_trial(f"{curl} -f https://auth.example.org/auth/v1/health"),
                    in_trial(f"{curl} -f -H 'Content-Type: application/json' -d '{{}}' http://127.0.0.1:4322/v1/traces"),
                )
                closed = (
                    "http://127.0.0.1:4000",
                    "http://[::1]:4001",
                    f"http://{own}:4000",
                    "http://127.0.0.1:8170/health",
                    "http://127.0.0.1:80",
                    "https://ironstar.example.internal",  # on another host
                )
                for url in closed:
                    # The same request by root shows that somebody listens there.
                    server.succeed(f"{curl} {url}")
                    status, _ = server.execute(in_trial(f"{curl} {url}"))
                    assert status == 7, f"the trial copy asks {url}, and curl ends with {status}"


            def restart() -> None:
                server.succeed("systemctl restart ${unit}")


            def nightly_copy() -> str:
                """The timer's unit, and the host's backup taking its directory along."""
                server.succeed("systemctl start ${unit}-copy")
                [name] = server.succeed(f"cd {STATE}/backups && ls -d *.db").split()
                assert re.fullmatch(r"ironstar_[0-9]+\.db", name), name
                server.succeed(f"cp -a {STATE}/backups /root/copies")
                return f"/root/copies/{name}"


            def copy_leaves_nothing_old() -> None:
                server.succeed(
                    f"touch {STATE}/backups/ironstar_1.db {STATE}/backups/ironstar_2.db.unfinished {STATE}/backups/other"
                )
                server.succeed("systemctl start ${unit}-copy")
                left = server.succeed(f"ls {STATE}/backups").split()
                assert {"other", "tables"} <= set(left) and len(left) == 3, left


            def lose_state() -> None:
                server.succeed(f"systemctl stop ${unit} && rm -rf {STATE}")


            def restore(file: str) -> tuple[int, str]:
                return server.execute(f"${unit} restore {file} 2>&1")


            def of_a_newer_version(copy: str) -> str:
                """A whole copy with a change to its tables that this version does not know."""
                server.succeed(
                    f"cp {copy} /root/copies/newer.db",
                    "${lib.getExe pkgs.sqlite} /root/copies/newer.db 'PRAGMA user_version = 99'",
                )
                return "/root/copies/newer.db"


            def with_a_link_of_its_own(copy: str) -> str:
                """A copy in the server's own directory, where the server has put a link to a file of root's."""
                server.succeed(
                    f"install -d -o ${unit} -g ${unit} {STATE}/planted",
                    f"install -o ${unit} -g ${unit} {copy} {STATE}/planted/ironstar.db",
                    "install -m 600 /dev/null /root/of-root",
                    f"ln -s /root/of-root {STATE}/planted/ironstar.db-wal",
                )
                return f"{STATE}/planted/ironstar.db"


            def database() -> str:
                return f"{STATE}/ironstar.db"


            def replaced() -> str:
                return f"{STATE}/replaced/ironstar.db"


            def only_its_user_asks_it() -> None:
                about = server.succeed(f"stat -c '%F %a %U' {database()}.socket").strip()
                assert about == "socket 600 ${unit}", about


            def no_copy_without_the_server() -> None:
                before = server.succeed(f"ls {STATE} {STATE}/backups")
                server.succeed("systemctl stop ${unit}")
                server.fail("systemctl start ${unit}-copy")
                server.succeed("systemctl start ${unit}")
                after = server.succeed(f"ls {STATE} {STATE}/backups")
                assert before == after, f"{before} became {after}"


            def leaves_nothing_behind() -> None:
                files = server.succeed(f"ls {STATE}").split()
                assert not {"restoring", "before-restore"} & set(files), files


            def end_next_start() -> None:
                """The program ends right after its next start, and runs again after that."""
                program = server.succeed("sed -n 's/^ExecStart=//p' /etc/systemd/system/${unit}.service").strip()
                once = f"rm {STATE}/end-once 2>/dev/null && exit 1; exec {program}"
                server.succeed(f"touch {STATE}/end-once")
                drop_in("${unit}", "end-once", f'ExecStart=\nExecStart=${pkgs.runtimeShell} -c "{once}"')


            def kill_while_it_works() -> None:
                server.wait_until_succeeds("pgrep -u ${unit} -f row-counter", timeout=30)
                before = server.succeed("systemctl show -P MainPID ${unit}").strip()
                server.succeed("systemctl kill --signal=KILL --kill-whom=main ${unit}")
                # systemd starts it again by itself.
                server.wait_until_succeeds("curl -sf http://127.0.0.1:8170/health/ready", timeout=30)
                assert before != server.succeed("systemctl show -P MainPID ${unit}").strip()


            def wait_for_runs() -> str:
                began = time.monotonic()
                while re.search(r"waits for|\bruns\b", shown := browse("root.runs()")):
                    assert time.monotonic() - began < 90, shown
                    time.sleep(1)
                return shown


            def stops_within(seconds: int) -> None:
                began = time.monotonic()
                server.succeed("systemctl stop ${unit}")
                took = time.monotonic() - began
                result = server.succeed("systemctl show -P Result ${unit}").strip()
                assert result == "success" and took < seconds, f"{result} after {took:.1f} s"
                server.succeed("systemctl start ${unit}")
                print(server.succeed("systemctl show -p MemoryPeak -p MemoryMax ${unit}"))


            start_all()
            people.wait_for_open_port(7000)
            front.wait_for_open_port(443)
            server.wait_for_unit("nginx.service")
            for name in ("rauthy-example", "${unit}", "planted", "planted-6", "opentelemetry-collector"):
                server.wait_for_unit(f"{name}.service")

            ${builtins.readFile ./ironstar/cases.py}

            with subtest("15. no client's secret is in the journal or in a unit"):
                for name in ("client", "trial"):
                    secret = shlex.quote(server.succeed(f"cat ${material}/secrets/{name}"))
                    server.fail(f"journalctl -o cat | grep -F -- {secret}")
                    server.fail(f"grep -rF -- {secret} /etc/systemd/system/")
                print(server.succeed("systemd-analyze security --no-pager ${unit} | tail -n 1"))
          '';
        };
      };
    };
}
