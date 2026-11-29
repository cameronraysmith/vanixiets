# nix run .#docs-diagrams -- build|topology, from the repository root.
{ ... }:
{
  perSystem =
    { config, lib, ... }:
    {
      apps.docs-diagrams = {
        type = "app";
        program = lib.getExe config.packages.docs-diagrams;
        meta.description = "Compile the docs diagrams to optimized SVG, or regenerate the committed fleet map from flake.lib.fleetTopology";
      };
    };
}
