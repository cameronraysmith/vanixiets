# AI agent documentation generation
# Generates ~/.claude/CLAUDE.md, ~/.codex/AGENTS.md, ~/.factory/AGENTS.md,
# ~/.gemini/GEMINI.md, ~/.hermes/SOUL.md, ~/.omp/agent/AGENTS.md,
# ~/.config/crush/CRUSH.md, and ~/.config/opencode/AGENTS.md (plus pi via
# programs.pi-coding-agent.context)
# from shared configuration with references to preference documents, and
# ~/.omp/agent/RULES.md from the lines of the same fragments that their
# frontmatter lists under ompSubagentRules
{ config, ... }:
let
  content =
    { lib, ... }:
    let
      # Strip an *.instructions.md fragment's leading YAML frontmatter block
      # (delimited by a "---" line immediately at the start of the file and
      # the next "---" line) before concatenation, since apm's own compiler
      # elides frontmatter and this generator must reproduce that behavior
      # without depending on apm. Fails loudly, via `throw`, rather than
      # silently emitting frontmatter when a fragment lacks the expected
      # delimiters.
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

      instructionsOf = pkg: ../ai/plugins/${pkg}/.apm/instructions;

      # Explicit, reviewable order: tier (core, then vcs, then vcs-jj), then
      # filename within each tier. Directory globbing would make composition
      # order implicit and adding a fragment a silent accident rather than a
      # deliberate, reviewable act.
      fragments =
        map (f: instructionsOf "agent-context-core" + "/${f}") [
          "010-context-composition.instructions.md"
          "020-session-protocol.instructions.md"
          "030-development-guidelines.instructions.md"
          "040-temporal-provenance-awareness.instructions.md"
          "050-operating-principles.instructions.md"
          "060-communication.instructions.md"
          "070-compositional-architecture-and-type-discipline.instructions.md"
          "080-code-comments.instructions.md"
          "090-scope-discipline.instructions.md"
          "100-orchestrator-mode.instructions.md"
          "110-long-running-commands.instructions.md"
          "120-subagent-dispatch-contract.instructions.md"
          "140-agent-teams.instructions.md"
        ]
        ++ map (f: instructionsOf "agent-context-vcs" + "/${f}") [
          "010-dispatch-unit-and-version-control-mode.instructions.md"
          "020-commit-behavior-override.instructions.md"
          "030-stacked-landing-protocol.instructions.md"
        ]
        ++ map (f: instructionsOf "agent-context-vcs-jj" + "/${f}") [
          "010-dispatch-protocol-jj-mode.instructions.md"
          "020-making-changes-in-jj-managed-or-colocated-repos.instructions.md"
          "030-working-copy-hazards.instructions.md"
          "040-worktree-interop-and-external-frameworks.instructions.md"
        ];
    in
    {
      # Two omp hazards worth recording here rather than fixing: omp
      # resolves exactly one user-level context file by provider priority,
      # and since 18.1.5 it reads ~/.claude and ~/.codex only when opted in
      # through enabledProviders, so its user-level file is
      # ~/.omp/agent/AGENTS.md (priority 100) rather than ~/.claude/CLAUDE.md.
      # Omp's containment de-duplication also drops the user-level file
      # entirely when a project file's full paragraph sequence contains it,
      # so a project-level context file must never be a superset of this one.
      programs.agents-md = {
        enable = lib.mkDefault true;
        settings.body = lib.concatMapStringsSep "\n" stripFrontmatter fragments;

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
