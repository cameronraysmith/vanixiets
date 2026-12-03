# checks.x86_64-linux.vm-test-forbidden-options: flake.lib.vmTestForbiddenOptions,
# through which modules/vm-tests/default.nix fails the evaluation of a runtime
# test, names nothing for a test with the framework's defaults and names each
# of skipLint, skipTypeCheck, enableDebugHook and sshBackdoor.enable when a
# test sets it. The debug hook turns the backdoor on by default, so a test
# setting it is named for both. Evaluation only: no test is built.
{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      forbiddenOptions = self.lib.vmTestForbiddenOptions;
      probe = pkgs.testers.runNixOSTest {
        name = "vm-test-forbidden-options-probe";
        nodes = { };
        testScript = "";
      };
      setting = value: probe.extend { modules = [ value ]; };
      mutants = [
        {
          test = setting { skipLint = true; };
          named = [ "skipLint" ];
        }
        {
          test = setting { skipTypeCheck = true; };
          named = [ "skipTypeCheck" ];
        }
        {
          test = setting { enableDebugHook = true; };
          named = [
            "enableDebugHook"
            "sshBackdoor.enable"
          ];
        }
        {
          test = setting { sshBackdoor.enable = true; };
          named = [ "sshBackdoor.enable" ];
        }
      ];
      clauses = [
        {
          label = "a test with the framework's defaults sets none";
          holds = forbiddenOptions probe == [ ];
        }
      ]
      ++ map (mutant: {
        label = "a test setting ${lib.head mutant.named} is named for ${lib.concatStringsSep " and " mutant.named}";
        holds = forbiddenOptions mutant.test == mutant.named;
      }) mutants;
      failing = map (c: c.label) (lib.filter (c: !c.holds) clauses);
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        vm-test-forbidden-options = {
          class = "medium";
          measured = false;
        };
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        vm-test-forbidden-options =
          assert lib.assertMsg (
            failing == [ ]
          ) "vm-test-forbidden-options check: ${lib.concatStringsSep "; " failing}";
          pkgs.runCommand "vm-test-forbidden-options" {
            meta.description = "evaluation check: a runtime test turning off its lint or type check or turning on a debug hook is named";
          } "touch $out";
      };
    };
}
