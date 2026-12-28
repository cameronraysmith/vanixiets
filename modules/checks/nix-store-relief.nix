# checks.x86_64-linux.nix-store-relief: nix-store-relief over a stand-in disk
# and a stand-in collection (nix-store-relief/cases.py). Above 85 % one run
# starts with the caller's arguments; it helped, did not, failed, ran past its
# limit or was killed; a hold and another collection keep it from starting; and
# no second run follows too early. Each rule has a mutant that its case refuses.
# One system: the package exists on Linux only.
{ lib, ... }:
{
  perSystem =
    {
      pkgs,
      self',
      system,
      ...
    }:
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        nix-store-relief = {
          class = "medium";
          measured = false;
        };
      };
      checks.nix-store-relief =
        pkgs.runCommand "nix-store-relief"
          {
            nativeBuildInputs = [ pkgs.python3 ];
            SHELL_PROGRAM = pkgs.runtimeShell;
          }
          ''
            python3 ${./nix-store-relief/cases.py} ${lib.getExe self'.packages.nix-store-relief}
            touch $out
          '';
    };
}
