# Catppuccin theme configuration
# Extracted from vanixiets/modules/home/all/terminal/default.nix lines 302-303
{ config, inputs, ... }:
{
  # Two aggregates need the upstream module: `core` sets the global theme
  # below, and `shell/tmux.nix` sets `catppuccin.tmux`. Importing the same
  # attrset module from both files applies it twice, because the module system
  # deduplicates on `key` and an anonymous import is assigned a fresh one, and
  # the second application redefines the tmux plugin. Exporting one value with
  # an explicit key makes the two imports collapse into one.
  #
  # Every importer states its enrollment choice, because the upstream module
  # warns until `catppuccin.autoEnable` carries a definition at any priority
  # other than the option default's 1500 (<catppuccin>/modules/global.nix:20,
  # 92). mkDefault is priority 1000, so it silences the warning while `core`'s
  # normal-priority `true` below still wins.
  #
  # The module is imported by path, the form upstream documents for use
  # without flakes. The flake's homeModules.catppuccin wraps the same path in
  # a module that sets a mkDefault catppuccin.sources from the input's own
  # nixpkgs, and applying it forces that nixpkgs source on every evaluation of
  # a home. The two forms build the same ports only because `core` below
  # defines `sources` at normal priority, which discards the wrapper's
  # mkDefault, and the option's `apply` merges that definition over a default
  # built from the home's own pkgs. Without that definition the wrapper would
  # take every port from the input's nixpkgs and this path form from ours.
  flake.lib.catppuccinHomeModule = {
    key = "vanixiets/catppuccin-home-module";
    imports = [
      "${inputs.catppuccin}/modules/home-manager"
      (
        { config, lib, ... }:
        {
          catppuccin.autoEnable = lib.mkDefault config.catppuccin.enable;
        }
      )
    ];
  };

  flake.modules.homeManager.core = {
    imports = [ config.flake.lib.catppuccinHomeModule ];

    # Global catppuccin theme enable
    # Individual programs (tmux, bat, etc.) will use this theme automatically
    catppuccin = {
      enable = true;
      autoEnable = true;
      flavor = "mocha";

      # The default sources are build outputs read at evaluation (IFD);
      # the same upstream revs' committed themes/ come from flake inputs.
      sources = {
        bottom = "${inputs.catppuccin-bottom}/themes";
        starship = "${inputs.catppuccin-starship}/themes";
      };
    };
  };
}
