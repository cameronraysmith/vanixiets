# jj working-copy hazards

Full catalog of working-copy hazards for jj development joins, folded from the global context file.
The global context keeps the headline rules; this file holds the detail and recovery procedures.
See `SKILL.md` for the development-join invariant this catalog protects.

## Splice impossibility below the join

Splicing chain-bound content is often structurally impossible.
An edit whose anchor was created by a chain commit has no anchor below the join, so a splice-below-join instruction cannot be satisfied and fails in a way that looks like a jj bug.
Refuse such an instruction and ask.

## `clan machines install` mints a second child

`clan machines install` makes its own git commit mid-run (message form `inventory.json: update install time of <machine>`).
jj imports the HEAD move and mints a working-copy commit on top, so the join gains a second child and the change exists twice, in jj's wip snapshot and in clan's commit.
Verify `jj diff --from <clan-commit> --to <wip>` is empty before folding.

## `wip` bookmark slide on exhausted `@`

A `--from @` squash that empties `@` slides the pushed `wip` bookmark down onto the join, and a path-scoped squash whose paths exhaust `@` does the same.
Machines rebuild from that bookmark, so restore it with `jj bookmark set wip -r @`.
The bookmark can instead be left conflicted: on 2026-11-25, in a working copy two sessions shared, a path-scoped `jj squash --from @ --into <change>` without `--keep-emptied` exhausted `@`, jj abandoned it and created a new working-copy change, and `wip` was left as `wip??` with three targets until `jj bookmark set wip -r @ --allow-backwards` set it back onto `@`.

## Snapshot size gating is new-files-only

`snapshot.max-new-file-size` gates new files only.
Once jj tracks a file, every later snapshot ingests it whole at any size, and only a gitignore entry prevents that.
Never download into a working copy.

## Foreign modifications are concurrent sessions

A concurrent session's uncommitted work appears in your `jj status` as a foreign modification, then vanishes when that session commits it, which reads as a file mutating itself.
Do not chase it or revert it.

## One file per agent is not isolation

jj snapshots the entire working copy rather than the file an agent touched, so concurrent editors can still produce divergent commits and a conflicted `wip??` bookmark.
A wholesale `--from @` squash sweeps a concurrent session's work into your chain, so path-scope every squash; the scoping protects only the routing.
Check for `(divergent)` and `wip??` before squashing.
A subagent is the sole editor of one chain, never of the working copy.

## Concurrent jj commands fork the join and `@`

jj does not serialize operations: each command commits against the operation it started from, and the next command merges concurrent operations, keeping both rewrites of a commit as a divergent change (jj `docs/technical/concurrency.md` §"Merging divergent operations").
On 2026-11-25 six agents in one working copy each ran `jj rebase -s <join> -d …` at the same moment to add a chain to the join, which left divergent copies of the join and of `@`, shown as `(divergent)` in `jj log`.
Recover by abandoning the empty duplicates with `jj abandon <commit-id>`, naming commit ids because the copies share a change id; recovery for the destructive class is top-level `jj undo`.
Then confirm that `@` and the join are each a single non-divergent change and that the `wip` bookmark is on `@`.
Prevent it by running every jj command that mutates the repository or snapshots the working copy as `flock <lock> jj …` against one lock file for the checkout; with `/tmp/vanixiets-jj.lock` in place from shortly after that failure, no further fork occurred that day.

## A replaced `JJ_CONFIG` strips author, signature and trailer

`JJ_CONFIG` replaces the user's configuration files, so a jj command run with it pointing elsewhere, `/dev/null` included, has no `user.name` and `user.email`, no signing settings and no `templates.commit_trailers`, which adds the `Change-Id` trailer.
Every commit that command creates or rewrites loses its author, its signature and its trailer, and a rebase in a shared checkout rewrites the join, `@` and other sessions' chains along with your own.
Never run a mutating jj command in a shared checkout with `JJ_CONFIG` replaced; set a scratch configuration only for a scratch repository, on the one command or in a subshell, never with `export` in a shell that later runs jj in the checkout.
Repair each rewritten commit with the normal configuration: `jj metaedit --update-author <change>` restores the author and the signature, and `jj describe <change>` adds the missing trailer.

## Auto-rebase changes commit ids, not content

Auto-rebase moves the commit ids on your own chain when a neighbour splices below it.
Change ids and content are both untouched, so compare a diff digest rather than commit ids to prove nothing changed.

## Surprising reads are transients until `jj op log` says otherwise

