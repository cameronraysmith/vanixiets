---
title: Handling broken packages
sidebar:
  order: 8
---

Systematic approach to fixing broken packages from nixpkgs unstable using the stable fallbacks infrastructure.

## Quick reference

| Scenario | Strategy | File | Recovery time |
|----------|----------|------|---------------|
| Single package broken | Stable fallback | modules/nixpkgs/overlays/stable-fallbacks.nix | 5 minutes |
| Tests fail only | Build modification | modules/nixpkgs/overlays/\<package\>.nix (overrideAttrs) | 5 minutes |
| Fix exists in PR | Upstream patch | modules/nixpkgs/overlays/\<package\>.nix (overrideAttrs + fetchpatch) | 10 minutes |
| Multiple packages broken | Flake.lock rollback | flake.lock | 2 minutes |
| Darwin-specific issue | Platform-specific stable fallback | modules/nixpkgs/overlays/stable-fallbacks.nix (darwin section) | 5 minutes |

## Incident workflow

### Phase 1: Detection and assessment

#### 1.1 Detect breakage

Symptoms:
- `darwin-rebuild switch` fails
- `nix flake check` reports errors
- Specific package build fails
- System activation fails

Capture error:
```bash
# Save full error output
darwin-rebuild build --flake . 2>&1 | tee ~/incident-$(date +%Y%m%d-%H%M%S).log

# Or for specific package
nix build .#packages.aarch64-darwin.myPackage 2>&1 | tee ~/incident-package.log
```

#### 1.2 Identify broken package(s)

From error output, identify:
- Package name (e.g., `buf`, `ghc_filesystem`)
- Error type (compilation, tests, runtime)
- Platform specificity (darwin only? linux too?)

Check hydra status:
```bash
# Visit hydra for the package on your system
# https://hydra.nixos.org/job/nixpkgs/trunk/PACKAGE.SYSTEM
# Example: https://hydra.nixos.org/job/nixpkgs/trunk/buf.aarch64-darwin

# Green = building in unstable
# Red = failing in unstable (confirms breakage)
```

#### 1.3 Assess scope

Questions to answer:
1. How many packages are affected?
   - Single package → Use stable fallback
   - Multiple (5+) → Consider rollback

2. Is it platform-specific?
   - Darwin only → Use platform-specific stable fallback section
   - All platforms → Use cross-platform section

3. Is upstream fix available?
   - PR exists → Apply the PR's patch to that package with overrideAttrs
   - No fix yet → Use stable fallback

4. Can I work around it?
   - Tests only → Use overrides with doCheck = false
   - Compilation → Use stable or an upstream patch

### Phase 2: Resolution

#### Strategy A: Stable fallback (fastest, recommended for single packages)

When to use:
- Package completely broken in unstable
- No immediate upstream fix
- Package works in stable

Steps:

1. Edit modules/nixpkgs/overlays/stable-fallbacks.nix:

```nix
// (prev.lib.optionalAttrs prev.stdenv.isDarwin {
  inherit (final.stable)
    # https://hydra.nixos.org/job/nixpkgs/trunk/PACKAGE.aarch64-darwin
    # Error: [paste relevant error line]
    # Issue: [link to upstream issue if exists]
    # TODO: Remove when [condition]
    # Added: $(date +%Y-%m-%d)
    packageName
    ;
})
```

2. Test the fix:

```bash
cd /path/to/infra  # Your local clone of this repository

# Test flake check
nix flake check 2>&1 | grep -E "(checking|error)" | head -20

# Test darwin-rebuild
darwin-rebuild build --flake . --dry-run

# If successful, activate
darwin-rebuild switch --flake .
```

3. Commit the stable fallback:

```bash
git add modules/nixpkgs/overlays/stable-fallbacks.nix
git commit -m "fix(overlays): add packageName stable fallback for llvm 21.x issue

- Package fails to compile with llvm 21.x in unstable
- Using stable version (llvm 19.x) until upstream fixes land
- Hydra: https://hydra.nixos.org/job/nixpkgs/trunk/packageName.aarch64-darwin
- TODO: Remove when upstream llvm 21.x compatibility PR merges"
```

Time: 5 minutes total

#### Strategy B: Build modification (for test failures)

When to use:
- Package compiles but tests fail
- Runtime works fine
- Test failure is known issue

Steps:

1. Add the override in modules/nixpkgs/overlays/packageName.nix, a module of the shape Strategy C shows, and append `"packageName"` to `overlayOrder` in `modules/nixpkgs/compose.nix`:

