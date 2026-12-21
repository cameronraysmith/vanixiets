## 1. Requirements

- [x] 1.1 State the operator-credential rule's anchors without `&admin` and without the operator key — verify: `openspec validate retire-admin-reader --strict` passes.

## Integration Verification

- [ ] 2.1 The requirement holds — verify: after the re-encryption, `yq '.sops.age[].recipient'` of `secrets/shared.yaml` and `secrets/test.yaml` prints exactly the recipients of both root keys and `&recovery`, and `checks.x86_64-linux.sops-correspondence` builds.
