## 1. Requirements

- [x] 1.1 State "A Mac's state version is declared once" with blackphos as a reserved name with no machine — verify: `openspec validate restate-stale-host-and-custody-specs --strict` passes.
- [x] 1.2 State the correspondence check's reads, its comparison and its anchor accounting from the registry — verify: the same validation passes.

## Integration Verification

- [x] 2.1 The state-version scenario holds — verify: `flake.fleet.hosts.<host>.stateVersion` is 4 for argentum, blackphos, rosegold and stibnite.
- [x] 2.2 The correspondence requirements hold — verify: `checks.x86_64-linux.sops-correspondence` builds, and its `user-anchor` and `unregistered-anchor` mutants fail naming `raquel-user` and `stranger`.
