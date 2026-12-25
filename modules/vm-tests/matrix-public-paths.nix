# vmTests.x86_64-linux.matrix-public-paths: what of Synapse
# flake.modules.nixos.matrix answers at the public name, and what only on
# loopback. One container runs the module with a stub identity provider in
# Kanidm's place, at Kanidm's name, so a sign-in through nginx is part of it.
#
# It does not establish: Kanidm's own part of a sign-in, Element Call with
# LiveKit and coturn, which are off here, ACME's certificate, or cinnabar's
# homeserver.
{ self, lib, ... }:
let
  domain = "matrix.scientistexperience.net";
  accounts = "accounts.scientistexperience.net";
  issuer = "https://${accounts}/oauth2/openid/synapse";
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
      material = pkgs.runCommand "matrix-test-material" { nativeBuildInputs = [ pkgs.openssl ]; } ''
        mkdir $out && cd $out
        openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj "/CN=matrix test authority" \
          -addext keyUsage=critical,keyCertSign,cRLSign -keyout $TMPDIR/ca.key -out ca.crt
        openssl req -newkey rsa:2048 -nodes -subj /CN=${domain} -keyout tls.key -out $TMPDIR/tls.csr
        cat > $TMPDIR/extensions <<END
        subjectAltName=DNS:${domain},DNS:${accounts}
        extendedKeyUsage=serverAuth
        keyUsage=digitalSignature
        subjectKeyIdentifier=hash
        authorityKeyIdentifier=keyid
        END
        openssl x509 -req -in $TMPDIR/tls.csr -CA ca.crt -CAkey $TMPDIR/ca.key -CAcreateserial \
          -days 3650 -extfile $TMPDIR/extensions -out tls.crt
        openssl rand -hex 32 > client-secret
      '';
      certificate = {
        enableACME = lib.mkForce false;
        forceSSL = true;
        sslCertificate = "${material}/tls.crt";
        sslCertificateKey = "${material}/tls.key";
      };
      python = pkgs.python3.withPackages (packages: [
        packages.cryptography
        packages.pyjwt
      ]);
      discovery = builtins.toJSON {
        inherit issuer;
        authorization_endpoint = "https://${accounts}/authorize";
        token_endpoint = "https://${accounts}/token";
        jwks_uri = "https://${accounts}/jwks";
        response_types_supported = [ "code" ];
        id_token_signing_alg_values_supported = [ "RS256" ];
      };
    in
    {
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        matrix-public-paths = {
          class = "medium";
          measured = false;
          reason = "one container starts PostgreSQL and starts Synapse twice";
        };
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        matrix-public-paths = pkgs.testers.runNixOSTest {
          name = "matrix-public-paths";
          requiredFeatures = {
            nixos-test = true;
            uid-range = true;
          };
          node.pkgs = lib.mkForce fleetPkgs;

          containers.server = {
            imports = [
              self.modules.nixos.secrets
              self.modules.nixos.matrix
            ];
            system.stateVersion = lib.trivial.release;
            networking.hosts."127.0.0.1" = [
              domain
              accounts
            ];
            security.pki.certificateFiles = [ "${material}/ca.crt" ];
            environment.systemPackages = [ pkgs.curl ];

            services = {
              postgresql.enable = true;
              # They need the fleet's secrets and are no part of these paths.
              livekit.enable = lib.mkForce false;
              lk-jwt-service.enable = lib.mkForce false;
              coturn.enable = lib.mkForce false;
              nginx = {
                enable = true;
                recommendedProxySettings = true;
                virtualHosts = {
                  ${domain} = certificate;
                  ${accounts} = certificate // {
                    locations = {
                      "/".proxyPass = "http://127.0.0.1:8002";
                      "= /".return = "200";
                      "= /oauth2/openid/synapse/.well-known/openid-configuration".extraConfig = ''
                        default_type application/json;
                        return 200 '${discovery}';
                      '';
                    };
                  };
                };
              };
            };
            security.acme.certs = lib.mkForce { };
            systemd.services = {
              lk-jwt-service.enable = false;
              matrix-synapse.serviceConfig.LoadCredential = lib.mkForce [
                "oidc-secret:${material}/client-secret"
              ];
              provider = {
                wantedBy = [ "multi-user.target" ];
                script = "exec ${lib.getExe python} ${./rauthy/web.py} provider 8002 ${issuer}";
              };
            };
          };

          testScript = ''
            import json
            import re
            import shlex

            PUBLIC = "https://${domain}"
            LOOPBACK = "http://127.0.0.1:8008"
            ADA = "@ada:${domain}"


            def ask(url: str, token: str = "", body: object = None) -> tuple[int, str]:
                """The status and body of one request, its path sent as spelled."""
                command = ["curl", "-s", "--path-as-is", "--max-time", "20", "-w", "\n%{http_code}"]
                if token:
                    command += ["-H", f"Authorization: Bearer {token}"]
                if body is not None:
                    command += ["-H", "Content-Type: application/json", "-d", json.dumps(body)]
                text, _, status = server.succeed(shlex.join([*command, url])).rpartition("\n")
                return int(status), text


            def answered(url: str, token: str = "", body: object = None) -> dict:
                status, text = ask(url, token, body)
                assert status == 200, (url, status, text)
                return json.loads(text)


            def start_synapse(verb: str) -> None:
                server.succeed(f"systemctl {verb} matrix-synapse.service", timeout=120)
                server.wait_until_succeeds(f"curl -sf {LOOPBACK}/health", timeout=60)


            server.wait_for_unit("nginx.service", timeout=60)
            server.wait_for_unit("provider.service", timeout=60)
            server.wait_until_succeeds("curl -sf 'http://127.0.0.1:8002/person?email=ada@example.org&preferred_username=ada'", timeout=30)
            start_synapse("start")

            with subtest("a person signs in through the identity provider"):
                page = server.succeed(
                    "curl -sSf -L -c /tmp/cookies -b /tmp/cookies "
                    f"'{PUBLIC}/_matrix/client/v3/login/sso/redirect/oidc-kanidm?redirectUrl=https://client.example.org/'"
                )
                found = re.search(r"loginToken=([\w.~-]+)", page)
                assert found, page
                login = {"type": "m.login.token", "token": found[1]}
                token = answered(f"{PUBLIC}/_matrix/client/v3/login", body=login)["access_token"]
                assert answered(f"{PUBLIC}/_matrix/client/v3/account/whoami", token)["user_id"] == ADA

            with subtest("what clients use answers at the public name"):
                assert answered(f"{PUBLIC}/_matrix/client/versions")["versions"]
                assert "m.upload.size" in answered(f"{PUBLIC}/_matrix/media/v3/config", token)
                status, _ = ask(f"{PUBLIC}/_matrix/static/client/login/")
                assert status == 200, status

            with subtest("an encoded slash in an identifier reaches Synapse as sent"):
                status, text = ask(f"{PUBLIC}/_matrix/client/v3/directory/room/%23a%2Fb%3A${domain}")
                assert (status, json.loads(text)["errcode"]) == (404, "M_NOT_FOUND"), text

            with subtest("the token lk-jwt-service validates is validated"):
                openid = answered(f"{PUBLIC}/_matrix/client/v3/user/{ADA}/openid/request_token", token, {})
                userinfo = f"{PUBLIC}/_matrix/federation/v1/openid/userinfo?access_token={openid['access_token']}"
                assert answered(userinfo)["sub"] == ADA

            # Synapse remembers who is an administrator while it runs.
            server.succeed(
                "runuser -u postgres -- psql -v ON_ERROR_STOP=1 -d matrix-synapse "
                f"-c \"UPDATE users SET admin = 1 WHERE name = '{ADA}'\""
            )
            start_synapse("restart")

            # nginx resolves these to a path it serves; as sent, they name the
            # administrator interface.
            to_client = "/_synapse/admin/v2/users/x%2F..%2F..%2F..%2F..%2F..%2F_matrix%2Fclient%2Fversions"
            to_callback = "/_synapse/admin/v2/users/x%2F..%2F..%2F..%2F..%2Fclient%2Foidc%2Fcallback"
            # These begin under a prefix nginx serves and resolve to the
            # administrator interface.
            escaping = [
                f"/_matrix/{prefix}/{spelling}/admin/v2/users"
                for prefix in ("client", "media", "static")
                for spelling in (
                    "../../_synapse",
                    "%2E%2E/%2E%2E/_synapse",
                    "..%2F..%2F_synapse",
                    "/..//..//_synapse/",
                )
            ]

            with subtest("the administrator interface answers on loopback"):
                assert answered(f"{LOOPBACK}/_synapse/admin/v2/users", token)["total"] == 1
                for path in (to_client, to_callback):
                    status, text = ask(LOOPBACK + path, token)
                    assert (status, json.loads(text)["errcode"]) == (400, "M_INVALID_PARAM"), (path, status, text)

            with subtest("Synapse resolves no path out of the prefix it begins with"):
                for path in escaping:
                    status, text = ask(LOOPBACK + path, token)
                    assert status == 404, (path, status, text)

            with subtest("nginx refuses everything else of Synapse's"):
                for path in (
                    "/_synapse/admin/v2/users",
                    "/_synapse/admin/v1/register",
                    "//_synapse//admin/v2/users",
                    "/_synapse/./admin/v2/users",
                    "/_synapse%2Fadmin/v2/users",
                    "/%5Fsynapse/%61dmin/v2/users",
                    "/_synapse/client/../admin/v2/users",
                    "/_synapse/client/oidc/callback/../../../admin/v2/users",
                    *escaping,
                    to_client,
                    "/_synapse",
                    "/_synapse/client/pick_idp",
                    "/_synapse/mas/query_user",
                    "/_matrix/key/v2/server",
                    "/_matrix/federation/v1/version",
                ):
                    status, text = ask(PUBLIC + path, token)
                    assert status == 404 and "<center>nginx" in text, (path, status, text)

            with subtest("a path resolving to the callback reaches Synapse as the callback"):
                status, text = ask(PUBLIC + to_callback, token)
                assert status == 400 and "No session cookie found" in text, (status, text)
          '';
        };
      };
    };
}
