# The fleet obligation secret-rotation-entries: every generator a host's
# configuration declares has a registry entry, `vars:<generator>` or a
# `vars:<generator>/<file>` entry for each of its files. The entry goes
# beside the module that declares the generator; for a generator a clan
# service declares, in the inventory file that instances that service
# (modules/clan/inventory/services/); for one clan-core itself declares on
# every NixOS machine, in modules/lib/secret-rotation/clan-core.nix. The
# judge reads the registry's keys only, never `resolved`, and the host's
# generator names through the secret backend.
{ config, lib, ... }:
let
  enteredOf =
    keys:
    lib.genAttrs (lib.unique (
      map (key: lib.head (lib.splitString "/" (lib.removePrefix "vars:" key))) (
        lib.filter (lib.hasPrefix "vars:") keys
      )
    )) (_: true);

  missing =
    { generators, entered }:
    map (
      generator:
      "generator ${generator} has no entry: add vars:${generator} beside the module or clan inventory file declaring it (modules/lib/secret-rotation/entries.nix)"
    ) (lib.filter (generator: !(entered ? ${generator})) generators);

  problems =
    { generators, keys }:
    missing {
      inherit generators;
      entered = enteredOf keys;
    };

  registryEntered = enteredOf (lib.attrNames config.flake.secretRotation.secrets);
in
{
  flake.lib.secretRotationEntries = { inherit problems; };

  fleetObligations.secret-rotation-entries.failures =
    _: hostConfig:
    missing {
      generators = lib.attrNames (config.flake.lib.secretsBackend.generatorsOf hostConfig);
      entered = registryEntered;
    };
}
