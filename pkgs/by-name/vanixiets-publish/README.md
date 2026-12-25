# vanixiets-publish

Two commands for publishing a jj change of this repository as a pull request from a shared jj checkout.

```bash
just publish <change> <bookmark> <title> [lead-file] [--hold] [--wait]
just publish --print-body <change> [lead-file]
just rebuild-join [--no-restack] <join>
```

The recipes run the apps as of `origin/main`, `nix run "git+file://$PWD?rev=$(git rev-parse origin/main)#publish" -- …` (and `#rebuild-join`), because `nix run .#publish` evaluates the flake from the shared working tree, where another session's half-written uncommitted file can break evaluation.
Run `jj git fetch` first when `origin/main` may be stale.

`publish` runs in the checkout, in this order:

1. It fetches, and when the change's parent is on `main` and `main@origin` has moved, it rebases the change onto `main@origin`; a branch already on the remote is never rebased.
2. It stops when a commit of the change beyond `main@origin` has a conflict.
3. It signs the commits in `main@origin..<change>` that are yours (`mine()`) and unsigned with `jj sign`, and stops if any stays unsigned; nothing is pushed unsigned.
   Signing rewrites those commits, so jj rebases their descendants in the join.
4. It resolves the change to one commit id, and stops when the title, the lead file or any commit message the pull request carries cites another GitHub repository's issue, pull request or discussion by number or link.
   It then runs the comment gate (`pkgs/by-name/comment-gate`, built from the same flake revision as the publish app) on each commit in `main@origin..<change>`, merge commits excepted, against its first parent, and stops with `COMMENT_GATE_BLOCKED <commit> <subject>` and the gate's blocking findings for each commit that has any, or with `COMMENT_GATE_FAILED` when the gate cannot finish, before anything is pushed.
   Commits already on the remote branch but not on `main` are judged too, because the pull request lands them; a merge commit is not, because its diff against its first parent repeats the commits it merges, which are judged themselves.
   So a published branch carrying an older blocked commit cannot be updated until that commit is fixed, since every commit not yet on `main` is judged again; the fix is a rewritten branch, which `publish` refuses as `NOT_FAST_FORWARD`, so publish the fixed commits under a new branch.
   Advisory findings and the gate's list of files it did not judge are printed under `comment gate advisory in <commit> <subject>:` and do not stop it.
   The prose gate (`pkgs/by-name/prose-gate`) runs on the same commits in the same way and stops with `PROSE_GATE_BLOCKED` or `PROSE_GATE_FAILED`; the findings of both gates are printed before the stop.
5. It pushes that commit id, never the change name, as `refs/heads/<bookmark>` with `git push`.
   It stops, with nothing pushed, when the change resolves to another commit by then (another session squashed into it), or when an existing remote branch is not an ancestor of the commit.
6. It opens the pull request against `main` when the branch has none, with a body generated from the commits: one commit gives its body, several give each subject as a `###` heading over its body, and each body is reflowed to one line per paragraph and list item, with code, tables and trailers kept and `Change-Id` dropped.
   The lead file, when given, is reflowed into the first paragraph.
   Commit bodies therefore stay wrapped at 72 columns.
7. It enqueues with `gh pr merge <PR> --auto --rebase --match-head-commit <sha>` and prints `PR=<number> <url>` and `ENQUEUED`; `--hold` opens the pull request without enqueueing, and `--wait` then polls once a minute until it is `MERGED` (exit 0), `CLOSED` (exit 1), or a required check (`gh pr checks --required`) has failed or been cancelled, when it prints `CHECK_FAILED <name> <url>` for each, disables auto-merge with `gh pr merge --disable-auto` so the queue does not take it later, and exits 1; skipped and neutral checks are not failures, and it gives up after three hours.

A stop prints its reason (`CONFLICT`, `SIGN_FAILED`, `FOREIGN_REFERENCE`, `COMMENT_GATE_BLOCKED`, `COMMENT_GATE_FAILED`, `PROSE_GATE_BLOCKED`, `PROSE_GATE_FAILED`, `CHANGED`, `NOT_FAST_FORWARD`, `PUSH_MISMATCH`, `CHECK_FAILED`) on standard error and exits 1.

`rebuild-join <join>` takes the join's change id and, under the lock, fetches and then:

1. It stops with `DIVERGENT <change id> <subject>`, rebasing nothing, when a change in `::<join> ~ ::main@origin` is divergent (the parked `mxptywwq` excepted).
2. It restacks every chain in the join onto the current main, `jj rebase -s 'roots((::<join> ~ ::main@origin) ~ <join>::) & mutable()' -d main@origin`, keeping change ids; a chain whose root is immutable, pushed to a remote branch but not yet on main, stays where it is and is printed as `skipped <change id> <subject>`.
   A chain whose parent is the current main publishes as main plus the change, so gitea-mq fast-forwards it without a batch build (`skipQueueIfUpToDate` in `modules/nixos/gitea-mq.nix`) and nixbot reuses main's evaluation; `publish` alone rebases only a change whose own parent is on main, so a multi-commit chain would otherwise keep its old base.
3. It rebases the join onto `heads(main@origin | (parents(<join>) ~ ::main@origin))`, so chains that landed drop out, and describes it `join N=<k>`, where k counts the parents not in `main@origin`.
4. It stops with `WORKING_COPY_MOVED` unless `@` keeps its change id and its parent is still the join.
5. It prints `join N=<k>`, then, when a commit in `::<join> ~ ::main@origin` is conflicted, `CONFLICT <change id> <subject>` for each on standard error and exits 1; nothing is undone, and each change's owner resolves its conflict.

`--no-restack` skips steps 1 and 2, leaving each chain on its base.
The restack rewrites other sessions' chains in a shared checkout, so announce it to them, and run it after each landing and before starting a new chain.

Both commands take the checkout's jj lock (flock(2) on `$VANIXIETS_JJ_LOCK`, `/tmp/vanixiets-jj.lock` by default, or `--lock <path>`) around their jj commands, so run them bare: wrapping them in `flock` on the same file deadlocks.
`publish` and `rebuild-join` also hold an exclusive publishing lock (`$VANIXIETS_PUBLISH_LOCK`, `/tmp/vanixiets-publish.lock` by default, or `--publish-lock <path>`), so two sessions' publishes and restacks run one after the other, the waiting one naming the holder's pid every 30 s; `--print-body` does not take it.
`rebuild-join` holds it for its whole run and `publish` until it has enqueued or held the pull request; `--wait` polls for the merge after releasing it, so a publish waiting for the queue does not hold up other sessions' publishes.

`publish` runs the comment gate and the prose gate itself, but does not evaluate the flake, run the other prek hooks or wait for the checks before enqueueing.
nixbot evaluates and builds every pull request, treefmt runs as a check, and `--auto` enqueues only once the required checks `nixbot/nix-eval`, `nixbot/nix-build` and `nixbot/effects` pass, so a failing change stops in the queue rather than on `main`.
Run `just comment-gate <change>` and `just prose-gate <change>` on each commit before publishing, and `prek run --files <paths>` on your own paths, when you want that feedback earlier.

`passthru.tests.self-test` (`checks.<system>.package-vanixiets-publish-test-self-test`) runs `test_publish.py`: the body and the reference scan against `fixtures/`, and both commands against a scratch jj checkout of a local remote with `fake_gh.py` as `gh` and the two gates the package wraps.
It then runs one test against each mutant of `publish.py` in `package.nix`, each with one property of the gates' place removed (every gate or the prose gate skipped, run after the push, run on the tip only, or a gate that cannot finish taken as passing), and fails unless that test fails on an assertion.
