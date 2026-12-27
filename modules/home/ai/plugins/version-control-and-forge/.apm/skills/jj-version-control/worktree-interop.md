# Worktrees and workspaces beside a jj checkout

When a separate tree is justified is in `SKILL.md` §"Worktree interop".
"Primary" is the checkout with `.jj/` that sessions share.

## Choosing the mechanism

| | jj workspace | git worktree |
|---|---|---|
| Take it when | the work is committed with jj | the work is committed with git, or the pull-request and CI columns of `wt list` matter |
| Create | `jjl workspace add --name <name> --revision 'trunk()' <path>` | `wt switch --create <branch> --no-cd`, not a detached `git worktree add`, so that it has a named branch |
| Its commits | visible in the primary at once, by change id | arrive as a bookmark with the next jj command there |
| Remove | `jjl workspace forget <name>` from another workspace, then delete the directory | `wt remove` |

For a jj workspace:

- `jj git colocation status` inside it must say colocated; `jj git colocation enable` converts it. jj before 0.46, `--no-colocate` or a primary that is not colocated give one without `.git`, and flake evaluation there copies `.jj` and ignored files into the store and has no revision.
- `forget` leaves its working commit in the graph. Save the diff if it matters, then abandon that commit; do not add it to the join.
- Never remove it with `wt remove`. That deletes the tree and leaves the workspace registered, and with `-D` it deletes the branch, which drops the bookmark and its commits out of the workspace. Take that operation back in the primary, then `jj workspace update-stale` in the workspace.
- When another workspace rewrites commits under its `@`, it is stale: `jj workspace update-stale`.
- jj runs no git hooks: run the repository's lint before pushing.
- `core.hooksPath` must be an absolute path, `$(git rev-parse --path-format=absolute --git-common-dir)/hooks`. A relative one makes git run no hooks in either kind of tree, without a word.

## How work crosses the boundary

By ref, never by checkout: commit in the tree, then use its branch in the primary, as a chain added to the join or `jjl bookmark set <target> -r <branch>`.
No `jj git import` is needed, and edits in the primary are kept.

## Exclusive branch ownership

A branch is checked out in one place, the primary or one worktree.
Never point a worktree at a bookmark on or under the primary's `@` or at a chain of the join: every jj command, reading ones included, can rewrite it.
If jj moved a branch a worktree holds, the worktree's `HEAD` is detached at the old commit with its files untouched.
Reattach with `git symbolic-ref HEAD refs/heads/<branch>`, not with `git checkout -f`, which discards edits.

## Where the tree may be

A tree inside the primary is left out by jj as long as its `.git` or `.jj` entry exists; it needs no ignore entry and is no submodule.
Never create one at a path that holds tracked files: jj records them as deleted.

## Operations that must not run against the primary

`git branch -D`, `git fetch --prune`, `git checkout -f`, `git stash`, and `git checkout` or `git switch` to "repair" the detached `HEAD`.

- Deleting a ref makes jj drop the bookmark and hide commits only it held. Take the import back (`SKILL.md` §"Taking an operation back").
- A plain `git switch` gives the primary a new `@` on that branch, off the join. `jjl edit <wip>` brings it back; files edited since are only in the commit you leave, so compare and restore them as in `conflicts-and-repairs.md` §"Two copies of `@`".
- `git checkout -f` destroys edits jj has not snapshotted, and nothing brings them back.

## Inside a git worktree

There is no jj; git rules hold, and the join, the invariants and the tiers do not.
Hooks that guard the join do nothing there.
Hooks that ask before a worktree is created still ask, because they look at the primary; that is intended, it is a question and not a barrier, and it needs no allow list.

## Tools that manage repositories

A framework that syncs many repositories runs just the forbidden commands: it prunes, deletes branches whose remote is gone, checks out the default branch, and follows links into directories.
So it gets its own clone.
