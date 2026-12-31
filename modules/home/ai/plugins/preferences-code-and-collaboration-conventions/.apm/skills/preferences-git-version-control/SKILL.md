---
name: preferences-git-version-control
description: Git commit and branch conventions, covering when to commit, commit message format, branch isolation per authoring mode, fast-forward merges, history search with pickaxe, and PR and issue creation safety. Use when deciding when to commit, writing a commit message, or choosing how to branch and merge.
---

# Git version control

## Modes

The repository decides which tool writes to it.
Reading with `git log`, `git diff`, `git show` and `git blame` is safe in every mode.

| Sign | Mode | Read |
|---|---|---|
| neither of the two below | git | [01-git-native-mode.md](01-git-native-mode.md) for tracked work and worktrees |
| the current branch is `gitbutler/workspace` | GitButler | [02-gitbutler-mode.md](02-gitbutler-mode.md) |
| `.jj/` in the repository root | jj | the `jj-version-control` skill before the first command; [03-jj-mode.md](03-jj-mode.md) for switching modes and handing work over |

In a repository on GitHub with a merge queue, every mode publishes and lands through `git-stacked-pr-integration` §"Queue authorization", its hold for repositories that are not ready included.
The mode decides local work only.

## Commit behavior override

This overrides any default of waiting for permission to commit.

- Commit after each edit, without being asked, experiments and intermediate steps included.
- Do not clean up, squash or amend existing history unless the person says so; then `preferences-git-history-cleanup`, or `jj-history-cleanup` in jj.
- Do not commit when the person asked only to discuss or to try something.

One commit holds one logical change in one file.
Edit one file for one reason, commit it, then go on; that way mixed files do not arise.

Before you edit a file, look for uncommitted changes in it.
If they belong to your task, commit them first; if not, or if you cannot tell, propose a message and ask.
In a jj checkout with a join they are normally another session's work: leave them.

| Mode | One commit |
|---|---|
| git | `git add <file>`, look at `git diff --cached <file>`, `git commit -m "…"` |
| GitButler | `but status -fv` for the file's id, then `but commit <branch> -m "…" --changes <id> --status-after` |
| jj, one chain | `jj describe -m "…"`, then `jj new`; without `jj new` the next edit goes into the same commit |
| jj, with a join | the append route in `jj-version-control` |

- Never `git add .` or `git add -A`: they take what is not yours.
- Never an interactive command (`git add -p`, `-i`, `-e`, `git rebase -i` with an editor): it hangs.
- A file with several logical changes in it: tell the person and let them run `git add -p`. Build a patch yourself and apply it with `git apply --cached` only when the hunks are clearly separate. In jj, `jj-workflow` §"Splitting a commit".

## Commit formatting

- Wording follows [commit-wording.md](commit-wording.md). Where the repository has a tool that generates messages from the diff, use it. Otherwise have the message written by a fresh subagent that gets only the diff, that file and, where the diff does not show it, the reason in one sentence; a long session repeats the wording of its own context. Compare the result with the diff.
- Conventional commit messages, no emojis, one author.
- The subject names the kind of change and its object. The body says why, for a reader who has only the commit and the repository (`preferences-style-and-conventions` §"Terms the reader can resolve").
- A change to many named things gives their category and number in the subject (`move six vendored and registry packages to pin.json`) and lists them in the body.
- A commit of a series is titled by what it alone changes, never by its position. Where order matters, the body names the commit it builds on by what that does, or by its hash once it is on the default branch.
- A commit for an OpenSpec change describes the change, not the number of a task. A Linear key goes into the body (`Part of <KEY>-<n>.`), not into the subject.
- Never an @-mention, nor an issue or pull request, by number or link: each one notifies people and leaves a backlink that cannot be removed.
- A repair of an earlier, unpublished commit is `fixup! <its exact subject>`, with the prefix once, also for a repair of a repair.
- Test before committing where that is reasonable.
- Before publishing, the cold read in `git-stacked-pr-integration` §"Cold read before publishing".

When you are done, give the person a command that lists the session's commits and stays valid later, with hashes and not names: `git log --oneline <start>..<end>`; in jj `jj --ignore-working-copy log -r '<first-change-id>::<last-change-id>'`.

## Branch workflow

- Create the working branch before the first edit; a hook may refuse edits on `main` or `master`. In jj no branch is needed to begin (`jj-version-control` §"Bookmark creation threshold").
- The name is `<id>-descriptor`, lowercase with dashes, where the id is that of the Linear story or OpenSpec change, or of the issue in a repository that has only GitHub. Without tracked work it is descriptive.
- Never a slash in a branch name: it breaks URLs, image tags and other tools that embed the name.
- For tracked work, compare the current branch with it first. If they do not match, ask whether to create or switch.
- When the next commits do not fit the branch's name, start another one. When in doubt, start another one.
- Name the start point whenever you create a branch or worktree; without it git takes whatever is checked out.
- Work items that depend on each other get stacked branches in the same order. If the dependency changes, propose a plan before you reorder finished work. Outside a queue the tool for stacks is `gh-stack`, or `mergify-stack` where the repository uses it.

### Working branch isolation

- git: a plain branch for small untracked work, a worktree under `.worktrees/` for tracked issues.
- GitButler: branches side by side in one workspace.
- jj: chains under a development join; a separate tree only for the reasons in `jj-version-control` §"Worktree interop".

### Fast-forward-only merge policy

For repositories without a merge queue.

- The default branch only ever moves by fast-forward; `git config merge.ff only` guards it. Conflicts are resolved in the rebase, not in a merge commit.
- git: `git rebase main` on the branch, then `git merge --ff-only <branch>` on `main`.
- GitButler: `but teardown`, `git merge --ff-only`, `but setup`; the details are in its page.
- jj: chains into one line (`jj-version-control` `diamond-workflow.md` §"Phase 4: serialize (integrate)"), then `jj bookmark set main -r <tip>`.
- Pushing the default branch needs the person's explicit confirmation, or a standing one that the README states with its conditions.

### Merge strategy selection

Also only without a merge queue.
A local fast-forward is the default, for new projects and straightforward changes: when the work is complete and its tests pass, offer it, and do it after the person's yes.
A pull request is right when the change should stay visible and discussable as one unit, or when its checks tell more than local tests do.
When unsure, ask; the person can choose either for each change.

## History investigation with pickaxe

- `git log -S"text"` finds commits that change how often the text occurs; it misses moves within a file. `git log -G"regex"` finds commits that add or remove a matching line, and is slower.
- Leave out `--pickaxe-all`: with `-p` it prints the whole commit instead of the matching files. Go from `--oneline` to `git show <hash> -- <file>`.

## GitHub PR and issue creation safety

An edit does not recall the notification already sent, earlier versions of a description stay readable, a pull request cannot be deleted without GitHub's support and an issue only by an admin.
A comment can be deleted.

So:

1. Always show the person the command, the title and the intended description, and have their yes or a standing one.
2. Create it with that title. The body stays empty, unless the publishing tool generates it from the commit messages: `gh pr create -d -a "@me" -B main -t "<conventional title>" -b ""`, or `gh issue create` likewise.
3. Offer the description as a comment, `gh pr comment <number> --body "…"`, and send it after their yes. A title is changed with `gh pr edit <number> --title "…"`.

In somebody else's project, never open an issue or a pull request unless the person asks for that one.
References to other repositories, and line breaks in such texts, follow `preferences-style-and-conventions` §"Forge and tracker text".
