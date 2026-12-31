# fleet-deploy-watch <id> <activation-wait> <confirm-window> [<line>]     (NixOS)
# fleet-deploy-watch --arm <id> <activation-wait> <confirm-window> [<line>] (darwin, root)
# fleet-deploy-watch --return <id> <release>                     (darwin, root)
# fleet-deploy-watch --run                                       (darwin, the job)
# fleet-deploy-watch --disarm                                    (darwin, root)
# fleet-deploy-watch --confirm <id> | --reject <id> <reason>     (root)
#
# Started on a target by the fleet deployer before it deploys (design D10),
# so it outlives the SSH connection and the activation: on NixOS through
# systemd-run, on darwin as the launchd job its configuration declares
# (/etc/fleet-deploy-watch, modules/system/fleet-deploy-watch.nix), which
# `--arm` bootstraps into launchd's system domain, so it runs as root
# whichever user's session armed it (F84). One job per host: `--arm` fails
# while the job is loaded rather than replace it.
#
# Whoever arms the watcher reads on the host, in the command that arms, the
# two systems to return to and passes them in the environment:
#   FLEET_DEPLOY_WATCH_RUNNING  readlink -f /run/current-system
#   FLEET_DEPLOY_WATCH_STARTUP  readlink -f /nix/var/nix/profiles/system
# A watcher that read them itself could start after the activation and take
# the new system for the old one. FLEET_DEPLOY_WATCH_RELEASE may name the
# system about to be activated, for a Mac's rejected activation (below). It
# reads the two itself only when given neither, since a
# deployer older than the variables passes none; given one, it refuses to
# start.
#
# The watcher waits up to <activation-wait> seconds for /run/current-system
# to differ from the running system it was given, then until the switch that
# changed it has ended, at most <switchWait> seconds, and then up to
# <confirm-window> seconds for <dir>/<id>.confirmed, which the deployer writes
# as soon as it reaches the host again. The window begins after the switch
# because whoever confirms starts to look at the host only then. So a host
# that lost its network in the switch stays unreachable for as long as the
# switch goes on, and for the window after it; a rejection is acted on at once.
# On darwin no lock shows a running activation, and the window begins when the
# running system changes.
# Without a confirmation, the host returns: the system it starts
# from is put back where it was, if it moved, and the system it ran is
# activated, which also writes a deploy record, without becoming the system
# it starts from; the two differ after a push that was confirmed, found
# unhealthy and left running. The new system's own switch can still run then,
# after a rejection or when it hangs, and a second one dies
# at once: each step waits for it, up to <returnWait> seconds for the whole
# return. The host counts as returned when it runs and starts from what it did
# before and that switch did not end badly; a unit that failed in it does not
# count. A system that never changes ends the watcher without action. The confirmation ends it whenever it arrives, during the
# activation wait too, so a deploy of the running closure does not leave
# the watcher loaded for <activation-wait> seconds (F90).
#
# fleet-converge-health gives the watched id root's verdict on the host:
# `--confirm`, or `--reject`, which returns the host at once. The first of
# them and the window's end wins (<dir>/<id>.verdict). Given <line>, a JSON
# object, the watcher appends it with `kind` and `reason` when it returns,
# and once the return has ended posts it as /etc/fleet-converge/post.json says,
# where that file exists: at high priority when the host is back, at urgent
# priority, with what the host runs, when it is not. The line says that the
# release was rejected and why, not that the host returned.
#
# nix-darwin links the running system last. An activation that failed before
# leaves /etc and jobs of the release under the old link, so a Mac's rejection
# returns it although that link did not change, when the release is known. And
# since an activation removes only the jobs of the system the link names, the
# return first links the release (back).
# An activation that has given no verdict by the end of <activation-wait> is
# posted once at high priority and left alone: an installer it runs may be
# half way, and ending it, or activating beside it, would do more harm.
#
# `--return` runs the job for a Mac that restarted while <id> was watched: it
# activates the system the Mac starts from, which a start has linked as the
# running one already. The verdict is given only when that
# ended well, so its caller sees whether to run it again.
#
# No `set -e`: the watcher unloads its own job on every path (finish) and
# never exits early on error.
#
# FLEET_DEPLOY_WATCH_ROOT (prefixed to every path the watcher reads or
# writes) and FLEET_DEPLOY_WATCH_OS (in place of `uname -s`) exist for
# checks.x86_64-linux.fleet-deploy-watch only. sudo, launchd and systemd-run
# start the watcher with neither set.
# FLEET_DEPLOY_WATCH_UID (in place of `id -u`) and
# FLEET_DEPLOY_WATCH_RETURN_WAIT (in place of returnWait and switchWait) are
# for the checks too.
set -u

