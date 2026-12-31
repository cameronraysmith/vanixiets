# Judges ~/.omp/agent/RULES.md, the rules omp's subagents receive, as the
# home-manager aspects agents-md and agent-context write it.
#
# The judge reads the marks from the fragments with a YAML parser of its own
# rather than from the generator's result. It must refuse four altered
# copies: a rule missing, the budget exceeded, a line twice, and the scope
# that keeps the file out of top-level sessions removed.
{ config, ... }:
let
  inherit (config.flake.modules.homeManager) agents-md agent-context;
in
{
  perSystem =
    {
      pkgs,
      lib,
      system,
      ...
    }:
    let
      files =
        (lib.evalModules {
          modules = [
            agents-md
            agent-context
            {
              options.xdg.configFile = lib.mkOption { type = lib.types.attrsOf lib.types.anything; };
              options.home.file = lib.mkOption { type = lib.types.attrsOf lib.types.anything; };
              options.warnings = lib.mkOption { type = lib.types.listOf lib.types.str; };
            }
          ];
        }).config.home.file;

      check =
        pkgs.runCommand "omp-subagent-rules"
          {
            nativeBuildInputs = [ pkgs.yq-go ];
            fragments = lib.fileset.toSource {
              root = ../ai/plugins;
              fileset = lib.fileset.unions [
                ../ai/plugins/agent-context-core/.apm/instructions
                ../ai/plugins/agent-context-vcs/.apm/instructions
                ../ai/plugins/agent-context-vcs-jj/.apm/instructions
              ];
            };
            agentsMd = files.".omp/agent/AGENTS.md".text;
            rulesMd = files.".omp/agent/RULES.md".text;
            passAsFile = [
              "agentsMd"
              "rulesMd"
            ];
            # The rule quotes the skill, so both have to hold these words.
            criterion = "the intended reader understands the text at the first reading, without asking and without guessing";
            proseClarity = ../ai/plugins/preferences-code-and-collaboration-conventions/.apm/skills/preferences-prose-clarity/SKILL.md;
            # Every request of every subagent carries the file.
            budget = 8448;
            meta.description = "omp's subagent RULES.md holds every marked rule once, within its budget, and stays out of top-level sessions";
          }
          ''
            # The one line of file $2 that begins with $1; fails otherwise.
            line_beginning() {
              mark=$1 awk 'index($0, ENVIRON["mark"]) == 1 { print; n++ } END { exit n != 1 }' "$2"
            }

            find "$fragments" -name '*.instructions.md' | sort > fragment-paths
            : > expected
            while IFS= read -r fragment; do
              yq --front-matter=extract '.ompSubagentRules // [] | .[]' "$fragment" > marks
              while IFS= read -r mark; do
                line_beginning "$mark" "$fragment" >> expected
              done < marks
            done < fragment-paths
            [ -s expected ] || { echo "no fragment marks a rule"; exit 1; }

            judge() {
              local file=$1 size scope repeated
              scope=$(yq --front-matter=extract '.agents' "$file")
              if [ "$scope" != '!main' ]; then
                echo "agents is '$scope', not '!main': a top-level session would hold the rules twice"
                return 1
              fi
              while IFS= read -r rule; do
                if ! grep -qxF -e "$rule" "$file"; then
                  echo "missing: $rule"
                  return 1
                fi
              done < expected
              repeated=$(sed '1,/^---$/!b;d' "$file" | grep -v -e '^$' -e '^---$' | sort | uniq -d)
              if [ -n "$repeated" ]; then
                echo "twice: $repeated"
                return 1
              fi
              size=$(wc -c < "$file")
              if [ "$size" -gt "$budget" ]; then
                echo "$size bytes, over the budget of $budget"
                return 1
              fi
            }

            refuses() {
              if reason=$(judge "$2"); then
                echo "the judge accepts a copy with $1"
                exit 1
              fi
              case $reason in
                "$3"*) ;;
                *) echo "a copy with $1 is refused for another reason: $reason"; exit 1 ;;
              esac
            }

            judge "$rulesMdPath"

            for text in "$rulesMdPath" "$proseClarity"; do
              grep -qF "$criterion" "$text" || {
                echo "the criterion for prose is worded differently in $text"
                exit 1
              }
            done

            while IFS= read -r rule; do
              grep -qxF -e "$rule" "$agentsMdPath" || {
                echo "not in AGENTS.md, so a top-level session lacks it: $rule"
                exit 1
              }
            done < expected

            head -n 1 expected > first
            grep -vxF -f first "$rulesMdPath" > missing
            refuses "a rule missing" missing "missing: "

            { cat "$rulesMdPath"; head -c "$budget" /dev/zero | tr '\0' x; } > large
            refuses "the budget exceeded" large "$(wc -c < large) bytes"

            cat "$rulesMdPath" first > repeated
            refuses "a rule twice" repeated "twice: "

            sed '2s/.*/{}/' "$rulesMdPath" > unscoped
            refuses "no scope" unscoped "agents is "

            echo "$(wc -l < expected) rules, $(wc -c < "$rulesMdPath") of $budget bytes" | tee "$out"
          '';
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        omp-subagent-rules = {
          class = "medium";
          measured = false;
        };
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") { omp-subagent-rules = check; };
    };
}
