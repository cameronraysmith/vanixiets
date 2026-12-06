# checks.x86_64-linux.biome: `biome ci` passes from the source root with the
# root biome.json, run with the biome bun.lock pins for packages/docs, the one
# `just docs` runs. Fix: `just docs check-fix`.
# The source is every file under the roots with an extension biome 2.6.10
# reads, Markdown excluded, so a page edit does not rebuild it and the build
# fails on a files.includes entry outside the roots. One system: biome's
# findings do not depend on the platform.
{ lib, ... }:
{
  perSystem =
    {
      config,
      pkgs,
      system,
      ...
    }:
    let
      deps = config.packages.vanixiets-docs-deps;
      roots = [
        "packages"
        ".github"
      ];
      rootFiles = [
        "biome.json"
        "package.json"
      ];
      # Probed one by one against biome 2.6.10: these are checked when
      # included; .md is excluded by biome.json, and .mdx, .json5 and .toml
      # are never read.
      extensions = [
        "js"
        "jsx"
        "mjs"
        "cjs"
        "ts"
        "tsx"
        "mts"
        "cts"
        "json"
        "jsonc"
        "astro"
        "vue"
        "svelte"
        "html"
        "css"
        "scss"
        "graphql"
        "gql"
        "grit"
        "yaml"
        "yml"
      ];
      src = lib.fileset.toSource {
        root = ../..;
        fileset = lib.fileset.unions (
          map (name: ../.. + "/${name}") rootFiles
          ++ map (
            name: lib.fileset.fileFilter (file: lib.any file.hasExt extensions) (../.. + "/${name}")
          ) roots
        );
      };
      rootPatterns = lib.concatStringsSep "|" (map (name: "${name}/*") roots ++ rootFiles);
      rootsText = lib.concatStringsSep ", " (map (name: "${name}/") roots ++ rootFiles);
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        biome = {
          class = "medium";
          measured = false;
        };
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        biome = pkgs.stdenv.mkDerivation {
          name = "biome";
          inherit src;

          nativeBuildInputs = [
            pkgs.autoPatchelfHook
            pkgs.jq
          ];
          buildInputs = [ pkgs.stdenv.cc.cc.lib ];
          # The biome binary is patched by hand below; $out holds no ELFs.
          dontAutoPatchelf = true;
          dontConfigure = true;

          buildPhase = ''
            runHook preBuild
            export HOME=$(mktemp -d)

            # The version packages/docs resolves, as `bun run` in the docs
            # recipes does; its platform binary sits beside it in the bun store.
            version=$(jq -r .version ${deps}/packages/docs/node_modules/@biomejs/biome/package.json)
            biome=$TMPDIR/biome
            cp ${deps}/node_modules/.bun/@biomejs+cli-linux-x64@$version/node_modules/@biomejs/cli-linux-x64/biome "$biome"
            chmod u+w "$biome"
            # The prebuilt binary's PT_INTERP (/lib64/ld-linux-x86-64.so.2)
            # does not exist in the Linux build sandbox.
            autoPatchelf "$biome"
            "$biome" --version

            # Prints every positive files.includes entry of a config that
            # starts outside the roots the source carries; true if any does.
            includes_outside_roots() {
              local entry found=1
              if ! jq -e '.files.includes | type == "array"' "$1" >/dev/null; then
                echo "$1 has no files.includes list"
                return 0
              fi
              while IFS= read -r entry; do
                case "$entry" in
                  ${rootPatterns}) ;;
                  *)
                    echo "biome.json includes $entry, outside the roots the biome check's source carries: ${rootsText}"
                    found=0
                    ;;
                esac
              done < <(jq -r '.files.includes[] | select(startswith("!") | not)' "$1")
              return $found
            }
            if includes_outside_roots biome.json >&2; then
              exit 1
            fi

            "$biome" ci --colors=off

            fail() {
              echo "biome check: $1" >&2
              exit 1
            }
            # Runs biome ci in a copy of the tree, which must fail with a
            # diagnostic header containing the expected text.
            expect_failure() {
              local tree=$1 expected=$2 status=0
              (cd "$tree" && "$biome" ci --colors=off) >"$tree.log" 2>&1 || status=$?
              cat "$tree.log"
              [ "$status" -ne 0 ] || fail "mutant $tree passed"
              grep -qF -- "$expected" "$tree.log" || fail "mutant $tree failed without naming $expected"
            }

            unsorted=$TMPDIR/unsorted-imports
            cp -R . "$unsorted"
            chmod -R u+w "$unsorted"
            cat >"$unsorted/packages/docs/tests/biome-mutant.ts" <<'EOF'
            import { join } from "node:path";
            import { readFile } from "node:fs/promises";

            export const used = [join, readFile];
            EOF
            expect_failure "$unsorted" "packages/docs/tests/biome-mutant.ts:1:1 assist/source/organizeImports"

            markdown=$TMPDIR/markdown-formatted
            cp -R . "$markdown"
            chmod -R u+w "$markdown"
            mkdir -p "$markdown/packages/docs/src/content/docs"
            cat >"$markdown/packages/docs/src/content/docs/biome-mutant.md" <<'EOF'
            ---
            title: Biome mutant
            sidebar:
              order: 1
            ---

            | Column | Other column |
            |---|---|
            | one | two |
            EOF
            (cd "$markdown" && "$biome" ci --colors=off) || fail "the page fails while biome.json excludes Markdown"
            exclude='      "!**/*.md",'
            grep -qxF -- "$exclude" "$markdown/biome.json" || fail "biome.json no longer has the line the Markdown mutant removes"
            grep -vxF -- "$exclude" "$markdown/biome.json" >"$markdown/biome.json.mutant"
            mv "$markdown/biome.json.mutant" "$markdown/biome.json"
            expect_failure "$markdown" "packages/docs/src/content/docs/biome-mutant.md format"

            outside=$TMPDIR/include-outside-roots.json
            jq '.files.includes += ["scripts/**"]' biome.json >"$outside"
            includes_outside_roots "$outside" >"$outside.log" || fail "an include outside the roots passed"
            cat "$outside.log"
            grep -qF -- "biome.json includes scripts/**, outside the roots" "$outside.log" \
              || fail "the include outside the roots failed without naming scripts/**"

            runHook postBuild
          '';

          installPhase = ''
            touch $out
          '';

          meta.description = "biome ci passes over every file biome reads under the roots biome.json includes, with mutants for import order, the Markdown exclude and an include outside the roots";
        };
      };
    };
}
