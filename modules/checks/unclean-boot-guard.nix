# checks.x86_64-linux.unclean-boot-guard: unclean-boot-guard run through
# sequences of boots with given boot ids and clocks (unclean-boot-guard/
# cases.sh). The sequences include clean ends, one unclean end, two within the
# window (held), two just outside it, an existing hold file, a restart within
# one boot, and a missing or unreadable history. A mutant that needs one more
# unclean end than asked must fail the cases. One system: the program serves
# systemd.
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
        unclean-boot-guard = {
          class = "medium";
          measured = false;
        };
      };
      checks.unclean-boot-guard =
        let
          guard = lib.getExe self'.packages.unclean-boot-guard;
        in
        pkgs.runCommand "unclean-boot-guard" { } ''
          bash ${./unclean-boot-guard/cases.sh} ${guard}
          sed 's/>= args.count/> args.count/' ${guard} > mutant
          if cmp -s ${guard} mutant; then
            echo "unclean-boot-guard: the mutant's substitution matched nothing" >&2
            exit 1
          fi
          chmod +x mutant
          if bash ${./unclean-boot-guard/cases.sh} "$PWD/mutant" 2>/dev/null; then
            echo "unclean-boot-guard: the mutant that needs one more unclean end passed" >&2
            exit 1
          fi
          touch $out
        '';
    };
}
