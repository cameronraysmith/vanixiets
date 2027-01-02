# Work on a change

You have an idea for a setting or a program, and a clone of the repository.
This page goes from there to the proposal, and [How a change is checked and merged](how-a-change-is-checked-and-merged.md) from the proposal to `main`.

The commands below run in the folder that has `flake.nix`.
Anybody can do steps 1 to 3; the others need a Mac of ours and the right to push.

## From the edit to the proposal

1. **Begin from the newest `main`:**

   ```bash
   git fetch origin
   git switch -c <branch> origin/main
   ```

2. **Edit**, in the file that [Where a setting goes](where-a-setting-goes.md) names. Run `git add` on a new file, or Nix does not see it.
3. **Format and check:**

   ```bash
   nix fmt
   nix build .#darwinConfigurations.<hostname>.system --dry-run
   ```

   [Which check for which change](#which-check-for-which-change) says what else to run.
4. **Look at it on your own Mac.** `just activate --ask` shows which packages change, and switches after your yes. If it is not what you wanted, `sudo darwin-rebuild --rollback` goes back.
5. **Commit and propose it**, as in [Submit the change](../set-up/set-up-a-new-mac.md#submit-the-change). You need a key that signs your commits; the first step there makes it.

**The commit message becomes public** with the change, and so do your name and address in it.
No person has to approve the change, so read it once more before you push it.

## Which check for which change

| You changed | Run |
|---|---|
| a setting or a program | the build of a computer that takes it, as in step 3 |
| something that a check is about | that check: `nix build -L .#checks.<system>.<name>` |
| much, or the checks themselves | `just check-fast`, which builds all checks for your system |
| these pages | nothing here; the build service builds the book |

`just check-fast auto off x86_64-linux` builds the checks for Linux from a Mac, on magnetite.
You need not run everything: the build service does that for every proposal.

## Set up a new folder once

Run `direnv allow` in every new clone and in every further working tree.
This also installs the hooks that format each commit, look for secrets and read its text.

### A second working tree

Nix finds the files through git, so a further working tree has to be one that git knows:

```bash
wt switch --create <branch>    # in a git clone
jj workspace add <path>        # in a clone that is used with jj
```

## jj and git side by side

Many of our clones are used with [Jujutsu](https://jj-vcs.github.io/jj/), jj, and with git.
Git then shows a detached `HEAD`.
That is right there: do not attach it to a branch.

jj runs no hooks of git.
Run them yourself on the files that you changed:

```bash
prek run --files <paths>
```

## A folder that others use too

Several people or agents can work in one folder with jj, each on changes of their own.

- **Check only your own files**, with `prek run --files <paths>`. `just lint` rewrites the unfinished files of the others too.
- **Take turns with jj.** Run each command that changes the repository as `flock <lock> jj …`, with the one lock file on which those who work there have agreed.
