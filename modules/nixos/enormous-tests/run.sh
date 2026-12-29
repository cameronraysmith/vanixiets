# shellcheck shell=bash
# Body of enormous-tests.service (declare-test-size-classes design D11). The
# Nix side (modules/nixos/enormous-tests.nix) prepends `host`, `proc`,
# `tries`, `pause`, `max_waits`, `fetch_tries` and `fetch_pause`; the unit sets
# ENORMOUS_TESTS_FLAKE, ENORMOUS_TESTS_RECORD and ENORMOUS_TESTS_ROOTS and puts
# `nix`, `nix-build-locked` and the host's lock-wrapped `nix-eval-jobs` on PATH, which
# checks.x86_64-linux.enormous-tests replaces with stubs.
#
# One run fetches the flake reference once into the store, trying again while
# that fails, since a laptop can start the run before it has a network.
# It reads that revision's lib.runtimeTestSizes. It evaluates every vmTests.x86_64-linux test
# once, under the host evaluation lock. Then, one test at a time, the enormous
# ones first, it records one result per test:
# - present: the test's output was already in the store, or the build succeeded
#   without the driver's `test script finished in` line in this build's own log
#   (substituted, or built meanwhile by another run). The test passes at this
#   derivation, and nothing ran;
# - passed: the build ran the script to its end; the record has its script time;
# - timed_out: the driver's timer fired; the record has the class limit as the
#   script time, since the script ran at least that long;
# - not_run: the test waited in vain for the memory its guestMemoryMiB asks,
#   for the host's build lock or for memory pressure to fall, or the run had no
#   waiting left: `reason` says which;
# - failed: any other failed build, or a test that did not evaluate.
#
# Exit 1 when a test failed, timed out, did not evaluate or was not run; exit 2
# when the reference, its sizes or its tests cannot be read.

flake=${ENORMOUS_TESTS_FLAKE:?ENORMOUS_TESTS_FLAKE is not set}
record=${ENORMOUS_TESTS_RECORD:?ENORMOUS_TESTS_RECORD is not set}
roots=${ENORMOUS_TESTS_ROOTS:?ENORMOUS_TESTS_ROOTS is not set}

say() {
  printf 'enormous-tests: %s\n' "$*"
}
unreadable() {
  say "cannot read $*" >&2
  exit 2
}

work=$(mktemp -d "${RUNTIME_DIRECTORY:-${TMPDIR:-/tmp}}/run.XXXXXX")
trap 'rm -rf "$work"' EXIT

# The source and the .drv files stay rooted under $work for the run only.
for ((try = 1; ; try++)); do
  if nix flake prefetch --json --out-link "$work/source" "$flake" >"$work/prefetch.json"; then
    break
  fi
  [ "$try" -lt "$fetch_tries" ] || unreadable "$flake in $try tries"
  say "cannot read $flake yet; next try in ${fetch_pause}s"
  sleep "$fetch_pause"
done
src=$(readlink -f "$work/source")
revision=$(jq -r '.locked.rev // .locked.narHash // ""' "$work/prefetch.json")
nix eval --json "path:$src#lib.runtimeTestSizes" >"$work/sizes.json" || unreadable "lib.runtimeTestSizes of $flake at $revision"
nix-eval-jobs --flake "path:$src#vmTests.x86_64-linux" --gc-roots-dir "$work/drv-roots" >"$work/jobs.jsonl" ||
  unreadable "vmTests.x86_64-linux of $flake at $revision"
say "$flake is $revision"

# The tests that evaluated or failed to, the enormous ones first, each set in
# name order.
mapfile -t names < <(
  jq -r -s --slurpfile sizes "$work/sizes.json" '
    map(.attr) | unique
    | map(select($sizes[0][.].class == "enormous")) + map(select($sizes[0][.].class != "enormous"))
    | .[]' "$work/jobs.jsonl"
)

if [ ! -e "$record" ]; then
  install -m 0644 /dev/null "$record"
fi
mkdir -p "$roots"

# Memory a test needs beyond its guests'. available_mib, zfs_cache_mib and
# needed_mib of the records show whether it is too much or too little.
margin_mib=3840

# Sets what is usable, in its two terms: MemAvailable, and the ZFS cache above
# its minimum, which the kernel does not count although it gives way.
# shellcheck disable=SC2329
measure() {
  available=$(awk '$1 == "MemAvailable:" { printf "%d", $2 / 1024 }' "$proc/meminfo")
  cache=0
  if [ -r "$proc/spl/kstat/zfs/arcstats" ]; then
    cache=$(awk '$1 == "size" { s = $3 } $1 == "c_min" { m = $3 }
      END { printf "%d", (s > m ? s - m : 0) / 1048576 }' "$proc/spl/kstat/zfs/arcstats")
  fi
}
# build_if_enough DRV NEEDED: build, or return 75 with less than NEEDED MiB
# usable (0 asks for nothing). Run under the build lock, so that no other build
# of the host starts between the look and the build.
# shellcheck disable=SC2329
build_if_enough() {
  measure
  echo "$available $cache $(date +%s%3N)" >"$work/measured"
  if [ "$((available + cache))" -lt "$2" ]; then
    return 75
  fi
  nix build --no-link --builders '' --print-build-logs "$1^*"
}
export proc work
export -f measure build_if_enough

# emit OUTCOME SCRIPT_MS BUILD_MS DRV: the test's one record, the columns of
# devloop.runtime_test_result; a null or empty argument is a null column.
emit() {
  jq -n -c \
    --arg host "$host" \
    --arg test "$name" \
    --arg revision "$revision" \
    --arg drv "$4" \
    --arg class "$class" \
    --argjson limit "${limit:-null}" \
    --arg outcome "$1" \
    --argjson script "$2" \
    --argjson build "$3" \
    --argjson available "${available:-null}" \
    --argjson cache "${cache:-null}" \
    --argjson needed "${needed:-null}" \
    --arg reason "$reason" \
    --arg finished "$(date -u +%Y-%m-%dT%H:%M:%S.%6NZ)" \
    '{host: $host, test: $test, revision: $revision,
      drv_path: (if $drv == "" then null else $drv end),
      class: (if $class == "" then null else $class end), limit_s: $limit,
      outcome: $outcome, script_ms: $script, build_ms: $build,
      available_mib: $available, zfs_cache_mib: $cache, needed_mib: $needed,
      reason: (if $reason == "" then null else $reason end), finished_at: $finished}' >>"$record"
  say "$name: $1"
}
# keep_root: one direct GC root per test on the output it last saw pass, so
# the daily collection does not delete it and rerun an unchanged test.
keep_root() {
  ln -sfn "$out" "$roots/$name"
}

