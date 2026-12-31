# nix-unit invariants for the agents-md home-manager module
# (modules/home/modules/agents-md.nix).
#
# The module's `config.enable = true` branch composes two filesets via
# module-system merging: home.file (6 paths) and xdg.configFile (2 paths),
# producing the documented eight AGENTS-style files for Claude Code, Codex,
# Droid, Gemini, Hermes, omp, Crush, and Opencode.
#
# Catches accidental rename or removal of any vendor's config file path
# during refactoring. A failure of that kind would silently drop a vendor's
# config without any other check noticing.
{ config, inputs, ... }:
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
        name = "agents-md";
        testFile = pkgs.writeText "agents-md.tests.nix" ''
          let
            lib = import ${inputs.nixpkgs}/lib;
            mdFormatType = (import ${../../lib/md-format.nix} { inherit lib; }).flake.lib.mdFormat;
            agentsMdSpec =
              (import ${./agents-md.nix} {
                config = { flake.lib.mdFormat = mdFormatType; };
              }).flake.modules.homeManager.agents-md;

            evalAgentsMd =
              userConfig:
              (lib.evalModules {
                modules = [
                  agentsMdSpec
                  (
                    { lib, ... }:
                    {
                      options.xdg.configFile = lib.mkOption {
                        type = lib.types.attrsOf lib.types.anything;
                        default = { };
                      };
                      options.warnings = lib.mkOption {
                        type = lib.types.listOf lib.types.str;
                        default = [ ];
                      };
                      options.home.file = lib.mkOption {
                        type = lib.types.attrsOf lib.types.anything;
                        default = { };
                      };
                    }
                  )
                  userConfig
                ];
              }).config;

            harnesses = [
              "claude"
              "codex"
              "crush"
              "droid"
              "gemini"
              "hermes"
              "omp"
              "opencode"
              "pi"
            ];
            composition = "core/010-context-composition";

            # Every harness with the surface `surface` gives for its name, over
            # two fragments and one per harness that holds its name.
            evalSurfaces =
              surface:
              evalAgentsMd {
                programs.agents-md = {
                  enable = true;
                  fragments = lib.genAttrs harnesses (name: name) // {
                    ''${composition} = "First\n";
                    "core/b" = "Second\n";
                  };
                  surfaces = lib.genAttrs harnesses (name: { declaredAt = "budgets.nix:7"; } // surface name);
                };
              };
            geminiText = surface: (evalSurfaces (_: surface)).programs.agents-md.surfaces.gemini.text;

            # The warnings when every surface has room but gemini, whose text
            # is 14 bytes, with `gemini` merged into it.
            warningsWith =
              gemini:
              (evalSurfaces (
                name:
                {
                  budget = 14;
                  fragments = [
                    composition
                    "core/b"
                  ];
                }
                // lib.optionalAttrs (name == "gemini") gemini
              )).warnings;
            overBudget = "agents-md: the text of the gemini surface is 14 bytes, over its budget of 13 bytes, declared at budgets.nix:7";

            enabled = evalSurfaces (name: {
              budget = 100;
              fragments = [
                composition
                name
              ];
            });

            disabled = evalAgentsMd {
              programs.agents-md.enable = false;
            };
          in
          {
            testEnabledRegistersSixHomeFiles = {
              expr = builtins.sort builtins.lessThan (builtins.attrNames enabled.home.file);
              expected = [
                ".claude/CLAUDE.md"
                ".codex/AGENTS.md"
                ".factory/AGENTS.md"
                ".gemini/GEMINI.md"
                ".hermes/SOUL.md"
                ".omp/agent/AGENTS.md"
              ];
            };

            testEnabledRegistersTwoXdgConfigFiles = {
              expr = builtins.sort builtins.lessThan (builtins.attrNames enabled.xdg.configFile);
              expected = [
                "crush/CRUSH.md"
                "opencode/AGENTS.md"
              ];
            };

            testPersonalityIsWrittenAsGiven = {
              expr =
                (evalAgentsMd {
                  programs.agents-md = {
                    enable = true;
                    surfaces = lib.genAttrs harnesses (_: {
                      budget = 100;
                      declaredAt = "budgets.nix:7";
                      fragments = [ ];
                    });
                    ompPersonality = "Tone\n";
                  };
                }).home.file.".omp/agent/PERSONALITY.md".text;
              expected = "Tone\n";
            };

            testBlankPersonalityFails = {
              expr =
                (evalAgentsMd {
                  programs.agents-md.ompPersonality = " \n";
                }).programs.agents-md.ompPersonality;
              expectedError.type = "ThrownError";
            };

            testDisabledRegistersNoFiles = {
              expr = (disabled.home.file == { }) && (disabled.xdg.configFile == { });
              expected = true;
            };

            testEachFileHoldsItsOwnSurface = {
              expr = builtins.mapAttrs (_: file: file.text) (enabled.home.file // enabled.xdg.configFile);
              expected = {
                ".claude/CLAUDE.md" = "First\n\nclaude";
                ".codex/AGENTS.md" = "First\n\ncodex";
                ".factory/AGENTS.md" = "First\n\ndroid";
                ".gemini/GEMINI.md" = "First\n\ngemini";
                ".hermes/SOUL.md" = "First\n\nhermes";
                ".omp/agent/AGENTS.md" = "First\n\nomp";
                "crush/CRUSH.md" = "First\n\ncrush";
                "opencode/AGENTS.md" = "First\n\nopencode";
              };
            };

            testTextOfExactlyItsBudget = {
              expr = warningsWith { };
              expected = [ ];
            };

            testTextOneByteOverItsBudgetWarns = {
              expr = warningsWith { budget = 13; };
              expected = [ overBudget ];
            };

            testWarningNamesTheHarnessThatCuts = {
              expr = warningsWith {
                budget = 13;
                cap = {
                  harness = "Fixture";
                  bytes = 12;
                };
              };
              expected = [ "''${overBudget}; Fixture reads 12 bytes of it and cuts the rest" ];
            };

            testWarningOmitsACapTheTextFits = {
              expr = warningsWith {
                budget = 13;
                cap = {
                  harness = "Fixture";
                  bytes = 14;
                };
              };
              expected = [ overBudget ];
            };

            testSurfaceWithoutABudget = {
              expr =
                (evalAgentsMd {
                  programs.agents-md = {
                    enable = true;
                    fragments.''${composition} = "First\n";
                    surfaces.two.fragments = [ composition ];
                  };
                }).warnings;
              expectedError.type = "ThrownError";
              expectedError.msg = "programs\\.agents-md\\.surfaces\\.two\\.budget";
            };

            testListWithoutTheCompositionFragment = {
              expr = geminiText {
                budget = 200;
                fragments = [ "core/b" ];
              };
              expected = "This file is generated from the `agent-context-*` fragments of the vanixiets repository; an edit here is overwritten at the next home activation.\n\nSecond\n";
            };

            testListNamingNoFragment = {
              expr =
                warningsWith {
                  fragments = [ "core/c" ];
                };
              expectedError.type = "ThrownError";
              expectedError.msg = "the gemini surface lists core/c, which is no fragment";
            };
          }
        '';
      };
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        eval-agents-md.class = "small";
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") { eval-agents-md = check; };
    };
}
