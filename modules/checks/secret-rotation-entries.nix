# checks.x86_64-linux.secret-rotation-entries-judge: the judge of the fleet
# obligation secret-rotation-entries (modules/lib/secret-rotation/entries.nix)
# accepts a host whose every generator is entered whole or by one of its
# files, and finds exactly one problem when a generator has no entry, when
# only a longer generator name is entered, and when a file of a longer
# generator name is entered. The fixtures are literals, so no host is
# evaluated here.
{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      generators = [
        "alpha"
        "beta"
        "bundle"
      ];
      keys = [
        "vars:alpha"
        "vars:beta"
        "vars:bundle/token"
        "vars:bundle/secrets"
        "sops:alpha"
        "legacy:secrets/shared.yaml#beta"
      ];
      cases = {
        accepted = {
          inherit keys;
          problems = 0;
        };
        generatorMissing = {
          keys = lib.remove "vars:beta" keys;
          problems = 1;
        };
        lastFileEntryMissing = {
          keys = lib.subtractLists [
            "vars:bundle/token"
            "vars:bundle/secrets"
          ] keys;
          problems = 1;
        };
        longerNameOnly = {
          keys = lib.remove "vars:alpha" keys ++ [ "vars:alpha-extra" ];
          problems = 1;
        };
        fileOfLongerName = {
          keys = lib.remove "vars:beta" keys ++ [ "vars:beta-extra/token" ];
          problems = 1;
        };
        otherStoreOnly = {
          keys = lib.remove "vars:alpha" keys;
          problems = 1;
        };
      };
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.secret-rotation-entries-judge = {
        class = "medium";
        measured = false;
      };
      checks.secret-rotation-entries-judge = self.lib.mkJudgeCheck pkgs {
        name = "secret-rotation-entries-judge";
        judge =
          case:
          self.lib.secretRotationEntries.problems {
            inherit generators;
            inherit (case) keys;
          };
        inherit cases;
      };
    };
}
