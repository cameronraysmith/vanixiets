## Why

The fleet deployer now deploys a host without `clan machines update`: it
uploads nothing to the target, so it no longer installs a machine key.
The darwin activation guard told a Mac whose key file is missing or
differs to install the key with a deploy through the fleet deployer, and
the main spec's scenario for argentum names `fleet-deploy argentum`; both
would send the person to a command that cannot install the key.

## What Changes

- `secret-custody-interface`: "The `.#darwin` app refuses activation
  without the host's machine key" names, on a Mac other than stibnite, the
  two commands a person with a root key installs the key with: the hand
  deploy `just host update-ask <host>`, which uploads it, or
  `with-root-key clan vars upload <host> --directory <dir>` followed by
  installing `<dir>/key.txt` on the host as root. The scenario for a
  missing key file on argentum names both and no longer names the fleet
  deployer.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `secret-custody-interface` (stratum: `interface`): the remedy the
  darwin activation guard names on a Mac the fleet deployer deploys.

## Impact

- Specs: the main spec above at archive.
- Hosts: none until the next activation of argentum or rosegold, whose
  guard message changes.
