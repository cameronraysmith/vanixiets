---
name: jj-workflow
description: Full operational reference for jj commands, covering non-interactive flags for agents, snapshotting, bookmarks, the operation log and undo, conflicts, parallel experiments, workspaces, history refinement and git colocated mode. Use when looking up how to carry out a jj operation.
---
# jj operations

What goes wrong when jj is driven from memory or by analogy with git, checked on jj 0.48.
When to commit, bookmark and describe, the development join, conflicts under a join, `jj absorb` and shared working copies belong to `jj-version-control`; the order of work for tidying a chain belongs to `jj-history-cleanup`.

**Development join:** the recipes below assume a single chain in a checkout nobody else edits.
Where a development join exists, `@` is the shared empty `[wip]`: never `jj describe @` into content, never `jj edit` or `jj new` away from it, never relocate it with `jj rebase -r @`.
Use the routing commands of `jj-version-control` §"Development join" instead.

## Non-interactive command execution

An editor or diff tool hangs an agent's shell, so every command that can open one gets a flag that prevents it.

| Command | Opens | Write |
|---|---|---|
| `jj describe [-r X]`, `jj commit` | description editor | `-m "msg"`, or `jj describe --stdin` for a text the shell would mangle |
| `jj split <paths>` | description editor | `jj split -m "msg" <paths>` |
| `jj split` without paths, any `-i`, `jj diffedit` | diff editor | paths, or `--tool` with a command (§"Splitting a commit") |
| `jj squash`, in every form | description editor, when source and destination both have a description and the source is emptied | `-u` keeps the destination's description, `-m` replaces it, `-k`/`--keep-emptied` leaves the source in place so nothing is merged |
| `jj resolve` | merge tool | `jj resolve --list -r X`, then edit the markers in the file |
| `jj arrange` | full-screen interface | `jj rebase` |

- Put `-m` before any `--`: after `--`, jj reads `-m` and the message as paths and opens the editor.
- `jj squash --from X --insert-after Y` and `--insert-before Y` create a commit; without `-m` it silently takes the source's description, or none, and a commit without a description cannot be pushed.
- Where a call might still open an editor, prefix it with `JJ_EDITOR=false`: the command then fails and changes nothing.
  `JJ_EDITOR=true` lets it succeed with an empty description, or with both descriptions joined.
- An unfamiliar subcommand: read `jj <command> --help` for `--message`, "editor" and "interactive" before running it.
- A command already hanging: find the editor process whose arguments name a `.jjdescription` file, end it with `kill`, not `kill -9`, then compare `jj op log` with what you expected.
- Never pass `-i`. If a step really needs a person's eye on hunks, give the person the exact command.

## Splitting a commit

By whole files:

```bash
jj split -r X -m "first part" path/a path/b
```

- The selected part comes first and keeps X's change id.
  The remainder is a new change on top of it that keeps X's description and takes X's bookmarks.
  So the bookmark still names the tip, but `X` now names the first part.
- Paths that match nothing only warn, and the split still happens with an empty first commit.
- `-p` makes the two parts siblings instead of parent and child.
- Splitting the `[wip]` of a development join needs `--insert-after <chain-tip>` (`jj-version-control`).

Hunks within a file need no terminal either.
A diff "tool" is any command that leaves in `$right` what the first commit shall contain, so write the intermediate version of the file and copy it in:

```bash
part=$(mktemp -d); mkdir -p "$part/src"        # holds only the files that need an intermediate version
jj file show -r X- src/n > "$part/src/n"       # start from the parent's version
# edit "$part/src/n" until it also has the hunks of the first part
jj split -r X -m "first part" --tool pick \
  --config 'merge-tools.pick.program="cp"' \
  --config "merge-tools.pick.edit-args=[\"-R\", \"$part/.\", \"\$right\"]" \
  src/n other/whole-file
```

`$right` starts with all of X's changes to the named paths, so a named file without an intermediate version goes to the first part whole, and unnamed files stay in the remainder.
The descendants see no change in content, so this causes no conflicts.
For three parts, split the remainder again.
`jj squash --from A --into B -u --tool pick …` moves chosen hunks the same way.

## Moving and rewriting commits

