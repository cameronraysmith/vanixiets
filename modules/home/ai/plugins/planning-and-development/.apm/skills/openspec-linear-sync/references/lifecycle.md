# Lifecycle: when the overlay writes, and when it must not

The transitions are in `SKILL.md`, the commands in [linear-cli-mapping.md](linear-cli-mapping.md), the fields of the ledger in [config-and-frontmatter.md](config-and-frontmatter.md).

## Which phase the files show

Read the working copy itself (`rg`, `test -f`), not git, which may not have a new file yet:

- `proposal.md` exists: Todo. With only `brainstorm.md` the change is still in Backlog.
- the first `- [x]` in `tasks.md`: In Progress, whatever isolation the work uses.
- `verify.md` exists: In Review. If its Overall Decision has the box `- [x] (fail) FAIL`, or the ledger holds a rejection that no newer `verify.md` has answered, the phase is In Progress again.
- the change stands in the archive: Done.

## When a state may be written

Read the issue's state first, then write only if both hold:

1. Linear is strictly behind the phase in the files.
2. Linear is still at `last_synced_state`, the state the ledger last wrote. At the bind there is no such entry yet, so there the first condition alone decides.

Otherwise:

- Linear is already at the target: do nothing, and post no comment.
- Linear is at any other state than `last_synced_state`: a person moved the issue. Change nothing, and report the change, the phase in its files and the Linear state to the person steering the session. Linear's own history does not show who it was, because an agent with a person's key appears there as that person.
- Linear is past the target, for example a closed issue whose change has no `verify.md`: report it and change neither side.
- The state cannot be read: do not write.

Linear holds the state of the work, so keep it current at once, but do not bend it back to the files.

If Linear is behind by several steps because writes were dropped, make one transition straight to the phase of the files, with one comment, and none for the steps between.

The way back from In Review to In Progress is the one move backwards.
For it the first condition does not count, the second does: Linear must still be at In Review and `last_synced_state` as well.
On a team without "In Review" the issue already stands at In Progress, so only the round is counted.

After a write that succeeded, update `last_synced_state` and `last_synced_at`.

## State names

Pass the team's state by name, never by type: In Progress and In Review have the same type, `started`.
Names belong to a team, so resolve them, and `last_synced_state`, in the change's `linear_team`.

Some teams have no "In Review".
There the write fails with exit status 3 and `Workflow state not found`, followed by the team's states.
Note it in the attempt log and leave the issue In Progress until Done; never create a state.

## Comments

One comment for each transition, at most once, because apply and verify are run again and again and the whole team reads the comments.
It says what changed and what the reader has to know or do; the detail stays in the repository.
The one exception in length is the escalation below.

## The description

At the bind, distill it from Why, What Changes and Capabilities in `proposal.md`: a TL;DR, the deliverables with their scope, and the acceptance criteria, for a reader who has nothing else open.
`linear-project-management` `references/linear-conventions.md` has the form, and `preferences-style-and-conventions` §Forge and tracker text says how to unwrap the lines.
Technical design, task numbers, decision ids and jj change ids stay out.
When that content of `proposal.md` changes, `sync` and `edit` write the description again, from `proposal.md` into Linear.

No description write replaces words that a person wrote.
Before each one, the first included, read the present description and compare it with `linear-description.md` in the change directory, which holds the description as Linear returned it after the last sync.

- Equal, or at the first write the description is empty: write.
- Different, or the file is missing and Linear holds a text: a person has written there. Do not write, record the skip in the attempt log, and show the person steering the session the difference. They decide whether the change goes into `proposal.md`, from which the next description is then made, or may be replaced. Never take it into `proposal.md` unasked.
- The present description cannot be read: do not write, and record the skip.

Use the recipe in [linear-cli-mapping.md](linear-cli-mapping.md) §"Description sync recipe", never a bare `linear issue update`.

## The archive

The order is fixed: readiness checks, sync of the delta specs, `openspec archive`, mirror, Done.

Done only follows an archive that succeeded; it hangs on the archive and not on the pull request.
The readiness step also notes the planning root and the capabilities of the change, because `openspec status --change` no longer finds the change once it is archived.
A spec that is skipped or fails to mirror does not hold up Done, but it is logged, and the closing comment names the specs that were not mirrored.
Only a mirror that did not run to its end holds up Done: run it again first.

Canceled (the change directory was removed without an archive) and Duplicate (another change supersedes this one) are set by a person, from every state except Done.

## The way back and its limit

It fires when `verify.md` has the checked line `- [x] (fail) FAIL`, or when a person rejects at code review or at documentation review.
A decision to send the change back after a codex review is recorded by checking that same box.

`review_round` in the frontmatter rises by one each time and returns to zero at the archive.
It stands in the repository and not in Linear, because a write to Linear can be lost and the loop would then have no end.
The limit is `defaults.max_review_rounds` in `openspec/linear.yaml`, 3 by default, or the change's own `max_review_rounds`.

At the limit, post one escalation comment, stop sending the change back, and leave the issue where it is until a person decides.
The comment can be understood and answered by someone who has read neither the change nor the earlier rounds, and is as long as that needs:

- what the change is meant to do,
- what was tried in each round and why it was rejected,
- which choice is open, and what each answer leads to,
- which answer is recommended, and why.

A change that is In Progress with a FAIL in `verify.md` or a rejection in the attempt log is one that came back: read the feedback there and resume, do not start over.
It keeps its execution mode unless the person overrides it; then note in the attempt log which ledger counts from now on, since two would have nobody to reconcile them.

## Failed and skipped writes

Note each in the attempt log, so that a write that failed can be told from one never tried.
Nobody who reads Linear sees that log, so also name in the session's report the issue and the state it should have.

Repeat it at the next opportunity, under the same conditions as a first write.
Look before you repeat a comment or the creation of a document: with exit status 5 the write may have taken effect all the same.
