## 1. Requirements

- [x] 1.1 State "The clan user instances' machine lists are generated" for `user-cameron` and `user-crs58` — verify: `openspec validate remove-user-tara --strict` passes.

## Integration Verification

- [x] 2.1 The requirement holds — verify: `modules/clan/inventory/services/users` holds no `tara.nix`, and `rg -n 'roles.default.machines\."' modules/clan/inventory/services/users` finds nothing.
