## 1. Scenario

- [x] 1.1 State the scenario of "One cache writer per class" without a count of substituters — verify: `openspec validate count-cache-writer-entries --strict` passes.

## Integration Verification

- [x] 2.1 The scenario holds on the Macs — verify: `nix eval .#darwinConfigurations.<host>.config.nix.settings.substituters` on stibnite and argentum lists each `lib/caches.nix` substituter once, then `https://cache.nixos.org/`.
