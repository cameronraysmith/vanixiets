# The session roster

The roster records every session of one workspace that is open or suspended, so that the person can see which are open, and a suspended one can be found and resumed.
A workspace is the set of terminal tabs one orchestrator manages (in Tern, a Tern session); its sessions can work in different repositories.
It holds facts about sessions only, never work items: the work stays in each session's queue and in the change, issue or pull request it names.
The rule for which work gets a session is in the Sessions section of the skill; this file holds the roster's format and the steps for suspending and resuming.

## The file

`logs/todo/sessions.md`, under the orchestrator's own `logs/todo/`, starts with a line naming its writer, such as `Written by NORTH, orchestrator of this workspace.`, followed by one table, one row per session:

| Name | Directory | Kind | State | Since | UUID | Session file | Brings it back | Unpublished | Owner | Messages to |
|---|---|---|---|---|---|---|---|---|---|---|
| NORTH | `<repo-a>` | standing | open | 12-01 | `<uuid>` | `<sessions-dir>/<file>.jsonl` | | | the person | NORTH |
| BUILDB | `<repo-b>` | lineage | suspended | 12-03 | `<uuid>` | `<sessions-dir>/<file>.jsonl` | D12 marked; or #1240 merged | `kqzwmnop` | NORTH | NORTH |

- **Name:** the session's name, as in its queue.
- **Directory:** the session's working directory.
- **Kind:** `standing` for a role that persists, which can still be suspended while it has nothing to do; `lineage` for a line of work that ends; `task` for one deliverable.
- **State:** `open`, `suspended` or `closed`. Remove a closed row once its work has landed and nothing refers to the session.
- **Since:** the date the session entered this state.
- **UUID:** the session's full identifier, never a prefix.
- **Session file:** the full path of the session's transcript. Two session files can share a prefix of their identifiers, so the full path is what resumes the right one.
- **Brings it back:** for a suspended session, the event that ends the wait: a queue code being marked, a pull request merging, a date, or a message from a named session.
- **Unpublished:** the change ids of the session's chains in that directory's working copy that are not yet on the trunk, so that nobody takes them for strays while it is suspended.
- **Owner:** the session or person it reports to.
- **Messages to:** who receives messages meant for it while it is suspended, normally its orchestrator.

Put the identifiers and paths in backticks, as in the queue.

## Who writes it

The workspace's orchestrator writes the roster, alone, and names itself in the roster's first line.
This is the one exception to the rule that each session writes only its own files under `logs/todo/`: two writers of one table overwrite each other.
Whoever starts, suspends and resumes sessions, the person or an agent acting for the person, reports each act to the orchestrator in a message naming the session, the act, and for a suspension its trigger.
Where messaging to the orchestrator fails, the report is typed into the orchestrator's own input instead.
The orchestrator updates the row in the same turn, and checks the rows against the sessions actually running when it next updates its own queue.

## Before a session is suspended

Suspend a session only when all of these hold:

1. Its state is in a file it keeps: its queue, and a state file for anything the queue does not hold.
2. Nothing of its own is unrouted in a shared working copy, and it holds no paths. In a shared jj working copy, `flock <lock> jj diff -r @ --stat` shows every session's unrouted edits; route its own, which are the paths it announced, before suspending.
3. Nothing it started is still running: no subagent, background job, watch or build. Background jobs and watches started under the session's terminal do not survive the suspension, so wait for them or stop them by the identifiers it started them under.
4. Its row names what brings it back, and who receives its messages.

A suspended session's chains stay where they are.
If a catch-up of the shared working copy leaves one of them conflicted, it waits off the join for its owner; nobody else resolves it.

## Resuming a session

When the event a suspended session waits for happens, whoever operates the sessions resumes it and tells the orchestrator, which updates the row.
Resume by the session file's full path, from the directory the session worked in, or with `--cwd` set to it:

```bash
omp -r '<sessions-dir>/<file>.jsonl'          # resume the session
omp --restore '<sessions-dir>/<file>.jsonl'   # resume it and continue a turn its last process left unfinished
```

The resumed session reads its state file and queue first, then the messages that arrived while it was suspended, before it acts.
