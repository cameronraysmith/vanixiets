# Conflicts and repairs in a join

`jjl` and `jjr` are the functions from `SKILL.md`; `<join>` and `<wip>` are change ids.

## A conflict between chains

`SKILL.md` §"Conflict behavior in composite `@`" says which chain is at fault.

- Paths are independent: `jjr resolve --list -r <join>` shows what is left, and the join stays conflicted until the last one is resolved.
- After a resolution the join is not empty any more, because it holds the resolution. That is right.
- Leaving a chain out with the remove form clears the conflict without a resolution.
- Resolve by editing the file in `@` and squashing it into the join.
  `jjl resolve -r <join> --tool :ours` takes the first parent's side for the whole file and works for two sides only; with three it refuses.
  Which parent is first is not what `jj log -r 'parents(<join>)'` shows, which is often the reverse, nor the order in the description:

  ```bash
  jjr log -r <join> --no-graph -T 'parents.map(|c| c.bookmarks().map(|b| b.name()).join("/")).join("\n")'
  ```

  Every rebase of the join sets that order anew.

## Two copies of `@`

After `jj op revert`, or after two commands ran at once.
Nothing is lost as long as you compare before you abandon.
Announce the repair first.

```bash
jjr log --no-graph -r 'change_id(<wip>)' -T 'commit_id.short() ++ " " ++ if(current_working_copy, "@") ++ "\n"'
jjl diff --from <other-copy> --to @                       # what each has that the other has not
jjl restore --from <other-copy> --into @ -- <paths>       # only paths missing from @
jjl abandon <other-copy>
jjl bookmark set wip -r @ --allow-backwards
```

The copy marked `@` is what is on disk, with the newest edits.
A path both copies have, with different text, is somebody's work in progress: ask before you restore over it.
Name copies by commit id, or as `<change>/0`, because they share the change id.

## `@` is not on the join

Announce it, then look where `@` is and whether `wip` still exists:

```bash
jjl status
jjr log -r '@ | <join> | children(<join>) | present(wip)'
```

| `@` is | Way back |
|---|---|
| a new commit elsewhere, `wip` still above the join | `jjl squash --from @ --into <wip> -u --keep-emptied` if `@` has edits, then `jjl edit <wip>` |
| a new commit elsewhere, the join has no child | `jjl rebase -r @ -d <join>`, `jjl describe -m "wip"`, set the bookmark |
| `wip` itself, moved below the join or into a chain | `jjl rebase -r @ -d <join>` |
| a commit of a chain, after `jj edit`, `wip` still above the join | `jjl edit <wip>` |
| a commit of a chain, or the join itself, and the join has no child | `jjl new <join> -m "wip"`, set the bookmark |

Never rebase `@` while it is a commit of a chain: that takes the commit out of the chain.
Edits made while `@` was a chain's commit or the join are now in that commit; the files are still on disk.
Send them back with `jjl squash --from <commit> --into @ -u --keep-emptied -- <paths>`, and leave a conflict resolution in the join.
Set the bookmark with `jjl bookmark set wip -r @ --allow-backwards`.
A stray commit without a description disappears once `@` has left it empty; one with a description stays, so abandon it by its id.
Then check the invariants (`SKILL.md` §"Diamond invariants"), and that no chain's bookmark has moved.

## The join forked

Two joins with the same change id, each with an `@` above it.
Keep the one under the present `@`:

```bash
jjr log -r 'divergent()'
jjr log --no-graph -r 'parents(<other-join-commit>) ~ ::@' -T 'change_id.short() ++ " " ++ bookmarks ++ "\n"'    # chains only the other one has
jjl abandon <other-join-commit>
jjl rebase -s <join> -d 'heads((parents(<join>) ~ ::trunk()) | trunk() | <missing-chain>)'
```

Then the copies of `@` as above.
Do not use `jj edit` for it: that takes the surface away on which the others are writing.
Finally one join, one `@`, all chains among its parents, `wip` on `@`.
If it happens again, somebody runs jj without the lock.

## The join was rebased with `-r`

`@` then has several parents itself and the join hangs beside it.
`jjl rebase -s <wip> -d <join>` puts it back; `-s`, so that commits between the join and `@` come along.

## Folding a foreign commit

A tool's git commit sits on the join with a new empty `@` above it, beside `wip`.
Order matters:

```bash
jjl diff --from <foreign> --to <wip> -- <paths the tool wrote>     # empty: wip has the same content
jjl edit <wip>                                                     # first; the stray empty @ disappears
jjl rebase -r <foreign> -d <chain>
jjl bookmark move <chain> --to <foreign>
jjl rebase -s <join> -d 'heads((parents(<join>) ~ ::trunk()) | trunk() | <chain>)'
```

`jj edit <wip>` is right here, as in "`@` is not on the join", because `@` is already off `wip`.
Edits made after the tool ran are in the stray `@`, not in `wip`: if `jjl diff -r @` shows any, first `jjl squash --from @ --into <wip> -u --keep-emptied`.
Keep the tool's commit message as it is.
A conflict in `@` afterwards means that both had different content.

## Trying something out

Whether a jj command is safe is settled in a scratch repository with a small join, not in the shared checkout, where a neighbour's command can be the cause of what you see.
