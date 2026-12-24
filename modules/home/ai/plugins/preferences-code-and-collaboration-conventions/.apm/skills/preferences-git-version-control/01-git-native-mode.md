# Git mode: branches and worktrees for tracked work

For repositories without `.jj/`.
Small untracked work needs only a branch.

- Worktrees live in `.worktrees/` in the repository root, which `.gitignore` lists. The hook that refuses edits on `main` permits this path.
- The epic being worked on is checked out in the repository root, so that the code there fits the issues at hand. Other active epics get a worktree each. Without an epic the root is on the default branch.
- An epic that depends on another starts from that epic's branch, not from `main`.
- Each issue gets its own worktree, started from its epic's branch, and returns to it by fast-forward. The epic's branch thus becomes one line of commits for review and merge.

```bash
git checkout -b <epic> main                                      # focus epic, in the root
git worktree add .worktrees/<epic> -b <epic> main                # another epic
git worktree add .worktrees/<issue> -b <issue> <epic>            # an issue

git -C .worktrees/<issue> rebase <epic>
git -C <tree of the epic> merge --ff-only <issue>                # the root or .worktrees/<epic>; elsewhere it moves another branch
git worktree remove .worktrees/<issue>
git branch -d <issue>                                            # also there, see below
```

`git branch -d` compares with the branch checked out where it runs.
Run in the root, it refuses an issue that was merged into an epic in another worktree; use `git -C .worktrees/<epic> branch -d <issue>`, not `-D`.

To change the focus, remove the new epic's worktree before checking it out in the root, because a branch can be checked out only once.

## Agents

The orchestrator names the worktree's path and its start point; the agent creates the worktree as its first action and edits only there.

## Direnv in a worktree

A new worktree does not have the root's environment, and files the devshell generates, such as `.pre-commit-config.yaml`, are missing.
Run `direnv allow` there, and commit with `direnv exec . git commit -m "…"`, before any command that runs hooks.
Reading commands do not need it.
