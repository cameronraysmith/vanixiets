# Other sessions on the same join

The rules are in `SKILL.md` §"Coordinating concurrent sessions on one join"; this page has the commands and texts.

## Reading the shared state

```bash
jjr log --no-graph -r 'parents(<join>) ~ ::trunk()' -T 'change_id.short(8) ++ " " ++ bookmarks ++ " " ++ description.first_line() ++ "\n"'
jjr diff --name-only --from 'fork_point(trunk() | <chain>)' --to <chain>      # what a chain touches
jjl diff --name-only -r @                                                     # unrouted, of all sessions
jjr log -r '<change> & ::<your-chain>'                                        # no row: not in your chain
jjr log -r '<change> & ::fork_point(parents(<join>))'                         # a row: below all chains, nobody's
```

Who owns a chain and which paths are reserved is nowhere in the graph.
Do not write it into the join's description: two sessions that rewrite it make the join divergent, and tools overwrite it.
Say it to the other sessions, through whatever channel reaches them, a note passed on by the person included.
With no channel at all, look before you act and leave no strays.

## A session in a separate workspace

Its chains are not in the join, so a clash with them shows only at landing, and messages that go by directory do not reach it.
It shares the graph and the operation log.
Its working commit, listed by `jj workspace list`, is not a stray.
It announces its base and paths like everybody else, and its chain is added to the join with the derived form when it shall be tried together with the rest.

## Texts

```text
Session <id> on this join. My chains: <change-id> (<subject>), <change-id> (<subject>).
I will edit <paths>. Lock: <path>. Please answer with your chains and reserved paths.

Catch-up onto the new trunk next; it rewrites <paths>. Are you between edits? I wait for your answer.
Done. All chains are on the new trunk; yours, <change-ids>, are still in the join. Commit ids changed, change ids did not.

Reserving <paths> for an agent working on <change-id>.
Released <paths>; routed into <change-id>.
```

## omp: messages between sessions

Only for omp, version 19 or later.

- Every session taking part needs the setting `task.crossInstance`, which is off by default and takes effect at once.
- Only interactive sessions of one user, started in the same directory, see each other; not `omp -p`, not `omp acp`, not a session in another worktree or workspace.
- `agent://peers` lists them by process id. The ids change on restart, so read it again.
- Reading `agent://<pid>` or `agent://<pid>/<agent>` shows their latest answers without disturbing them; `history://` does not work for them.
- Writing to it sends a message, which wakes an idle session and reaches a busy one at its next step. For an answer the other side must write back.
- `?progress` after the address makes it a note: no interruption of a busy session, but an idle one still wakes.
- A session takes at most 20 messages from one peer in 10 minutes; notes do not count.
