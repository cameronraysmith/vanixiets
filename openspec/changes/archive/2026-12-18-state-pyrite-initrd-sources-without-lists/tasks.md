## 1. Scenarios

- [x] 1.1 State the three scenarios without naming `initrd-networking` or quoting cinnabar's module list — verify: `openspec validate state-pyrite-initrd-sources-without-lists --strict` passes.

## Integration Verification

- [x] 2.1 The scenarios hold — verify: `nix eval` of `nixosConfigurations.pyrite.config.boot.initrd.network.enable` is `false`, and `nixosConfigurations.cinnabar.config.boot.initrd.kernelModules` contains `dm_mod` and `zfs`.
