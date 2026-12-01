# wifi-link-watchdog INTERFACE: probe the default IPv4 gateway on a Wi-Fi
# interface and, after three consecutive unanswered probes, reconnect it through
# NetworkManager, toggling the radio when a reconnect does not bring the gateway
# back. ip, arping (or ping) and nmcli come from the caller's PATH.
iface=${1:?usage: wifi-link-watchdog INTERFACE}
state_dir=${RUNTIME_DIRECTORY:?RUNTIME_DIRECTORY is unset; run this from a unit with RuntimeDirectory=}
count_file=$state_dir/failures
threshold=3
restore_wait=${WIFI_LINK_WATCHDOG_RESTORE_WAIT:-20}

gateway() {
  local -a route=()
  local i
  read -ra route < <(ip -4 route show default dev "$iface") || true
  for i in "${!route[@]}"; do
    if [[ ${route[i]} == via ]]; then
      echo "${route[i + 1]:-}"
      return 0
    fi
  done
  return 0
}

probe() {
  if command -v arping >/dev/null; then
    arping -c1 -w2 -I "$iface" "$1" >/dev/null 2>&1
  else
    ping -c1 -W2 -I "$iface" "$1" >/dev/null 2>&1
  fi
}

record() {
  echo "$1" >"$count_file"
}

# Wi-Fi turned off or the interface disconnected, by the user or by
# NetworkManager itself, is left alone, and so is a link without a default
# route (asleep, roaming); none of them counts as a failure.
if [[ $(nmcli -t -f WIFI radio) != enabled ]]; then
  record 0
  exit 0
fi
dev_state=
while IFS=: read -r dev state; do
  if [[ $dev == "$iface" ]]; then
    dev_state=$state
  fi
done < <(nmcli -t -f DEVICE,STATE device status)
if [[ $dev_state != connected ]]; then
  record 0
  exit 0
fi
gw=$(gateway)
if [[ -z $gw ]]; then
  record 0
  exit 0
fi

if probe "$gw"; then
  record 0
  exit 0
fi
failures=0
if [[ -r $count_file ]]; then
  read -r failures <"$count_file" || failures=0
fi
failures=$((failures + 1))
if ((failures < threshold)); then
  record "$failures"
  exit 0
fi

# nmcli -t escapes the colons inside a BSSID as \:.
bssid=unknown
while IFS= read -r line; do
  if [[ $line == yes:* ]]; then
    bssid=${line#yes:}
    bssid=${bssid//\\/}
  fi
done < <(nmcli -t -f ACTIVE,BSSID device wifi list ifname "$iface" --rescan no || true)

restored_by() {
  local deadline=$1 now
  while :; do
    now=$(gateway)
    if [[ -n $now ]] && probe "$now"; then
      return 0
    fi
    if ((SECONDS >= deadline)); then
      return 1
    fi
    sleep 1
  done
}

deadline=$((SECONDS + restore_wait))
nmcli device disconnect "$iface" >/dev/null 2>&1 || true
nmcli --wait "$restore_wait" device connect "$iface" >/dev/null 2>&1 || true
if restored_by "$deadline"; then
  outcome="reconnected $iface"
else
  nmcli radio wifi off >/dev/null 2>&1 || true
  nmcli radio wifi on >/dev/null 2>&1 || true
  outcome="reconnecting did not restore the gateway within ${restore_wait} s; toggled the Wi-Fi radio"
fi
echo "wifi-link-watchdog: gateway $gw on $iface unanswered $failures consecutive times on BSSID $bssid; $outcome"
record 0
