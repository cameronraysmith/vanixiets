---
name: preferences-nix-development
description: >
  Nix development conventions for flakes, derivations, modules, and code style.
  Use when authoring flake.nix files, writing derivations, builders or overlays,
  designing NixOS/nix-darwin/home-manager modules, deciding how configurations
  instantiate and share nixpkgs, editing flake input wiring or `follows`,
  gating a patched upstream boundary (out-of-tree kernel modules, patched
  sources) on recorded sources and revalidating it when the upstream moves,
  or following nix formatting and naming conventions.
  For check architecture and CI integration, see
  preferences-nix-checks-architecture and preferences-nix-ci-cd-integration.
---

# Nix development

- Most projects should contain a nix flake in `flake.nix` to provide devshell development environments, package builds, and OCI container image builds
- Verify builds with `nix flake check` and `nix build`

## Flakes and modules
- Use flakes for all nix projects, not channels
- Use hercules-ci/flake-parts to structure flake.nix files modularly where relevant
  - package: nix/modules/{devshell,containers,packages,overrides}.nix

## Flake module structure (import-tree, dendritic pattern)

Structure flakes with the dendritic pattern: a thin `flake.nix` whose `outputs` delegate to `flake-parts.lib.mkFlake { inherit inputs; } (inputs.import-tree ./modules)`, so every `.nix` file under the import-tree root is auto-discovered as a flake-parts module and merged into one module-system fixpoint.
This is the composition model used across repositories in this style.

Treat the import-tree root as a modules-only zone.
import-tree imports every `*.nix` under the root (excluding any path containing `/_`) and feeds each, content-blind and unconditional, to the module system, so a file that is not a valid flake-parts module crashes evaluation.
Keep non-modules outside the root: plain functions and data in `lib/`, pulled in from a module inside the root with `import ../lib/foo.nix`, and derivations in `pkgs/by-name/<name>/package.nix`, which `pkgsDirectory` turns into packages that modules consume.
A derivation used by an app, the devshell, a check or a host is such a package, never an underscore file a module imports by path.
A `*.nix.txt` file or a `/_`-prefixed path holds only parked code that nothing imports.

Distinguish discovery from merge.
Merge is location-independent: any module the fixpoint imports merges identically regardless of where it lives on disk.
Discovery is location-bound: `import-tree ./modules` only finds files under that root, so a `flake-module.nix` elsewhere is wired only if you add its directory as another root (`import-tree [ ./modules ./other ]`), filter by filename (`import-tree.filter (lib.hasSuffix "/flake-module.nix") [ ... ]`), or import it explicitly from a discovered module.

Litmus test for a file under the root: it must import to an attrset module or a function module; every config value it defines must target a declared option (or a freeform type such as `flake.*`); and a function form must end in `...` with formals drawn only from flake-level args (`pkgs`/`stdenv` are perSystem-only).
See `references/dendritic-module-composition.md` for the exact module-validity rules for both forms, the import-tree discovery API, and the common crash causes with fixes.

### Aspect discipline

- One concern per named module (an aspect), which may define its parts for several classes (NixOS, nix-darwin, home-manager) together.
- Importing a module enables it, so an aspect adds no `enable` option of its own; a host that should not have it does not import it.
- A host is an import list of named modules plus the values that differ by host, and data about a relation, such as an account's attachment to a host, lives in the relation record, not in the host's body.
- Settings every configuration of a class takes are named parts in one explicit list that the class's base module imports, so their membership and order are written in one place.
- A shared module carries a `key`, so a module reached through two import paths (a diamond) applies once.

## No import-from-derivation

Never read a derivation output at evaluation time.
`import`, `builtins.readFile`, `lib.importJSON`, `lib.importTOML`, `builtins.pathExists`, `builtins.readDir`, and `builtins.path` applied to a path inside a derivation's output (a `runCommand` result, a package's `${pkg}/share/...`, a converter such as `yaml2json` or `chart2json`) force that derivation to build in the middle of evaluation: import-from-derivation (IFD).

Why it is forbidden:
- Evaluation serializes on the build: the evaluator blocks until the derivation is realized, so no other attribute evaluates and no build is scheduled meanwhile.
- Evaluation becomes platform-bound: the IFD derivation must be buildable by the evaluating machine, so evaluating `aarch64-darwin` outputs on a Linux CI worker (or the reverse) fails or needs a remote builder just to evaluate.
- The work is invisible to caches and schedulers: `nix-eval-jobs`, CI, and `nix flake check` see the dependency only after building it, so it is neither parallelized nor reported as a job, and a cold cache turns evaluation into a build.

