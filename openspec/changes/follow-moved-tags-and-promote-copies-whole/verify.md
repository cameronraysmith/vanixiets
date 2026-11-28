# Verification Report

> This file is produced by the `openspec-verify-change` skill after apply completes, to confirm that the
> implementation is consistent with the specs / design / tasks. Any failed check must be returned to its
> corresponding artifact for correction before re-running verify.

**Change**: `follow-moved-tags-and-promote-copies-whole` (CAM-144)
**Verified at**: `2026-11-28 16:30` UTC, against `uypowqkq` (`a0d69610`, the change's text), `ssnzllwv` (`90965c5e`, the handler's moved tags), `sxmmonmw` (`5c141b5b`, `ghq-sync`'s promote, `test-wrapper.nix`, the skill) and `sopwloxy` (`5fd858db`, the proposal's frontmatter), on `oswmqovt` (`add6813e`)
**Verifier**: `openspec-verify-change` (omp)

**Verdict**: FAIL.
On the hosts the writer carries out every promote with a `PATH` of git and coreutils alone, and the new promote calls `sed` and `awk`, which neither that `PATH` nor `ghq-sync`'s own runtime inputs hold: every promote through the writer prints `failed: <path>` and leaves the copy partial, where `main`'s promote completed (F7).
The moved-tag behaviour meets its requirements, and the promote meets its own in an environment that has `sed` and `awk`.

## Scope

The four commits' diffs; the change's proposal, design, tasks and two delta specs; the main spec's requirement "The writer accepts only constrained requests" at `add6813e`; `ghq-sync.sh`, its `package.nix`, the handler's `environment` and `TOOL_PATH`, and the writer's service definitions; the builder's logs `logs/cam-moved-tag-*`, `logs/cam-promote-*` and `logs/cam-tags-promote-magnetite-*`, read as claims.

## Method

On stibnite with git 2.56.0, in scratch repositories under `/tmp`; inside `/private/var/lib/ghq` only `git --no-lazy-fetch config --list` and `for-each-ref` of `github.com/kanidm/kanidm`.

- `ghq-sync` of `5c141b5b` and of `add6813e`, each prefixed with the store build's shebang, options and `PATH` line exactly as `writeShellApplication` emits them, run as the writer runs it (`PATH` of the handler's `TOOL_PATH`, git and coreutils) and with `/usr/bin` added: a tag on a commit no branch reaches; an upstream with git's default `uploadpack` settings and a tag deleted there; kanidm's shape, a fork as `origin` and a second remote `upstream` as the promisor, with the fork lacking and then holding upstream's objects; a copy a promote left with holes, for `fsck`; and copies of the promote with `kill -9` of its process group inserted before the refetch, the check and the fetch by id (`logs/cam144-verify-promote-20261128-111710.log`, script `logs/cam144-verify-promote.py`, kill copies `logs/cam144-verify-ghq-sync-kill-*.sh`; in the runs at `111629` and `111652` the kills reached only the parent shell, so their kill rows are void).
- The handler of `90965c5e` and of `add6813e`, store paths substituted and `GHQ_SYNC` pointing at the matching `ghq-sync`, over a socket pair with the change's fixtures: a deepened shallow clone with a lightweight tag moved within its history, an annotated tag re-made at the same commit, a tag deleted upstream and a new tag on a branch forked below; a full clone with a second, unforced refspec whose branch upstream force-pushed, and a moved tag; a promote request through the writer (`logs/cam144-verify-tags-20261128-111755.log`, script `logs/cam144-verify-tags.py`).
- `test_handler_history.py` against both handlers (`logs/cam144-verify-history-{new,main}-*.log`), and `checks.aarch64-darwin.package-ghq-shared-test-wrapper` built from `5fd858db` (`logs/cam144-verify-wrapper-build-*.log`; the first attempt used `--rebuild` on an unbuilt derivation and is void).

Read only: the builder's red logs and the magnetite timings.