```nix
# In the overlay's attribute set, add:
# packageName: [brief issue description]
# Issue: Tests fail with [compiler/runtime] version X
# Reference: [link to upstream issue]
# TODO: Remove when [specific condition]
# Date added: $(date +%Y-%m-%d)
packageName = prev.packageName.overrideAttrs (old: {
  doCheck = false;
  # If also marked broken:
  # meta = (old.meta or {}) // { broken = false; };
});
```

2. Test (auto-imported, no rebuild needed):

```bash
cd /path/to/infra  # Your local clone of this repository

# Verify override applied
nix eval .#packages.aarch64-darwin.packageName.dontCheck
# Should output: true

# Test build
nix build .#packages.aarch64-darwin.packageName

# If successful, rebuild system
darwin-rebuild switch --flake .
```

3. Commit the override:

```bash
git add modules/nixpkgs/overlays/packageName.nix modules/nixpkgs/compose.nix
git commit -m "fix(overlays): disable packageName tests due to clang 21.x

- Tests fail with -Werror on new warnings
- Runtime functionality unaffected
- Reference: https://github.com/upstream/packageName/issues/XXX
- TODO: Remove when upstream fixes tests"
```

Time: 5 minutes total

#### Strategy C: Upstream patch application

When to use:
- Upstream PR exists with fix
- Fix not yet merged or not in your channel
- Need specific fix without full stable fallback

The patch is applied to the one affected package: an overlay overrides that package with `overrideAttrs` and appends the PR's patch, fetched with `fetchpatch`, to its `patches`.
Only that derivation changes.
There is no patched copy of nixpkgs to select packages from.

Steps:

1. Find the PR patch URL:

```bash
# For upstream project PR #123
# URL: https://github.com/upstream/packageName/pull/123.patch
```

If the fix is a nixpkgs PR that changes the package expression rather than the package source, port the same change into the overlay's `overrideAttrs`.
Do not fetch the nixpkgs patch instead, because it applies to the nixpkgs tree and not to the package source.

2. Create modules/nixpkgs/overlays/packageName.nix with the patch:

```nix
# packageName upstream patch
#
# Upstream PR#123: Fix packageName compilation on darwin
# Reference: https://github.com/upstream/packageName/pull/123
# TODO: Remove when the fix reaches nixpkgs-unstable
# Date added: YYYY-MM-DD
{ ... }:
{
  nixpkgsOverlaysByName.packageName = [
    (final: prev: {
      packageName = prev.packageName.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [
          (final.fetchpatch {
            url = "https://github.com/upstream/packageName/pull/123.patch";
            hash = "";  # Leave empty initially
          })
        ];
      });
    })
  ];
}
```

Then add `"packageName"` to `overlayOrder` in `modules/nixpkgs/compose.nix`, the one list that orders the overlays: each overlay sees the package set as the overlays listed before it leave it.
`nixpkgsOverlays` itself is read-only, computed from that list.
If the name is left out, evaluation fails with `nixpkgsOverlaysByName: packageName missing from overlayOrder in modules/nixpkgs/compose.nix`; a name listed there that no file under `modules/nixpkgs/overlays/` defines fails with `overlayOrder in modules/nixpkgs/compose.nix names packageName, which no file under modules/nixpkgs/overlays/ defines`.

3. Get the hash:

```bash
cd /path/to/infra  # Your local clone of this repository

# Try to build - it will fail with hash mismatch
nix build .#legacyPackages.aarch64-darwin.packageName 2>&1 | grep "got:"

# Output example:
# got:    sha256-ABC123...

# Copy the hash into the fetchpatch call
```

4. Build the patched package:

```bash
nix build .#legacyPackages.aarch64-darwin.packageName
```

5. Test and commit:

```bash
# Test
nix flake check
darwin-rebuild build --flake . --dry-run

# Commit the overlay
git add modules/nixpkgs/overlays/packageName.nix
git commit -m "fix(overlays): apply upstream PR#123 to packageName

- Applies upstream fix from PR#123
- Fixes [describe issue]
- TODO: Remove when the fix reaches unstable"
```

Time: 10 minutes total

#### Strategy D: Flake.lock rollback (for widespread breakage)

When to use:
- Multiple packages broken (5+)
- Too many stable fallbacks would be needed
- Need immediate system stability
- Plan to apply selective stable fallbacks later

Steps:

1. Find last working commit:

```bash
cd /path/to/infra  # Your local clone of this repository

# Check flake.lock history
git log --oneline -10 flake.lock

# Or check when system last worked
git log --since="1 week ago" --oneline
```

