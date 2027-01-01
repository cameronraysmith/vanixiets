# The books inside the mesh, docs.<name>.<zone> and docs.<zone>, and
# portal.<zone>, the page of all sites: folders of plain files, open to every
# member without a sign-in.
#
# magnetite (`books`) shows the root link that nixbot keeps for its last
# successful build of the check site-<name> on orbifold's main. A book is
# therefore listed nowhere: its name exists while its check does. cinnabar's
# Caddy (`books-front`) ends TLS under the fleet's own root and asks magnetite
# before it makes a certificate for a name.
#
# The store holds the sources of private repositories, so what nginx may hand
# out is bounded: a name is letters, digits and hyphens and gets the prefix
# `site-`; the link has to lead to a build of that same name; a link inside a
# book is refused; only cinnabar may ask.
#
# A browser keeps what it has read and asks each time whether it still holds:
# the answer is 304 without a body while the link leads to the same build. Every
# file of the store has the same date, so the tag of a file is its build, read
# from the link at each request; a new build shows at once and needs no reload.
# nixpkgs' nginx makes such a tag itself, but not for a root with variables.
# A file that orbifold's `name-by-content` named by its content is never asked
# for again, and with it a new page cannot get the style of the old build.
{ config, lib, ... }:
let
  inherit (config.flake.lib)
    books
    fleet
    homepage
    hosts
    mesh
    nixbotSecretPaths
    ;
  inherit (hosts) cinnabar magnetite;
  nginxLogs = config.flake.modules.nixos.nginx-logs;
