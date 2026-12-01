# Fine-grained Rust build caching under Nix

This working note asks whether any tool or build system caches Rust builds at a finer grain than crate2nix, which builds one Nix derivation per crate.
The constraints come from vanixiets and sciexp/ironstar: no import-from-derivation (IFD), evaluation time as the binding CI cost, iets as the evaluator, a niks3 binary cache, and OSI-licensed parts only.
The research was done on 2026-11-30.

Nothing does today.
sciexp/ironstar should keep crate2nix with a committed generated file for CI and plain cargo with incremental compilation in the devshell.
The options that go finer than one derivation per crate either need `builtins.exec`, which iets lacks, or experimental Nix features, or a non-Nix build system whose Nix integration is unfinished, or a licence outside the OSI set.

Automated research gathered the claims below from source files, LICENSE files, `gh api` repository metadata, and upstream issues and pull requests.
Sources were read from local read-only clones under `/private/var/lib/ghq/github.com/<org>/<repo>` at HEAD on 2026-11-30, and paths are relative to each repository unless stated otherwise.
Repository metadata (`pushed_at`, archived flag, stars) comes from `gh api` on 2026-11-30.
Each licence was read from the LICENSE file itself, not from a README badge.
Nothing was built or evaluated.
sciexp/ironstar was read from a local checkout (`~/projects/ironstar`) on 2026-11-26 at commit `0ae4359`.
UNVERIFIED marks a claim that could not be checked against a primary source, and it remains unverified here.
[INFERENCE] marks reasoning that goes beyond what a source states.

## Comparison of surveyed options

Families: N is Nix-native, A is an accelerator layered on Nix or cargo, Z is Bazel, B is Buck2, O is another build system or service.

