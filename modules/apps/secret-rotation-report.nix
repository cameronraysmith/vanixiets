# nix run .#secret-rotation-report -- [--as-of DATE] [--place P] [--json] [--github]
# Evaluates .#secretRotation of the checkout it runs in and reports what is
# due, what is unknown and what is never due, reading only public data.
{ ... }:
{
  perSystem =
    { config, lib, ... }:
    {
      apps.secret-rotation-report = {
        type = "app";
        program = lib.getExe config.packages.secret-rotation-report;
        meta.description = "Report which managed secrets are due for rotation and which questions about them are open";
      };
    };
}
