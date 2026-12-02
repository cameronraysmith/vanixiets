# The testAccounts judge (darwin/test-accounts.nix) accepts a fixture Mac
# that takes the test-accounts aspect with stibnite's registry records and the
# casks and Mac App Store apps of runner's Dock, judged under the name
# stibnite, and finds exactly one problem, of its own clause, in each mutant.
# The fixtures are nix-darwin configurations evaluated, never built.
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
      o = self.lib.testAccountObligations;
      records = self.lib.hosts.stibnite.testAccounts;
      providers = map (app: self.lib.macApplications.${app}.provider) (self.lib.dockAppsOf "runner");
      dockCasks = lib.concatMap (p: lib.optional (p ? cask) p.cask) providers;
      # The judge reads only the names; the id is a placeholder.
      dockMasApps = lib.listToAttrs (
        lib.concatMap (p: lib.optional (p ? mas) (lib.nameValuePair p.mas 1)) providers
      );
      fixture =
        host:
        (inputs.nix-darwin.lib.darwinSystem {
          modules = [
            inputs.home-manager.darwinModules.home-manager
            self.modules.darwin.home-manager-integration
            self.modules.darwin.test-accounts
            {
              nixpkgs.hostPlatform = "aarch64-darwin";
              system.stateVersion = 6;
              networking.hostName = "fixture";
              system.primaryUser = "admin";
              users.users.admin.uid = 501;
              test-accounts.records = records;
              homebrew.casks = lib.mkDefault dockCasks;
              homebrew.masApps = dockMasApps;
            }
            host
          ];
        }).config;
      cases = {
        accepted = {
          host = fixture { };
          problems = 0;
        };
        recordsOutsideRegistry = {
          host = fixture { test-accounts.records = lib.mkForce { runner.uid = 503; }; };
          problems = 1;
          says = "differs from flake.fleet.hosts.stibnite.testAccounts";
        };
        uidShared = {
          host = fixture { users.users.other.uid = 502; };
          problems = 1;
          says = "other also has uid 502";
        };
        attached = {
          host = fixture {
            home-manager.users.runner = {
              home.stateVersion = "23.11";
              _module.args.flake = self.lib.homeFlake;
            };
          };
          problems = 1;
          says = "is under the home-manager integration: home-manager.users.runner";
        };
        staffTrusted = {
          host = fixture { nix.settings.trusted-users = [ "@staff" ]; };
          problems = 1;
          says = "keeps authority: nix.settings trusts @staff";
        };
        extraTrusted = {
          host = fixture { nix.settings.extra-trusted-users = [ "runner" ]; };
          problems = 1;
          says = "keeps authority: nix.settings trusts runner";
        };
        everyoneTrusted = {
          host = fixture { nix.settings.trusted-users = [ "@everyone" ]; };
          problems = 1;
          says = "keeps authority: nix.settings trusts @everyone";
        };
        dockCaskMissing = {
          host = fixture { homebrew.casks = lib.tail dockCasks; };
          problems = 1;
          says = "which this Mac does not install";
        };
      };
      messagesOf = case: o.failures "stibnite" case.host;
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      # nixbot: 0 runs, too few to class
      testSizes.checks.test-account-obligations = {
        class = "medium";
        measured = false;
      };
      checks.test-account-obligations = self.lib.mkJudgeCheck pkgs {
        name = "test-account-obligations";
        judge = messagesOf;
        inherit cases;
        assertions = lib.mapAttrsToList (case: c: {
          assertion = lib.all (lib.hasInfix c.says) (messagesOf c);
          message = "${case}: expected only messages saying `${c.says}`, the judge gave ${builtins.toJSON (messagesOf c)}";
        }) (lib.filterAttrs (_: c: c ? says) cases);
      };
    };
}
