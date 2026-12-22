## Why

The requirement said a recipe package that drives clan passes it a clone
"checked out at `origin/main`". `clan-update-ask` took that as the local
ref, which is only as new as the repository's last fetch. It is the one
deploy that uploads a stored machine key, so from a repository not fetched
for days it would have installed an earlier key over the one the host
holds.

## What Changes

- `repository-shape-interface`: "Packages that drive clan act on a
  throwaway clone" names the commit as origin's main as fetched when the
  command runs, and gains a scenario for a stale local `origin/main` and one
  for a fetch that fails.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `repository-shape-interface` (stratum: `interface`): which commit the
  clone is checked out at. Its trust boundary stays the flake reference the
  package passes.

## Impact

- Specs: the main spec above at archive.
- Code: `clan-update-ask` fetches main itself, and `just host update-ask`
  runs the fetched commit's program.
- Hosts: none.
