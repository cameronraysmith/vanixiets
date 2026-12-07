# fseventsd delivers no event on a local volume whose root holds
# .fseventsd/ignore, and it checks .fseventsd/no_log first: a volume with
# both markers behaves as if it had only no_log, whose events still reach
# every watcher. fseventsd reads the markers when it sets the volume up at
# mount, so a change takes effect at the next restart.

usage() {
  cat >&2 <<'EOF'
usage: nix-store-fseventsd ignore [ROOT]
       nix-store-fseventsd deliver [ROOT]
       nix-store-fseventsd status [--probe] [ROOT]

ignore   make ROOT/.fseventsd/ignore and remove ROOT/.fseventsd/no_log
         when ROOT is the root of its own volume
deliver  remove ROOT/.fseventsd/ignore, and the directory if it is empty
status   say whether fseventsd ignores ROOT, from the marker:
           0  the marker predates the last restart
           1  no marker, or no_log shadows it
           3  the marker was made after the last restart
           4  ROOT is not the root of its own volume
         --probe then judges by an event instead, and its status is the
         probe's: 0 no FSEvents event reached a watcher of ROOT/store,
         1 one did, 2 the probe could not judge. It adds one small path
         to the store with nix-store --add; garbage collection removes
         the path.
ROOT defaults to /nix.
EOF
}

note="fseventsd reads it when the volume is mounted: it takes effect after the next restart"

own_volume() {
  [ -d "$root" ] && [ "$(stat -c %d "$root/")" != "$(stat -c %d "$root/..")" ]
}

present() {
  [ -e "$1" ] || [ -L "$1" ]
}

ignore() {
  if ! own_volume; then
    echo "nix-store-fseventsd: $root is not the root of its own volume, where fseventsd looks for the marker; nothing written" >&2
    return 0
  fi
  local changed=0
  if ! present "$marker" || present "$no_log"; then
    changed=1
  fi
  mkdir -p "$dir"
  rm -f "$no_log"
  present "$marker" || : >"$marker"
  if [ "$(id -u)" = 0 ]; then
    chown root:wheel "$dir" "$marker"
  fi
  chmod 0755 "$dir"
  chmod 0644 "$marker"
  if [ "$changed" = 1 ]; then
    echo "nix-store-fseventsd: made $marker; $note" >&2
  fi
}

deliver() {
  if present "$marker"; then
    rm -f "$marker"
    rmdir "$dir" 2>/dev/null || :
    echo "nix-store-fseventsd: removed $marker; $note" >&2
  fi
}

probe() {
  if ! command -v nix-store >/dev/null; then
    echo "nix-store is not on PATH, so the probe cannot add a store path"
    return 2
  fi
  local scratch name path store_pid control_pid
  scratch=$(mktemp -d)
  mkdir "$scratch/control"
  fswatch -m fsevents_monitor -l 0.1 "$root/store" >"$scratch/store.events" 2>/dev/null &
  store_pid=$!
  fswatch -m fsevents_monitor -l 0.1 "$scratch/control" >"$scratch/control.events" 2>/dev/null &
  control_pid=$!
  sleep 1
  name="nix-store-fseventsd-probe-$(date +%s)-$$-$RANDOM"
  printf '%s\n' "$name" >"$scratch/$name"
  if ! path=$(nix-store --add "$scratch/$name"); then
    kill "$store_pid" "$control_pid" 2>/dev/null || :
    rm -rf "$scratch"
    echo "nix-store --add failed, so the probe cannot judge"
    return 2
  fi
  : >"$scratch/control/written"
  local tries=50
  while [ "$tries" -gt 0 ]; do
    tries=$((tries - 1))
    if [ -s "$scratch/control.events" ] && grep -qF "$path" "$scratch/store.events"; then
      break
    fi
    sleep 0.1
  done
  kill "$store_pid" "$control_pid" 2>/dev/null || :
  wait "$store_pid" "$control_pid" 2>/dev/null || :
  local seen=0 control=0
  grep -qF "$path" "$scratch/store.events" && seen=1
  [ -s "$scratch/control.events" ] && control=1
  rm -rf "$scratch"
  if [ "$seen" = 1 ]; then
    echo "an FSEvents watcher of $root/store saw $path: fseventsd delivers events on $root"
    return 1
  fi
  if [ "$control" = 0 ]; then
    echo "an FSEvents watcher saw no event even for a write outside $root, so the probe cannot judge"
    return 2
  fi
  echo "no FSEvents event for $path within 5 s, while a watcher outside $root saw its write: fseventsd ignores $root"
}

marker_state() {
  if present "$no_log"; then
    echo "$no_log exists: fseventsd checks it first and delivers events on $root"
    return 1
  fi
  if ! present "$marker"; then
    echo "$marker is absent: fseventsd delivers events on $root"
    return 1
  fi
  local boot made
  boot=$(/usr/sbin/sysctl -n kern.boottime | sed -E 's/^[^0-9]*sec = ([0-9]+).*/\1/')
  made=$(stat -c %Y "$marker")
  if [ "$made" -ge "$boot" ]; then
    echo "$marker was made after the last restart: fseventsd reads it at the next one"
    return 3
  fi
  echo "$marker predates the last restart, so fseventsd read it when it mounted $root"
}

status() {
  if ! own_volume; then
    echo "$root is not the root of its own volume: the marker does not apply"
    return 4
  fi
  local state=0
  marker_state || state=$?
  if [ "$with_probe" = 1 ]; then
    probe
    return
  fi
  return "$state"
}

command=${1:-}
[ "$#" -gt 0 ] && shift
with_probe=0
if [ "$command" = status ] && [ "${1:-}" = --probe ]; then
  with_probe=1
  shift
fi
if [ "$#" -gt 1 ]; then
  usage
  exit 2
fi
root=${1:-/nix}
dir=$root/.fseventsd
marker=$dir/ignore
no_log=$dir/no_log

case $command in
ignore) ignore ;;
deliver) deliver ;;
status) status ;;
*)
  usage
  exit 2
  ;;
esac
