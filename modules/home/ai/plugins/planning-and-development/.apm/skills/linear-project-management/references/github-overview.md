# GitHub overview

The result of a change is the archived OpenSpec change: a change directory that passed verification, with its proposal, design, specs, tasks and verification record.
The pull request, with its Nix CI checks (buildbot, for example) and its merge queue (Mergify, for example), is one realization of that result and not a second thing to track.

- Archive comes before the pull request, so the diff already holds the complete cycle.
- Done is bound to the archive, not to the merge; `openspec-linear-sync` carries that out.
- Documentation that the change produces is part of the same pull request, not a separate review.

`preferences-git-version-control` says when a pull request is wanted at all, and `nix-flake-pr-cycle` has the way from local checks to the merge.
