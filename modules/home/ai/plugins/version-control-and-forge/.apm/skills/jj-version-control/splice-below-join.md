# Splice below the join

For a change every chain should have under it and that lands on its own: a hotfix, a dependency bump, shared configuration.
Who inherits it decides: one chain's feature or documentation is appended to that chain, because below the join it would enter everybody's tests and reviews.
It rebases every chain, so announce it.

The place is always the same expression, all chain roots together:

```
children(fork_point(parents(<join>))) & ::<join>
```

It stays right when splices are already there (new ones go on top) and when the remote trunk has moved on.
It needs a join with two or more chains.

## Which files

A splice that touches a file some chain also changes conflicts in that chain and everything above.
Check first: `jjr log -r 'fork_point(parents(<join>))..<join> & files(root:"<path>")'` has no rows.
Otherwise append to the chain that owns the file, make it a chain of its own, or let it wait until the chains are put into one line.

## The change is in `@`

```bash
jjl squash --from @ --insert-before 'children(fork_point(parents(<join>))) & ::<join>' \
  -m "fix(scope): subject" --keep-emptied -- <paths>
```

Never describe `@` and rebase it down.

## The change is a commit already

Only a finished commit that is not `@` and not `wip`:

```bash
jjl rebase -r <commit> --insert-before 'children(fork_point(parents(<join>))) & ::<join>'
```

If `wip` was on that commit, set it back to `@`.

In a checkout only you use, `jj new --insert-before '<expression>' -m "…"`, edit, then `jj edit <wip>` also works.

## Wrong places

- `--insert-before` one chain's root: the others stay on the old base.
- `--insert-after <base>`: when the remote base is ahead, jj refuses because it would rewrite landed commits.
- `jj rebase -r <commit> -d <base>`: a commit beside the chains, not under them.

## Afterwards

```bash
jjr log -r 'conflicts()'                  # nothing new
jjr log -r 'parents(<join>)'              # the same chains
```

With a new conflict or a missing chain, take it back at once: `SKILL.md` §"Taking an operation back".
Commit ids of all chains have changed, change ids have not.
The splice lands on its own: give it a bookmark, `jjl bookmark create <name> -r 'fork_point(parents(<join>))'`, and publish it like a chain.
