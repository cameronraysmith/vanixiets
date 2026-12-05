# fleet-deploy-watch <id> <activation-wait> <confirm-window> [<line>]     (NixOS)
# fleet-deploy-watch --arm <id> <activation-wait> <confirm-window> [<line>] (darwin, root)
# fleet-deploy-watch --run                                       (darwin, the job)
# fleet-deploy-watch --disarm                                    (darwin, root)
# fleet-deploy-watch --confirm <id> | --reject <id> <reason>     (root)
#
# Started on a target by the fleet deployer before it deploys (design D10),
# so it outlives the SSH connection and the activation: on NixOS through
# systemd-run, on darwin as the launchd job its configuration declares
# (/etc/fleet-deploy-watch, modules/system/fleet-deploy-target.nix), which
# `--arm` bootstraps into launchd's system domain, so it runs as root
# whichever user's session armed it (F84). One job per host: `--arm` fails
# while the job is loaded rather than replace it.
#
# The watcher records the running system, waits up to <activation-wait>
# seconds for /run/current-system to change, then up to <confirm-window>
# seconds for <dir>/<id>.confirmed, which the deployer writes as soon as it
# reaches the host again. Without it, the host returns to the recorded
# system: a new profile generation pointing at it, then its activation, which
# also writes a deploy record. A system that never changes ends the watcher
# without action. The confirmation ends it whenever it arrives, during the
# activation wait too, so a deploy of the running closure does not leave
# the watcher loaded for <activation-wait> seconds (F90).
#
# fleet-converge-health gives the watched id root's verdict on the host:
# `--confirm`, or `--reject`, which returns the host at once. The first of
# them and the window's end wins (<dir>/<id>.verdict). Given <line>, a JSON
# object, the watcher appends it with `kind` and `reason` when it returns,
# and once the host is back posts it at high priority as
# /etc/fleet-converge/post.json says, where that file exists.
#
# No `set -e`: the watcher unloads its own job on every path (finish) and
# never exits early on error.
#
# FLEET_DEPLOY_WATCH_ROOT (prefixed to every path the watcher reads or
# writes) and FLEET_DEPLOY_WATCH_OS (in place of `uname -s`) exist for
# checks.x86_64-linux.fleet-deploy-watch only. sudo, launchd and systemd-run
# start the watcher with neither set.
# FLEET_DEPLOY_WATCH_UID (in place of `id -u`) is for the checks too.
set -u

root=${FLEET_DEPLOY_WATCH_ROOT:-}
job=$root/etc/fleet-deploy-watch
domain='' label=''

if [ "${FLEET_DEPLOY_WATCH_OS:-$(uname -s)}" = Darwin ]; then
  dir=$root/var/run/fleet-deploy
  domain=$(cat "$job/domain")
  label=$(cat "$job/label")
else
  dir=$root/run/fleet-deploy
fi

# claim <id> <verdict> [<reason>]: link the whole verdict in place unless
# one is there.
claim() {
  tmp=$dir/.verdict.$$
  printf '%s\n%s\n' "$2" "${3:-}" >"$tmp" || return 1
  ln "$tmp" "$dir/$1.verdict" 2>/dev/null
  status=$?
  rm -f "$tmp"
  return "$status"
}

# verdict <id> <verdict> [<reason>]: the watched id's first verdict, from root.
verdict() {
  [ "${FLEET_DEPLOY_WATCH_UID:-$(id -u)}" = 0 ] || {
    echo "fleet-deploy-watch: a verdict must be given as root" >&2
    exit 1
  }
  [ "$(cat "$dir/watching" 2>/dev/null)" = "$1" ] || {
    echo "fleet-deploy-watch: $1 is not the watched id; nothing done" >&2
    exit 1
  }
  claim "$@" || {
    echo "fleet-deploy-watch: $1 already has the verdict $(head -n 1 "$dir/$1.verdict" 2>/dev/null); $2 refused" >&2
    exit 1
  }
  exit 0
}

case "${1:-}" in
  --arm)
    [ "$#" = 4 ] || [ "$#" = 5 ] || {
      echo "usage: fleet-deploy-watch --arm <id> <activation-wait> <confirm-window> [<rejected-line>]" >&2
      exit 2
    }
    [ "$(id -u)" = 0 ] || {
      echo "fleet-deploy-watch: --arm must run as root" >&2
      exit 1
    }
    if launchctl print "$domain/$label" >/dev/null 2>&1; then
      echo "fleet-deploy-watch: $label is already loaded in $domain (request $(cat "$dir/request" 2>/dev/null || echo unknown)); a deploy is in progress or its watcher did not finish" >&2
      exit 1
    fi
    install -d -m 0755 -o root -g wheel "$dir"
    printf '%s %s %s\n%s\n' "$2" "$3" "$4" "${5:-}" >"$dir/request"
    # launchd loads a plist only from a regular file owned by root and
    # writable by nobody else, not the /etc/static symlink.
    install -m 0644 -o root -g wheel "$job/job.plist" "$dir/job.plist"
    exec launchctl bootstrap "$domain" "$dir/job.plist"
    ;;
  --disarm)
    # The verdict stays, so a late one for the watched id is refused.
    id=$(cat "$dir/watching" 2>/dev/null) && [ -n "$id" ] && claim "$id" ended
    rm -f "$dir/request" "$dir/job.plist" "$dir/watching" "$dir"/*.confirmed
    launchctl bootout "$domain/$label"
    exit 0
    ;;
  --confirm)
    [ "$#" = 2 ] || {
      echo "usage: fleet-deploy-watch --confirm <id>" >&2
      exit 2
    }
    verdict "$2" confirmed
    ;;
  --reject)
    [ "$#" = 3 ] || {
      echo "usage: fleet-deploy-watch --reject <id> <reason>" >&2
      exit 2
    }
    verdict "$2" rejected "$3"
    ;;
  --run)
    {
      read -r id wait window
      IFS= read -r line || line=
    } <"$dir/request"
    ;;
  *)
    id=$1 wait=$2 window=$3 line=${4:-}
    ;;
esac

mkdir -p "$dir"
chmod 0755 "$dir"
for f in "$dir"/*.verdict "$dir"/*.confirmed; do
  case ${f##*/} in
    "$id".*) ;;
    *) rm -f "$f" ;;
  esac
