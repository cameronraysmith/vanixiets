## 1. Withdrawal

- [x] 1.1 Delete `modules/system/stibnite-session.nix`, its imports on magnetite and stibnite, stibnite's `services.stibnite-session-host` setting and the generator's committed files — verify: by stock evaluation, stibnite's `crs58` authorized keys differ from the parent's only by the session key, and magnetite's `nix.buildMachines` and stibnite's builder side are unchanged.
- [x] 1.2 Drop the session assertion from `nix-builders-wiring` and the registry entry — verify: `checks.x86_64-linux.nix-builders-wiring` and `checks.x86_64-linux.secret-rotation-registry` build, and `nix-builders-wiring` fails on a tree that gives stibnite a `nixbuild` account and on one that gives magnetite a `nix-remote-build` generator.

## Integration Verification

- [x] 2.1 The specs apply — verify: `openspec validate --strict` passes for the three modified capabilities after archive.
- [x] 2.2 The source search holds — verify: the `.nix` files under `modules/system`, `modules/nixos`, `modules/darwin`, `modules/home`, `modules/clan` and `modules/machines` have no non-comment hit for `nixosConfigurations.`, `darwinConfigurations.` or a `flake` module argument, and a throwaway tree adding a read of `inputs.self.nixosConfigurations.magnetite` to stibnite's machine module is reported.
