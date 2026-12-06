#!/usr/bin/env bash
# shellcheck shell=bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: omp-peers [-w | --watch] [-n | --interval <seconds>] [<dir>]

Lists the interactive omp sessions whose working directory is <dir> (default:
the current directory), one per line: PID, omp version, model, context use,
account, session id, session title. These are the PIDs agent://peers reports
from inside a session in that directory, with the session each one is on now.

The version is the one in the Nix store name of the executable the process
runs (/nix/store/<hash>-omp-<version>/...), as lsof reports it, so a session
started before an upgrade shows the version it still runs; a process whose
executable is not such a store path shows a dash.

The session is the top-level session file the process holds open, directly or
through a subagent file in that session's directory; with several, the one
written last. A process holding none shows the session id its newest log under
~/.omp/logs names when that log names exactly one, and a dash otherwise. The
rest comes from that session's file under ~/.omp/agent/sessions: the
title from its first line, the model from its latest model change, the context
use from its latest assistant turn's prompt tokens against the model's context
window (as of that turn, so it lags a turn in progress), and the account from
the stored credential that turn was sent with. The account is the number omp
shows for it (/usage reset), and is blank when the provider has a single OAuth
account or the session uses an API key. Model names and context windows come
from ~/.omp/agent/models.db and accounts from ~/.omp/agent/agent.db, both opened
read-only. A session that has saved no messages has no file yet and shows as
untitled, with a dash for what is unknown.

Colour follows Catppuccin Mocha when stdout is a terminal and NO_COLOR is unset.

  -w, --watch                 Keep the listing open, redrawing it in place on
                              the terminal's alternate screen; Ctrl-C exits.
  -n, --interval <seconds>    Seconds between redraws (default 3, fractions
                              allowed); implies --watch.

Exit status: 0 on a listing, 2 on a usage error.
EOF
}

readonly omp_home=$HOME/.omp

omp_main_pids() {
  ps -Ao pid=,args= | awk '$2 ~ /(^|\/)omp$/ && $3 !~ /^__omp_worker/ { print $1 }'
}

