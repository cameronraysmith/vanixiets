## Why

Two main specs state things that are no longer the case.

- `host-composition`'s scenario "The state versions are read" lists blackphos
  among the Macs whose state version is the one each was first set up with.
  The Mac that held the name was erased; blackphos is a reserved name with no
  machine, whose configuration is the template for the next MacBook, so no
  machine was set up with its recorded version.
- `secret-custody-interface` says `sops-correspondence` reads user
  `meta.sshKeys`, compares user anchors and clan user keys with `ssh-to-age` of
  a login key through a static table, and classifies anchors in a static
  table. The check now compares every anchor and clan user key with the
  recipients `flake.secretRotation.readerKeys` records, compares no login key
  and no host key, and keeps no table.

## What Changes

- "A Mac's state version is declared once" covers a reserved name with no
  machine, and its scenario names blackphos as such.
- The three correspondence-check requirements state what the check reads and
  compares now. The requirement names are unchanged, because the open changes
  `track-secret-rotation` and `delegate-fleet-deploys` modify the same
  requirements by name. No code changes.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `host-composition` (stratum: `behavioral`): "A Mac's state version is
  declared once".
- `secret-custody-interface` (stratum: `interface`): "The correspondence check
  runs on public data at static cost", "The correspondence check compares user
  anchors and clan user keys with login keys" and "The correspondence check
  accounts for every anchor". The trust boundary is unchanged.

## Impact

- Specs: `openspec/specs/host-composition/spec.md` and
  `openspec/specs/secret-custody-interface/spec.md` at archive.
- Code and hosts: none.
