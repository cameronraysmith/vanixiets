# nix run .#test-account-reset -- app <name> | home, as a logged-out test
# account (flake.lib.testAccounts) on its host. The program is the gate
# (pkgs/by-name/test-account-reset-gate): it runs the reset only after a
# darwin clone run of darwin-test-account-reset passed that exact build. No
# clone test of that name is defined, so it refuses every run.
{ lib, ... }:
{
  perSystem =
    { config, system, ... }:
    {
      apps = lib.optionalAttrs (system == "aarch64-darwin") {
        test-account-reset = {
          type = "app";
          program = lib.getExe config.packages.test-account-reset-gate;
          meta.description = "Reset one application's state, or the whole home, of a test account that is logged out, once a clone run passed the reset";
        };
      };
    };
}
