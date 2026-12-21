## 1. Remedy

- [x] 1.1 Name the working command in the guard's message for each host and allow `with-root-key clan vars upload <machine> --directory <dir>` — verify: `checks.x86_64-linux.darwin-machine-key-guard` and the `with-sops-identity` package tests build, each upload mutant failing `check_refusal`.

## Integration Verification

- [x] 2.1 The spec applies — verify: `openspec validate --strict` passes for `secret-custody-interface` after archive.
