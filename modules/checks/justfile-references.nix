# Fails on a `just` reference that names no recipe, module or alias, and on a
# package or app that lists just as a runtime input (./justfile-references/judge.py).
{ lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    lib.mkIf (system == "x86_64-linux") {
      testSizes.checks.justfile-references = {
        class = "medium";
        measured = false;
      };
      checks.justfile-references =
        let
          scanned = [
            "packages/docs"
            "modules"
            "pkgs"
            ".github"
            "openspec/specs"
            "README.md"
            "docs/README.md"
          ];
          secretsSkill = "modules/home/ai/plugins/preferences-nix-and-secrets/.apm/skills/preferences-secrets/SKILL.md";
          genericAdr = "packages/docs/src/content/docs/development/architecture/adrs/0002-use-generic-just-recipes.md";
          fleetSkill = "2026-11-28: generic example in a fleet-wide skill that serves other repositories";
          decisionRecord = "2026-11-28: decision record; hypothetical recipe names illustrating the pattern";
          allowances =
            map
              (name: {
                file = secretsSkill;
                inherit name;
                reason = fleetSkill;
              })
              [
                "deploy"
                "deploy-production"
                "deploy-staging"
                "edit-secrets"
                "rotate-secret"
                "run-with-secrets"
                "show-secrets"
                "sops-add-key"
                "updatekeys"
              ]
            ++
              map
                (name: {
                  file = genericAdr;
                  inherit name;
                  reason = decisionRecord;
                })
                [
                  "build-container"
                  "build-multiarch"
                  "cache-linux-package"
                  "wrapper-name"
                ]
            ++ [
              {
                file = "modules/home/ai/plugins/preferences-data-and-scientific-computing/.apm/skills/preferences-workflow-orchestration-algebra/03-fp-discipline-and-enforcement.md";
                name = "check";
                reason = fleetSkill;
              }
              {
                file = "modules/home/ai/plugins/preferences-nix-and-secrets/.apm/skills/preferences-nix-ci-cd-integration/SKILL.md";
                name = "check";
                reason = fleetSkill;
              }
              {
                file = "modules/home/ai/plugins/beads-issue-tracking-and-session-workflow/.apm/skills/stigmergic-convention/SKILL.md";
                name = "schema-vet-issue";
                reason = fleetSkill;
              }
              {
                file = "modules/home/ai/plugins/preferences-code-and-collaboration-conventions/.apm/skills/preferences-style-and-conventions/SKILL.md";
                name = "test";
                reason = fleetSkill;
              }
            ];
          # Kept 2026-11-28: justfile-reference only reads the justfile with
          # `just --dump` to generate the recipe reference page, and runs no recipe.
          justRuntimeInputs = [
            "pkgs/by-name/justfile-reference/package.nix"
          ];
          source = lib.fileset.toSource {
            root = ../..;
            fileset =
              lib.fileset.difference
                (lib.fileset.unions [
                  ../../justfile
                  (lib.fileset.maybeMissing ../../justfiles)
                  ../../packages/docs
                  ../../modules
                  ../../pkgs
                  ../../.github
                  ../../openspec/specs
                  ../../README.md
                  ../../docs/README.md
                ])
                (
                  lib.fileset.unions [
                    ../../.github/deprecated
                    ./justfile-references/fixture
                  ]
                );
          };
          fixture = ./justfile-references/fixture;
          judge = "${pkgs.python3.interpreter} ${./justfile-references/judge.py}";
          json = name: value: pkgs.writeText "justfile-references-${name}.json" (builtins.toJSON value);
        in
        pkgs.runCommand "justfile-references"
          {
            nativeBuildInputs = [ pkgs.just ];
            meta.description = "every just reference names a recipe, and no package or app runs just";
          }
          ''
            export HOME=$TMPDIR
            just --justfile ${fixture}/justfile --dump --dump-format json > fixture.json
            ${judge} --dump fixture.json --root ${fixture}/_tree --scan . \
              --allowances ${fixture}/allowances.json --exceptions ${fixture}/exceptions.json \
              > fixture-findings.txt
            if ! diff -u ${fixture}/expected.txt fixture-findings.txt; then
              echo "justfile-references: the judge's findings on its fixture differ from expected.txt" >&2
              exit 1
            fi
            just --justfile ${source}/justfile --dump --dump-format json > tree.json
            ${judge} --dump tree.json --root ${source} --scan ${lib.escapeShellArgs scanned} \
              --allowances ${json "allowances" allowances} \
              --exceptions ${json "exceptions" justRuntimeInputs} > findings.txt
            if [ -s findings.txt ]; then
              cat findings.txt >&2
              exit 1
            fi
            touch $out
          '';
    };
}
