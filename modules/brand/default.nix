# Brand assets exposed at the flake level for consumption by NixOS / home-manager modules.
{ lib, ... }:
{
  options.flake.brand = {
    logo = lib.mkOption {
      type = lib.types.path;
      description = "Path to the canonical brand logo (SVG) for site-level branding.";
    };
    marks = lib.mkOption {
      type = lib.types.attrsOf lib.types.path;
      description = "The marks without letters (SVG), for places too small for the logo.";
    };
  };

  config.flake.brand = {
    logo = ./assets/logo.svg;
    marks = {
      onLight = ./assets/mark-light.svg;
      onDark = ./assets/mark-dark.svg;
      ironstar = ./assets/ironstar.svg;
    };
  };
}
