# nix run .#devloop-classify-builds -- --password-file <admin password>, once
# on magnetite after the deploy that adds devloop.ci_build.project
# (pkgs/by-name/devloop-classify-builds).
{ lib, ... }:
{
  perSystem =
    { config, ... }:
    {
      apps.devloop-classify-builds = {
        type = "app";
        program = lib.getExe config.packages.devloop-classify-builds;
        meta.description = "Write the repository onto devloop.ci_build rows stored without one";
      };
    };
}
