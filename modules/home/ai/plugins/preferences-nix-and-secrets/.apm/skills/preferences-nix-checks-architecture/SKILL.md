---
name: preferences-nix-checks-architecture
description: >
  Design hermetic, cacheable nix flake checks for comprehensive repository validation.
  Use when structuring checks in flake-parts modules, wrapping language tools as pure
  derivations, designing nix-unit structural invariants, or planning NixOS VM integration
  tests. Also load when the 8-category check taxonomy (format, secrets-scan, lint,
  type-check, unit-test, integration/e2e, nix-infrastructure, build/eval) is relevant,
  when adding, gating, or reviewing any check (evaluation cost, attribute key-set
  strictness, nix-eval-jobs memory, per-system gating, nixpkgs instantiation count),
  when measuring or benchmarking flake evaluation, when judging whether a check is
  vacuous, tautological, duplicated, or placed on the wrong rung, when writing the
  mutants (negative controls) that prove a check can fail, or when assigning a
  check or VM test its size class or measuring how long one run takes.
---

# Nix checks architecture

Every check is a pure Nix derivation under `checks.<system>.<name>`, so that the same check runs on a laptop and in CI and is cached by its inputs.
How CI runs them is in `preferences-nix-ci-cd-integration`.

| Read | For |
|---|---|
| [references/derivation-patterns.md](references/derivation-patterns.md) | a check for a language or tool: treefmt, gitleaks, crate2nix, uv2nix, PyO3 wheels, bun2nix |
| [references/evaluation-cost.md](references/evaluation-cost.md) | measuring evaluation, and proving that a refactor changed no output |
| [references/check-vacuity.md](references/check-vacuity.md) | judging whether a check can fail, and writing its mutants |
| [references/test-sizes.md](references/test-sizes.md) | assigning a size class, measuring a run, a check that outgrew its class |
| [references/nix-unit-invariants.md](references/nix-unit-invariants.md) | invariants over the flake's structure |
| [references/nixos-vm-tests.md](references/nixos-vm-tests.md) | writing, reviewing or debugging a VM or container test |
| [references/process-compose-checks.md](references/process-compose-checks.md) | checking a composition of services without NixOS |

## What to check

Go through the eight categories and record one that does not apply as N/A; do not invent coverage for it.

| Category | Example | Note |
|---|---|---|
| Format | treefmt | |
| Secrets scan | gitleaks | reads the whole tree and runs on every change, because a missed credential is costly |
| Lint | clippy, ruff, biome | |
| Type check | basedpyright, `tsc --noEmit` | basedpyright runs inside the uv2nix environment |
| Unit test | the crates' tests, pytest, vitest | one check per crate or package where failures should show separately |
| Integration | process-compose, container, VM, Playwright | see "Choosing among integration regulators" |
| Nix infrastructure | nix-unit invariants | see "Relational invariants via nix-unit" |
| Build and evaluation | packages, machine toplevels | |

- Give each tool its own derivation, so that it caches, fails and logs on its own.
  With git-hooks.nix, set `pre-commit.check.enable = false` and run its tools as separate checks.
- Anything with a side effect (a deployment, an upload, a notification) is an effect, not a check, and must earn its place as `preferences-nix-ci-cd-integration` §Effect execution strategies requires.
- A check reads only the files that decide its result: `lib.fileset.toSource`, or `builtins.path` with a `filter` and a fixed `name`, and dependencies fetched from the lock file.

## Evaluation cost as a design constraint

A cached check costs nothing to build, but CI still evaluates it for every pull request on every system it is defined for.
Measure before and after with `references/evaluation-cost.md`.

### Key-set strictness

An attribute set is strict in its names: selecting one check computes the names of all of them, in every evaluator worker.
So the names of checks, and any condition that decides whether a check exists, depend only on static data: literals, the `system` string, the clan inventory, flake-level `lib` values.
They never depend on an evaluated NixOS, nix-darwin or home-manager configuration, an instantiated `pkgs`, or a package's `passthru`.

A predicate that needs a configuration goes into the check's value:

```nix
# Names come from the inventory; the configuration is evaluated only when this check is.
controllers = lib.filter (name: self.lib.machineSystems.${name} == system) (
  builtins.attrNames self.clan.inventory.instances.zerotier.roles.controller.machines
);
checks = lib.listToAttrs (map (name: lib.nameValuePair "zerotierone-controller-${name}" (
  let machine = self.nixosConfigurations.${name}; in
  assert lib.assertMsg (machine.config.services.zerotierone.package.drvPath != machine.pkgs.zerotierone.drvPath)
    "controller ${name} no longer diverges from pkgs.zerotierone";
  machine.config.services.zerotierone.package
)) controllers);
```

Filtering `self.nixosConfigurations` by that predicate instead made a trivial unrelated check cost 934 MiB and 3 s, against 89 MiB and 0.27 s in the form above.

### Cross-configuration reads

- A configuration never reads another configuration's evaluated `config`, which would evaluate the other inside this one; it reads committed data or registry data.
- A value that must cross hosts goes through a shared secret generator (a clan vars generator with `share = true`) or committed data.
- A rule for every host is an obligation that the existing machine checks judge, not a new check per host.

### Per-worker amortization

Whatever is evaluated before the first attribute, the flake and the check names above all, is paid again by every worker and after every worker restart.
An evaluator that never restarts its workers, as iets on macOS, pays it once per worker, and its workers grow with everything they evaluate.

### One package set per system

Instantiate nixpkgs once per system and pass it to machines and homes through `nixpkgs.pkgs`.
`preferences-nix-development` has the mechanism, and the rule that an upstream input's own nixpkgs is never redirected.

### System gating

