{
  flake.modules.homeManager.mac-defaults =
    {
      config,
      lib,
      flake,
      ...
    }:
    let
      cfg = config.vanixiets.raycastIgnore;
      own = flake.users.${flake.lib.accountOf config.home.username}.macDefaults;
    in
    {
      options.vanixiets.raycastIgnore = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = ''
            Whether to install ~/.rayignore, which keeps folders that builds
            and agents fill with files out of Raycast's file search: Raycast
            then neither lists what is in them nor re-indexes when it changes.
            Off by default, because it hides files from a search; a person
            turns it on for their own homes with
            flake.users.<account>.macDefaults.raycastIgnore.

            fseventsd still delivers the events for these folders to Raycast,
            which discards them. fseventsd's own ignore marker
            (vanixiets.nixStoreFsevents) covers whole volumes only, and
            Raycast's search folders cannot be declared here, because Raycast
            reads its defaults only at its first launch.

            The file is a link into the Nix store, so Raycast's "Exclude from
            Index" action cannot add to it for an item directly in the home
            folder; for anything deeper the action writes a .rayignore beside
            the item. A ~/.rayignore that is already there is moved to
            ~/.rayignore.before-home-manager.
          '';
        };
        patterns = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [
            "**/logs/*/*/*/*/*/"
            "node_modules/"
            "target/"
          ];
          description = ''
            The lines of ~/.rayignore, in .gitignore syntax and relative to the
            home folder; a pattern with only a trailing slash matches a folder
            of that name at any depth. Everything in a matching folder is
            hidden from Raycast's file search.

            The first default pattern matches folders five or more levels below
            a folder named logs, which today are the source trees of working
            copies kept there. Its cost is that a report kept that deep leaves
            the search too; one up to four folders deep stays findable.

            Hidden folders such as .git, .jj and .direnv need no
            pattern, because Raycast skips hidden files by default.
          '';
        };
      };

      config = lib.mkMerge [
        (lib.mkIf own.raycastIgnore { vanixiets.raycastIgnore.enable = lib.mkOverride 900 true; })
        (lib.mkIf cfg.enable { home.file.".rayignore".text = lib.concatLines cfg.patterns; })
      ];
    };
}
