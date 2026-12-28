# The Zen browser aspect: the fleet baseline at lib.mkDefault, the person's
# choices (flake.users.<account>.zenBrowser) at mkOverride 900, the pair's
# overrides above both. A home takes it through its attachment's zenBrowser
# field. On darwin the zen cask is the application and Zen selects its
# profile through installs.ini, so the home installs none, leaves
# profiles.ini to Zen and refuses a profile Zen does not open. On Linux the
# flake's wrapped zen-beta and home-manager's profiles.ini select the profile.
{
  config,
  inputs,
  lib,
  ...
}:
let
  installed = slug: {
    install_url = "https://addons.mozilla.org/firefox/downloads/latest/${slug}/latest.xpi";
    # normal_installed installs once and leaves the add-on removable and its
    # storage untouched.
    installation_mode = "normal_installed";
  };

  baseline = {
    settings = {
      # Bitwarden is the fleet's password manager.
      "signon.rememberSignons" = false;
      "extensions.formautofill.addresses.enabled" = false;
      "extensions.formautofill.creditCards.enabled" = false;
      # Fleet names resolve only through the host resolver, which DNS over
      # HTTPS bypasses.
      "network.trr.mode" = 5;
      "doh-rollout.disable-heuristics" = true;
      # A person's userChrome applies only with this on.
      "toolkit.legacyUserProfileCustomizations.stylesheets" = true;
      # Closing a tab selects its neighbour in the list. Zen keeps a tab's
      # opener for the tab's whole life, so selectOwnerOnClose can jump back to
      # an opener anywhere in the list, not only right after the tab opened.
      "zen.tabs.select-recently-used-on-close" = false;
      "browser.tabs.selectOwnerOnClose" = false;
    };
    # Keeps the in-app updater off even when Zen ignores the user-level
    # policies; the cask changes version only through
    # `just host upgrade-cask zen`.
    darwinSettings."app.update.auto" = false;
    policies = {
      DisableTelemetry = true;
      DisableAppUpdate = true;
      ExtensionSettings = lib.mapAttrs (_: installed) {
        "{446900e4-71c2-419f-a6a7-df9c091e268b}" = "bitwarden-password-manager";
        "uBlock0@raymondhill.net" = "ublock-origin";
        "{b5267224-4e4f-4f5c-bd35-3b1a79bef84a}" = "foxy-calculator";
        "firefox-production@paperpile.com" = "paperpile-addon";
        "jid0-adyhmvsP91nUO8pRv0Mn2VKeB84@jetpack" = "raindropio";
        "addon@darkreader.org" = "darkreader";
        "{DDC359D1-844A-42a7-9AA1-88A850A938A8}" = "downthemall";
      };
    };
  };

  # A person's record as values of the vendored module's options. Search,
  # containers, spaces, shortcuts and userChrome are written only when the
  # person declares them, so an adopter's own engines and containers stay.
  profile =
    person:
    let
      s = person.search;
      declaresSearch = s.default != null || s.aliases != { } || s.hidden != [ ] || s.engines != { };
      engines = lib.foldl' lib.recursiveUpdate { } [
        (lib.mapAttrs (_: alias: { metaData.alias = alias; }) s.aliases)
        (lib.genAttrs s.hidden (_: {
          metaData.hidden = true;
        }))
        (lib.mapAttrs (
          _: e:
          {
            inherit (e) name;
            urls = [ { template = e.url; } ];
          }
          // lib.optionalAttrs (e.alias != null) { definedAliases = [ e.alias ]; }
        ) s.engines)
      ];
    in
    {
      settings =
        person.settings
        // lib.optionalAttrs (person.homepage != null) {
          "browser.startup.homepage" = person.homepage;
          "browser.startup.page" = 1;
        };
      search = lib.optionalAttrs declaresSearch (
        {
          force = true;
          inherit engines;
        }
        // lib.optionalAttrs (s.default != null) { inherit (s) default; }
      );
      inherit (person) containers spaces userChrome;
      containersForce = false;
      spacesForce = false;
      keyboardShortcuts = map (k: {
        inherit (k) id key disabled;
        modifiers = lib.genAttrs k.modifiers (_: true);
      }) person.keyboardShortcuts;
      extensionSettings = lib.mapAttrs (_: installed) person.extensions;
    };

  # The baseline and person layers as two definitions of
  # programs.zen-browser, priorities applied per key so that attribute sets
  # merge across layers.
  layers =
    { isDarwin, person }:
    let
      p = profile person;
      over = lib.mkOverride 900;
    in
    [
      {
        policies =
          lib.mapAttrs (_: lib.mkDefault) (removeAttrs baseline.policies [ "ExtensionSettings" ])
          // {
            ExtensionSettings = lib.mapAttrs (_: lib.mkDefault) baseline.policies.ExtensionSettings;
          };
        profiles.default.settings = lib.mapAttrs (_: lib.mkDefault) (
          baseline.settings // lib.optionalAttrs isDarwin baseline.darwinSettings
        );
      }
      {
        policies.ExtensionSettings = lib.mapAttrs (_: over) p.extensionSettings;
        profiles.default = {
          settings = lib.mapAttrs (_: over) p.settings;
          search = lib.mapAttrs (n: v: if n == "engines" then lib.mapAttrs (_: over) v else over v) p.search;
          containers = lib.mapAttrs (_: over) p.containers;
          spaces = lib.mapAttrs (_: over) p.spaces;
          containersForce = over p.containersForce;
          spacesForce = over p.spacesForce;
          keyboardShortcuts = over p.keyboardShortcuts;
          userChrome = over p.userChrome;
        };
      }
    ];
