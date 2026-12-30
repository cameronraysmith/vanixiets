# vmTests.x86_64-linux.books: which files a member gets under docs.<name>, and
# which names get a certificate. VLAN 2 stands in for the tincr mesh, so the
# firewall's interface rule is not shown here; nginx's own refusal is.
{
  config,
  inputs,
  lib,
  ...
}:
let
  inherit (config.flake.lib) books mesh;
  inherit (config.flake.modules.nixos) base-web-reach book-previews books-front;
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
      private = pkgs.runCommand "private-source" { } ''
        mkdir $out
        echo PRIVATE > $out/index.html
      '';
      book =
        name: text:
        pkgs.runCommand name { } ''
          mkdir -p $out/chapter
          echo ${text} > $out/index.html
          echo chapter > $out/chapter/index.html
          echo words > $out/chapter.md
          echo "no such page" > $out/404.html
          ln -s ${private}/index.html $out/file-link.html
          ln -s ${private} $out/folder-link
        '';
      whole = book "site" "whole";
      portal = book "site-portal" "all sites";
      first = book "site-alpha" "first";
      # As long as the first, so that only the text tells the two apart.
      second = book "site-alpha" "newer";
    in
    {
      testSizes.vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        books = {
          class = "small";
          reason = "three containers, one start of caddy and nginx, and a few requests";
        };
      };
      vmTests = lib.optionalAttrs (system == "x86_64-linux") {
        books = pkgs.testers.runNixOSTest {
          name = "books";
          requiredFeatures = {
            nixos-test = true;
            uid-range = true;
          };
          node.pkgs = lib.mkForce fleetPkgs;
          containers = {
            magnetite = {
              imports = [
                base-web-reach
                book-previews
                serving
                (onMesh "magnetite")
              ];
              # The host's name would bring magnetite's mesh services, which
              # need certificates.
              vanixiets.webReach.meshOnly = { };
              networking.firewall.allowedTCPPorts = [ books.port ];
              # nixbot's tables, by its own files.
              services.postgresql = {
                enable = true;
                ensureDatabases = [ "nixbot" ];
                ensureUsers = [
                  {
                    name = "nixbot";
                    ensureDBOwnership = true;
                  }
                ];
              };
              users.users.nixbot = {
                isSystemUser = true;
                group = "nixbot";
              };
              users.groups.nixbot = { };
              # Stands in for the apps' own servers on the same port.
              services.nginx.virtualHosts."ironstar.${books.zone}" = {
                serverAliases = [ "totum.${books.zone}" ];
                listen = [
                  {
                    addr = "[::]";
                    inherit (books) port;
                  }
                ];
                locations."/".return = "200 $host";
              };
            };
            cinnabar = {
              imports = [
                books-front
                (onMesh "cinnabar")
              ];
              boot.kernel.sysctl."net.ipv6.ip_nonlocal_bind" = 1;
              services.caddy.virtualHosts."listed.test" = {
                listenAddresses = [ (addressOf "cinnabar") ];
                extraConfig = ''
                  tls internal
                  respond "listed"
                '';
              };
              networking.firewall.allowedTCPPorts = [
                80
                443
              ];
            };
            member =
              { pkgs, ... }:
              {
                imports = [ (onMesh "member") ];
                environment.systemPackages = [ pkgs.curl ];
              };
          };
          testScript = ''
            roots = "${books.roots}"
            zone = "${books.zone}"
            front = "[${addressOf "cinnabar"}]"
            serving = "[${addressOf "magnetite"}]:${toString books.port}"
            certificates = "/var/lib/caddy/.local/share/caddy/certificates/local"


            def get(name, path="/"):
                """The status and body of one request; 000 without a certificate the root signed."""
                _, out = member.execute(
                    f"curl -s --path-as-is --max-time 10 --cacert /tmp/root.crt -w '\n%{{http_code}}' "
                    f"--resolve '{name}:443:{front}' 'https://{name}{path}'"
                )
                body, _, status = out.rpartition("\n")
                return status.strip(), body.strip()


            start_all()
            magnetite.wait_for_unit("nginx.service")
            cinnabar.wait_for_unit("caddy.service")
            magnetite.wait_for_open_port(${toString books.port})
            cinnabar.wait_until_succeeds(f"curl -s --max-time 2 http://{serving}/", timeout=30)
            magnetite.succeed(
                f"mkdir -p {roots}",
                f"ln -s ${whole} {roots}/checks.x86_64-linux.site",
                f"ln -s ${portal} {roots}/checks.x86_64-linux.site-portal",
                f"ln -s ${first} {roots}/checks.x86_64-linux.site-alpha",
                f"ln -s ${private} {roots}/checks.x86_64-linux.secret",
                f"ln -s ${private} {roots}/checks.x86_64-linux.site-source",
                f"ln -s ${first} {roots}/checks.x86_64-linux.site-other",
            )
            root = cinnabar.wait_until_succeeds("cat /var/lib/caddy/.local/share/caddy/pki/authorities/local/root.crt", timeout=30)
            member.succeed(f"cat > /tmp/root.crt <<'EOF'\n{root}\nEOF")
            member.wait_until_succeeds(f"curl -sk --max-time 2 --resolve 'listed.test:443:{front}' https://listed.test/", timeout=30)

            with subtest("a member reads a book"):
                assert get(f"docs.alpha.{zone}") == ("200", "first"), get(f"docs.alpha.{zone}")
                assert get(f"docs.alpha.{zone}", "/chapter/") == ("200", "chapter")
                assert get(f"docs.{zone}") == ("200", "whole")
                assert get(f"portal.{zone}") == ("200", "all sites")

            with subtest("the book's own page answers for a page it lacks, and Markdown is text"):
                assert get(f"docs.alpha.{zone}", "/nowhere") == ("404", "no such page")
                kind = member.succeed(
                    f"curl -sI --cacert /tmp/root.crt --resolve 'docs.alpha.{zone}:443:{front}' https://docs.alpha.{zone}/chapter.md"
                ).lower()
                assert "content-type: text/markdown; charset=utf-8" in kind, kind

            with subtest("a site that is named keeps its own certificate"):
                assert get("listed.test") == ("200", "listed")

            with subtest("http leads to https and shows nothing itself"):
                for name in ("listed.test", f"ironstar.{zone}", f"docs.alpha.{zone}"):
                    out = member.succeed(
                        f"curl -s -w '%{{http_code}} %{{redirect_url}}' --resolve '{name}:80:{front}' 'http://{name}/chapter.md?a=b'"
                    )
                    assert out == f"308 https://{name}/chapter.md?a=b", (name, out)

            with subtest("a stage gets its own name, and its health pages stay inside"):
                for app in ("ironstar", "totum"):
                    assert get(f"{app}.{zone}", "/anything") == ("200", f"{app}.{zone}")
                    for path in ("/health", "/health/ready", "/health/live"):
                        assert get(f"{app}.{zone}", path) == ("404", ""), (app, path)

            with subtest("a link inside a book is refused"):
                for path in ("/file-link.html", "/folder-link/", "/folder-link/index.html"):
                    status, body = get(f"docs.alpha.{zone}", path)
                    assert status in ("403", "404") and "PRIVATE" not in body, (path, status, body)

            with subtest("a link that leads to no build of that name shows nothing"):
                for name in ("source", "other"):
                    status, body = get(f"docs.{name}.{zone}")
                    assert status == "404" and "PRIVATE" not in body and "first" not in body, (name, status, body)

            with subtest("no path leads out of the book"):
                for path in (
                    "/../checks.x86_64-linux.secret/index.html",
                    "/%2e%2e/checks.x86_64-linux.secret/index.html",
                    "/..%2fchecks.x86_64-linux.secret/index.html",
                    "${private}/index.html",
                ):
                    status, body = get(f"docs.alpha.{zone}", path)
                    assert status in ("400", "404") and "PRIVATE" not in body, (path, status, body)

            with subtest("no other name gets a certificate"):
                for name in (
                    f"docs.beta.{zone}",
                    f"docs.secret.{zone}",
                    f"docs.a.b.{zone}",
                    f"alpha.{zone}",
                    zone,
                    "docs.alpha.example.org",
                ):
                    assert get(name)[0] == "000", name
                made = cinnabar.succeed(f"ls {certificates}").split()
                assert sorted(made) == sorted(
                    [f"docs.{name}.{zone}" for name in ("alpha", "source", "other")] + [f"docs.{zone}", f"portal.{zone}", f"ironstar.{zone}", f"totum.{zone}", "listed.test"]
                ), made

            with subtest("the book of a request has a name of its own, for two weeks"):
                magnetite.wait_for_unit("postgresql.target")
                magnetite.succeed("cat ${inputs.nixbot}/nixbot/nixbot/migrations/*.sql | runuser -u nixbot -- psql -v ON_ERROR_STOP=1 -d nixbot")


                def request(build, number, attr, path, age="1 hour"):
                    magnetite.succeed(f"""runuser -u nixbot -- psql -v ON_ERROR_STOP=1 -d nixbot -c "
                      INSERT INTO projects (forge, forge_repo_id, owner, name, default_branch, url)
                        VALUES ('github', '1', 'sciexp', 'orbifold', 'main', 'x') ON CONFLICT DO NOTHING;
                      INSERT INTO builds (project_id, number, commit_sha, branch, pr_number, status, created_at)
                        SELECT id, {build}, 'c', 'b', {number}, 'succeeded', now() - interval '{age}' FROM projects;
                      INSERT INTO build_attributes (build_id, attr, outputs, status)
                        SELECT max(id), 'checks.x86_64-linux.{attr}', '{{\\"out\\": \\"{path}\\"}}', 'succeeded' FROM builds;
                    " """)


                request(1, 7, "site-alpha", "${first}")
                request(2, 7, "site-alpha", "${second}")
                request(3, 8, "site", "${whole}")
                request(4, 9, "site-alpha", "${second}", age="15 days")
                request(5, 10, "site-source", "${private}")
                magnetite.succeed("runuser -u nixbot -- sh -c 'mkdir -p ${books.previews}/pr-6; ln -s ${second} ${books.previews}/pr-6/site-alpha'")
                magnetite.succeed("systemctl start book-previews.service || { journalctl -u book-previews >&2; false; }")
                assert get(f"docs.pr-7.alpha.{zone}") == ("200", "newer")
                assert get(f"docs.pr-8.orbifold.{zone}") == ("200", "whole")
                assert get(f"docs.alpha.{zone}") == ("200", "first"), "main's book stays"
                for name in ("docs.pr-6.alpha", "docs.pr-9.alpha", "docs.pr-7.other", "docs.pr-7x.alpha", "docs.pr-7"):
                    assert get(f"{name}.{zone}")[0] in ("000", "404"), name
                status, body = get(f"docs.pr-10.source.{zone}")
                assert "PRIVATE" not in body, (status, body)

            with subtest("Caddy's question to magnetite is not passed on for a reader"):
                assert get(f"docs.{zone}", f"/known?domain=docs.alpha.{zone}") == ("404", "")

            with subtest("magnetite answers cinnabar alone"):
                host = f"-H 'Host: docs.alpha.{zone}'"
                assert cinnabar.succeed(f"curl -s {host} http://{serving}/").strip() == "first"
                for path in ("/", f"/known?domain=docs.alpha.{zone}"):
                    out = member.succeed(f"curl -s -o /dev/null -w '%{{http_code}}' {host} 'http://{serving}{path}'")
                    assert out == "403", (path, out)
                out = member.succeed(f"curl -s -o /dev/null -w '%{{http_code}}' -H 'Host: docs.source.{zone}' http://{serving}/")
                assert out == "403", out

            with subtest("a new build shows at once, also to a browser that kept the old one"):
                headers = member.succeed(
                    f"curl -sI --cacert /tmp/root.crt --resolve 'docs.alpha.{zone}:443:{front}' https://docs.alpha.{zone}/"
                ).lower()
                assert "cache-control: no-store" in headers and "nosniff" in headers, headers
                assert "content-security-policy: default-src 'none';" in headers, headers
                assert "etag" not in headers and "last-modified" not in headers, headers
                magnetite.succeed(f"ln -sfn ${second} {roots}/checks.x86_64-linux.site-alpha")
                assert get(f"docs.alpha.{zone}") == ("200", "newer")

            with subtest("a book whose check is gone is gone"):
                magnetite.succeed(f"rm {roots}/checks.x86_64-linux.site-alpha")
                assert get(f"docs.alpha.{zone}")[0] == "404"
          '';
        };
      };
    };
}
