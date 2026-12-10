# nix run .#secret-rotation-report -- [--as-of DATE] [--place P] [--json] [--github] [--omp-grants]
# Evaluates .#secretRotation of the checkout it runs in and reports what is
# due, what is unknown and what is never due. It reads only public data,
# except that --omp-grants reads the sign-in and expiry times of omp grants
# from the agent.db each probe names, on that host.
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
