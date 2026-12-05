# checks.x86_64-linux.omp-fastembed-runtime: omp's own
# fastembedRuntimeInstallPlan and writeRuntimeManifest, run from the source of
# the omp the home module installs (omp-fastembed-runtime/omp-plan.ts), must
# give pkgs/by-name/omp-fastembed-runtime's versionKey and its package.json
# byte for byte; the package must hold node_modules/fastembed/package.json and
# node_modules/onnxruntime-node/package.json, the files omp probes before
# installing; and omp's bun, without the wrapper's LD_LIBRARY_PATH, must load
# onnxruntime-node and fastembed from it (omp-fastembed-runtime/load.ts).
# x86_64-linux only, as is the package.
{ inputs, lib, ... }:
{
  perSystem =
    {
      self',
      pkgs,
      system,
      ...
    }:
    lib.mkIf (system == "x86_64-linux") {
      testSizes.checks.omp-fastembed-runtime = {
        class = "medium";
        measured = false;
      };
      checks.omp-fastembed-runtime =
        let
          omp = inputs.llm-agents.packages.${system}.omp;
          runtime = self'.packages.omp-fastembed-runtime;
          # omp's executable acts as plain bun under BUN_BE_BUN.
          ompBun = "BUN_BE_BUN=1 ${omp}/lib/omp/omp";
        in
        pkgs.runCommand "omp-fastembed-runtime"
          {
            meta.description = "omp-fastembed-runtime matches omp's cache key and manifest and loads with omp's bun";
          }
          ''
            export HOME=$TMPDIR
            failed=0

            ${ompBun} ${./omp-fastembed-runtime/omp-plan.ts} ${omp.src} key manifest
            if [ "$(cat key)" != ${lib.escapeShellArg runtime.versionKey} ]; then
              echo "FAIL: omp ${omp.version} keys the runtime '$(cat key)', the package '${runtime.versionKey}'" >&2
              failed=1
            fi
            if ! diff -u manifest/package.json ${runtime}/package.json; then
              echo "FAIL: omp ${omp.version} writes a different runtime package.json" >&2
              failed=1
            fi
            for probe in fastembed onnxruntime-node; do
              if [ ! -f ${runtime}/node_modules/$probe/package.json ]; then
                echo "FAIL: node_modules/$probe/package.json, one of omp's installed probes, is missing" >&2
                failed=1
              fi
            done
            if ! ${ompBun} ${./omp-fastembed-runtime/load.ts} ${runtime}; then
              echo "FAIL: omp's bun cannot load the runtime" >&2
              failed=1
            fi

            [ "$failed" = 0 ]
            touch $out
          '';
    };
}
