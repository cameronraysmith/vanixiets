# checks.x86_64-linux.vm-test-forbidden-options: flake.lib.vmTestForbiddenOptions
# names nothing for a test with the framework's defaults, nor for one that
# reads each pipe to its end. It names what a test has of these: skipLint,
# skipTypeCheck, enableDebugHook, sshBackdoor.enable, and a pipe into a
# program that leaves early. The debug hook turns the backdoor on by default, so a test setting it
# is named for both. modules/vm-tests/default.nix uses vmTestForbiddenOptions to
# fail the evaluation of a runtime test that has any of them.
# Evaluation only: no test is built.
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
      script = text: setting { testScript = lib.mkForce text; };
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
      ]
      ++
        map
          (reader: {
            test = script ''machine.succeed("journalctl | ${reader}")'';
            named = [ "a pipe into grep -q, grep -m or head" ];
          })
          [
            "grep -q text"
            "grep -qF text"
            "grep -Fq text"
            "grep -m1 text"
            "head -n 1"
          ];
      clauses = [
        {
          label = "a test with the framework's defaults sets none";
          holds = forbiddenOptions probe == [ ];
        }
        {
          label = "a test that reads each pipe to its end has none";
          holds =
            forbiddenOptions (
              script ''machine.succeed("journalctl | grep -F text >/dev/null; journalctl | sed -n 1p; grep -q text file")''
            ) == [ ];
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
        vm-test-forbidden-options.class = "small";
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
