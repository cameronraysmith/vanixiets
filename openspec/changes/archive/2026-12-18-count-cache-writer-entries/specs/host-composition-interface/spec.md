## MODIFIED Requirements

### Requirement: One cache writer per class

`flake.modules.darwin.base` and `flake.modules.nixos.base` SHALL each receive `lib/caches.nix`'s substituters and keys from exactly one definition.

#### Scenario: A darwin host's caches are evaluated

- **WHEN** `nix.settings.substituters` is evaluated on a Mac
- **THEN** each of `lib/caches.nix`'s substituters appears once, followed by nix-darwin's `https://cache.nixos.org/`
