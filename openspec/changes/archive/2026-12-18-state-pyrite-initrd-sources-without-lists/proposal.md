## Why

Three scenario lines in `apple-laptop-hardware-support` name the module
`initrd-networking` or quote cinnabar's initrd module list. The rented hosts
no longer run an initrd SSH server, so the module is gone and cinnabar's list
has changed, and the lines are false although the requirements they
illustrate still hold.

## What Changes

- "the profile supplies the modules that base does not": the fleet's
  contributions to `boot.initrd.kernelModules` reach only the hosts that
  import a cloud provider aspect, which pyrite does not, instead of naming
  `initrd-networking`.
- "mkForce on the module list is a lockout, not a cleanup": cinnabar's list
  contains `dm_mod` and `zfs`, which no profile supplies, instead of a quoted
  list.
- "initrd SSH is disabled without touching the module list": no module pyrite
  imports sets `boot.initrd.network.enable`, instead of naming
  `initrd-networking`.
- No code changes.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `apple-laptop-hardware-support` (stratum: `interface`): the three scenarios
  above. The requirements and their trust boundary are unchanged: each
  property is an evaluated option of pyrite's or cinnabar's configuration.

## Impact

- Specs: `openspec/specs/apple-laptop-hardware-support/spec.md` at archive.
- Code and hosts: none.
