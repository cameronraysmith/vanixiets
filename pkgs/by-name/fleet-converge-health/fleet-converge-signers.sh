# fleet-converge-signers <started with>
#
# Restarts comin when it started with something else than <started with>: on
# NixOS the identity of its unit in the activated system, which covers its
# configuration, its health check and its list of signers; on a Mac the store
# path of that list. comin reads all of it only when it starts. comin runs a
# switch as its own child, and another program may run one, so the restart
# waits until comin deploys nothing and no switch runs, however long that
# takes. FLEET_CONVERGE_SIGNERS_ROOT (prefixed to the paths read or written),
# _OS and _POST_AFTER (the seconds until a wait is posted) exist for the check.
if [ "$#" -ne 1 ]; then
  echo "usage: fleet-converge-signers <started with>" >&2
  exit 2
fi
wanted=$1
root=${FLEET_CONVERGE_SIGNERS_ROOT:-}
os=${FLEET_CONVERGE_SIGNERS_OS:-$(uname -s)}
lock=$root/var/log/deploy-record.jsonl.lock
last=$root/var/run/fleet-converge/signers
job=system/com.github.nlewo.comin
post=$root/etc/fleet-converge/post.json
health=$root/etc/fleet-converge/health.json
post_after=${FLEET_CONVERGE_SIGNERS_POST_AFTER:-1800}

# current: whether the running comin started with <started with>.
if [ "$os" = Darwin ]; then
  # comin's configuration names a fixed path here, so $last holds the list
  # comin last started with. Without it comin is taken to have started with
  # the present one: true after a boot, false at the activation that first
  # brings this program to a Mac where comin already runs, which then keeps
  # its list until it restarts. Enrolling a Mac has to handle that activation.
  running() { launchctl print "$job" >/dev/null 2>&1; }
  current() { [ ! -e "$last" ] || [ "$(cat "$last")" = "$wanted" ]; }
  restart() { launchctl kickstart -k "$job"; }
  remember() {
    mkdir -p "${last%/*}"
    printf '%s\n' "$wanted" >"$last"
  }
else
  running() {
    case $(systemctl show -P ActiveState comin.service) in
      inactive | failed) return 1 ;;
    esac
  }
  current() {
    local pid environment
    pid=$(systemctl show -P MainPID comin.service)
    environment=$(tr '\0' '\n' <"$root/proc/$pid/environ") || return 1
    grep -qxF -- "FLEET_CONVERGE_COMIN_UNIT=$wanted" <<<"$environment"
  }
  restart() { systemctl restart comin.service; }
  remember() { :; }
fi

# Whether switch-to-configuration holds its lock, read from the kernel's
# table: taking the lock, even for an instant, fails a switch starting then.
switching() {
  local file
  file=$(stat -c %i "$root/run/nixos/switch-to-configuration.lock" 2>/dev/null) &&
    grep -q " FLOCK .*:$file " "$root/proc/locks"
}

# Whether comin deploys nothing and no switch runs; $why says what a restart
# waits for. An unanswered status is not idle.
why=
idle() {
  local deployer
  deployer=$(timeout 10 comin status --json 2>/dev/null | jq -e .deployer 2>/dev/null) || {
    why="comin's status does not answer"
    return 1
  }
  jq -e '.is_deploying == false and .generation_to_deploy == null' <<<"$deployer" >/dev/null || {
    why="comin is busy with a deployment, running or queued"
    return 1
  }
  if switching; then
    why="a switch is running"
    return 1
  fi
}

# Post once, through the client /etc/fleet-converge/post.json names, that
# comin keeps what it started with. A failed post is tried again, a minute later at
# the default bound, and never ends the wait.
posted=
post_at=$post_after
report() {
  local host command topic token
  if host=$(jq -er .host "$health") &&
    command=$(jq -er .command "$post") &&
    topic=$(jq -er .topic "$post") &&
    token=$(jq -er .tokenFile "$post") &&
    NTFY_TOKEN_FILE=$token timeout 30 "$command" \
      "comin on $host still runs with its old configuration $((SECONDS / 60)) minutes after that changed: $why. Until it is restarted it checks releases the old way, and if the list of release keys changed, it accepts the old keys. It is restarted as soon as it deploys nothing and no switch runs. If that does not come, read \`comin status\` and comin's log on $host." \
      "$topic" -H "Priority: high" -H "Title: comin on $host still runs with its old configuration"; then
    posted=1
    echo "fleet-converge-signers: posted the wait: $why"
  else
    echo "fleet-converge-signers: could not post the wait: $why" >&2
    post_at=$((SECONDS + post_after / 30 + 1))
  fi
}

waiting=
while running && ! current 2>/dev/null; do
  if [ -z "$waiting" ]; then
    echo "fleet-converge-signers: comin started with something else than $wanted; restarting it once it deploys nothing and no switch runs"
    waiting=1
  fi
  if idle; then
    # fleet-converge-gate holds this lock from its judgement until comin shows
    # the accepted deployment as queued or started. Between the two comin
    # writes its store once and shows neither; the second read is a margin
    # over that write, not a guarantee. After a miss the deployment is
    # recorded and never activated, and the host stays behind until the next
    # release.
    exec 9>>"$lock"
    if ! flock -x -w 10 9; then
      why="another process holds the deploy record's lock"
    elif idle && sleep 1 && idle && ! current 2>/dev/null; then
      restart
      remember
      echo "fleet-converge-signers: restarted comin with $wanted"
      exit 0
    fi
    exec 9>&-
  fi
  if [ -z "$posted" ] && [ "$SECONDS" -ge "$post_at" ]; then
    report
  fi
  sleep 2
done
remember
