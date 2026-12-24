# nix-unit structural invariants

A build proves that a package compiles, not that it has a check; evaluating a machine proves that it is well-typed, not that it agrees with the inventory.
An invariant covers such a relation between outputs that people define independently.

Add one when the failure is "it builds, and something is missing or inconsistent that only a deployment would show".
Add none when the module system already reports it as a type error, or when the assertion only restates that an attribute exists.

## Package-to-check coverage

```nix
let
  packageNames = builtins.attrNames self.packages.${system};
  checkNames = builtins.attrNames self.checks.${system};

  # Each exclusion says why the package has no check of its own name.
  exclusions = [
    "default" # alias
    "release" # tested through its constituents
  ];
in
{
  testPackageCheckCoverage = {
    expr = lib.subtractLists (exclusions ++ checkNames) packageNames;
    expected = [ ];
  };
}
```

The failure names the packages without a check.

## The pattern

Enumerate set A, enumerate set B, assert the relation, list the exclusions.

- Enumerate explicitly, and fail when an enumeration is empty, so that a missing output does not pass.
- Give each exclusion its reason in a comment.
- Make the failure name the items.

It fits any such pair: machines and deployment targets, users and their secrets, modules in a directory and the import list.

## Invariants of a fleet repository

Define them on one system, because their result does not depend on it.

- **Machine names agree.** Every source that names machines (a machine-to-system map, the clan inventory, `clan.machines`, `nixosConfigurations`, `darwinConfigurations`, the per-class directories) names the same ones.
  Write these as `assert` expressions on the module that defines the per-machine checks, so that drift fails evaluation.
- **The machine set is pinned.** A literal list of machines and their classes catches one that was dropped from every source at once.
- **Home configurations are pinned** by their `"<user>@<system>"` names.
- **Exported home modules are not empty.** Put an empty and a filled example in the same comparison, so that a predicate that always answers true fails.
- **Secrets are encrypted.** Every file under `secrets/` and every clan vars `secret` file has top-level `sops` metadata, an `ENC[...]` MAC, and no plaintext value outside the declared unencrypted keys.
- **Firewall rules follow roles.** A configuration has a rule such as an MSS clamp exactly when it holds the overlay-network role that needs it.
