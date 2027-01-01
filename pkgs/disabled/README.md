# Disabled packages

`modules/nixpkgs/per-system.nix` sets `pkgsDirectory = ../../pkgs/by-name`, the tree that `pkgs-by-name-for-flake-parts` auto-discovers into the package set.
This directory is not that tree, so nothing in it is auto-discovered: none of these derivations exist in `.#packages`, `.#checks`, or anywhere else the flake exposes packages, even though the files remain in the repository.

Most entries here are complete, working derivations moved out for a reason unrelated to breakage:

- a consumer was retired (`beads` and `dolt`, moved out when Linear and OpenSpec took over issue tracking from beads and dolt, as of 2026-08-26);
- a binary name collided with another tool (`gastown`, whose `gt` collided with graphite-cli);
- nixpkgs already ships an equivalent (`smithy-cli`).

The kanban board packages (`beads-ui`, `beads-kanban-ui`) were deleted outright on 2026-11-18 rather than kept here, since Linear replaced them permanently.
The source build of `golem` was deleted as well: nixpkgs has one, and its patch held code of Golem, whose license is not an open-source license.

Do not assume that an entry works and was moved out for a reason unrelated to breakage without checking its own package file and move commit first.
`python-lancedb`'s own `package.nix` records that its pinned 0.36.0 currently fails to build on `x86_64-linux` (an LLVM ABI mismatch tracked upstream at nixpkgs#524570 and nixpkgs#544495) and that its only consumer dropped it.
So this package is both broken and unused rather than merely held out.
`git-repo-manager`'s move landed in a commit titled `fix(pkgs): disable git-repo-manager` with no further explanation recorded, so its status is unverified rather than confirmed working.

`duckdb` and `python-duckdb` were moved out together (2026-09-06) as a working, unused pair: `modules/nixpkgs/duckdb-local.nix` had already set `useLocalDuckdb = false`, withholding both from machines via `customPackageExcludes` so upstream nixpkgs provided them everywhere, and no consumer was left pointing at the local builds.
Their by-name placement still cost a full C++ duckdb rebuild on every check run, because `modules/checks/packages.nix` maps each `.#packages` entry to a `package-<name>` check, so the pair was being realized purely to validate derivations nothing used.
The move also retired `modules/nixpkgs/duckdb-local.nix` (its toggle had nothing left to gate), the `apps.update-duckdb` entry in `modules/apps/updates.nix`, and `modules/nixpkgs/overlays/python-overrides.nix` in full.
Dropping the `final.python-duckdb or pyPrev.duckdb` shadowing left that overlay with only a self-binding (`duckdb = pyPrev.duckdb`) plus the `python3Packages = final.python3.pkgs` rebind.
Measurement (logs/python-overlay-*) showed the overlay produced byte-identical derivations, so it was deleted rather than kept as an inert seam.
Reintroducing a local python duckdb now means adding a fresh `pythonPackagesExtensions` entry.
`pkgs/disabled/duckdb/update.sh` still addresses `pkgs/by-name/duckdb`, which is correct only once the entry is restored.

Restore an entry with `mv pkgs/disabled/<name> pkgs/by-name/<name>`.
Check the entry's move commit first: several also need a commented-out or removed consumer reinstated elsewhere in `modules/` (for example `modules/home/development/tools.nix`), and restoring the package alone does not bring that consumer back.

What to do when a package breaks, and whether it belongs here, is in [Handling broken packages](../../packages/docs/src/content/docs/guides/handling-broken-packages.md).
