# Caching strategies

Three caches can save work: the builder's own store, a binary cache, and a cache of whole CI jobs.

## Sources and shared artifacts

A file in a derivation's source changes its hash, so a source holds only the files that decide the result.
Use `lib.fileset.toSource`, or `builtins.path` with a `filter` and a fixed `name`; without the name the store path contains the checkout directory's name, and another checkout rebuilds everything.

Dependencies come from the lock file as derivations that every check shares: crate2nix builds one per crate, uv2nix one package set, `bun2nix.fetchBunDeps` one install cache.
A change to the project's code then leaves them cached.
`preferences-nix-checks-architecture`, `references/derivation-patterns.md`, has the definitions.

## Binary cache configuration

```nix
{
  nixConfig = {
    extra-substituters = [ "https://cache.example.com" ];
    extra-trusted-public-keys = [ "cache.example.com:AAAA..." ];
  };
}
```

- The `extra-` prefix adds to the user's settings instead of replacing them.
  Nix asks before it applies a flake's settings, and uses such a cache only for a trusted user or when the system configuration trusts it.
- Nix asks substituters in order of their priority, lowest number first; the order in the list decides only between equal priorities.
  A cache announces its priority in `nix-cache-info`, and `?priority=10` on its URL overrides that.
- An upload that fails must be visible, because otherwise it shows only as a falling hit rate.

## niks3 or Cachix

| | [niks3](https://github.com/Mic92/niks3) on S3-compatible storage | Cachix |
|---|---|---|
| Run by | you: a NixOS module (`nixosModules.niks3`), a bucket, DNS, a signing key | the provider |
| Retention | your garbage-collection settings | the plan's storage limit; under steady CI load the free plan evicts what is still used |
| Cost | storage and operations; Cloudflare R2 charges nothing for egress | the plan |
| Choose when | a CI host exists already, or many derivations are built | a small project should start quickly |

A repository can use both.

## GitHub Actions job-result cache

On runners without a persistent store, checkout, Nix setup and cache lookups cost time even when every derivation is cached.
A composite action in the repository can hash the relevant source files and skip the job when an earlier run with the same hash succeeded.
The hashed files must be at least those the derivations read; for a crate2nix member that is its directory, those of the members below it, `Cargo.lock` and `Cargo.nix`.
A file left out skips a job that should have run.

## No separate cache-warming job

A `cache-overlay-packages` job that builds packages before the others repeats what nix-fast-build does with `--skip-cached` and an upload, and delays every job that waits for it.
