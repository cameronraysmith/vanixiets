usage() {
  cat <<'EOF'
cluster-test test NAME [--again]   run the test vmTests.<system>.cluster-NAME
cluster-test up NAME               start its machines and leave them running

NAME is local, from-git, from-git-cilium or from-git-stream. The system is the
one of the computer this runs on: aarch64-darwin on a Mac, x86_64-linux on
Linux with /dev/kvm. A test that has passed is not run again without --again.
The whole output goes to logs/cluster/NAME-<time>.log.
EOF
}

die() {
  printf 'cluster-test: %s\n' "$1" >&2
  exit "${2:-1}"
}

command=${1:-}
case $command in
  -h | --help | help)
    usage
    exit 0
    ;;
  test | up) ;;
  *)
    usage >&2
    exit 2
    ;;
esac
name=${2:-}
[[ $name =~ ^[a-z0-9-]+$ ]] || {
  usage >&2
  exit 2
}
shift 2
again=
for arg; do
  case $arg in
    --again) [ "$command" = test ] || die "--again belongs to test" 2; again=1 ;;
    *) die "unknown argument $arg" 2 ;;
  esac
done

nix=$(command -v nix-stock || command -v nix) || die "nix is not on PATH"
build=("$nix" --accept-flake-config build --no-warn-dirty -L --no-link --print-out-paths)
case $(uname -sm) in
  'Darwin arm64')
    system=aarch64-darwin
    ;;
  'Linux x86_64')
    system=x86_64-linux
    [ -w /dev/kvm ] || die "this computer gives you no /dev/kvm, which the test's machines need"
    # The machines run here, not on a remote builder.
    build+=(--builders '')
    if locked=$(command -v nix-build-locked); then
      build=("$locked" "${build[@]}")
    fi
    ;;
  *) die "the tests run on a Mac with Apple silicon or on x86_64 Linux" ;;
esac

root=$(vanixiets-root) || die "run this in a checkout of the repository"
cd "$root"
mkdir -p logs/cluster
log=logs/cluster/$name-$(date +%Y%m%d-%H%M%S).log
: >"$log"
ln -sfn "$(basename "$log")" "logs/cluster/latest.log"

duration() { printf '%d min %02d s' $(($1 / 60)) $(($1 % 60)); }

cases=0
script_seconds=0
failed=