running=${FLEET_DEPLOY_WATCH_RUNNING:-} startup=${FLEET_DEPLOY_WATCH_STARTUP:-}
release=${FLEET_DEPLOY_WATCH_RELEASE:-}
root=${FLEET_DEPLOY_WATCH_ROOT:-}
job=$root/etc/fleet-deploy-watch
domain='' label=''
# Longer than the 15 minutes the longest bounded unit start of the fleet may
# take, so an ordinary slow switch ends first; one that hangs does not hold
# the return for ever.
returnWait=${FLEET_DEPLOY_WATCH_RETURN_WAIT:-1200}
switchWait=$returnWait
# What switch-to-configuration ends with when a unit failed in the switch.
unitsFailed=4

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
    echo "fleet-deploy-watch: --confirm and --reject must run as root" >&2
    exit 1
  }
  [ "$(cat "$dir/watching" 2>/dev/null)" = "$1" ] || {
    echo "fleet-deploy-watch: $1 is not the deployment being watched; nothing changed" >&2
    exit 1
  }
  claim "$@" || {
    echo "fleet-deploy-watch: $1 already has the verdict $(head -n 1 "$dir/$1.verdict" 2>/dev/null); $2 refused" >&2
    exit 1
  }
  exit 0
}

# bothOrNeither: refuse one of the two systems without the other.
bothOrNeither() {
  if [ -n "$running" ] && [ -z "$startup" ]; then
    echo "fleet-deploy-watch: given FLEET_DEPLOY_WATCH_RUNNING without FLEET_DEPLOY_WATCH_STARTUP; not started" >&2
    exit 2
  elif [ -z "$running" ] && [ -n "$startup" ]; then
    echo "fleet-deploy-watch: given FLEET_DEPLOY_WATCH_STARTUP without FLEET_DEPLOY_WATCH_RUNNING; not started" >&2
    exit 2
  fi
}

case "${1:-}" in
  --arm | --return)
    if [ "$1" = --return ]; then
      [ "$#" = 3 ] || {
        echo "usage: fleet-deploy-watch --return <id> <release>" >&2
        exit 2
      }
      startup=$(readlink -f "$root/nix/var/nix/profiles/system")
      running=$startup
      release=$3
      set -- "$1" "$2" return 0
    fi
    [ "$#" = 4 ] || [ "$#" = 5 ] || {
      echo "usage: fleet-deploy-watch --arm <id> <activation-wait> <confirm-window> [<rejected-line>]" >&2
      exit 2
    }
    bothOrNeither
    [ "${FLEET_DEPLOY_WATCH_UID:-$(id -u)}" = 0 ] || {
      echo "fleet-deploy-watch: $1 must run as root" >&2
      exit 1
    }
    if launchctl print "$domain/$label" >/dev/null 2>&1; then
      echo "fleet-deploy-watch: $label is already loaded in $domain (request $(cat "$dir/request" 2>/dev/null || echo unknown)); a deploy is in progress or its watcher did not finish" >&2
      exit 1
    fi
    install -d -m 0755 -o root -g wheel "$dir"
    printf '%s %s %s\n%s\n%s\n%s\n%s\n' "$2" "$3" "$4" "${5:-}" "$running" "$startup" "$release" >"$dir/request"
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
      IFS= read -r running || running=
      IFS= read -r startup || startup=
      IFS= read -r release || release=
    } <"$dir/request"
    ;;
  *)
    id=$1 wait=$2 window=$3 line=${4:-}
    bothOrNeither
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
# A Mac with its lid closed wakes only for moments, too short for a health
# check or a return. This ends with the watcher and holds on mains power only.
[ -z "$domain" ] || "${FLEET_DEPLOY_WATCH_CAFFEINATE:-/usr/bin/caffeinate}" -s -w $$ &

# Every end, a stop by systemctl or launchctl included, closes the verdict
# before it stops watching, so a late one for this id is refused. A failed
# return leaves it open: finish open.
finish() {
  trap - TERM
  [ "${1:-}" = open ] || claim "$id" ended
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
    echo "fleet-deploy-watch $id: could not append the rejected entry to the deploy record"
}

