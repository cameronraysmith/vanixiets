# shellcheck shell=bash
# Hook: Gate dangerous commands
# Returns permissionDecision "ask" for commands with external side effects,
# destructive potential, or arbitrary code execution capability.
# Commands not matching any pattern exit silently, falling through to the
# blanket Bash allow in the permission system.
#
# Companion hooks handle specific domains:
#   redirect-rm-to-rip: denies rm, redirects to rip (rm-improved)
#   gate-mutating-http: allows safe curl/wget GETs, asks for mutations
#
# PreToolUse:Bash (sync) -- reads JSON context from stdin.

# Without pipefail, which the packaged script starts with. grep -q and head
# leave once they have their answer. On a command longer than a pipe holds,
# the writer in front of them then fails, and a match would count as none.
set -eu +o pipefail

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
  cat << 'HELPEOF'
gate-dangerous-commands: PreToolUse hook returning "ask" for dangerous Bash commands.

Companion hooks (not listed here):
  redirect-rm-to-rip   denies rm, redirects to rip (rm-improved)
  gate-mutating-http   allows safe curl/wget GETs, asks for mutations

Gated patterns (each returns permissionDecision "ask"):

  Privilege escalation
    sudo *

  Git: destructive operations (matches through global options like -C, --no-pager)
    git [-C path] [--global-opts...] push --force|-f|--force-with-lease  (default ref only)
    git [-C path] [--global-opts...] push --mirror|--all
    git [-C path] [--global-opts...] push [remote] :branch   (delete refspec)
    git [-C path] [--global-opts...] push -d|--delete *
    git [-C path] [--global-opts...] reset --hard *
    git [-C path] [--global-opts...] clean *
    git [-C path] [--global-opts...] checkout [--] .
    git [-C path] [--global-opts...] restore [--staged] .
    git [-C path] [--global-opts...] branch -D *
    git [-C path] [--global-opts...] stash drop/clear

  Jujutsu: push (matches through global options like -R, --no-pager)
    jj [-R path] [--global-opts...] git push

  GitHub CLI: mutating operations
    gh api * (except actions/runs/*/logs)
    gh pr create/comment/merge/close/edit/review
    gh issue create/comment/merge/close/edit/review
    gh repo create/delete/rename
    gh release create/delete
    gh workflow run
    gh gist create

  Infrastructure mutation
    tofu/terraform apply/destroy
    kubectl apply/create/delete/exec
    helm install/upgrade/uninstall

  Deploys that a person answers for
    just host update-ask|repair *
    nix run ...#clan-update-ask|#fleet-repair, and either program by name

  Remote access
    ssh *
    scp *
    rsync *

  Container publishing
    docker/podman push *

  Process management
    pkill * / killall *          (all forms; they select processes by pattern)
    kill <target> where any target is not a literal numeric PID
      (variable, command substitution, glob, job spec, -f, or a pattern)
      (quoted strings, e.g. a search pattern containing 'kill', are not matched)
    xargs ... kill
    kill [-SIG] <numeric-pid>... and kill -0 * are not gated

  Destructive file operations (rm bypass vectors)
    find ... -delete
    find ... -exec rm
    xargs ... rm

  Raw writes and secure deletion
    dd *
    truncate *
    shred *

Patterns match commands at start-of-line or after shell operators (&&, ||, ;, |, $()).
Git patterns match through global options (-C, -c, --git-dir, --work-tree, --no-pager, etc.).
Jujutsu patterns match through global options (-R, --repository, --at-op, --no-pager, etc.).
Commands not matching any pattern fall through to blanket Bash allow.
HELPEOF
  exit 0
fi

INPUT=$(cat)

TOOL_INPUT=$(echo "$INPUT" | jq -r '.tool_input // empty')
if [ -z "$TOOL_INPUT" ]; then
  exit 0
fi

COMMAND=$(echo "$TOOL_INPUT" | jq -r '.command // ""')
if [ -z "$COMMAND" ]; then
  exit 0
fi

# Match a command token at start-of-line or after shell operators (&&, ||, ;, |, $())
cmd_match() {
  echo "$COMMAND" | grep -qE "(^|[;&|]\s*|&&\s*|\|\|?\s*|\\\$\(\s*)$1"
}

# Match git subcommand accounting for global options between 'git' and the subcommand.
# Without this, patterns like 'git push' are bypassed by 'git -C /path push'.
# Enumerates git global options explicitly because flags with vs without arguments
# cannot be distinguished by regex without knowing which is which.
git_cmd_match() {
  local flag_arg='-[Cc]\s+\S+|--git-dir(=|\s)\S+|--work-tree(=|\s)\S+|--namespace(=|\s)\S+|--exec-path(=|\s)\S+|--config-env(=|\s)\S+'
  local flag_no_arg='--no-pager|--bare|--paginate|-p|--no-replace-objects|--literal-pathspecs|--glob-pathspecs|--noglob-pathspecs|--icase-pathspecs|--no-optional-locks|--no-lazy-fetch'
  local git_opts="(\s+(${flag_arg}|${flag_no_arg}))*"
  echo "$COMMAND" | grep -qE "(^|[;&|]\s*|&&\s*|\|\|?\s*|\\\$\(\s*)git${git_opts}\s+$1"
}

# Match jj subcommand accounting for global options between 'jj' and the subcommand.
# Without this, patterns like 'jj git push' are bypassed by 'jj -R /path git push'.
jj_cmd_match() {
  local flag_arg='-R\s+\S+|--repository(=|\s)\S+|--at-op(eration)?(=|\s)\S+|--color(=|\s)\S+|--config(=|\s)\S+|--config-file(=|\s)\S+'
  local flag_no_arg='--no-pager|--quiet|--verbose|--debug|--ignore-working-copy'
  local jj_opts="(\s+(${flag_arg}|${flag_no_arg}))*"
  echo "$COMMAND" | grep -qE "(^|[;&|]\s*|&&\s*|\|\|?\s*|\\\$\(\s*)jj${jj_opts}\s+$1"
}

# Remove single- and double-quoted spans from the command text. Used only by
# the kill gate: shell operators inside a quoted search pattern (e.g. the `|`
# alternations of an rg pattern) are not command operators, so a `kill`
# appearing there is data, not a process-termination command. Escaped quote
# characters inside a span are not handled; this is the quoted-pattern shape
# only.
strip_quoted() {
  printf '%s' "$1" | sed -e "s/'[^']*'//g" -e 's/"[^"]*"//g'
}

# Return 0 only when every `kill` invocation in $COMMAND targets literal numeric
# PIDs, optionally after one signal flag (-9, -TERM, -s TERM, --signal=TERM).
# Anything else -- a variable, command substitution, glob, job spec, -f, or a
# bare pattern -- returns 1, because such a target can resolve to a process the
# author never identified. `kill -0` is exempt outright: it sends no signal and
# only probes liveness.
#
# Splits on shell operators with parameter expansion rather than a regex over the
# whole command, so a second segment (`ps ... ; kill ...`) cannot hide behind a
# safe-looking first one. Splitting on parens too means a `kill` nested inside a
# command substitution or subshell is inspected as its own segment, while the
# substitution supplying its argument (`kill $(pgrep x)`) still fails the
# literal-PID test.
kill_targets_are_explicit_pids() {
  local segments segment
  segments="${1//&&/$'\n'}"
  segments="${segments//||/$'\n'}"
  segments="${segments//;/$'\n'}"
  segments="${segments//|/$'\n'}"
  segments="${segments//&/$'\n'}"
  segments="${segments//(/$'\n'}"
  segments="${segments//)/$'\n'}"
  segments="${segments//\`/$'\n'}"

  local sig='-[0-9]{1,2}|-(SIG)?[A-Z]+[A-Z0-9]*|-s[[:space:]]+[A-Za-z0-9]+|--signal[[:space:]]*=?[[:space:]]*[A-Za-z0-9]+'
  local safe="^[[:space:]]*kill([[:space:]]+(${sig}))?([[:space:]]+[0-9]+)+[[:space:]]*\$"
  local probe='^[[:space:]]*kill[[:space:]]+(-0|-s[[:space:]]+0|--signal[[:space:]]*=?[[:space:]]*0)([[:space:]]|$)'

  while IFS= read -r segment; do
    printf '%s' "$segment" | grep -qE '^[[:space:]]*kill([[:space:]]|$)' || continue
    printf '%s' "$segment" | grep -qE "$probe" && continue
    printf '%s' "$segment" | grep -qE "$safe" || return 1
  done <<< "$segments"
  return 0
}

# Fire-and-forget NOTICE via ntfy-send when a relaxed gate arm permits an action
# that previously escalated. Backgrounded so PreToolUse stays sync-fast.
# Reads $COMMAND from outer scope; first arg is a short category label.
notify_permitted() {
  local category="$1"
  local brief repo_name
  brief=$(echo "$COMMAND" | head -c 200)
  repo_name=$(basename "$(git rev-parse --show-toplevel 2>/dev/null || pwd)")
  ntfy-send \
    "claude-code permitted ${category}: ${brief}" \
    "" \
    -H "Title: NOTICE: ${category}" \
    -H "Priority: low" \
    -H "Tags: information_source,${repo_name}" \
    >/dev/null 2>&1 &
}

# Inspect git push args (everything after 'push'); return 0 when the push is
# destructive enough to require approval.
# Escalates on: a force-flavored push (-f/--force/--force-with-lease) whose
# refspec names main, master, or the resolved default ref; a delete refspec in
# either the `:branch` or the `-d/--delete` form; and --mirror/--all, since
# --mirror deletes remote refs that are absent locally.
# Everything else auto-permits, including --force-with-lease to a task branch
# and ordinary pushes to the default ref. The first is the rebase-then-push flow
# every agent worker runs, where an "ask" is a hard stall; the repository's own
# merge helper performs the second to fast-forward main.
# A force-flavored push carrying no refspec is not escalated: which ref it
# rewrites depends on push.default and the checked-out branch, neither of which
# this hook can see.
push_is_destructive() {
  local args="$1"
  echo "$args" | grep -qE '(^|[[:space:]])(--mirror|--all)([[:space:]]|$)' && return 0
  echo "$args" | grep -qE '(^|[[:space:]])\+?:[^[:space:]]' && return 0
  echo "$args" | grep -qE '(^|[[:space:]])(-d|--delete)([[:space:]]|$)' && return 0
  if echo "$args" | grep -qE '(^|[[:space:]])(-f|--force|--force-with-lease)([[:space:]=]|$)'; then
    local default_ref
    default_ref=$(git symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null | sed 's|^origin/||' || true)
    default_ref="${default_ref:-main}"
    echo "$args" | grep -qE "(^|[[:space:]:/=])(${default_ref}|main|master)([[:space:]:/]|\$)" && return 0
  fi
  return 1
}

# Inspect jj git push args; return 0 if safe to auto-permit.
# Escalates on: bare push, --all-bookmarks/--deleted, --force*, or bookmark
# targeting main/master/trunk.
jj_push_is_safe() {
  local args="$1"
  [[ -z "${args// }" ]] && return 1
  echo "$args" | grep -qE '(^|[[:space:]])(--all-bookmarks\b|--deleted\b|--force-with-lease\b|-f\b|--force\b)' && return 1
  echo "$args" | grep -qE '(-b|--bookmark)([[:space:]=]+)(main|master|trunk)\b' && return 1
  return 0
}

REASON=""

# --- Privilege escalation ---
cmd_match 'sudo\s' && REASON="sudo requires approval"

# --- Git: push and destructive operations ---
# Uses git_cmd_match to handle global options (e.g. -C, --no-pager) between 'git' and subcommand.
# git push auto-permits with a NOTICE except for the destructive forms
# push_is_destructive names. Agent workers launched with permissions bypassed
# stall on a PreToolUse "ask", and the ordinary forms are unavoidable in normal
# work here, so for those the confirmation is traded for a notification.
# The match is over the raw command bytes, so a push performed inside a script
# is invisible to this arm: the tool call is the script name.
if [ -z "$REASON" ]; then
  if git_cmd_match 'push(\s|$)'; then
    PUSH_ARGS=$(echo "$COMMAND" | sed -nE 's/.*\bgit\b[^|;&>]*\bpush\b[[:space:]]*([^|;&>]*).*/\1/p')
    if push_is_destructive "$PUSH_ARGS"; then
      REASON="destructive git push requires approval"
    else
      notify_permitted "git push"
    fi
  fi
fi
if [ -z "$REASON" ]; then
  if jj_cmd_match 'git\s+push(\s|$)'; then
    JPUSH_ARGS=$(echo "$COMMAND" | sed -nE 's/.*\bjj\b[^|;&>]*\bgit[[:space:]]+push\b[[:space:]]*([^|;&>]*).*/\1/p')
    if jj_push_is_safe "$JPUSH_ARGS"; then
      notify_permitted "jj git push (non-default bookmark)"
    else
      REASON="jj git push requires approval"
    fi
  fi
fi
if [ -z "$REASON" ]; then
  git_cmd_match 'reset\s+--hard' && REASON="git reset --hard discards commits/changes"
fi
if [ -z "$REASON" ]; then
  git_cmd_match 'clean\s' && REASON="git clean removes untracked files"
fi
if [ -z "$REASON" ]; then
  git_cmd_match 'checkout( --)? \.' && REASON="git checkout . discards unstaged changes"
fi
if [ -z "$REASON" ]; then
  git_cmd_match 'restore( --staged)? \.' && REASON="git restore . discards or unstages all changes"
fi
if [ -z "$REASON" ]; then
  git_cmd_match 'branch\s+-D\s' && REASON="git branch -D force-deletes a branch"
fi
if [ -z "$REASON" ]; then
  git_cmd_match 'stash\s+(drop|clear)' && REASON="git stash drop/clear permanently loses stashed work"
fi

# --- GitHub CLI: mutating operations ---
if [ -z "$REASON" ]; then
  if cmd_match 'gh api\s'; then
    # Block gh api mutations that would bypass gated gh subcommands.
    # Read-only calls (bare endpoint, -X GET) pass through ungated.
    if echo "$COMMAND" | grep -qiE '(-X|--method)\s+(POST|PUT|PATCH|DELETE)\b'; then
      REASON="gh api with mutating HTTP method"
    elif echo "$COMMAND" | grep -qE '\s--input[\s=]'; then
      REASON="gh api with --input (implies mutation)"
    elif echo "$COMMAND" | grep -qE '\s(-f|-F|--raw-field)\s'; then
      if ! echo "$COMMAND" | grep -qiE '(-X|--method)\s+GET\b'; then
        REASON="gh api with field flags (defaults to POST)"
      fi
    fi
  fi
fi
if [ -z "$REASON" ]; then
  # gh pr create in canonical draft form (-d, -b "" or '', -B main|master) auto-permits
  # with NOTICE. All other gh pr/issue mutations escalate as before.
  if cmd_match 'gh pr create\b'; then
    has_draft=false
    has_empty_body=false
    targets_main=false
    echo "$COMMAND" | grep -qE '(^|[[:space:]])(-d|--draft)([[:space:]]|$)' && has_draft=true
    # No trailing anchor: `""` as two adjacent quote characters is unambiguous on
    # its own. `-b "body"` cannot match because content between the quotes breaks
    # adjacency. Trailing anchor (now removed) failed when `""` was followed by
    # `)` from a $(...) wrapper, e.g. PR_URL=$(gh pr create ... -b "").
    echo "$COMMAND" | grep -qE "(^|[[:space:]])(-b|--body)[[:space:]]+(\"\"|'')" && has_empty_body=true
    echo "$COMMAND" | grep -qE '(^|[[:space:]])(-B|--base)[[:space:]]+(main|master)([[:space:]]|$)' && targets_main=true
    if $has_draft && $has_empty_body && $targets_main; then
      notify_permitted "gh pr create (draft, base=main, empty body)"
    else
      REASON="gh pr create (non-canonical form) requires approval"
    fi
  elif cmd_match 'gh (pr|issue) (create|comment|merge|close|edit|review)\b'; then
    REASON="mutating gh pr/issue operation"
  fi
fi
if [ -z "$REASON" ]; then
  cmd_match 'gh repo (create|delete|rename)\b' && REASON="mutating gh repo operation"
fi
if [ -z "$REASON" ]; then
  cmd_match 'gh release (create|delete)\b' && REASON="mutating gh release operation"
fi
if [ -z "$REASON" ]; then
  cmd_match 'gh workflow run\b' && REASON="gh workflow run triggers CI"
fi
if [ -z "$REASON" ]; then
  cmd_match 'gh gist create\b' && REASON="gh gist create may expose code publicly"
fi

# --- Infrastructure mutation ---
if [ -z "$REASON" ]; then
  cmd_match '(tofu|terraform) (apply|destroy)' && REASON="infrastructure mutation"
fi
if [ -z "$REASON" ]; then
  cmd_match 'kubectl (apply|create|delete|exec)\s' && REASON="kubectl cluster mutation"
fi
if [ -z "$REASON" ]; then
  cmd_match 'helm (install|upgrade|uninstall)\s' && REASON="helm release mutation"
fi

# Both log in as root on a server with the person's login key and activate a
# system there, so they are the person's to start, never permitted with a NOTICE.
if [ -z "$REASON" ]; then
  if cmd_match 'just\s([^;&|]*\s)?(host|host::)\s*(update-ask|repair)(\s|$)' \
    || cmd_match 'nix(-stock)?\s([^;&|]*\s)?run\s[^;&|]*#(clan-update-ask|fleet-repair)\b' \
    || cmd_match '(bash\s+)?(\S*/)?(clan-update-ask|fleet-repair|host-update-ask\.sh)(\s|$)'; then
    REASON="a deploy by hand is the person's to run"
  fi
fi

# --- Remote access ---
# ssh/scp/rsync targeting fleet hosts (*.zt on ZeroTier, *.vanixiets.internal
# on the tincr mesh) auto-permit with NOTICE. All -J jump hosts (comma-list)
# must also be fleet hosts. Other destinations escalate.
if [ -z "$REASON" ]; then
  if cmd_match 'ssh\s'; then
    # Match ssh ... [user@]host.zt or host.vanixiets.internal (destination at end-of-token boundary)
    if echo "$COMMAND" | grep -qE '(^|[;&|]\s*|&&\s*|\|\|?\s*|\$\(\s*)ssh([[:space:]]+(-[A-Za-z][^[:space:]]*|-[A-Za-z][[:space:]]+[^[:space:]-][^[:space:]]*))*[[:space:]]+([A-Za-z0-9._-]+@)?[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)*(\.zt|\.vanixiets\.internal)([[:space:]]|$)'; then
      jump_ok=true
      if echo "$COMMAND" | grep -qE '(^|[[:space:]])-J[[:space:]]'; then
        for h in $(echo "$COMMAND" | sed -nE 's/.*[[:space:]]-J[[:space:]]+([^[:space:]]+).*/\1/p' | tr ',' ' '); do
          [[ "$h" =~ (\.zt|\.vanixiets\.internal)$ ]] || { jump_ok=false; break; }
        done
      fi
      if $jump_ok; then
        notify_permitted "ssh to fleet host"
      else
        REASON="ssh -J jump host not a fleet host"
      fi
    else
      REASON="remote shell access"
    fi
  fi
fi
if [ -z "$REASON" ]; then
  if cmd_match 'scp\s'; then
    # scp uses host:path syntax; permit when at least one fleet host: destination present
    if echo "$COMMAND" | grep -qE '(^|[[:space:]])([A-Za-z0-9._-]+@)?[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)*(\.zt|\.vanixiets\.internal):'; then
      notify_permitted "scp to/from fleet host"
    else
      REASON="remote file transfer"
    fi
  fi
fi
if [ -z "$REASON" ]; then
  if cmd_match 'rsync\s'; then
    # rsync uses host:path syntax (over ssh); permit when at least one fleet host: destination present
    if echo "$COMMAND" | grep -qE '(^|[[:space:]])([A-Za-z0-9._-]+@)?[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)*(\.zt|\.vanixiets\.internal):'; then
      notify_permitted "rsync to/from fleet host"
    else
      REASON="remote sync"
    fi
  fi
fi

# --- Container publishing ---
if [ -z "$REASON" ]; then
  cmd_match '(docker|podman) push\s' && REASON="container image push to registry"
fi

# --- Process management ---
# pkill and killall select processes by pattern, so they can reach processes the
# author never inspected -- on a host running sibling agent homes, that includes
# other agents' processes. `kill 1308` with a PID read off ps selects exactly the
# one process already identified. Gate the pattern selectors in every form, and
# gate `kill` only when a target is not a literal numeric PID.
if [ -z "$REASON" ]; then
  cmd_match '(pkill|killall)\s' && REASON="pattern-matched process termination"
fi
if [ -z "$REASON" ]; then
  KILL_VIEW=$(strip_quoted "$COMMAND")
  if printf '%s' "$KILL_VIEW" | grep -qE "(^|[;&|]\s*|&&\s*|\|\|?\s*|\\\$\(\s*)kill(\s|$)" && ! kill_targets_are_explicit_pids "$KILL_VIEW"; then
    REASON="process termination with a target that is not an explicit PID"
  fi
fi
if [ -z "$REASON" ]; then
  echo "$COMMAND" | grep -qE '(^|[|;&])\s*xargs\s.*\bkill\b' && REASON="xargs kill terminates processes selected upstream"
fi

# --- Destructive file operations (rm bypass vectors) ---
if [ -z "$REASON" ]; then
  echo "$COMMAND" | grep -qE 'find\s.*-delete' && REASON="find -delete removes files"
fi
if [ -z "$REASON" ]; then
  echo "$COMMAND" | grep -qE 'find\s.*-exec.*\brm\b' && REASON="find -exec rm removes files"
fi
if [ -z "$REASON" ]; then
  echo "$COMMAND" | grep -qE '(^|[|])\s*xargs\s.*\brm\b' && REASON="xargs rm removes files"
fi

# --- Raw writes and secure deletion ---
if [ -z "$REASON" ]; then
  cmd_match 'dd\s' && REASON="dd performs raw writes"
fi
if [ -z "$REASON" ]; then
  cmd_match 'truncate\s' && REASON="truncate zeroes out files"
fi
if [ -z "$REASON" ]; then
  cmd_match 'shred\s' && REASON="shred securely deletes files"
fi

# No match: exit silently, falls through to blanket Bash allow
if [ -z "$REASON" ]; then
  exit 0
fi

# Match found: notify before escalating to user approval
BRIEF=$(echo "$COMMAND" | head -c 200)
notify-permission-wait "Bash" "$BRIEF" &>/dev/null &

cat << EOF
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"$REASON"}}
EOF
exit 0
