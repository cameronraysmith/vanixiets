#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: new-session.sh --title TEXT --brief FILE [OPTIONS]
       new-session.sh --brief-dir [--cwd DIR]

Start an omp session in a new, unfocused herdr tab with FILE as its first
message, rename it to TEXT once its first turn ends, set the tab title to the
session code omp derives, and print one JSON object.

Options:
  --title TEXT      Session title; omp prefixes it with an icon and a code.
  --brief FILE      The first message. It must sit in the brief directory
                    (see --brief-dir), not be a symlink, and hold no secret.
  --cwd DIR         Working directory of the new session (default: current).
  --skill NAME      A skill the new session must load first; repeatable.
  --reply-to PID    pid of the omp session that replies go to
                    (default: $PI_TERMINAL_OWNER_PID).
  --timeout SECS    How long to wait for the first turn to end (default: 300).
  --focus           Focus the new tab after it is ready (default: leave focus).
  --no-secret-scan  Start without scanning the brief with gitleaks.
  --dry-run         Check everything and print the commands as JSON; run none.
  --brief-dir       Print, and create, the directory a brief for --cwd belongs in.
  -h, --help        Show this help.
EOF
}

die() {
  printf 'new-session: %s\n' "$*" >&2
  exit 1
}

title=""
brief=""
cwd="$PWD"
reply_to="${PI_TERMINAL_OWNER_PID:-}"
timeout=300
focus=0
secret_scan_on=1
dry_run=0
brief_dir_only=0
skills=()

while [ $# -gt 0 ]; do
  case "$1" in
    --title) title="${2:?--title needs a value}"; shift 2 ;;
    --brief) brief="${2:?--brief needs a value}"; shift 2 ;;
    --cwd) cwd="${2:?--cwd needs a value}"; shift 2 ;;
    --skill) skills+=("${2:?--skill needs a value}"); shift 2 ;;
    --reply-to) reply_to="${2:?--reply-to needs a value}"; shift 2 ;;
    --timeout) timeout="${2:?--timeout needs a value}"; shift 2 ;;
    --focus) focus=1; shift ;;
    --no-secret-scan) secret_scan_on=0; shift ;;
    --dry-run) dry_run=1; shift ;;
    --brief-dir) brief_dir_only=1; shift ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; die "unknown argument: $1" ;;
  esac
done

[ -d "$cwd" ] || die "--cwd is not a directory: $cwd"
cwd="$(CDPATH='' cd -- "$cwd" && pwd -P)"

brief_dir_for() {
  local top
  if top="$(git -C "$1" rev-parse --show-toplevel 2>/dev/null)" \
    && [ -d "$top/logs" ] && git -C "$top" check-ignore -q logs/; then
    printf '%s/logs\n' "$top"
  else
    printf '%s/new-session\n' "${XDG_STATE_HOME:-$HOME/.local/state}"
  fi
}

if [ "$brief_dir_only" = 1 ]; then
  dir="$(brief_dir_for "$cwd")"
  mkdir -p -- "$dir"
  printf '%s\n' "$dir"
  exit 0
fi

[ "${HERDR_ENV:-}" = 1 ] && [ -n "${HERDR_PANE_ID:-}" ] \
  || die "not inside a herdr pane (needs HERDR_ENV=1 and HERDR_PANE_ID); give the person the command to run in their own terminal instead"

for tool in herdr omp jq uuidgen; do
  command -v "$tool" >/dev/null 2>&1 || die "missing required tool: $tool"
done

[ -n "$title" ] || die "--title is required"
[[ "$title" != *[[:cntrl:]]* ]] || die "--title must not contain control characters"
[ -n "$brief" ] || die "--brief is required"
[[ "$timeout" =~ ^[1-9][0-9]*$ ]] || die "--timeout must be a positive number of seconds"

[[ "$reply_to" =~ ^[1-9][0-9]*$ ]] \
  || die "no reply address: PI_TERMINAL_OWNER_PID is unset; pass --reply-to <pid of the starting omp session>"
[ "$(basename -- "$(ps -o comm= -p "$reply_to" 2>/dev/null || true)")" = omp ] \
  || die "--reply-to $reply_to is not a running omp process"