in
{
  flake.lib = {
    zenBrowserBaseline = baseline;
    zenBrowserProfile = profile;
    zenBrowserLayers = layers;
  };

  flake.attachmentFieldParts.zenBrowser = v: [
    config.flake.modules.homeManager.zen-browser
    { programs.zen-browser.profiles.default.path = v.profilePath; }
  ];

  flake.modules.homeManager.zen-browser =
    {
      config,
      options,
      lib,
      pkgs,
      flake,
      ...
    }:
    let
      isDarwin = pkgs.stdenv.hostPlatform.isDarwin;
      cfg = config.programs.zen-browser;
      person = flake.users.${flake.lib.accountOf config.home.username}.zenBrowser;
    in
    {
      imports = [ inputs.zen-browser.homeModules.beta ];

      options.vanixiets.zenBrowser = lib.mkOption {
        type = lib.types.raw;
        readOnly = true;
        internal = true;
        description = "Marks a home that imports zen-browser and carries the definitions of its profile's settings, with their files; the zenBrowserObligations judge reads it.";
      };

      config = {
        vanixiets.zenBrowser.settingsDefinitions =
          options.programs.zen-browser.profiles.valueMeta.attrs.default.configuration.options.settings.definitionsWithLocations;

        # The Latin Modern families the person's font.name.* prefs name: the
        # Math face is its own package.
        home.packages =
          let
            faces = lib.filter lib.isString (
              lib.attrValues (lib.filterAttrs (n: _: lib.hasPrefix "font.name." n) cfg.profiles.default.settings)
            );
          in
          lib.optional (lib.any (
            f: lib.hasPrefix "Latin Modern" f && f != "Latin Modern Math"
          ) faces) pkgs.lmodern
          ++ lib.optional (lib.elem "Latin Modern Math" faces) pkgs.lmmath;

        programs.zen-browser = lib.mkMerge (
          [
            {
              enable = true;
              package = lib.mkIf isDarwin null;
              profiles.default = {
                id = 0;
                isDefault = true;
                name = "Default Profile";
              };
            }
          ]
          ++ layers { inherit isDarwin person; }
        );

        home.file = lib.mkIf isDarwin {
          "${cfg.configPath}/profiles.ini".enable = lib.mkForce false;
        };

        # Before checkLinkTargets, so a profile Zen does not open stops the
        # activation before any link is written.
        home.activation.zenProfileGuard = lib.mkIf isDarwin (
          lib.hm.dag.entryBefore [ "checkLinkTargets" ] ''
            ${lib.getExe pkgs.zen-profile-guard} ${lib.escapeShellArg cfg.configPath} ${lib.escapeShellArg cfg.profiles.default.path}
          ''
        );
      };
    };
}
