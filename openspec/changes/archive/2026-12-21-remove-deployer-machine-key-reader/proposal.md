## Why

The fleet deployer's age key, a file on cinnabar, was a reader of the
stored machine keys of argentum, cinnabar, magnetite, pyrite and rosegold,
because `clan machines update` decrypts and uploads the target's machine
key on every deploy. cinnabar is a rented host whose disk its hosting
account can read, so that key opened, offline and with no trace on any
target, the five machine keys and through them every secret those hosts
read. The deployer now deploys without uploading anything, so it needs no
secret. Removing it as a reader is not enough: every revision of the five
stored machine keys since it became a reader is encrypted to it, so the
five machine keys are replaced, with stored copies readable only by the
two root keys and the recovery key.

## What Changes

- `repository-shape-interface`: "The host-onboarding guide lists every
  generated step with the check that enforces it" drops the
  `fleet-deployers` link from the steps; the guide says instead that a
  deploy target's machine key gets no such link, and the scenario is a
  host whose machine key has one, which `sops-correspondence` fails.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `repository-shape-interface` (stratum: `interface`): the onboarding
  guide's generated steps.

## Impact

- Specs: the main spec above at archive.
- Hosts: each of the five gets a new machine key file, written over ssh by
  `replace-keys-and-reencrypt --machine-key <host> --install-over-ssh`,
  with its current key kept second until a later change removes it.
