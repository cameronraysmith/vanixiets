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

| Read | For |
|---|---|
| [references/dendritic-module-composition.md](references/dendritic-module-composition.md) | a file that fails to load under `modules/`, module validity, discovery from several roots |
| [references/crate2nix-workspaces.md](references/crate2nix-workspaces.md) | setting up a Cargo workspace, or one whose checks are slow, or pass when they should fail |
| [references/pinned-boundaries.md](references/pinned-boundaries.md) | a derivation that patches or extends an upstream it cannot test in a build, such as an out-of-tree kernel module |

What to check, and what evaluation costs, is in `preferences-nix-checks-architecture`; CI is in `preferences-nix-ci-cd-integration`.

## Flake module structure

Use flakes with flake-parts, in the dendritic pattern: `flake.nix` is thin, and import-tree finds the modules.

```nix
{
  outputs = inputs:
    inputs.flake-parts.lib.mkFlake { inherit inputs; } (inputs.import-tree ./modules);
}
```

import-tree loads every `*.nix` file below the root as a flake-parts module without looking at it, so a file that is not one breaks evaluation.

| Place | Holds |
|---|---|
| `modules/` | flake-parts modules only; a NixOS, nix-darwin or home-manager module is defined inside one |
| `lib/` | plain functions and data, imported by path from a module |
| `pkgs/by-name/<name>/package.nix` | every derivation, one that only an app, a check or a host uses included |
| a path with `/_`, or `*.nix.txt` | parked code that nothing imports |

A module is an attribute set, or a function that ends in `...` and takes only flake-level arguments; `pkgs` and `system` exist only inside `perSystem`.

### Aspect discipline

- One concern per named module (an aspect), which may define its parts for several classes (NixOS, nix-darwin, home-manager) together.
- Importing an aspect enables it, so it has no `enable` option; a host that should not have it does not import it.
  Only an upstream-style module, imported everywhere, has `enable` and `lib.mkIf`.
- A host is an import list of named modules plus the values that differ by host.
  Data about a relation, such as an account's attachment to a host, lives in the relation record, not in the host.
- What every configuration of a class takes is in one explicit list that the class's base module imports, so membership and order are written once.
- A shared module carries a `key`, so that it applies once when two import paths reach it.
- A system module that adds something to every home on its hosts does so through `home-manager.sharedModules`, not by defining `home-manager.users` under names of its own.

## No import-from-derivation

Never read a derivation's output during evaluation.
`import`, `builtins.readFile`, `lib.importJSON`, `lib.importTOML`, `builtins.pathExists`, `builtins.readDir` and `builtins.path`, applied to a path inside an output, force that derivation to be built in the middle of evaluation (import-from-derivation, IFD).

- Evaluation then waits for the build, and with a cold cache becomes one.
- The evaluating machine must be able to build it, so a Linux CI host cannot evaluate darwin outputs.
- Schedulers and caches do not see the dependency as a job.

Instead, in order of preference:

1. Take the data from a flake input, with `flake = false` for a plain source tree; reading an input's files is no build.
2. Interpolate the store path into a string (`"${pkg}/share/foo"`), which carries the dependency to build time.
3. Commit generated data, regenerate it with a recipe, and add a check that builds it again and fails, printing the corrected data, when the committed copy differs.
4. Do the conversion or comparison inside a derivation's builder.
5. Define a check that is the same on every system on one system only, one where its evaluation needs no IFD (`preferences-nix-checks-architecture`, "System gating").

Enforce it with `allow-import-from-derivation = false` in the CI evaluator's settings, and offer the same locally: a recipe such as `just check-ifd` that evaluates the checks of every system with that option, or for one attribute:

```bash
nix eval --raw --option allow-import-from-derivation false '.#<attr>.drvPath'
```

Do not count on the evaluator instead: some versions of alternative evaluators refuse IFD and later ones build it.
Where one refuses it, remove the IFD; do not switch evaluators to get past the error.

An exception needs an argument in review that none of the five applies, and a recorded decision that names the attribute; until then the output stays out of `checks`.

## Nixpkgs instantiation

