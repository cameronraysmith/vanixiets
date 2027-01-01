# The organization's front page, inside the mesh only: `stage` shows the last
# build of the check site-homepage that nixbot found good on orbifold's main,
# `production` the build that `released` names. Both are sites of ./books.nix,
# so cinnabar's Caddy answers them on its mesh address, with certificates of
# the fleet's own root.
#
# What a public page needs, in this order, when `production` is opened:
# 1. This file's `exactRecords` and `production` site go, in a release that
#    every Mac has activated. A Mac that keeps the line in /etc/hosts shows the
#    page that was here, whatever the public DNS says.
# 2. Then the public record.
# Until then nothing may send Strict-Transport-Security for the name: a device
# without the fleet's root could not pass its warning.
{ config, ... }:
let
  inherit (config.flake.lib)
    books
    fleet
    homepage
    hosts
    ;
in
{
  flake.lib.homepage = {
    check = "site-homepage";
    stage = fleet.siteDomain;
    production = "scientistexperience.net";
    # The builds that the stage has shown last, each under its SHA-256.
    builds = "/nix/var/nix/gcroots/homepage";
    # What a release changes, once the stage has shown the build: the SHA-256 of
    # the build's store path, which `chosen-build name` says on magnetite. Null
    # until there is a first build.
    released = null;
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

        systemd.services.homepage-builds = {
          description = "Keep the builds of ${homepage.stage} for ${homepage.production}";
          startAt = "*:0/5";
          restartIfChanged = false;
          serviceConfig = {
            Type = "oneshot";
            TimeoutStartSec = 60;
            PrivateNetwork = true;
            ProtectHome = true;
            ProtectSystem = "strict";
            ReadWritePaths = [ (dirOf homepage.builds) ];
          };
          # The released build comes last, because the ten that ran last stay.
          script = ''
            if [ -e ${stageLink} ]; then ${keep} ${stageLink}; fi
          ''
          + lib.optionalString (released != null) ''
            if [ -e ${releasedLink} ]; then ${keep} ${releasedLink}; fi
          '';
        };
      };
    };
}
