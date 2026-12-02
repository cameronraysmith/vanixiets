# checks.aarch64-darwin.darwin-vm-test-evaluates-<name>: the darwin clone test
# darwinVmTests.aarch64-darwin.<name> evaluates, with every mutant and every
# exercised package. Each check is a text file of those drvPaths with the
# string context discarded, as checks/vm-test-evaluates.nix does for vmTests:
# building it builds nothing of the test, and one that stops evaluating fails
# its own check, naming it. A mutant whose toplevel and exercised packages
# equal the test's changes nothing the script could fail on, so it throws,
# naming it. testSizes.checks lists them literally beside the test's own
# testSizes.darwinVmTests entry.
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
      drvPaths = v: [ v.toplevel.drvPath ] ++ map (p: p.drvPath) (builtins.attrValues v.exercised);
      evaluated =
        name: test:
        let
          tested = drvPaths test.variants.default;
          unchanged = lib.filter (m: drvPaths test.variants.${m} == tested) (
            lib.remove "default" (lib.attrNames test.variants)
          );
        in
        lib.throwIf (unchanged != [ ])
          "darwinVmTests.${system}.${name}: mutant ${lib.concatStringsSep ", " unchanged} has the test's own toplevel and exercised packages; a mutant must change one of them"
          (lib.unique (lib.concatMap drvPaths (builtins.attrValues test.variants)));
    in
    {
      checks = lib.optionalAttrs (system == "aarch64-darwin") (
        lib.mapAttrs' (
          name: test:
          lib.nameValuePair "darwin-vm-test-evaluates-${name}" (
            pkgs.writeText "darwin-vm-test-evaluates-${name}" (
              builtins.addErrorContext "while evaluating darwinVmTests.${system}.${name} (checks.${system}.darwin-vm-test-evaluates-${name})" (
                builtins.unsafeDiscardStringContext (lib.concatLines (evaluated name test))
              )
            )
          )
        ) config.darwinVmTests
      );
    };
}
