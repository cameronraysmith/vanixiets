# vmTests.x86_64-linux.books: which files a member gets under docs.<name> and at
# the front page's two names, and which names get a certificate. VLAN 2 stands in for the tincr mesh, so the
# firewall's interface rule is not shown here; nginx's own refusal is.
{
  config,
  inputs,
  lib,
  ...
}:
let
  inherit (config.flake.lib) books homepage mesh;
  inherit (config.flake.modules.nixos)
    base-web-reach
    book-previews
    books-front
    caddy-logs
    ;
  frontPage = config.flake.modules.nixos.homepage;
  serving = config.flake.modules.nixos.books;
  addressOf = mesh.addressOf mesh.instance;
  # cinnabar's address on the internet, in a network that the member has too.
  public = "2001:db8::1";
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
          # A page and its style, once by a name that holds its content and once not.
          echo "style of ${text}" > $out/style.css
          named=style.$(sha256sum < $out/style.css | cut -c1-16).css
          cp $out/style.css $out/$named
          echo "${text} with $named" > $out/named.html
          echo "${text} with style.css" > $out/plain.html
          ln -s ${private}/index.html $out/file-link.html
          ln -s ${private} $out/folder-link
        '';
      whole = book "site" "whole";
      portal = book "site-portal" "all sites";
      first = book "site-alpha" "first";
      released = book homepage.check "front page";
      newest = book homepage.check "newer front page";
      # What chosen-build calls a build.
      nameOf = build: builtins.hashString "sha256" (builtins.unsafeDiscardStringContext "${build}");
      # As long as the first, so that only the text tells the two apart.
      second = book "site-alpha" "newer";
      # The same book, served with a fault.
      faulty = port: text: {
        listen = [
          {
            addr = "[::]";
            inherit port;
          }
        ];
        extraConfig = "set $faulty_book alpha;";
        locations."/" = {
          # With a variable in it, as the module's has, or nixpkgs' nginx would
          # take its tag from the store path.
          root = "${books.roots}/checks.x86_64-linux.site-$faulty_book";
          extraConfig = text;
        };
      };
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
                frontPage
                serving
                (onMesh "magnetite")
              ];
              vanixiets.homepage.released = nameOf released;
              # The host's name would bring magnetite's mesh services, which
              # need certificates.
              vanixiets.webReach.meshOnly = { };
              networking.firewall.allowedTCPPorts = [
                books.port
                9001
                9002
              ];
              services.nginx.virtualHosts = {
                # nginx's own tag, made of a file's date and length.
                own-tag = faulty 9001 "add_header Cache-Control no-cache;";
                # A right tag, but a style is kept under a name that stays.
                kept-style = faulty 9002 ''
                  etag off;
                  add_header Last-Modified "";
                  location ~ \.html$ {
                    add_header ETag '"$realpath_root"';
                    add_header Cache-Control no-cache;
                  }
                  location ~ \.css$ {
                    add_header Cache-Control "max-age=14400";
                  }
                '';
              };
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
                serverAliases = [
                  "totum.${books.zone}"
                  "files.totum.${books.zone}"
                ];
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
                caddy-logs
                (onMesh "cinnabar")
              ];
              networking.interfaces.eth1.ipv6.addresses = [
                {
                  address = public;
                  prefixLength = 64;
                }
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
                networking.interfaces.eth1.ipv6.addresses = [
                  {
                    address = "2001:db8::2";
                    prefixLength = 64;
                  }
                ];
                environment.systemPackages = [ pkgs.curl ];
              };
          };
          testScript = ''
            from collections import Counter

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


            class Reader:
                """A browser with a memory, as RFC 9111 has it: it keeps what it may and asks again when it must."""

                def __init__(self, base):
                    self.base = base
                    self.kept = {}
                    self.answers = Counter()

                def ask(self, path, tag=None):
                    given = f"-H 'If-None-Match: {tag}'" if tag else ""
                    out = member.succeed(f"curl -si --max-time 10 {given} {self.base}{path}").replace("\r", "")
                    head, _, body = out.partition("\n\n")
                    first, *lines = head.splitlines()
                    status = first.split()[1]
                    self.answers[status] += 1
                    pairs = (line.partition(": ") for line in lines)
                    return status, {name.lower(): value for name, _, value in pairs}, body.strip()

                def fetch(self, path):
                    if path in self.kept:
                        headers, body = self.kept[path]
                        if "max-age" in headers["cache-control"]:
                            return body
                        status, _, _ = self.ask(path, headers["etag"])
                        if status == "304":
                            return body
                    status, headers, new = self.ask(path)
                    assert status == "200", (path, status)
                    self.kept[path] = (headers, new)
                    return new

                def sees(self, page):
                    text, _, style = self.fetch(page).split()
                    return text, self.fetch(f"/{style}")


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
                assert get(f"docs.alpha.{zone}", "/plain") == ("200", "first with style.css")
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

            with subtest("nobody can read in a log which files beside totum's questions were asked for"):
                assert get(f"files.totum.{zone}", "/told-to-nobody") == ("200", f"files.totum.{zone}")
                assert get(f"totum.{zone}", "/told-in-the-log")[0] == "200"
                cinnabar.wait_until_succeeds("grep -r told-in-the-log /var/log/caddy", timeout=30)
                cinnabar.fail("grep -r told-to-nobody /var/log/caddy")
                cinnabar.fail("journalctl -u caddy | grep told-to-nobody")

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
                    "docs.alpha.example.org",
                ):
                    assert get(name)[0] == "000", name
                made = cinnabar.succeed(f"ls {certificates}").split()
                assert sorted(made) == sorted(
                    [f"docs.{name}.{zone}" for name in ("alpha", "source", "other")] + [f"docs.{zone}", f"portal.{zone}", f"ironstar.{zone}", f"totum.{zone}", f"files.totum.{zone}", "listed.test", zone, "${homepage.production}"]
                ), made

            with subtest("the front page: one name follows main, the other keeps the released build"):
                stage, production = "${homepage.stage}", "${homepage.production}"
                link = f"{roots}/checks.x86_64-linux.${homepage.check}"
                kept = "${homepage.builds}/${nameOf released}"
                magnetite.succeed(f"ln -s ${private} {link}")
                # The released build is not there to be kept.
                magnetite.fail("systemctl start homepage-builds.service")
                for name in (stage, production):
                    assert "PRIVATE" not in get(name)[1], f"{name} shows a build of another name"
                magnetite.succeed(f"ln -sfn ${released} {link}")
                assert get(stage) == ("200", "front page"), get(stage)
                assert get(production)[0] == "404", "a build that is not kept is shown"
                magnetite.succeed("systemctl start homepage-builds.service")
                assert get(production) == ("200", "front page"), get(production)
                magnetite.succeed(
                    f"ln -sfn ${newest} {link}",
                    f"touch -h -d 2000-01-01 {kept}",
                    "systemctl start homepage-builds.service",
                )
                assert get(stage) == ("200", "newer front page"), get(stage)
                assert get(production) == ("200", "front page"), get(production)
                magnetite.succeed(f"[ $(stat -c %Y {kept}) -gt 1000000000 ]")

            with subtest("the front page sets nothing in the browser that outlives the certificate"):
                for name in (stage, production):
                    headers = Reader(f"--cacert /tmp/root.crt --resolve '{name}:443:{front}' https://{name}").ask("/")[1]
                    assert "etag" in headers, headers
                    for forbidden in ("strict-transport-security", "set-cookie"):
                        assert forbidden not in headers, (name, headers)

            with subtest("nothing on either server records a visit to the front page, also not one that fails"):
                book = f"docs.{zone}"

                def visit(path, status):
                    for name in (stage, production, book):
                        seen = "hidden" if name != book else "shown"
                        assert get(name, f"/{seen}-{path}")[0] == status, (name, path)

                def recorded(text):
                    return f"journalctl -u nginx -u caddy | grep -F {text} || grep -rsF --exclude-dir=journal {text} /var/log"

                visit("here", "404")
                magnetite.wait_until_succeeds(recorded("shown-here"), timeout=30)
                cinnabar.wait_until_succeeds(recorded("shown-here"), timeout=30)
                magnetite.succeed("systemctl stop nginx.service")
                visit("down", "502")
                cinnabar.wait_until_succeeds("journalctl -u caddy | grep -F shown-down", timeout=30)
                magnetite.succeed("systemctl start nginx.service")
                magnetite.wait_for_open_port(${toString books.port})
                for machine in (magnetite, cinnabar):
                    for text in ("hidden-here", "hidden-down"):
                        out = machine.execute(recorded(text))[1]
                        assert out == "", (machine.name, out)

            with subtest("cinnabar's public address answers neither name"):
                member.wait_until_succeeds("ping -c 1 -W 1 ${public}", timeout=30)
                for name in (stage, production):
                    for scheme, port in (("https", 443), ("http", 80)):
                        code, out = member.execute(
                            f"curl -sk --max-time 5 --resolve '{name}:{port}:[${public}]' {scheme}://{name}/"
                        )
                        assert code == 7, (name, scheme, code, out)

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

            with subtest("the build is the tag of a file, and what is not there is not kept"):
                alpha = Reader(f"--cacert /tmp/root.crt --resolve 'docs.alpha.{zone}:443:{front}' https://docs.alpha.{zone}")
                status, headers, body = alpha.ask("/")
                assert (status, body) == ("200", "first") and headers["cache-control"] == "no-cache", (status, headers, body)
                assert "last-modified" not in headers and headers["x-content-type-options"] == "nosniff", headers
                assert headers["content-security-policy"].startswith("default-src 'none';"), headers
                tag = headers["etag"]
                assert tag == 'W/"${builtins.substring 11 32 "${first}"}"', tag
                # "*" asks whether there is anything at all, which nginx answers itself.
                for sent in (tag, tag.removeprefix("W/"), f'"other", {tag}', "*"):
                    status, headers, body = alpha.ask("/", sent)
                    assert (status, body) == ("304", "") and headers["etag"] == tag, (sent, status, headers, body)
                    assert "content-security-policy" in headers, headers
                for sent in ('"other"', tag[:-2] + '"'):
                    assert alpha.ask("/", sent)[0] == "200", sent
                named = alpha.ask("/named.html")[2].split()[-1]
                assert alpha.ask(f"/{named}")[1]["cache-control"] == "max-age=31536000, immutable"
                assert alpha.ask("/style.css")[1]["cache-control"] == "no-cache"
                assert alpha.ask(f"/{named}", tag)[1]["cache-control"] == "max-age=31536000, immutable"
                status, headers, body = alpha.ask("/plain", tag)
                assert (status, body) == ("304", "") and headers["etag"] == tag, (status, headers, body)
                for path in ("/nowhere", "/style.0123456789abcdef.css", "/file-link.html", "/file-link", "/.unchanged"):
                    for sent in (None, tag):
                        status, headers, _ = alpha.ask(path, sent)
                        assert status in ("403", "404") and headers["cache-control"] == "no-store" and "etag" not in headers, (path, sent, status, headers)
                stranger = Reader(f"-g -H 'Host: docs.alpha.{zone}' http://{serving}")
                for path in ("/", "/nowhere", f"/{named}"):
                    assert stranger.ask(path, tag)[0] == "403", f"a stranger learns that {path} is unchanged"
                # A link that leads to no build of its name has no tag either.
                other = Reader(f"--cacert /tmp/root.crt --resolve 'docs.other.{zone}:443:{front}' https://docs.other.{zone}")
                assert other.ask("/", tag)[0] == "404"

            with subtest("a new build shows at once with its own style, also to a browser that kept the old one"):
                direct = "http://[${addressOf "magnetite"}]"
                own_tag, kept_style = Reader(f"-g {direct}:9001"), Reader(f"-g {direct}:9002")
                before = ("first", "style of first")
                for reader in (alpha, own_tag, kept_style):
                    for page in ("/named.html", "/plain.html"):
                        assert reader.sees(page) == before, (page, reader.sees(page))
                asked = alpha.answers["304"]
                assert alpha.sees("/named.html") == before and alpha.answers["304"] == asked + 1, "only the page is asked for again"
                magnetite.succeed(f"ln -sfn ${second} {roots}/checks.x86_64-linux.site-alpha")
                after = ("newer", "style of newer")
                for page in ("/named.html", "/plain.html"):
                    assert alpha.sees(page) == after, (page, alpha.sees(page))
                # Were this test blind, it would find nothing wrong here either.
                assert own_tag.sees("/plain.html") == before, "the old page goes unnoticed"
                assert kept_style.sees("/plain.html") == ("newer", "style of first"), "an old style after a new build goes unnoticed"
                assert alpha.ask(f"/{named}", tag)[0] == "404", "the old build's style is gone with it"

            with subtest("a book whose check is gone is gone"):
                magnetite.succeed(f"rm {roots}/checks.x86_64-linux.site-alpha")
                assert get(f"docs.alpha.{zone}")[0] == "404"
          '';
        };
      };
    };
}
