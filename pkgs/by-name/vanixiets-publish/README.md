# vanixiets-publish

Two commands for publishing a jj change of this repository as a pull request from a shared jj checkout.

```bash
just publish <change> <bookmark> <title> [lead-file] [--hold] [--wait]
just publish --print-body <change> [lead-file]
just rebuild-join [--no-restack] <join>
```

The recipes run the apps as of `origin/main`, `nix run ".?rev=$(git rev-parse origin/main)#publish" -- …` (and `#rebuild-join`), because `nix run .#publish` evaluates the flake from the shared working tree, where another session's half-written uncommitted file can break evaluation.
Run `jj git fetch` first when `origin/main` may be stale.

`publish` refuses with `LANDS_IN_ORBIFOLD` where `origin` is `cameronraysmith/vanixiets` or `sciexp/vanixiets`: that repository is written from `sciexp/orbifold`, so a change is made below `platform/vanixiets` there and proposed with `just commits propose`.
`--print-body` and `rebuild-join` work as before.

With another `origin`, `publish` runs in the checkout, in this order:

1. It fetches, and when the change's parent is on `main` and `main@origin` has moved, it rebases the change onto `main@origin`; a branch already on the remote is never rebased.
2. It stops when a commit of the change beyond `main@origin` has a conflict.
3. It signs the commits in `main@origin..<change>` that are yours (`mine()`) and unsigned with `jj sign`, and stops if any stays unsigned; nothing is pushed unsigned.
   Signing rewrites those commits, so jj rebases their descendants in the join.
4. It resolves the change to one commit id, and scans with gitleaks what the push and the pull request would make public.
   That is the message and the added lines of every commit in `main@origin..<change>`, and the title, the branch name and the generated body.
   Because every commit is scanned, a secret that a later commit removes is found too.
   A merge commit is compared with its first parent.
   It stops with `SECRET_FOUND <commit> <path>:<line>: <rule>`, never the secret, or with `SECRET_SCAN_FAILED` when gitleaks is missing, fails, writes an error line or skips a file, or when the commits scanned are not the ones git would push.
   No flag skips it: a false finding is allowed by `gitleaks:allow` on its line or by the `.gitleaks.toml` of the published commit, as described under `scan-staged-secrets` below, which has the same scanner.
   When a commit it carries changes `.gitleaks.toml`, the pull request's body starts with a line that says so, also in a pull request that is already open.
   The scan does not search file names or author names, and does not unpack archives.
   It then stops when the title, the lead file or any commit message the pull request carries cites another GitHub repository's issue, pull request or discussion by number or link.
   It then runs the comment gate (`pkgs/by-name/comment-gate`, built from the same flake revision as the publish app) on each commit in `main@origin..<change>`, merge commits excepted, against the commit's first parent.
   Before anything is pushed, it stops with `COMMENT_GATE_BLOCKED <commit> <subject>` and the gate's blocking findings for each commit that has any, or with `COMMENT_GATE_FAILED` when the gate cannot finish.
   Commits already on the remote branch but not on `main` are judged too, because the pull request lands them; a merge commit is not, because its diff against its first parent repeats the commits it merges, which are judged themselves.
   So a published branch carrying an older blocked commit cannot be updated until that commit is fixed, since every commit not yet on `main` is judged again.
   The fix is a rewritten branch, which `publish` refuses as `NOT_FAST_FORWARD`, so publish the fixed commits under a new branch.
   Advisory findings and the gate's list of files it did not judge are printed under `comment gate advisory in <commit> <subject>:` and do not stop it.
   The prose gate (`pkgs/by-name/prose-gate`) runs on the same commits in the same way and stops with `PROSE_GATE_BLOCKED` or `PROSE_GATE_FAILED`; the findings of both gates are printed before the stop.
5. It pushes that commit id, never the change name, as `refs/heads/<bookmark>` with `git push`.
   It stops, with nothing pushed, when the change resolves to another commit by then (another session squashed into it), or when an existing remote branch is not an ancestor of the commit.
6. It opens the pull request against `main` when the branch has none, with a body generated from the commits.
   One commit gives its body, and several give each subject as a `###` heading over its body.
   Each body is reflowed to one line per paragraph and list item, with code, tables and trailers kept and `Change-Id` dropped.
   The lead file, when given, is reflowed into the first paragraph.
   Commit bodies therefore stay wrapped at 72 columns.
7. It enqueues with `gh pr merge <PR> --auto --rebase --match-head-commit <sha>` and prints `PR=<number> <url>` and `ENQUEUED`; `--hold` opens the pull request without enqueueing.
   After enqueueing, `--wait` polls once a minute until the pull request is `MERGED` (exit 0) or `CLOSED` (exit 1), or until a required check (`gh pr checks --required`) has failed or been cancelled.
   In that last case it prints `CHECK_FAILED <name> <url>` for each such check, disables auto-merge with `gh pr merge --disable-auto` so the queue does not take the pull request later, and exits 1.
   Skipped and neutral checks are not failures, and `--wait` gives up after three hours.

A stop prints its reason (`LANDS_IN_ORBIFOLD`, `CHANGE_UNRESOLVED`, `CONFLICT`, `SIGN_FAILED`, `SECRET_FOUND`, `SECRET_SCAN_FAILED`, `FOREIGN_REFERENCE`, `COMMENT_GATE_BLOCKED`, `COMMENT_GATE_FAILED`, `PROSE_GATE_BLOCKED`, `PROSE_GATE_FAILED`, `CHANGED`, `NOT_FAST_FORWARD`, `PUSH_MISMATCH`, and with `--wait` `CLOSED`, `CHECK_FAILED`, `NOT_MERGED`) on standard error and exits 1.

