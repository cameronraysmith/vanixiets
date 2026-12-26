# flake.lib.pluginGroups: the plugin groups of lib/_plugin-groups.nix. Packages
# under pkgs/by-name import that file directly, since callPackage gives them no
# flake arguments.
{
  flake.lib.pluginGroups = import ./_plugin-groups.nix;
}
