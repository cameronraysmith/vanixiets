# cases.sh SAMPLER PYTHON: runs host-sampler's sender, from a fixture
# /proc and /sys, against its receiver on loopback, with no echo address,
# and checks what the receiver records.
set -euo pipefail
sampler=$1
python=$2
failed=0
work=$PWD/work
rm -rf "$work"
mkdir -p "$work"/root/proc/pressure "$work"/root/proc/spl/kstat/zfs "$work"/root/proc/sys/kernel/random \
  "$work"/root/sys/block/zram0 "$work"/state "$work"/status
cd "$work"
port=47919
fail() {
  echo "FAIL: $*" >&2
  failed=1
}
printf 'some avg10=1.50 avg60=0.00 avg300=0.00 total=1\nfull avg10=0.50 avg60=0.00 avg300=0.00 total=1\n' > root/proc/pressure/memory
cp root/proc/pressure/memory root/proc/pressure/io
printf 'some avg10=7.25 avg60=0.00 avg300=0.00 total=1\n' > root/proc/pressure/cpu
printf 'MemTotal: 100 kB\nMemFree: 55 kB\nMemAvailable: 4000 kB\nActive(file): 30 kB\nInactive(file): 12 kB\nAnonPages: 900 kB\nSUnreclaim: 77 kB\n' > root/proc/meminfo
cat > root/proc/vmstat <<'EOF'
pswpin 11
pswpout 22
allocstall_dma 0
allocstall_dma32 1
allocstall_normal 20
allocstall_movable 300
allocstall_device 0
pgsteal_kswapd 31
pgsteal_direct 32
pgscan_kswapd 33
pgscan_direct 34
pgscan_direct_throttle 35
compact_migrate_scanned 41
compact_free_scanned 42
compact_stall 43
compact_fail 44
compact_success 45
EOF
printf 'cpu  1 2 3 4 5 6 7 8 9 10\ncpu0 1 2 3 4 5 6 7 8 9 10\nprocesses 51\nprocs_running 52\nprocs_blocked 53\n' > root/proc/stat
printf 'size                            4    600\nc                               4    800\n' > root/proc/spl/kstat/zfs/arcstats
printf '100 50 4096 0 8192 0 0 0 0\n' > root/sys/block/zram0/mm_stat
mkdir -p cgroup/nix-daemon cgroup/nix-build-uid-1/below
touch cgroup/cgroup.procs cgroup/nix-build-uid-1/cgroup.procs
printf '1\n2\n' > cgroup/nix-daemon/cgroup.procs
printf '3\n4\n5\n' > cgroup/nix-build-uid-1/below/cgroup.procs
cat > post <<EOF
#!/bin/sh
printf '%s\n' "\$1" >> $work/posts
EOF
chmod +x post
touch posts
day=$(date -u +%Y-%m-%d)
records=state/testhost/$day.jsonl

receiver() {
  "$sampler" receive --port $port --state-dir state --status-dir status --host testhost --host other \
    --silent-after 4 --stall-after 2 --post "$work/post" 2> receiver.err &
  receiver_pid=$!
}
sender() {
  "$sampler" send --to 127.0.0.1:$port --host testhost --root "$work/root" --store "$work" \
    --daemon-cgroup "$work/cgroup" --boot-id "$1" &
  sender_pid=$!
}
count() { "$python" -c "import json,sys; print(sum(1 for l in open(sys.argv[1]) if $2))" "$1" 2> /dev/null || echo 0; }
status() { "$python" -c "import json,sys; print(json.load(open(sys.argv[1]))$1)" status/testhost.json; }

mkdir -p state/testhost
echo '{}' > state/testhost/2000-01-01.jsonl
receiver
sender 0001
sleep 3
[ -e state/testhost/2000-01-01.jsonl ] && fail "a day file older than --keep-days was kept"
[ "$(count "$records" 'json.loads(l)["k"] == "s"')" -ge 2 ] || fail "fewer than two samples recorded in 3 s"
"$python" - "$records" <<'EOF' || fail "the first sample does not carry the fixture's values"
import json, sys
s = next(json.loads(l) for l in open(sys.argv[1]) if json.loads(l)["k"] == "s")
assert s["v"] == 1 and s["h"] == "testhost" and s["b"] == "0001", s
assert s["psi"] == {"memory": [1.5, 0.5], "io": [1.5, 0.5], "cpu": [7.25, None]}, s["psi"]
assert s["mem"] == [4000, 900, 42, 77, 55], s["mem"]
assert s["arc"] == [600, 800] and s["zram"] == 4096 and s["swap"] == [11, 22] and s["steal"] == 8, s
assert s["reclaim"] == [321, 34, 32, 33, 35] and s["compact"] == [43, 44, 41] and s["tasks"] == [52, 53], s
assert isinstance(s["rt"], float) and s["late"] < 1000, s
EOF
[ "$(count "$records" 'json.loads(l).get("procs") == 4')" -ge 1 ] \
  || fail "processes in descendants of the daemon's cgroup are not counted"