IFD-free patterns, in order of preference:
- Take data from a flake input, including `flake = false` inputs for plain source trees; reading files of an input is a source read, not a build.
- Interpolate store paths into strings (`"${pkg}/share/foo"`) instead of reading them; string context carries the dependency to build time without evaluating the contents.
- Commit generated data (JSON indexes, rendered manifests, goldens) to the repository, regenerate it with a recipe, and add an in-build guard that fails, printing the corrected data, when the committed copy drifts from what the build produces.
- Move the step into a build: do the conversion or comparison inside a derivation's builder rather than feeding its output back into Nix.
- Define a platform-independent check on one system, as `preferences-nix-checks-architecture` §System gating asks, and choose a system on which its evaluation is free of IFD.

Enforcement: CI evaluates with `allow-import-from-derivation = false` (in the CI service's `NIX_CONFIG`), and a recipe such as `just check-ifd` runs `nix-eval-jobs` over `checks.<system>` for every system with IFD disabled and lists each attribute that errors.
Verify a single attribute with `nix eval --raw --option allow-import-from-derivation false '.#<attr>.drvPath'`.
Some evaluators refuse IFD whatever the setting: iets, for one, fails the attribute with `import from derivation is not supported: … is not built`.
Under such an evaluator the fix is the same, remove the IFD; switching to the stock evaluator to get past the error only hides it.

An exception requires an argument in review showing that none of the patterns above applies, and a recorded decision naming the attribute; an IFD-dependent output stays out of `checks` until then.

## Best practices
- Follow nixpkgs naming conventions and style
- Do not add `inputs.<x>.inputs.nixpkgs.follows = "nixpkgs"` to upstream flakes; see "Never unify upstream inputs' nixpkgs"
- Place system-level config in modules/darwin/ or modules/nixos/, written as flake-parts modules that define the NixOS or nix-darwin module, because import-tree loads every file there as one (see "Flake module structure")
- Use home-manager.sharedModules for platform-specific home configuration

## Shell scripts and writeShellApplication

`pkgs.writeShellApplication` runs shellcheck during its `checkPhase`.
`nix build --dry-run` evaluates the derivation graph but does not execute build phases, so it will not catch shellcheck errors.

Run `shellcheck <file>` directly on shell scripts before committing.
This is faster than a full `nix build` and catches the same class of errors that `checkPhase` would surface.
A full `nix build` (without `--dry-run`) of the relevant derivation remains the definitive verification, as it executes `checkPhase` with the exact shellcheck configuration the derivation specifies.

## Command-line diagnostics

- Inspect a failed build's log with `nix log /nix/store/<drv-or-out>`, filtered for the relevant text, rather than re-running the build to see its output
- Find which package provides a given path with `nix-locate`, for example `nix-locate bin/ip`
- Look up flake attributes with `nix eval` rather than `nix flake show`
- For cross-architecture builds, use `nix-build --eval-system <system>`; in flakes, address the system attribute directly, for example `.#packages.x86_64-linux.hello`
- Generate or update a package patch by cloning the source, optionally applying the existing patch, making the edits, then producing the new patch with `git format-patch`

## Nix code style
- Format with `nix fmt`
- Use explicit function arguments, not `with` statements
- Prefer `inherit (x) y z;` over `inherit y z;`
- Use `lib.mkIf`, `lib.mkMerge`, `lib.mkDefault` appropriately

## Derivation authoring patterns

### mkDerivation anatomy

`stdenv.mkDerivation` builds packages through a sequence of phases: `unpackPhase`, `patchPhase`, `configurePhase`, `buildPhase`, `installPhase`, and `checkPhase`.
Each phase can be overridden independently, and `checkPhase` runs only when `doCheck = true`.

`nativeBuildInputs` provides tools needed at build time that run on the build platform: compilers, code generators, `pkg-config`, `cmake`, `meson`.
`buildInputs` provides libraries and packages needed at runtime or that propagate to downstream consumers.
When cross-compiling, this distinction determines which packages target the build platform versus the host platform.
Conflating the two causes silent failures in cross-compilation and missing runtime dependencies.

### Language-specific builders

Rust workspaces use crate2nix, not crane.
crate2nix generates `Cargo.nix` from `Cargo.lock` with one derivation per crate, so a changed dependency rebuilds only that crate and the crates above it.
crane compiles all dependencies into one artifact, which any change to `Cargo.lock` invalidates as a whole.
Commit the generated `Cargo.nix`, so that evaluation needs no import-from-derivation, and add a check that regenerates it and fails when the committed file differs.
The Rust section of `preferences-nix-checks-architecture`'s `references/derivation-patterns.md` has a build, test and clippy check for each workspace member.
Packaging someone else's released Rust program is a different case, for which nixpkgs' `rustPlatform.buildRustPackage` is enough.

For a PyO3 package, build the library with crate2nix too and assemble the wheel around it, as the interop section of `derivation-patterns.md` shows, so that an edit to the bindings does not compile their dependencies again.
nixpkgs' `rustPlatform.maturinBuildHook` is simpler and suits a small dependency graph, but it compiles the whole graph in one derivation.

Python packaging uses uv2nix and pyproject-nix rather than nixpkgs' `buildPythonPackage`.
The uv2nix approach reads `uv.lock` files via `workspace.loadWorkspace`, produces nix overlays through `mkPyprojectOverlay`, and composes them with `pyproject-build-systems` into a Python package set.
`mkVirtualEnv` produces the final installable environment.
Reference repos: `pyproject-nix/pyproject.nix`, `pyproject-nix/uv2nix`.
The nixpkgs `buildPythonPackage` remains a fallback for packages not managed by uv that need nix-specific fixups.

JavaScript packages use bun2nix with `fetchBunDeps` for reproducible dependency fetching from `bun.lock` files.

### Overlay authoring

Prefer `pkgs-by-name-for-flake-parts` auto-discovery from `pkgs/by-name/` over manual overlay definitions.
Each subdirectory under `pkgs/by-name/` contains a `package.nix` that returns a derivation, mirroring the nixpkgs `pkgs/by-name` convention.
`pkgs-by-name-for-flake-parts` calls it with `callPackage` (through its `pkgsDirectory` option), so nixpkgs attributes, sibling by-name packages and `inputs` arrive as named arguments; a `pkgs/by-name/docs/package.nix` can take `inputs`, `bun` and its sibling `docs-deps` that way.
Use explicit overlays when modifying existing nixpkgs packages or when cross-package composition requires it.

When an upstream package breaks on one platform, fix it locally with an overlay scoped to exactly that platform and leave every other platform's derivation untouched.
An overlay for `clipboard-jh` is an example: nixpkgs builds `clipboard-jh` with `gcc15Stdenv` on every platform, but its Darwin sources are Objective-C++ that need clang's `-fobjc-arc`, so the overlay replaces `gcc15Stdenv` with the default (clang) stdenv on Darwin only and returns `prev.clipboard-jh` unchanged elsewhere.
Scoping the override keeps the Linux store path identical to upstream's, so the Linux build still substitutes from the public cache and the overlay's blast radius is the one platform that was broken.
Under a policy of proposing an upstream patch only after the local fix has been used through many real iterations, the overlay is where the fix earns that evidence.

### Pinned external boundaries and their revalidation

Some derivations patch or extend an upstream they cannot test in an ordinary build, and must fail loudly when the part of that upstream they depend on moves.
A patched out-of-tree kernel module is the common case.
Patched against one kernel, it can compile cleanly against another and still misbehave, because the code around the patch, a header it includes or the configuration it was built with has changed; nothing in an ordinary build notices.
Pinning the boundary converts that invisible risk into a visible question a person answers before the new upstream reaches a system.

Pinning the exact upstream version, or the hash of each whole file the patch touches, asks that question at every upstream release, including the many that change nothing the derivation depends on.
Gate instead on what revalidation compares, recorded beside the derivation as committed data:

- the hash of each upstream file the build compiles or includes within the directories the gate records, taken from the build's own dependency output (for a kernel module, kbuild's `.cmd` files) rather than from a hand-written list;
- the hash of each upstream file the derivation depends on without compiling or including it, such as a source it copies routines from or the makefile that selects its objects;
- the value of each configuration option those files test, plus the options that select the module and those that govern its interface, such as module signing and symbol versioning;
- each symbol the derivation imports, with what the upstream records about it (for a kernel module, its export type and namespace).

