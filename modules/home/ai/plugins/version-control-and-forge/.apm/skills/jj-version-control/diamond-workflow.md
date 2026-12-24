# Diamond workflow: tracked epic to jj chain topology

The way of a tracked epic through the development join: split it into chains, develop them together, test the whole, put them into one line.
The join itself is described in `SKILL.md`; `jjl`, `jjr` are its functions.
A join also exists without an epic; then only §"Phase 4: serialize (integrate)" matters.

| Tracker | jj |
|---|---|
| epic | the join, later one line of commits |
| issues without a dependency on each other | parallel chains |
| an issue that needs another one | its chain starts on the other chain's tip, or it is the next commit of the same chain |
| closing an issue | name the commit: `jjr log --no-graph -r <chain> -T 'commit_id.short()'` |

## Phase 1: diverge (plan)

List the epic's open issues and what blocks what.
Issues that do not depend on each other become chains, each named `<issue-id>-descriptor`.

## Phase 2: develop

Create the chains and the join and work in it as `SKILL.md` describes.

### Chain creation mid-diamond

A new chain joins at once, before any edit: the commands under `SKILL.md` §"Adding and removing chains".
A chain that is only created is invisible in `@`, and others do not know of it.
Check its planned files with the query of the edit-route cycle first; if another chain already changes them, the work may belong there.

## Phase 3: converge (validate)

Test in `@`: it holds the same files as the finished line of chains will, so checks give the same result before and after phase 4.
Fix in `@` and route the fix into its chain.
Close the issues as they pass.

## Phase 4: serialize (integrate)

Needed when the chains land as one stack.
Chains that land one by one stay in the join.

This takes the join apart, for every session.
Do it only with the agreement of all owners and with nothing unrouted: abandoning `wip` deletes what is in it.
So check and abandon in one command, and check with `jjl`, because `jjr` misses a file saved a moment ago:

```bash
edits=$(jjl diff --name-only -r @) && test -z "$edits" && jjl abandon <join> <wip>
```

If nothing was abandoned, stop and route the edits first.
The abandon changes no files on disk.
If it prints `Added …, modified …, removed …` with any number but 0, somebody saved a file in between: stop and take the operation back (`SKILL.md` §"Taking an operation back").
Then:

```bash
jjl rebase -b <chain-1> -d 'trunk()'
jjl rebase -b <chain-2> -d <chain-1>          # and so on
jjl bookmark create <whole> -r <last-chain>
jjl new <whole>
```

- A chain others depend on comes first; otherwise the order is free.
- `-b` moves a whole chain. `-s 'trunk()..<chain>'` would tear it into single commits.
- Until the last command `@` still lies on all the old tips.
- No merge commits are made here; a merge queue may make its own.
- Hand the ref and the evidence to whoever publishes: `git-stacked-pr-integration` §"Queue authorization", with its overrides for stacks. The bookmark for the whole is a name for the handover and needs no pull request of its own. Go on working without waiting.
- What lands can have other commit ids. Fetch and look before you clean up; do not move `main` to your local line.

### Partial Phase 4: some chains, the rest goes on

Same condition: everything routed, everybody agrees.

```bash
edits=$(jjl diff --name-only -r @) && test -z "$edits" && jjl abandon <join> <wip>      # go on only if this abandoned both and changed no file
```

```bash
jjl rebase -b c1 -d 'trunk()'
jjl rebase -b c2 -d c1
jjl bookmark create ready -r c2
jjl rebase -b c3 -d ready
jjl rebase -b c4 -d ready
jjl new ready c3 c4 -m "join N=3: c3, c4, ready"
jjl new -m "wip"
jjl bookmark create wip -r @
```

When the ready part has landed, the catch-up in `SKILL.md` §"Diamond integration on remote advance" removes it.
