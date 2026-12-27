---
description: vanixiets building, checking and testing, covering entry points, adding a check, size classes, lock bumps and Nix code rules.
---

## Building, checking, and testing

`just` is the task entry point; `just help` lists the recipes.

`just nix check` runs `nix flake check` over everything.
`just check-fast` runs the same check set through `nix-fast-build` and is the normal local loop; `just help` gives its parameters.
`just nix check-quick` builds a named subset of checks directly for fast feedback.
`just lint` runs the `prek` hook set, which is treefmt, a staged-diff gitleaks scan, the comment gate and the prose gate; `modules/formatting.nix` and `modules/prose-gate.nix` declare the hooks, and the dev shell generates `.pre-commit-config.yaml` from them.

Individual checks are addressable, so the narrowest useful selection is usually a direct build of the one that covers the change, for example `nix build .#checks.<system>.gitleaks`.
Check definitions live under `modules/checks/`.

A check is not free once written: nixbot evaluates every check attribute on every system on every pull request, whether or not the derivation is cached, so evaluation rather than building is this repository's binding CI cost.
Before adding, removing, or restructuring a check, read the `preferences-nix-checks-architecture` skill, whose `references/evaluation-cost.md` carries the measurement protocol and the derivation-path oracle that any evaluation refactor must pass, and whose `references/check-vacuity.md` carries the patterns that decide whether a proposed check can fail at all.
Every check on the gated systems and every runtime test declares a size class beside its definition (`testSizes.checks`, `testSizes.vmTests`), and `checks.<system>.test-size-classes` fails the gate on a missing or misnamed entry, so a new check is not mergeable until its class is declared.
How a class is measured, the limits, the weekly run and the alert rules are in `modules/README.md` §Size classes.

A flake-input bump that nixbot built green may be enqueued without reading its source diff.
The exception is the input `nixbot`, whose diff a person reads first (`ci-cd-setup.md` §Which updates merge by themselves).
Any validation beyond nixbot's checks is chosen from the bump's diff.
An expensive run, `just nix eval-identity` or the whole-fleet derivation comparison `just drv-diff`, needs a specific reason found in that diff and is never scheduled blind (`modules/README.md` §Validating a lock bump).

`preferences-nix-development` governs the Nix code itself.
It includes the rule that this repository instantiates one nixpkgs per system.
Let an input use our nixpkgs with `follows`, except where we want its packages ready-built from that input's own cache: the redirect changes their store paths, and the cache then has them only while both use the same nixpkgs revision.
Say at the input which cache it is.