`rebuild-join <join>` takes the join's change id and, under the lock, fetches and then:

1. It stops with `DIVERGENT <change id> <subject>`, rebasing nothing, when a change in `::<join> ~ ::main@origin` is divergent (`mxptywwq` excepted, see below).
2. It restacks every chain in the join onto the current main, `jj rebase -s 'roots((::<join> ~ ::main@origin) ~ <join>::) & mutable()' -d main@origin`, keeping change ids; a chain whose root is immutable, pushed to a remote branch but not yet on main, stays where it is and is printed as `skipped <change id> <subject>`.
   A chain whose parent is the current main publishes as main plus the change, so gitea-mq fast-forwards it without a batch build (`skipQueueIfUpToDate` in `modules/nixos/gitea-mq.nix`) and nixbot reuses main's evaluation.
   `publish` alone rebases only a change whose own parent is on main, so without this restack a multi-commit chain would keep its old base.
3. It rebases the join onto `heads(main@origin | (parents(<join>) ~ ::main@origin))`, so chains that landed drop out, and describes it `join N=<k>`, where k counts the parents not in `main@origin`.
4. It stops with `WORKING_COPY_MOVED` unless `@` keeps its change id and its parent is still the join.
5. It prints `join N=<k>`, then, when a commit in `::<join> ~ ::main@origin` is conflicted, `CONFLICT <change id> <subject>` for each on standard error and exits 1; nothing is undone, and each change's owner resolves its conflict.

`--no-restack` skips steps 1 and 2, leaving each chain on its base.
The restack rewrites other sessions' chains in a shared checkout, so announce it to them, and run it after each landing and before starting a new chain.

The change id `mxptywwq` is divergent, and is left so.
"chore: ignore python bytecode", which is on `main`, shares it with "feat(skills): repair harborize contracts and encode evaluation decisions" on the branch `fm/vx-harborize-rung0`.
That branch is parked, not abandoned (§Parked in `openspec/changes/validate-harborize-instrument/proposal.md`), so neither report the divergence nor repair it.

Both commands take the checkout's jj lock (flock(2) on `$VANIXIETS_JJ_LOCK`, `/tmp/vanixiets-jj.lock` by default, or `--lock <path>`) around their jj commands, so run them bare: wrapping them in `flock` on the same file deadlocks.
`publish` and `rebuild-join` also hold an exclusive publishing lock (`$VANIXIETS_PUBLISH_LOCK`, `/tmp/vanixiets-publish.lock` by default, or `--publish-lock <path>`), so two sessions' publishes and restacks run one after the other, the waiting one naming the holder's pid every 30 s; `--print-body` does not take it.
`rebuild-join` holds it for its whole run and `publish` until it has enqueued or held the pull request; `--wait` polls for the merge after releasing it, so a publish waiting for the queue does not hold up other sessions' publishes.

`publish` runs the secret scan, the comment gate and the prose gate itself, but does not evaluate the flake, run the other prek hooks or wait for the checks before enqueueing.
nixbot evaluates and builds every pull request, treefmt runs as a check, and `--auto` enqueues only once the required checks `nixbot/nix-eval`, `nixbot/nix-build` and `nixbot/effects` pass, so a failing change stops in the queue rather than on `main`.
Run `just comment-gate <change>` and `just prose-gate <change>` on each commit before publishing, and `prek run --files <paths>` on your own paths, when you want that feedback earlier.

The package also holds `scan-staged-secrets`, the prek hook `gitleaks` (`modules/formatting.nix`).
It scans the lines the index adds to `HEAD` with gitleaks and the staged `.gitleaks.toml`, prints `SECRET_FOUND <path>:<line>: <rule>` without the secret, and fails with `SECRET_SCAN_FAILED` when the scan did not finish.
gitleaks' own `git --staged` mode stops at the first warning git writes to standard error, such as one about a pattern in `.gitattributes`, and then reports no leaks with exit status 0.
So `secret_scan.py` reads git's diff itself and gives gitleaks plain files, each ending in a planted token.
A missing token fails the scan, whether gitleaks skipped the file or the configuration silences the token's rule, unless `.gitleaks.toml` or gitleaks' defaults allow the file's path; such a file is named.
A path pattern beginning with `^` allows nothing, because the scan puts a directory before each path.

gitleaks' defaults allow lock files, images and some others by their names.
The hook reads the added lines of such a file once more without its name, unless `.gitleaks.toml` itself allows the path.

A false finding is allowed by `gitleaks:allow` on its line or by an entry in `.gitleaks.toml`.
`.gitleaksignore` does not count here, on purpose, unlike in the flake's `gitleaks` check: a renamed file adds all its lines, so an old finding listed only there is reported again, and the remedy is the mark on its line.
`secret_scan.py --tree <directory>` is that check's scan (`modules/checks/security.nix`): every file of the directory, with its `.gitleaks.toml` and, there only, the `path:rule:line` entries of its `.gitleaksignore`.
A binary file is scanned as text and may be refused for a pattern in its bytes, and the remedy is an allowed path in `.gitleaks.toml`.

`passthru.tests.self-test` (`checks.<system>.package-vanixiets-publish-test-self-test`) runs `test_publish.py`: the body and the reference scan against `fixtures/`, and both commands against a scratch jj checkout of a local remote with `fake_gh.py` as `gh` and the two gates the package wraps, and the hook against a scratch git repository.
It then runs one test against each mutant of `publish.py` or `secret_scan.py` in `package.nix`, and fails unless that test fails on an assertion.
Each mutant has one property removed (a gate skipped, run after the push, or taken as passing when it cannot finish; a scan that a git warning cuts short).