| Purpose | Command |
|---|---|
| Reorder: one commit or a connected range | `jj rebase -r X -B Y` (before) or `-A Y` (after); `-r 'X::Z'` for the range |
| Move a whole branch onto a new base | `jj rebase -b tip -o main` |
| Move X and everything above it | `jj rebase -s X -o Y` |
| git's `fixup` | `jj squash -r X -u`, which keeps the parent's description |
| Working-copy change into an older commit | `jj squash --into X -u <paths>` |
| Several commits into one | `jj squash --from 'X::Z' --into C -u` |
| Squash a branch into one new commit | `jj new main`, then `jj squash --from 'main..tip' --into @ -m "msg"` |
| git's `exec` | `jj run` (§"Testing every commit") |
| Reverse a commit | `jj revert -r X -A <tip>`; a placement is required |
| Copy a commit | `jj duplicate X -o Y` |
| Change the author | `jj metaedit -r X --author "Name <email>"`, or `--update-author` for yourself |

- `jj rebase -s 'main..tip' -o main` destroys the chain: each commit in the set is a root, so all become siblings on `main`. Use `-b tip`.
- `jj rebase -r X -o Y` moves X alone; its children go to X's old parent and do not follow it.
- `jj squash -r` takes exactly one commit; `--from` takes a set.
- `-o`/`--onto` is the current name of `-d`/`--destination`; `-d` still works.
- `jj new X` in the middle of a chain starts a side branch. To insert, use `jj new -A X`, where the commits above are rebased as you edit.
- `jj commit` is `describe` plus `new`. It moves nothing into the parent; `jj squash` does that.
- `jj commit <paths>` on a commit in the middle of a chain leaves the rest in a new `@` beside the chain; put it back in with `jj rebase -r @ -A @-`.
- After `jj edit X`, return with `jj new <tip>`; `jj new @-` or a bare `jj new` does not get you back to the tip.
- `jj abandon X` also deletes the bookmarks on X, and a later `jj git push --deleted` or `-b <name>` then deletes them on the remote. `--retain-bookmarks` moves them to the parent.
- `jj new` leaves a described empty commit behind but drops an undescribed one.

## Testing every commit

```bash
jj run --ignore-changes -r 'main..@-' -- sh -c 'echo "$JJ_CHANGE_ID"; cargo test'
```

It checks each commit out in its own directory, oldest first, and leaves `@` where it is, so it is also safe under a development join; there, name the chain (`main..<chain>`).

- Without `--ignore-changes` it amends every commit with whatever the command wrote.
- It stops at the first failure. With `--ignore-errors` it goes on but exits 0 and reports nothing, so let the command record its own result.
- The directory lies inside the main checkout's `.jj`, so a command that asks git sees the main checkout: a flake reference `.#x` fails as "not tracked by Git". Use `path:.#x`, or a separate workspace when the revision or the git metadata matters.
- `jj bisect run --range 'good..bad' -- <command>` does move `@`; in a repository only you use, finish with the `jj op restore` it prints. In a shared one that would take back the others' work: run it in a separate workspace and forget that workspace afterwards instead.
- `jj run` needs jj 0.43, `--ignore-changes` 0.44. Before that, loop with `jj new <commit>` in a workspace of its own.

## Operation log and undo

- `jj undo` is for a repository only you use. In a shared checkout it can take back a neighbour's newest edits and leave your own operation in place; use `jj op revert <id>` there.
- `jj undo` goes one operation further back each time; `jj redo` goes forward. Both `jj op undo` and the older toggling behaviour are gone.
- A command that failed or said "Nothing changed" recorded no operation, so `jj undo` after it undoes the one before.
  That can be the snapshot of your edits, whose files then vanish from disk; `jj redo` brings them back.
  Look at `jj op log -n 3` before undoing.
- `jj op revert <id>` undoes one older operation and keeps the later ones.
  When files were edited and snapshotted since, it can leave two divergent copies of `@`; the repair is in `jj-version-control` `conflicts-and-repairs.md` §"Two copies of `@`".
- `jj op restore <id>` sets the whole repository back, including what other workspaces and sessions did since. Where others work in it, revert your own operations instead.
- Undoing a push does not change the remote and leaves the bookmark conflicted later; `jj redo` at once.
- A file as it was at an earlier moment: `jj --at-op <id> file show <path>`. All versions of one change: `jj evolog -p -r X`.
- "Internal error … Newly-created commit … already exists" means the same rewrite was repeated within one second of undoing it; run it again.
- `X` marked `(divergent)`: `X/0` and `X/1` name the copies. Leave it alone unless the change is yours: a divergence can be parked on purpose. For your own, compare them, then abandon one, or run `jj converge --no-interactive`, which merges them and picks one of the descriptions. Bookmarks on it are conflicted until `jj bookmark set`.