# Prints, for each omp process whose working directory is $1, its pid, the
# version its executable's store path names, and the top-level session files
# it holds open, tab-separated. In-process subagents write
# <session>/<agent>.jsonl and log under their own session ids, so the open
# files, not the log, say which session is the main one. The version comes
# from the running executable, never from the omp on PATH.
omp_processes() {
  local pids
  pids=$(omp_main_pids | paste -sd , -)
  [[ -n $pids ]] || return 0
  { lsof -p "$pids" -Fpfn 2>/dev/null || true; } | awk -v dir="$1" -v prefix="$omp_home/agent/sessions/" '
    BEGIN { plen = length(prefix) }
    /^p/ { pid = substr($0, 2); order[++n] = pid; next }
    /^f/ { fd = substr($0, 2); next }
    /^n/ {
      name = substr($0, 2)
      if (fd == "cwd") { cwd[pid] = name; next }
      if (fd == "txt") { if (!(pid in exe)) exe[pid] = name; next }
      if (substr(name, 1, plen) != prefix) next
      k = split(substr(name, plen + 1), part, "/")
      if (part[2] ~ /^\./) next
      if (k == 2 && part[2] ~ /_[0-9a-f-]{36}\.jsonl$/) main = part[2]
      else if (k >= 3 && part[2] ~ /_[0-9a-f-]{36}$/) main = part[2] ".jsonl"
      else next
      main = prefix part[1] "/" main
      if (!((pid, main) in seen)) { seen[pid, main] = 1; mains[pid] = mains[pid] "\t" main }
    }
    END {
      for (i = 1; i <= n; i++) {
        p = order[i]
        if (cwd[p] != dir) continue
        version = match(exe[p], /^\/nix\/store\/[0-9a-z]{32}-omp-([^\/]+)\//, m) ? m[1] : "-"
        print p "\t" version mains[p]
      }
    }
  '
}

newest_log() {
  local -a logs=("$omp_home"/logs/omp.*."$1".log)
  [[ -e ${logs[0]} ]] && printf '%s\n' "${logs[-1]}"
  return 0
}

sole_session_in_log() {
  [[ -n $1 ]] || return 0
  local ids
  ids=$(grep -o '"sessionId":"[^"]*"' "$1" | cut -d '"' -f 4 | sort -u)
  [[ -n $ids && $ids != *$'\n'* ]] && printf '%s\n' "$ids"
  return 0
}

title_in() {
  [[ -n $1 ]] || return 0
  head -n 1 "$1" | jq -r 'select(.type == "title") | .title // empty'
}

# The anchor rule follows omp's getContextUsage: the newest assistant turn that
# neither aborted nor failed and reported prompt usage, unless a compaction
# came after it.
# shellcheck disable=SC2016
readonly state_filter='
  def prompt:
    (.contextSnapshot.promptTokens // .usage.contextTokens
      // ((.usage.input // 0) + (.usage.cacheRead // 0) + (.usage.cacheWrite // 0)))
    - (.contextSnapshot.historyRewriteTokensRemoved // 0);
  [inputs | fromjson?] as $entries
  | ([$entries[] | select(.type == "model_change")] | last) as $change
  | ([$entries[] | select(.type == "compaction")] | last) as $compaction
  | [$entries[] | select(.type == "message" and .message.role == "assistant")] as $turns
  | ([$turns[] | select(.message.stopReason != "aborted" and .message.stopReason != "error"
      and .message.usage != null and (.message | prompt) > 0)] | first) as $anchor
  | ([$turns[] | select(.message.credentialId != null)] | first | .message) as $metered
  | [
      $change.model // ($turns[0].message | if . then "\(.provider)/\(.model)" else "" end),
      (if $compaction != null and ($anchor == null or $anchor.timestamp < $compaction.timestamp)
        then $compaction.tokensAfter else ($anchor.message | if . then prompt else null end) end) // "",
      $metered.provider // "",
      $metered.credentialId // ""
    ]
  | @tsv'

readonly assistant_line='^\{"type":"message",.{0,160}"message":\{"role":"assistant"'

session_state() {
  if [[ -z $1 ]]; then
    printf '\t\t\t\n'
    return 0
  fi
  # Under a UTF-8 locale the bounded repeat costs ten times as much per line.
  {
    LC_ALL=C grep -E '^\{"type":"(model_change|compaction)"' "$1" || true
    tac "$1" | LC_ALL=C grep -m 16 -E "$assistant_line" || true
  } | jq -nRr "$state_filter"
}

model_catalog() {
  sqlite3 -separator $'\t' "file:$omp_home/agent/models.db?immutable=1" "
    select m.value ->> 'provider', m.value ->> 'id', m.value ->> 'name', m.value ->> 'contextWindow'
    from model_cache c, json_each(c.models) m
    where c.updated_at = (select max(updated_at) from model_cache d where d.provider_id = c.provider_id)
  " 2>/dev/null || true
}

pooled_accounts() {
  sqlite3 -separator $'\t' "file:$omp_home/agent/agent.db?immutable=1" "
    select provider, id from auth_credentials
    where credential_type = 'oauth' and disabled_cause is null and provider in (
      select provider from auth_credentials
      where credential_type = 'oauth' and disabled_cause is null
      group by provider having count(*) > 1)
  " 2>/dev/null || true
}

annotate() {
  awk '
    BEGIN { FS = "\t"; OFS = "\037" }
    FILENAME == ARGV[1] { name[$1 "/" $2] = $3; window[$1 "/" $2] = $4; next }
    FILENAME == ARGV[2] { pooled[$1 "/" $2] = 1; next }
    {
      model = $4; shown = "-"; ctx = "-"; acct = "-"
      if (model != "") {
        shown = (model in name) ? name[model] : substr(model, index(model, "/") + 1)
        sub(/^Claude /, "", shown)
        if ($5 != "" && window[model] > 0) ctx = sprintf("%.1f%%", 100 * $5 / window[model])
        acct = (($6 "/" $7) in pooled) ? $7 : ""
      }
      print $1, $2, $3, shown, ctx, acct, $8
    }
  ' <(model_catalog) <(pooled_accounts) -
}

describe() {
  local pid version sid file held_line candidate
  local -a held
  while IFS=$'\t' read -r pid version held_line; do
    IFS=$'\t' read -r -a held <<<"$held_line"
    file=${held[0]-}
    for candidate in "${held[@]:1}"; do
      [[ $candidate -nt $file ]] && file=$candidate
    done
    if [[ -n $file ]]; then
      sid=${file##*_}
      sid=${sid%.jsonl}
    else
      sid=$(sole_session_in_log "$(newest_log "$pid")")
    fi
    printf '%s\t%s\t%s\t%s\t%s\n' "$pid" "$version" "${sid:--}" "$(session_state "$file")" "$(title_in "$file")"
  done | annotate
}

render() {
  local header pid sid none text reset
  if [[ $1 == color ]]; then
    header=$'\e[1;38;2;166;173;200m'
    pid=$'\e[38;2;250;179;135m'
    sid=$'\e[38;2;127;132;156m'
    text=$'\e[38;2;205;214;244m'
    none=$'\e[3;38;2;108;112;134m'
    reset=$'\e[0m'
  fi
  printf '%s%-7s %-7s %-12s %6s %4s %-36s %s%s\n' "${header-}" PID VER MODEL CTX ACCT SESSION TITLE "${reset-}"
  local p v m c a s t
  while IFS=$'\037' read -r p v s m c a t; do
    if [[ -n $t ]]; then
      t=${text-}$t
    else
      t="${none-}(untitled or not yet saved)"
    fi
    printf '%s%-7s %s%-7s %-12s %6s %4s %s%-36s %s%s\n' \
      "${pid-}" "$p" "${text-}" "$v" "$m" "$c" "$a" "${sid-}" "$s" "$t" "${reset-}"
  done
}

wants_color() {
  [[ -t 1 && -z ${NO_COLOR-} ]]
}

listing() {
  omp_processes "$1" | describe | render "$2"
}

watch_listing() {
  local dir=$1 mode=$2 interval=$3 frame footer
  trap 'printf "\e[?25h\e[?1049l"' EXIT
  trap 'exit 0' INT TERM
  printf '\e[?1049h\e[?25l'
  while :; do
    frame=$(listing "$dir" "$mode")
    footer="Every ${interval}s · $(date +%T) · Ctrl-C exits"
    [[ $mode == color ]] && footer=$'\e[38;2;108;112;134m'$footer$'\e[0m'
    printf '\e[H%s\e[K\n\e[K\n%s\e[K\e[J' "${frame//$'\n'/$'\e[K\n'}" "$footer"
    sleep "$interval"
  done
}

usage_error() {
  printf 'omp-peers: %s\n' "$1" >&2
  usage >&2
  exit 2
}

main() {
  local watch=false interval=3 dir=
  while (($#)); do
    case $1 in
      -h | --help) usage; return 0 ;;
      -w | --watch) watch=true ;;
      -n | --interval)
        (($# >= 2)) || usage_error "$1 needs a number of seconds"
        interval=$2 watch=true
        shift
        ;;
      --interval=*) interval=${1#*=} watch=true ;;
      -*) usage_error "unknown option $1" ;;
      *)
        [[ -z $dir ]] || usage_error "more than one directory given"
        dir=$1
        ;;
    esac
    shift
  done
  [[ $interval =~ ^[0-9]*\.?[0-9]+$ && $interval =~ [1-9] ]] ||
    usage_error "interval must be a positive number of seconds, not '$interval'"
  dir=$(realpath "${dir:-$PWD}")
  local mode=plain
  wants_color && mode=color
  if $watch; then
    watch_listing "$dir" "$mode" "$interval"
  else
    listing "$dir" "$mode"
  fi
}

main "$@"
