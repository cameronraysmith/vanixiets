# nix run .#test-account-reset -- app <name> | home, as a logged-out test
# account (flake.lib.testAccounts) on its host.
{ ... }:
{
  perSystem =
    { config, lib, ... }:
    {
      apps.test-account-reset = {
        type = "app";
        program = lib.getExe config.packages.test-account-reset;
        meta.description = "Reset one application's state, or the whole home, of a test account that is logged out";
      };
    };
}
