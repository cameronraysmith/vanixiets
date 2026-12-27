# Generates the AI agents' context files from the fragments and budgets of
# flake.lib.agentContext. These are ~/.claude/CLAUDE.md, ~/.codex/AGENTS.md,
# ~/.factory/AGENTS.md, ~/.gemini/GEMINI.md, ~/.hermes/SOUL.md,
# ~/.omp/agent/AGENTS.md, ~/.config/crush/CRUSH.md, and
# ~/.config/opencode/AGENTS.md (plus pi via programs.pi-coding-agent.context).
# Generates ~/.omp/agent/RULES.md from the lines of the same fragments that
# their frontmatter lists under ompSubagentRules.
{ config, ... }:
let
  inherit (config.flake.lib) agentContext;
  content =
    { lib, config, ... }:
    let
      inherit (config.programs.agents-md) profile;

      # Splits an *.instructions.md fragment into its leading YAML frontmatter
      # block and its body. Only the body is concatenated (stripFrontmatter),
      # since apm's own compiler elides frontmatter and this generator must
      # reproduce that behavior without depending on apm.
      # The block is delimited by a "---" line immediately at the start of the
      # file and the next "---" line. The function fails loudly, via `throw`,
      # rather than silently emitting frontmatter when a fragment lacks the
      # expected delimiters.
      splitFragment =
        path:
        let
          content = builtins.readFile path;
          parts = lib.splitString "\n---\n" content;
        in
        if lib.length parts < 2 || !(lib.hasPrefix "---\n" (builtins.head parts)) then
          throw "agents-md: ${toString path} is missing the expected leading '---' YAML frontmatter block"
        else
          {
            frontmatter = builtins.head parts;
            body = lib.removePrefix "\n" (lib.concatStringsSep "\n---\n" (lib.tail parts));
          };
      stripFrontmatter = path: (splitFragment path).body;

      # The frontmatter list `ompSubagentRules` marks lines of a fragment by
      # how they begin. Each mark must begin exactly one line, so rewording a
      # marked line fails evaluation instead of dropping the rule. The marks
      # are in the frontmatter because every composition strips it, which
      # leaves the composed context files unchanged. Nix parses no YAML: the
      # list is written one `  - "…"` item per line, each a JSON string.
      marksOf =
        frontmatter:
        let
          after = lib.splitString "\nompSubagentRules:\n" frontmatter;
          isItem = lib.hasPrefix "  - ";
          items = lib.splitString "\n" (lib.last after);
          list = lib.take (lib.lists.findFirstIndex (l: !isItem l) (lib.length items) items) items;
        in
        lib.optionals (lib.length after == 2) (
          map (item: builtins.fromJSON (lib.removePrefix "  - " item)) list
        );

      # A fragment's marked lines, each group under the heading it stands
      # below and in its own paragraph; "" for a fragment without marks.
      markedRules =
        path:
        let
          inherit (splitFragment path) frontmatter body;
          marks = marksOf frontmatter;
          lines = lib.splitString "\n" body;
          unmatched = lib.filter (mark: lib.count (lib.hasPrefix mark) lines != 1) marks;
          isMarked = line: lib.any (mark: lib.hasPrefix mark line) marks;
          step =
            acc: paragraph:
            let
              paragraphLines = lib.splitString "\n" paragraph;
              kept = lib.filter isMarked paragraphLines;
            in
            if lib.hasPrefix "#" paragraph then
              acc // { heading = [ paragraph ]; }
            else if kept == [ ] then
              acc
            else
              {
                heading = [ ];
                out = acc.out ++ acc.heading ++ [ (lib.concatStringsSep "\n" kept) ];
              };
          result = lib.foldl' step {
            heading = [ ];
            out = [ ];
          } (lib.splitString "\n\n" body);
        in
        if unmatched != [ ] then
          throw "agents-md: ${toString path}: each ompSubagentRules entry must begin exactly one line of the fragment; these do not: ${builtins.toJSON unmatched}"
        else
          lib.concatStringsSep "\n\n" result.out;

      instructionsOf = name: ../ai/plugins/${agentContext.packages.${name}}/.apm/instructions;

      fragmentPath =
        fragment:
        let
          parts = lib.splitString "/" fragment;
        in
        instructionsOf (lib.head parts) + "/${lib.last parts}.instructions.md";

      fragments = map fragmentPath agentContext.fragments;
    in
    {
      # Two omp hazards worth recording here rather than fixing. First, omp
      # resolves exactly one user-level context file by provider priority,
      # and since 18.1.5 it reads ~/.claude and ~/.codex only when opted in
      # through enabledProviders. Its user-level file is therefore
      # ~/.omp/agent/AGENTS.md (priority 100), not ~/.claude/CLAUDE.md.
      # Second, omp's containment de-duplication drops the user-level file
      # entirely when a project file's full paragraph sequence contains it,
      # so a project-level context file must never be a superset of this one.
      programs.agents-md = {
        enable = lib.mkDefault true;
        fragments = lib.genAttrs agentContext.fragments (f: stripFrontmatter (fragmentPath f));
        surfaces = lib.recursiveUpdate agentContext.surfaces (
          lib.mapAttrs (_: fragments: { inherit fragments; }) (
            lib.optionalAttrs (profile != null) agentContext.profiles.${profile}
          )
        );

        # A top-level session has these lines in AGENTS.md already. omp omits
        # an always-applied rule only when one context file holds all its
        # paragraphs contiguously, which excerpts never satisfy, so the
        # `agents` scope keeps the file out of top-level sessions, which omp
        # names `main`; every subagent, nested ones included, gets it.
        ompSubagentRules = {
          metadata.agents = "!main";
          body = lib.concatStringsSep "\n\n" (lib.filter (r: r != "") (map markedRules fragments));
        };
      };
    };
in
{
  flake.modules.homeManager = config.flake.lib.exportAs {
    key = "agent-context";
    names = [
      "tools"
      "agent-context"
    ];
    module = content;
  };
}
