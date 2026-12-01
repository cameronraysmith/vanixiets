# The system path and the home profile list their packages sorted by name, and
# the Brewfile its taps, brews and casks by name, so where a module sits in the
# import tree does not decide their order. Packages with the same name keep
# their definition order: the sort is stable, and with no tie-break by store
# path a nixpkgs bump cannot change which of two same-named packages comes
# first and so wins an equal-priority collision.
{ lib, ... }:
let
  # types.package also admits a store path string with context, which is not
  # a derivation and has no name.
  packageName = p: if lib.isDerivation p then lib.getName p else toString p;
  byName = a: b: packageName a < packageName b;
  sortPackages = {
    options.environment.systemPackages = lib.mkOption { apply = lib.sort byName; };
  };
  # A Brewfile entry declared by several modules is kept once when every
  # declaration has the same options, and fails evaluation, naming the entry,
  # when two differ, so a module adding a cask another module declares cannot
  # change how it installs. The Brewfile is written one section per kind, so
  # sorting within a kind cannot move a tap after the cask that needs it.
  # Entries arrive as submodules; a string entry is coerced to { name = ...; }.
  # brewfileLine renders every option of an entry, so equal lines are equal
  # entries. groupBy's attribute names list in sorted order.
  sortBrewfileList =
    kind:
    lib.mkOption {
      apply =
        entries:
        let
          byEntryName = lib.groupBy (e: e.name) entries;
          conflicting = lib.attrNames (
            lib.filterAttrs (_: same: lib.length (lib.unique (map (e: e.brewfileLine) same)) > 1) byEntryName
          );
        in
        if conflicting != [ ] then
          throw "homebrew.${kind}: ${lib.concatStringsSep ", " conflicting} declared more than once with different options"
        else
          lib.mapAttrsToList (_: lib.head) byEntryName;
    };
in
{
  flake.modules.nixos.base-package-order = sortPackages;
  flake.modules.darwin.base-package-order = {
    imports = [ sortPackages ];
    options.homebrew = {
      taps = sortBrewfileList "taps";
      brews = sortBrewfileList "brews";
      casks = sortBrewfileList "casks";
    };
  };
  flake.modules.homeManager.package-order = {
    options.home.packages = lib.mkOption { apply = lib.sort byName; };
  };
}