failed=0
not_run=0
waited=0
for name in "${names[@]}"; do
  job=$(jq -c --arg n "$name" 'select(.attr == $n)' "$work/jobs.jsonl" | head -n 1)
  class=$(jq -r --arg n "$name" '.[$n].class // ""' "$work/sizes.json")
  limit=$(jq -r --arg n "$name" '.[$n].limit // ""' "$work/sizes.json")
  guests=$(jq -r --arg n "$name" '.[$n].guestMemoryMiB // ""' "$work/sizes.json")
  needed=${guests:+$((guests + margin_mib))}
  available="" cache="" reason=""
  drv=$(jq -r '.drvPath // ""' <<<"$job")
  out=$(jq -r '.outputs.out // ""' <<<"$job")
  if [ -z "$drv" ] || [ -z "$out" ]; then
    say "$name did not evaluate: $(jq -r '.error // "no derivation"' <<<"$job" | head -c 4000)"
    emit failed null null ""
    failed=$((failed + 1))
    continue
  fi
  if nix path-info "$out" >/dev/null 2>&1; then
    keep_root
    emit present null null "$drv"
    continue
  fi

  if [ "$waited" -ge "$max_waits" ]; then
    reason="the run had already waited ${waited}s"
    emit not_run null null "$drv"
    not_run=$((not_run + 1))
    continue
  fi
  derivation=$(jq -r '.name' <<<"$job")
  say "$name ($class, limit ${limit:-unknown} s): building $drv"
  asked=$SECONDS
  for ((try = 1; ; try++)); do
    rm -f "$work/measured"
    status=0
    # shellcheck disable=SC2016
    nix-build-locked "$BASH" -euo pipefail -c 'build_if_enough "$@"' _ "$drv" "${needed:-0}" >"$work/build.log" 2>&1 || status=$?
    # Only a look that found too little memory is worth another.
    if [ "$status" -ne 75 ] || [ ! -s "$work/measured" ] ||
      [ "$try" -ge "$tries" ] || [ "$((waited + SECONDS - asked))" -ge "$max_waits" ]; then
      break
    fi
    sleep "$pause"
  done
  start=$(date +%s%3N)
  if [ -s "$work/measured" ]; then
    read -r available cache start <"$work/measured"
  fi
  build_ms=$(($(date +%s%3N) - start))
  # The journal gets the test's own lines and nix's, not every dependency's
  # build log.
  awk -v p="$derivation> " 'index($0, p) == 1 || $0 !~ /^[^ ]+> /' "$work/build.log"
  if [ "$status" -eq 75 ]; then
    waited=$((waited + SECONDS - asked))
    if [ -n "$available" ]; then
      reason="$((available + cache)) MiB usable of $needed MiB needed"
    else
      # What nix-build-locked waited for: its lock, or memory pressure to fall.
      reason=$(sed -n 's/^nix-build-locked: gave up after \([0-9]*s waiting .*\); the build did not run$/\1/p' "$work/build.log")
    fi
    say "$name: not run: $reason"
    emit not_run null null "$drv"
    not_run=$((not_run + 1))
    continue
  fi
  waited=$((waited + SECONDS - asked - build_ms / 1000))
  # Only the test derivation's own lines count; the driver prints the line
  # after the script ran to its end.
  grep -F -- "$derivation> " "$work/build.log" >"$work/own.log" || true
  seconds=$(grep -oE 'test script finished in [0-9]+(\.[0-9]+)?s$' "$work/own.log" | tail -n 1 | grep -oE '[0-9]+(\.[0-9]+)?' || true)
  script_ms=null
  if [ -n "$seconds" ]; then
    script_ms=$(awk -v s="$seconds" 'BEGIN { printf "%d", s * 1000 + 0.5 }')
  fi

  if [ "$status" -eq 0 ]; then
    keep_root
    if [ "$script_ms" != null ]; then
      emit passed "$script_ms" "$build_ms" "$drv"
    else
      say "$name: built without its script running here (substituted, or built meanwhile by another run)"
      emit present null "$build_ms" "$drv"
    fi
  elif grep -qF 'timeout reached; test terminating' "$work/own.log"; then
    emit timed_out "$((${limit:-0} * 1000))" "$build_ms" "$drv"
    failed=$((failed + 1))
  else
    emit failed "$script_ms" "$build_ms" "$drv"
    failed=$((failed + 1))
  fi
done

# The roots of tests this revision no longer declares.
for link in "$roots"/*; do
  [ -L "$link" ] || continue
  keep=0
  for name in "${names[@]}"; do
    if [ "$(basename "$link")" = "$name" ]; then
      keep=1
    fi
  done
  if [ "$keep" -eq 0 ]; then
    rm -f "$link"
  fi
done

say "$failed failed, $not_run not run"
exit "$((failed + not_run > 0))"
