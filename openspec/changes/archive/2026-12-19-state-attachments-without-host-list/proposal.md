## Why

Detaching tara from galena and scheelite made two statements false: the
scenario "The attachments are listed" names her on both hosts, and A121's
evidence says the NixOS hosts use her bridge key. The requirements they
illustrate still hold.

## What Changes

- The scenario "The attachments are listed" no longer enumerates the
  attachments: each host lists the accounts attached to it in
  `modules/lib/host-users.nix`, and `flake.lib.hostsOfAccount` agrees with
  those lists. No code changes.
- A121's evidence says a person's bridge key is used by the NixOS hosts
  that attach that person with `sopsBridge`, and records that only crs58's
  key is installed today.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `host-user-attachment-interface` (stratum: `interface`): the scenario
  "The attachments are listed" of "The attachment field on the host
  entity". The trust boundary is unchanged.
- `world-assumptions` (stratum: `world`): the evidence of A121. The
  assumption itself is unchanged.

## Impact

- Specs: `openspec/specs/host-user-attachment-interface/spec.md` and
  `openspec/specs/world-assumptions/spec.md` at archive.
- Code and hosts: none.
