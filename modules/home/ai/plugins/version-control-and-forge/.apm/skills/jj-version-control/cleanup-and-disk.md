# Cleaning up and disk space

## After work has landed

Only when the landing is visible in the fetched trunk; being queued is not enough.
Show the person what you would delete and why, and wait for a yes.

```bash
jjr log --no-graph -r 'bookmarks() & ::trunk()' -T 'bookmarks ++ "\n"'     # bookmarks whose work is in
jjr log -r 'mutable() ~ ::<join> ~ working_copies()'                       # commits outside the join and no workspace's @
jjr log -r 'divergent()'
```

List with them: chains not fully landed, copies that need a decision, anything whose owner you do not know.
After the yes, name each item:

```bash
jjl bookmark delete <bookmark>
jjl abandon <change-id>
```

`jj bookmark delete` also deletes the remote branch with the next `jj git push --deleted`; `jj bookmark forget` does not.
Leave the bookmarks of queued work and of other sessions alone.

## `jj tidy`

It abandons `mutable() ~ @ ~ ::main`.
Never run it while a join exists.
Otherwise look at that expression first, and move `main` or name a bookmark's commits out of it, because a bookmark does not protect a commit.

## Getting disk space back

Abandoning a commit frees nothing: jj's operations and git's reflog, into which jj writes with nearly every command, still hold it.
`jj util gc` alone honours the reflog and keeps it too.
Measure first:

```bash
git fsck --unreachable --no-reflogs | wc -l
git fsck --unreachable | wc -l
```

Many against none means that the reflog holds the objects.
The purge removes the history that `jj undo`, `jj op revert` and `git reflog` need, for all sessions, so it needs the person's yes and a quiet checkout:

```bash
jjl op abandon ..<operation-after-the-debris>
git reflog expire --expire=now --expire-unreachable=now --all
git gc --prune=now
```

All three, in this order.
Whether one object is still held: `git rev-list --objects --all --reflog | grep <blob>`.
