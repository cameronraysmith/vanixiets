---
name: meta-create-workspace-agents-md
description: Create or update the short CLAUDE.md at the root of a workspace directory that holds several repositories, so that an agent started there finds the right repository and its instructions.
argument-hint: "[mode] [workspace-name] [primary-repo] [context] | mode: create|update|auto, all optional"
disable-model-invocation: true
---
# Workspace CLAUDE.md

Write the `CLAUDE.md` in the current directory, the root of a workspace: a primary repository, its worktrees, and beside them the sources of dependencies, reference material and tools.
Every agent reads this file at its start, so it says what each repository is and where to read on.
Guidelines and details stay in the repositories' own files; the file for a single repository is not the subject here.

Arguments: $ARGUMENTS

| Position | Meaning | Default |
|---|---|---|
| 1 | `create` stops if the file exists, `update` stops if it does not, `auto` chooses | `auto` |
| 2 | Name of the workspace, used in the title | Name of the directory |
| 3 | Primary repository | The most active one; ask when two are equally likely |
| 4 | Theme of the workspace, for the descriptions | None |

## Find the repositories

```bash
find . -mindepth 2 -maxdepth 2 \( -name .git -o -name .jj \) -exec dirname {} \; | sort -u
git -C <primary-repo> worktree list
```

Do not add `-type d`: in a linked worktree `.git` is a file.
If the scan finds no repository, stop and ask whether this is the right directory.

## What the file contains

In this order:

1. **Which directory am I in?** Check `pwd` first. In a worktree, follow that worktree's own `CLAUDE.md`; in the primary repository, follow the one there; at the root, use this file to choose a repository.
2. **The primary repository**, with one line on what it is and a link to its `CLAUDE.md`.
3. **One line for each other repository**, grouped as worktrees, dependencies, references and tools. A worktree's line names its branch and purpose.

Anything else needs a reason particular to this workspace.
Use the real names that the scan found, and write paths from the workspace root.

Several lines of work in a jj repository normally share one checkout, so missing worktrees are no gap; see `jj-version-control`.

## Updating

- Read the whole file first. If it is a symlink or says that it is generated, change its source instead.
- Edit in place and never write the file anew: a workspace root is often in no repository, so nothing brings back what is lost.
  Where the edits are large, copy the file aside first and say where the copy is.
- Keep every section, note and description that a person added, also where it differs from the form above.
  Correct a description only where it is wrong.
- Add repositories that are missing.
  Remove a line only when its directory is gone, and name each removed line in your report together with any note a person had written there.
- Move details that have grown in this file into the repository they describe only when the person agrees, because that changes another repository.
