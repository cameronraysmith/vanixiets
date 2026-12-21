## 1. Requirements

- [x] 1.1 State the readers of every file, the retired anchors, the two-identity machine-key file, the home key generated on each workstation and the one tool that writes public halves — verify: `openspec validate retire-operator-reader --strict` passes.
- [x] 1.2 Hold the four programs to their requirements — verify: `checks.x86_64-linux.package-reader-reencryption-test-apply-public-halves`, `checks.x86_64-linux.package-reader-reencryption-test-reencrypt-all`, `checks.x86_64-linux.package-reader-reencryption-test-compare-reencrypted`, `checks.x86_64-linux.package-reader-reencryption-test-replace-keys-and-reencrypt` and `checks.x86_64-linux.darwin-machine-key-guard` build, each mutant failing as its check requires.

## Integration Verification

- [ ] 2.1 The requirements hold of the tree — verify: after the re-encryption, no file under `secrets/`, `sops/secrets/` or `vars/` names a recipient other than `age1pq1…` or `age1tagpq1…`, and `checks.x86_64-linux.sops-correspondence` and `checks.x86_64-linux.secret-rotation-registry` build.
