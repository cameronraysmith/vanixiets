# nix run .#devloop-classify-builds -- --password-file <admin password>, once
# on magnetite after each deploy that changes the ci_build export query
# (pkgs/by-name/devloop-classify-builds).
{ lib, ... }:
{
  perSystem =
    { config, ... }:
    {
      apps.devloop-classify-builds = {
        type = "app";
        program = lib.getExe config.packages.devloop-classify-builds;
        meta.description = "Write the repository, commit and pull-request number onto devloop.ci_build rows stored without them";
      };
    };
}
