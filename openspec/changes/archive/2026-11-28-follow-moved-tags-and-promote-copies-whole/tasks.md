Group 1 is this change's text; groups 2 and 3 are one commit each, the cases first shown failing against `trunk()` and recorded under `logs/`; group 4 is the builds; group 5 follows the deploys. The handler's cases build as `checks.<system>.package-ghq-shared-test-handler` and `-handler-history`, the promote's as `checks.<system>.package-ghq-shared-test-wrapper`; the request-half check gains no case.

## 1. The change's text

- [x] 1.1 Proposal, design, tasks and the two delta specs; the requirement that forbade forcing a tag is modified and split so each part passes the length limit (D5). — verify: `openspec validate follow-moved-tags-and-promote-copies-whole --strict` (command). Done.

## 2. A tag upstream moved moves, and the answer says so

- [x] 2.1 `shallow_tags` fetches `+<tag>:<tag>`; an update of a full clone, and a `get` with tags of one, runs `git fetch --tags --force origin`; a `get` that fetches tags lists the clone's tags before and after and adds `tag moved upstream: <path> <tag> (<old commit> -> <new commit>)` for each that moved (D1, D2). — verify: `test_handler.py`'s moved-tag case, inverted in place, fails against `trunk()` (exit 1, the tag rejected) in `logs/cam-moved-tag-red-request-20261128-110334.log` and passes in `logs/cam-moved-tag-green-request-20261128-110423.log` (48.5 s); `test_handler_history.py`'s full-clone update case with a moved tag fails against `trunk()` in `logs/cam-moved-tag-red-history-20261128-110551.log` and passes in `logs/cam-moved-tag-green-history-20261128-110618.log` (28.8 s) (build). Done.

## 3. A promoted copy holds every object its refs reach

- [x] 3.1 `ghq-sync --full` refetches upstream's branches and, forced, the tags the clone has that upstream still has; names each tag that moved; walks what the refetch did not name with `rev-list --objects --missing=print`, fetches anything missing by id and checks again; removes the promisor settings only when nothing is missing, else prints `failed: <path>` and sets the filter back (D2, D3, D4). — verify: the wrapper cases (a tag no branch reaches, a promoted copy with that hole, a moved and a deleted tag with the deleted tag's blob fetched by id, a deleted tag whose objects upstream pruned, an unreachable upstream) fail against `trunk()`'s promote on every case but the last in `logs/cam-promote-whole-red-wrapper-20261128-110300.log` and pass in `logs/cam-promote-whole-green-wrapper-20261128-110301.log` (build). Done.
- [x] 3.2 Measure the check before choosing it (D3). — verify: `logs/cam-promote-check-timing-20261128-105353.log`: the whole walk 181.5 s on the blobless `nixpkgs` copy; the walk of the refs the refetch did not name 1.2 s there, 0.8 s on `kanidm`, under 0.1 s on `buildbot-nix` (command). Done.

## 4. Builds

- [x] 4.1 Build the changed ghq checks on magnetite with `nix-build-locked`; the request-half check must not grow. — verify: `logs/cam-tags-promote-magnetite-20261128-110926.log` (build). Done: wrapper 4.4 s, request 49.8 s (49.5 s before this change), history 24.7 s, boundary 10.4 s, acl 2.9 s, the two evaluation tests 2.2 and 3.1 s.

## 6. What the verification found

The verification in `verify.md` found the promote failing through the writer and three gaps; the commit after it closes them, its cases failing against `sxmmonmw`'s handler and `ghq-sync.sh` first.

- [x] 6.1 `ghq-sync` declares `gnused` and `gawk` in its `runtimeInputs`, the programs the promote calls that it did not declare (D6). — verify: the boundary script's promote through the writer, under the writer's own `TOOL_PATH`, answers `failed:` with `sed: command not found` against `sxmmonmw` in `logs/cam144-r1-red-boundary-20261128-112516.log` and `promoted to full:` with nothing missing in `logs/cam144-r1-green-boundary-20261128-112935.log`; the wrapper's promotes, with `PATH` set to git and coreutils alone, fail eleven assertions against `sxmmonmw` in `logs/cam144-r1-red-wrapper-20261128-112933.log` and pass in `logs/cam144-r1-green-wrapper-20261128-112922.log` (build). Done.
- [x] 6.2 A full copy's tag fetch is `+refs/tags/*:refs/tags/*`, forcing no other refspec (D1). — verify: case "The tag fetch of a full clone's update forces tags alone" fails against `sxmmonmw` in `logs/cam144-r1-red-history-20261128-112535.log` and passes in `logs/cam144-r1-green-history-20261128-112601.log` (build). Done.
- [x] 6.3 An annotated tag re-made at the same commit is named with both tag objects (D2). — verify: the full-clone update case's `a-full`, in the same logs (build). Done.
- [x] 6.4 Once nothing is missing the promote removes every remote's promisor settings and `extensions.partialclone` (D4). — verify: the wrapper case "a promote removes another remote's promisor settings once nothing is missing", in the wrapper logs of 6.1 (build). Done.
- [x] 6.5 Build the changed ghq checks on magnetite. — verify: `logs/cam144-r1-magnetite-20261128-113043.log` (build). Done: wrapper 4.7 s, boundary 11.2 s, history 25.0 s, request 49.8 s, acl 2.6 s, the two evaluation tests 2.2 and 2.1 s.

## 5. After the deploys

- [x] 5.1 On stibnite, `ghq-sync --full github.com/schpet/linear-cli` prints `promoted to full:`, and `git --no-lazy-fetch rev-list --objects --all --missing=print` in it lists nothing missing; `ghq-sync -u --tags github.com/can1357/oh-my-pi` exits 0 and names `v19.0.0` if it still differs. — verify: the commands' output (command). Done on 2026-11-28, stibnite running main with this change: the promote printed `promoted to full:`, `github.com/schpet/linear-cli` lists nothing missing, holds the three blobs of `v0.5.4`'s commit that were missing and has no promisor settings; `ghq-sync -u --tags github.com/can1357/oh-my-pi` exited 0, the writer logging `exit status=0` where the same request had failed on `v19.0.0`, and no tag line, since `v19.0.0` no longer differed from upstream's (`logs/cam144-close-stibnite-20261128-174152.log`).
