# nix run .#planning-diagrams -- validate|serve|pdf|gen, from anywhere in the
# repository: validate, serve and render the LikeC4 planning diagrams under
# docs/notes/planning/ (see its README.md).
{ ... }:
{
  perSystem =
    { config, lib, ... }:
    {
      apps.planning-diagrams = {
        type = "app";
        program = lib.getExe config.packages.planning-diagrams;
        meta.description = "Validate, serve and render the LikeC4 planning diagrams under docs/notes/planning";
      };
    };
}
