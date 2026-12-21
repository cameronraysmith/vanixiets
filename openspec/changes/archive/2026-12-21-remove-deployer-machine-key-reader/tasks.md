## 1. Remedy

- [x] 1.1 Remove the `fleet-deployers` link from the five machine keys, fail `sops-correspondence` on any secret that names the group or the deployer's key, and add `--install-over-ssh` to `replace-keys-and-reencrypt --machine-key` — verify: the `replace-machine-key` package tests build with their mutants failing.
- [ ] 1.2 Replace the five machine keys with `replace-keys-and-reencrypt --machine-key <host> --install-over-ssh` — verify: `sops-correspondence` builds.

## Integration Verification

- [ ] 2.1 The spec applies — verify: `openspec validate --strict` passes for `repository-shape-interface` after archive.
