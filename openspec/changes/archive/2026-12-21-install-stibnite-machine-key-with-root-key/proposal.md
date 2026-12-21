## Why

stibnite's stored machine key had crs58's home key on stibnite among its
readers, so that the account could install the key with
`clan vars upload stibnite`. That home key is a file in the account, so
any process of the account could decrypt stibnite's machine key from the
repository and through it every secret stibnite's system reads, which on
the running machine only root and service accounts read. The SSH form of
`clan vars upload stibnite` also cannot work on stibnite, which cannot
reach its own mesh address. stibnite's machine key is now read only by
the root keys and the recovery key and is installed with a root key from
a local directory, the way a switched-off machine is installed. The
activation guard names, for each host, the command that installs its
key; the main spec still names `clan vars upload <host>` for every host.

## What Changes

- `secret-custody-interface`: "The `.#darwin` app refuses activation
  without the host's machine key" names the command that installs the
  key on that host: on stibnite `with-root-key clan vars upload stibnite
  --directory <dir>` followed by `sudo install` of `<dir>/key.txt`, and on
  a host the fleet deployer deploys, its deploy. The scenario for a
  missing key file on argentum names the fleet deployer's deploy, and a
  scenario for stibnite is added.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `secret-custody-interface` (stratum: `interface`): the remedy the
  darwin activation guard names.

## Impact

- Specs: the main spec above at archive.
- Hosts: none until the next activation of a Mac, whose guard message
  changes; stibnite's machine key loses its home-key reader when the
  person re-encrypts it with a root key.
