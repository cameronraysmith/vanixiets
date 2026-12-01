# The zenBrowserObligations judge (home/zen-browser/obligations.nix) accepts
# a Linux and a Mac fixture whose one attached person, raquel with an empty
# Zen record, takes the aspect through flake.attachmentFieldParts, and a pair
# whose overrides change a baseline pref; it finds exactly one problem, of its
# own kind, in each mutant. Each fixture is a standalone home, evaluated and
# never built, beside the host facts the judge reads; the mutants change the
# home through a module of their own, or through the pair's overrides where
# the clause concerns what a pair may not change either.
{
  self,
  inputs,
  lib,
  ...
}:
{
  perSystem =
    { pkgs, system, ... }:
    let
      o = self.lib.zenBrowserObligations;

      attachment =
        overrides:
        (lib.evalModules {
          modules = [
            {
              options.zenBrowser = lib.mkOption { type = lib.types.raw; };
              options.overrides = lib.mkOption {
                type = lib.types.deferredModule;
                default = { };
              };
            }
            {
              _file = "pair";
              zenBrowser.profilePath = "p";
              inherit overrides;
            }
          ];
        }).config;

      fixture =
        {
          isDarwin ? false,
          aspect ? true,
          overrides ? { },
          own ? { },
        }:
        let
          pair = attachment overrides;
          hostSystem = if isDarwin then "aarch64-darwin" else "x86_64-linux";
          home =
            (inputs.home-manager.lib.homeManagerConfiguration {
              pkgs = import inputs.nixpkgs {
                system = hostSystem;
                overlays = [ self.overlays.default ];
              };
              modules = lib.optionals aspect (self.attachmentFieldParts.zenBrowser pair.zenBrowser) ++ [
                {
                  _file = "fixture";
                  home = {
                    username = "raquel";
                    homeDirectory = if isDarwin then "/Users/raquel" else "/home/raquel";
                    stateVersion = "23.11";
                  };
                  _module.args.flake = self.lib.homeFlake;
                }
                pair.overrides
                {
                  _file = "mutant";
                  imports = [ own ];
                }
              ];
            }).config;
        in
        {
          nixpkgs.hostPlatform.isDarwin = isDarwin;
          home-manager-integration.attachments.raquel = pair;
          home-manager.users.raquel = home;
        };

      cases = {
        cleanLinux = {
          host = fixture { };
          problems = 0;
        };
        cleanMac = {
          host = fixture { isDarwin = true; };
          problems = 0;
        };
        pairOverride = {
          host = fixture { overrides.programs.zen-browser.profiles.default.settings."network.trr.mode" = 2; };
          problems = 0;
        };
        homeWithoutAspect = {
          host = fixture { aspect = false; };
          problems = 1;
          says = "the home does not import zen-browser";
        };
        addonMissing = {
          host = fixture { own.programs.zen-browser.policies.ExtensionSettings = lib.mkForce { }; };
          problems = 1;
          says = "is missing from policies.ExtensionSettings";
        };
        prefDecidedElsewhere = {
          host = fixture { own.programs.zen-browser.profiles.default.settings."network.trr.mode" = 2; };
          problems = 1;
          says = "baseline pref network.trr.mode is decided by neither";
        };
        prefDecidedByWrappedSet = {
          host = fixture {
            own.programs.zen-browser.profiles.default.settings = lib.mkIf true { "network.trr.mode" = 2; };
          };
          problems = 1;
          says = "baseline pref network.trr.mode is decided by neither";
        };
        prefsDecidedByForcedSet = {
          host = fixture {
            own.programs.zen-browser.profiles.default.settings = lib.mkForce { "network.trr.mode" = 2; };
          };
          problems = 1;
          says = "is decided by neither the baseline";
        };
        updaterPolicyOn = {
          host = fixture { own.programs.zen-browser.policies.DisableAppUpdate = lib.mkForce false; };
          problems = 1;
          says = "policies.DisableAppUpdate is not true";
        };
        updaterPrefOnMac = {
          host = fixture {
            isDarwin = true;
            overrides.programs.zen-browser.profiles.default.settings."app.update.auto" = true;
          };
          problems = 1;
          says = "app.update.auto is not false on a Mac";
        };
        packageOnMac = {
          host = fixture {
            isDarwin = true;
            own =
              { pkgs, ... }:
              {
                programs.zen-browser.package = lib.mkForce pkgs.firefox;
              };
          };
          problems = 1;
          says = "installs a Zen package on a Mac";
        };
        profilesIniOnMac = {
          host = fixture {
            isDarwin = true;
            own =
              { config, ... }:
              {
                home.file."${config.programs.zen-browser.configPath}/profiles.ini".enable = lib.mkOverride 10 true;
              };
          };
          problems = 1;
          says = "writes profiles.ini on a Mac";
        };
        otherPackageOnLinux = {
          host = fixture {
            own =
              { pkgs, ... }:
              {
                programs.zen-browser.package = lib.mkForce pkgs.firefox;
              };
          };
          problems = 1;
          says = "Zen package is not zen-beta";
        };
        otherProfilePath = {
          host = fixture { own.programs.zen-browser.profiles.default.path = lib.mkForce "elsewhere"; };
          problems = 1;
          says = "not the attachment's profilePath";
        };
        refusedPref = {
          host = fixture {
            overrides.programs.zen-browser.profiles.default.settings."services.sync.username" = "x";
          };
          problems = 1;
          says = "is an identity, sync or credential pref";
        };
      };
      messagesOf = case: o.failures "fixture" case.host;
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      # nixbot: 0 runs, too few to class
      testSizes.checks.zen-browser-obligations = {
        class = "medium";
        measured = false;
      };
      checks.zen-browser-obligations = self.lib.mkJudgeCheck pkgs {
        name = "zen-browser-obligations";
        judge = messagesOf;
        inherit cases;
        assertions = lib.mapAttrsToList (case: c: {
          assertion = lib.all (lib.hasInfix c.says) (messagesOf c);
          message = "${case}: expected only messages saying `${c.says}`, the judge gave ${builtins.toJSON (messagesOf c)}";
        }) (lib.filterAttrs (_: c: c ? says) cases);
      };
    };
}