# announce [stayed]: the rejected line's one post, tried up to three times,
# after the return so a post cannot delay it; `stayed` for a host the release
# never changed. back sets $left and $state for a host that did not return.
announce() {
  local priority=high verb="rejected" did=${left:-returned to its previous system}
  [ -n "$rejected" ] && [ -r "$root/etc/fleet-converge/post.json" ] || return 0
  post=$(cat "$root/etc/fleet-converge/post.json")
  [ "${1:-}" != stayed ] || did="kept its current system"
  [ -z "$left" ] || priority=urgent verb="FAILED to roll back"
  title=$(jq -r --arg verb "$verb" '"\(.host) \($verb) main \((.commit // "?")[:12])"' <<<"$rejected")
  message=$(jq -r --arg did "$did" --arg state "$state" '"\(.host) rejected main \((.commit // "?")[:12]) (release \(.rejected[:12])): \(.reason). It \($did) and will not deploy this commit again. \($state)Release a newer commit that fixes the problem. Details on \(.host): /var/log/deploy-record.jsonl and the rollback watcher'"'"'s log."' <<<"$rejected")
  send "the rejection"
}

# unfinished: the one post for a Mac whose activation did not end.
unfinished() {
  local priority=high did
  did="has not finished after $((wait / 60)) minutes, and nothing was rolled back"
  echo "fleet-deploy-watch $id: the activation of $release $did"
  [ -r "$root/etc/fleet-converge/post.json" ] || return 0
  post=$(cat "$root/etc/fleet-converge/post.json")
  title=$(jq -r '"\(.host) has not finished activating main \((.commit // "?")[:12])"' <<<"$line")
  message=$(jq -r --arg did "$did" '"\(.host): the activation of main \((.commit // "?")[:12]) (release \(.rejected[:12])) \($did). Check the Mac and stop the installer that is still running. Then run `just activate --main` on the Mac itself, or `just host update-ask \(.host)`. Log on \(.host): /var/log/comin.log."' <<<"$line")
  send "the unfinished activation"
}

# send <what>: $message under $title at $priority, tried up to three times.
send() {
  for attempt in 1 2 3; do
    if NTFY_TOKEN_FILE=$(jq -r .tokenFile <<<"$post") "$(jq -r .command <<<"$post")" \
      "$message" "$(jq -r .topic <<<"$post")" -H "Priority: $priority" -H "Title: $title"; then
      echo "fleet-deploy-watch $id: posted $1"
      return 0
    fi
    [ "$attempt" = 3 ] || sleep 5
  done
  echo "fleet-deploy-watch $id: could not post $1"
}

current() { readlink -f "$root/run/current-system"; }
starts() { readlink -f "$root/nix/var/nix/profiles/system"; }

# turn <switch-to-configuration> <action>: its status, once no other switch
# runs, and again while another one took the lock first, until $returnBy.
turn() {
  while :; do
    while switching; do
      [ "$SECONDS" -lt "$returnBy" ] || {
        echo "fleet-deploy-watch $id: another switch still runs after ${returnWait}s; $1 $2 not run"
        return 1
      }
      sleep 1
    done
    "$@" >"$dir/.switch" 2>&1
    status=$?
    cat "$dir/.switch"
    if [ "$status" = 0 ] || ! grep -qxF "Could not acquire lock" "$dir/.switch" || [ "$SECONDS" -ge "$returnBy" ]; then
      return "$status"
    fi
    sleep 1
  done
}