Instantiate nixpkgs once per system, and give that instance to every NixOS and nix-darwin configuration through `nixpkgs.pkgs`, and to standalone home-manager through the `pkgs` argument of `homeManagerConfiguration`.
Homes inside a machine take it through `useGlobalPkgs`.
Each further `import inputs.nixpkgs { … }` evaluates the package set again, even with identical arguments: about 40 MiB of allocation and 0.1 to 0.2 s each.

- One module holds the instance and its configuration, and the classes' base modules set `nixpkgs.pkgs` to it.
- `nixpkgs.config` beside `nixpkgs.pkgs` fails an assertion, so configuration belongs to the shared instance.
- `nixpkgs.overlays` beside `nixpkgs.pkgs` gives that host an instance of its own.
- A host that needs a different package set, for CUDA for instance, keeps its own instance with the reason written beside it.

## An upstream input's nixpkgs

Let an upstream flake use the repository's nixpkgs, with `inputs.<x>.inputs.nixpkgs.follows = "nixpkgs"`, which saves evaluating one more nixpkgs, except where you want its packages ready-built from its project's own binary cache.
The redirect changes the store path of everything that flake builds, and that cache then has it only while both use the same nixpkgs revision; otherwise you compile it yourself.

- An upstream input without a `follows` is deliberate, not an oversight: say beside it which cache serves it.
- Adding or removing a `follows` needs its own argument about that input's cache, and is never part of work on evaluation cost.

## Packages

- Put a package in `pkgs/by-name/<name>/package.nix`.
  `pkgs-by-name-for-flake-parts` finds it through `pkgsDirectory` and calls it with `callPackage`, so nixpkgs attributes, sibling packages and `inputs` arrive as arguments.
  Use an overlay only to change an existing nixpkgs package, or where packages must be composed across the set.
- When an upstream package breaks on one platform, scope the overlay to that platform and return `prev.<name>` unchanged elsewhere, so that the other platforms keep their store paths and still substitute.
  Offer the fix upstream once it has held in real use.

| Language | Builder |
|---|---|
| Rust workspace | crate2nix, not crane, whose single dependency artifact is rebuilt by any change to `Cargo.lock`; commit `Cargo.nix` and add the check that regenerates and compares it |
| PyO3 package | the library with crate2nix and a wheel assembled around it; `maturinBuildHook` only for a small dependency graph, which it compiles as a whole |
| Python | uv2nix and pyproject-nix from `uv.lock`; nixpkgs' `buildPythonPackage` only for a package that uv does not manage |
| JavaScript | bun2nix from a committed `bun.nix` |
| someone else's released Rust program | nixpkgs' `rustPlatform.buildRustPackage` |

`preferences-nix-checks-architecture`, `references/derivation-patterns.md`, has the definitions with their checks.

## Shell scripts and writeShellApplication

- `writeShellApplication` runs shellcheck in its build, which `nix build --dry-run` does not reach.
  Run `shellcheck` on the script while you edit; the real build decides.
- Use `runtimeInputs` for tools and `runtimeEnv` for variables, not `export` lines or `makeWrapper`.

## Services

- Every repeating systemd calendar (`OnCalendar`, `startAt`) names its time zone, for example `*:0/5 UTC`, and a module `assertions` entry holds every such timer to it.
  Without a zone it follows local time, and a clock change can skip an hour of runs.
- launchd's `StartCalendarInterval` has no zone and follows local time, so its module says how the job behaves across a clock change.
- Set `domain = "user"` on every home-manager `launchd.agents.<name>` unless the agent needs the graphical session.
  A `gui` agent fails the deployment with `Bootstrap failed: 125` when the deploying account has no session on the screen.

## Testing modules

Test option logic with `lib.evalModules` or nix-unit, without building a system.
Test what a built system does as `preferences-nix-checks-architecture` describes.

## Code style and diagnostics

- Format with `nix fmt`, and name arguments explicitly rather than using `with`.
- Read a failed build with `nix log <drv or output>` instead of building again.
- Find the package that has a file with `nix-locate bin/<name>`.
- Make or update a patch in a clone of the source with `git format-patch`.
