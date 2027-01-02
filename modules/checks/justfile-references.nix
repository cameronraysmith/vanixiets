# Fails on a `just` reference that names no recipe, module or alias, on a
# `make` reference that names no target of the root Makefile, and on a
# package or app that lists just as a runtime input (./justfile-references/judge.py).
{ lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    lib.mkIf (system == "x86_64-linux") {
      testSizes.checks.justfile-references.class = "small";
      checks.justfile-references =
        let
          root = ../..;
          trees = [
            "packages/docs"
            "docs-book"
            "modules"
            "pkgs"
            ".github"
            "openspec/specs"
          ];
          # Every README outside the scanned trees, except under openspec/changes
          # and docs/notes, whose proposals and working notes the scan leaves out.
          readmes = lib.fileset.difference (lib.fileset.fileFilter (file: file.name == "README.md") root) (
            lib.fileset.unions (
              map (lib.path.append root) (
                trees
                ++ [
                  "openspec/changes"
                  "docs/notes"
                ]
              )
            )
          );
          readmeList = map (path: lib.removePrefix "./" (lib.path.removePrefix root path)) (
            lib.fileset.toList readmes
          );
          scanned = trees ++ readmeList;
          # The README rule keeps these READMEs in the scan and the two excluded subtrees out of it.
          readmesMissing = lib.subtractLists readmeList [
            "README.md"
            "docs/README.md"
            "scripts/bootstrap/README.md"
          ];
          readmesUnwanted = lib.filter (
            path: lib.hasPrefix "docs/notes/" path || lib.hasPrefix "openspec/changes/" path
          ) readmeList;
          secretsSkill = "modules/home/ai/plugins/preferences-nix-and-secrets/.apm/skills/preferences-secrets/SKILL.md";
          genericAdr = "packages/docs/src/content/docs/development/architecture/adrs/0002-use-generic-just-recipes.md";
          fleetSkill = "2026-11-28: generic example in a fleet-wide skill that serves other repositories";
          decisionRecord = "2026-11-28: decision record; hypothetical recipe names illustrating the pattern";
          orbifoldRecipe = "recipe of sciexp/orbifold, where changes to vanixiets are made";
          allowances =
            map
              (name: {
                file = secretsSkill;
                inherit name;
                reason = fleetSkill;
              })
              [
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
            ++
              map
                (file: {
                  inherit file;
                  name = "commits";
                  reason = orbifoldRecipe;
                })
                [
                  "modules/home/ai/plugins/agent-context-vanixiets/.apm/instructions/10-before-you-start.instructions.md"
                  "packages/docs/src/content/docs/about/contributing/ci-cd-setup.md"
                  "packages/docs/src/content/docs/development/operations/fleet-observability.md"
                  "packages/docs/src/content/docs/guides/getting-started.md"
                  "pkgs/by-name/gh-queue-open-prs/gh-queue-open-prs.sh"
                  "pkgs/by-name/gh-queue-open-prs/test.sh"
                  "pkgs/by-name/vanixiets-publish/README.md"
                  "pkgs/by-name/vanixiets-publish/publish.py"
                ]
            ++ [
              {
                file = "docs-book/elsewhere/keys-for-your-own-fleet.md";
                name = "member";
                reason = "a recipe that the page tells its reader to write";
              }
            ]
            ++ [
              {
                file = "packages/docs/src/content/docs/about/contributing/ci-cd-setup.md";
                name = "member";
                reason = orbifoldRecipe;
              }
              {
                file = "packages/docs/src/content/docs/guides/keys-for-your-own-fleet.md";
                name = "member";
                reason = orbifoldRecipe;
              }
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
                file = "modules/home/ai/plugins/preferences-code-and-collaboration-conventions/.apm/skills/preferences-style-and-conventions/SKILL.md";
                name = "test";
                reason = fleetSkill;
              }
              {
                file = "modules/home/ai/plugins/preferences-code-and-collaboration-conventions/.apm/skills/preferences-style-and-conventions/SKILL.md";
                name = "make test";
                reason = fleetSkill;
              }
              {
                file = "modules/home/ai/plugins/preferences-data-and-scientific-computing/.apm/skills/preferences-workflow-orchestration-algebra/03-fp-discipline-and-enforcement.md";
                name = "make test";
                reason = fleetSkill;
              }
              {
                file = "modules/home/ai/plugins/agent-orchestration-and-meta-tooling/.apm/skills/herdr/SKILL.md";
                name = "test";
                reason = "generic example in a verbatim copy of herdr's own skill";
              }
            ];
          # justfile-reference only reads the justfile with `just --dump` to
          # generate the recipe reference page, and runs no recipe.
          #
          # release-deploy runs a recipe of another justfile. In a folder of a larger
          # repository it runs the release recipe of that repository.
          justRuntimeInputs = [
            "modules/apps/release-deploy.nix"
            "pkgs/by-name/justfile-reference/package.nix"
          ];
          source = lib.fileset.toSource {
            inherit root;
            fileset = lib.fileset.difference (lib.fileset.unions (
              [
                ../../justfile
                ../../Makefile
                (lib.fileset.maybeMissing ../../justfiles)
                readmes
              ]
              ++ map (lib.path.append root) trees
            )) ./justfile-references/fixture;
          };
          fixture = ./justfile-references/fixture;
          # The fixture's Nix files, which the check writes beside the texts in
          # its tree: a file of theirs under modules/ would be loaded as a module.
          # The judge reads only the lists of runtime inputs in them.
          planted = {
            "modules/apps/caller.nix" = ''
              { pkgs, ... }:
              pkgs.writeShellApplication {
                runtimeInputs = [
                  pkgs.coreutils
                  pkgs.just
                ];
              }
            '';
            "pkgs/by-name/clean/package.nix" = ''
              { writeShellApplication, coreutils, justfile-tools }:
              writeShellApplication {
                # just is not listed here
                runtimeInputs = [
                  coreutils
                  justfile-tools
                ];
              }
            '';
            "pkgs/by-name/excepted/package.nix" = ''
              { writeShellApplication, just, coreutils }:
              writeShellApplication {
                runtimeInputs = [
                  just
                  coreutils
                ];
              }
            '';
            "pkgs/by-name/stale/package.nix" = ''
              { writeShellApplication, coreutils }:
              writeShellApplication { runtimeInputs = [ coreutils ]; }
            '';
          };
          judge = "${pkgs.python3.interpreter} ${./justfile-references/judge.py}";
          json = name: value: pkgs.writeText "justfile-references-${name}.json" (builtins.toJSON value);
        in
        assert lib.assertMsg (readmesMissing == [ ])
          "justfile-references: the README rule no longer scans ${lib.concatStringsSep ", " readmesMissing}";
        assert lib.assertMsg (readmesUnwanted == [ ])
          "justfile-references: the README rule scans ${lib.concatStringsSep ", " readmesUnwanted}, under a subtree it excludes";
        pkgs.runCommand "justfile-references"
          {
            nativeBuildInputs = [ pkgs.just ];
            meta.description = "every just reference names a recipe, every make reference a root Makefile target, and no package or app runs just";
          }
          ''
            export HOME=$TMPDIR
            # Rule names: a name opening a line, a colon not starting an assignment, no special targets.
            targets() { grep -E '^[A-Za-z0-9_.-]+(:|::)([^:=]|$)' "$1" | sed 's/:.*//' | grep -v '^\.'; }
            targets ${fixture}/Makefile > fixture-targets.txt
            just --justfile ${fixture}/justfile --dump --dump-format json > fixture.json
            cp -r ${fixture}/tree fixture-tree
            chmod -R u+w fixture-tree
            ${lib.concatStrings (
              lib.mapAttrsToList (path: text: ''
                install -Dm644 ${builtins.toFile "sample.nix" text} fixture-tree/${path}
              '') planted
            )}
            ${judge} --dump fixture.json --root fixture-tree --scan . \
              --allowances ${fixture}/allowances.json --exceptions ${fixture}/exceptions.json \
              --make-targets fixture-targets.txt > fixture-findings.txt
            if ! diff -u ${fixture}/expected.txt fixture-findings.txt; then
              echo "justfile-references: the judge's findings on its fixture differ from expected.txt" >&2
              exit 1
            fi
            just --justfile ${source}/justfile --dump --dump-format json > tree.json
            targets ${source}/Makefile > make-targets.txt
            ${judge} --dump tree.json --root ${source} --scan ${lib.escapeShellArgs scanned} \
              --allowances ${json "allowances" allowances} \
              --exceptions ${json "exceptions" justRuntimeInputs} \
              --make-targets make-targets.txt > findings.txt
            if [ -s findings.txt ]; then
              cat findings.txt >&2
              exit 1
            fi
            touch $out
          '';
    };
}
