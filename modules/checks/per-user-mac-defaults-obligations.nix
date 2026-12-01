# The perUserMacDefaults judge (home/mac-defaults/obligation.nix) accepts a
# fixture Mac whose one attached person, raquel with the default Dock, takes
# mac-defaults and her Dock's casks, and finds exactly one problem, of its own
# kind, in each mutant. The fixtures are nix-darwin configurations evaluated,
# never built, each with a minimal home in place of the integration's.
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
      o = self.lib.perUserMacDefaultsObligations;
      fixture =
        {
          dockApps ? true,
          homeImports ? [ self.modules.homeManager.mac-defaults ],
          host ? { },
          overrides ? { },
        }:
        (inputs.nix-darwin.lib.darwinSystem {
          modules = [
            inputs.home-manager.darwinModules.home-manager
            self.modules.darwin.base-homebrew
            self.modules.darwin.base-package-order
            self.modules.darwin.base-system-defaults
            {
              options.home-manager-integration.attachments = lib.mkOption { type = lib.types.raw; };
              config = {
                nixpkgs.hostPlatform = "aarch64-darwin";
                system.stateVersion = 6;
                networking.hostName = "fixture";
                system.primaryUser = "raquel";
                users.users.raquel.home = "/Users/raquel";
                home-manager-integration.attachments.raquel = { };
                home-manager.users.raquel = {
                  imports = homeImports ++ [ overrides ];
                  home.stateVersion = "23.11";
                  _module.args.flake = self.lib.homeFlake;
                };
              };
            }
            host
          ]
          ++ lib.optional dockApps self.modules.darwin.base-mac-dock-apps;
        }).config;
      cases = {
        accepted = {
          host = fixture { };
          problems = 0;
        };
        systemDefaultsSet = {
          host = fixture { host.system.defaults.dock.autohide = true; };
          problems = 1;
          says = "system.defaults.dock.autohide is set";
        };
        iCalSet = {
          host = fixture { host.system.defaults.iCal."first day of week" = "Monday"; };
          problems = 1;
          says = "system.activationScripts.userDefaults writes per-account preferences";
        };
        homeWithoutAspect = {
          host = fixture { homeImports = [ ]; };
          problems = 1;
          says = "raquel's home does not import mac-defaults";
        };
        tileOutsideTable = {
          host = fixture {
            overrides.targets.darwin.defaults."com.apple.dock".persistent-apps = [
              "/Applications/Unlisted.app"
            ];
          };
          problems = 1;
          says = "/Applications/Unlisted.app, which is not in flake.lib.macApplications";
        };
        caskNotInstalled = {
          host = fixture { dockApps = false; };
          problems = 1;
          says = "google-chrome, whose cask google-chrome this Mac does not install";
        };
        currentHostOutsideException = {
          host = fixture {
            overrides.targets.darwin.currentHostDefaults."com.apple.controlcenter".BatteryShowPercentage = true;
          };
          problems = 1;
          says = "writes current-host key com.apple.controlcenter BatteryShowPercentage";
        };
      };
      messagesOf = case: o.failures "fixture" case.host;
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      # nixbot: 0 runs, too few to class
      testSizes.checks.per-user-mac-defaults-obligations = {
        class = "medium";
        measured = false;
      };
      checks.per-user-mac-defaults-obligations = self.lib.mkJudgeCheck pkgs {
        name = "per-user-mac-defaults-obligations";
        judge = messagesOf;
        inherit cases;
        assertions = lib.mapAttrsToList (case: c: {
          assertion = lib.all (lib.hasInfix c.says) (messagesOf c);
          message = "${case}: expected only messages saying `${c.says}`, the judge gave ${builtins.toJSON (messagesOf c)}";
        }) (lib.filterAttrs (_: c: c ? says) cases);
      };
    };
}
