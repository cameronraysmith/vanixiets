# Unified AI agent skills for claude-code, codex, opencode, droid, hermes-agent,
# and Antigravity
#
# First-party skills (apm packages under ../plugins/<package>/.apm/skills, e.g. the
# openspec-* skills shipped inside planning-and-development) plus their remote apm
# dependencies (superpowers per skill directory, among others; downloaded by
# apm-deps) are composed offline into a single flat marketplace tree by
# aiSkills.composed (see compose.nix). Skills are enumerated from the compose's
# committed name index (aiSkills.composed.skillNames, drift-guarded inside its
# build). They point into the compose's .claude/skills/ subtree, so each skill
# deploys under its flat leaf name (the package name never appears in the
# deployed path). Every skill is all-agent: the historical src/core vs
# src/claude split is dissolved, so all harnesses receive the same set
# uniformly. Additional third-party skills arrive via aiSkills.extraSkills as
# name -> skill directory (usually a store path string, not a Nix path), so
# modules that check lib.isPath need home.file entries instead of skills options.
#
# Claude Code and OpenCode receive the one real-file tree agentsSkillsTree
# through their programs.*.skills directory form, rather than one link
# derivation per skill and harness. Codex, Droid, and hermes-agent lack recursive
# symlink support in their modules, so home.file symlinks their skills directly.
# For hermes-agent, skills are delivered into ~/.hermes/skills/ (SKILLS_DIR)
# directly rather than ~/.hermes/external-skills/ to work around an upstream bug:
# in agent/skill_commands.py:_load_skill_payload the normalize at line 65 fails
# for paths outside SKILLS_DIR. Slash-command invocation of external skills then
# fails with "Failed to load skill", while discovery (via bare names) still
# works.
#
# Antigravity (the app and agy) reads no ~/.agents/skills, so its personal
# discovery manifest ~/.gemini/config/skills.json names that real-file tree by
# absolute path; Antigravity scans each entry one level deep, which matches the
# flat leaf names. Only the manifest file is managed, because Antigravity writes
# its own runtime files into ~/.gemini/config.
{ ... }:
let
  content =
    {
      config,
      lib,
      pkgs,
      flake,
      ...
    }:
    let
      # First-party skills plus their remote apm dependencies (superpowers per skill
      # directory, among others) are composed offline by aiSkills.composed
      # (apm-skills-compose) from the apm-deps download, which emits a flat
      # ${out}/.claude/skills/<skill>/SKILL.md tree. The names come
      # from the compose's committed index, and each value is a string interpolation
      # into that subtree, so evaluation never reads the build output (no
      # import-from-derivation). We deliberately never reference
      # ${composed}/.claude/settings.json or any hooks/ that upstream dependencies
      # contribute (design.md D6 / hooks risk note).
      #
      # mattpocock/skills is adopted whole-plugin, and five of its skills are
      # withheld from delivery here. The compose still builds them; only the
      # harness symlink is dropped. Remove a name to re-include it.
      #
      # `tdd` shadows our atdd-outer-loop -> test-driven-development ecosystem and
      # would bypass ATDD routing.
      #
      # `writing-for-agents` arrived in v1.2.3 as a rename of `writing-great-skills`
      # that both dropped `disable-model-invocation: true` and broadened its scope to
      # editing AGENTS.md and CLAUDE.md, so it became model-invocable in territory
      # meta-skill-creator, preferences-documentation and preferences-prose-clarity
      # already own. Same routing-bypass class as `tdd`, no name collision.
      #
      # `implement-spec` opens a pull request when the issue tracker closes work
      # through them. It gives each implementer subagent a worktree and a branch
      # of its own, resets them and removes them. It asks the person for none of
      # this.
      #
      # `pr` is model-invocable for every pull-request body and prescribes its
      # sections. preferences-prose-clarity and each repository's publishing
      # command own that territory. Same routing-bypass class as `tdd`.
      #
      # `retro` calls `writing-for-agents`, which is withheld above. It proposes
      # edits to CLAUDE.md and AGENTS.md, which home-manager and apm generate.
      #
      # `linear-cli` is declared in planning-and-development/apm.yml for marketplace
      # consumers (openspec-linear-sync drives it). Nix users receive it from
      # `flake.lib.linearSkills` (pkgs.linear-cli.skillSrc/skills/linear-cli) only where the
      # linear module or the user opts in, so it is withheld from the unconditional
      # compose delivery. Both paths ship the same pin (pkgs.linear-cli.skillSrc.rev).
      #
      # `openspec` is the router skill OpenSpec 2.2 generates. Its text tells agents
      # to run `openspec init`, `openspec update` and `openspec config profile`,
      # which overwrite the apm-managed `.agents/` tree and the home-manager-managed
      # global config.json (see ../openspec/README.md), and to send
      # `openspec feedback` to the OpenSpec maintainers. It stays vendored in
      # planning-and-development so the openspec-vendored-skills check compares the
      # full generated set. Re-include it when the generated text no longer
      # instructs those commands, or when this repository wraps them safely.
      excludedUpstreamSkills = [
        "tdd"
        "writing-for-agents"
        "implement-spec"
        "pr"
        "retro"
        "linear-cli"
        "openspec"
      ];

      allSkills =
        lib.genAttrs (lib.subtractLists excludedUpstreamSkills config.aiSkills.composed.skillNames)
          (name: "${config.aiSkills.composed}/.claude/skills/${name}");

      # All first-party skills plus any third-party skills, for the home.file-based agents.
      fileSkills = allSkills // config.aiSkills.extraSkills;

      # Aggregated real-file skills tree for agents that cannot discover skills
      # behind symlinked SKILL.md leaves. home.file with recursive = true uses
      # lndir, which produces real directories but symlinked file leaves into the
      # nix store; codex (v0.135.0) skips symlinked file leaves in its loader and
      # therefore sees no skills. Materializing the tree as real files via a
      # home.activation copy (below) avoids the symlink leaves. -L dereferences
      # any symlinks so the result is real files while preserving whether each
      # source file is executable. The activation copy below adds user write permission.
      agentsSkillsTree = pkgs.runCommandLocal "agents-skills" { } (
        lib.concatStringsSep "\n" (
          lib.mapAttrsToList (name: path: ''
            mkdir -p "$out/${name}"
            cp -RL ${path}/. "$out/${name}/"
          '') fileSkills
        )
      );
    in
    {
      options.aiSkills = {
        extraSkills = lib.mkOption {
          type = lib.types.attrsOf lib.types.path;
          default = { };
          description = "Third-party skills injected into all agent destinations alongside first-party skills, keyed by deployed name; each value is a skill directory containing SKILL.md, typically a store path string such as \"\${pkg.src}/skills/<name>\".";
        };
        delivered = lib.mkOption {
          type = lib.types.attrsOf lib.types.path;
          readOnly = true;
          default = fileSkills;
          defaultText = lib.literalMD "the compose's skills less the withheld upstream ones, and `aiSkills.extraSkills`";
          description = "Every skill delivered to the agents, keyed by deployed name, as the source directory its delivered copy is made from.";
        };
      };

      config = {
        programs.claude-code.skills = "${agentsSkillsTree}";
        # Bypass programs.codex.skills: upstream codex module omits recursive = true
        # on home.file entries, causing .before-home-manager churn on every generation
        # change. Lock to empty to prevent conflicts if upstream changes the default.
        programs.codex.skills = { };
        programs.opencode.skills = "${agentsSkillsTree}";

        # ~/.agents/skills delivered as real files via home.activation below
        # (not home.file) because codex skips symlinked SKILL.md leaves.
        #
        # Droid (.factory) and hermes (.hermes): direct home.file with
        # recursive = true for stable symlinks. Antigravity: one manifest
        # naming ~/.agents/skills (see the header).
        home.file =
          lib.mapAttrs' (
            name: path:
            lib.nameValuePair ".factory/skills/${name}" {
              source = path;
              recursive = true;
            }
          ) fileSkills
          // lib.mapAttrs' (
            name: path:
            lib.nameValuePair ".hermes/skills/${name}" {
              source = path;
              recursive = true;
            }
          ) fileSkills
          // {
            ".gemini/config/skills.json".text = builtins.toJSON {
              entries = [ { path = "${config.home.homeDirectory}/.agents/skills"; } ];
            };
          };

        # Deliver ~/.agents/skills as real files (see agentsSkillsTree above).
        # Prune and repopulate for idempotency, taking full ownership of the
        # directory so removed skills don't linger.
        home.activation.agentsSkillsRealFiles = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
          $DRY_RUN_CMD rm -rf "$HOME/.agents/skills"
          $DRY_RUN_CMD install -d "$HOME/.agents/skills"
          $DRY_RUN_CMD cp -RL ${agentsSkillsTree}/. "$HOME/.agents/skills/"
          $DRY_RUN_CMD chmod -R u+w "$HOME/.agents/skills"
        '';
      };
    };
in
{
  flake.modules.homeManager.ai-skills = content;
}
