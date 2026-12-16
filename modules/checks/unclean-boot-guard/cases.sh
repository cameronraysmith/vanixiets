# cases.sh GUARD: runs unclean-boot-guard through sequences of boots, each
# given its boot id and clock, and checks the hold file, the notice and the
# history each sequence leaves. A boot without `shutdown` before the next one
# is a boot that ended uncleanly.
set -euo pipefail
guard=$1
failed=0

# boot DIR ID NOW: one boot's run, holding after 2 unclean ends in 3600 s.
boot() {
  rm -f "$1/notice"
  "$guard" boot --state-dir "$1/state" --host testhost --notice-file "$1/notice" \
    --hold-file "$1/state/hold" --count 2 --window 3600 \
    --release "rm $1/state/hold" --boot-id "$2" --now "$3" >/dev/null
}
shutdown() {
  "$guard" shutdown --state-dir "$1/state"
}
fail() {
  echo "FAIL: $*" >&2
  failed=1
}
held() { [ -e "$1/state/hold" ]; }
noticed() { [ -s "$1/notice" ]; }
fresh() {
  rm -rf "$PWD/$1"
  mkdir -p "$PWD/$1/state"
  echo "$PWD/$1"
}

d=$(fresh clean-clean)
boot "$d" a 1000
shutdown "$d"
boot "$d" b 1100
if held "$d" || noticed "$d"; then fail "clean then clean held or noticed"; fi
grep -qx 'b 1100 clean' "$d/state/history" || fail "clean then clean: history lacks 'b 1100 clean'"

d=$(fresh unclean-once)
boot "$d" a 1000
boot "$d" b 1100
if held "$d"; then fail "one unclean end held"; fi
noticed "$d" || fail "one unclean end posted no notice"
grep -q 'testhost' "$d/notice" || fail "the notice does not name the host"
if grep -q 'held' "$d/notice"; then fail "one unclean end: the notice says held"; fi

d=$(fresh unclean-twice-60)
boot "$d" a 1000
boot "$d" b 1100
boot "$d" c 4700
held "$d" || fail "two unclean ends 60 minutes apart did not hold"
grep -q "Work is held" "$d/notice" || fail "a new hold's notice does not say work is held"
grep -q "rm $d/state/hold" "$d/notice" || fail "a new hold's notice does not give the release"

d=$(fresh unclean-twice-61)
boot "$d" a 1000
boot "$d" b 1100
boot "$d" c 4760
if held "$d"; then fail "two unclean ends 61 minutes apart held"; fi
noticed "$d" || fail "the second unclean end 61 minutes on posted no notice"

d=$(fresh clean-between)
boot "$d" a 1000
boot "$d" b 1100
shutdown "$d"
boot "$d" c 1200
if held "$d"; then fail "an unclean end then a clean one held"; fi

d=$(fresh already-held)
echo old >"$d/state/hold"
boot "$d" a 1000
boot "$d" b 1100
[ "$(cat "$d/state/hold")" = old ] || fail "an existing hold file was replaced or removed"
grep -q "stays held" "$d/notice" || fail "an unclean end under an existing hold does not say it stays held"
shutdown "$d"
boot "$d" c 1200
held "$d" || fail "a clean boot removed an existing hold"

d=$(fresh restart)
boot "$d" a 1000
boot "$d" a 1050
if noticed "$d"; then fail "a second run in one boot posted a notice"; fi
[ "$(wc -l <"$d/state/history")" -eq 1 ] || fail "a second run in one boot added a history line"
boot "$d" b 1100
if held "$d"; then fail "a second run in one boot counted as an unclean end"; fi

d=$(fresh missing-history)
boot "$d" a 1000
rm "$d/state/history"
boot "$d" b 1100
if held "$d"; then fail "a missing history with one unclean end held"; fi
noticed "$d" || fail "a missing history hid the unclean end"

d=$(fresh corrupt-unclean)
boot "$d" a 1000
printf 'garbage\n\377\n' >"$d/state/history"
boot "$d" b 1100
held "$d" || fail "an unreadable history with an unclean end did not hold"
grep -q "unreadable" "$d/notice" || fail "a hold from an unreadable history does not say so"

d=$(fresh corrupt-clean)
boot "$d" a 1000
shutdown "$d"
printf 'garbage\n' >"$d/state/history"
boot "$d" b 1100
if held "$d"; then fail "an unreadable history with a clean end held"; fi
grep -qx 'b 1100 clean' "$d/state/history" || fail "an unreadable history was not replaced"

d=$(fresh no-hold-file)
"$guard" boot --state-dir "$d/state" --host testhost --notice-file "$d/notice" --boot-id a --now 1000 >/dev/null
"$guard" boot --state-dir "$d/state" --host testhost --notice-file "$d/notice" --boot-id b --now 1100 >/dev/null
"$guard" boot --state-dir "$d/state" --host testhost --notice-file "$d/notice" --boot-id c --now 1200 >/dev/null
[ "$(find "$d/state" -type f | wc -l)" -eq 2 ] || fail "without --hold-file a file beyond history and running was created"
noticed "$d" || fail "without --hold-file an unclean end posted no notice"

d=$(fresh unwritable)
chmod 0500 "$d/state"
if [ "$(id -u)" != 0 ]; then
  if "$guard" boot --state-dir "$d/state" --host testhost --notice-file "$d/notice" \
    --boot-id a --now 1000 >/dev/null 2>&1; then
    fail "an unwritable state directory exited 0"
  fi
fi
chmod 0700 "$d/state"

exit "$failed"
