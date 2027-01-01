# agents-md option module
# Defines programs.agents-md option for generating AI agent configuration files
# Generates 8 config files:
#   - ~/.claude/CLAUDE.md
#   - ~/.codex/AGENTS.md
#   - ~/.factory/AGENTS.md
#   - ~/.gemini/GEMINI.md
#   - ~/.hermes/SOUL.md
#   - ~/.omp/agent/AGENTS.md
#   - ~/.config/crush/CRUSH.md
#   - ~/.config/opencode/AGENTS.md
# and, when ompSubagentRules is set, ~/.omp/agent/RULES.md, and, when
# ompPersonality is set, ~/.omp/agent/PERSONALITY.md
{ config, ... }:
let
  inherit (config.flake.lib) mdFormat;
in
{
  flake.modules.homeManager.agents-md =
    { lib, config, ... }:
    let
      cfg = config.programs.agents-md;

      # The fragment that says, where a surface lists it, that the file is
      # generated.
      composition = "core/010-context-composition";
      generatedLine = "This file is generated from the `agent-context-*` fragments of the vanixiets repository; an edit here is overwritten at the next home activation.\n";

      surface = lib.types.submodule (
        { name, config, ... }:
        {
          options = {
            budget = lib.mkOption {
              type = lib.types.ints.positive;
              description = "The most bytes the text may have.";
            };
            declaredAt = lib.mkOption {
              type = lib.types.str;
              description = "The file and line that declare the budget.";
            };
            cap = lib.mkOption {
              type = lib.types.nullOr (
                lib.types.submodule {
                  options = {
                    harness = lib.mkOption {
                      type = lib.types.str;
                      description = "The agent harness that truncates the file at this size limit.";
                    };
                    bytes = lib.mkOption {
                      type = lib.types.ints.positive;
                      description = "Number of bytes of the file that the harness reads.";
                    };
                  };
                }
              );
              default = null;
              description = "The known size limit at which an agent harness truncates the file, or null for none.";
            };
            fragments = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              description = "The fragments of the text, in order.";
            };
            text = lib.mkOption {
              type = lib.types.str;
              readOnly = true;
              description = "The composed text.";
            };
          };
          config.text = lib.concatStringsSep "\n" (
            lib.optional (!lib.elem composition config.fragments) generatedLine
            ++ map (
              f: cfg.fragments.${f} or (throw "agents-md: the ${name} surface lists ${f}, which is no fragment")
            ) config.fragments
          );
        }
      );

      # A warning rather than a failure, so that a text over its budget cannot
      # keep a host from being deployed; agent-context-budgets fails for it.
      overBudget =
        name: surface:
        let
          size = lib.stringLength surface.text;
          inherit (surface) budget cap declaredAt;
        in
        lib.optional (size > budget) (
          "agents-md: the text of the ${name} surface is ${toString size} bytes, over its budget of ${toString budget} bytes, declared at ${declaredAt}"
          + lib.optionalString (
            cap != null && size > cap.bytes
          ) "; ${cap.harness} reads ${toString cap.bytes} bytes of it and cuts the rest"
        );
    in
    {
      options.programs.agents-md = {
        enable = lib.mkEnableOption "AGENTS.md";

        profile = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          example = "antigravity";
          description = "The entry of flake.lib.agentContext.profiles whose fragment lists this home takes; null takes none.";
        };

        fragments = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          default = { };
          description = "The text of each instruction fragment, without frontmatter, by the name a surface lists it under.";
        };

        surfaces = lib.mkOption {
          type = lib.types.attrsOf surface;
          default = { };
          description = "The user-level context files, one per harness, and pi's `context`.";
        };

        ompSubagentRules = lib.mkOption {
          type = lib.types.nullOr mdFormat;
          default = null;
          description = ''
            Content of ~/.omp/agent/RULES.md, the user-level file omp's
            subagents receive; omp withholds every AGENTS.md from them. No
            file is written when null.
          '';
        };

        # omp takes an empty file for none and falls back to its preset with
        # a warning in its log.
        ompPersonality = lib.mkOption {
          type = lib.types.nullOr lib.types.nonEmptyStr;
          default = null;
          description = ''
            Content of ~/.omp/agent/PERSONALITY.md, which replaces the
            paragraph on tone in the system prompt of omp's top-level
            sessions. Subagents and `omp -p` get no such paragraph. No file
            is written when null, and omp then uses its own preset.
          '';
        };
      };

      config = lib.mkIf cfg.enable {
        warnings = lib.concatLists (lib.mapAttrsToList overBudget cfg.surfaces);

        # XDG config files
        xdg.configFile = {
          "crush/CRUSH.md".text = cfg.surfaces.crush.text;
          "opencode/AGENTS.md".text = cfg.surfaces.opencode.text;
        };

        # Home directory files
        home.file = {
          ".claude/CLAUDE.md".text = cfg.surfaces.claude.text;
          ".codex/AGENTS.md".text = cfg.surfaces.codex.text;
          ".factory/AGENTS.md".text = cfg.surfaces.droid.text;
          ".gemini/GEMINI.md".text = cfg.surfaces.gemini.text;
          ".hermes/SOUL.md".text = cfg.surfaces.hermes.text;
          ".omp/agent/AGENTS.md".text = cfg.surfaces.omp.text;
          ".omp/agent/RULES.md" = lib.mkIf (cfg.ompSubagentRules != null) {
            inherit (cfg.ompSubagentRules) text;
          };
          ".omp/agent/PERSONALITY.md" = lib.mkIf (cfg.ompPersonality != null) {
            text = cfg.ompPersonality;
          };
        };
      };
    };
}
