## Why

The user tara is removed from the fleet, so her clan user instance
`user-tara` no longer exists, and the requirement on the clan user
instances' machine lists names an instance that is gone.

## What Changes

- "The clan user instances' machine lists are generated" names the two
  remaining instances, `user-cameron` and `user-crs58`. No other text of
  the requirement changes.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `host-user-attachment-interface` (stratum: `interface`): "The clan user
  instances' machine lists are generated".

## Impact

- Specs: `openspec/specs/host-user-attachment-interface/spec.md` at archive.
- Code and hosts: the removal of tara's user modules, secrets and registry
  entries, in the same commit.
