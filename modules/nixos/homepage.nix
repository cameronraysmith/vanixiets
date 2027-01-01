# The organization's front page, inside the mesh only: `stage` shows the last
# build of the check site-homepage that nixbot found good on orbifold's main,
# `production` the build that `released` names. Both are sites of ./books.nix,
# so cinnabar's Caddy answers them on its mesh address, with certificates of
# the fleet's own root.
#
# What a public page needs, in this order, when `production` is opened:
# 1. `exactRecords` and the `production` site go from this file, and the name
#    from `serverAliases` in ./books.nix, in a release that every Mac has
#    activated. A Mac that keeps the line in /etc/hosts shows the page that was
#    here, whatever the public DNS says. With them goes the name from
#    `homepageSites` in ./web-reach-probe.nix, which accepts the fleet's root
#    alone and would report the public page as away.
# 2. Then the public record. Were it there before, a phone in the mesh would get
#    the public page by IPv4 and this one by IPv6, because the name servers pass
#    the A question on.
# 3. The page of all sites and its documentation still call the address internal.
# The public page needs a Content-Security-Policy that allows its own files only,
# as it has here: for a browser it belongs to the same site as the sign-in server
# and every other name below the domain. Its sentence that no visit is recorded
# holds for these two servers, not for another host.
#
# As long as the page is here, nothing may send Strict-Transport-Security for the
# name: a device without the fleet's root could not pass its warning.
{ config, ... }:
let
  inherit (config.flake.lib)
    books
    fleet
    homepage
    hosts
    stages
    ;
in
{
  flake.lib.homepage = {
    check = "site-homepage";
    # What cinnabar's probe asks for every minute (./web-reach-probe.nix).
    visit = {
      path = "/";
      text = "<title>SciExp";
    };
    stage = fleet.siteDomain;
    production = "scientistexperience.net";
    # The builds that the stage has shown last, each under its SHA-256.
    builds = "/nix/var/nix/gcroots/homepage";
    # What a release changes, once the stage has shown the build: the SHA-256 of
    # the build's store path, which `chosen-build name` says on magnetite. With
    # null, or a build that magnetite has not kept, the address answers 404;
    # homepage-builds fails then, unless it is null.
    released = "8d9f60debd4e6a492f90b06f91106eb3efb491b92f8cc23492ed5005caaf259d";
  };

  # A public domain whose bare name alone leads into the mesh. Mail and every
  # name below it stay with the public DNS, so it is no `mesh` service of
  # flake.fleet.webServices: those take all names below theirs.
  flake.lib.exactRecords = [
    {
      name = homepage.production;
      inherit (hosts.${fleet.siteHost}) address;
    }
  ];

  flake.modules.nixos.homepage =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (config.vanixiets.homepage) released;
      stageLink = "${books.roots}/checks.x86_64-linux.${homepage.check}";
      releasedLink = "${homepage.builds}/${released}";
      # The page says that no visit is recorded.
      site = {
        inherit (homepage) check;
        logged = false;
      };
      keep = "${lib.getExe pkgs.chosen-build} keep ${homepage.builds}";
    in
    {
      options.vanixiets.homepage.released = lib.mkOption {
        type = lib.types.nullOr (lib.types.strMatching "[0-9a-f]{64}");
        default = homepage.released;
        description = "The build that ${homepage.production} shows, by the SHA-256 of its store path, which `chosen-build name ${stageLink}` says; null for none.";
      };

      config = {
        vanixiets.books.sites = {
          ${homepage.stage} = site // {
            root = stageLink;
          };
        }
        // lib.optionalAttrs (released != null) {
          ${homepage.production} = site // {
            root = releasedLink;
          };
        };

        # Also as soon as a release brings this timer, so that `production`
        # answers at once if the stage shows the released build.
        systemd.timers.homepage-builds.timerConfig = {
          OnActiveSec = "10s";
          AccuracySec = "1s";
        };
        # nginx follows a link here by its name and may not list them; the
        # garbage collector lists them as root.
        systemd.tmpfiles.settings.homepage-builds.${homepage.builds}.d = {
          user = "homepage-builds";
          group = "homepage-builds";
          mode = "0711";
        };
        users.users.homepage-builds = {
          isSystemUser = true;
          group = "homepage-builds";
        };
        users.groups.homepage-builds = { };
        systemd.services.homepage-builds = {
          description = "Keep the builds of ${homepage.stage} for ${homepage.production}";
          startAt = "*:0/5 UTC";
          restartIfChanged = false;
          serviceConfig = stages.hardening // {
            Type = "oneshot";
            TimeoutStartSec = 60;
            User = "homepage-builds";
            Group = "homepage-builds";
            # Not PrivateNetwork: the hook that posts RESOLVED would lose its
            # network, too.
            RestrictAddressFamilies = "none";
            ReadWritePaths = [ homepage.builds ];
          };
          # The released build comes last, because the ten that ran last stay.
          # Without it `production` answers 404, which nothing else here reports.
          script = ''
            if [ -e ${stageLink} ]; then ${keep} ${stageLink}; fi
          ''
          + lib.optionalString (released != null) ''
            if ! [ -e ${releasedLink} ]; then
              echo "the released build ${released} is not kept, so ${homepage.production} answers 404" >&2
              exit 1
            fi
            ${keep} ${releasedLink}
          '';
        };
      };
    };
}
