---
name: jj-history-cleanup
description: Jujutsu history cleanup patterns for rewriting and reorganizing change history.
disable-model-invocation: true
---

# Jujutsu history cleanup

Turn a chain into commits that each make one logical change and build, in dependency order, with a conventional description that fits the diff.
Do it only when asked, and only on commits that nobody else has built on.
The commands and their traps (editors, splitting without a terminal, rebase forms, undo) are in `jj-workflow`; this skill is the order of work.

## Before

- Record both starting points: `jj op log -n 1` for going back, and the tip's commit id, `jj log --no-graph -r <tip> -T commit_id`, for comparing afterwards. No backup bookmark is needed.
- Under a development join, clean the chain by naming its commits; `@` and the join are rebased along. Never use `@` as a source, a target or the end of a range there: write `main..<chain>`.
  Before abandoning a whole chain, take it out of the join (`jj-version-control` §"Adding and removing chains").
- In a checkout that others share, run every command under the checkout's lock (`jj-version-control` §"Two shell functions") and tidy only your own chain.
  Keep the operation id for reading only: `jj op restore` and `jj undo` can take back the others' work. Go back with `jj op revert`, newest operation first (`jj-version-control` §"Taking an operation back").

## Steps

One small command at a time, looking at `jj log -r 'main..<tip>'` and `conflicts()` after each.

1. Fold fixups into the commits they repair.
   A fixup of its direct parent: `jj squash -r <fixup> -u`.
   A fixup of an older commit: `jj squash --from <fixup> --into <target> -u`.
   For many that sit right above their target:

   ```bash
   for c in $(jj log -r 'description(glob:"fixup*") & main..<tip>' --no-graph -T 'change_id ++ "\n"'); do
     jj squash -r "$c" -u
   done
   ```

   Loop over change ids: commit ids go stale after the first squash, and adjacent fixups are then left behind.
2. Split commits that do two things (`jj-workflow` §"Splitting a commit").
3. Drop debugging commits with `jj abandon <commit>`, and empty ones with `jj abandon 'empty() & main..<tip> ~ merges()'`.
   Abandoning removes the change from every commit above, so read the diff first.
4. Reorder with `jj rebase -r <commit> -B <before>` or `-A <after>`.
5. Describe last, one commit at a time: `jj describe -r <commit> -m "type(scope): subject"`. One `-m` over a set gives every commit the same text.

## After

```bash
jj diff --from <old-tip-commit-id> --to <tip>      # empty, or exactly what you dropped on purpose
jj log -r 'conflicts() & main..<tip>'              # nothing
jj run --ignore-changes -r 'main..<tip>' -- <build and test>
```

The old commit id stays usable although the commit is hidden.
Comparing `jj diff -r 'main..<tip>'` by eye with a memory of the earlier diff is not a check.
Then see that the bookmark is on the new tip before pushing.

Do not finish with `jj tidy` under a join: it abandons the join and every chain (`jj-version-control` §"`jj tidy` safety").
