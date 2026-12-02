# checks.aarch64-darwin.darwin-vm-test-driver: the darwin clone tests' runner
# keeps its promises without a VM. Every darwinVmTests script must compile,
# and TartMachine, a subclass of an internal class of nixpkgs' test driver,
# is run in the build sandbox against a stub tart
# (pkgs/by-name/darwin-vm-test/driver_check.py), so a nixpkgs bump that
# changes the driver fails a pull request rather than a hand run.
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
      onDarwin = system == "aarch64-darwin";
      app = config.packages.darwin-vm-test;
      scripts = lib.mapAttrsToList (name: test: {
        inherit name;
        file = pkgs.writeText "darwin-vm-test-script-${name}.py" test.script;
      }) config.darwinVmTests;
    in
    {
      # No nixbot run backs a class.
      testSizes.checks = lib.optionalAttrs onDarwin {
        darwin-vm-test-driver = {
          class = "medium";
          measured = false;
        };
      };
      checks = lib.optionalAttrs onDarwin {
        darwin-vm-test-driver = pkgs.runCommand "darwin-vm-test-driver" { } ''
          export HOME=$TMPDIR
          ${lib.concatMapStrings (s: ''
            ${app.python.interpreter} -c 'import sys; compile(open(sys.argv[1]).read(), sys.argv[2], "exec")' \
              ${s.file} darwinVmTests.${system}.${s.name}.script ||
              { echo "the script of darwinVmTests.${system}.${s.name} does not compile" >&2; exit 1; }
          '') scripts}
          PYTHONPATH=${app}/lib/darwin-vm-test:${app.pythonPath} ${app.python.interpreter} ${app.driverCases} \
            ${lib.getExe app} ${app.config}
          touch $out
        '';
      };
    };
}
