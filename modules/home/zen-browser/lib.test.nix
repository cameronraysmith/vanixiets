# checks.x86_64-linux.eval-zen-browser-lib: nix-unit tests of the person
# record's types and apply (person.nix) and of flake.lib.zenBrowserLayers
# (default.nix), folded with a pair's overrides over stub options in the
# shape of the vendored module's: an empty person yields only the baseline,
# each layer beats the one below, search, homepage and add-ons are written
# only when declared, and malformed records fail evaluation.
{ config, ... }:
{
  perSystem =
    {
      pkgs,
      lib,
      system,
      ...
    }:
    let
      check = config.flake.lib.mkEvalCheck pkgs {
        name = "zen-browser-lib";
        testFile = pkgs.writeText "zen-browser-lib.tests.nix" ''
          let
            lib = import ${pkgs.path}/lib;
            inherit (lib) mkOption types;

            zen =
              (import ${./default.nix} {
                inherit lib;
                config = { };
                inputs = { };
              }).flake.lib;

            usersOption = (import ${./person.nix} { inherit lib; }).options.flake.users;

            users =
              (lib.evalModules {
                modules = [
                  { options.users = usersOption; }
                  {
                    users = {
                      empty = { };
                      trr.zenBrowser.settings."network.trr.mode" = 2;
                      engine.zenBrowser.search.engines.x = {
                        name = "X";
                        url = "https://x.example/?q={searchTerms}";
                        alias = "x";
                      };
                      alias.zenBrowser.search.aliases.google = "g";
                      home.zenBrowser.homepage = "https://start.example/";
                      addon.zenBrowser.extensions."{a4c4eda4-fb84-4a84-b4a1-f7c1cbf2a1ad}" = "refined-github-";
                      badId.zenBrowser.extensions."not an id" = "x";
                      badPref.zenBrowser.settings."services.sync.username" = "x";
                      badSpace.zenBrowser.spaces.main.id = "main";
                      badColour.zenBrowser.containers.c = {
                        id = 5;
                        color = "grey";
                        icon = "circle";
                      };
                    };
                  }
                ];
              }).config.users;

            stub = {
              options.programs.zen-browser = {
                policies = mkOption {
                  type = types.attrsOf types.anything;
                  default = { };
                };
                profiles = mkOption {
                  type = types.attrsOf (
                    types.submodule {
                      options = {
                        settings = mkOption {
                          type = types.attrsOf types.anything;
                          default = { };
                        };
                        search = mkOption {
                          type = types.attrsOf types.anything;
                          default = { };
                        };
                        containers = mkOption {
                          type = types.attrsOf types.anything;
                          default = { };
                        };
                        spaces = mkOption {
                          type = types.attrsOf types.anything;
                          default = { };
                        };
                        containersForce = mkOption {
                          type = types.bool;
                          default = false;
                        };
                        spacesForce = mkOption {
                          type = types.bool;
                          default = false;
                        };
                        keyboardShortcuts = mkOption {
                          type = types.listOf types.anything;
                          default = [ ];
                        };
                        userChrome = mkOption {
                          type = types.lines;
                          default = "";
                        };
                      };
                    }
                  );
                  default = { };
                };
              };
            };

            home =
              {
                person,
                isDarwin ? false,
                pair ? { },
              }:
              (lib.evalModules {
                modules = [
                  stub
                  { programs.zen-browser = lib.mkMerge (zen.zenBrowserLayers { inherit isDarwin person; }); }
                  pair
                ];
              }).config.programs.zen-browser;

            empty = home { person = users.empty.zenBrowser; };
            evaluates = v: (builtins.tryEval (builtins.deepSeq v v)).success;
          in
          {
            testEmptyPersonYieldsTheBaselineSettings = {
              expr = empty.profiles.default.settings;
              expected = zen.zenBrowserBaseline.settings;
            };

            testEmptyPersonYieldsTheBaselinePolicies = {
              expr = empty.policies;
              expected = zen.zenBrowserBaseline.policies;
            };

            testEmptyPersonWritesNoSearchContainersSpacesOrShortcuts = {
              expr = {
                inherit (empty.profiles.default)
                  search
                  containers
                  spaces
                  keyboardShortcuts
                  userChrome
                  ;
              };
              expected = {
                search = { };
                containers = { };
                spaces = { };
                keyboardShortcuts = [ ];
                userChrome = "";
              };
            };

            testDarwinBaselineTurnsTheUpdaterOff = {
              expr =
                (home {
                  person = users.empty.zenBrowser;
                  isDarwin = true;
                }).profiles.default.settings."app.update.auto";
              expected = false;
            };

            testLinuxBaselineLeavesTheUpdaterPrefUnset = {
              expr = empty.profiles.default.settings ? "app.update.auto";
              expected = false;
            };

            testPersonBeatsBaseline = {
              expr = (home { person = users.trr.zenBrowser; }).profiles.default.settings."network.trr.mode";
              expected = 2;
            };

            testPairBeatsPerson = {
              expr =
                (home {
                  person = users.trr.zenBrowser;
                  pair.programs.zen-browser.profiles.default.settings."network.trr.mode" = 3;
                }).profiles.default.settings."network.trr.mode";
              expected = 3;
            };

            testPersonWithoutTheSettingKeepsBaseline = {
              expr = empty.profiles.default.settings."network.trr.mode";
              expected = 5;
            };

            testDeclaredEngineForcesSearch = {
              expr = (home { person = users.engine.zenBrowser; }).profiles.default.search;
              expected = {
                force = true;
                engines.x = {
                  name = "X";
                  urls = [ { template = "https://x.example/?q={searchTerms}"; } ];
                  definedAliases = [ "x" ];
                };
              };
            };

            testDeclaredAliasForcesSearch = {
              expr = (home { person = users.alias.zenBrowser; }).profiles.default.search;
              expected = {
                force = true;
                engines.google.metaData.alias = "g";
              };
            };

            testHomepageSetsStartPage = {
              expr = lib.getAttrs [ "browser.startup.homepage" "browser.startup.page" ] (
                home { person = users.home.zenBrowser; }
              ).profiles.default.settings;
              expected = {
                "browser.startup.homepage" = "https://start.example/";
                "browser.startup.page" = 1;
              };
            };

            testPersonAddonJoinsTheBaseline = {
              expr = lib.attrNames (home { person = users.addon.zenBrowser; }).policies.ExtensionSettings;
              expected = lib.sort (a: b: a < b) (
                lib.attrNames zen.zenBrowserBaseline.policies.ExtensionSettings
                ++ [ "{a4c4eda4-fb84-4a84-b4a1-f7c1cbf2a1ad}" ]
              );
            };

            testMalformedAddonIdFails = {
              expr = evaluates users.badId.zenBrowser;
              expected = false;
            };

            testSyncPrefFails = {
              expr = evaluates users.badPref.zenBrowser;
              expected = false;
            };

            testNonUuidSpaceIdFails = {
              expr = evaluates users.badSpace.zenBrowser;
              expected = false;
            };

            testUnknownContainerColourFails = {
              expr = evaluates users.badColour.zenBrowser;
              expected = false;
            };

            testWellFormedRecordEvaluates = {
              expr = evaluates users.addon.zenBrowser;
              expected = true;
            };
          }
        '';
      };
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        # nixbot: 0 runs, too few to class
        eval-zen-browser-lib = {
          class = "medium";
          measured = false;
        };
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") { eval-zen-browser-lib = check; };
    };
}