# The start-up system first, so a host that restarts during the return
# already starts from the right one. A switch once started has no bound, on
# purpose: a return cut half way would leave the host on neither system.
# readlink -f of a profile that does not exist prints the profile's own path,
# which no system can be put back to.
left='' state=''
back() {
  local restart="A restart boots $startup." partly='' now switched
  returnBy=$((SECONDS + returnWait))
  if [ "$(starts)" = "$startup" ]; then
    echo "fleet-deploy-watch $id: the boot default is still $startup"
  elif [ "$startup" = "$root/nix/var/nix/profiles/system" ]; then
    echo "fleet-deploy-watch $id: the host had no system profile when this watcher was armed; the one it has now stays"
    restart="A restart boots $(starts)."
  else
    echo "fleet-deploy-watch $id: restoring the boot default to $startup"
    { nix-env -p "$root/nix/var/nix/profiles/system" --set "$startup" &&
      { [ -n "$domain" ] || turn "$startup/bin/switch-to-configuration" boot; }; } || {
      left="could not restore its boot default"
      restart="It is not certain which system a restart boots; it should be $startup."
    }
  fi
  # A switch relinks the running system before it has moved the units, so the
  # link alone does not show a return. Its status does, except that a unit that
  # failed is no fault of the return; that status also replaces the one of a
  # failed activation script, which the output still names.
  if [ -n "$domain" ]; then
    [ ! -d "$release" ] || ln -sfn "$release" "$root/run/current-system"
    "$before/activate"
    switched=$?
  else
    turn "$before/bin/switch-to-configuration" test
    switched=$?
    if [ "$switched" = "$unitsFailed" ] && ! grep -qxF "Failed to run activate script" "$dir/.switch"; then
      switched=0
    fi
  fi
  now=$(current)
  if [ "$now" != "$before" ]; then
    left="did NOT return to its previous system"
  elif [ "$switched" != 0 ]; then
    left="is back on its previous system only in part"
    partly="The switch back did not end well (status $switched), so some units may still be the release's. "
  fi
  if [ -n "$left" ]; then
    state="It runs $now. $partly$restart "
    echo "fleet-deploy-watch $id: the host $left. $state"
  else
    echo "fleet-deploy-watch $id: returned to $before"
  fi
}

given() { [ "$(head -n 1 "$dir/$id.verdict" 2>/dev/null)" = "$1" ]; }
# The deployer's confirmation is a verdict too, refused after another.
confirmed() { given confirmed || { [ -e "$dir/$id.confirmed" ] && claim "$id" confirmed; }; }
reason() { tail -n +2 "$dir/$id.verdict"; }

if [ -z "$running" ]; then
  running=$(current)
  startup=$(starts)
fi
before=$running
if [ "$wait" = return ]; then
  echo "fleet-deploy-watch $id: the host restarted while this release was watched; activating $before"
  back
  [ -z "$left" ] || finish open
  finish
fi
echo "fleet-deploy-watch $id: watching as $(id -un); a rollback restores $before and the boot default $startup"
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
    if [ -n "$domain" ] && [ -d "$release" ] && [ "$release" != "$before" ]; then
      echo "fleet-deploy-watch $id: rejected ($reason); its activation did not end, returning to $before"
      record "$reason"
      back
      announce
      finish
    fi
    echo "fleet-deploy-watch $id: rejected ($reason); the system did not change"
    record "$reason"
    announce stayed
    finish
  fi
  if [ "$waited" -ge "$wait" ]; then
    # Claimed first: a verdict given just now decides at the next turn.
    if [ -n "$domain" ] && [ -n "$line" ] && [ -d "$release" ] && [ "$release" != "$before" ]; then
      claim "$id" ended || continue
      unfinished
      finish
    fi
    echo "fleet-deploy-watch $id: the system did not change within ${wait}s"
    finish
  fi
  sleep 5
  waited=$((waited + 5))
done

echo "fleet-deploy-watch $id: activated $(current)"
waited=0 began=''
switchBy=$((SECONDS + switchWait))
while ! confirmed; do
  if given rejected; then
    reason=$(reason)
    echo "fleet-deploy-watch $id: rejected ($reason); returning to $before"
    record "$reason"
    back
    announce
    finish
  fi
  if [ -z "$began" ]; then
    if ! switching; then
      began="after its switch ended"
    elif [ "$SECONDS" -ge "$switchBy" ]; then
      began="after its switch had run for ${switchWait}s without an end"
    fi
    [ -z "$began" ] || echo "fleet-deploy-watch $id: waiting ${window}s for confirmation, $began"
  fi
  # A verdict given meanwhile decides at the next turn.
  if [ -n "$began" ] && [ "$waited" -ge "$window" ] && claim "$id" unconfirmed; then
    echo "fleet-deploy-watch $id: no confirmation; returning to $before"
    record "not confirmed within ${window}s $began"
    back
    announce
    finish
  fi
  sleep 5
  [ -z "$began" ] || waited=$((waited + 5))
done
echo "fleet-deploy-watch $id: confirmed"
finish