`--ignore-working-copy` stops you perturbing the working copy and gives no consistent view across a concurrent rewrite, so `jj diff --stat` reports zero files for a commit that holds content while another session rebases.
A changed `@` change id is the signature of a destroyed working-copy commit and a promoted one alike.
Promotion leaves the old change in place with describe, bookmark and rebase entries.
Destruction shows a squash that omitted `--keep-emptied`, with the old change abandoned.
Recovery for the second is `jj undo`; the first needs nothing.

## Concurrent sessions on one join

These seven failures occurred while two or more sessions shared one join; the rules that answer them are in `SKILL.md` §"Coordinating concurrent sessions on one join".

### An explicit parent list drops another session's chains

Rebuilding the join with `-d <chain-a> -d <chain-b> -d <new-chain>` sets its parents to exactly that list.
A chain another session added is not on it, so it leaves the join without a warning, and its commits stay in the graph while its content disappears from the working copy.
Always derive the destination from the join's current parents and the trunk (`SKILL.md` §"Adding and removing chains"); recovery is the add form for each dropped chain.

### The trunk drops out of the join

The earlier derived form, `heads((parents(<join>) ~ ::trunk()) | <new-chain>)`, removes every parent the trunk contains and adds nothing back.
When a chain lands and every remaining parent is based on the older trunk, the join stops containing what landed, and the landed files disappear from `@` while `jj log -r 'trunk() ~ ::<join>'` is non-empty.
Recovery is `jj rebase -s <join> -d 'heads((parents(<join>) ~ ::trunk()) | trunk())'`, which makes the trunk a parent again; the `| trunk()` term in every form in `SKILL.md` §"Adding and removing chains" prevents it.

### A chain created but not yet joined

A chain created with `jj new --no-edit` is not a parent of the join until someone adds it, so its content is not in `@`.
Another session's derived rebase keeps every existing parent and so correctly leaves it out, and a path-scoped `jj squash --into` that chain moves those paths out of `@` into a commit `@` does not contain, so the files disappear from the working copy.
The symptom is a chain missing from `jj log -r 'parents(<join>)'`, together with edits that vanish from the working copy after being squashed into it.
Recovery is the add form in `SKILL.md` §"Adding and removing chains", which brings the content back into `@`; prevent it by adding every new chain to the join immediately after creating it, before any edit.

### Chains left on an older trunk

A landing moves the trunk under every chain in the join, and a chain created from an older trunk stays on it until something rebases it.
The join then integrates stale bases: a pre-publish check builds a tree other than the one the merge queue lands, landed work lingers in the join, and a chain that conflicts with the landed content leaves the shared working copy conflicted for the other session as well.
The symptom is a non-empty `jj log -r 'roots(trunk()..@) ~ trunk()+'`, a chain root whose parent is not the trunk.
Prevent it with the catch-up rebase `jj rebase -b @ -d 'trunk()'` after every fetch that moves the trunk, as part of the landing and before announcing it (`SKILL.md` §"Diamond integration on remote advance").

### A tool rewrites the join's description

A script that regenerates the `join N=` description replaces whatever the session maintaining it wrote there.
Treat any rewrite of the join's description as an announced join operation, and never keep state you need in it.

### Strays go unnoticed

An agent that leaves an undescribed commit behind leaves it for someone else to find.
Run the stray checks in `diamond-workflow.md` §"Reading the shared state" before reporting; describe, route or abandon your own and report anyone else's.

### A whole-tree formatter rewrites another session's files

A whole-tree formatter or lint entry point (`just lint`, `prek run --all-files`, treefmt over the tree) formats every file in the shared working copy, including files another session is editing and has not yet routed into its chain.
The symptom is a formatting diff in a path you did not edit; on 2026-11-24 one session's `just lint` reformatted `modules/checks/fleet-alert.nix` while another session's agent was editing it.
Do not restore or route the reformatted paths, because restoring a file also discards the owner's unrouted edits; name them to the session that owns them, which checks each file before routing it.
Prevent it by running hooks only on your own paths (`prek run --files <paths>`) and the whole-tree lint only from a clean clone or when no other session has unrouted edits.

## Worktree interop

`jj-version-control/SKILL.md` §"Worktree interop" is the authority for worktree mechanics — it carries the jj-version provenance and upstream citations this file does not, and the worktree-surface hook messages point there.
The summary: worktree-creating surfaces are ask-gated; in a flake repository the separate tree is a colocated jj workspace (jj 0.46.0 or later) or a git worktree, never a non-colocated jj workspace; the git-worktree discipline is exclusive branch ownership and return-by-ref; and an external agent framework that manages repositories gets its own clone rather than a symlink to a working copy we also use.
