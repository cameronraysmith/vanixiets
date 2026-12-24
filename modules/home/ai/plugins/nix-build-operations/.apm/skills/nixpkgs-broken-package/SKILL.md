---
name: nixpkgs-broken-package
description: Triage a broken nixpkg after flake update with systematic debugging steps.
disable-model-invocation: true
---
Triage a broken nixpkg after flake update.

This skill is of use only in the repository that publishes it: the files it names are that repository's own overlays and guide.

Error from: [nix flake check / darwin-rebuild switch / nix build ...]

```
$ARGUMENTS
```

## Quick reference

| Scenario | Strategy | File |
|----------|----------|------|
| Single package broken | Stable fallback | modules/nixpkgs/overlays/stable-fallbacks.nix |
| Tests fail only | Build modification | modules/nixpkgs/overlays/`<package>`.nix, named in `overlayOrder` in modules/nixpkgs/compose.nix |
| Fix exists in PR | Upstream patch | modules/nixpkgs/overlays/`<package>`.nix, named in `overlayOrder` in modules/nixpkgs/compose.nix |
| Multiple packages broken | Flake.lock rollback | flake.lock |

## Context to load

Read these files to understand current state and patterns:

Documentation:
@packages/docs/src/content/docs/guides/handling-broken-packages.md

Current overlays (see existing patterns):
@modules/nixpkgs/overlays/stable-fallbacks.nix
@modules/nixpkgs/overlays/channels.nix
@modules/nixpkgs/overlays/mactop.nix
@modules/nixpkgs/compose.nix

Architecture (if needed):
@packages/docs/src/content/docs/development/architecture/adrs/0017-deferred-module-composition-overlay-patterns.md

## Workflow

1. Identify broken package(s) from error output
2. Check upstream status:
   - Hydra: <https://hydra.nixos.org/job/nixpkgs/trunk/PACKAGE.SYSTEM>
   - GitHub: search nixpkgs issues/PRs for this package
3. Assess scope (single package? multiple? platform-specific?)
4. Match scenario to strategy using quick reference above
5. Draft implementation following patterns in existing overlay files

## Output format

Present findings:

- **Package(s)**: name and system(s) affected
- **Root cause**: why it's broken (compiler issue, test failure, dependency)
- **Upstream status**: links to hydra/issues/PRs
- **Recommended strategy**: one of the strategies in the quick reference, with rationale
- **Implementation**: exact code change with file path

Wait for approval before implementing.
