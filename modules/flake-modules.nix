# The flake.modules declaration, keyed: every named module carries the key
# `vanixiets/<class>/<name>`, so a configuration that reaches one value on
# several import paths applies it once.
#
# This restates flake-parts' extras/modules.nix and answers its
# "TODO: set key?": the wrapper upstream builds for each value also sets
# `key`. The declaration is the one place that sees both the class and the
# name of every value; a second declaration cannot add an `apply`, and an
# element type cannot see the name. Setting `key` on the existing wrapper adds
# no import level, so no list option is reordered. The `_file` label is
# upstream's byte for byte, which flake.lib.compositionRoutes
# (lib/composition.nix) classifies by, and `generic` stays unwrapped and
# unkeyed as upstream leaves it.
#
# The automatic key names one slot. A value exported under several names
# keeps its one identity through flake.lib.exportAs (lib/export-as.nix),
# whose keys carry no class segment and so never collide with these.
#
# On a flake-parts bump, compare this file with extras/modules.nix; if
# upstream sets a key, delete this file and import
# inputs.flake-parts.flakeModules.modules from a module under modules/.
{ lib, moduleLocation, ... }:
let
  inherit (lib)
    mapAttrs
    mkOption
    types
    ;
  inherit (lib.strings)
    escapeNixIdentifier
    ;

  addInfo =
    class: moduleName:
    if class == "generic" then
      module: module
    else
      module:
      # A function is accepted as a full module even where a submodule has
      # shorthandOnlyDefinesConfig = true, the `types.submodule` default
      # (https://github.com/hercules-ci/flake-parts/issues/326).
      { ... }:
      {
        key = "vanixiets/${class}/${moduleName}";
        _class = class;
        _file = "${toString moduleLocation}#modules.${escapeNixIdentifier class}.${escapeNixIdentifier moduleName}";
        imports = [ module ];
      };
in
{
  options = {
    flake.modules = mkOption {
      type = types.lazyAttrsOf (types.lazyAttrsOf types.deferredModule);
      description = ''
        Groups of modules published by the flake.

        The outer attributes declare the [`class`](https://nixos.org/manual/nixpkgs/stable/#module-system-lib-evalModules-param-class) of the modules within it.
        The special attribute `generic` does not declare a class, allowing its modules to be used in any module class.
      '';
      apply = mapAttrs (k: mapAttrs (addInfo k));
    };
  };
}
