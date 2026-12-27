# vmTests.x86_64-linux.gitea-mq-reach: who gets an answer from the merge
# queue's name on magnetite, with the publicRequests that the name's
# flake.fleet.webServices entry holds. VLAN 1 is the public network; VLAN 2
# stands in for the tincr mesh with addresses from its real prefix.
#
# It does not establish: tincr itself, a public certificate, how a Mac or a
# phone resolves the name, or anything the queue does with GitHub, which it
# cannot reach here, so its page lists no pull request.
{
  config,
  inputs,
  self,
  ...
}:
let
  inherit (config.flake.lib) mesh webReach webServices;
  name = "mq.scientistexperience.net";
  inherit (webServices.${name}) publicRequests;
  guard = webReach.guardFor publicRequests;
  meshAddressOf = mesh.addressOf mesh.instance;
  meshInterface = host: {
    virtualisation.vlans = [
      1
      2
    ];
    networking.interfaces.eth2.ipv6.addresses = [
      {
        address = meshAddressOf host;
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
      secrets = pkgs.runCommand "gitea-mq-reach-secrets" { nativeBuildInputs = [ pkgs.openssl ]; } ''
        mkdir $out
        openssl genrsa -traditional -out $out/key.pem 2048
        openssl rand -hex 32 > $out/webhook
      '';
      # The refusal with one of its conditions weakened, each at a name of its
      # own in front of the same queue.
      mutants =
        lib.mapAttrs
          (
            mutant:
            { from, to }:
            let
              weakened = lib.replaceStrings [ from ] [ to ] guard;
            in
            assert lib.assertMsg (weakened != guard) "gitea-mq-reach: the mutant ${mutant} changes nothing";
            weakened
          )
          {
            "resolved-path.test" = {
              from = "$request_method $request_uri";
              to = "$request_method $uri";
            };
            "any-method.test" = {
              from = "$request_method $request_uri";
              to = "POST $request_uri";
            };
            "no-refusal.test" = {
              from = "return 418;";
              to = "";
            };
          };
    in
    {
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        gitea-mq-reach = {
          class = "medium";
          measured = false;
          reason = "three containers; one starts PostgreSQL and gitea-mq";
        };
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        gitea-mq-reach = pkgs.testers.runNixOSTest {
          name = "gitea-mq-reach";
          requiredFeatures = {
            nixos-test = true;
            uid-range = true;
          };
          node.pkgs = lib.mkForce fleetPkgs;

          containers.server = {
            imports = [
              self.modules.nixos.secrets
              self.modules.nixos.base-web-reach
              inputs.gitea-mq.nixosModules.default
              self.modules.nixos.gitea-mq
              (meshInterface "server")
            ];
            system.stateVersion = lib.trivial.release;
            vanixiets.webReach.meshOnly.${name} = publicRequests;
            services.postgresql.enable = true;
            services.gitea-mq.github = {
              privateKeyFile = lib.mkForce "${secrets}/key.pem";
              webhookSecretFile = lib.mkForce "${secrets}/webhook";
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
              enable = true;
              recommendedProxySettings = true;
              virtualHosts = lib.mapAttrs (_: weakened: {
                useACMEHost = name;
                forceSSL = true;
                locations."/".proxyPass = "http://127.0.0.1:8092";
                extraConfig = weakened;
              }) mutants;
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
            environment.systemPackages = [ pkgs.curl ];
          };

          containers.outsider = {
            virtualisation.vlans = [ 1 ];
            system.stateVersion = lib.trivial.release;
            environment.systemPackages = [ pkgs.curl ];
          };

          testScript =
            { containers, ... }:
            ''
              import hashlib
              import hmac
              import shlex
              from typing import Any

              NAME = "${name}"
              REFUSAL = ${builtins.toJSON webReach.refusal}
              PUBLIC = [
                  "${containers.server.networking.primaryIPAddress}",
                  "[${containers.server.networking.primaryIPv6Address}]",
              ]
              OVERLAY = "[${meshAddressOf "server"}]"
              LISTENER = "http://127.0.0.1:8092"
              HOOK = "/webhook/github"
              EVENT = '{"zen":"test"}'

              PAGES = [
                  "/",
                  "/no-such-page",
                  "/metrics",
                  "/healthz",
                  "/readyz",
                  "/static/style.css",
                  "/repo/github/owner/name",
                  "/repo/github/owner/name/pr/1",
                  "/repo/owner/name",
                  "/webhook",
                  "/webhook/",
                  "/webhook/gitea",
                  "/.well-known/acme-challenge/token",
              ]
              # Each contains the webhook's path, resolves to it, or begins with it.
              SPELLINGS = [
                  HOOK + "/",
                  HOOK + "?",
                  HOOK + "?x=1",
                  HOOK + ";x",
                  HOOK + "%20",
                  HOOK + "/.",
                  HOOK + "/../..",
                  HOOK + "/../../repo/github/owner/name",
                  HOOK + "%2F..%2F..%2Frepo%2Fgithub%2Fowner%2Fname",
                  HOOK + "/%2e%2e/%2e%2e/metrics",
                  "//webhook/github",
                  "/webhook//github",
                  "/./webhook/github",
                  "/webhook/./github",
                  "/repo/../webhook/github",
                  "/repo/github/owner/name%2F..%2F..%2F..%2F..%2Fwebhook%2Fgithub",
                  "/%77ebhook/github",
                  "/webhook%2Fgithub",
                  "/webhook%2fgithub",
                  "/WEBHOOK/GITHUB",
                  "/Webhook/github",
              ]
              FOREIGN = [(method, path) for path in PAGES + SPELLINGS for method in ("GET", "POST")] + [
                  (method, HOOK) for method in ("GET", "PUT", "DELETE", "PATCH", "OPTIONS")
              ]


              def ask(
                  node: Any, address: str, path: str, method: str = "GET", options: str = "", name: str = NAME
              ) -> tuple[str, str]:
                  """The status and body of one request, its path sent as spelled; 000 without an answer."""
                  body = f"-d {shlex.quote(EVENT)}" if method != "GET" else ""
                  _, out = node.execute(
                      f"curl -sk --path-as-is --max-time 20 -w '\n%{{http_code}}' -X {method} {body} {options} "
                      f"--resolve '{name}:443:{address}' {shlex.quote(f'https://{name}{path}')}"
                  )
                  text, _, status = out.rpartition("\n")
                  return status.strip(), text


              def let_through(address: str, name: str) -> set[tuple[str, str]]:
                  """The requests that gave an outsider anything but the refusal."""
                  return {
                      (method, path)
                      for method, path in FOREIGN
                      if ask(outsider, address, path, method, name=name) != ("403", REFUSAL)
                  }


              def signed(key: bytes) -> str:
                  signature = hmac.new(key, EVENT.encode(), hashlib.sha256).hexdigest()
                  return (
                      "-H 'Content-Type: application/json' -H 'X-GitHub-Event: ping' "
                      f"-H 'X-Hub-Signature-256: sha256={signature}'"
                  )


              def connections() -> int:
                  """How often anything opened a connection to gitea-mq."""
                  return int(server.succeed("iptables -nvxL INPUT 1").split()[0])


              start_all()
              server.wait_for_unit("nginx.service")
              server.wait_for_unit("gitea-mq.service")
              server.wait_until_succeeds(f"curl -sf {LISTENER}/healthz", timeout=120)
              for node in (member, outsider):
                  node.wait_for_unit("multi-user.target")
                  node.wait_until_succeeds(f"curl -sk --max-time 2 https://{PUBLIC[1]}/", timeout=30)
              member.wait_until_succeeds(f"curl -sk --max-time 2 https://{OVERLAY}/", timeout=30)
              # nginx keeps connections to the queue open; none may be left that a
              # refused request could use without being counted.
              server.succeed("systemctl restart nginx.service")
              server.wait_for_open_port(443)
              server.succeed("iptables -I INPUT 1 -i lo -p tcp --dport 8092 --syn")

              with subtest("an outsider is refused every other request, and none of it reaches the queue"):
                  before = connections()
                  for address in PUBLIC:
                      assert let_through(address, NAME) == set(), address
                      for claimed in ("${meshAddressOf "member"}", "127.0.0.1", "::1"):
                          for header in ("X-Real-IP: ", "X-Forwarded-For: ", "Forwarded: for="):
                              got = ask(outsider, address, "/", options=f"-H '{header}{claimed}'")
                              assert got == ("403", REFUSAL), (address, header, claimed, got)
                      for header in ("X-Original-URL", "X-Rewrite-URL"):
                          got = ask(outsider, address, "/", options=f"-H '{header}: {HOOK}'")
                          assert got == ("403", REFUSAL), (address, header, got)
                  assert connections() == before, "an outsider's request reached the queue"

              with subtest("an outsider's delivery is accepted with the right signature only"):
                  secret = server.succeed("cat ${secrets}/webhook").strip().encode()
                  for address in PUBLIC:
                      for version in ("--http1.1", "--http2"):
                          status, text = ask(outsider, address, HOOK, "POST", f"{version} {signed(secret)}")
                          assert (status, text) == ("200", ""), (address, version, status, text)
                          for options in ("", signed(b"another secret")):
                              status, text = ask(outsider, address, HOOK, "POST", f"{version} {options}")
                              assert (status, text.strip()) == ("401", "unauthorized"), (address, version, status, text)
                  assert connections() > before, "the count does not see a request that reaches the queue"

              with subtest("a member gets the page over the mesh, and the refusal at the public address"):
                  for path in ("/", "/static/style.css", "/healthz"):
                      status, text = ask(member, OVERLAY, path)
                      assert status == "200" and text == server.succeed(f"curl -sf {LISTENER}{path}"), (path, status)
                  assert "cameronraysmith/vanixiets" in ask(member, OVERLAY, "/")[1]
                  for address in PUBLIC:
                      assert ask(member, address, "/") == ("403", REFUSAL), address

              with subtest("the metrics answer at the listener only"):
                  assert "go_goroutines" in server.succeed(f"curl -sf {LISTENER}/metrics")
                  for path in ("/metrics", "/metrics?x", "//metrics", "/%6detrics", "/./metrics", "/repo/../metrics"):
                      status, text = ask(member, OVERLAY, path)
                      assert status == "404" and "<center>nginx" in text, (path, status, text)

              with subtest("the requests above tell a weakened refusal from the real one"):
                  leaks = {name: let_through(PUBLIC[0], name) for name in ${builtins.toJSON (lib.attrNames mutants)}}
                  resolved = leaks["resolved-path.test"]
                  assert ("POST", "/webhook%2Fgithub") in resolved and ("POST", "//webhook/github") in resolved, resolved
                  assert ("GET", "/") not in resolved, resolved
                  method = leaks["any-method.test"]
                  assert ("GET", HOOK) in method and ("POST", "/") not in method, method
                  assert leaks["no-refusal.test"] == set(FOREIGN), set(FOREIGN) - leaks["no-refusal.test"]
            '';
        };
      };
    };
}