Where the derivation compiles from the unpatched upstream source while the upstream's own build applies patches, the gate also fails, naming the patch and the file, when one of those patches touches a directory the derivation compiles from.

A gate derivation recomputes the same record from the upstream source and the derivation's own build, and fails naming every entry that differs, a newly included file among them, and where the revalidation procedure is written down.
The comparison runs inside a build, never at evaluation, so evaluation succeeds on any upstream version, no import-from-derivation is needed, and a moved upstream fails only a build.
Whatever installs the derivation depends on the passing gate, so it reaches no system unchecked.
Mutants, each changing one recorded entry or one input of the comparison and required to fail naming it, prove the gate can fail; "Operationalizing integrity" in `preferences-nix-checks-architecture` states that rule.

When the gate fails, a person reads each named change in the upstream and decides whether the derivation still holds: whether the patch target moved, whether a copied routine diverged from its original, whether an option it depends on changed, whether an imported function's contract changed.
If it holds, they re-record from the build's own manifest, never by editing values until the build passes, and commit the record with the change that moved the upstream.
If it does not hold, they fix the derivation or its patch first, then re-record.
A build that fails before the gate can compare anything, such as a patch that no longer applies, calls for the same reading.
Re-recording without reading the changes turns the gate into a ritual that fails, gets re-recorded, and passes, which is a vacuous check with extra steps.

