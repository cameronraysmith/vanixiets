# omp fastembed runtime

This is the runtime directory omp installs on first use of local embeddings, built ahead of time for x86_64-linux from a pinned `bun.lock` and patched so its native addons find their libraries in the store.
The omp home module links it at `passthru.homeTarget`, `~/.omp/cache/fastembed-runtime/<versionKey>`, where omp finds it installed and so neither reaches the npm registry nor installs anything.
On other systems the package is null and omp installs the runtime itself.

## Contract with omp

omp decides the runtime: its key, the `package.json` it writes and the packages it probes before installing.
`package.json` here must be byte for byte the manifest omp writes, and `passthru.versionKey` the key omp derives from it.
Renovate is told not to update `package.json`, because a newer fastembed than omp asks for would sit under a key omp never reads.

`checks.x86_64-linux.omp-fastembed-runtime` holds this to the omp the home installs by running omp's own embed worker against the package, so after an omp update it fails when omp wants a different runtime, and prints the key and manifest omp wrote.

## Following omp to a new runtime

1. Replace `package.json` with the manifest the check prints.
2. Run `bun install --lockfile-only` in this directory to regenerate `bun.lock`.
3. Build `.#omp-fastembed-runtime` and set `outputHash` in `package.nix` to the hash the build reports for the install.

`versionKey` follows from `package.json`, and the install's name carries the lock's hash, so no other edit is needed unless omp changes how it forms the key.

## Verification

```sh
nix build .#checks.x86_64-linux.omp-fastembed-runtime
```

The check embeds with `passthru.model`, the small model fastembed names `fast-bge-small-en-v1.5`, fetched once at a pinned revision, so it runs without network.
