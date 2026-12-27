# exportAs: one module exported under several flake.modules names with one
# identity.
#
# Every named module is keyed `vanixiets/<class>/<name>` by the flake.modules
# declaration (modules/flake-modules.nix), so one name reached on several
# import paths is applied once. That key is per name: one value exported under
# two names, say the `terminal` aggregate and `jq`, still carries two keys and
# is applied twice when a configuration imports both. exportAs gives such a
# value one key, `vanixiets/<key>`, on the module itself, which makes the
# module system apply it once however many of its names a configuration
# imports.
#
#   flake.modules.homeManager = config.flake.lib.exportAs {
#     key = "jq";
#     names = [ "terminal" "jq" ];
#     module = { ... }: { programs.jq.enable = true; };
#   };
#
# The key is added to the module itself, not by wrapping it in a parent
# `{ key; imports = [ module ]; }`. Such a parent is one more level of nesting.
# The module system collects imports breadth first (builtins.genericClosure in
# nixpkgs lib/modules.nix filterModules), so that level would move the
# module's definitions behind those of its new cousins and reorder every list
# option it extends. A function module is therefore wrapped in a function with
# the same arguments whose result carries the key, which the module system
# reads from the applied module as it does from an attrset module. A
# parameterised module's key carries its parameter, `<name>?<param>=<value>`
# (`git?full=true`), so two parameter values stay two modules.
{ lib, ... }:
{
  flake.lib.exportAs =
    {
      key,
      names,
      module,
    }:
    let
      withKey = m: m // { key = "vanixiets/${key}"; };
      keyed =
        if lib.isFunction module then
          lib.setFunctionArgs (args: withKey (module args)) (lib.functionArgs module)
        else
          withKey module;
    in
    lib.genAttrs names (_: keyed);
}