reply_addr="agent://$reply_to"

[ ! -L "$brief" ] || die "brief must not be a symlink: $brief"
[ -f "$brief" ] && [ -s "$brief" ] || die "brief is missing or empty: $brief"
brief="$(CDPATH='' cd -- "$(dirname -- "$brief")" && pwd -P)/$(basename -- "$brief")"
case "$brief" in *"'"*) die "brief path must not contain a single quote: $brief" ;; esac
want_dir="$(brief_dir_for "$cwd")"
[ ! -d "$want_dir" ] || want_dir="$(CDPATH='' cd -- "$want_dir" && pwd -P)"
case "$brief" in
  "$want_dir"/*) ;;
  *) die "brief must sit in $want_dir so it survives; it is at $brief" ;;
esac

if [ "$secret_scan_on" = 0 ]; then
  secret_scan="skipped: --no-secret-scan"
elif command -v gitleaks >/dev/null 2>&1; then
  scan_rc=0
  gitleaks dir --no-banner --redact --log-level error --exit-code 3 "$brief" >/dev/null 2>&1 || scan_rc=$?
  case "$scan_rc" in
    0) secret_scan="gitleaks: no finding" ;;
    3) die "gitleaks found a possible secret in $brief; remove it" ;;
    *) die "gitleaks failed (exit $scan_rc) on $brief; fix gitleaks or pass --no-secret-scan" ;;
  esac
else
  die "gitleaks is not on PATH; install it or pass --no-secret-scan to start without scanning"
fi

append=()
grep -qE "agent://${reply_to}([^0-9]|\$)" "$brief" \
  || append+=("Started by the omp session at $reply_addr. When this brief asks you to report back, or your work has a result that session needs, send it with a write to $reply_addr.")
if [ "${#skills[@]}" -gt 0 ]; then
  list="$(printf '%s, ' "${skills[@]}")"
  skills_line="Load these skills before anything else: ${list%, }."
  grep -qxF -- "$skills_line" "$brief" || append+=("$skills_line")
fi
footer=""
[ "${#append[@]}" -eq 0 ] || footer="$(printf '%s\n' "${append[@]}")"

workspace="$(herdr pane get "$HERDR_PANE_ID" | jq -er '.result.pane.workspace_id')" \
  || die "could not read the workspace of pane $HERDR_PANE_ID"
session_id="$(uuidgen | tr '[:upper:]' '[:lower:]')"
start_cmd="omp --session-id $session_id -- \"\$(cat '$brief')\""

if [ "$dry_run" = 1 ]; then
  jq -n --arg ws "$workspace" --arg cwd "$cwd" --arg title "$title" \
    --arg start "$start_cmd" --arg brief "$brief" \
    --arg footer "$footer" --arg scan "$secret_scan" --argjson focus "$focus" \
    --argjson timeout "$timeout" '{
      status: "dry_run", brief: $brief, secret_scan: $scan,
      brief_append: (if $footer == "" then null else $footer end),
      commands: ([
        "herdr tab create --workspace \($ws) --cwd \($cwd | @sh) --label \($title | @sh)",
        "herdr pane run <pane> \($start | @sh)",
        "poll herdr agent get <pane> until the first turn ends (at most \($timeout) s); failed at once if the pane is gone, or after 60 s if no omp runs while the shell is idle",
        "wait up to 30 s for the first title omp gives the session itself",
        "herdr pane run <pane> \("/rename <icon> <CODE>: \($title)" | @sh)   # when that title has a card",
        "herdr pane run <pane> \("/rename \($title)" | @sh)   # otherwise; repeated once if omp derives no card",
        "poll the session file until it records the rename (at most 60 s each)",
        "herdr tab rename <tab> <CODE>"
      ] + (if $focus == 1 then ["herdr tab focus <tab>"] else [] end))
    }'
  exit 0
fi

[ -z "$footer" ] || printf '\n%s\n' "$footer" >>"$brief"

tab_id=""
pane_id=""
session_file=""
agent_addr="null"
focused=false

emit() {
  local status="$1" note="$2" session_title="${3:-}" code="${4:-}"
  jq -n --arg status "$status" --arg note "$note" --arg tab "$tab_id" \
    --arg pane "$pane_id" --arg sid "$session_id" --arg file "$session_file" \
    --arg title "$session_title" --arg code "$code" --argjson agent "$agent_addr" \
    --arg reply "$reply_addr" --arg brief "$brief" --arg scan "$secret_scan" \
    --argjson focused "$focused" '
    def nul: if . == "" then null else . end;
    {
      status: $status, tab_id: ($tab | nul), pane_id: ($pane | nul),
      session_id: $sid, session_file: ($file | nul),
      session_title: ($title | nul), session_code: ($code | nul),
      agent: $agent, reply_to: $reply, brief: $brief, secret_scan: $scan,
      focused: $focused, note: ($note | nul)
    }'
}

fail() {
  trap - ERR
  emit failed "$1"
  exit 1
}

created="$(herdr tab create --workspace "$workspace" --cwd "$cwd" --label "$title")" \
  || die "herdr tab create failed"
tab_id="$(jq -er '.result.tab.tab_id' <<<"$created" 2>/dev/null)" || tab_id=""
pane_id="$(jq -er '.result.root_pane.pane_id' <<<"$created" 2>/dev/null)" || pane_id=""
[ -n "$tab_id" ] && [ -n "$pane_id" ] \
  || fail "herdr tab create returned no tab or pane id: $created"

set -E
trap 'fail "unexpected failure (exit $?) at line $LINENO; the tab is left open"' ERR

omp_pid() {
  herdr pane process-info --pane "$pane_id" 2>/dev/null | jq -r --arg sid "$session_id" '
    [.result.process_info.foreground_processes[]?
     | select(.name == "omp" and ((has("cmdline") | not) or (.cmdline | tostring | contains($sid))))][0].pid // empty' 2>/dev/null || true
}

shell_idle() {
  local idle
  idle="$(herdr pane process-info --pane "$pane_id" 2>/dev/null | jq -r '
    .result.process_info | (.shell_pid != null and .foreground_process_group_id == .shell_pid)' 2>/dev/null || true)"
  [ "$idle" = true ]
}

pane_gone() {
  local out
  out="$(herdr pane get "$pane_id" 2>/dev/null)" && return 1
  out="$(herdr pane get "$pane_id" 2>&1 || true)"
  grep -q '"pane_not_found"' <<<"$out"
}

tab_focused() {
  local t p
  t="$(herdr tab get "$tab_id" 2>/dev/null | jq -r '.result.tab.focused | if type == "boolean" then tostring else "unknown" end' 2>/dev/null || true)"
  p="$(herdr pane get "$pane_id" 2>/dev/null | jq -r '.result.pane.focused | if type == "boolean" then tostring else "unknown" end' 2>/dev/null || true)"
  ! { [ "$t" = false ] && [ "$p" = false ]; }
}

herdr pane run "$pane_id" "$start_cmd" \
  || fail "herdr pane run failed; the tab is open with a shell"

started=$SECONDS
deadline=$((SECONDS + timeout))
status=""
while [ "$SECONDS" -lt "$deadline" ]; do
  if info="$(herdr agent get "$pane_id" 2>/dev/null)"; then
    status="$(jq -r '.result.agent.agent_status // empty' <<<"$info" 2>/dev/null || true)"
    session_file="$(jq -r '.result.agent.agent_session.value // empty' <<<"$info" 2>/dev/null || true)"
    [ "$status" != blocked ] || break
    if { [ "$status" = idle ] || [ "$status" = "done" ]; } \
      && [ -n "$session_file" ] && grep -q '"role":"assistant"' "$session_file" 2>/dev/null; then
      break
    fi
  elif pane_gone; then
    status=""
    fail "the pane is gone; the tab was closed before the first turn ended"
  fi
  if [ $((SECONDS - started)) -ge 60 ] && [ -z "$(omp_pid)" ] && shell_idle; then
    pane_gone && fail "the pane is gone; the tab was closed before the first turn ended"
    fail "omp is not running in the pane and its shell is idle after 60 s; the tab is left open with its shell"
  fi
  status=""
  sleep 1
done

agent_pid="$(omp_pid)"
[ -z "$agent_pid" ] || agent_addr="\"agent://$agent_pid\""

if [ "$status" = blocked ]; then
  emit blocked "the first turn is waiting for the person (an approval or a question); no /rename typed, tab keeps the label '$title'"
  exit 0
fi
if [ -z "$status" ]; then
  emit timed_out "the first turn did not end within $timeout s; no /rename typed, tab keeps the label '$title'; omp titles the session itself from its first reply"
  exit 0
fi

current_title() {
  head -n 1 "$session_file" 2>/dev/null | jq -r '.title // empty' 2>/dev/null || true
}

user_renames() {
  { grep '"type":"title_change"' "$session_file" 2>/dev/null || true; } | grep -c '"source":"user"' || true
}

still_ours() {
  [ -n "$(omp_pid)" ]
}

rename_to() {
  local before rename_deadline=$((SECONDS + 60))
  before="$(user_renames)"
  herdr pane run "$pane_id" "/rename $1" || return 1
  while [ "$SECONDS" -lt "$rename_deadline" ]; do
    if [ "$(user_renames)" -gt "$before" ]; then
      current_title
      return 0
    fi
    sleep 1
  done
  return 1
}

card_re='^([^[:space:][:alnum:][:punct:]]+) ([[:upper:][:digit:]]{1,6}): (.*)$'

auto_deadline=$((SECONDS + 30))
while [ "$SECONDS" -lt "$auto_deadline" ] && [ -z "$(current_title)" ]; do
  sleep 1
done
auto_title="$(current_title)"

skip_note=""
session_title=""
if ! still_ours; then
  fail "the pane no longer runs this session's omp; nothing typed"
elif tab_focused; then
  skip_note="the tab or pane was focused, or its focus could not be read, before the rename, so a person may be typing there; no /rename typed"
elif [[ "$auto_title" =~ $card_re ]]; then
  session_title="$(rename_to "${BASH_REMATCH[1]} ${BASH_REMATCH[2]}: $title")" || session_title=""
else
  session_title="$(rename_to "$title")" || session_title=""
  if [ -n "$session_title" ] && ! [[ "$session_title" =~ $card_re ]]; then
    if still_ours && ! tab_focused; then
      retried="$(rename_to "$title")" && [ -n "$retried" ] && session_title="$retried"
    fi
  fi
fi
if [ -n "$skip_note" ]; then
  auto_code=""
  if [[ "$auto_title" =~ $card_re ]]; then
    auto_code="${BASH_REMATCH[2]}"
    if still_ours && herdr tab rename "$tab_id" "$auto_code" >/dev/null; then
      skip_note="$skip_note; session_title and session_code are omp's own; tab renamed to that code"
    else
      skip_note="$skip_note; session_title and session_code are omp's own; tab keeps the label '$title'"
    fi
  else
    auto_title=""
    skip_note="$skip_note; omp derived no title with a card; tab keeps the label '$title'"
  fi
  trap - ERR
  emit rename_skipped "$skip_note" "$auto_title" "$auto_code"
  exit 0
fi
if [ -z "$session_title" ]; then
  emit renamed_unconfirmed "typed /rename but the transcript recorded no rename within 60 s; tab keeps the label '$title'"
  exit 0
fi

code=""
note=""
if [[ "$session_title" =~ $card_re ]]; then
  code="${BASH_REMATCH[2]}"
  if still_ours; then
    herdr tab rename "$tab_id" "$code" >/dev/null || note="herdr tab rename failed; tab keeps the label '$title'"
  else
    note="the pane no longer runs this session's omp; tab not renamed"
  fi
else
  note="omp derived no card after two renames; tab keeps the label '$title'"
fi

if [ "$focus" = 1 ]; then
  if still_ours && herdr tab focus "$tab_id" >/dev/null; then
    focused=true
  else
    note="${note:+$note; }tab not focused: its pane no longer runs this session's omp, or herdr tab focus failed"
  fi
fi

trap - ERR
emit ready "$note" "$session_title" "$code"