2. Rollback flake.lock:

```bash
# Option 1: Rollback flake.lock only
git show COMMIT:flake.lock > flake.lock

# Option 2: Full repo rollback (if needed)
git checkout COMMIT flake.lock

# Update flake
nix flake update
```

3. Test and commit:

```bash
# Test
darwin-rebuild build --flake . --dry-run

# If successful
git add flake.lock
git commit -m "fix(flake): rollback nixpkgs to working version

- Multiple packages broken in latest unstable
- Rolled back to nixpkgs commit from $(git log COMMIT -1 --format=%ci)
- Will apply selective stable fallbacks as needed"

darwin-rebuild switch --flake .
```

4. Plan selective updates:

After system is stable, update specific packages:
```bash
# Update non-broken packages
nix flake lock --update-input some-other-input

# Add stable fallbacks for packages that need unstable features
# Edit modules/nixpkgs/overlays/stable-fallbacks.nix with unstable packages you need
```

Time: 2 minutes for rollback, additional time for selective updates

### Phase 3: Verification

#### 3.1 Verify system builds

```bash
cd /path/to/infra  # Your local clone of this repository

# Full flake check
nix flake check 2>&1 | tee verify-check.log

# Darwin rebuild
darwin-rebuild build --flake . 2>&1 | tee verify-build.log

# If successful
darwin-rebuild switch --flake .
```

#### 3.2 Verify package works

```bash
# Test the specific package
nix build .#packages.aarch64-darwin.packageName

# Run it if applicable
./result/bin/packageName --version

# Check package metadata
nix eval .#packages.aarch64-darwin.packageName.meta.broken
# Should be false or not exist
```

#### 3.3 Document resolution

Add notes to commit message or incident log:
- What broke
- Root cause
- Resolution strategy used
- Links to upstream issues/PRs
- Removal conditions

### Phase 4: Monitoring and cleanup

#### 4.1 Set removal reminder

Create tracking TODO in the stable fallback file:

```nix
inherit (final.stable)
  # TODO: Remove when upstream fixes land
  # Check: https://hydra.nixos.org/job/nixpkgs/trunk/packageName.aarch64-darwin
  # Added: 2025-10-13
  packageName
  ;
```

#### 4.2 Weekly review

```bash
cd /path/to/infra  # Your local clone of this repository

# List active stable fallbacks
echo "=== Active Stable Fallbacks ==="
grep -B2 -A2 "inherit.*stable" modules/nixpkgs/overlays/stable-fallbacks.nix

# List active overrides
echo "=== Active Overrides ==="
grep -B2 -A2 "overrideAttrs" modules/nixpkgs/overlays/overrides.nix

# List active patches
echo "=== Active Patches ==="
grep -l "fetchpatch" modules/nixpkgs/overlays/*.nix
```

For each stable fallback/override/patch:
1. Check if still needed (hydra status)
2. Test without it (comment out, run flake check)
3. Remove if passing
4. Update TODO if still needed

#### 4.3 Cleanup when fixed

```bash
cd /path/to/infra  # Your local clone of this repository

# For stable fallbacks: Remove inherit entry from modules/nixpkgs/overlays/stable-fallbacks.nix

# For overrides: Remove override entry from modules/nixpkgs/overlays/overrides.nix

# For patches: Remove the fetchpatch entry, or the whole per-package overlay file, from modules/nixpkgs/overlays/

# Test
nix flake check
darwin-rebuild build --flake . --dry-run

# Commit
git add modules/nixpkgs/overlays/
git commit -m "fix(overlays): remove packageName stable fallback after upstream fix

- Upstream fix merged in nixpkgs commit abc123
- Package now builds successfully in unstable
- Verified: https://hydra.nixos.org/job/nixpkgs/trunk/packageName.aarch64-darwin"
```

## Advanced scenarios

### Multiple platform breakage

When same package breaks on multiple platforms:

```nix
# Cross-platform section (affects all)
{
  inherit (final.stable)
    # Broken on all platforms
    universalPackage
    ;
}

# Or platform-specific
// (prev.lib.optionalAttrs prev.stdenv.isDarwin {
  inherit (final.stable) darwinPackage;
})
// (prev.lib.optionalAttrs prev.stdenv.isLinux {
  inherit (final.stable) linuxPackage;
})
```

### Package exists in stable with different name

```nix
# Map unstable name to stable equivalent
{
  unstableName = final.stable.stableName;
}
```

### Package doesn't exist in stable