# Copies the output into the log and shows the cases as they pass.
progress() {
  local line shown_start=
  while IFS= read -r line; do
    printf '%s\n' "$line" >>"$log"
    if [[ $line =~ ===\ ([0-9.]+)\ s,\ ([0-9.]+)\ s\ since\ the\ start:\ (.*)$ ]]; then
      cases=$((cases + 1))
      script_seconds=${BASH_REMATCH[2]%.*}
      printf '  ok %5.0f s  %s\n' "${BASH_REMATCH[1]}" "${BASH_REMATCH[3]}"
    elif [[ $line == *'start all VMs'* && -z $shown_start ]]; then
      shown_start=1
      echo "The machines start."
    elif [[ -z $failed && $line =~ \!\!\!\ Test\ \"(.*)\"\ failed\ with\ error:\ (.*)$ ]]; then
      failed=${BASH_REMATCH[1]}
      printf '  FAILED      %s\n              %s\n' "$failed" "${BASH_REMATCH[2]}"
    elif [[ $line == '=== up' ]]; then
      welcome
    elif [[ $line == 'nix-build-locked: '* ]]; then
      printf '%s\n' "$line"
    fi
  done
}

# Without a case that failed, the log's end says why.
tell_failure() {
  [ -n "$failed" ] || tail -n 25 "$log" >&2
  echo "The whole output: $log" >&2
}

test_cluster() {
  local target=.#vmTests.$system.cluster-$name began=$SECONDS status=0
  echo "Building what $target needs; the whole output goes to $log"
  if [ -n "$again" ]; then
    # --rebuild refuses a test that has not passed yet, which is simply built.
    local out
    out=$("$nix" --accept-flake-config eval --no-warn-dirty --raw "$target" 2>>"$log") || {
      tell_failure
      exit 1
    }
    if [ -e "$out" ]; then
      build+=(--rebuild)
    fi
  fi
  # A process substitution keeps the counters in this shell.
  exec 3< <("${build[@]}" "$target" 2>&1; echo "cluster-test exit $?")
  progress <&3
  status=$(tail -n 1 "$log")
  status=${status#cluster-test exit }
  if [ "$status" != 0 ]; then
    echo "FAILED after $(duration $((SECONDS - began))), $cases cases passed before."
    tell_failure
    exit 1
  fi
  if [ "$cases" = 0 ]; then
    echo "Passed earlier with exactly these inputs, so nothing ran. To run it: just cluster test $name --again"
    return
  fi
  echo "PASSED: $cases cases in $(duration "$script_seconds"), $(duration $((SECONDS - began))) with everything built."
  echo "The whole output: $log"
}

visit=$root/logs/cluster/up-$name

# The names lead to the loopback address, where the machine's port 443 is 8443:
# 443 itself needs root unless it is opened to the whole network.
page_port=8443

welcome() {
  local host address root=$visit/root.crt status=0 unresolved=
  cat <<EOF

The cluster is up and stays until you press Ctrl-C here. In another terminal:

  kubectl            export KUBECONFIG=$visit/kubeconfig
  shell on server    ssh -F $visit/ssh-config server
EOF
  if [ -e "$visit/password" ]; then
    echo "  database login     user reader, password $(<"$visit/password")"
  fi
  if [ -e "$visit/hosts" ]; then
    echo "In a browser:"
    while IFS= read -r host; do
      address=https://$host:$page_port/
      case $host in greptimedb.*) address+=dashboard/ ;; esac
      # No unit waits for the certificate. A connection made while the gateway
      # is still being set up can stay open without an answer.
      curl -sS --max-time 5 -o /dev/null --fail --cacert "$root" --resolve "$host:$page_port:127.0.0.1" \
        --retry 30 --retry-delay 2 --retry-all-errors "$address" >>"$log" 2>&1 ||
        echo "  (the next one does not answer yet; $log says why)"
      echo "  $address"
      status=0
      curl -s --max-time 5 -o /dev/null --cacert "$root" "$address" || status=$?
      [ "$status" != 6 ] || unresolved+=" $host"
    done <"$visit/hosts"
    if [ -n "$unresolved" ]; then
      cat <<EOF

This computer's resolver gives no address for these names. This line in /etc/hosts does:
  127.0.0.1$unresolved
EOF
    fi
    cat <<EOF

The browser warns once: the certificate comes from this cluster's own root, made anew at each start.
Go on past the warning, and do not add that root to your keychain: whoever reaches this cluster can
sign with it for any website. While it runs, the programs of your account can reach the cluster.
EOF
  fi
  echo
}

sockets=
stopped=

up_cluster() {
  local target=.#vmTests.$system.cluster-$name.driverInteractive driver port
  [ -t 0 ] || die "up must run at a terminal, because the machines are stopped when it closes; cluster-test test needs no terminal"
  for port in 12222 16443 "$page_port"; do
    if (exec 3<>"/dev/tcp/127.0.0.1/$port") 2>/dev/null; then
      die "port $port of this computer is taken, perhaps by a cluster that is up"
    fi
  done
  echo "Building the machines; the whole output goes to $log"
  driver=$("${build[@]}" "$target" 2>>"$log") || {
    tell_failure
    exit 1
  }
  rm -rf "$visit"
  mkdir -p "$visit"
  # Short, because a socket's path may have only 104 characters on a Mac.
  sockets=$(mktemp -d /tmp/cluster.XXXXXX)
  ssh-keygen -q -t ed25519 -N '' -C "$name" -f "$visit/key"
  cat >"$visit/ssh-config" <<EOF
Host server
  HostName 127.0.0.1
  Port 12222
  User root
  IdentityFile $visit/key
  IdentitiesOnly yes
  StrictHostKeyChecking no
  UserKnownHostsFile /dev/null
  LogLevel ERROR
EOF
  # Ctrl-C reaches the driver, which stops the machines; the rest waits for it.
  trap 'stopped=1; echo "Stopping the machines."' INT
  trap 'rm -rf "$sockets" "$visit"' EXIT
  exec 3< <(
    trap - INT
    cd "$sockets"
    VISIT_DIR=$visit XDG_RUNTIME_DIR=$sockets "$driver/bin/nixos-test-driver" \
      --no-interactive --test-script "$VISIT_SCRIPT" 2>&1
    echo "cluster-test exit $?"
  )
  progress <&3 || true
  # Until the driver has ended; the interrupt ends the reading above.
  cat <&3 >>"$log"
  [ -n "$stopped" ] || {
    echo "The machines stopped by themselves."
    tell_failure
    exit 1
  }
}

"${command}_cluster"