in
{
  flake.lib.books = {
    zone = fleet.siteDomain;
    # The port for everything that magnetite serves behind cinnabar's Caddy.
    port = 8093;
    roots = "/nix/var/nix/gcroots/per-user/nixbot/github/sciexp/orbifold";
    # pr-<number>/site-<name>, a link to the book as that request has it.
    previews = "/nix/var/nix/gcroots/book-previews";
    # What a browser may do with a page of a book, here and at a public address.
    headers.X-Content-Type-Options = "nosniff";
    headers.Referrer-Policy = "no-referrer";
    # mdBook writes scripts and styles into its pages, hence 'unsafe-inline'.
    # Nothing is fetched from another host.
    headers.Content-Security-Policy = lib.concatStringsSep "; " [
      "default-src 'none'"
      "script-src 'self' 'unsafe-inline'"
      "style-src 'self' 'unsafe-inline'"
      "img-src 'self' data:"
      "font-src 'self'"
      "media-src 'self'"
      "connect-src 'self'"
      "frame-src 'self'"
      "frame-ancestors 'self'"
      "base-uri 'self'"
      "form-action 'self'"
    ];
  };

  flake.modules.nixos.books =
    { config, ... }:
    let
      listen = [
        {
          addr = "[::]";
          inherit (books) port;
        }
      ];
      zone = lib.escapeRegex books.zone;
      gcroots = "/nix/var/nix/gcroots";
      main = lib.removePrefix gcroots "${books.roots}/checks.x86_64-linux";
      previews = lib.removePrefix gcroots books.previews;
      inherit (config.vanixiets.books) sites;
      linesFor = line: lib.concatStrings (lib.mapAttrsToList line sites);
      # The link under gcroots that a host name stands for, for any other name none.
      checkOf = from: to: ''
        map ${from} ${to} {
          default "/.no-book";
          "docs.${books.zone}" "${main}.site";
          "portal.${books.zone}" "${main}.site-portal";
          ${linesFor (name: site: ''"${name}" "${lib.removePrefix gcroots site.root}";'' + "\n")}
          "~^docs\.(?<name>[a-z0-9-]+)\.${zone}$" "${main}.site-$name";
          "~^docs\.pr-(?<pr>[0-9]+)\.orbifold\.${zone}$" "${previews}/pr-$pr/site";
          "~^docs\.pr-(?<pr>[0-9]+)\.(?<name>[a-z0-9-]+)\.${zone}$" "${previews}/pr-$pr/site-$name";
        }
      '';
      headers = ''
        add_header Last-Modified "";
        add_header ETag $vanixiets_tag;
        add_header Cache-Control $vanixiets_keep always;
        ${lib.concatStrings (
          lib.mapAttrsToList (name: value: ''
            add_header ${name} "${value}" always;
          '') books.headers
        )}
      '';
      cinnabarOnly = ''
        allow ${cinnabar.address};
        deny all;
      '';
    in
    {
      # The format that the access log below names.
      imports = [ nginxLogs ];

      options.vanixiets.books.sites = lib.mkOption {
        default = { };
        description = "Sites at names other than `docs.<name>.${books.zone}`, keyed by the name.";
        type = lib.types.attrsOf (
          lib.types.submodule {
            options = {
              root = lib.mkOption {
                type = lib.types.strMatching "${gcroots}/.+";
                description = "The garbage collector's root link whose build is shown.";
              };
              check = lib.mkOption {
                type = lib.types.strMatching "site[a-z0-9-]*";
                description = "The name that the build must have; any other is not shown.";
              };
              logged = lib.mkOption {
                type = lib.types.bool;
                default = true;
                description = "Whether nginx writes a request for the site into the journal.";
              };
            };
          }
        );
      };

      # nixbot keeps a root link for builds of the default branch, never for a
      # pull request, and for a further branch only by such a rule.
      config.assertions = [
        {
          assertion = lib.all (rule: !rule.registerGCRoots) (
            lib.attrValues (config.services.nixbot.branches or { })
          );
          message = "a rule in services.nixbot.branches sets registerGCRoots, so a build of a branch other than the default branch could replace a book that magnetite serves";
        }
      ];

      config.services.nginx = {
        enable = true;
        appendHttpConfig =
          checkOf "$host" "$vanixiets_book"
          + checkOf "$arg_domain" "$vanixiets_asked_book"
          + ''
            map $host $vanixiets_logged {
              default 1;
              ${linesFor (name: site: lib.optionalString (!site.logged) ''"${name}" 0;'' + "\n")}
            }
            map "$vanixiets_book $realpath_root" $vanixiets_within {
              default "/.no-book";
              "~[./](?<check>site[a-z0-9-]*) /nix/store/[a-z0-9]{32}-\k<check>$" "";
              ${linesFor (
                _: site:
                ''"~^${lib.escapeRegex (lib.removePrefix gcroots site.root)} /nix/store/[a-z0-9]{32}-${site.check}$" "";''
                + "\n"
              )}
            }
            map $vanixiets_within$realpath_root $vanixiets_build {
              "~^/nix/store/(?<build>[a-z0-9]{32})-" $build;
            }
            # Weak, since the same file also goes out compressed.
            map $vanixiets_build $vanixiets_tag {
              "~." 'W/"$vanixiets_build"';
            }
            map "$vanixiets_there $vanixiets_build $http_if_none_match" $vanixiets_unchanged {
              "~^yes (?<build>[a-z0-9]{32}) .*\"\k<build>\"" 1;
            }
            map "$status $vanixiets_asked" $vanixiets_keep {
              default no-store;
              "~^(200|206|304) .*\.[0-9a-f]{16}\.[a-z0-9]+$" "max-age=31536000, immutable";
              "~^(200|206|304) " no-cache;
            }
          '';
        virtualHosts.books = {
          default = true;
          inherit listen;
          root = "${gcroots}$vanixiets_book";
          # What the browser keeps still holds: the file is there, and its tag is
          # this build's. The answer to that is a location, which `allow` and
          # `deny` guard as any other; a `return` would come before them.
          extraConfig = ''
            ${cinnabarOnly}
            access_log syslog:server=unix:/dev/log no_query if=$vanixiets_logged;
            # A lower level would name the file that a request failed on.
            error_log stderr crit;
            disable_symlinks on from=$document_root;
            set $vanixiets_asked $uri;
            set $vanixiets_there "";
            if (-f $document_root$vanixiets_within$uri) {
              set $vanixiets_there yes;
            }
            if (-f $document_root$vanixiets_within''${uri}index.html) {
              set $vanixiets_there yes;
            }
            if (-f $document_root$vanixiets_within$uri.html) {
              set $vanixiets_there yes;
            }
            if ($vanixiets_unchanged) {
              rewrite ^ /.unchanged last;
            }
          '';
          locations = {
            "/" = {
              # A link that leads to no build of that name gives a prefix that no
              # build has, so nothing is found there.
              # A page `about.html` also answers at /about.
              tryFiles = "$vanixiets_within$uri $vanixiets_within\${uri}index.html $vanixiets_within$uri.html =404";
              extraConfig = ''
                error_page 404 /404.html;
                charset utf-8;
                charset_types text/plain text/css text/markdown application/javascript;
                etag off;
                if_modified_since off;
                ${headers}
              '';
            };
            "= /.unchanged" = {
              tryFiles = "/.none =304";
              extraConfig = ''
                internal;
                ${headers}
              '';
            };
            # Caddy's question, /known?domain=<host name>.
            "= /known" = {
              root = "${gcroots}$vanixiets_asked_book";
              tryFiles = "/index.html =404";
            };
          };
        };
      };

      config.networking.firewall.interfaces.${mesh.interface.nixos}.allowedTCPPorts = [ books.port ];
    };

  # nixbot keeps no link for the build of a pull request, but writes it down.
  # So this sets one for each book of the last two weeks, under a directory
  # and a form of name that main's books don't have.
  # Beside nixbot, whose record of builds it reads.
  flake.modules.nixos.book-previews =
    { config, pkgs, ... }:
    {
      systemd.tmpfiles.settings.book-previews.${books.previews}.d = {
        user = "nixbot";
        group = "nixbot";
        mode = "0755";
      };
      systemd.services.book-previews = {
        description = "Link the books of pull requests for docs.pr-<number>.<name>.${books.zone}";
        startAt = "minutely";
        path = [ config.services.postgresql.package ];
        serviceConfig = {
          Type = "oneshot";
          TimeoutStartSec = 60;
          User = "nixbot";
          PrivateNetwork = true;
          ProtectSystem = "strict";
          ReadWritePaths = [ books.previews ];
          # It needs none of nixbot's files.
          InaccessiblePaths = nixbotSecretPaths ++ [ "-/var/lib/nixbot" ];
        };
        script = ''
          cd ${books.previews}
          list=$(psql -X -At -F ' ' -v ON_ERROR_STOP=1 -h /run/postgresql -d nixbot -f ${pkgs.writeText "books-of-requests.sql" ''
            SELECT DISTINCT ON (build.pr_number, book.attr)
              build.pr_number, split_part(book.attr, '.', 3), book.outputs->>'out'
            FROM build_attributes book
            JOIN builds build ON build.id = book.build_id
            JOIN projects project ON project.id = build.project_id
            WHERE project.owner = 'sciexp' AND project.name = 'orbifold'
              AND build.pr_number IS NOT NULL
              AND build.created_at > now() - interval '14 days'
              AND book.attr ~ '^checks\.x86_64-linux\.site(-[a-z0-9-]+)?$'
              AND book.status IN ('succeeded', 'skipped_local')
            ORDER BY build.pr_number, book.attr, build.number DESC
          ''})
          kept=" "
          while read -r number check path; do
            # A book that nobody changed can lie in the cache alone.
            [ -e "$path" ] || continue
            mkdir -p "pr-$number"
            ln -sfn "$path" "pr-$number/$check"
            kept+="pr-$number/$check "
          done <<<"$list"
          for link in pr-*/*; do
            [[ -L $link && $kept != *" $link "* ]] && rm "$link"
          done
          rmdir --ignore-fail-on-non-empty pr-* 2>/dev/null || true
        '';
      };
    };

  flake.modules.nixos.books-front =
    let
      upstream = "[${magnetite.address}]:${toString books.port}";
    in
    {
      services.caddy = {
        enable = true;
        globalConfig = ''
          on_demand_tls {
            ask http://${upstream}/known
          }
        '';
        # A request that fails is an error of the default log, with the address
        # that sent it. The front page keeps no record of a visit at all.
        # caddy-logs.nix sets the level and the format, and cinnabar has both
        # modules; without that one Caddy would log from INFO on.
        logFormat = ''
          exclude http.log.error.homepage http.log.error.files
        '';
        virtualHosts = {
          # Caddy finds no certificate for a site named docs.*.<zone>, whose
          # wildcard is not the first label, so this one has no name and takes
          # what no other site does.
          "https://" = {
            listenAddresses = [ cinnabar.address ];
            extraConfig = ''
              tls internal {
                on_demand
              }
              respond /known 404
              reverse_proxy ${upstream}
            '';
          };
        }
        # The files beside questions of totum's stage. Whoever has an address
        # there can read the file, so no log gets one.
        // {
          "files.totum.${books.zone}" = {
            listenAddresses = [ cinnabar.address ];
            logFormat = null;
            extraConfig = ''
              log files {
                output discard
              }
              tls internal
              reverse_proxy ${upstream}
            '';
          };
        }
        # The front page.
        // {
          ${homepage.stage} = {
            serverAliases = [ homepage.production ];
            listenAddresses = [ cinnabar.address ];
            logFormat = null;
            extraConfig = ''
              log homepage {
                output discard
              }
              tls internal
              respond /known 404
              reverse_proxy ${upstream}
            '';
          };
        }
        # The stages. magnetite serves each by its name on the same port.
        //
          lib.genAttrs
            (map (app: "${app}.${books.zone}") [
              "ironstar"
              "totum"
            ])
            (_: {
              listenAddresses = [ cinnabar.address ];
              extraConfig = ''
                tls internal
                respond /health* 404
                reverse_proxy ${upstream} {
                  flush_interval -1
                }
              '';
            });
      };
    };
}