[ "$(status '["silent"]')" = False ] || fail "a host sending samples is reported silent"

"$python" - $port <<'EOF'
import json, socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
good = {"v": 1, "h": "testhost", "b": "0001", "n": 999, "t": 1.0}
for bad in [dict(good, v=2), {k: v for k, v in good.items() if k != "b"}, dict(good, rt=1.0),
            dict(good, n="x"), dict(good, b="Not A Boot"), dict(good, pad="x" * 1400)]:
    s.sendto(json.dumps(bad).encode(), ("127.0.0.1", int(sys.argv[1])))
s.sendto(b"not json", ("127.0.0.1", int(sys.argv[1])))
s.sendto(json.dumps(dict(good, h="stranger")).encode(), ("127.0.0.1", int(sys.argv[1])))
EOF
sleep 1
[ "$(count "$records" 'json.loads(l).get("n") == 999')" = 0 ] || fail "a malformed datagram was recorded"
[ -e state/stranger ] && fail "a datagram from an unnamed host was recorded"

kill -STOP $sender_pid
sleep 3
kill -CONT $sender_pid
sleep 1.5
[ "$(count "$records" 'json.loads(l)["k"] == "stall" and json.loads(l).get("late", 0) >= 2000')" -ge 1 ] \
  || fail "a 3 s pause of the sender left no stall record with its lateness"
[ "$(count "$records" 'json.loads(l)["k"] == "silent"')" = 0 ] || fail "a pause shorter than --silent-after was recorded as silence"

kill -KILL $sender_pid
wait $sender_pid 2> /dev/null || true
sleep 5.5
[ "$(status '["silent"]')" = True ] || fail "no samples for over --silent-after left the host not silent"
[ "$(count "$records" 'json.loads(l)["k"] == "silent"')" = 1 ] || fail "the silence was not recorded once"

sender 0002
sleep 2
[ "$(count state/testhost/boots.jsonl 'True')" = 1 ] || fail "a new boot id did not write one boot record"
"$python" - state/testhost/boots.jsonl <<'EOF' || fail "the boot record after a killed sender is wrong"
import json, sys
r = json.loads(open(sys.argv[1]).readline())
assert r["previous"] == "0001" and r["boot"] == "0002" and r["end"] == "unclean", r
assert r["gap"] >= 5 and r["lastEcho"] is None and 1 <= len(r["samples"]) <= 120, r
assert all(s["b"] == "0001" for s in r["samples"]), r
EOF
sleep 0.5
[ "$(count posts 'True')" = 1 ] && grep -q 'without a clean stop' posts || fail "an unclean end was not posted once"
[ "$(status '["silent"]')" = False ] || fail "the host stays silent after samples resume"

kill -TERM $receiver_pid
wait $receiver_pid 2> /dev/null || true
before=$(count "$records" 'json.loads(l)["k"] == "s"')
receiver
sleep 2.5
[ "$(count state/testhost/boots.jsonl 'True')" = 1 ] || fail "a receiver restart recorded the boot again"
[ "$(count "$records" 'json.loads(l)["k"] == "s"')" -gt "$before" ] || fail "samples stopped being recorded after a receiver restart"

kill -TERM $sender_pid
wait $sender_pid 2> /dev/null || true
sleep 1
sender 0003
sleep 2
"$python" - state/testhost/boots.jsonl <<'EOF' || fail "a sender stopped with SIGTERM did not end its boot cleanly"
import json, sys
r = json.loads(open(sys.argv[1]).readlines()[-1])
assert r["previous"] == "0002" and r["end"] == "clean", r
EOF
[ "$(count posts 'True')" = 1 ] || fail "a clean end was posted"

kill -KILL $sender_pid $receiver_pid 2> /dev/null || true
exit $failed
