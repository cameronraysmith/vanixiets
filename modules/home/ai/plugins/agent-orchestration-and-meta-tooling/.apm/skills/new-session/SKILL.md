---
name: new-session
description: Use when an omp session running inside herdr should start another omp session that a person will sit in, in a new herdr tab, stating only what the session is for (its title, a brief, a working directory and any skills it must load), and get back the tab, the session's code and its agent:// address. omp inside herdr (HERDR_ENV=1) is the only supported pair; no other agent harness or terminal multiplexer is covered. For a Claude Code cloud session use sandbox-claude-cloud.
---

# new-session

Starts a peer omp session in a new herdr tab for a person to work in, renames it to the caller's title under the card omp derives, names the tab after the card's code, and reports where the session is.
The card is the icon and the 1 to 6 character code omp puts before a session's title, as in `<icon> <CODE>: <title>`.
The bundled script `scripts/new-session.sh` carries every herdr and omp command; this file holds the contract and the rules.
How herdr is driven belongs to the `herdr` skill; the script targets herdr 0.9 (`herdr agent get`, `herdr pane process-info`).
The same act for a Claude Code cloud session is `sandbox-claude-cloud`.

The steps assume omp running inside herdr (`HERDR_ENV=1`).
Anywhere else, write the brief as below, add by hand the reply line and the skills line the script would append, and give the person this one command to run in their own terminal (fish):

```fish
cd <working directory>; and omp -- "$(cat <brief file>)"
```

## What the caller supplies

| Input | Flag | Notes |
|---|---|---|
| title | `--title` | One line without control characters, naming the topic; omp puts its card before it |
| brief | `--brief` | The new session's first message, as a file (rules below) |
| working directory | `--cwd` | Default: the caller's current directory |
| skills to load | `--skill`, repeatable | The script appends one line telling the new session to load them before anything else |
| reply address | `--reply-to` | pid of the starting omp session; default `$PI_TERMINAL_OWNER_PID`, which omp sets to its own pid |
| wait bound | `--timeout` | Seconds to wait for the first turn to end; default 300 |
| focus | `--focus` | Focus the new tab when ready; default off, because the person may be typing in another tab: tell them where the session is instead |
| unscanned start | `--no-secret-scan` | Start without the gitleaks scan; the JSON then reports `secret_scan: "skipped: --no-secret-scan"` |

```bash
bash <skill-dir>/scripts/new-session.sh --brief-dir --cwd <dir>    # where the brief goes; creates it
bash <skill-dir>/scripts/new-session.sh --title '<title>' --brief <file> [--cwd <dir>] [--skill <name>]... --dry-run
bash <skill-dir>/scripts/new-session.sh --title '<title>' --brief <file> [--cwd <dir>] [--skill <name>]...
```

`--dry-run` runs every check and prints the commands as JSON without creating anything.
A run takes at most `--timeout` plus 160 seconds (460 s by default), so give the tool call that runs it a longer timeout: a script killed midway leaves the tab open and prints no JSON.
No herdr call has a timeout of its own, so a hung herdr server can hold the script past that bound.

## The brief

- It is a file that survives: in the repository's git-ignored `logs/` when the working directory is in a repository that has one, otherwise in `$XDG_STATE_HOME/new-session/` (`~/.local/state/new-session/`).
  `--brief-dir` prints which and creates it.
  Never a `mktemp` path: the person and later sessions reread it.
  The script refuses a brief anywhere else, and a brief that is a symlink.
- It holds no secret.
  The brief becomes the new session's first message, lands in its transcript, and session telemetry leaves the machine, so a secret in it is exported.
  The script scans it with `gitleaks` and refuses on a finding or when gitleaks fails; without `gitleaks` on PATH it refuses to start unless given `--no-secret-scan`.
- It says who started the session and where to reply.
  Unless the brief already names the caller's `agent://<pid>`, the script appends a line naming it and asking for results to be sent there with a `write`.
  A test brief should say not to message any session, or the new session reports to its starter.
