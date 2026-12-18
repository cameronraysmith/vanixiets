## Why

The scenario "A darwin host's caches are evaluated" says each of
`lib/caches.nix`'s ten substituters appears once on a Mac. Four unused binary
caches were removed from `lib/caches.nix`, which now lists six, so the
scenario is false although the requirement it illustrates still holds.

## What Changes

- The scenario no longer counts the substituters: each of `lib/caches.nix`'s
  substituters appears once, followed by nix-darwin's own
  `https://cache.nixos.org/`. No code changes.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `host-composition-interface` (stratum: `interface`): the scenario of
  "One cache writer per class". The trust boundary is unchanged: the property
  is the evaluated `nix.settings.substituters`, not what a daemon reads at
  run time.

## Impact

- Specs: `openspec/specs/host-composition-interface/spec.md` at archive.
- Code and hosts: none.
