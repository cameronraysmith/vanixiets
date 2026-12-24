# Usage: test-models.sh <models> <version>, with tlx on PATH and a writable
# HOME.
#
# Checks one model of a lock as it is and with each of two planted faults, and
# demands TLC's exit status for each verdict (0 holds, 12 broken invariant,
# 13 broken liveness property) and a counterexample for each fault. The
# version is read from a run, because tlx has no --version.
set -euo pipefail

models=$1
version=$2
work=$(mktemp -d)
cp "$models"/* "$work"
cd "$work"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

# run <config> <expected exit status>
run() {
  local status=0
  echo "== $1, expecting exit status $2"
  tlx check -tlc -workers 1 -config "$1.cfg" Lock.tla >"$1.out" 2>&1 || status=$?
  cat "$1.out"
  [ "$status" -eq "$2" ] || fail "$1: exit status $status, expected $2"
}

# expect <config> <fixed string>
expect() {
  grep -qF -- "$2" "$1.out" || fail "$1: the output lacks: $2"
}

if command -v cc >/dev/null; then
  fail "cc is on PATH, so this would not show tlx working without a C compiler"
fi

run holds 0
expect holds "No error has been found."
expect holds "tlx version $version"
expect holds " 8 distinct states found"

# Request, Request, Enter, Enter is the shortest way to two processes inside.
run unguarded 12
expect unguarded "Invariant MutualExclusion is violated."
expect unguarded "State 5: <Enter"
expect unguarded 'pc = <<"critical", "critical">>'

run unfair 13
expect unfair "Temporal property NoStarvation was violated."
expect unfair "State 2: <Request"
expect unfair 'pc = <<"waiting", "critical">>'
expect unfair "Back to state "

echo "tlx gave the expected verdict on all 3 configurations"
