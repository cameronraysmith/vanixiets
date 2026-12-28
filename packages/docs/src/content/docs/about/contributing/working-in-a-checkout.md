---
title: Working in a checkout
description: What the dev shell sets up, how jj and git work side by side, a second working tree, and a checkout shared with others.
sidebar:
  order: 3
---

Read this before you commit in this repository for the first time, before you add a second working tree, and before you work in a checkout that others use too.

## Enter the dev shell once in each new tree

Run `direnv allow` in every new clone and every further working tree.
Entering the dev shell sets the tree up:

- It installs the commit hooks, run by prek, and sets git's `core.hooksPath` to an absolute path. Git then finds the hooks from every working tree of the clone.
- It runs `mergify stack setup`, so that each git commit gets a `Change-Id` trailer.
- In a tree with a `.jj/` directory it keeps clan from committing by itself ([Secrets management](/guides/secrets-management/#clan-in-a-jj-checkout)).

From then on treefmt formats each git commit, gitleaks scans it for secrets, and the comment gate and the prose gate judge its text.

Where this repository is a folder of a larger git repository, the shell installs no hooks and changes no git or jj setting there.
The larger repository judges its commits its own way.

## jj and git side by side

Many checkouts of this repository are used with [Jujutsu](https://jj-vcs.github.io/jj/) (jj) and git at once.
Git then shows a detached `HEAD`.
That is normal there: do not attach it to a branch again.

jj commits run no git hooks, and their `Change-Id` comes from jj's own setting `templates.commit_trailers`.
Before you propose a jj commit in `sciexp/orbifold`, run the hooks yourself:

```bash
prek run --files <paths>       # the files you changed
just comment-gate <change>     # a change that is committed
just prose-gate <change>
```

In a clone that also has a remote named `upstream` or `rad`, jj's `trunk()` can mean the `main` of that remote.
Set it to this repository's own:

```bash
jj config set --repo 'revset-aliases."trunk()"' main@origin
```

## A second working tree

Nix finds the root of a flake through git, so every further working tree must be a git worktree too:

```bash
jj workspace add <path>        # from a jj checkout
wt switch --create <branch>    # from a plain git clone
```

From version 0.46.0 on, jj makes such a workspace a git worktree by default where `git.colocate` is `true`, as `modules/home/development/jujutsu.nix` sets it.

## A checkout shared with others

Several people or agents can work in one jj checkout, each with changes of their own.

- **Check only your own files**, with `prek run --files <paths>`. `just lint` runs the hooks over the whole tree and rewrites the unfinished files of the others. Use it in a clone of your own, or when nobody else has edits that are not in a commit yet.
- **Take the lock for jj.** Run each jj command that changes the repository or records the working copy as `flock /tmp/vanixiets-jj.lock jj …`.
- **Run `just publish` and `just rebuild-join` without `flock`.** They take that lock themselves, and would wait for ever for one that you hold (`pkgs/by-name/vanixiets-publish/README.md`).