## 1. Structural validation

`openspec validate follow-moved-tags-and-promote-copies-whole --strict`: valid.

## 2. Task completion

Tasks 1.1 to 4.1 are `- [x]`; 5.1, after the deploys, is open. Task 3.1's verification ran in the Nix sandbox, whose `PATH` holds `sed` and `awk`, so it cannot see F7.

## 3. Findings

### F7 (FAIL): every promote the writer carries out fails for want of `sed` and `awk`

`promote_inplace` and `promote_missing` call `sed` (`ghq-sync.sh:275`, `:277`, `:304`) and `awk` (`:308`); `main`'s `ghq-sync.sh` calls neither.
`ghq-sync`'s `package.nix` gives it `ghq`, `git`, `coreutils`, `jq` and `zoxide`, and `writeShellApplication` prepends them to the inherited `PATH`; the writer runs every command with `PATH` set to `TOOL_PATH`, git and coreutils (`ghq-writer-handler.py:249`), on darwin and NixOS alike.
Reproduction: a promote request through the handler of `90965c5e` on a blobless clone answers exit 0, `failed: <path>` and `ghq-sync-new: line 310: sed: command not found`, and leaves `remote.origin.promisor = true`; the same request through `main`'s handler answers `promoted to full: <path>` and unsets it. Run directly with the writer's `PATH`, the new promote fails on the tag shape too (one object still missing, settings as before); with `/usr/bin` on the `PATH` it promotes that copy whole.
On a host-shared tree `ghq-sync --full` is delegated to the writer, so every promote there fails, and the usage text's and skill's "if something stays missing it prints `failed: <path>`" tells the reader something stayed missing when nothing did.
The copy is left partial, unshallowed and with the all-branches refspec, which is safe, but a copy `main` promoted whole no longer can be: the change makes the promote worse than `main` on every host.
The wrapper check, task 3.1's evidence and the magnetite build all run in the Nix sandbox, where `stdenv` puts `sed` and `awk` on the `PATH`, so none can see it.
Smallest remedy: add `gnused` and `gawk` to `ghq-sync`'s `runtimeInputs` (or write those four commands with bash and coreutils), and run the promote case under the writer's `PATH`, for one through the handler's `promote` request.

## 4. Requirements

