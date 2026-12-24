# checks.x86_64-linux.skill-references: every name in backticks that the
# first-party skills' Markdown plainly means as a skill is a composed skill, one
# of the names in apm-skills-compose's skills.json, or an exception below, and
# every exception still excuses something. The rule, what it does not catch and
# its test cases are in pkgs/by-name/apm-skills-compose/skill-references.nix.
#
# It reads the sources, not the composed tree, and stands apart from the build
# of apm-skills-compose, which every home activation needs.
#
# One system: the skills do not depend on the platform.
{ lib, ... }:
{
  perSystem =
    {
      self',
      pkgs,
      system,
      ...
    }:
    let
      groups = import ../../lib/plugin-groups.nix;
      plugins = builtins.path {
        path = groups.root;
        name = "apm-plugins";
      };
      lines = name: ls: pkgs.writeText name (lib.concatMapStrings (l: l + "\n") ls);
      names = lines "skill-names" (lib.importJSON ../../pkgs/by-name/apm-skills-compose/skills.json)
      .names;

      exceptions =
        lib.genAttrs [
          "issues-beads-audit"
          "issues-beads-checkpoint"
          "issues-beads-evolve"
          "issues-beads-orient"
          "issues-beads-prime"
          "issues-beads-seed"
        ] (_: "retired; the session-* skills that name it wait for a decision on their own retirement")
        // lib.genAttrs [
          "big-query"
          "brand-guidelines"
          "frontend-webapp-builder"
          "pdf-editor"
        ] (_: "an invented example in meta-skill-creator")
        // {
          agentsview-finding-history = "a skill of the agentsview project, credited in meta-search-sessions";
        };
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        skill-references = {
          class = "medium";
          measured = false;
        };
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        skill-references =
          pkgs.runCommand "skill-references-check"
            {
              passthru.meta.description = "Every skill the first-party skills name in backticks exists";
            }
            ''
              ${lib.getExe self'.packages.apm-skills-compose.skillReferences} prose ${names} \
                ${
                  lines "skill-reference-exceptions" (lib.mapAttrsToList (n: reason: "${n}: ${reason}") exceptions)
                } \
                ${plugins} ${lib.escapeShellArgs (map (g: "${g}/.apm/skills") groups.skills)}
              touch "$out"
            '';
      };
    };
}
