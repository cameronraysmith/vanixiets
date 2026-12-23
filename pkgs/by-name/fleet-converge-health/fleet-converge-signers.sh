# fleet-converge-signers <allowed-signers file>
#
# Restarts comin when it read another list than <allowed-signers file>, the
# store path of the activated system's; comin reads its list only when it
# starts. comin runs a switch as its own child, so the restart waits until
# comin deploys nothing, however long that takes. FLEET_CONVERGE_SIGNERS_ROOT
# (prefixed to the paths read or written), _OS and _POST_AFTER (the seconds
# until a wait is posted) exist for the check.
if [ "$#" -ne 1 ]; then
  echo "usage: fleet-converge-signers <allowed-signers file>" >&2
  exit 2
fi
signers=$1
root=${FLEET_CONVERGE_SIGNERS_ROOT:-}
os=${FLEET_CONVERGE_SIGNERS_OS:-$(uname -s)}
lock=$root/var/log/deploy-record.jsonl.lock
last=$root/var/run/fleet-converge/signers
job=system/com.github.nlewo.comin
post=$root/etc/fleet-converge/post.json
health=$root/etc/fleet-converge/health.json
post_after=${FLEET_CONVERGE_SIGNERS_POST_AFTER:-1800}

# current: whether the running comin read <allowed-signers file>.
if [ "$os" = Darwin ]; then
  # comin's configuration names a fixed path here, so $last holds the list
  # comin last started with. Without it comin is taken to have started with
  # the present one: true after a boot, false at the activation that first
  # brings this program to a Mac where comin already runs, which then keeps
  # its list until it restarts. Enrolling a Mac has to handle that activation.
  running() { launchctl print "$job" >/dev/null 2>&1; }
  current() { [ ! -e "$last" ] || [ "$(cat "$last")" = "$signers" ]; }
  restart() { launchctl kickstart -k "$job"; }
  remember() {
    mkdir -p "${last%/*}"
    printf '%s\n' "$signers" >"$last"
  }
else
  running() {
    case $(systemctl show -P ActiveState comin.service) in
      inactive | failed) return 1 ;;
    esac
  }
  current() {
    local pid config
    pid=$(systemctl show -P MainPID comin.service)
    config=$(tr '\0' '\n' <"$root/proc/$pid/cmdline" | sed -n '/^--config$/{n;p;}') || return 1
    [ -n "$config" ] && grep -qF -- "$signers" "$config"
  }
  restart() { systemctl restart comin.service; }
  remember() { :; }
fi

# Whether comin deploys nothing; $why says what a restart waits for. An
# unanswered status is not idle.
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
}

# Post once, through the client /etc/fleet-converge/post.json names, that
# comin keeps the old list. A failed post is tried again, a minute later at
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
      "comin on $host still accepts the old list of release keys $((SECONDS / 60)) minutes after the list changed: $why. It is restarted with the new list as soon as it deploys nothing. If that does not come, read \`comin status\` and comin's log on $host." \
      "$topic" -H "Priority: high" -H "Title: $host still accepts the old release keys"; then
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
    echo "fleet-converge-signers: comin read another allowed-signers list than $signers; restarting it once it deploys nothing"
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
      echo "fleet-converge-signers: restarted comin with $signers"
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
