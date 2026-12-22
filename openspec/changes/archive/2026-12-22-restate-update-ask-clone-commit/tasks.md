## 1. Fetched commit

- [x] 1.1 Fetch origin's main in the program and through the recipe, and refuse when the fetch fails — verify: `checks.x86_64-linux.clan-update-ask` builds, with its `stale-ref`, `fetch-fails`, `recipe-stale-ref` and `recipe-fetch-fails` cases and their mutants.

## Integration Verification

- [x] 2.1 The spec applies — verify: `openspec validate --strict` passes for `repository-shape-interface` after archive.