- A check whose derivation would be the same on every system belongs to one: `lib.optionalAttrs (system == "x86_64-linux")`.
  Checks over the inventory, configuration values or repository files are of this kind.
- A check whose derivation differs by platform stays on each: packages, dev shells, executables, platform-dependent module branches.
  Dropping one leaves a platform unverified, and nothing shows it.
- Decide by whether the derivation's inputs differ, not by where it is convenient to run.
- Define no checks for a system that no gate builds, because they stop evaluating unnoticed.
  Take the gated systems from one literal list that the gate's configuration reads too.

### Archetype coverage

Check a standalone home-manager configuration once per platform, plus any user whom no host of that system already evaluates.
A second username for the same modules is no further evidence.

## Operationalizing integrity

A check that cannot fail costs time and hides the gap it claims to cover.
Put every check on the lowest rung that can see its failure:

1. A fact about one configuration's values is a module `assertions` entry, or an obligation judged in the machine checks, which evaluate that configuration anyway.
2. A fact across configurations or about the flake's structure is a standalone check.
3. What a built system does when it runs is a runtime test, only on the platforms where the behaviour differs.

Pure logic of the repository's own is a unit test of the function, such as a nix-unit suite beside the `lib.nix` it tests.

- Every machine has a machine check, so rung 1 has no exception.
  One that is too costly to build and is not deployed may be evaluated only: a text file holding its toplevel's drvPath with the string context discarded.
- Replace a check that a cheaper rung covers without losing a failure mode.
- Delete a check when no plausible wrong implementation would make it, and it alone, fail; do not re-pin it.
- Every property a check claims has a mutant, an input with exactly that property broken, on which the check must fail.
  The mutants run with the check, each only on the case it must fail.

`references/check-vacuity.md` has the patterns of checks that cannot fail and says how to build mutants.

## Choosing among integration regulators

Take the cheapest kind whose envelope contains what the check asserts.

| | Process-compose | nspawn container | Full QEMU VM |
|---|---|---|---|
| Shows | services start in order, bind, answer, talk over loopback | systemd units, NixOS modules, secrets activation, several machines and VLANs | what needs its own kernel or boot |
| Runs on | Linux and macOS | Linux builder with `nixos-test` and `uid-range` | Linux builder with `nixos-test` and `kvm` |
| Takes | seconds | tens of seconds | tens of seconds to minutes per node |

- Start with a plain derivation for functions, transformations and command output.
- Use process-compose when the services run as host processes, or when it is not decided how they will be deployed.
  `checks.X = self'.packages.X` on a composition shows only that it evaluates and builds, never that it starts.
- Use a container when the service is deployed as a systemd unit on NixOS, or when unit ordering or secrets activation is part of the claim.
  In clan tests it is the default (`clan.test.useContainers = true`).
- Use QEMU only for kernel features or modules, TUN/TAP devices, the boot sequence, disks or other QEMU devices, systemd namespacing options (`ProtectSystem=`, `MountAPIVFS=`), specialisation switching, setuid binaries, or VMs mixed with containers.
  Several machines alone do not need it.

One artifact can have more than one kind, each for a different claim.
Before writing a container or VM test, follow the checklist in `references/nixos-vm-tests.md`.

## Test sizes

| | small | medium | large | enormous |
|---|---|---|---|---|
| one run at most | 1 minute | 5 minutes | 15 minutes | 60 minutes |
| on the pull-request gate | yes | yes | only with a recorded reason | never; on a schedule or on demand |

- A small test waits on no passage of time; behaviour whose point is time, such as an outage window, has a test of its own.
- Before a run expected to exceed 5 minutes, say how long it takes, what it proves that a cheaper run cannot, and what waits on it.
- A test larger than its purpose is a defect to report, not a reason for a larger class.

`references/test-sizes.md` says how a class is measured and declared.

## Relational invariants via nix-unit

- Add an invariant for a relation between outputs that people define independently, such as a package and its check, or a machine and its inventory entry.
  List exclusions, each with its reason.
- Add none for what an option's type already enforces.
- A repository that commits generated files has a check that regenerates and compares them, and nobody edits them by hand.
  Code generated from a schema also gets a conformance test: the schema accepts what the producer itself serializes.
- For names and dependencies held to a Lean specification, see `spec-anchored-architecture`.

## Modules and the dev shell

- One flake-parts module per category or language: `checks/gitleaks.nix`, `checks/rust.nix`.
  Checks that share an import, such as one `Cargo.nix`, share a module.
- Prefix names with the language or tool: `rust-clippy`, `python-test`, `js-typecheck`.
- `inputsFrom = [ self'.checks.gitleaks ];` brings a check's tools into the dev shell.
  Name the checks rather than passing all of `self'.checks`, because evaluating the shell then evaluates every one of them.
  Leave out a check whose inputs contain the packaged project, such as a Python test environment: the shell needs the editable one (`references/derivation-patterns.md`, "Python (uv2nix)").

## Meta-checks

Checks about the check set are checks too, each stronger than the one before:

- existence: a check of the kind exists;
- traceability: every artifact that needs one has at least one;
- adequacy: an artifact's checks together cover what is claimed for it, which for a service that emits telemetry includes that its signals arrive (`preferences-observability-engineering`);
- integrity: each check fails when its target is broken.

Exemptions are listed with an owner and an end date, and a check fails on one that has expired.
`preferences-compositional-continuous-verification` has the theory.

List the checks of this system, then of all systems:

```bash
nix eval --json ".#checks.$(nix eval --impure --raw --expr 'builtins.currentSystem')" --apply builtins.attrNames
nix eval --json '.#checks' --apply 'builtins.mapAttrs (_: builtins.attrNames)'
```

A complete local list says nothing about the other systems' results; CI is the authority for those.
