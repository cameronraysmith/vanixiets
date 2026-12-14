# Searching with agentsview

Read this when the method script printed `agentsview-index` or `agentsview-local`.
Every command reads the local archive; run `agentsview <command> --help` for the full flag list.

## What leaves the host

- Substring search (the default), `--regex`, `--fts` and a search of several plain words stay on the host.
- `--semantic` and `--hybrid` send the query text to the embedding service the archive is configured with; no transcript text is sent by a search. Use them only after `agentsview-index`.
- Use a local mode for an exact phrase, a path, an identifier, or anything the person would not want to leave the host.

## Choosing a mode

- For a question about an idea or a decision, start with `--semantic --scope top`. In a small trial, meaning-based search found more of the conversations on one topic than `--hybrid`, with fewer off-topic hits; treat it as a default, not a rule.
- Use `--hybrid` when the wording itself matters as well as the meaning.
- `--scope top` returns one result per session; without it one long conversation can fill several result slots.
- Meaning-based search covers user and assistant messages only, not tool output or reasoning. For command output, use substring search with `--in tool_result`.
- Widen the vocabulary or the date range when results are thin.

## Commands

```bash
agentsview session search "<concept question>" --semantic --scope top --include-one-shot --limit 10 --json
agentsview session search "<exact string>" --in messages,tool_result --include-one-shot --limit 10 --json
agentsview session messages <session-id> --around <ordinal> --before 8 --after 8 --role user,assistant --json
agentsview session get <session-id> --json
```

- Narrow with `--since 14d`, `--date-from YYYY-MM-DD`, `--project <name>` or `--agent <name>`, and exclude the current session with `--exclude-session <id>`.
- Pass `--include-one-shot` on every search. A one-shot session, one with a single user message, is left out by default, and many claude.ai conversations are one question and its answer, so without the flag a search silently misses them.
- `--include-children` adds subagent sessions. `--include-automated` adds sessions run by automation, such as a review bot; leave it off unless you are looking for such runs, since they crowd out discussion and a meaning-based search finds them only when the index was built with them.
- Session identities are opaque; pass them exactly as a search printed them.
- Page with `--cursor` from `next_cursor`, and read further with `session messages` until the decision and any later correction are covered.
- Snippets are redacted; do not pass `--reveal` unless the person asks, since it prints secret values.

## Failures

- Read the note a search prints. When a meaning-based search reports that it ran on keywords only, say once that the results are keyword matches and use them.
- Fall back to a local mode only when the index is unavailable or the embedding call failed transiently, and retry a transient failure once.
- When a search names a remote archive with `--server` and that archive rejects the credentials or cannot be reached, stop and report it; never search the local archive in its place without saying so.
- Reads go through a background agentsview daemon, which a command may start and which keeps running afterwards.
