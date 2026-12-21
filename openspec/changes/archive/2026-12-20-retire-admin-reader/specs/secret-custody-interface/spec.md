## MODIFIED Requirements

### Requirement: Operator-credential files are encrypted to the recovery key and the operator identity only

The `.sops.yaml` creation rule matching `secrets/shared.yaml`, `secrets/test.yaml` and `secrets/services/*.yaml` SHALL list exactly the anchors `&root-stibnite-32720546`, `&root-pyrite-32720759` and `&recovery`, and each tracked file matching it SHALL carry exactly the three corresponding age recipients.

#### Scenario: The narrowed files are read for recipients
- **WHEN** `yq '.sops.age[].recipient'` is read from `secrets/shared.yaml` and `secrets/test.yaml`
- **THEN** each prints exactly the `&root-stibnite-32720546`, `&root-pyrite-32720759` and `&recovery` age keys

#### Scenario: A removed identity attempts decryption
- **WHEN** `sops -d secrets/shared.yaml` runs with `SOPS_AGE_KEY_FILE` holding only the `&dev` identity
- **THEN** sops exits non-zero, while the same command with a root key or the recovery key succeeds