| Requirement | Evidence | Result |
|---|---|---|
| The writer accepts only constrained requests (modified) | its first and third sentences and all four scenarios are the main spec's, word for word; the second sentence moved to the next requirement, the fourth, fifth and seventh to the tag and hydrate requirements, each changed only from `It` to `The writer` or `the writer`; "It SHALL NOT force a local tag that moved upstream" is the one sentence dropped, which this change reverses on purpose | PASS |
| The writer refuses targets, revisions and paths outside its grammar | the main spec's sentence; `test_handler.py`'s refused classes unchanged | PASS |
| The writer fetches every tag a request asks for | the main spec's two sentences; in the deepened shallow clone every boundary present before stayed and `master`'s depth stayed 21 with both handlers | PASS |
| The writer moves a tag upstream moved and keeps one upstream deleted | `shallow_tags` fetches `+<tag>:<tag>` (`:527`) and full clones run `git fetch --tags --force` (`:932`, `:953`); `moved_tags` (`:540`) compares peeled commits before and after. The shallow clone's moved `v-in` moved, its line naming both commits; `main` rejected it and the request exited 1. The deleted `v-gone` stayed. No line for a tag that did not move. The full clone's moved `v-full` moved with its line. A new tag on a branch forked below the clone's floor arrived at depth 1 as a boundary on its own commit, as with `main`, hiding nothing held. The promote's moved tag: see F7 | PASS for `get`; FAIL for `ghq-sync --full` through the writer (F7) |
| A hydrate fetches only what the revision's tree lacks | the main spec's sentence; no code changed | PASS |
| A promoted clone holds every object its refs reach | with `sed` and `awk` present: the tag shape, a default-config upstream whose tag was deleted (the fetch by id succeeded although the commit was unreachable there; GitHub's limits on fetching by id were not tried), and kanidm's shape with the fork holding upstream's objects end with nothing missing by `rev-list --objects --all --missing=print`, no `--not`; the fork lacking them, and an unreachable upstream, end `failed:` with the settings as before. Through the writer every promote fails (F7) | FAIL (F7) |
| A reference repository's tags name what upstream's tags name (behavioral) | as the interface requirement | PASS for refreshes; FAIL for promotes through the writer (F7) |
| A promoted reference repository reads every revision its refs name (behavioral) | as above | FAIL (F7) |

### The promote's other paths

- `--not <refetched refs>` hides nothing: after each successful promote the walk of `--all` with no `--not` lists nothing missing.
- On failure the settings touched, against `.git/config` before: `remote.origin.fetch` is replaced by the all-branches refspec and the copy is unshallowed (both before the refetch, as `main` does); `remote.origin.partialclonefilter` is unset and set back to its value; `remote.origin.promisor` and `extensions.partialclone` are not touched; another remote's settings are not touched. No setting is ever added.
- Killed before the refetch, before the check or before the fetch by id: `remote.origin.partialclonefilter` is gone, `remote.origin.promisor` stays `true`, and 2, 0 or 1 objects are missing: a partial copy without its filter, never a full one with holes; `main`'s promote unset the filter at the same point. A rerun promotes it.
- Kanidm's shape: with the fork holding upstream's objects the promote prints `promoted to full:` and nothing is missing, but `extensions.partialclone = upstream` and `remote.upstream.promisor = true` stay, so git still treats the copy as a partial clone of `upstream` (W21).

## 5. `fsck`

A copy whose branches were refetched and whose `remote.origin.promisor` is still `true` reports one object missing to `rev-list --missing=print` and passes `git --no-lazy-fetch fsck --connectivity-only` (exit 0); with the promisor setting unset, with or without `extensions.partialclone`, `fsck` exits 2. `fsck` accepts what is missing below a promisor pack only while a promisor remote is configured. No test in this change asserts wholeness with `fsck`: the wrapper's `whole` counts `rev-list --missing=print` lines and reads `t-side:g` with lazy fetching off.

## 6. Coherence

- Proposal, design and tasks describe the code; the skill's and usage text's account of the promote is true only where `sed` and `awk` are on the `PATH` (F7).
- W21: a promote of a copy whose promisor is a second remote (kanidm's `upstream`) makes every object present and prints `promoted to full:`, yet leaves `extensions.partialclone` and that remote's `promisor`, so the copy stays a partial clone by its configuration; the requirement asks only that every object be present. Remedy: say so in the skill, or remove those settings too once nothing is missing.
- W22: `git fetch --tags --force` forces every refspec of the fetch, not only tags: a full clone with a second, unforced refspec (`refs/heads/topic:refs/topic-kept`) whose branch upstream force-pushed had that ref forced by the new handler and kept by `main`'s; both requests exited 1, an earlier fetch of the update rejecting it. ghq's clones carry only the forced default refspec; a copy configured by hand could lose a ref it kept. Remedy: fetch `+refs/tags/*:refs/tags/*` instead of `--tags --force`.
- W23: an annotated tag re-made at the same commit moves to the new tag object with no line, since the line compares commits; the requirement speaks of commits, so this is consistent, but a reader is not told.

## 7. Tests and sizes

- `test_handler_history.py` passes against `90965c5e` (27.0 s) and fails against `add6813e` on "a full clone must walk no history" and "a full clone's update must move a tag upstream moved and say so"; the builder's red logs show the request and wrapper cases failing on `main` as the tasks say.
- `checks.aarch64-darwin.package-ghq-shared-test-wrapper` built from `5fd858db` passes, every promote case among them, in the sandbox (F7).
- `test_handler.py` changes one case in place, the moved-tag assertion inverted, and adds none; the request check ran 49.8 s on magnetite against 49.5 s before (builder's log).

## 8. What remains

- F7's remedy and a promote case under the writer's `PATH`.
- Task 5.1 after the deploys.

---

## 9. Verification of the promote through the writer and `bin/ghq` built as a shell application, 2026-11-28

**Verified at**: `2026-11-28 17:45` UTC, against `ulxmromt` (`7c76344f`, `ghq-sync`'s runtime inputs, `ghq-sync.sh`, the handler and the wrapper, boundary and history cases), `mtpotvqy` (`2316d881`, design D6 and its updates, proposal, interface delta, tasks, usage text, skill) and `vsqzlrvl` (`cf259f2b`, `bin/ghq` as a `writeShellApplication`).
Only what these three commits change is checked; §1 to §8 are not repeated.

**Verdict**: PASS WITH WARNINGS.
F7 is closed: the promote runs through the writer and with an empty `PATH`. W21, W22 and W23 are closed. `bin/ghq` behaves as `main`'s in every invocation compared. One warning: the walk up from a target to its repository still loops for ever if `dirname` ever fails (W24).

### Method

`ghq-sync` and `ghq-shared` built from `cf259f2b`, and `ghq-shared` from `main` (`5422b9fb`), on stibnite (`logs/cam144-r2-build-*.log`); scratch repositories under `/tmp`, nothing inside `/private/var/lib/ghq`.

- §3's tag-shape promote, unchanged, with the built `ghq-sync` and `PATH` exactly the writer's (git and coreutils); kanidm's shape with the fork lacking and then holding upstream's objects, the second remote now also carrying a filter; then, on the promoted copy, a fetch from that remote of a new upstream commit and a `ghq-sync -u` (`logs/cam144-r2-promote-*.log`, script `logs/cam144-r2-promote.py` with `logs/cam144-r2-promote-helpers.py`).
- §3's moved-tag script against the two built handlers, printing every `tag …` line (`logs/cam144-r2-tags-*.log`, script `logs/cam144-r2-tags.py`).
- The built `bin/ghq` of `cf259f2b` against `main`'s, each pointed at a scratch shared root, a fake `ghq` and a fake client, over 36 invocations; the built `bin/ghq` and `ghq-sync` with an empty `PATH` (`logs/cam144-r2-ghq-*.log`, script `logs/cam144-r2-ghq.sh`).
- The history and boundary scripts of `cf259f2b` against the built handler, and `checks.aarch64-darwin.package-ghq-shared-test-wrapper` built from `cf259f2b` (`logs/cam144-r2-suite-*.log`, `logs/cam144-r2-wrapper-build-*.log`).

Read only: the builder's red logs (`logs/cam144-r1-red-*`, `logs/ghq-bin-dirname-red-*`) and magnetite timings.

### F7 and the class of undeclared programs

- §3's reproduction, unchanged, now prints `promoted to full: <path>` with the writer's `PATH`, nothing missing and the promisor settings removed; the same script against `sxmmonmw`'s `ghq-sync` still fails with `sed: command not found`. A promote request through the built handler answers `promoted to full:` and unsets `remote.origin.promisor`.
- Every external program `ghq-sync.sh` runs is `git`, `ghq`, `jq`, `zoxide`, `sed`, `awk` or a coreutils program (`cut`, `realpath`, `cat`, `head`, `wc`, `dirname`, `stat`), all in its `runtimeInputs` now; `bin/ghq` runs `git`, `ghq`, `realpath`, `rm` and `dirname`, all in its own; the client it runs has its interpreter by absolute path. `gh` stays undeclared and is reached only by `--audit`, which the writer cannot run: its request grammar builds `get`, `deepen`, `promote` and `hydrate` alone, and `--audit` without `gh` says so and exits 0.
- With an empty `PATH`: the built `bin/ghq` answers `get .` from a repository's subdirectory on a shared root and `root` on another root; the built `ghq-sync` answers `--help`, deepens and promotes a scratch clone, and refuses `--audit` with its message; each exits 0.

### `bin/ghq`

- The 36 invocations, on a shared root and another root, from the work directory, a repository and its subdirectory: no arguments, `--help`, `-v`, `list`, `list -p`, `root`, `get` of a full name, `get -u`, `get -u --tags` of `owner/repo`, a bare name, a path outside the root, a path inside, `create`, `rm`, `migrate`, `look`, `get .` and `get -u .`: each gives the same output and exit status from the built `bin/ghq` of `cf259f2b` as from `main`'s.
- No `@<name>@` is left in the installed `bin/ghq` (`rg '@[a-zA-Z]+@'` finds nothing); the client's path is substituted; `shared_root` is written by `lib.escapeShellArg`, which leaves `/var/lib/ghq` bare and would quote a root with spaces.
- W24: the walk from a target up to its repository (`ghq.sh`, the `while` in `normalize`) runs inside a command substitution, where `errexit` does not apply, so a `dirname` that fails leaves `dir` empty and the loop never ends: the builder's red run of the empty-`PATH` case printed `dirname: command not found` 180,274 times until killed. With `coreutils` in `runtimeInputs` that cannot happen now, but a future regression would hang the wrapper check rather than fail it. The script, not the case, should bound it: stop when `dirname` fails or returns the path unchanged (`next=$(dirname -- "$dir") && [ "$next" != "$dir" ] || refuse …`), which also protects a caller, where an iteration bound in the case would protect only the check.

### The warnings of §6

| Warning | Now | Evidence |
|---|---|---|
| W21, another remote's promisor settings | Closed: on kanidm's shape, with the fork holding upstream's objects, the promote removes `remote.upstream.promisor`, `remote.upstream.partialclonefilter` and `extensions.partialclone` (`ghq-sync.sh:332-333`) and prints `promoted to full:`; a later fetch from `upstream` brings a new commit's blob, nothing is missing, and a later `ghq-sync -u` exits 0. With the fork lacking them it prints `failed:` and `.git/config` is byte for byte as before | promote log |
| W22, `--force` | Closed: a full clone's tag fetch is `git fetch origin +refs/tags/*:refs/tags/*` (`ghq-writer-handler.py:939`, `:960`); the full clone's hand-added unforced `refs/topic-kept` keeps its commit, as with `main`, and the history script's new case asserts it | tags log; history script |
| W23, an annotated tag re-made | Closed: `tag re-made upstream: <path> v-ann (<old object> -> <new object>, at <commit>)` (`:551`, and `ghq-sync.sh:313` for the promote); the lightweight tag that did not move printed nothing | tags log |

### Specs and tests

- The promote requirement is split: "A promoted clone holds every object its refs reach" keeps the wholeness and adds that the promote needs no program but git, coreutils and `ghq-sync`'s runtime inputs; "A promote removes the partial-clone settings only from a whole clone" holds the removal and the failure. Each sentence matches the code as run above; the tag requirement names the re-made line and the forcing of tags alone, with the unforced-refspec scenario. `openspec validate --strict` passes.
- The builder's red logs: the boundary script's promote through the writer fails against `sxmmonmw` with `sed: command not found`; the history script fails on "a full clone's tag fetch must force no ref but tags" and on the re-made line; the wrapper's promote cases fail under the writer's `TOOL_PATH`.
- Run here against the built handler: the history script passes (26.8 s), the boundary script passes (9.9 s), and the wrapper check built from `cf259f2b` passes, "a promote removes another remote's promisor settings once nothing is missing" among its cases.
- No commit of the three touches `test_handler.py`; the request check ran 49.8 and 49.7 s on magnetite (builder's logs).

### What remains

- W24, a bound on the walk in `ghq.sh`.
- Task 5.1 after the deploys.
