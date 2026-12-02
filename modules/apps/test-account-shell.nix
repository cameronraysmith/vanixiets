# nix run .#test-account-shell -- [--report | -c COMMAND], as a test account
# (flake.lib.testAccounts) on its host.
{ ... }:
{
  perSystem =
    { config, lib, ... }:
    {
      apps.test-account-shell = {
        type = "app";
        program = lib.getExe config.packages.test-account-shell;
        meta.description = "Start a test account's shell without the host's shell contributions, or report what the host gives every account";
      };
    };
}
