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
# and, when ompSubagentRules is set, ~/.omp/agent/RULES.md
{ config, ... }:
let
  inherit (config.flake.lib) mdFormat;
in
{
  flake.modules.homeManager.agents-md =
    { lib, config, ... }:
    let
      cfg = config.programs.agents-md;
    in
    {
      options.programs.agents-md = {
        enable = lib.mkEnableOption "AGENTS.md";

        settings = lib.mkOption {
          type = mdFormat;
          default = { };
          description = "Markdown content with frontmatter for AI agent configuration files";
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
      };

      config = lib.mkIf cfg.enable {
        # XDG config files
        xdg.configFile = {
          "crush/CRUSH.md".text = cfg.settings.text;
          "opencode/AGENTS.md".text = cfg.settings.text;
        };

        # Home directory files
        home.file = {
          ".claude/CLAUDE.md".text = cfg.settings.text;
          ".codex/AGENTS.md".text = cfg.settings.text;
          ".factory/AGENTS.md".text = cfg.settings.text;
          ".gemini/GEMINI.md".text = cfg.settings.text;
          ".hermes/SOUL.md".text = cfg.settings.text;
          ".omp/agent/AGENTS.md".text = cfg.settings.text;
          ".omp/agent/RULES.md" = lib.mkIf (cfg.ompSubagentRules != null) {
            inherit (cfg.ompSubagentRules) text;
          };
        };
      };
    };
}
