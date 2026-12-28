---
title: Flake checks
created: 2026-11-27
---

## Flake checks

Every file here defines outputs under `checks.<system>`, which nixbot builds on every pull request for `x86_64-linux` and `aarch64-darwin`, the systems of `flake.lib.gatedSystems` (`systems.nix`); the flake publishes no `checks` for any other system, so a check a module defines for another system is never seen.
A check costs time even when nothing it reads has changed: nixbot evaluates every check on both systems for every pull request, cached or not.
Evaluating, not building, is what limits CI here.
So a fact is checked on the cheapest rung that can observe its failure, and a check that a cheaper rung could replace without losing a failure mode is moved there.

The skill `preferences-nix-checks-architecture` has two files that anyone changing a check needs.
`references/check-vacuity.md` shows how to tell whether a check can fail at all.
`references/evaluation-cost.md` says how to measure an evaluation, and how to compare derivation paths before and after; a change to how checks are evaluated must pass that comparison.

## The ladder

1. **A fact about one configuration's values** is a module `assertions` entry, or a fleet obligation judged in the existing machine checks.
   The machine checks (`checks/machines.nix`, `nixos-<host>` and `darwin-<host>`) evaluate every NixOS and darwin host anyway, so the fact is judged against real values at almost no extra cost; a host whose registry record sets `machineCheck = "evaluate"` (`lib/hosts.nix`; scheelite) is evaluated without its toplevel being built.
   An obligation is registered beside the judge it runs, as `fleetObligations.<key> = { classes; failures = name: hostConfig: [ message ]; }` (`lib/fleet-obligations.nix`; example `darwin/resolver-reload.nix`), and its key enters the literal `registeredObligations` list in `checks/machines.nix`.
   Its fixtures and mutants are one `flake.lib.mkJudgeCheck` check (`lib/judge-check.nix`; example `checks/mesh-hosts-obligations.nix`).
2. **A fact across configurations, or a fact about the flake's structure** is a check in this directory.
   Example: `sshd-no-keyboard-interactive.nix` compares one sshd setting on every NixOS machine of the inventory, with a mutant that must differ.
3. **Runtime behaviour**, what a built system does when it runs, is a runtime test under `modules/vm-tests/`, outside pull-request gating.

Pure logic of our own is tested in-process beside the function, as `home/users/lib.test.nix` tests `home/users/lib.nix`.

Before adding a setting and a check for "every host", read the option's default: a setting nixpkgs or nix-darwin already turns on needs neither.

## What every check here carries

- **A literal attribute name.** Names come from static data (the registry, the inventory's names), never from an evaluated configuration, so listing `checks` evaluates no host; configurations are read only in a check's value.
- **A size class** in `testSizes.checks`, beside the check's definition; `checks/test-size-classes.nix` fails on a check without one. An unmeasured check is `class = "medium"; measured = false;`.
- **A negative control in the same comparison.** A structural check built with `flake.lib.mkStructuralCheck` carries a phantom entry whose `expected` value is the one a correct comparison gives it, so the equality passes only if the comparison really tells the phantom apart (`checks/validation.nix`, `home-module-exports`). A judge over fixtures carries a case that must fail, with its expected count of failures. A check that compares a value with itself, both sides drawn from one source, judges nothing and is deleted.
- **A source no wider than it reads**, so an unrelated change does not rebuild it.
- **A description, where one exists.** Many, particularly those built through `mkStructuralCheck` in `validation.nix`, carry a `passthru.meta.description` naming what they validate, but this is not universal. Files such as `package-tests.nix`, `aeneas-toolchain.nix`, and `home.nix` define checks without that field, so consult the file directly rather than assuming the annotation is present.

`checks.gitleaks` (`security.nix`) scans the whole flake source tree with gitleaks through `secret_scan.py` of the publish package, so it covers any newly committed file, not only staged diffs.
gitleaks alone skips a file with `.xz`, `.br` or the like in its name, `x.browser.ts` included, and misses a secret that lies across the point where it splits a long file.
The check first scans three planted tokens, one in a plain file and one for each of these two cases, and fails unless each is found.

## Commands

A command's logic is a package, never a recipe body, as the placement rule for a command in `modules/README.md` ("Where an addition goes") says; `justfile-entry-points.nix` fails on a recipe that holds logic.
Where the package can go wrong in argument mapping, parsing, or the path a secret takes, a check here runs it against fixtures or stubs, with a case that must fail.