## Conflicts

A command that produces conflicts still succeeds and exits 0, so check `jj log -r 'conflicts()'` after every rebase, squash and abandon.
In a chain, resolve the lowest conflicted commit first; the ones above often resolve themselves: `jj new <lowest>`, edit the file, `jj squash -u`.
Under a development join that hint, which jj also prints, is wrong; use `jj-version-control` §"Conflict behavior in composite `@`".

- By default a conflict block holds one side whole after `+++++++` and the other as a diff after `%%%%%%%`. Apply that diff to the whole side; keeping the text of either section is not a resolution.
- After a rebase, `--tool :ours` is the new base and `:theirs` the rebased commit, so `:ours` throws away the commit's own change.

## Bookmarks and pushing

- `@` is a real commit and can be pushed, but a bookmark on it moves with every later edit. Finish with `jj new` and put the bookmark on `@-`.
- git's `HEAD` is `@-`: git tools see the content of `@` as uncommitted changes until `jj new`. A detached `HEAD` is normal.
- `jj bookmark create` marks `@` unless `-r` is given.
- jj 0.48 moves a bookmark backwards or sideways with only a warning, where older versions refused without `--allow-backwards`. Check the target of `jj bookmark set` yourself.
- A new bookmark is pushed by name, `jj git push -b <name>`; plain `jj git push` skips untracked ones, and `--allow-new` no longer exists.
- A push is refused when any commit in it has no description, has a conflict or matches `git.private-commits`. Fix the commit rather than override the check.
- A rewritten bookmark is force-pushed without a flag, but refused as "stale info" when the remote moved since the last fetch. Fetch and look at what came in before pushing again.
- `jj git fetch` can abandon your local commits when their remote bookmark was deleted; `jj op revert <id of the fetch>` brings them back.
- When a forge rebase-merged a single chain, `jj rebase -b @ -o 'trunk()' --skip-emptied` drops the copies that landed. Under a join follow `jj-version-control` §"Diamond integration on remote advance".

**Pushing the default branch:** only in a repository that permits it, and only with the person's explicit confirmation or a standing one that the repository's README states with its conditions.
Where a merge queue, a required check or review guards the branch, push a task bookmark, open a PR and leave the local `main` where it is.
`jj git push --all` and `--tracked` also push `main` when it has moved, so the same condition applies to them.

## Selecting commits and files

- A text pattern in a revset is a glob over the whole string: `description("fix")` matches nothing, `description("fix*")` or `description(substring:"fix")` does. `subject("exact title")` compares the first line.
- The names are `files("path")`, `merges()`, `bookmarks()`, `conflicts()`, `working_copies()`; the singular forms do not exist, and neither does `~/path`.
- Bound every bulk rewrite with `main..<tip of your chain>`: `jj abandon 'empty()'` alone reaches into every other branch, and under a join `main..@` is everybody's chains.
- Path arguments are expressions, relative to the current directory. Write a path with brackets, parentheses or `*` as `'file:"app/[id]/page.tsx"'`: parentheses are a syntax error, but `[id]` is read as a glob, matches nothing and makes `jj split` cut off an empty commit. `root-file:"…"` is relative to the repository.
- The default `jj log` hides most pushed commits; `jj log -r '::@'` shows them.

## Workspace creation

A second workspace is for work that needs a filesystem tree of its own:

- an agent framework driving its own process,
- a long build that must not see ongoing edits,
- two states side by side, or
- an explicit request for a worktree, a workspace, isolation or a separate path.

Speed is not a reason; parallel related work uses the development join in one checkout.

```bash
jj workspace add --name <name> -r <commit> ../<repo>-<name>
jj workspace forget <name>      # then delete the directory, whose files stay on disk
```

- In a flake repository the workspace must be colocated, which `jj workspace add` does by itself since jj 0.46.0 from a colocated checkout with `git.colocate = true`. Without `.git`, flake evaluation falls back to a `path:` source with no revision. Check with `jj git colocation status` inside it.
- Do not pass `--ignore-working-copy` to `jj workspace add`: jj 0.48 refuses it.
- `<name>@` is the other workspace's `@`. Rewriting it from here makes that workspace stale; `jj workspace update-stale` there refreshes the files.
- For the choice between a workspace and a git worktree, and for removal hazards, see `jj-version-control` §"Worktree interop".