Options:
1. Apply the upstream fix with overrideAttrs and fetchpatch
2. Use override to fix build
3. Use older unstable (flake.lock)
4. Build from source with custom derivation

### Dependency chain breakage

When package A breaks because dependency B broke:

```nix
# Fix the root cause (dependency B)
{
  inherit (final.stable)
    dependencyB  # This fixes both B and A
    ;
}

# Or fix just the broken dependency
{
  packageA = prev.packageA.override {
    dependencyB = final.stable.dependencyB;
  };
}
```

## Templates

### Stable fallback template (modules/nixpkgs/overlays/stable-fallbacks.nix)

```nix
// (prev.lib.optionalAttrs prev.stdenv.isDarwin {
  inherit (final.stable)
    # https://hydra.nixos.org/job/nixpkgs/trunk/PACKAGE.aarch64-darwin
    # Error: [brief error description]
    # Issue: [upstream issue/PR link]
    # TODO: Remove when [specific condition]
    # Added: YYYY-MM-DD
    packageName
    ;
})
```

### Override template (modules/nixpkgs/overlays/overrides.nix)

```nix
# Add to the overlay's attribute set:
# packageName: [brief description of issue]
# Issue: [detailed description]
# Symptom: [what fails]
# Reference: [upstream issue/PR link]
# TODO: Remove when [condition]
# Date added: YYYY-MM-DD
packageName = prev.packageName.overrideAttrs (old: {
  # Modifications here
  doCheck = false;
});
```

### Patch template (modules/nixpkgs/overlays/packageName.nix)

```nix
# Add to the overlay's attribute set:
# Upstream PR#123: Fix packageName compilation on darwin
# TODO: Remove when the fix reaches nixpkgs-unstable
packageName = prev.packageName.overrideAttrs (old: {
  patches = (old.patches or [ ]) ++ [
    (final.fetchpatch {
      url = "https://github.com/upstream/packageName/pull/123.patch";
      hash = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";
    })
  ];
});
```

### Commit message template

```
fix(overlays): [action] [package] [brief reason]

- [Detailed description of issue]
- [Strategy used and why]
- [Verification performed]
- [Links to upstream issues/PRs]
- TODO: Remove when [specific condition]
```

## Common errors and solutions

### Error: infinite recursion encountered

Cause: Using flake.lib or similar recursive reference

Solution: Check overlay order in default.nix, ensure inputs' comes first

### Error: attribute 'stable' missing

Cause: Overlay not applied or wrong order

Solution: Verify modules/nixpkgs/overlays/channels.nix is loaded (it provides stable, unstable, nixpkgs attrs), check overlay composition order

### Error: hash mismatch in patch

Expected: This happens on first build when adding a new patch

Solution: Copy the "got:" hash from error output to the fetchpatch call in the package's overlay

### Error: package not found in stable

Cause: Package name differs or doesn't exist in stable

Solution:
```bash
# Search in both channels
nix search nixpkgs/nixpkgs-unstable#packageName
nix search nixpkgs/nixpkgs-stable#packageName
```

### Warning: dirty git tree

Expected: When testing changes before commit

Solution: Commit changes or use `--impure` if needed for testing

## Preventive measures

### Before nixpkgs update

```bash
# Check hydra status for critical packages
# Visit: https://hydra.nixos.org/jobset/nixpkgs/trunk

# Update in test branch first
git checkout -b test-nixpkgs-update
nix flake update
darwin-rebuild build --flake . --dry-run

# If successful, merge
git checkout main
git merge test-nixpkgs-update
```

### Regular maintenance

Weekly:
- Review active stable fallbacks (are they still needed?)
- Check hydra status for packages pinned to stable
- Test removing old stable fallbacks

Monthly:
- Update nixpkgs and test
- Clean up resolved stable fallbacks/overrides/patches
- Document patterns for future incidents

### Incident log

Keep a log of incidents and resolutions:

```bash
# Create incident log entry
cat >> docs/notes/incident-log.md << EOF

## $(date +%Y-%m-%d): [Package] breakage

Issue: [description]
Strategy: [which strategy used]
Files changed: [list]
Resolution time: [X minutes]
Removal: [when/how to remove]

EOF
```

## See also

- [ADR-0017: Deferred Module Composition Overlay Patterns](/development/architecture/adrs/0017-deferred-module-composition-overlay-patterns) (architecture documentation)
- https://hydra.nixos.org/jobset/nixpkgs/trunk (build status)
- https://github.com/NixOS/nixpkgs/issues (upstream issues)
- https://nixos.org/manual/nixpkgs/stable/#chap-overlays (overlay documentation)