The gate compares recorded text, option values and symbols only, so it does not see a change of meaning without a change of the recorded text.
Upstream code the derivation calls but neither compiles nor includes can change behaviour, and a header included from outside the recorded directories can change its contract while the build compiles against it silently.
Behaviour selected by an option outside the recorded set passes the same way.
Only on-device or runtime checks after deployment catch those, so they stay part of every upgrade.

### writeShellApplication enhancements

Beyond the basic `text` attribute, `writeShellApplication` supports structured configuration.
`runtimeInputs` adds packages to `PATH` at runtime without polluting the build environment.
`runtimeEnv` injects environment variables as shell assignments at the top of the script.
The `env` attribute provides build-time environment variables visible during `checkPhase` as well.
These mechanisms replace ad-hoc `export` statements and `makeWrapper` calls for simple shell scripts.

## Nixpkgs instantiation

Instantiate the root nixpkgs once per system and have every NixOS, nix-darwin and home-manager configuration consume that instance through `nixpkgs.pkgs` (or the `pkgs` argument of `homeManagerConfiguration`), rather than letting each configuration import nixpkgs again.
Each `import inputs.nixpkgs { ... }` evaluates the whole package-set fixpoint anew, which costs roughly 40 MiB of evaluator allocation and 0.1-0.2 s, and the cost is not shared between instances even when their arguments are identical.
One repository had about 29 instantiations, one per machine, home configuration and probe, where 4 (one per system) suffice.
In a layout such as `modules/nixpkgs/base-defaults.nix`, one module holds the shared instance: a perSystem attribute instantiates nixpkgs once with the shared configuration, the NixOS and nix-darwin `base` modules set `nixpkgs.pkgs` to it, a home-builder module such as `modules/home/mk-home.nix` passes it to standalone home-manager configurations, and home-manager users inside a machine inherit it through `useGlobalPkgs`.

A machine that genuinely needs a different package set keeps its own instance, and the divergence is then explicit rather than silent.
NixOS applies `cfg.pkgs.appendOverlays cfg.overlays`, so a host that sets `nixpkgs.overlays` next to the shared `nixpkgs.pkgs` gets a derived instance of its own; for example, a GPU host's module does this to enable CUDA for specific ML packages.
Setting `nixpkgs.config` next to `nixpkgs.pkgs` fails a nixpkgs-module assertion, so per-machine configuration belongs in the shared instance, in an overlay, or in a separately instantiated `pkgs` whose reason is written beside it.
Every additional instance should be traceable to such a stated need; an instance that exists only because a configuration called `import inputs.nixpkgs` by default is pure evaluation cost.

## Never unify upstream inputs' nixpkgs

This is a hard constraint and the counter-rule to "Nixpkgs instantiation": instance sharing applies to a repository's own configurations only, never to upstream flake inputs.
Setting `inputs.<x>.inputs.nixpkgs.follows = "nixpkgs"` on an upstream flake rebuilds that flake's derivations against the consuming repository's nixpkgs, which changes every one of their store paths and invalidates the upstream project's binary cache.
The evaluation saved by dropping one nixpkgs copy is paid back many times over in local compilation of packages that would otherwise have been substituted.
An input without a `follows` is therefore a deliberate choice, not an oversight.
`flake.lock` and input wiring are out of scope for evaluation-cost work; reduce evaluation cost by sharing instances among the repository's own configurations and by the measures in `preferences-nix-checks-architecture`, not by rewiring inputs.
Adding or removing a `follows` on an existing input requires its own argument about that input's cache, made separately from any evaluation optimization.

