# Tiered ceremony in jj mode

How much apparatus a piece of work needs.
Take the lowest tier that does; go up when its trigger occurs and down again when it is over.
The tier decides local handling only.
How work is published and lands is decided by `git-stacked-pr-integration` §"Queue authorization" in every tier.

| Tier | What | Trigger |
|---|---|---|
| 1 | unnamed chain, no bookmark | the default: small, safe commits that local checks cover |
| 2 | one named bookmark | the work needs CI or a reader: several platforms, a change too large to read commit by commit, a gate before the trunk |
| 3 | several chains under a development join | two or more independent pieces of work at once, whoever started them |

That work is important, or has many commits, is no trigger.

## Tier 1 to 2

```bash
jj bookmark create <name> -r @-          # or any commit; also long after the work began
jj git push -b <name>
```

Then `nix-flake-pr-cycle` for the checks where the repository is a flake.

## Tier 2 to 3

`SKILL.md` §"Development join" has the commands; they keep unrouted edits.
A second chain that does not exist yet is created first: `jj new --no-edit 'trunk()' -m "…"` and `jj bookmark create <name> -r <id>`.
Tier 3 costs attention: every edit is routed, the join kept, other sessions told.

## Tier 3 to 1

When the last other chain has landed or left the join, or by taking the join apart (`diamond-workflow.md` §"Phase 4: serialize (integrate)").
In a shared checkout the join stays as long as another session uses it.

## Separate working copies are not a tier

A worktree or workspace is no step above tier 3 and not the way to work on related chains at once.
It is for work that needs a tree of its own, or that the person asks for by name ("worktree", "workspace", "isolate", a path such as `.worktrees/x`): `SKILL.md` §"Worktree interop".
