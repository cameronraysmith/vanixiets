# cases.sh WATCHDOG MUTANT: runs wifi-link-watchdog against stub ip, arping,
# ping and nmcli first on PATH, then requires MUTANT, which resets on the first
# unanswered probe, to fail the two-failures case.
set -euo pipefail
watchdog=$1
mutant=$2

stubs=$PWD/stubs
mkdir -p "$stubs"
stub() {
  { printf '#!%s\n' "$BASH"; cat; } >"$stubs/$1"
  chmod +x "$stubs/$1"
}

# A scenario directory holds the stubs' world: radio, devstate, route (present
# or not), link (up or down), restores (reconnect, radio or never) and calls.
stub ip <<'EOF'
echo "ip $*" >>"$STUB/calls"
[[ "$*" == "-4 route show default dev wlp2s0" ]] || { echo "ip stub: unexpected: $*" >&2; exit 2; }
if [[ -e $STUB/route ]]; then
  echo "default via 192.168.1.1 proto dhcp src 192.168.1.50 metric 600"
fi
exit 0
EOF
stub arping <<'EOF'
echo "arping $*" >>"$STUB/calls"
[[ "$*" == "-c1 -w2 -I wlp2s0 192.168.1.1" ]] || { echo "arping stub: unexpected: $*" >&2; exit 2; }
[[ $(cat "$STUB/link") == up ]]
EOF
stub ping <<'EOF'
echo "ping $*" >>"$STUB/calls"
[[ $(cat "$STUB/link") == up ]]
EOF
stub nmcli <<'EOF'
echo "nmcli $*" >>"$STUB/calls"
args=("$@")
if [[ ${args[0]} == --wait ]]; then
  args=("${args[@]:2}")
fi
case "${args[*]}" in
  "-t -f WIFI radio") cat "$STUB/radio" ;;
  "-t -f DEVICE,STATE device status")
    printf 'lo:connected (externally)\nwlp2s0:%s\n' "$(cat "$STUB/devstate")" ;;
  "-t -f ACTIVE,BSSID device wifi list ifname wlp2s0 --rescan no")
    printf '%s\n' 'no:AA\:BB\:CC\:DD\:EE\:FF' 'yes:B6\:CF\:49\:60\:C9\:B6' ;;
  "device disconnect wlp2s0") ;;
  "device connect wlp2s0")
    if [[ $(cat "$STUB/restores") == reconnect ]]; then echo up >"$STUB/link"; fi ;;
  "radio wifi off") echo disabled >"$STUB/radio" ;;
  "radio wifi on")
    echo enabled >"$STUB/radio"
    if [[ $(cat "$STUB/restores") == radio ]]; then echo up >"$STUB/link"; fi ;;
  *) echo "nmcli stub: unexpected: $*" >&2; exit 2 ;;
esac
exit 0
EOF

scenario() {
  local d
  d=$(mktemp -d -p "$PWD")
  mkdir "$d/run"
  echo enabled >"$d/radio"
  echo connected >"$d/devstate"
  touch "$d/route" "$d/calls" "$d/out"
  echo down >"$d/link"
  echo reconnect >"$d/restores"
  echo "$d"
}

# run DIR PROGRAM N: N timer runs; stdout accumulates in DIR/out.
run() {
  local i
  for ((i = 0; i < $3; i++)); do
    STUB=$1 RUNTIME_DIRECTORY=$1/run WIFI_LINK_WATCHDOG_RESTORE_WAIT=1 PATH="$stubs:$PATH" \
      "$2" wlp2s0 >>"$1/out" || { echo "exited non-zero on run $((i + 1))"; return 1; }
  done
}

count() { cat "$1/run/failures"; }
resets() { grep -cE '^nmcli (--wait [0-9]+ )?device (dis)?connect wlp2s0$|^nmcli radio wifi' "$1/calls" || true; }
no_action() {
  [[ $(resets "$1") == 0 ]] || { echo "reset the link"; return 1; }
  [[ ! -s $1/out ]] || { echo "logged: $(cat "$1/out")"; return 1; }
}

case_answering() {
  local d
  d=$(scenario)
  echo up >"$d/link"
  run "$d" "$1" 1 || return 1
  no_action "$d" || return 1
  [[ $(count "$d") == 0 ]] || { echo "count $(count "$d"), not 0"; return 1; }
}

