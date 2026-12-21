## Why

The offline classical reader `&admin` is retired: the post-quantum
recovery key `&recovery` replaces it as the recovery reader, and `&admin`
leaves every `.sops.yaml` rule, in the same re-encryption in which the
classical operator key `&admin-user` leaves them. The requirement on the
operator-credential files names `&admin` and only two recipients, which
was already short of the root keys and the recovery key and becomes
false without `&admin`.

## What Changes

- "Operator-credential files are encrypted to the recovery key and the
  operator identity only" lists the anchors the rule names after that
  re-encryption: the two root keys and `&recovery`. The requirement name
  is unchanged, so open changes can still refer to it.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `secret-custody-interface` (stratum: `interface`): "Operator-credential
  files are encrypted to the recovery key and the operator identity only".

## Impact

- Specs: `openspec/specs/secret-custody-interface/spec.md` at archive.
- Code: `.sops.yaml` and the reader-key registry in the same commit, with
  the re-encryption of every file that names `&admin` or `&admin-user`.
