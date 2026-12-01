# A person's Mac preferences, declared by the feature that reads them and
# merged into the flake.users submodule; values live in
# home/users/<account>/mac-defaults.nix.
{ config, lib, ... }:
{
  options.flake.users = lib.mkOption {
    type = lib.types.attrsOf (
      lib.types.submodule {
        options.macDefaults = {
          dockApps = lib.mkOption {
            type = lib.types.nullOr (
              lib.types.listOf (lib.types.enum (lib.attrNames config.flake.lib.macApplications))
            );
            default = null;
            description = "This person's Dock applications, in order, by flake.lib.macApplications name; null means flake.lib.macDockDefaultApps, read only through flake.lib.dockAppsOf. Every Mac the person is attached to installs their cask providers.";
          };
          preferences = lib.mkOption {
            type = lib.types.deferredModule;
            default = { };
            example = lib.literalExpression "{ NSGlobalDomain.KeyRepeat = 6; }";
            description = "This person's values in the option space of home-manager's targets.darwin.defaults, written at mkOverride 900 over the mac-defaults baseline; a key defined as null is left unwritten.";
          };
        };
      }
    );
  };
}
