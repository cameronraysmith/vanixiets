## 1. Statements

- [x] 1.1 State the scenario "The attachments are listed" without enumerating attachments — verify: `openspec validate state-attachments-without-host-list --strict` passes.
- [x] 1.2 State A121's evidence without a host list — verify: the same validation passes.

## Integration Verification

- [x] 2.1 The scenario holds — verify: `nix eval --json .#fleet.hosts --apply 'hs: builtins.mapAttrs (_: h: builtins.attrNames h.users) hs'` matches the `users` entries of `modules/lib/host-users.nix`, and `flake.lib.hostsOfAccount` of each listed account returns the hosts listing it.
- [x] 2.2 The evidence holds — verify: `hm-sops-bridge.users` of every NixOS configuration names only `cameron`, whose bridge key is crs58's.
