# nix run .#darwin-vm-test -- run <name>, on stibnite: one darwin clone test in
# a disposable Tart clone (pkgs/by-name/darwin-vm-test). It is an app, never a
# check: a Virtualization.framework guest cannot start in the build sandbox.
{ lib, ... }:
{
  perSystem =
    { config, system, ... }:
    {
      apps = lib.optionalAttrs (system == "aarch64-darwin") {
        darwin-vm-test = {
          type = "app";
          program = lib.getExe config.packages.darwin-vm-test;
          meta.description = "Run a darwin clone test in a disposable Tart clone on stibnite";
        };
      };
    };
}
