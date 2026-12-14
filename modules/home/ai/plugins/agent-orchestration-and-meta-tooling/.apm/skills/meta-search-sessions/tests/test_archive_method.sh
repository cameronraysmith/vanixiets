#!/usr/bin/env bash
set -euo pipefail

SKILL_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SCRIPT="$SKILL_DIR/scripts/archive_method.sh"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

STUB="$WORK/agentsview"
cat > "$STUB" <<'EOF'
#!/bin/sh
case "$*" in
  "index embeddings list --json") printf '%s' "${STUB_INDEX-}" ;;
  "session list --limit 1 --json") printf '%s' "${STUB_SESSIONS-}" ;;
  *) exit 2 ;;
esac
exit "${STUB_EXIT:-0}"
EOF
chmod +x "$STUB"

ACTIVE='{"generations":[{"id":1,"state":"active","embedded":12,"missing":0,"store":"messages"}]}'
EMPTY_ACTIVE='{"generations":[{"id":1,"state":"active","embedded":0,"missing":5,"store":"messages"}]}'
BUILDING='{"generations":[{"id":2,"state":"building","embedded":40,"missing":3,"store":"messages"}]}'
SESSIONS='{"sessions":[{"id":"s1","agent":"claude"}]}'
NO_SESSIONS='{"sessions":[]}'

expect() {
  local expected=$1 label=$2 output status
  shift 2
  set +e
  output=$(env "$@" "$BASH" "$SCRIPT" 2>/dev/null)
  status=$?
  set -e
  [[ $status -eq 0 ]] || fail "$label: exit status $status"
  [[ "$output" == "$expected" ]] || fail "$label: expected '$expected', got '$output'"
}

expect keyword "binary absent" AGENTSVIEW_BIN="$WORK/missing-agentsview"
expect agentsview-index "active generation with embeddings" \
  AGENTSVIEW_BIN="$STUB" STUB_INDEX="$ACTIVE" STUB_SESSIONS="$SESSIONS"
expect agentsview-local "active generation with nothing embedded" \
  AGENTSVIEW_BIN="$STUB" STUB_INDEX="$EMPTY_ACTIVE" STUB_SESSIONS="$SESSIONS"
expect agentsview-local "embedded generation that is not active" \
  AGENTSVIEW_BIN="$STUB" STUB_INDEX="$BUILDING" STUB_SESSIONS="$SESSIONS"
expect agentsview-local "no generations" \
  AGENTSVIEW_BIN="$STUB" STUB_INDEX='{"generations":[]}' STUB_SESSIONS="$SESSIONS"
expect keyword "empty archive" \
  AGENTSVIEW_BIN="$STUB" STUB_INDEX='{"generations":[]}' STUB_SESSIONS="$NO_SESSIONS"
expect keyword "commands exit non-zero" \
  AGENTSVIEW_BIN="$STUB" STUB_INDEX="$ACTIVE" STUB_SESSIONS="$SESSIONS" STUB_EXIT=1
expect keyword "non-JSON output" \
  AGENTSVIEW_BIN="$STUB" STUB_INDEX='Error: database locked' STUB_SESSIONS='not json {'
expect keyword "empty output" AGENTSVIEW_BIN="$STUB" STUB_INDEX='' STUB_SESSIONS=''
expect keyword "JSON of an unexpected shape" \
  AGENTSVIEW_BIN="$STUB" STUB_INDEX='"active"' STUB_SESSIONS='{"sessions":"many"}'
expect keyword "neither jaq nor jq" \
  PATH="$WORK" AGENTSVIEW_BIN="$STUB" STUB_INDEX="$ACTIVE" STUB_SESSIONS="$SESSIONS"
if jq_bin=$(type -P jq); then
  mkdir -p "$WORK/jq-only"
  ln -s "$jq_bin" "$WORK/jq-only/jq"
  expect agentsview-index "jq when jaq is missing" \
    PATH="$WORK/jq-only" AGENTSVIEW_BIN="$STUB" STUB_INDEX="$ACTIVE" STUB_SESSIONS="$SESSIONS"
fi

explain_err="$WORK/explain.err"
output=$(AGENTSVIEW_BIN="$STUB" STUB_INDEX="$ACTIVE" "$BASH" "$SCRIPT" --explain 2>"$explain_err")
[[ "$output" == "agentsview-index" ]] || fail "--explain changed stdout: '$output'"
grep -q 'active embedding generation' "$explain_err" || fail "--explain gave no reason on stderr"
output=$(AGENTSVIEW_BIN="$WORK/missing-agentsview" "$BASH" "$SCRIPT" --explain 2>"$explain_err")
[[ "$output" == "keyword" ]] || fail "--explain without binary: '$output'"
grep -q 'not on PATH' "$explain_err" || fail "--explain did not name the missing binary"
output=$(AGENTSVIEW_BIN="$STUB" STUB_INDEX="$ACTIVE" "$BASH" "$SCRIPT" 2>&1)
[[ "$output" == "agentsview-index" ]] || fail "stderr was not quiet without --explain"

"$BASH" "$SCRIPT" --help | grep -q 'agentsview-local' || fail "--help does not describe the outcomes"

printf 'PASS: archive method selection\n'
