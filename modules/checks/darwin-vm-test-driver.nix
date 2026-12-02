# checks.aarch64-darwin.darwin-vm-test-driver: the darwin clone tests' runner
# keeps its promises without a VM. TartMachine, a subclass of an internal
# class of nixpkgs' test driver, is run in the build sandbox against a stub
# tart (pkgs/by-name/darwin-vm-test/driver_check.py), so a nixpkgs bump that
# changes the driver fails a pull request rather than a hand run on stibnite.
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
          PYTHONPATH=${app}/lib/darwin-vm-test:${app.pythonPath} ${app.python.interpreter} ${app.driverCases} \
            ${lib.getExe app} ${app.config}
          touch $out
        '';
      };
    };
}
