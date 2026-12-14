#!/usr/bin/env bash
set -u

usage() {
  cat <<'EOF'
Usage: archive_method.sh [--explain]

Print the session-search method to use on this host, one word on stdout:

  agentsview-index  agentsview is installed and its archive has an active
                    embedding generation with at least one embedded message.
  agentsview-local  agentsview is installed and its archive lists at least one
                    session, but it has no active embedding generation.
  keyword           anything else: use scripts/search_sessions.sh.

The script always exits 0. A failing, missing or unparseable agentsview
command counts as absent. It reads agentsview's JSON with jaq, or jq when jaq
is missing, and chooses keyword when neither is installed.

Options:
  --explain   Print the reason for the choice on stderr.
  -h, --help  Show this help.

Environment:
  AGENTSVIEW_BIN  agentsview executable to query (default: agentsview).
EOF
}

EXPLAIN=0
case "${1:-}" in
  "") ;;
  --explain) EXPLAIN=1 ;;
  -h|--help) usage; exit 0 ;;
  *) usage >&2; printf 'keyword\n'; exit 0 ;;
esac

choose() {
  [[ $EXPLAIN -eq 0 ]] || printf 'archive_method: %s\n' "$2" >&2
  printf '%s\n' "$1"
  exit 0
}

bin=${AGENTSVIEW_BIN:-agentsview}
command -v "$bin" >/dev/null 2>&1 || choose keyword "$bin is not on PATH"

if command -v jaq >/dev/null 2>&1; then
  json=jaq
elif command -v jq >/dev/null 2>&1; then
  json=jq
else
  choose keyword "neither jaq nor jq is available to read agentsview JSON"
fi

generations=$("$bin" index embeddings list --json 2>/dev/null) || generations=""
if printf '%s' "$generations" | "$json" -e '
    [(.generations? // .)[]? | objects
      | select(.state == "active" and (.embedded | type) == "number" and .embedded > 0)]
    | length > 0' >/dev/null 2>&1; then
  choose agentsview-index "an active embedding generation has embedded messages"
fi

sessions=$("$bin" session list --limit 1 --json 2>/dev/null) || sessions=""
if printf '%s' "$sessions" | "$json" -e '(.sessions? // .) | arrays | length > 0' >/dev/null 2>&1; then
  choose agentsview-local "no active embedding generation, but the archive lists sessions"
fi

choose keyword "agentsview has no active embedding generation and lists no sessions"