- The script appends its lines (the reply address and the skills to load) to the brief file in place, and a rerun does not append them again.
- It is passed as a file: the pane receives `omp --session-id <uuid> -- "$(cat '<brief>')"`, never the brief's text, and the `--` keeps a brief that starts with `-` from being read as an option.
- That start command is written for the tab's shell, the person's login shell (fish accepts `"$(cat …)"` as one argument), so it must not be rewritten to bash-only syntax.
- When the new session continues earlier work, the brief also says what was decided, what is done, what comes next, and the paths the session needs, such as the worktree, files and reference material.
- When the person will carry out a runbook with the new session beside them, the brief says only to follow `guided-runbook-walkthrough` for that runbook.

## What the script does, in order

1. Creates the tab unfocused, labelled with the title, in the caller's workspace.
2. Starts omp there with a fresh session id and the brief.
3. Waits until the first turn has ended (the agent is idle or done and the transcript holds a reply), at most `--timeout`.
   It stops with `failed` at once if the pane disappears, and after 60 s if no omp carrying the session id runs in the pane while its shell sits idle at the prompt.
   A shell still busy (loading its environment, say) is waited for.
4. Waits up to 30 s for the title omp gives the session from its first reply.
   If that title has a card, it types `/rename <icon> <CODE>: <title>`, keeping omp's card; otherwise `/rename <title>`, which asks omp for a card, once more if none comes.
5. Reads the session's title from its transcript, sets the tab title to the code, focuses the tab only with `--focus`, and returns.

omp cannot set a title with a card at start, so the rename is typed after the first turn.
Before typing, and before renaming or focusing the tab, the script checks that the pane still runs the omp carrying the session id, because herdr ids are not durable.
It types no rename when the new tab or pane is focused, or when herdr's answer about focus cannot be read, since a person may already be typing there, and returns `rename_skipped`.

## What it returns

One JSON object on stdout; errors before the tab exists go to stderr with exit status 1 and no JSON.

| Field | Meaning |
|---|---|
| `status` | `ready`; `rename_skipped` (the session is up, but the tab or pane was focused or its focus unreadable, so no `/rename` was typed); `timed_out` (first turn still running at `--timeout`); `blocked` (the first turn waits for the person); `renamed_unconfirmed` (no rename recorded within 60 s); `failed` (exit status 1: herdr gave no tab or pane id, omp could not be started or is not running, the pane is gone, or a herdr call failed); `dry_run` |
| `tab_id`, `pane_id` | The new tab and its pane |
| `session_id`, `session_file` | omp's session id and transcript path (`session_file` is null when herdr had not detected the agent yet) |
| `session_title`, `session_code` | The title as omp shows it, with its card, and the card's code. On `rename_skipped`, they are the title and code omp derived itself, with the tab renamed to that code (a herdr call, not typing), or null when omp derived no title with a card. They are null on the other statuses that typed no rename, and when omp derived no card |
| `agent` | The new session's `agent://<pid>`, read from the omp process in the pane whose arguments carry the session id (by process name alone where herdr reports no command line); null if no such process was found |
| `reply_to`, `brief`, `secret_scan`, `focused`, `note` | What was used, and why a step was skipped |

On `timed_out` and `blocked` nothing was renamed and nothing typed after the start command.
The session and its tab stay open, their ids are returned, and the caller decides whether to close them.
omp still titles the session itself from its first reply.

## After it returns

- Tell the person the tab's code and what the session is for.
  The session is theirs from here.
- Never type into the pane again: `herdr pane run` types, and anything sent after the person starts typing there interleaves with their text.
  Reach the session with a `write` to its `agent://<pid>`; `agent://peers` lists it.
- A tab the script created for a test is closed by the id it returned, after checking with `herdr pane process-info` that its pane still runs the omp carrying the session id and ending that session (`/exit`).
  Close it with `herdr tab close <tab_id>`, never by its title or position, and remove its brief.
