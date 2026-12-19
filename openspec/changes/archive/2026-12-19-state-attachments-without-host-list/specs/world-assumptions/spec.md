## MODIFIED Requirements

### Requirement: A121 — A Bitwarden SSH key item carries its key pair in the sshKey fields

It is true of Bitwarden's SSH key item type, independent of what this fleet builds, that `bw get item <name>` for such an item returns JSON whose `.sshKey.privateKey` holds the OpenSSH private key and `.sshKey.publicKey` the public key.
A requirement relying on this assumption SHALL name it.

**Evidence**: `justfile` `provision-bridge-key` reads these fields and produced `secrets/bridge/crs58-age-key.enc` and `secrets/bridge/tara-age-key.enc`. A person's decrypted bridge key is used by the NixOS hosts on which that person has an attachment with `sopsBridge`; on 2026-12-19 those hosts installed crs58's key alone, as no host attached tara. The diagnosis of 2026-11-16 confirmed the field names on the operator's vault. This evidence is observational, not from Bitwarden's source; the client choice is being researched separately and may replace `bw`.

#### Scenario: The item shape changes
- **WHEN** the key-store client in use returns the key pair under other fields, or a key item stops carrying the private key
- **THEN** this assumption is void, and the `secret-custody` requirement `A workstation's personal key is derived from the person's SSH key in the key store` loses its documented procedure until the procedure is updated

