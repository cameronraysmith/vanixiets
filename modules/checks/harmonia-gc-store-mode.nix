# Behavioural check of harmonia-gc-keep-store-mode.patch: the unit tests of
# harmonia-store-gc's gc.rs, the file the patch changes, and the case of
# ./harmonia-gc-store-mode/test.patch. The tests and the case are built from
# the pinned harmonia input with flake.lib.harmoniaPatches, the list every
# host's harmonia-gc is built with. The case runs harmonia-gc over a store path
# holding an entry it cannot delete, and fails unless the store directory keeps
# its mode. The mutant, harmonia without the patches, must fail it. Defined for
# x86_64-linux only: the code is the same on darwin.
{ config, inputs, ... }:
let
  inherit (config.flake.lib) harmoniaPatches;
  storeModeTest = "gc_keeps_store_dir_mode_when_a_path_cannot_be_deleted";
in
{
  perSystem =
    {
      lib,
      pkgs,
      system,
      ...
    }:
    let
      harmonia-gc-store-mode = inputs.harmonia.packages.${system}.harmonia.overrideAttrs (old: {
        pname = "harmonia-gc-store-mode";
        patches = (old.patches or [ ]) ++ harmoniaPatches ++ [ ./harmonia-gc-store-mode/test.patch ];
        nativeBuildInputs = old.nativeBuildInputs ++ [ pkgs.nix ];
        doNotPostBuildInstallCargoBinaries = true;
        buildPhase = ''
          runHook preBuild
          cargoWithProfile test --locked -p harmonia-store-gc --lib --test integration \
            -- gc:: ${storeModeTest} 2>&1 | tee result.txt
          grep -q '^test ${storeModeTest} \.\.\. ok$' result.txt

          ${lib.concatMapStrings (patch: ''
            patch -R -p1 <${patch}
          '') (lib.reverseList harmoniaPatches)}
          if cargoWithProfile test --locked -p harmonia-store-gc --test integration \
            -- ${storeModeTest} >mutant.txt 2>&1; then
            echo 'FAIL: harmonia without the patches passed' >&2
            exit 1
          fi
          grep '^test .* \.\.\. FAILED$' mutant.txt | tee failed.txt
          test "$(cat failed.txt)" = 'test ${storeModeTest} ... FAILED'
          runHook postBuild
        '';
        installPhase = ''
          mkdir -p $out
          cp result.txt mutant.txt $out/
        '';
        postInstall = "";
        meta.description = "behavioural check: harmonia-gc keeps the store directory's mode when a deletion fails, with a mutant";
      });
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        harmonia-gc-store-mode = {
          class = "medium";
          measured = false;
        };
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        inherit harmonia-gc-store-mode;
      };
    };
}
