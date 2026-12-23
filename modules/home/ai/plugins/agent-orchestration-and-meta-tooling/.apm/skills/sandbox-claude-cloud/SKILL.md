---
name: sandbox-claude-cloud
description: Use when experimenting with sandboxed remote development in Claude Code cloud sessions, testing a cloud environment's setup script, or offloading work to the cloud from the CLI; covers claude --cloud, claude -p --cloud, --teleport, choosing the cloud environment, and reading a cloud session's transcript and the commits behind it.
---

# sandbox-claude-cloud

Claude Code cloud sessions (claude.ai/code) run in Anthropic-hosted containers built from a named cloud environment.
From the CLI you can create one and steer it with follow-up messages, without attaching a terminal to it.

**Never publish a session's transcript to a public repository.** A transcript holds everything the session read, private tracker data included.
A secret scanner such as gitleaks catches credentials, not confidential content, so scanning before the push does not prevent the disclosure.
Observe a session by teleporting it instead (see the traps).

Core principle: drive the session with `claude --cloud` and `claude -p --cloud`; observe it with `claude --teleport`, which copies it rather than connecting to it.

A repository may wrap these commands in an app of its own; the one this skill is published from does, as `nix run .#claude-cloud-session -- --help` in a checkout of it.
Where such a wrapper exists, prefer it for creating sessions and read its help; the steps below use only Claude Code's own commands.
To start a local omp session for a person in a new herdr tab instead, use `new-session`.

## The loop

| Step | Command |
|---|---|
| create | `claude --cloud "<first message>" -n <name>` under a terminal |
| steer | `claude -p "<message>" --cloud <session_01…> --output-format json` |
| observe | `claude --teleport <session_01…>` from a scratch clone, never a jj working copy |

Sessions are known by their `session_01…` id, so record the id that `claude --cloud` prints.

Query a teleported copy's transcript, which Claude Code writes under `~/.claude/projects/<cwd>/<new-id>.jsonl` after one local turn:

```bash
f=~/.claude/projects/<cwd>/<new-id>.jsonl
jq -r 'select(.type == "assistant") | .message.content[]? | select(.type == "text") | .text' "$f" | tail -n 20
duckdb -c "select type, count(*) from read_json('$f', format = 'newline_delimited', ignore_errors = true) group by type"
```

## Choosing the environment

- The CLI uses `remote.defaultEnvironmentId` from the settings, else the newest environment in the account's list.
- For one session, pass `--settings '{"remote":{"defaultEnvironmentId":"env_…"}}'`; `/remote-env` writes the same key. Claude Code's own `--environment` takes only self-hosted `ccpool_…` ids.

## Rolling out a profile change

A session starts from a snapshot taken after the environment's setup script ran, so a change to what that script installs reaches cloud sessions only at the environment's next snapshot rebuild.
To roll it out now, add, or replace, one comment line in the setup script stored in the environment's settings, naming the date and the commit to pick up; the edit rebuilds the snapshot.
That line is the only edit an agent may make to the stored setup script, and a person approves it each time.
An environment whose snapshot predates a change keeps the old behaviour until that rebuild.

## Three commits, three questions

Have the setup script append one marker line to a log file in the container, recording the commit it built the environment from and the commit whose setup code ran; without it, questions (b) and (c) have no answer.

| Question | Answer | Where |
|---|---|---|
| (a) Which commit was the session's checkout on? | the checkout | `git rev-parse HEAD` in the session, or the teleported branch |
| (b) Which commit built this environment? | the build commit in the setup marker | the last line of the setup log in the session |
| (c) Which commit's setup code ran? | the setup commit in the marker | the same marker line |

(b) and (c) differ when the setup falls back to an older commit, for example because the newest one is not built yet.
To answer "which commit built this environment", give (b) from the marker, not the commit the session started from, which says nothing about the snapshot.
No marker means the setup did not run, or failed before it wrote one; a marker older than the container's boot means the session started from a snapshot and ran no setup of its own.

## Traps

| Trap | What happens | Do instead |
|---|---|---|
| No terminal | `claude --cloud` needs a TTY | run it under `script -q <log> claude …` (BSD) or `script -qec "…" <log>` (util-linux) |
| Untrusted or wrong cwd | the session can't start, or starts from another repository | run create from a trusted checkout of the repository |
| Positional argument | it is the session's first message, not a name or a flag | put the name in `-n` |
| Unpushed commits | the session starts from the newest pushed commit beneath HEAD; the CLI prints "starts from … (<sha12>)" | push first if the session needs your commits |
| Attaching | `claude --cloud <id>` without `-p` is "not enabled for your account" | steer with `-p --cloud <id> --output-format json`, which returns `{ok, session_id, url}` |
| `--teleport` | makes a local copy with a new session id and a derived-from record, checks out the session's branch, writes the JSONL only after one local turn, and can catch a turn mid-way ("Tool call result not in this copy") | teleport only from a scratch clone, never a jj working copy; expect a copy, not a live view, and read it after its first local turn |
| Publishing transcripts | gitleaks catches credentials, not confidential content: a transcript pushed to a public repository publishes everything the session read | never push a transcript to a public repository |
| `/rename` | sent with `-p --cloud`, it renames the session internally and shows in its chat, but doesn't change the claude.ai title set by `-n` | choose the name at create time |
| Default environment | without the settings key, create without a pin lands on the newest environment in the list, not necessarily the one you mean | set `remote.defaultEnvironmentId` or pass `--settings` |
| Hook output | a Stop hook's output appears only after the turn ends; a turn still running shows nothing | wait for the turn to end before reading anything a hook writes |
| Stale snapshot | the session runs what the snapshot holds, which can predate the default branch by days | check the setup marker; refresh the environment to roll out now |
