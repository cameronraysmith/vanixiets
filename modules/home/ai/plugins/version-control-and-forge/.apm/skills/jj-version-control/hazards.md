# Hazards: what you see, what it means, what to do

Read this when something in a shared checkout looks wrong.
`jjl` and `jjr` are the functions from `SKILL.md`.
Until `jjr op log -n 20` shows a cause, take a surprising read for the trace of a neighbour's running command: `--ignore-working-copy` gives no fixed view while somebody rebases, and a commit can briefly show no files.

| You see | It means | Do |
|---|---|---|
| a change in `jj status` that is not yours, or one that disappears | a neighbour edits, or has just routed | nothing; keep your paths apart |
| your file's commit ids changed | something below your chain moved | compare content, `jjr interdiff --from <old> --to <new>`; change ids stay |
| `(divergent)` on the join or `@` | two jj commands ran at once, or an operation was taken back | `conflicts-and-repairs.md` |
| `wip??`, or `wip` on the join | a squash emptied `@` without `--keep-emptied`, or a fork | repair `@` first if it is divergent, then `jjl bookmark set wip -r @ --allow-backwards` |
| `@` has a new change id | the old one was emptied and abandoned by a squash without `--keep-emptied`, or somebody promoted it to a commit | `jjr op log`; see below |
| the join has no child, or files of all chains are gone | `wip` was abandoned, or `@` moved away | `conflicts-and-repairs.md` §"`@` is not on the join" |
| the join has two children | a tool made its own git commit, or somebody followed jj's conflict hint | below |
| files gone from the working copy | their chain is not a parent of the join, or an explicit parent list dropped it | add the chain again with the derived form |
| landed files gone from the working copy | the trunk is not under the join: `jjr log -r 'trunk() ~ ::<join>'` has rows | the derived form, which contains `\| trunk()` |
| a chain root that is not on the trunk: `jjr log -r 'roots(trunk()..@) ~ trunk()+'` | no catch-up since a landing, or a chain kept on purpose | the catch-up; ask its owner about a kept one |
| a formatting diff in a path you did not touch | a whole-tree formatter ran | do not restore or route it; tell the file's owner, whose edits are in it |
| a description of the join that lost something | a tool regenerated it | nothing belongs in it but the `join N=` line |

## `@` was emptied or promoted

A squash without `--keep-emptied` that takes the last change out of `@` abandons that commit and creates a new, undescribed one; content is safe in the target.
Describe it `wip` again and set the bookmark.
If instead the old change is still there with a real description, somebody turned `@` into a commit: tell them; do not move `@` yourself.

## A tool commits with git during its run

Some tools write a file and run `git commit` themselves, `clan machines install` for one.
jj then puts a new `@` on that commit, and the join has a second child.
Expect it after every such run; `conflicts-and-repairs.md` §"Folding a foreign commit" has the four commands.

## Instructions that cannot be followed

An edit that builds on lines from a chain cannot go below the join: there is nothing there to change.
If you are told to put such a change into the base, say so instead of trying.

## Files that must not enter the checkout

`snapshot.max-new-file-size` stops only new files.
A download that starts small is tracked and then recorded again at every size; the objects stay in the repository (`cleanup-and-disk.md`).
Only an ignore entry keeps a file out; jj reads `.gitignore` and no `.jjignore`.
Files outside `snapshot.auto-track` need `jj file track`.

## Commits without author or signature

They come from a jj command that ran with `JJ_CONFIG` replaced, `/dev/null` included, for example exported earlier in the shell.
A rebase then strips the join, `@` and every chain it moves.
With the normal configuration, for each of them: `jjl metaedit --update-author --force-rewrite -r <change>`, then `jjl describe -r <change> -m "$(jjr log --no-graph -r <change> -T description)"` to add missing trailers.
Without `--force-rewrite` jj may answer "Nothing changed" and leave the committer empty.
For another session's commits tell the owner first.

## The pre-edit hook asks

Where a hook checks the join before edits, it accepts four positions of `@`:

1. on the join while it is being built;
2. directly above it;
3. at the top of a line of commits above it;
4. on a commit inside a chain or below the chains.

It compares the join's description with the bookmarks only in the first two.
Anything else, two commits described `join N=`, or two children of the join make it ask.
While you add or remove a chain it may ask between two commands: finish, rewrite the description, look again.
It does not notice an `@` that was moved below the join: `conflicts-and-repairs.md` §"`@` is not on the join".
