# GitButler mode

Working branch isolation recipes for GitButler mode.
All branches coexist in a single workspace, so no worktrees are needed.
Isolation comes from branch boundaries within and across stacks rather than filesystem separation.

## Branch stacks as epics

Each active epic corresponds to a branch stack.
Create a new stack for a new epic:

```bash
but branch new {epic-ID}-descriptor
```

When one epic depends on another, stack it on the parent epic's branch:

```bash
but branch move {epic-ID}-descriptor {parent-epic-ID}-descriptor
```

## Issue branches within a stack

Each issue within an epic becomes a branch boundary within the epic's stack.
Insert a branch boundary at the commit where the issue's work begins:

```bash
but branch new {issue-ID}-descriptor -a <anchor-commit>
```

The anchor commit and everything below it become the new branch.
Everything above the anchor stays with the original branch.

When issue work is complete, commits are already part of the stack's linear history.
No rebase or merge step is needed: the stack tip integrates all segments at once when merged to main.

## Switching focus

To shelve work on a stack and focus on another, use `but unapply` and `but apply`:

```bash
# Shelve the current stack
but unapply {branch-name}
# Apply a different stack
but apply {other-branch-name}
```

Unapplied stacks retain their commits and can be reapplied at any time.

## Cross-stack commit reorganization

Move a commit from one branch to another within or across stacks:

```bash
but move <source-commit-id> <target-commit-id> --status-after
```

Commit IDs come from `but status -fv` or `but show <branch-id>`.
Take them fresh before each operation, because every operation can change them.

## Merging to main

Outside a merge queue only (`SKILL.md` §"Fast-forward-only merge policy"): `but teardown`, `git merge --ff-only <stack-tip>`, `but setup`.
Not `but merge`, which always makes a merge commit.
Rebase each further independent stack onto the advanced `main` before its fast-forward.
Delete merged branches locally and on the remote before `but setup`: it recreates local branches from the remote ones, and `but pull` then fails.

## What to avoid

- Never write with git here (`git add`, `commit`, `push`, `checkout`, `merge`, `rebase`, `stash`, `cherry-pick`); use the `but` command. After an accidental commit on `gitbutler/workspace`: `git reset HEAD~1`, then `but pick <reflog-hash> <branch> --status-after`.
- Never run `but commit` or `but absorb` without naming the changes or the target: they take every uncommitted change.
- Do not use `but undo` to take a branch out of a stack; it reverts the last operation whole. Move the branch instead.

## No direnv initialization needed

GitButler operates in a single working tree, so the repository root's direnv environment applies to all branches.
