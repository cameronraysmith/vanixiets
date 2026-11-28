## Context

The writer fetches tags in two places: `shallow_tags` fetches, for a `get` with tags of a shallow copy, the tags it lacks or holds at another object with `ref:ref` refspecs, and an update of a full copy, or a `get` with tags of one, runs `git fetch --tags origin`. Both reject a tag upstream moved and exit 1, which fails the request (reproduced in `logs/cam-moved-tag-repro-20261128-105608.log`); `ghq get -u`'s own `git pull` and a deepen only auto-follow tags, which never overwrites one, and do not fail.
`ghq-sync --full` sets an all-branches refspec, fetches (unshallowing a shallow copy), unsets the filter, runs `git fetch --refetch origin`, and unsets the promisor settings; the refetch covers what upstream's branches reach, not a commit only a tag or another ref reaches.

## Decisions

### D1: A tag upstream moved moves

- **Choice**: every tag fetch the writer issues forces tags: `+refs/tags/<tag>:refs/tags/<tag>` in `shallow_tags` and in the promote's refetch, `+refs/tags/*:refs/tags/*` for a full copy. No other refspec is forced: `--tags --force` would also force a refspec a copy carries unforced, such as one configured by hand. A tag upstream deleted stays: nothing prunes tags.
- **Rationale**: the copies exist to show what upstream has. A tag kept at its old commit answers wrongly what the tag names, and it fails every update of a full copy while it differs. git's default protects tags a person made in a working clone; nobody makes tags in these copies, which only the writer changes. This reverses the decision, taken when the tree was first shared, to mirror git's default.
- **Alternatives considered**: keeping git's default and reporting the rejection (the copy stays wrong and the request still fails); pruning deleted tags (`--prune-tags`), which would remove tags readers may rely on and which upstream deleting a tag does not require.

### D2: Saying which tag moved, and from what to what

- **Choice**: the writer, and `ghq-sync --full`, list the clone's tags with the commit each names before the fetch and after it, and print `tag moved upstream: <path> <tag> (<old commit> -> <new commit>)` on standard error for each tag that names another commit, or `tag re-made upstream: <path> <tag> (<old object> -> <new object>, at <commit>)` for an annotated tag re-made at the same commit, so a tag object that changed is never silent. The promote refetches only the tags the clone has that upstream still has, so it creates no tag.
- **Rationale**: git's own line for a forced tag is ` t [tag update] v1 -> v1`, which names neither commit; two `for-each-ref` listings name both without keeping anything between requests. The old target stays in the object store until git's own gc expires it.
- **Alternatives considered**: `git fetch --porcelain` (its output replaces the lines readers already see for every other ref); `--tags --force` in the promote (it creates every upstream tag the clone lacks).

### D3: The promote's closing check, and its cost

- **Choice**: after the refetch, `git --no-lazy-fetch rev-list --objects --missing=print --all --not <the refetched refs>` lists what any other ref reaches that the clone lacks: a remote-tracking ref upstream deleted, another remote's refs, a tag upstream deleted. Anything it lists is fetched by id from `origin` and the check runs again; the promisor settings are removed only when it lists nothing.
- **Rationale**: the refetch's pack holds everything the refs it names reach, so the check walks only the rest. Measured read-only on stibnite on 2026-11-28 (`logs/cam-promote-check-timing-20261128-105353.log`): walking every object of every ref (`rev-list --objects --all --missing=print`) took 181.5 s on the blobless `nixpkgs` copy, the largest in the tree; the walk of the refs the refetch did not name took 1.2 s there, 0.8 s on `kanidm` and under 0.1 s on `buildbot-nix`. `fsck --connectivity-only --no-dangling` took 0.1 to 0.5 s on mid-sized promoted copies but proves nothing there: it accepts objects missing below a promisor pack, and it reported `kanidm` clean while 53,751 objects its `refs/remotes/upstream/*` reach are missing.
- **Alternatives considered**: the whole walk (three minutes on a nixpkgs-sized copy, on top of the refetch); `fsck` (cheap, but blind to the holes this change closes); more refspecs for other remotes and by-id refs (the check covers them without knowing their names).

### D4: A promote that cannot make the copy whole

- **Choice**: once the check passes it removes every remote's `promisor` and `partialclonefilter` and `extensions.partialclone`; otherwise it prints `failed: <path>` and leaves the promisor settings as it found them: `remote.origin.promisor` is removed only after the check passes, and the filter, which the refetch needs unset, is set back to the value it had. It never sets a promisor setting a copy did not have, so a copy promoted before with a hole stays as it was found. The exit status is `ghq-sync --full`'s for any failed promote.
- **Rationale**: a partial copy with a hole can still fetch what it lacks; a full copy with a hole cannot. Restoring the filter keeps a later update's history fetch working (the requirement `The history fetch keeps the clone's partial-clone filter`). A copy whose partial-clone source is another remote, as `kanidm`'s `upstream`, would otherwise print `promoted to full:` and stay a partial clone by `extensions.partialclone`; removing that remote's settings too is safe once nothing any ref reaches is missing, and that remote's later fetches are then ordinary full fetches, its filter gone with it. Saying instead that such a copy stays partial would add a status a reader must interpret, for a copy that holds every object.

### D5: The requirement that forbade forcing

- **Choice**: `The writer accepts only constrained requests` is modified, and its sentences move into four added requirements: the grammar sentence and the hydrate sentence unchanged, the two tag-fetch sentences unchanged in `The writer fetches every tag a request asks for`, and the new rule in `The writer moves a tag upstream moved and keeps one upstream deleted`.
- **Rationale**: `openspec validate --strict` refuses a requirement over 500 characters, and the modified requirement was 1,447 with the tag sentences; moving only those leaves 1,077. Its four scenarios stay with it, as archive requires of a modified requirement.

### D6: `ghq-sync` declares every program it runs

- **Choice**: `ghq-sync`'s `runtimeInputs` gain `gnused` and `gawk`, which the promote's filters call.
- **Rationale**: `ghq-sync` is a `writeShellApplication`, whose `runtimeInputs` are prepended to `PATH` when it starts, so it finds exactly what the package declares whatever `PATH` it is given; the writer gives it git and coreutils alone (`ghq-writer-handler.py`, `environment`). The promote's `sed` and `awk` were undeclared, and every promote through the writer failed. Every other command `ghq-sync.sh` runs is declared: `git`, `ghq`, `jq`, `zoxide`, and from coreutils `realpath`, `dirname`, `head`, `wc`, `comm`, `sort`, `cut`, `join`, `stat` and `cat`; `gh` alone is left to the account, for `--audit`, as the package says. The wrapper check runs its promotes with `PATH` set to git and coreutils, and the boundary script runs one through the writer.

## Risks / Trade-offs

- [A tag a reader relied on moves under it] → the answer names it with both commits, and the old commit stays readable until gc expires it.
- [A copy with another remote's refs, as `kanidm`'s `upstream`, cannot be promoted whole when `origin` does not serve those objects] → the promote fails and keeps the copy partial; such a copy is promoted after its other remote's refs are removed or fetched.
- [The promote fetches objects by id] → only what the check lists, from the copy's own `origin`; a server that refuses such a fetch fails the promote as in D4.

## Migration Plan

Each host gets the change by its usual deploy. `github.com/schpet/linear-cli` on stibnite is repaired with `ghq-sync --full github.com/schpet/linear-cli`, and `can1357/oh-my-pi` by its next `ghq-sync -u --tags`.
Rollback is a revert of the two code commits.

## Open Questions

None.
