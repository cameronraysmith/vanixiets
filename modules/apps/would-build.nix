# nix run .#would-build -- [options] [target...]: the derivations of a commit
# that no cache has and that have a build step (pkgs/by-name/would-build).
{ ... }:
{
  perSystem =
    { config, lib, ... }:
    {
      apps.would-build = {
        type = "app";
        program = lib.getExe config.packages.would-build;
        meta.description = "List the derivations of a commit that no cache has and that have a build step, longest first";
      };
    };
}