done
echo "$id" >"$dir/watching"

# Every end, a stop by systemctl or launchctl included, closes the verdict
# before it stops watching, so a late one for this id is refused.
finish() {
  trap - TERM
  claim "$id" ended
  rm -f "$dir/$id.confirmed" "$dir/watching"
  if [ -n "$domain" ]; then
    rm -f "$dir/request" "$dir/job.plist"
    # Unloads this job, ending this process: the last step.
    launchctl bootout "$domain/$label"
  fi
  exit 0
}
trap finish TERM

# record <reason>: the rejected line, when the arm gave one.
rejected=
record() {
  [ -n "$line" ] || return 0
  rejected=$(jq -c --arg reason "$1" '. + {kind: "rejected", reason: $reason}' <<<"$line")
  deploy-record-append --file "$root/var/log/deploy-record.jsonl" "$rejected" ||
    echo "fleet-deploy-watch $id: could not append the rejected line"
}

# announce: the rejected line's one post, tried up to three times, after the
# host is back so a post cannot delay the rollback.
announce() {
  [ -n "$rejected" ] && [ -r "$root/etc/fleet-converge/post.json" ] || return 0
  post=$(cat "$root/etc/fleet-converge/post.json")
  title=$(jq -r '"\(.host) rejected main \((.commit // "?")[:12])"' <<<"$rejected")
  message=$(jq -r '"\(.host) returned to its previous system and will not take main \((.commit // "?")[:12]) (deploy \(.rejected[:12])) again: \(.reason). Fix it on main; a later commit converges. Details: /var/log/deploy-record.jsonl and the rollback watcher'"'"'s log on \(.host)."' <<<"$rejected")
  for attempt in 1 2 3; do
    if NTFY_TOKEN_FILE=$(jq -r .tokenFile <<<"$post") "$(jq -r .command <<<"$post")" \
      "$message" "$(jq -r .topic <<<"$post")" -H "Priority: high" -H "Title: $title"; then
      echo "fleet-deploy-watch $id: posted the rejection"
      return 0
    fi
    [ "$attempt" = 3 ] || sleep 5
  done
  echo "fleet-deploy-watch $id: could not post the rejection"
}

back() {
  nix-env -p "$root/nix/var/nix/profiles/system" --set "$before"
  if [ -n "$domain" ]; then
    "$before/activate"
  else
    "$before/bin/switch-to-configuration" switch
  fi
}

current() { readlink -f "$root/run/current-system"; }
given() { [ "$(head -n 1 "$dir/$id.verdict" 2>/dev/null)" = "$1" ]; }
# The deployer's confirmation is a verdict too, refused after another.
confirmed() { given confirmed || { [ -e "$dir/$id.confirmed" ] && claim "$id" confirmed; }; }
reason() { tail -n +2 "$dir/$id.verdict"; }

before=$(current)
echo "fleet-deploy-watch $id: watching $before as $(id -un)"
waited=0
while [ "$(current)" = "$before" ]; do
  # A deploy of the running closure never changes the link; its confirmation
  # ends the watcher as soon as it arrives (F90).
  if confirmed; then
    echo "fleet-deploy-watch $id: confirmed; the system did not change"
    finish
  fi
  if given rejected; then
    reason=$(reason)
    echo "fleet-deploy-watch $id: rejected ($reason); the system did not change"
    record "$reason"
    announce
    finish
  fi
  if [ "$waited" -ge "$wait" ]; then
    echo "fleet-deploy-watch $id: the system did not change within ${wait}s"
    finish
  fi
  sleep 5
  waited=$((waited + 5))
done

echo "fleet-deploy-watch $id: activated $(current); waiting ${window}s for confirmation"
waited=0
while ! confirmed; do
  if given rejected; then
    reason=$(reason)
    echo "fleet-deploy-watch $id: rejected ($reason); returning to $before"
    record "$reason"
    back
    announce
    finish
  fi
  # A verdict given meanwhile decides at the next turn.
  if [ "$waited" -ge "$window" ] && claim "$id" unconfirmed; then
    echo "fleet-deploy-watch $id: no confirmation; returning to $before"
    record "not confirmed within ${window}s of activation"
    back
    announce
    finish
  fi
  sleep 5
  waited=$((waited + 5))
done
echo "fleet-deploy-watch $id: confirmed"
finish