case_two_failures() {
  local d
  d=$(scenario)
  run "$d" "$1" 2 || return 1
  no_action "$d" || return 1
  [[ $(count "$d") == 2 ]] || { echo "count $(count "$d"), not 2"; return 1; }
}

case_three_failures() {
  local d
  d=$(scenario)
  run "$d" "$1" 3 || return 1
  [[ $(grep -E '^nmcli ' "$d/calls" | grep -E 'device (dis)?connect|radio wifi' | tr '\n' '|') \
    == "nmcli device disconnect wlp2s0|nmcli --wait 1 device connect wlp2s0|" ]] ||
    { echo "reset calls: $(grep -E 'device (dis)?connect|radio wifi' "$d/calls" | tr '\n' '|')"; return 1; }
  [[ $(wc -l <"$d/out") == 1 ]] || { echo "logged $(wc -l <"$d/out") lines, not 1"; return 1; }
  grep -q 'BSSID B6:CF:49:60:C9:B6' "$d/out" || { echo "log lacks the BSSID: $(cat "$d/out")"; return 1; }
  grep -q ' 3 consecutive ' "$d/out" || { echo "log lacks the count: $(cat "$d/out")"; return 1; }
  grep -q 'reconnected wlp2s0' "$d/out" || { echo "log lacks the outcome: $(cat "$d/out")"; return 1; }
  [[ $(count "$d") == 0 ]] || { echo "count $(count "$d"), not 0"; return 1; }
}

case_wifi_off() {
  local d
  d=$(scenario)
  echo disabled >"$d/radio"
  run "$d" "$1" 4 || return 1
  no_action "$d" || return 1
  [[ $(count "$d") == 0 ]] || { echo "count $(count "$d"), not 0"; return 1; }
  ! grep -q '^arping ' "$d/calls" || { echo "probed with Wi-Fi off"; return 1; }
}

case_disconnected() {
  local d
  d=$(scenario)
  echo disconnected >"$d/devstate"
  run "$d" "$1" 4 || return 1
  no_action "$d" || return 1
  [[ $(count "$d") == 0 ]] || { echo "count $(count "$d"), not 0"; return 1; }
}

case_no_route() {
  local d
  d=$(scenario)
  rm "$d/route"
  run "$d" "$1" 4 || return 1
  no_action "$d" || return 1
  [[ $(count "$d") == 0 ]] || { echo "count $(count "$d"), not 0"; return 1; }
  ! grep -q '^arping ' "$d/calls" || { echo "probed without a default route"; return 1; }
}

case_radio_fallback() {
  local d
  d=$(scenario)
  echo radio >"$d/restores"
  run "$d" "$1" 3 || return 1
  [[ $(grep -E 'device (dis)?connect|radio wifi' "$d/calls" | tr '\n' '|') \
    == "nmcli device disconnect wlp2s0|nmcli --wait 1 device connect wlp2s0|nmcli radio wifi off|nmcli radio wifi on|" ]] ||
    { echo "reset calls: $(grep -E 'device (dis)?connect|radio wifi' "$d/calls" | tr '\n' '|')"; return 1; }
  [[ $(wc -l <"$d/out") == 1 ]] || { echo "logged $(wc -l <"$d/out") lines, not 1"; return 1; }
  grep -q 'toggled the Wi-Fi radio' "$d/out" || { echo "log lacks the fallback: $(cat "$d/out")"; return 1; }
  [[ $(count "$d") == 0 ]] || { echo "count $(count "$d"), not 0"; return 1; }
  [[ $(cat "$d/link") == up ]] || { echo "link not restored"; return 1; }
}

failed=0
for c in answering two_failures three_failures wifi_off disconnected no_route radio_fallback; do
  if why=$("case_$c" "$watchdog"); then
    echo "pass: $c"
  else
    echo "FAIL: $c: $why" >&2
    failed=1
  fi
done

if why=$(case_two_failures "$mutant"); then
  echo "FAIL: the mutant that resets on the first failure passed two_failures" >&2
  failed=1
else
  echo "pass: mutant rejected by two_failures ($why)"
fi
exit "$failed"
