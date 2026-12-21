## Why

The classical operator key `&admin-user` stops reading secrets: every
file is re-encrypted once so that only post-quantum keys read it, the
two YubiKey root keys and the recovery key `&recovery` read every file,
and each home, machine and runner reads its own files with a key of its
own. Four live requirements state the earlier arrangement: the operator
identity as a reader of every file and of the operator credentials, a
rule that every creation rule lists `*admin-user`, a darwin machine-key
file that holds exactly one identity, and a ban on any tool that writes
reader keys into the repository.

## What Changes

- `secret-custody`: "Operator credentials are readable only by the
  operator" names the root keys and the recovery key as the only
  readers. "The operator identity can read every secret file" states
  that those three keys read every file, that no other key does, that
  every reader is post-quantum, and that a switched-off machine's key
  has no other reader; it keeps its name, because the open change
  `delegate-fleet-deploys` modifies it by name. "A workstation's
  personal key is derived from the person's SSH key in the key store"
  states the convention the re-encryption follows: a key generated in
  each home on each workstation, recorded in the registry and never
  copied; it keeps its name, because the open change
  `track-secret-rotation` modifies it by name. "No maintenance tool
  rewrites readers or host identities from an external source" keeps
  its ban on the key store and on private key material, and admits one
  tool that writes public halves the operator's own key-generation
  commands produced in the same procedure.
- `secret-custody-interface`: "No rule names the retired development
  key, and every rule names the operator identity" is renamed and names
  the three retired anchors and the three keys every rule lists. "The
  `.#darwin` app refuses activation without the host's machine key"
  admits a key file of two identities whose first is the recorded
  post-quantum key. Four requirements are added for the programs of
  the re-encryption: `apply-public-halves`, `reencrypt-all`,
  `compare-reencrypted`, and `replace-keys-and-reencrypt`, the one
  command that makes the stored keys and runs the other three.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `secret-custody` (stratum: `behavioral`): the four requirements
  named above.
- `secret-custody-interface` (stratum: `interface`): the two
  requirements named above, and four added.

## Impact

- Specs: `openspec/specs/secret-custody/spec.md` and
  `openspec/specs/secret-custody-interface/spec.md` at archive.
- Code: `.sops.yaml`, the reader-key registry, the darwin machine-key
  guard and its check, and the package `reader-reencryption` with its
  package tests, in the same commit as the re-encryption of every file
  under `secrets/`, `sops/secrets/` and `vars/`.
- The open change `delegate-fleet-deploys` still modifies "The operator
  identity can read every secret file" against the earlier text; its
  delta is rewritten against this text before it is archived.
