## ADDED Requirements

### Requirement: A670 — Nix substitutes a locked flake input by its narHash before fetching it

It is true of Nix, independent of what this fleet builds, that for a lock-file input with a narHash, in evaluation and `nix flake archive` alike, it uses the input's valid store path with no network request, else substitutes it, else fetches it from its origin.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: read on 2026-12-06 in NixOS/nix at `49c6a0b89a1e` and at tags 2.35.4 and 2.35.6 (`src/libfetchers/fetchers.cc`, the substitution attempt guarded by `isFinal() && getNarHash()`, and `Input::fetchToStore`; `src/libstore/build/entry-points.cc`, `Store::ensurePath`, which returns for a valid path; `src/nix/flake.cc`, `CmdFlakeArchive`; `src/libflake/lockfile.cc`, "lock file entries are implicitly final"); the home's nix-direnv calls `flake.lib.fleetNix`, nixpkgs' `nixVersions.nix_2_35`.

#### Scenario: An evaluation or archive fetches an input it could substitute

- **WHEN** with an input's source path already valid in the store, or served by a configured cache, evaluating the flake or `nix flake archive` fetches that input from its origin
- **THEN** this assumption is void, and the requirements relying on it lose their discharge

### Requirement: A671 — A recorded `-env` store path is entered without evaluation, and no other store output is

It is true of Nix, independent of what this fleet builds, that `nix develop` and `nix print-dev-env` read an installable that is a store path whose name ends in `-env` as a recorded build environment without evaluating anything, and refuse a store path that is neither such a path nor a derivation.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: read on 2026-12-06 in NixOS/nix at `49c6a0b89a1e` and at tag 2.35.4 (`src/nix/develop.cc`, `getShellOutPath`; `src/libcmd/installables.cc`, `Installable::toDerivations` with `useDeriver` false by default).

#### Scenario: Nix enters another kind of path

- **WHEN** `nix print-dev-env` of a dev shell's `mkShell` output path prints an environment, or that of a `-env` path evaluates or builds anything
- **THEN** this assumption is void, and the design's reasons for not entering the dev shell by store path must be re-examined

### Requirement: A672 — nix-direnv's cache rule is private and ignores the directory's approval

It is true of nix-direnv 3.2.0, independent of what this fleet builds, that it uses its cached environment only when no watched file other than direnv's allow records is newer than its cache file, and that it documents no way to supply that cache.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: read on 2026-12-06 in nix-community/nix-direnv at tag 3.2.0 (`direnvrc`, `use_flake` and `_nix_direnv_watches`, which skips paths under direnv's allow directory; `README.md`); observed with direnv 2.38.2 in an Antigravity environment on 2026-12-06 (`logs/agy-devshell-measure-20261206-151605.md`, C).

#### Scenario: nix-direnv offers a way to supply its cache

- **WHEN** a nix-direnv release documents an interface for supplying a prepared environment, or starts comparing its cache with the allow records
- **THEN** this assumption is void, and the rejected option of seeding the dev shell's cache must be reconsidered

### Requirement: A673 — nix-direnv's first load needs every locked input

It is true of nix-direnv 3.2.0, independent of what this fleet builds, that after evaluating a flake's dev shell it runs `nix flake archive` of the flake and adds a GC root for every input that command prints, so a first load needs the source of every locked input, not only those the evaluation read.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: read on 2026-12-06 in nix-community/nix-direnv at tag 3.2.0 (`direnvrc`, `use_flake`); observed in an Antigravity environment on 2026-12-06, where a first load's archive fetched 43 inputs the dev shell does not use and made 79 roots (`logs/agy-devshell-measure-20261206-151605.md`, C).

#### Scenario: nix-direnv stops archiving the flake

- **WHEN** a first `direnv allow` in a fresh environment roots no input sources, or only those its evaluation read
- **THEN** this assumption is void, and prefetching every locked input's source may be narrowed to those the dev shell's evaluation reads

### Requirement: A674 — A process the install step detaches outlives the install