| Option | Family | Licence (file checked) | Maintained? | Cache granularity | Hermeticity | Remote cache / exec | Nix integration; IFD? | Rust inner loop | Citations |
|---|---|---|---|---|---|---|---|---|---|
| crate2nix `Cargo.nix` (template mode) | N | Apache-2.0 (`LICENSE`) | yes: pushed 2026-11-25; 0.15.0 released 2026-01-28; 103 open issues | per crate × features resolved per *root* × profile; dev-deps and test variants for each member separately | full sandbox | any Nix binary cache; remote builders | committed `Cargo.nix` (no IFD) or `tools.nix` (IFD); stock Nix | editing a leaf member rebuilds its cone only; no pipelining | `crate2nix/templates/nix/crate2nix/default.nix:325-336,362,368` |
| crate2nix `Cargo.json` (`--format json`) | N | same | merged 2026-03-10 (#443) | per crate × workspace-unified features | full | same | committed JSON + `lib/build-from-json.nix`; no IFD | same; local-source bug (see the crate2nix section) | PR #443, `lib/build-from-json.nix:35-43,255` |
| nixpkgs `buildRustCrate` (the substrate) | N | MIT (nixpkgs) | yes; last commit to its directory 2026-06-16 | one rustc lib/bin compile per derivation; the build script runs inside the same derivation | full | n/a | stock | full rlib only; `useClippy` per crate since 2026-06 | `build-crate.nix:34-36`, `default.nix:182,481,514-524` |
| unit2nix (brittonr) | N | MIT (`LICENSE`) | single author; created 2026-03, pushed 2026-10-03, 1★ | per crate (cargo's unit graph → `buildRustCrate`) | full | cache | committed JSON (no IFD) or auto mode (IFD); planning needs nightly cargo | self-reported: editing a local crate rebuilds 31 of 457 crates | README |
| rostnix (draganm) | N | MIT (`LICENSE`) | created 2026-10-09, pushed 2026-10-10, 2★ | per cargo unit (compile step, build-script run, test executable) | sandboxed builds, but evaluation runs cargo and downloads crates | cache | `builtins.exec` at evaluation; **iets has no `builtins.exec`** | an edit reruns the steps that see the file | README; iets `docs/reference/settings.md:410` |
| cargo-dyndrv (Obsidian Systems) | N | **no LICENSE file**; `Cargo.toml` says MIT | created 2026-08-27, pushed 2026-09-16, 34★ | per unit, content-addressed (early cutoff) | sandbox + builder-rpc | CA realisations | dynamic derivations; Nix ≥ 2.36; tested on x86_64 Linux only | not measured | README; blog 2026-09-16 |
| nix-cargo-unit (andrewgazelka; wyattgill9 fork of an Indexable-inc project) | N | **no LICENSE file**; `Cargo.toml` says MIT | 2026-01 and 2026-08 | per unit, optionally content-addressed, emits rmeta | full | cache | render step (IFD in the fork's benchmark); nightly cargo | self-reported against buck2: slower on every incremental case | `bench/comparison.md` |
| nix-ninja (PDT) | N | MIT | pushed 2026-07-23 | per ninja edge (C/C++); **not Rust**, because cargo emits no ninja | sandbox | CA | dynamic derivations + recursive-nix | n/a | README |
| crane | N | MIT (`LICENSE`) | yes, 2026-11-18 | 2 tiers: one deps derivation + one workspace derivation (`cargoArtifacts` tar.zst chain) | full | cache, but a deps blob is all-or-nothing | no IFD if `pname`/`version` are set and `src` is a path | cargo incremental inside the derivation; any lock change rebuilds all dependencies | `docs/API.md:70-83,1995-2001`; issue #850 |
| naersk | N | MIT | 2026-11-24 | 2 tiers (deps + crate) | full | cache | no IFD (README:44) | as crane | README:39-44,262 |
| nix-cargo-integration | N | MIT | 2026-11-30 | as crane (through dream2nix's `rust-crane`) | full | cache | wraps dream2nix | as crane | README:5 |
| dream2nix rust | N | MIT | 2026-08-19; README: "unstable software" | as crane | full | cache | `modules/dream2nix/rust-crane` | as crane | README:18 |
| cargo2nix | N | MIT | **stale**: last commit 2025-06-19 (0.12.0) | per crate | full | cache | committed `Cargo.nix` | per crate | commits API |
| nocargo | N | MIT (`LICENSE-MIT`) | **dead**: last commit 2025-04-30; README: "not ready for production" | per crate | full | cache | no IFD, own resolver | n/a | README |
| snix / TVL depot | N | snix: GPL-3.0 (`snix/LICENSE`); `nix/buildkite` has no LICENSE file: UNVERIFIED | active (2026-11-30) | per crate, through a checked-in crate2nix `Cargo.nix`; crane `buildDepsOnly` for clippy and docs; CI skips a target whose drvPath matches the parent pipeline | Nix sandbox | Nix binary cache | native | developers use plain cargo | `snix/default.nix:11-31`; `nix/buildkite/default.nix:63-71` |
| Garnix | N | `garnix-ci` BSD-3-Clause (LICENSE checked) | **service shut down 2026-07-15** (the team joined Shopify); code open-sourced, not pushed since 2026-06-17 | per derivation; "incrementalize" feeds the previous commit's `intermediates` output into the next build | pure, but each build depends on an earlier build's intermediates | was hosted | native | n/a | garnix.io/blog/shutting-down; garnix.io/blog/incremental-builds |
| Attic / Cachix | N | Attic: Apache-2.0; Cachix client: Apache-2.0 (the service is proprietary) | Attic pushed 2026-11-25; Cachix 2026-11-30 | per derivation, which with crate2nix means **per crate** | Nix | binary cache only; no execution | native | no incremental inside a crate | `attic/LICENSE`; `cachix/cachix/LICENSE` |
| Determinate (FlakeHub Cache), Flox, nixbuild.net | O | proprietary services | — | per derivation (general Nix caching) | Nix | hosted | native | **no Rust-specific per-crate feature found** (UNVERIFIED negative) | docs.determinate.systems/flakehub/cache |
| sccache | A | Apache-2.0 | yes; v0.20.1 (2026-11-24) | per rustc call (rlib/rmeta only); **does not cache `bin`, `dylib`, `cdylib` or `proc-macro` crates** (anything the linker produces); incremental crates are not cached by default (`SCCACHE_ALLOW_INCREMENTAL=cache` changes that, at a cost) | inside a Nix derivation it **breaks purity**: it needs a writable directory or network from inside the sandbox | S3, Redis, GHA; a WebDAV mode works with bazel-remote | none | fine in the devshell | `docs/Rust.md`; `docs/Webdav.md` |
| cargo-hakari | A | MIT/Apache-2.0 | yes, 2026-11-24 | n/a (feature unification) | n/a | n/a | nixpkgs `cargo-hakari`; crate2nix PR #479 open | cuts per-root duplication | crane `quick-start-workspace.md:1` |
| mold / wild / cranelift | A | MIT / MIT+Apache / MIT+Apache; wild 0.11.0 is Apache/MIT | all active; wild 0.11.0 (2026-10-24), repository moved to `wild-linker/wild` | link time or codegen speed only | n/a | n/a | nixpkgs `mold-unwrapped`, `wild-unwrapped`; cranelift through rust-overlay | wild is Linux ELF only and not yet incremental; cranelift is nightly only | wild README:7,38-46 and README:38-51; cg_clif README:8-21 |
| project-oak/oak | Z | Apache-2.0 | yes (2026-11-30, 1516★) | Bazel action: one `Rustc` per crate | partial: rules_rust downloads rustc; `.bazelrc` hard-codes a `/nix/store` libiconv path and passes the Nix-shell `PKG_CONFIG_PATH` as action env | GCS HTTP `--remote_cache`, presubmit only; no remote exec | the Nix devshell supplies bazelisk, cmake, autotools and openssl to Bazel through PATH and env; `rules_nixpkgs_core` 0.13.0 builds Linux kernels **only**; **rustc does not come from Nix** | cargo/crane with rust-overlay in the devshell; Bazel for CI | `MODULE.bazel:216-224,448-454,669`; `bazel/rust/extensions.bzl` (`rust_repository_set`); `.bazelrc:13-25,56-59`; `.ci.bazelrc:27-30`; `flake.nix:26-45,57-65,180-215` |
| openai/codex | Z | Apache-2.0 | yes (2026-11-30, 136.9k★) | one action per crate; pipelining **off** | strong without Nix: hermetic-llvm, downloaded Windows/macOS SDKs, `--incompatible_strict_action_env` | now a GCS HTTP cache through a wrapper script; BuildBuddy cache, BES and RBE presets were **removed 2026-11-13** (PR #61370); RE configs are stripped in CI | **none**; a separate Nix flake (rust-overlay plus a `makeRustPlatform` package and devshell) | cargo workspace; Bazel uses `rules_rs` (hermeticbuild) on top of rules_rust | `.bazelrc:39-40,62-99,164-196`; `.github/scripts/run_bazel.py:12-18,97-131`; `rbe.bzl`; `MODULE.bazel:23-38,344-`; `flake.nix:36-85` |
| can1357/oh-my-pi | Z | MIT | yes (2026-11-30, 40.2k★) | one action per crate; pipelining **off** | strong without Nix: rules_rust nightly with pinned sha256s; `hermetic_cc_toolchain` (zig) and xwin | Bazel HTTP cache served by the self-hosted "vmon" node at `$VMON_CACHE_URL/bazel`; branch and tag jobs write, PR jobs only read; no remote exec | **none**; the Nix flake builds with crane (`buildDepsOnly` then `buildPackage`); the devshell has no bazel | `MODULE.bazel`: "cargo workspace stays authoritative for local iteration (rust-analyzer, cargo nextest)" | `MODULE.bazel:1-17,23-24,55-132`; `.bazelrc:11,23-28,95-113`; `.github/actions/bazel-cache/action.yml`; `infra/docs/03-caching.md:7,25-33`; `nix/native.nix:201-217` |
| bazelbuild/rules_rust | Z | Apache-2.0 | yes (2026-11-30, 857★; 0.75.0 released 2026-10-26) | crate; optional extra `RustcMetadata` action with pipelining; no incremental, no persistent worker | good when toolchains are pinned; build scripts run as actions | plain REAPI | any `rust_toolchain` works, including one built from Nix store paths | `tools/rust_analyzer:setup` with discover and flycheck; open sysroot bugs | `rust/settings/settings.bzl:105-125`; `rust/private/rustc.bzl:2103,2116,2131`; `cargo/private/cargo_build_script.bzl:719` |
| tweag/rules_nixpkgs | Z | Apache-2.0 | yes (2026-11-30, 403★; v0.14.2 released 2026-11-27) | n/a: imports Nix packages as Bazel repositories | Nix closure plus pinned nixpkgs; store paths sit **outside** Bazel's input tracking | RE needs the store paths on executors: `BAZEL_NIX_REMOTE` (SSH-ng plus NFS) or the new `BAZEL_NIX_CACHE` (merged 2026-11-30, unreleased) | native; **only `rules_nixpkgs_core` is in the BCR**; per-language modules need `archive_override` | `nixpkgs_rust_configure` is a WORKSPACE macro; the rust module has no module extension | `toolchains/rust/rust.bzl:215-245`; `toolchains/rust/MODULE.bazel`; `core/nixpkgs.bzl:422-455`; `docs/remote-execution-tutorial.md`; issue #180 |
| TokTok/toktok-stack | Z | "Other" per GitHub; LICENSE file not checked: UNVERIFIED | yes (2026-11-30, 17★) | crate | rustc, cc, java, python, go and sh **all come from nixpkgs** | `bazel-remote` gRPC cache (`compose.yml`; a NixOS container in TokTok/dockerfiles `bazel/arion-compose.nix`); a `--remote_executor` config exists, the backend behind it is UNVERIFIED | wraps `nixpkgs_rust_configure` in its own module extension and registers `@nixpkgs_rust_toolchain` ahead of `@rust_toolchains` | n/a | `MODULE.bazel:81-224`; `tools/workspace/nix_rust.bzl`; `.bazelrc:101-117` |
| rules_rust `examples/cross_compile_nix` | Z | Apache-2.0 | in tree | crate | rustc (fenix) and cc toolchains from a Nix flake through `nixpkgs_flake_package` | none | hand-written `rust_toolchain(rustc="@nix_rust//:rustc")` | n/a | `examples/cross_compile_nix/MODULE.bazel`, `bazel/nix_repositories.bzl:204-219` |
| NativeLink LRE (`local-remote-execution/`) | Z | repository is **FSL-1.1-Apache-2.0**; `generated-cc/` and `generated-java/` carry their own Apache-2.0 LICENSE | yes (2026-11-30, 1654★) | n/a | the same Nix store paths baked into local toolchains and into worker images (nix2container) | NativeLink | `lre-rs` generates rules_rust toolchains pointing at fixed `/nix/store/...-rust-default-1.97.1` paths | n/a | `local-remote-execution/rust/extension.bzl:33-38`; `overlays/lre-rs.nix`; `README.md:23-47` |
| nixpkgs `buildBazelPackage` | Z | MIT (nixpkgs) | last change 2026-11-07 | **the whole Bazel build is one Nix derivation** | Nix sandbox; deps are a fixed-output derivation | none reachable from a sandboxed non-FOD | native | n/a | `pkgs/build-support/build-bazel-package/default.nix` |
| Buck2 (`facebook/buck2`, now `meta/buck2`) + prelude | B | MIT OR Apache-2.0 (root, `prelude/oss/`, `shim/`; no other licences) | yes, by Meta: pushed 2026-11-30, 4.5k★; releases tagged every two weeks, all marked pre-release; "does not have a stable release tag" (README:101) | one action per rustc invocation per crate: `metadata-fast` (check), `metadata-full` (a hollow rlib built with `-Zno-codegen`, used for pipelining), and `link`/`rlib`; separate actions for clippy, doc and expand | remote actions are hermetic; **local actions are not sandboxed** (issue #358, open since 2023); on Linux, `network_access` can cut off the network (namespaces only) | speaks REAPI; docs list EngFlow, Buildbarn and BuildBuddy as tested, plus a NativeLink example; cache-only mode works (`remote_cache_enabled`, `allow_cache_uploads`) | no native Nix support; it comes from add-ons (next rows) | `incremental_enabled` forces `local_only` and disables cache upload; hermetic builds run without rustc incremental; rust-analyzer through `rust-project` | `prelude/rust/attrs.bzl:275-281`; `build.bzl:1992-2010, 2253-2316`; `rust_library.bzl:234-249`; `docs/users/remote_execution.md:10-15` |
| tweag/buck2.nix | B | Apache-2.0 | thin: one author (avdv, 15 commits), last commit 2026-11-11; funded by Mercury | toolchain level only: one `nix build` action per flake attribute | the `nix build` action is `local_only`; only the toolchain comes from Nix, compile actions run through the normal Buck2 executor | Nix actions never run remotely; remote workers need the same `/nix/store` paths (not covered by the docs) | `flake.package` / `flake.legacyPackage` symlink a store path into `buck-out` | as Buck2; its `nix_rust_toolchain` sets `nightly_features=False` by default, which **turns off pipelining** | `flake.bzl:45-56`; `toolchains/rust.bzl:62`; tweag.io/blog/2025-07-31-buck2-nix |
| ghuntley/overalls | B | MIT | labelled "[experimental]"; pushed 2026-11-26, 1.7k★ | as Buck2 | hermetic targets build **only on x86_64-linux**; on darwin the tools are stubs and the rust cell is empty | Namespace (a commercial service), configured only when a token is present | Nix builds every Buck2 cell, including a reindeer third-party cell from `importCargoLock` | as Buck2 | `nix/buck/cells.nix`, `nix/buck/rust.nix`, `.buckconfig` |
| thoughtpolice/buck2-nix | B | Apache-2.0 / MIT | **deprecated**: README notice added 2026-03-18; last code change 2024-02 | n/a (an alternative prelude) | n/a | n/a | lazy `nix build` per toolchain | n/a | README:3-5 |
| reindeer (crates.io → BUCK) | B | MIT | yes (Meta, dtolnay): commits through 2026-11-28, 279★ | generates one `rust_library` target per third-party crate | vendored mode avoids network access at build time | n/a | packaged in nixpkgs ("unofficial") | third-party crates only; first-party BUCK files are hand-written or come from a generator; `build.rs` needs `fixups.toml` entries | `docs/MANUAL.md:45-75`; README |
| `rust-project` (Buck2 → rust-analyzer) | B | MIT/Apache (part of the buck2 repository) | yes | n/a | n/a | n/a | n/a | generates `rust-project.json`; has a `check` subcommand for flycheck | `integrations/rust-project/README.md` |
| Tangram (+ `tangramdotdev/packages` `tgrustc`) | O | MIT (root; `vscode`/`zed` are subpackages) | very active: pushes on 2026-11-30, 140★; first tag `v0.0.0` on 2026-11-22 (pre-1.0) | per rustc invocation, through `RUSTC_WRAPPER=tgrustc`; vendored crates compile in content-addressed sandboxed processes; **workspace members pass through to host rustc** | vendored dependencies run in a sandbox; workspace members do not | its own server pushes and pulls processes across machines (`test-remote-cache.nu`); not REAPI | none: Tangram replaces Nix | cargo stays the driver, so workspace members keep cargo/rustc incremental | `packages/rust/tgrustc/src/passthrough.rs:8-37`; `test-remote-cache.nu:3-8` |
| Brioche | O | MIT | active (v0.1.8, 2026-05-30); README: "not widely adopted" | **whole workspace**: `cargoBuild` runs a single `cargo install`; only vendoring is cached on its own | sandboxed | S3-compatible artifact cache | none (replaces Nix) | as crane without the deps layer | `brioche-packages/packages/rust/project.bri:243-359` |
| zb (256lights) | O | MIT | pushed 2026-09; v0.2.0-beta6 | derivation | sandboxed | binary cache added in 0.2 | Nix-like, not Nix | **no Rust packages in zb-stdlib**; README: "should not be used for production" | README:4-6 |
| Earthly | O | MPL-2.0 | **unmaintained**: "Earthly is no longer actively maintained"; cloud shut down 2025-07-16; community fork EarthBuild (MPL-2.0) | Dockerfile-style layer | container | Satellites shut down | none | n/a | `earthly/README.md:1-6` |
| Pants Rust backend | O | Apache-2.0 | **deprecated** in PR #22710 (2025-09-30); only ever had rustfmt and tailor | no compile support | n/a | n/a | n/a | n/a | `src/python/pants/backend/rust/` |
| moon | O | MIT | active (2026-11-30) | one task per project, i.e. a `cargo` command | **no sandbox** (no mention anywhere in the docs) | REAPI cache only (bazel-remote) since 1.30 | none | wraps cargo | `website/docs/guides/remote-cache.mdx:19-29` |

Nothing in the Nix ecosystem goes finer than one rustc invocation.
Within it, the finest cache unit by route is as follows.

- Stock Nix with no IFD: one `buildRustCrate` derivation per (crate, resolved feature set, profile, platform), from a committed generated file (crate2nix `Cargo.nix` or `Cargo.json`, unit2nix `build-plan.json`, or cargo2nix).
  Downstream crates wait for the full rlib: there is no rmeta pipelining and no rustc incremental compilation.
- Stock Nix with `builtins.exec`: rostnix gives one derivation per cargo unit (rustc call, build-script run, test executable) with nothing committed.
  It needs `allow-unsafe-native-code-during-evaluation`, and iets has no `builtins.exec`.
- Experimental Nix: dynamic derivations plus content addressing (cargo-dyndrv) give one content-addressed derivation per unit, with early cutoff.
  This needs Nix ≥ 2.36 with `dynamic-derivations` and `ca-derivations` enabled, runs on Linux only, has no LICENSE file, and Lix has removed both features.

Outside Nix, Buck2 is the only non-Bazel system surveyed with per-rustc-action caching, REAPI, a maintained Rust prelude, reindeer and rust-analyzer support, all under MIT/Apache.
Bazel's rules_rust caches per crate.

## Remote cache and execution backends: licences

| Backend | LICENSE today | Role and notes | Last push / release | Nix packaging or worker story | Citations |
|---|---|---|---|---|---|
| bazelbuild/remote-apis | Apache-2.0 | protocol only | 2026-11-10 | n/a; the protocol has no notion of host-store inputs (rules_nixpkgs #180) | LICENSE |
| buchgr/bazel-remote | Apache-2.0 | cache only (HTTP and gRPC), no execution | v2.6.4 2026-10-20 | nixpkgs `pkgs/by-name/ba/bazel-remote` (2.6.4, `asl20`); no NixOS service module found by code search; TokTok runs it in a NixOS container | LICENSE |
| buildbarn/bb-storage + bb-remote-execution | Apache-2.0 (both) | full cache and RE; `bb_runner.chroot_into_input_root` (`pkg/proto/configuration/bb_runner/bb_runner.proto:36-39`; issue #23, closed 2020-06) | 2026-11-30 / 2026-11-25 | no flake or nixpkgs package found; the rules_nixpkgs tutorial targets Buildbarn with an NFS `/nix/store` mount; [INFERENCE] chroot plus shipping store closures as action inputs is a possible Nix route, with no public use seen | LICENSE files |
| bazelbuild/bazel-buildfarm | Apache-2.0 | Java cache and RE | 2.18.1 2026-11-20 | none found | LICENSE |
| buildbuddy-io/buildbuddy | **split**: everything outside `enterprise/` is MIT; `enterprise/` is proprietary ("may only be used in production" with a subscription, `enterprise/LICENSE`) | **the RBE executor, scheduler, persistent workers and auth sit under `enterprise/server/...`**; the OSS tree covers cache, BES UI and remote asset, and holds only `server/remote_execution/config` | v2.327.0 2026-11-25 | none found | `enterprise/LICENSE`; `enterprise/server/cmd/executor` |
| TraceMachina/nativelink | **FSL-1.1-Apache-2.0** since PR #1930 (2025-09-22), not OSI-approved; Apache-2.0 from 2022-10-16 until then; each FSL release converts to Apache-2.0 two years after publication; last Apache release **v0.7.0 (2025-08-16)**; `local-remote-execution/generated-{cc,java}/` keep their own Apache-2.0 LICENSE; `lre-rs.nix` carries Apache-2.0 headers (2024) under a top-level FSL LICENSE, so its status is legally ambiguous (UNVERIFIED) | FSL forbids "Competing Use" (a commercial product or service that substitutes for it) | v1.9.0 2026-11-23 | the strongest Nix story: LRE builds toolchains with Nix and bakes identical store paths into worker images; ships a flake-parts module (`tools/nixos/flake-module.nix`), not a NixOS service; not in nixpkgs | LICENSE |

All of these backends were pushed in November 2026.
Buck2 hashes with SHA256 by default and can be configured to use BLAKE3 or SHA1.
For OSI-licensed use with Bazel or Buck2, Buildbarn gives remote execution and cache, and bazel-remote gives cache only.
Attic (Apache-2.0, self-hosted) is the OSI-licensed remote cache surveyed for crate2nix per-crate derivations; its granularity is the derivation, i.e. the crate.

The two surveys that cover these backends agree on every licence.
They differ on one point of history.
The Bazel survey states NativeLink's licence history (Apache-2.0 from 2022-10-16, FSL since PR #1930 on 2025-09-22, last Apache release v0.7.0 on 2025-08-16), while the Buck2 survey lists "NativeLink's earlier licence history" as UNVERIFIED.
Both statements are kept here; the table records the history as the Bazel survey states it.

## Nix-native granularity

### crate2nix: what invalidates a crate derivation

A crate derivation is input-addressed over:

- the crate's `src`: a crates.io tarball by sha256, or a local `cleanSourceWith` path;
- `features`, `release`, `codegenUnits` and `extraRustcOpts`;
- the derivations of every dependency and build dependency (the `completeDeps` closure, nixpkgs `default.nix:481-487`);
- `rustc` and `cargo`, stdenv, and the crate's override result;
- the `-C metadata` hash, built from name, version, features and dependency metadata (`default.nix:514-524`).

Any change ripples downstream.
A changed rlib, or even a changed derivation with identical output, rebuilds its entire reverse cone, because nothing makes the derivation content-addressed.

Per-root feature resolution in `Cargo.nix` mode multiplies derivations.
Open issues and pull requests add more variants: #485 (a phantom `default` feature makes some crates build twice) and PR #495, open (resolver-2 host and target features are merged into one set).

crate2nix has three modes.
`Cargo.nix` is committed, and resolution happens in Nix at evaluation time.
`Cargo.json` resolves in Rust at generation time.
`tools.nix` generates at evaluation time, which is IFD (issue #110).

Merges in 2026 come from Domen Kožar and Jörg Thalheim.
Eleven or more feature pull requests from outside contributors are open (#477-#497).
Nobody is working on dynamic or content-addressed derivations: issue and pull-request search finds none.

### crate2nix `Cargo.json` mode

`Cargo.json` (`--format json`) was merged on 2026-03-10 in PR #443 and is read by `lib/build-from-json.nix` with no IFD.
Features are unified per workspace rather than per root.

It has a local-source bug that is unfixed upstream.
`build-from-json.nix:43` uses `src + "/${relPath}"`, so when `src` is a store path, editing any file rebuilds every local crate.
PR #491, open since 2026-07, fixes it with `builtins.path`.

Its cfg evaluator returns `false` for any key it does not know, such as `target_has_atomic`, `target_feature` and `panic` (`build-from-json.nix:101-108,134-135`).
Issue #469 (`target_has_atomic`) is open for template mode as well.

Evaluation time is where `Cargo.json` matters most.
PR #443 measured 1,932 crates with `nix-instantiate`:

| Members | `Cargo.nix` | `Cargo.json` |
|---|---|---|
| 1 | 0.9 s | 0.9 s |
| 100 | 80.1 s | 13.0 s |
| 317 | 229.7 s | 18.2 s |

PR #497 (open) measured a real workspace of about 340 members: 78,199 `buildRustCrate` calls for 2,440 distinct derivations took 106 s and 4.5 GB, falling to 38 s with a shared crate table.
On a synthetic 403-member workspace it measured 14.0 s and 3.4 GB, falling to 1.17 s and 530 MB.
Feature resolution per root dominates what remains.
For a CI bound by evaluation, `Cargo.json` or a shared crate table matters more than which generator is chosen.

### Tools at one rustc invocation per derivation

All of these depend on cargo's unit graph.
`--unit-graph` is still unstable and nightly only (rust-lang/cargo#8002, open, last updated 2023; cargo `unstable.md:751-770`).
`-Z build-plan` was deleted (cargo#16212, merged 2025-11-06) and is absent from cargo 1.93 onward (cargo `CHANGELOG.md:1522-1528`).
Every generator therefore needs nightly, or stable cargo with `RUSTC_BOOTSTRAP=1` (rostnix design doc §89).

unit2nix lets cargo resolve the graph and then builds one `buildRustCrate` derivation per crate.
Its granularity is therefore the same as crate2nix, but the resolution is cargo's own and features are unified the way cargo unifies them.
Plan generation needs nightly.
With one author and one star, it is an immature bet.

rostnix runs `rostnix resolve` at evaluation time through `builtins.exec`, downloads crates, and prints the Nix code.
Each unit becomes its own derivation, carrying cargo's per-profile flags (LTO, panic).
This is not IFD, but it is impure evaluation behind an unsafe setting, and it cannot run under iets, which has no `builtins.exec`.
The README reports the macOS sandbox stopping uv's build part-way.
Measured on uv, the first evaluation takes about 1 minute and produces 645 units (rostnix-uv README).

cargo-dyndrv reads the unit graph inside a builder, emits content-addressed `.drv` files through `builder-rpc-v0`, and the build consumes them with `builtins.outputOf`.
Nix 2.36.0, tagged 2026-11-19, ships `builder-rpc-v0` (`rl-2.36.md:266-281`).
The vanixiets fleet pins Nix 2.35 (`modules/lib/fleet-nix.nix:16`).
The README rules out macOS for now.
With no LICENSE file, commercial use rests on a `Cargo.toml` field alone, so treat it as unlicensed until a LICENSE file lands.

nix-cargo-unit emits rmeta and can make units content-addressed.
Its self-reported benchmark against buck2 (wyattgill9 `bench/comparison.md`) finds it slower on every incremental case: editing `stdx` rebuilds 33 derivations in 118 s against buck2's 91 s.
The same benchmark puts the cost per Nix derivation at about 175 ms, and attributes buck2's 1.3-1.5× incremental lead to rmeta pipelining, which it did not measure itself.

nix-ninja builds one derivation per ninja edge, which covers C and C++; it does not apply to Rust because cargo emits no ninja file.

### Dynamic and content-addressed derivations

Dynamic derivations (RFC 92) are still experimental in NixOS/nix master (`src/libutil/experimental-features.cc:190-202`).
The stabilisation milestone #39 has 4 open and 18 closed issues.
The tracking issue #6316 is open, a working group meets weekly (Zakaria, 2026-11-14), and bugs are still being filed (#16823, #16830).
`--dry-run` cannot see the graph a dynamic derivation will produce (Zakaria, 2026-09-20).
Lix removed `dynamic-derivations` in 2.94 (`rl-2.94.md:23-32`) and states that it removed `ca-derivations` (`rl-2.95.md:90`).
iets evaluates `outputOf` and "has every experimental feature" (`docs/reference/divergences.md:343-367`), but builds still need a daemon with the features enabled.

Content-addressed derivations are also still experimental; milestone #35 has 23 open issues.
`buildRustCrate` sets no `__contentAddressed`, and whether setting it through an override works is UNVERIFIED.
Early cutoff helps only when a rebuilt rlib comes out byte-identical.
Source edits normally change the rlib, because spans and the SVH change [INFERENCE], so the realistic gain is cutoff after toolchain or environment churn.

### Limits of `buildRustCrate`

`buildRustCrate` emits only a full rlib; library compiles pass no `--emit` (`build-crate.nix:34-36,83`).
Each derivation is atomic, so dependants wait for codegen.

nixpkgs added `useClippy` in 2026-06 (commit 1c56877f68, 2026-06-16).
It runs `clippy-driver` per crate and links against dependency rlibs built by plain rustc (`default.nix:165-182`).
crate2nix does not expose it yet; it could be set through `crateOverrides` [INFERENCE: untested].

`buildTests` reuses dependency rlibs, except where adding dev-deps changes features.

### Accelerators layered on Nix

sccache's local backend needs a writable directory shared across builds, which means `extra-sandbox-paths` or the like.
Its remote backends need network, which the sandbox denies to anything that is not a fixed-output or `__impure` derivation.
Either way the build reads state that is not one of its declared inputs, so it is no longer pure, and a bad cached rlib is served silently (sccache `docs/Rust.md`: "A bad rlib … is cached like any other output").
sccache is fine in the devshell and wrong inside derivations whose output should be substituted.

crane's default `use-zstd` mode chains `target.tar.zst` layers, and `use-symlink` deduplicates (`API.md:1995-2001`).
Any `Cargo.lock` change invalidates the whole deps derivation.
The maintainer will not add per-crate caching "until cargo stabilizes outputting a build graph and Nix stabilizes dynamic derivations" (ipetkov, issue #850).
Merging artifacts from several derivations is left to the caller (#416).

cargo-hakari unifies features through a workspace-hack crate.
With crate2nix that crate drags the full dependency closure into every target unless it is stubbed out (crate2nix PR #479, open).

mold (`mold-unwrapped`) and wild (`wild-unwrapped`) are in nixpkgs; wild supports Linux only.
Cranelift comes through rust-overlay's `rustc-codegen-cranelift` component on nightly.
All of these speed up the devshell inner loop; none changes cache granularity.

Garnix's "previous commit's intermediates" technique is a pure way to reuse a warm `target/` inside Nix.
The service is gone and its BSD-3 code has not been pushed since 2026-06-17, but the technique is documented and can be reused.

### IFD, committed files and the evaluator

| Option | Needs | Works under iets / stock Nix? |
|---|---|---|
| crate2nix `Cargo.nix`/`Cargo.json`, unit2nix manual mode, cargo2nix | committed generated file, no IFD | both |
| crate2nix `tools.nix`, unit2nix auto mode | IFD | refused by iets (`README.md:104`; `settings.md:373`) |
| crane, naersk | neither, if `src` is a path and `pname`/`version` are set | both |
| rostnix | `builtins.exec` | iets: no; stock Nix: only with the unsafe option |
| cargo-dyndrv | dynamic derivations | iets evaluates it; stock Nix needs ≥ 2.36 with experimental features on the daemon |

sciexp/ironstar's `combinedSrc` is a `runCommand` output, so reading `Cargo.lock` out of it would be IFD under crane.

iets itself is LGPL-2.1-or-later (`Cargo.toml:4`), outside the Apache/MIT/MPL/BSD set.
vanixiets already uses it as its evaluator, so this note records the licence without counting it against the evaluator.

## Bazel with Nix

No large public repository runs Rust with rustc taken from nixpkgs and remote caching, except TokTok/toktok-stack.
TokTok takes rustc from nixpkgs through rules_nixpkgs and uses a self-hosted bazel-remote cache.
Its builds run inside a NixOS container, so the store paths exist on every builder.
NativeLink's LRE is the only maintained design that makes remote execution work with Nix toolchains, by putting the same store paths in the executor images, and it is now under FSL, not an OSI licence.
The three high-profile repositories surveyed (project-oak/oak, openai/codex and can1357/oh-my-pi) all use the rustc that rules_rust or rules_rs downloads.
They treat Nix as a devshell (oak) or as a parallel cargo/crane build (codex, oh-my-pi), not as Bazel's toolchain source.

### project-oak/oak

Bazel and Nix are loosely coupled in oak, with Nix acting as an environment provider.
Rust toolchains come from `rust_repository_set` in `bazel/rust/extensions.bzl`, using static.rust-lang.org sha256s from `bazel/rust/defs.bzl`.
The C/C++ toolchain is `toolchains_llvm` 1.6.0 with a Debian GCC 12 sysroot (`MODULE.bazel:58-111`).
`flake.nix:57-59` pins the same nightly for cargo and crane, with the comment "kept in sync with bazel/rust/defs.bzl", so two toolchain definitions are kept in step by convention.

Several things leak from the Nix shell into Bazel:

- `.bazelrc:24-25` hard-codes `-L/nix/store/6nmmi317...-libiconv-109.100.2/lib` into `extra_rustc_flags`;
- `.bazelrc:56-59` passes `--action_env=PKG_CONFIG_PATH`, which the shell sets to `${pkgs.openssl.dev}/lib/pkgconfig` (`flake.nix:184`);
- the comment at `flake.nix:195-200` says rules_foreign_cc `preinstalled_*` toolchains "resolve these tools from PATH rather than building them hermetically".

[INFERENCE] These store-path strings enter action keys, so a nixpkgs bump invalidates the cache.
The files behind them are not declared Bazel inputs, so a cache hit can mask a missing path on another machine.

The remote cache is `--remote_cache=https://storage.googleapis.com/oak-bazel-cache` under `--config=unsafe-fast-presubmit`, explicitly not trusted for release binaries (`.ci.bazelrc:22-30`).
`rules_nixpkgs_core` is used only by `oak_containers/kernel/internal/extensions.bzl` (`nixpkgs_git_repository` plus `nixpkgs_package`) to build kernels.

### openai/codex

Bazel and Nix are independent in codex.
It uses Bazel 9.3.3 with `rules_rs` 0.2.3 (hermeticbuild/rules_rs, Apache-2.0, a reimplementation of crate_universe that wraps a patched rules_rust; see the patch list for `rules_rs` and `rules_rust` in `MODULE.bazel`).
The C/C++ toolchain is `llvm` 0.8.11 from hermetic-llvm, overridden to a pinned commit (`MODULE.bazel:23-38`).
`flake.nix` only builds `codex-rs` with `makeRustPlatform` and offers a cargo devshell.

Until PR #61370 (merged 2026-11-13), `.bazelrc` had `buildbuddy-generic`, `buildbuddy-openai` and `*-rbe` presets: `--bes_backend`, `--remote_cache` and `--experimental_remote_downloader` at `grpcs://{remote,openai}.buildbuddy.io`, plus `--remote_executor` for RBE.
The RBE platform is a Docker image `mbolin491/codex-bazel@sha256:...` with exec_properties `container-image`, `Arch` and `OSFamily` (`rbe.bzl`).
Today `.github/scripts/run_bazel.py:12-18` strips the remote-execution configs ("remote execution, which is unavailable on CI runners").
Lines 101-131 of the same script add `--remote_cache=https://storage.googleapis.com/$CODEX_BAZEL_GCS_BUCKET` with `--google_credentials`, and uploads happen only on pushes to `main`.
`.bazelrc:62-68,78-83` keeps the RE tuning settings: `--remote_download_toplevel`, `--remote_timeout=3600`, `--jobs=800` under `:remote`, and `--extra_execution_platforms=//:rbe`.
`.bazelrc:39-40` notes that "rules_rust doesn't implement this flag [pipelined_compilation] properly with remote exec".

### can1357/oh-my-pi

Bazel and Nix are also independent in oh-my-pi.
It uses Bazel 9.2.0 with rules_rust 0.71.3 and nightly 2026-11-08, with all component sha256s pinned (`MODULE.bazel:55-110`).
C/C++ comes from `hermetic_cc_toolchain` (zig), plus clang-cl/xwin and a Linux-hosted darwin toolchain.
The Nix flake builds the native addon with crane (`nix/native.nix:201-217`), and the devshell is bun plus a rust-overlay toolchain read from `rust-toolchain.toml` (`flake.nix:72-74`), with no bazel.

`.github/actions/bazel-cache/action.yml` emits `--remote_cache=$VMON_CACHE_URL/bazel` with `--config=cache-rw` on branches and tags or `cache-ro` on pull requests.
Both configs set `--remote_local_fallback`, `--remote_retries=2` and `--remote_timeout=60s` (`.bazelrc:102-113`).
The repository cache is baked into the runner template at `/opt/bazel-repo-cache`.
On a miss the vmon node asks peer nodes, and it evicts LRU (`infra/docs/03-caching.md:25-33`).
The vmon cache server is not public; its implementation and licence are UNVERIFIED.

Pipelining is off because rmeta-only dependencies break `rust_test(crate=...)` when the dependencies export `macro_rules!` (`.bazelrc` lines 26-28).
`CARGO_BAZEL_ISOLATED=0` and `CARGO_BAZEL_TIMEOUT=1800` are set because `cargo-bazel splice` re-clones the crates.io index (`.bazelrc` lines 13-24).

### rules_rust

rules_rust runs one `Rustc` action per crate target (`rust/private/rustc.bzl:2103/2131`).
With `--@rules_rust//rust/settings:pipelined_compilation` (default False, `settings.bzl:105-115`) it adds a `RustcMetadata` action (`rustc.bzl:2116`), so dependants can start on the `.rmeta`.
The current implementation runs `--emit=metadata,link` and kills rustc once the `.rmeta` is written (`util/process_wrapper/main.rs:34-51`); issue #3977 calls it "fragile (races rustc's output)".
The Buck2-style `-Zno-codegen` hollow-rlib replacement (PR #3870, flag `incompatible_use_unstable_no_codegen_for_pipelining`, needs `RUSTC_BOOTSTRAP=1`) is still open, and the flag is absent from the tree.
Two of the three surveyed repositories disable pipelining for correctness or remote-execution reasons.

`experimental_use_cc_common_link` (default False, `settings.bzl:118-125`) links `rust_binary` and `rust_test` with `cc_common.link` through the registered cc toolchain instead of rustc.
It is relevant when that cc toolchain comes from Nix or hermetic-llvm.

rules_rust has no persistent worker and no `-Cincremental`: grep finds no "incremental" or "worker" in `rust/`.
Issue #412 "Persistent worker for Rust rules" has been open since 2020-09-20.
Its latest comment (2026-02-26) describes an out-of-tree AI-written prototype that captures incremental state locally; it is not merged.

Third-party crates go through `crate_universe` (`crate.from_cargo` / `crate.spec`), which runs the `cargo-bazel` binary in a repository rule to splice and resolve against `Cargo.lock` and generates BUILD files into `@crates`.
Results are cached in `MODULE.bazel.lock`.
Native `-sys` crates need `crate.annotation(build_script_tools/env/toolchains, ...)` (oh-my-pi, PulseBeam), and codex carries patches.
Build scripts become a `CargoBuildScriptRun` action (`cargo/private/cargo_build_script.bzl:719`) whose `OUT_DIR` is a declared tree artifact, and the script binary is built in exec configuration.

`bazel run @rules_rust//tools/rust_analyzer:setup -- vscode|neovim` writes editor configuration, after which rust-analyzer uses Bazel `discover` and `flycheck` with the Bazel toolchain (`docs/src/rust_analyzer.md`).
Two bugs are open: #3447 "Project discovery does not create a valid sysroot" (updated 2026-11-30) and #4203 "sysroot enrichment fails: no cargo in rust_analyzer_toolchain".
In practice both oh-my-pi and codex keep cargo as the inner loop and use Bazel for CI and artifacts.

Nothing is finer than a crate.
A source edit reruns that crate's whole rustc action, with no codegen-unit reuse and no incremental query cache.
[INFERENCE] Every downstream crate whose input `.rlib`/`.rmeta` bytes changed also reruns; Rust's crate hash (SVH) normally changes with any source edit, so early cutoff is rare.
Lint levels set in Cargo `[lints]` are not read by the clippy aspect, so codex (`.bazelrc:109-149`) and oh-my-pi both restate them.

### rules_nixpkgs

rules_nixpkgs is actively maintained.
v0.14.0 (2026-09-04) brought full Bazel 7 support, the `flake_package` tag, macOS ARM and `rust_analyzer_toolchain` (#656).
v0.14.1 (2026-09-30) and v0.14.2 (2026-11-27) added Bazel 9 compatibility and multi-output derivations.

`rules_nixpkgs_core` has module extensions (`core/extensions/{repository,package,rules_nixpkgs}.bzl`) and is in the BCR (0.10.0–0.14.1).
`rules_nixpkgs_rust`, `_cc`, `_java`, `_go` and the other per-language modules are not in the BCR, so TokTok uses `archive_override` from the GitHub release tarball.
`toolchains/rust` has no module extension; `nixpkgs_rust_configure` (`toolchains/rust/rust.bzl:215`) is a WORKSPACE-style macro that callers wrap themselves (TokTok `tools/workspace/nix_rust.bzl`).
`toolchains/rust/MODULE.bazel` declares `rules_rust` 0.35.0, which under MVS is a floor.
Under bzlmod, the `~` in canonical repository names breaks Nix path literals (README ~L2307, NixOS/nix#7742).

Remote execution is the hard part.
Repository rules realise store paths on the client, and executors must have identical `/nix/store` paths.

- `BAZEL_NIX_REMOTE=<ssh host>` builds on a remote store over `ssh-ng://`, adds a GC root and copies back (`core/nixpkgs.bzl:422-455`; #404).
  Executors mount that server's `/nix/store` read-only over NFS, as `docs/remote-execution-tutorial.md` shows for VMs and for Buildbarn on k8s.
- `BAZEL_NIX_CACHE=<store URL>` (PR #788, merged 2026-11-30, not yet in a release) publishes each built closure with `nix copy --to`, so executors can substitute (for example from snix-store) instead of sharing a writable store.
- The Tweag blog post "Bazel remote execution with rules_nixpkgs" dates from 2024-02-29, and the infrastructure repository tweag/nix-bazel-remote-execution-infra was last pushed 2024-06-27.
- Issue #180 "Support remote execution" is still open.
  The 2023-01-10 REAPI working-group notes it records favoured path remapping or per-action platform properties listing derivations, but neither was adopted, and cross-OS clients (macOS client, Linux executors) remain unsolved.
- [INFERENCE] The client evaluates for its own `system`, so a darwin laptop cannot feed Linux executors.

A code search (`gh search code` for `rules_nixpkgs` in `MODULE.bazel`, 29 repositories, and for `nixpkgs_rust_configure`, 18 hits) found these users.
Rust-relevant: TokTok/toktok-stack (rustc from nixpkgs plus bazel-remote); rules_rust's own `examples/cross_compile_nix`; PulseBeamDev/pulsebeam (AGPL-3.0, 70★; `rules_nixpkgs_core` for SDK and runtime only, rustc through rules_rust, `--config=nativelink` at `grpc://127.0.0.1:50051`); pulseengine/gale and rivet; xoxd-ai/agent-switchboard (Nix C toolchain, rules_rust rustc); DolceTriade/blade (13★, WORKSPACE, last push 2025-12); codyps/remule.
Others: Tweag's own rulesets (rules_haskell, gazelle_cabal) and oak.
tweag/nix_bazel_codelab has no Rust (Go, Java, Node) and was last pushed 2024-10-29.

### Bazel inside a Nix derivation

nixpkgs `buildBazelPackage` (`pkgs/build-support/build-bazel-package/default.nix`, last change 2026-11-07) works in two phases.
The `deps` phase is a fixed-output derivation (`outputHash`, lines ~154-275) that runs `bazel fetch` with `--repository_cache=` and tars `$bazelOut/external/`; under bzlmod, repositories are re-pinned through `--vendor_dir` and `VENDOR.bazel` (lines ~326-348).
The build phase runs Bazel offline in the Nix sandbox with a fresh `--output_base` and injects `NIX_CFLAGS_*` as `--copt`/`--linkopt`, because "Bazel sandboxes the execution of the tools it invokes" (lines ~366-380).

The whole Bazel build is therefore one Nix derivation.
Bazel's action cache, disk cache and CAS start empty on every build and die with it, and no `--remote_cache` is reachable from a sandboxed non-FOD.
Per-crate reuse across commits disappears; the only reuse is Nix's all-or-nothing output hash.
The deps FOD hash must be updated whenever any external repository changes, and it is platform-sensitive (the `.marker` comments in the source).
[INFERENCE] This is the crane trade-off at coarser granularity: more hermetic, but strictly worse caching than crate2nix.
Whether Bazel's linux-sandbox works inside the Nix build sandbox (nested namespaces) was not checked: UNVERIFIED.

### What remains rough

Remote execution with nixpkgs toolchains requires a shared NFS store (`BAZEL_NIX_REMOTE`) or substituting executors (`BAZEL_NIX_CACHE`, unreleased).
Cross-OS clients are unsolved, and the only polished alternative (NativeLink LRE) is FSL.
A remote cache alone is fine if every client resolves the same store paths, for example the same nixpkgs pin on Linux; mixed darwin and Linux clients produce disjoint keys [INFERENCE].

rust-analyzer works through rules_rust discover but has open sysroot bugs (#3447, #4203), and every surveyed repository keeps cargo for editing.

Cargo and Bazel drift apart.
crate_universe splicing is slow on cold caches, `-sys` crates need annotations, Cargo `[lints]` are ignored by the clippy aspect, and two lockfiles (`Cargo.lock` and `MODULE.bazel.lock`) must move together.
A patched rules_rust is common: codex carries 5 patches, oh-my-pi 1, PulseBeam 2.

rules_rust caches no finer than a crate, has no incremental compilation and no persistent worker, and its pipelining is fragile.
A Bazel build therefore gives crate2nix-level granularity plus a shared action cache, not a faster edit-compile loop than `cargo` with incremental compilation [INFERENCE].

## Buck2 and other build systems

### Buck2 with Nix

tweag/buck2.nix supplies toolchains through `flake.package`, a rule that runs `env -- nix build --out-link <buck-out>/out.link path:<flake>#packages.<system>.<pkg>.<output>` as an action with `local_only = True` (`flake.bzl:45-56`).
The resulting symlink becomes `RunInfo` for `rustc`, `rustdoc` and `clippy-driver`, which feed `nix_rust_toolchain`, a wrapper around the prelude's `RustToolchainInfo` (`toolchains/rust.bzl:29-51`).
Rust, C/C++ and Python are supported; Haskell is an open pull request (#1).

The Nix store path enters compile actions only as a symlink path.
Nothing in buck2.nix gets the toolchain closure onto remote-execution workers, so remote execution needs workers that already hold matching `/nix/store` contents [INFERENCE from `flake.bzl:56`; the blog and docs do not address remote execution].

`nightly_features` defaults to `False` in buck2.nix (`rust.bzl:62`), while the prelude itself defaults to `True` (`rust_toolchain.bzl:232`).
With it off, dependants wait for the full rlib instead of the `-Zno-codegen` hollow rlib (`rust_library.bzl:246-249`).
Setting `nightly_features = True` brings pipelining back on stable nixpkgs rustc, because the rules then set `RUSTC_BOOTSTRAP=1` (`rust_toolchain.bzl:218-226`).

ghuntley/overalls (MIT, 1.7k★, labelled "[experimental]", pushed 2026-11-26) follows a heavier pattern.
Nix builds the entire set of Buck2 cells: the prelude, every toolchain as a store path, and a reindeer third-party cell generated from the root `Cargo.lock` through `importCargoLock` (`nix/buck/cells.nix`, `nix/buck/rust.nix`).
Store paths enter action keys through configuration, and a remote cache and remote-execution client (Namespace, a commercial service) is configured only when a token is present (`.buckconfig`).
Hermetic targets build only on x86_64-linux; on darwin the tools are stubs and the rust cell is empty (`cells.nix` comment "ADR-0269 M9").
This is the most complete public Nix-led Buck2 Rust setup the survey found, and its own comments show the cost: a generator, ADRs, and platform carve-outs.

### Rust actions in the Buck2 prelude

Libraries get three compile flavours: `metadata-fast` (`--emit metadata`), `metadata-full` (`--emit link -Zno-codegen`, a hollow rlib) and `link` (`build_params.bzl:73-79`; `build.bzl:1992-2010`).
Cargo pipelines within one rustc process, whereas Buck2 runs two rustc processes per library, and both runs must agree byte for byte.
Issue #1206 (2026-01) shows how that breaks: a build script that bakes in `env!("OUT_DIR")` gives the two compiles different output, and rustc fails with "can't find crate" under remote execution.
The maintainer's reply: "a common pitfall... There are no docs on it."

`incremental_enabled` adds `-Cincremental` and sets `local_only`, `no_outputs_cleanup` and `allow_cache_upload=False`.
The source comment says incremental rlibs are not reproducible (rust-lang/rust#139453) (`attrs.bzl:275-281`; `build.bzl:2253, 2279-2316`).
Each target is therefore either incremental (local, not shared) or cacheable (shared, not incremental), never both.

Buck2 has generic dep files (`docs/about/why.md:74-76`), but the Rust rules do not use them: `rg dep_files prelude/rust` returns nothing, and only `prelude/cxx` does.
Early cutoff in Rust comes only from content-addressed action keys: if a dependency's rmeta digest is unchanged, dependants hit the cache.
[INFERENCE: rmeta usually changes on any edit, including span changes, so cutoff is rare until upstream relink-don't-rebuild (RDR) lands.]

Without remote execution, Buck2's dep-file state is held in memory and lost when the daemon restarts, which forces a rebuild of everything (issue #976, open; the maintainer suggested sqlite in 2025-06).
No local disk action cache exists in `app/` (no sandbox and no disk-cache code).
In practice a CI cache needs at least a cache-only REAPI server: bazel-remote or Buildbarn.

### Remote execution and Bazel interoperability

Buck2's docs say it was "successfully tested ... against EngFlow, BuildBarn and BuildBuddy" (`remote_execution.md:10-15`), and the repository also has `examples/remote_execution/nativelink`.
The licence consequences are in the backend table above: of these, only Buildbarn gives OSI-licensed remote execution.

Bazel rule sets such as rules_rust, rules_nixpkgs and bzlmod modules cannot be loaded by Buck2.
The two share the Starlark language and the REAPI wire protocol, but not the rule API or the module system.
There are no migration docs; the maintainer said in #509 (2023-12): "There is no documentation yet... nothing is ready yet."
The only interoperability experiment is #421 (open), in which ndmitchell built C++ examples from Bazel `BUILD` files by writing a shim `rules_cc` over Buck2's own C++ rules.
That is macro mapping at the BUILD-file level; the Bazel rule implementations do not run.
Buck2's docs list deliberate differences: dynamic deps, anonymous targets, no phases, `toolchain_deps` (`docs/about/why.md:54-114`).

### Production use and maintenance

The survey verified no non-Meta production Buck2 Rust user.
Mercury funds buck2.nix, but the Tweag post describes Rust only as a hello-world, and the open buck2.nix work is Haskell.
overalls is public but labelled experimental.
`buck2hub/cargo-buckal` (MIT, 28★, pushed 2026-09) is a Cargo→BUCK generator, not evidence of production use.
One detailed 1,000-crate case study planned a Buck2 plus reindeer pilot with go/no-go criteria, then never ran it, because cutting fan-out paid off more (ryle.dev/blog/rust-incremental-builds-without-bazel, 2026-08/11).

Active external contributors appear in the issues: cormacrelf, Ralith, thoughtpolice, Tweag.
Outside the core, the prelude is uneven.
In #1277 (2026-05) a reporter says the Java/Kotlin prelude parts "aren't particularly well-tested... outside of Facebook", and that NixOS needs fetched binaries replaced through custom toolchains.

Buck2 in its Nix form is still an integration project.
buck2.nix is maintained by one person and handles toolchains only; the overalls approach is hermetic only on Linux; there is no local sandbox; pipelining needs `nightly_features`; there is a split-compile determinism trap (#1206); and no non-Meta production Rust user is public.
Buck2 is a Bazel-sized migration without access to Bazel's rule ecosystem.

### Other candidates

Tangram with tgrustc has the design closest to Bazel-style caching for dependencies with cargo incremental for workspace code.
It is a `RUSTC_WRAPPER`: vendored crates become sandboxed, content-addressed processes that hit the cache across machines, while workspace members and build scripts run as host rustc (`passthrough.rs:8-37`; `test-remote-cache.nu:3-8`).
It is blocked by being pre-1.0 (`v0.0.0`), by using its own store and server rather than Nix or REAPI, and by having a single vendor.

Brioche builds the whole workspace with one `cargo install` per recipe (`project.bri:319-358`), which is coarser than crane.
zb has no Rust support and is labelled not for production.
Neither is a candidate.

snix and the TVL depot confirm that the crate2nix-per-crate pattern holds up in a production-grade Nix monorepo.
They use a checked-in `Cargo.nix`, a CI freshness check (`mkCrate2nixFastCheck`, `utils.nix:214-224`), and drvPath-diff target skipping in the Buildkite generator.
snix is GPL-3.0, and the licence of the `nix/buildkite` tooling is UNVERIFIED (no LICENSE file in that tree).

Pants, Earthly and moon are not viable as hermetic per-crate Rust caches: Pants deprecated its Rust backend, Earthly is unmaintained, and moon caches unsandboxed tasks.

## Upstream cargo and rustc status

Stable Rust is 1.100, released 2026-11-12 (source: cargo `doc/book/src/CHANGELOG.md`).

| Feature | Status 2026-11 | Evidence |
|---|---|---|
| `build.build-dir` (split intermediates from artifacts) | **stable since 1.91** | CHANGELOG:1809 |
| new per-unit build-dir layout | **stable since 1.100**; described as "unblocks... cross-workspace caching"; the layout itself is not a stable interface | CHANGELOG:260-267; `unstable.md:2434-2436` |
| `--artifact-dir` | unstable (#6790 open) | `unstable.md:233-254` |
| per-user / cross-workspace shared cache | **design phase, nightly target in 2026**; the goal lists "could be extended... to be pre-populated from a remote cache" as future work | rust-project-goals `2026/cargo-cross-workspace-cache.md`; cargo#5931 open |
| `-Zbuild-plan` | **removed in 1.93** | CHANGELOG:1522-1528; cargo#16212 |
| `--unit-graph` | unstable, nightly only; #8002 open, last updated 2023 | `unstable.md:751-770` |
| fine-grained build-dir locking | unstable (`-Zfine-grain-locking`, #4282) | `unstable.md:1711-1715` |
| parallel front end `-Zthreads` | unstable; tracking issue rust#113349 open (updated 2026-11-24); the 2026 goal is to "start the feature stabilization process" | `2026/parallel-front-end.md` |
| relink-don't-rebuild (RDR) | **not merged**; implementation PR rust#156940 open (updated 2026-11-18); tracking issue rust#158844; recompiles dependants only when a public-API hash changes | `2026/relink-dont-rebuild.md` |
| `hint-mostly-unused` | unstable in rustc (rust#144055 open) and in cargo (`-Zprofile-hint-mostly-unused`, #15644) | `unstable.md:915-945` |
| Cranelift backend | **nightly only** (`rustc-codegen-cranelift-preview`; no Windows aarch64); a 2026 goal targets 2× backend speed; measured gain over LLVM: 5-12% on Zed incremental builds | cg_clif README:8-21; `2026/improve-cg_clif-performance.md` |
| `-Zembed-metadata=no` | unstable; planned to become the default | `unstable.md:1864-1880` |
| wild linker | 0.11.0 (2026-10-24), Apache/MIT; **Linux ELF only**; Mach-O, Windows and incremental linking are future work | wild README:38-51 |
| sccache | v0.20.1 (2026-11-24), Apache-2.0; see the comparison table for coverage | sccache `docs/Rust.md`; `docs/Webdav.md` |

The stable build-dir split and per-unit layout (1.91, 1.100) are groundwork.
The features that would matter are the cross-workspace cache with a remote-cache extension, RDR, and the parallel front end, and none of these is stable yet.
Today's shipped options are sccache (partial coverage), wild (Linux only), and cranelift (nightly only).

## Edit-compile-test loop by option

Plain cargo with a stable build-dir is the baseline.
An edit triggers rustc incremental on the edited crate, recompiles every dependant that is not fresh, and links.
It is fast for leaf edits and slow on fan-out, and it shares nothing across machines unless sccache is added, which then gives up incremental and linked crates.

crate2nix with a binary cache (Attic in the survey, niks3 in vanixiets) lets CI reuse every unchanged crate across machines.
An edit rebuilds the crate and all its dependants with no rustc incremental and no rmeta pipelining.
Per-derivation overhead from evaluation and sandbox setup comes on top; Garnix's write-up says this overhead "negat[ed] the benefits" in earlier per-module efforts.
Developers still use cargo locally, which gives two build graphs that can diverge.

Buck2 (buck2.nix or Nix-generated cells) with Buildbarn or bazel-remote does, by default, a cacheable non-incremental compile of the edited crate (both metadata-full and link), pipelines its dependants, and hits the cache for any dependant whose inputs are unchanged.
Turning on `incremental_enabled` per first-party target recovers cargo-like single-crate speed, but those outputs never reach the cache.
Without remote execution, a daemon restart loses the local cache state (#976).
IDE support needs `rust-project`; third-party crates need reindeer plus fixups, and first-party crates need a generator (or cargo-buckal).

Tangram's tgrustc leaves the cargo loop unchanged for workspace members, keeping incremental, while dependencies come from a shared content-addressed cache.
This is the best of both in principle, but the toolchain is immature and not based on Nix.

## sciexp/ironstar measurements and what they imply

sciexp/ironstar commits a `Cargo.nix` generated by crate2nix 0.15.0.
It has 29,457 lines and 576 `crateName` entries, matching 576 `[[package]]` entries in `Cargo.lock`.
The crate2nix pin is `c994c839` (2026-05-25) and the nixpkgs pin is 2026-05-01 (`flake.lock`).
The nixpkgs pin predates `useClippy` (nixpkgs 1c56877f68, 2026-06-16), and the crate2nix pin predates the evaluation-performance PR #489 (2026-06-29).

There is no IFD.
`Cargo.nix` is imported directly (`modules/rust.nix:343-356`), and `cargo-nix-lock-sync` checks that it stays in lockstep with `Cargo.lock` (`modules/checks/cargo-nix-lock-sync.nix`).

`release` is a top-level argument to `Cargo.nix`, so dev and release each need their own import (`rust.nix:339-356`).
Every dependency is therefore compiled twice, and the build-graph snapshot records 442 distinct release compiles.

The cache unit is one `buildRustCrate` derivation per crate per root.
The snapshot (`modules/apps/build-graph-snapshot/snapshot.json`) records 202 dev-profile crates with more than one derivation, 386 extra compile derivations in total, and tokio built 5 ways, zenoh 6 and sqlx 4.
The cause is that crate2nix resolves features separately for each root package (`default.nix:325-334`, `features = mergedFeatures.${packageId}` at `:362`) and memoizes per root (`:335-336`).

There is one `runTests` check per member (`rust.nix:386-394`), and `crateWithTest` recompiles the member with `buildTests = true` and dev-deps added (`default.nix:156-160,368`).
Measured: a leaf edit reruns 2 of 11 member suites, and a cold store pays a one-time warming of about 180 dependency crates for the test variants (`openspec/changes/archive/2026-06-14-migrate-crane-to-crate2nix/measurements.md:325,403,408`).

Clippy does not reuse dependency rlibs.
It is one monolithic `cargo clippy` over `importCargoLock`, which recompiles the whole workspace each time it runs: 530 s from a warm dependency store (`rust.nix:203-232`; `measurements.md`, section "Task 3").

Fixed-name `builtins.path` plus a filter keep unrelated commits from rebuilding anything (`rust.nix:53-75,251-260`).
rust-embed crates get per-member source trees built with `runCommand` (`rust.nix:274-290,319-336`).

Measured rebuild cones, crate2nix against crane (`measurements.md:189-198,546`):

- bumping `adler2` (shallow) rebuilds 13 of 504 crate derivations;
- bumping `libc` (deep) rebuilds 135 (27 %);
- crane rebuilds the same 7 derivations either way, one of which is the `ironstar-deps` blob that recompiles every dependency.

For comparison, unit2nix's README self-reports on a 457-crate workspace: a local edit rebuilds 31 crates, a serde bump 133, a tokio bump 70.

Measured evaluation time for a single root (`drvPath`, aarch64-darwin) is 1.58 s for crate2nix against 1.28 s for crane, a ratio of 1.23 (`measurements.md`, section "Task 2.5").
CI evaluates 16 roots, and each root runs its own feature resolution.
No whole-CI evaluation number for sciexp/ironstar was found: UNVERIFIED.
With 11 members and 576 crates, sciexp/ironstar sits in the cheap regime of the PR #443 and PR #497 measurements.

What these imply for sciexp/ironstar:

- the per-crate cone is already much smaller than crane's all-dependencies blob for shallow bumps;
- the largest avoidable cost is duplicated derivations from per-root feature resolution and the separate dev and release imports, which `Cargo.json` mode (with PR #491 for local sources) or cargo-hakari (with crate2nix PR #479) would reduce;
- clippy is the slowest check and would gain most from per-crate clippy through nixpkgs `useClippy`, once the nixpkgs pin moves past 2026-06-16 and crate2nix exposes it [INFERENCE: untested through `crateOverrides`].

## Several workspaces and heavy dependencies

Several Cargo workspaces with separate lock files under one flake share a crate derivation only when the whole recursive input set matches.
Nix deduplicates by derivation hash, so two `Cargo.nix` files produce the same crate derivation exactly when version and source hash, features, every dependency's derivation, rustc, nixpkgs `buildRustCrate`, overrides, `release` and codegen units all match.
Separate lock files drift transitive versions, and feature sets differ (per root in `Cargo.nix` mode, per workspace in JSON mode).
Sharing is therefore realistic for leaf third-party crates and unlikely for hubs such as tokio or arrow; within one workspace, sciexp/ironstar already shows 5 tokio and 6 zenoh variants.
A crate shared by path gets identical `cleanSourceWith` store paths when its filtered contents match, so its source is shared, but its derivation is shared only if its dependency closure also matches.
Every workspace should receive the same `buildRustCrateForPkgs` override and toolchain.
Cross-workspace sharing in practice has not been measured: UNVERIFIED.

Planned heavy dependencies:

| Dependency | Evidence | Status |
|---|---|---|
| lance | uses prost-build; nixpkgs `defaultCrateOverrides` gives `protobuf` to `prost-build` itself (`default-crate-overrides.nix:313-319`); crates whose build scripts call protoc probably need their own override [INFERENCE] | partly inferred |
| datafusion, arrow | sciexp/ironstar already builds arrow 3 ways; whether they depend on `target_has_atomic` cfgs (crate2nix #469) | UNVERIFIED |
| axum | proc-macro heavy; native builds are fine (sciexp/ironstar); cross builds with proc-macros: crate2nix #397, open | native OK, cross open |
| turso | | UNVERIFIED |
| build scripts in general | jobserver/`MAX_JOBS` for build scripts is crate2nix #69, open since 2020, so cc-heavy `-sys` crates build serially; aws-lc-rs: #376, open | open issues |
| pyo3 | no nixpkgs default override; set `PYO3_PYTHON` (crane `faq/rebuilds-pyo3.md`) | needs an override |
| the pyo3 wheel via uv2nix | uv2nix/pyproject.nix build maturin projects with vendored `cargoDeps` + `cargoSetupHook`, one monolithic cargo build per wheel (`pyproject.nix build/checks/build-systems.nix:492-512`); crate2nix emits a cdylib, not a wheel, so the wheel would need a custom wrapper | no per-crate path today |

## Dead, stale or not usable under the constraints

- Dead or stale: nocargo (last commit 2025-04-30), cargo2nix (last commit 2025-06-19), `cargo -Z build-plan` (deleted), thoughtpolice/buck2-nix (deprecated), Pants' Rust backend (deprecated), Earthly (unmaintained), Garnix (service shut down).
- Experimental features removed: Lix has removed dynamic and content-addressed derivations.
- Unlicensed (no LICENSE file): cargo-dyndrv and both nix-cargo-unit forks.
- Not OSI-licensed: NativeLink (FSL-1.1-Apache-2.0) and BuildBuddy's `enterprise/` tree, which holds its executor.
- Not Rust: nix-ninja; zb has no Rust packages.
- Needs `builtins.exec`, which iets lacks: rostnix.

## What would change the conclusion

Nix-native:

- crate2nix merging #491, #495 and #497 (and JSON-mode test sharing, #494) would make `Cargo.json` the clear stock-Nix choice for several workspaces.
- cargo stabilising `--unit-graph` would make unit2nix and rostnix-style planning viable on stable toolchains.
- The vanixiets fleet moving to Nix ≥ 2.36 with `dynamic-derivations` and `ca-derivations`, plus cargo-dyndrv adding a LICENSE file and macOS support, would open per-unit content-addressed builds without IFD.
- A measured critical-path benchmark of pipelined against atomic derivations would show whether per-unit Nix can match cargo's or buck2's incremental speed; today's evidence says it cannot.

Bazel with Nix:

- a released rules_nixpkgs with `BAZEL_NIX_CACHE` plus a public Buildbarn or bazel-remote deployment that uses it;
- a bzlmod extension for `rules_nixpkgs_rust` in the BCR;
- rules_rust PR #3870 merged;
- a rules_rust incremental or persistent-worker implementation landing.

Buck2, other systems and upstream:

- Buck2 shipping a local sandbox (#358) and persistent local dep-file state (#976);
- RDR merging and cargo using it;
- cargo's shared cache reaching nightly with a remote hook;
- Tangram reaching a stable release, or someone porting the tgrustc split (sandboxed dependencies, workspace members passed through) to a Nix- or REAPI-backed wrapper;
- a public non-Meta Buck2 Rust production report.

Also UNVERIFIED in the surveys: nixbuild.net and Flox Rust-specific features; the licence of TVL's `nix/buildkite`; the "kache" cache mentioned by ryle.dev (no repository found); NativeLink's earlier licence history (see the backend licence section for the disagreement).
