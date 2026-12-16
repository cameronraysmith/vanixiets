# cases.sh REAPER: runs nix-sandbox-reaper over a builds directory whose
# entries name pids described by a stand-in /proc, and checks which entries
# it removes.
set -euo pipefail
reaper=$1

builds=$PWD/builds
proc=$PWD/proc
mkdir -p "$builds" "$proc" outside
echo keep >outside/file

# process PID NAME: the stand-in /proc holds PID, running a command named
# NAME, which may hold spaces and parentheses as /proc/<pid>/stat allows. Its
# start time is far after every directory's ctime, as a live builder's looks
# after a forward clock step.
process() {
  mkdir -p "$proc/$1"
  printf '%s (%s) S 1 %s 0 0 0 0 0 0 0 0 0 0 0 0 20 0 1 0 99999999999 0 0\n' \
    "$1" "$2" "$1" >"$proc/$1/stat"
}
# sandbox NAME: a build directory with a builder-owned subdirectory and a file.
sandbox() {
  mkdir -p "$builds/$1/build/src"
  echo data >"$builds/$1/build/src/file"
}

sandbox nix-101-7 # live: its creator is a nix-daemon worker
process 101 nix-daemon
sandbox nix-102-7 # dead: no process holds the pid
sandbox nix-106-7 # reused: another program holds the pid
process 106 postgres
sandbox nix-107-7 # reused by another Nix process: kept
process 107 nix-daemon
sandbox nix-111-7 # a name with a space and parentheses, not Nix
process 111 "sh) (nix x"
sandbox nix-112-7 # a wrapped Nix program whose name holds a parenthesis
process 112 ".nix-wrapped) x"
sandbox nix-abc-7 # not the pattern
sandbox nix-0-7
sandbox tmp-108-7
echo file >"$builds/nix-109-7" # a file, not a directory
ln -s "$PWD/outside" "$builds/nix-110-7" # a symlink to a directory

failed=0
expect() {
  local verdict=$1 name=$2
  if [[ $verdict == kept && ! -e $builds/$name && ! -L $builds/$name ]]; then
    echo "FAIL: $3: $name was removed" >&2
    failed=1
  elif [[ $verdict == removed && (-e $builds/$name || -L $builds/$name) ]]; then
    echo "FAIL: $3: $name was kept" >&2
    failed=1
  fi
}

# Every directory is younger than the age floor, so nothing goes.
"$reaper" --builds-dir "$builds" --proc "$proc" --min-age 3600
for name in nix-101-7 nix-102-7 nix-106-7 nix-107-7 nix-111-7 nix-112-7; do
  expect kept "$name" "young"
done

"$reaper" --builds-dir "$builds" --proc "$proc" --min-age 0 | tee out
expect kept nix-101-7 "live, started after its directory by the clock"
expect removed nix-102-7 "dead"
expect removed nix-106-7 "pid reused by another program"
expect kept nix-107-7 "pid reused by another Nix process"
expect removed nix-111-7 "a name with a space and parentheses"
expect kept nix-112-7 "a wrapped Nix program"
for name in nix-abc-7 nix-0-7 tmp-108-7 nix-109-7 nix-110-7; do
  expect kept "$name" "not a build directory"
done
if [[ $(cat outside/file) != keep ]]; then
  echo "FAIL: the symlink's target was touched" >&2
  failed=1
fi
grep -qx 'removed 3, kept 3 live or young' out || {
  echo "FAIL: unexpected summary" >&2
  failed=1
}

# Two instances at once over many dead directories: both succeed, none is left.
for n in $(seq 1 40); do
  sandbox "nix-2$n-1"
  for f in $(seq 1 30); do echo "$f" >"$builds/nix-2$n-1/build/f$f"; done
done
"$reaper" --builds-dir "$builds" --proc "$proc" --min-age 0 >one &
first=$!
"$reaper" --builds-dir "$builds" --proc "$proc" --min-age 0 >two || {
  echo "FAIL: the second concurrent instance failed" >&2
  failed=1
}
wait "$first" || {
  echo "FAIL: the first concurrent instance failed" >&2
  failed=1
}
if [[ -n $(find "$builds" -maxdepth 1 -name "nix-2*-1") ]]; then
  echo "FAIL: concurrent instances left dead directories" >&2
  failed=1
fi

# No builds directory: nothing to do.
"$reaper" --builds-dir "$PWD/absent" --proc "$proc" || {
  echo "FAIL: a missing builds directory is an error" >&2
  failed=1
}

exit "$failed"