## Module authoring patterns

### Option declarations

`mkOption` declares a module option with `type`, `default`, and `description` attributes.
`mkEnableOption` is shorthand for a boolean option defaulting to `false` with a standardized description, conventionally used as `enable = mkEnableOption "the service name"`.

The `types` vocabulary covers the common shapes: `types.str`, `types.int`, `types.bool`, `types.path`, `types.package` for scalars; `types.listOf`, `types.attrsOf` for collections; `types.submodule` for nested option sets; `types.enum` for closed alternatives; `types.nullOr` for optional values.
`types.submodule` accepts a module function and composes recursively, enabling arbitrarily nested configuration schemas.

### Module structure

A NixOS, nix-darwin, or home-manager module is a function with the signature `{ config, lib, pkgs, ... }:` that returns an attribute set.
The returned set splits into `options` (declaring the module's configurable interface) and `config` (setting values that take effect when the module is enabled).
`imports` lists other modules to compose, and the module system merges all imported option declarations and configuration values according to their priority and merge rules.

Separating `options` from `config` keeps the module's public interface distinct from its implementation.
Reading values from `config` within the same module's `config` block is the standard way to react to user-provided settings.
In an upstream-style option module, one imported everywhere and switched on through its options, `lib.mkIf config.services.foo.enable { ... }` is the canonical pattern for conditional activation; an aspect is enabled by being imported and takes no `enable` flag (see "Aspect discipline").

### Platform differences

NixOS modules manage system services through `systemd.services` and declare system-level state under `environment`, `networking`, `security`, and similar top-level option namespaces.
nix-darwin modules use `launchd.daemons` and `launchd.agents` for service management, with system configuration under `system`, `security`, and `homebrew` namespaces.
home-manager modules target user-level configuration through `home.file`, `home.packages`, `xdg`, and `programs.*` option namespaces.
On a Mac, set `domain` to `"user"` on every home-manager `launchd.agents.<name>` unless the agent needs the graphical session, because a `gui` agent fails the deploy with `Bootstrap failed: 125` when the deploying account has no screen session on that Mac.

All three share the module system primitives (`mkOption`, `mkIf`, `mkMerge`, `mkDefault`, `mkForce`) and compose identically.
The difference is the set of available option namespaces, not the module authoring mechanics.

Every repeating systemd calendar (`OnCalendar`, `startAt`) names its time zone, for example `*:0/5 UTC`, and a module `assertions` entry holds that every such timer in the configuration does.
A calendar without a zone follows local time, so a daylight-saving change can skip an hour of runs, and review by eye does not stop the next timer from omitting the zone.
On nix-darwin, a launchd `StartCalendarInterval` job has no zone field and runs on local time, so its module states how it behaves across a clock change.

### Testing modules

`lib.evalModules` evaluates a module set without building a full system, producing the merged `config` attribute set for inspection.
This enables unit-testing module option evaluation: assert that given inputs produce expected config values without incurring a full system build.

nix-unit provides structural property assertions over nix expressions, suitable for testing pure functions, option merging behavior, and derivation metadata.
NixOS VM tests provide integration testing of module behavior at runtime, spinning up a QEMU VM with the evaluated configuration and running a Python test script against it.
See `preferences-nix-checks-architecture` for the full check derivation taxonomy including VM test patterns.

## Cross-references

The check derivation taxonomy, NixOS VM test patterns, nix-unit invariant testing, and the evaluation cost and vacuity of checks are covered in `preferences-nix-checks-architecture`.
CI pipeline integration with `nix-fast-build` and nixbot, including evaluation memory limits such as nix-eval-jobs `--max-memory-size`, is documented in `preferences-nix-ci-cd-integration`.
Property-based testing of nix expressions and algebraic law verification are covered in `preferences-algebraic-laws`.
The no-IFD rule in "No import-from-derivation" and the instance-sharing rule in "Nixpkgs instantiation" both treat evaluation as a costed resource; "Never unify upstream inputs' nixpkgs" bounds the second.