It is true of an Antigravity remote environment, independent of what this fleet builds, that a process the install command starts in a new session and does not wait for keeps running after the install command returns, until it ends by itself.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: observed once, on 2026-12-07 in a fresh conversation at `main` `7045d3292fd4` (`logs/agy-devshell-warmup-acceptance-20261207-054645.md`): the dev shell warm-up the install step started was still running when the agent's first command ran, after the install had returned, and wrote its closing line with status 0 for both parts; its parent was then the platform's command listener, not init. A detached `sleep 900` started by an agent command was not killed by 16 minutes of idleness, though the platform froze it for about 323 s of them (`logs/agy-devshell-warmup-nopointer-20261207-042400.md`).

#### Scenario: The platform ends the install's processes

- **WHEN** a detached job the install step starts, the dev shell warm-up's or the prefetch's, never writes its closing line, and `devshell.log` stops short of the job's end, in an environment whose install returned
- **THEN** this assumption is void, and that job must run before the install returns

### Requirement: A675 — An Antigravity environment's link is capped at about 21 MB/s

It is true of an Antigravity remote environment, independent of what this fleet builds, that its downloads from the binary caches together reach about 21 MB/s, whatever the number of parallel connections.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: measured in an Antigravity environment before this change by the session that reported it with the change's brief: 1,666 paths and 3.53 GB in about 165 s; that session's record is not in this repository.

#### Scenario: The link gets faster or slower

- **WHEN** a setup's realise moves the same bytes at a rate far from 21 MB/s, or faster with more parallel connections
- **THEN** this assumption is void, and the decision to fetch the dev shell after activation rather than with the home must be re-examined

### Requirement: A677 — The Antigravity image can verify an SSH-signed commit with its own tools

It is true of an Antigravity remote environment, independent of what this fleet builds, that its image ships `/usr/bin/git` (2.56.1) and OpenSSH 9.6p1's `/usr/bin/ssh-keygen`, and that this git, with `PATH=/usr/bin:/bin` and an empty home, verifies an SSH commit signature against an allowed-signers file.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: measured on 2026-12-06 in a fresh conversation (`logs/agy-image-tools-20261206-161551.md`): `git verify-commit` reported a good ED25519 signature; with no matching principal, as the allowed-signers file was empty. A verification against a listed key was not observed there, and the install command's PATH at its start was not recorded.

#### Scenario: The image loses its tools

- **WHEN** an install step logs that `git` or `ssh-keygen` is absent, or a pointer signed by a listed key fails verification on the image while it verifies elsewhere
- **THEN** this assumption is void, environments fall back to the walk, and the pointer's verification must be re-examined

### Requirement: Designations for the sandbox development environment

The corpus SHALL provide one designation record for each term the `sandbox-development-environment` requirements introduce, recording the term, the phenomenon it denotes and whether that phenomenon is world-only, shared or machine-only, in addition to the records of the requirement `Grounded vocabulary for behavioral requirements`.

#### Scenario: The added designation records are read

- **WHEN** the designation records this requirement adds are read
- **THEN** they are the rows of this table

| Term | Sense | Phenomenon it denotes | Status |
|---|---|---|---|
| development environment | repository | the tools, variables and setup the repository declares for working in it, which a person enters by approving the checkout's directory | shared |
| checkout | sandbox | the copy of the repository the platform clones into a sandbox environment, at whatever commit or branch it is later moved to | world-only |
| approval | direnv | a person's explicit act of allowing the directory's environment file to run, which nothing else performs for him | world-only |
| first entry | sandbox | the first time in a sandbox environment that the development environment is loaded for the checkout | shared |
| published commit | — | a commit on the repository's default branch for which CI has announced that the binary caches serve what it built | shared |
| network transfer | — | bytes a sandbox environment receives from any host outside it | world-only |
| fallback | sandbox | setup proceeding as it did before this change, evaluating the default branch's newest commits | shared |
| sandbox environment | — | one hosted environment a platform starts for a conversation, discarded after it | world-only |
| setup | sandbox | the step at the start of a conversation that fetches the home and activates it | shared |
