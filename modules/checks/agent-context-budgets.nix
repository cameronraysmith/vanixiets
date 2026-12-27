# Judges the composed agent context files of flake.lib.agentContext from the
# fragments, with the program `just agents context-sizes` runs. The check fails:
# - when a file is over its budget;
# - when a list names a fragment that does not exist, or a tail without its
#   head;
# - unless that program refuses each fixture with its one message;
# - unless each budget stands on the line it is said to be declared at.
{ config, ... }:
let
  inherit (config.flake.lib) agentContext;
in
{
  perSystem =
    {
      pkgs,
      lib,
      self',
      system,
      ...
    }:
    let
      # Two fragments a, b and the repository's one, r, whose sizes the
      # fixture's budgets meet exactly.
      fixture = {
        packages = {
          core = "core";
          repository = "repository";
        };
        fragments = [
          "core/010-context-composition"
          "core/b"
        ];
        surfaces.one = {
          budget = 20;
          declaredAt = "budgets.nix:1";
          fragments = fixture.fragments;
        };
        profiles = { };
        repository = {
          budget = 363;
          declaredAt = "budgets.nix:2";
        };
        splits = [
          {
            head = "core/010-context-composition";
            tail = "core/b";
          }
        ];
      };
      cases = {
        fits = {
          data = fixture;
          expected = [ ];
        };
        surface-over = {
          data = lib.recursiveUpdate fixture { surfaces.one.budget = 19; };
          expected = [
            "the text of one is 20 bytes, over its budget of 19 bytes; shorten it, or raise the budget at budgets.nix:1"
          ];
        };
        repository-over = {
          data = lib.recursiveUpdate fixture { repository.budget = 362; };
          expected = [
            "the text of the repository's AGENTS.md is 363 bytes, over its budget of 362 bytes; shorten it, or raise the budget at budgets.nix:2"
          ];
        };
        profile-over = {
          data = lib.recursiveUpdate fixture { profiles.p.one = fixture.fragments ++ [ "core/b" ]; };
          expected = [ "the text of one (p profile) is 31 bytes, over its budget of 20 bytes" ];
        };
        surface-of-a-profile-only = {
          data = lib.recursiveUpdate fixture { profiles.p.two = fixture.fragments; };
          expected = [ "the p profile lists fragments for two, which is no surface and has no budget" ];
        };
        tail-without-head = {
          data = lib.recursiveUpdate fixture {
            surfaces.one = {
              budget = 1000;
              fragments = [ "core/b" ];
            };
          };
          expected = [ "one lists core/b without its head core/010-context-composition before it" ];
        };
        missing = {
          data = lib.recursiveUpdate fixture {
            fragments = fixture.fragments ++ [ "core/c" ];
            surfaces.one.fragments = fixture.fragments ++ [ "core/c" ];
          };
          expected = [ "one lists core/c, which does not exist" ];
        };
      };
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        agent-context-budgets = {
          class = "medium";
          measured = false;
        };
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        agent-context-budgets =
          pkgs.runCommand "agent-context-budgets"
            {
              nativeBuildInputs = [
                self'.packages.agent-context-sizes
                pkgs.jq
              ];
              source = lib.fileset.toSource {
                root = ../..;
                fileset = ../lib/agent-context.nix;
              };
              agentContext = builtins.toJSON agentContext;
              passAsFile = [ "agentContext" ];
              meta.description = "Every composed agent context file fits its budget in flake.lib.agentContext, judged from the fragments";
            }
            ''
              ${self'.apps.agent-context-sizes.program} | tee "$out"

              jq -r '(.surfaces[], .repository) | "\(.declaredAt) \(.budget)"' "$agentContextPath" >declared
              while read -r at budget; do
                line=$(sed -n "''${at##*:}p" "$source/''${at%:*}")
                case $line in
                  *"budget = $budget;"*) ;;
                  *) echo "$at does not declare a budget of $budget: $line"; exit 1 ;;
                esac
              done <declared

              mkdir -p root/modules/home/ai/plugins/{core,repository}/.apm/instructions
              fragment() { printf -- '---\ndescription: fixture\n---\n\n%s\n' "$2" >root/modules/home/ai/plugins/"$1".instructions.md; }
              fragment core/.apm/instructions/010-context-composition '## First'
              fragment core/.apm/instructions/b '## Second'
              fragment repository/.apm/instructions/r '## Third'
              printf 'name: fixture\ncompilation:\n  source_attribution: true\n' >root/apm.yml

              judge() {
                local status=0
                agent-context-sizes "$2" root 1.0.0 >"$1.out" 2>"$1.faults" || status=$?
                [ "$status" = "$([ -s "$3" ] && echo 1 || echo 0)" ] &&
                  [ "$(wc -l <"$1.faults")" = "$(wc -l <"$3")" ] || {
                  echo "$1: status $status and these faults:"; cat "$1.faults"; exit 1
                }
                while IFS= read -r message; do
                  grep -qF -e "agent-context-sizes: $message" "$1.faults" || {
                    echo "$1: lacks: $message"; cat "$1.faults"; exit 1
                  }
                done <"$3"
                echo "fixture $1: as expected"
              }
              ${lib.concatStrings (
                lib.mapAttrsToList (name: case: ''
                  judge ${name} ${pkgs.writeText "${name}.json" (builtins.toJSON case.data)} ${pkgs.writeText "${name}-faults" (lib.concatLines case.expected)}
                '') cases
              )}
            '';
      };
    };
}
