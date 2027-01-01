"""host-sampler: one sample a second of a host, recorded on another host.

    host-sampler send --to HOST:PORT --host NAME [--root DIR] [--store PATH]
                      [--builds DIR] [--daemon-cgroup DIR] [--boot-id ID]
    host-sampler receive --port PORT --state-dir DIR --status-dir DIR
                         --host NAME[=ECHO-ADDRESS]... [--silent-after S]
                         [--stall-after S] [--keep-days N] [--post COMMAND]

`send` locks its memory and sends one UDP datagram a second: a JSON object
whose keys and units are under Wire format below. Reading /proc and /sys is all the
loop does. A second thread reads the slow sources (PID 1's last watchdog ping
over D-Bus, the builds directory, the daemon's processes, the store's free space
and the receiver's address), so the loop never waits on D-Bus, DNS or a disk.
At SIGTERM `send` sends a datagram with "end" set, so the receiver tells a clean
stop from a stream that stops.

`receive` appends each datagram from a named host, stamped with its own
clock as "rt", to <state-dir>/<host>/<UTC date>.jsonl, which it keeps
--keep-days days, and sends one ICMP echo a second to each host that names
an echo address, appending the replies there too. Its record kinds:

  s       a sample, as sent, plus rt
  e       an echo reply: rt and rtt in ms
  stall   a sample whose lateness, or whose gap from the one before in the
          same boot, reached --stall-after seconds
  silent  both streams silent for --silent-after seconds: the last sample's
          and the last echo reply's rt

When a sample arrives with a new boot id, one record goes to
<state-dir>/<host>/boots.jsonl: the old and new boot ids, whether the old
stream ended with "end", the old stream's last sample and last echo rt, the
first sample's rt and the gap, and the old boot's last 120 samples. After an
unclean end --post runs with the record's one-line summary as its argument.
<status-dir>/<host>.json holds the host's current silence, rewritten every
second. At start the receiver reads back the newest records, so a restart
neither loses the boot it was watching nor records it again.

Wire format: every sample carries v, h (host), b (boot id), n (sequence
from 0 in each run), t (sender epoch seconds) and late (ms the loop woke
after its schedule). The rest are null when their source is absent:

  ping    seconds since PID 1 last pinged its watchdog
  psi     {memory, io, cpu}: [some avg10, full avg10]
  mem     [MemAvailable, AnonPages, Active+Inactive(file), SUnreclaim,
          MemFree] kB
  arc     [size, c] bytes
  zram    memory used by zram0, bytes
  swap    [pswpin, pswpout] pages since boot
  reclaim [allocstall over all zones, pgscan_direct, pgsteal_direct,
          pgscan_kswapd, pgscan_direct_throttle] since boot: how often a
          process had to reclaim memory itself, the pages it scanned and
          freed, the pages the kernel's reclaim thread scanned, and how
          often a process was made to wait for that thread
  compact [compact_stall, compact_fail, compact_migrate_scanned] since boot:
          direct compactions, those that failed, and pages scanned
  tasks   [procs_running, procs_blocked] now
  daemon  [memory.current, memory.swap.current, high events] of the cgroup
  steal   steal ticks since boot, all cpus
  builds  entries in the builds directory
  procs   number of processes in the daemon's cgroup and its descendants,
          minus one for the daemon itself; includes all builders and their
          child processes
  free    bytes available on the store's file system

The stop datagram carries v, h, b, n, t and end: true only.
"""

import argparse
import collections
import ctypes
import datetime
import json
import os
import re
import select
import signal
import socket
import struct
import subprocess
import sys
import threading
import time

VERSION = 1
MAX_DATAGRAM = 1400
KEEP_SAMPLES = 120
BOOT_ID = re.compile(r"[0-9a-f-]{1,64}")
HOST = re.compile(r"[a-z0-9][a-z0-9.-]{0,62}")

REQUIRED = {"v": int, "h": str, "b": str, "n": int, "t": (int, float)}


def encode(sample):
    data = json.dumps(sample, separators=(",", ":")).encode()
    if len(data) > MAX_DATAGRAM:
        raise ValueError(f"sample of {len(data)} bytes exceeds {MAX_DATAGRAM}")
    return data


def decode(data):
    """Return the sample a datagram holds; ValueError when it is not one."""
    if len(data) > MAX_DATAGRAM:
        raise ValueError("oversized datagram")
    try:
        sample = json.loads(data)
    except (UnicodeDecodeError, json.JSONDecodeError) as e:
        raise ValueError(f"not JSON: {e}") from None
    if not isinstance(sample, dict):
        raise ValueError("not an object")
    for key, kind in REQUIRED.items():
        if not isinstance(sample.get(key), kind) or isinstance(sample.get(key), bool):
            raise ValueError(f"missing or mistyped {key}")
    if sample["v"] != VERSION:
        raise ValueError(f"version {sample['v']}")
    if not HOST.fullmatch(sample["h"]) or not BOOT_ID.fullmatch(sample["b"]):
        raise ValueError("malformed host or boot id")
    if "rt" in sample or "k" in sample:
        raise ValueError("receiver keys in a sample")
    return sample


def read(path):
    try:
        with open(path) as f:
            return f.read()
    except OSError:
        return None


def pressure(root):
    out = {}
    for kind in ("memory", "io", "cpu"):
        text = read(f"{root}/proc/pressure/{kind}")
        if text is None:
            out[kind] = None
            continue
        values = []
        for line in text.splitlines():
            m = re.search(r"avg10=([0-9.]+)", line)
            values.append(float(m[1]) if m else None)
        out[kind] = (values + [None, None])[:2]
    return out


def fields(text, names):
    found = {}
    for line in (text or "").splitlines():
        parts = line.replace(":", " ").split()
        if len(parts) >= 2 and parts[0] in names:
            found[parts[0]] = int(parts[-1] if parts[-1].isdigit() else parts[1])
    return found


def meminfo(root):
    m = fields(read(f"{root}/proc/meminfo"), {"MemAvailable", "AnonPages", "Active(file)", "Inactive(file)", "SUnreclaim", "MemFree"})
    if not m:
        return None
    return [m.get("MemAvailable"), m.get("AnonPages"), m.get("Active(file)", 0) + m.get("Inactive(file)", 0), m.get("SUnreclaim"), m.get("MemFree")]


def arcstats(root):
    text = read(f"{root}/proc/spl/kstat/zfs/arcstats")
    if text is None:
        return None
    m = {}
    for line in text.splitlines():
        parts = line.split()
        if len(parts) == 3 and parts[0] in ("size", "c"):
            m[parts[0]] = int(parts[2])
    return [m.get("size"), m.get("c")]


def zram(root):
    text = read(f"{root}/sys/block/zram0/mm_stat")
    return int(text.split()[2]) if text else None


SWAP = ("pswpin", "pswpout")
ALLOCSTALL = ("allocstall_dma", "allocstall_dma32", "allocstall_normal", "allocstall_movable", "allocstall_device")
SCAN = ("pgscan_direct", "pgsteal_direct", "pgscan_kswapd", "pgscan_direct_throttle")
COMPACT = ("compact_stall", "compact_fail", "compact_migrate_scanned")
VMSTAT = frozenset(SWAP + ALLOCSTALL + SCAN + COMPACT)


def vmstat(root):
    """The swap, reclaim and compact values, from one read of /proc/vmstat."""
    m = fields(read(f"{root}/proc/vmstat"), VMSTAT)

    def values(names):
        return [m.get(n) for n in names] if any(n in m for n in names) else None

    stalls = [m[n] for n in ALLOCSTALL if n in m]
    scan = values(SCAN)
    return {
        "swap": values(SWAP),
        "reclaim": [sum(stalls) if stalls else None, *(scan or [None] * len(SCAN))] if stalls or scan else None,
        "compact": values(COMPACT),
    }


def stat(root):
    """The steal and tasks values, from one read of /proc/stat."""
    text = read(f"{root}/proc/stat")
    if not text:
        return {"steal": None, "tasks": None}
    parts = text.splitlines()[0].split()
    m = fields(text, {"procs_running", "procs_blocked"})
    return {
        "steal": int(parts[8]) if parts[0] == "cpu" and len(parts) > 8 else None,
        "tasks": [m.get("procs_running"), m.get("procs_blocked")] if m else None,
    }


def daemon(cgroup):
    if cgroup is None:
        return None
    current = read(f"{cgroup}/memory.current")
    if current is None:
        return None
    swap = read(f"{cgroup}/memory.swap.current")
    high = fields(read(f"{cgroup}/memory.events"), {"high"}).get("high")
    return [int(current), int(swap) if swap else None, high]


def processes(cgroup):
    """Count the processes in the cgroup and all its descendants. With
    `use-cgroups`, Nix moves itself and each build into child cgroups."""
    if read(f"{cgroup}/cgroup.procs") is None:
        return None
    return sum(len((read(f"{d}/cgroup.procs") or "").split()) for d, _, _ in os.walk(cgroup))


class Slow:
    """The sources a stalled system can block on, read off the send loop."""

    def __init__(self, args):
        self.args = args
        self.ping_us = None
        self.builds = None
        self.procs = None
        self.free = None
        self.target = None

    def run(self):
        resolved_at = -3600.0
        while True:
            now = time.monotonic()
            if self.target is None and now - resolved_at >= 5 or now - resolved_at >= 60:
                resolved_at = now
                self.target = self.resolve() or self.target
            self.ping_us = self.ping()
            if self.args.builds:
                try:
                    self.builds = len(os.listdir(self.args.builds))
                except OSError:
                    self.builds = None
            if self.args.daemon_cgroup:
                procs = processes(self.args.daemon_cgroup)
                self.procs = max(procs - 1, 0) if procs is not None else None
            if self.args.store:
                try:
                    st = os.statvfs(self.args.store)
                    self.free = st.f_bavail * st.f_frsize
                except OSError:
                    self.free = None
            time.sleep(1)

    def resolve(self):
        host, _, port = self.args.to.rpartition(":")
        try:
            info = socket.getaddrinfo(host.strip("[]"), int(port), type=socket.SOCK_DGRAM)
        except (OSError, ValueError):
            return None
        return info[0][0], info[0][4]

    def ping(self):
        try:
            out = subprocess.run(
                ["busctl", "get-property", "org.freedesktop.systemd1", "/org/freedesktop/systemd1",
                 "org.freedesktop.systemd1.Manager", "WatchdogLastPingTimestampMonotonic"],
                capture_output=True, text=True, timeout=5, check=True,
            ).stdout.split()
            return int(out[1]) if len(out) == 2 and out[0] == "t" and 0 < int(out[1]) < 1 << 63 else None
        except (OSError, subprocess.SubprocessError, ValueError):
            return self.ping_us


def send(args):
    libc = ctypes.CDLL(None, use_errno=True)
    if libc.mlockall(3) != 0:
        print(f"host-sampler: mlockall failed: {os.strerror(ctypes.get_errno())}", file=sys.stderr)
    boot = args.boot_id or read(f"{args.root}/proc/sys/kernel/random/boot_id").strip()
    slow = Slow(args)
    threading.stack_size(1 << 18)
    threading.Thread(target=slow.run, daemon=True).start()
    socks = {}
    state = {"n": 0}

    def transmit(sample):
        target = slow.target
        if target is None:
            return
        family, address = target
        if family not in socks:
            socks[family] = socket.socket(family, socket.SOCK_DGRAM)
            socks[family].setblocking(False)
        try:
            socks[family].sendto(encode(sample), address)
        except (OSError, ValueError):
            pass

    def stop(signum, frame):
        transmit({"v": VERSION, "h": args.host, "b": boot, "n": state["n"], "t": round(time.time(), 3), "end": True})
        sys.exit(0)

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    due = time.monotonic()
    while True:
        now = time.monotonic()
        late = max(now - due, 0.0)
        ping = None
        if slow.ping_us is not None:
            ping = round(time.clock_gettime(time.CLOCK_MONOTONIC) - slow.ping_us / 1e6, 3)
        transmit({
            "v": VERSION, "h": args.host, "b": boot, "n": state["n"],
            "t": round(time.time(), 3), "late": int(late * 1000), "ping": ping,
            "psi": pressure(args.root), "mem": meminfo(args.root), "arc": arcstats(args.root),
            "zram": zram(args.root), **vmstat(args.root), "daemon": daemon(args.daemon_cgroup),
            **stat(args.root), "builds": slow.builds, "procs": slow.procs, "free": slow.free,
        })
        state["n"] += 1
        due = due + 1 if late < 1 else now + 1
        time.sleep(max(due - time.monotonic(), 0))


def replace(path, text):
    tmp = f"{path}.tmp"
    with open(tmp, "w") as f:
        f.write(text)
    os.replace(tmp, path)


def tail_lines(path, size=1 << 20):
    try:
        with open(path, "rb") as f:
            f.seek(0, os.SEEK_END)
            f.seek(max(f.tell() - size, 0))
            data = f.read()
    except OSError:
        return []
    lines = data.split(b"\n")[1:] if len(data) == size else data.split(b"\n")
    out = []
    for line in lines:
        try:
            out.append(json.loads(line))
        except (UnicodeDecodeError, json.JSONDecodeError):
            pass
    return out


class Watched:
    def __init__(self, name, echo, args):
        self.name, self.echo, self.args = name, echo, args
        self.dir = os.path.join(args.state_dir, name)
        os.makedirs(self.dir, exist_ok=True)
        self.boot = None
        self.ended = False
        self.last_sample = None
        self.last_echo = None
        self.echo_end = None
        self.ring = collections.deque(maxlen=KEEP_SAMPLES)
        self.silent = False
        self.started = time.time()
        self.pruned = None
        self.recover()

    def day_files(self):
        return sorted(f for f in os.listdir(self.dir) if re.fullmatch(r"\d{4}-\d{2}-\d{2}\.jsonl", f))

    def recover(self):
        for name in self.day_files()[-2:]:
            for r in tail_lines(os.path.join(self.dir, name)):
                kind = r.get("k")
                if kind == "s":
                    if r.get("b") != self.boot:
                        self.ring.clear()
                    self.boot, self.ended, self.last_sample = r["b"], bool(r.get("end")), r["rt"]
                    if not r.get("end"):
                        self.ring.append(r)
                elif kind == "e":
                    self.last_echo = r["rt"]
                elif kind == "silent":
                    self.silent = True
                if kind in ("s", "e"):
                    self.silent = False

    def append(self, record, now):
        day = datetime.datetime.fromtimestamp(now, datetime.timezone.utc).strftime("%Y-%m-%d")
        with open(os.path.join(self.dir, f"{day}.jsonl"), "a") as f:
            f.write(json.dumps(record, separators=(",", ":")) + "\n")

    def prune(self, now):
        cutoff = datetime.datetime.fromtimestamp(now - self.args.keep_days * 86400, datetime.timezone.utc).strftime("%Y-%m-%d")
        for name in self.day_files():
            if name[:10] < cutoff:
                os.remove(os.path.join(self.dir, name))

    def sample(self, s, now):
        stall = None
        if self.boot != s["b"]:
            if self.boot is not None:
                self.new_boot(s, now)
            self.ring.clear()
        elif self.last_sample is not None and not self.ended and now - self.last_sample >= self.args.stall_after:
            stall = {"gap": round(now - self.last_sample, 3)}
        if s.get("late", 0) >= self.args.stall_after * 1000:
            stall = dict(stall or {}, late=s["late"])
        record = dict(s, k="s", rt=round(now, 3))
        self.append(record, now)
        if stall:
            self.append(dict(stall, k="stall", rt=round(now, 3), b=s["b"], n=s["n"]), now)
        self.boot, self.ended, self.last_sample, self.silent = s["b"], bool(s.get("end")), now, False
        self.echo_end = None
        if not s.get("end"):
            self.ring.append(record)

    def new_boot(self, s, now):
        last = self.last_sample
        echo = self.echo_end if self.echo_end is not None else self.last_echo
        echo_after = None if echo is None else round(echo - last, 3)
        record = {
            "rt": round(now, 3), "host": self.name, "boot": s["b"], "previous": self.boot,
            "end": "clean" if self.ended else "unclean", "lastSample": last, "lastEcho": echo,
            "gap": round(now - last, 3), "echoAfterSample": echo_after,
            "maxLate": max((r.get("late", 0) for r in self.ring), default=None),
            "samples": list(self.ring),
        }
        with open(os.path.join(self.dir, "boots.jsonl"), "a") as f:
            f.write(json.dumps(record, separators=(",", ":")) + "\n")
        if not self.ended and self.args.post:
            subprocess.Popen([self.args.post, summary(record)], stdin=subprocess.DEVNULL)

    def echoed(self, rtt, now):
        # The first echo outage since the last sample ends the old boot's
        # echoes; replies after it come from the next boot.
        if self.echo_end is None and self.last_echo is not None and now - self.last_echo >= 3:
            self.echo_end = self.last_echo
        self.last_echo, self.silent = now, False
        self.append({"k": "e", "rt": round(now, 3), "rtt": round(rtt * 1000, 3)}, now)

    def tick(self, now):
        heard = max(t for t in (self.last_sample, self.last_echo, self.started) if t is not None)
        if not self.silent and now - heard >= self.args.silent_after:
            self.silent = True
            self.append({"k": "silent", "rt": round(now, 3), "lastSample": self.last_sample, "lastEcho": self.last_echo}, now)
        status = {
            "host": self.name, "silent": self.silent, "ended": self.ended,
            "lastSample": self.last_sample, "lastEcho": self.last_echo, "updated": round(now, 3),
        }
        replace(os.path.join(self.args.status_dir, f"{self.name}.json"), json.dumps(status) + "\n")
        day = int(now // 86400)
        if self.pruned != day:
            self.pruned = day
            self.prune(now)


def summary(r):
    text = f"{r['host']}: boot {r['previous']} ended without a clean stop; the next boot's first sample came {r['gap']:.0f} s after its last."
    if r["echoAfterSample"] is None:
        text += " No echo reply was recorded to set against the samples."
    elif r["echoAfterSample"] >= 5:
        text += f" Echo replies outlasted the samples by {r['echoAfterSample']:.0f} s: the kernel answered while userspace was stalled."
    else:
        text += " Echo replies stopped with the samples: a panic, a hard hang or a reset from outside; read pstore, and compare the gap with the watchdog's timeouts."
    if r["maxLate"]:
        text += f" Largest sampler lateness in its last {len(r['samples'])} samples: {r['maxLate']} ms."
    return text


class Echo:
    """ICMP echo through unprivileged ping sockets, one per address family."""

    def __init__(self):
        self.socks = {}
        self.sent = {}
        self.seq = 0

    def sock(self, family):
        if family not in self.socks:
            proto = socket.IPPROTO_ICMPV6 if family == socket.AF_INET6 else socket.IPPROTO_ICMP
            self.socks[family] = socket.socket(family, socket.SOCK_DGRAM, proto)
            self.socks[family].setblocking(False)
        return self.socks[family]

    def send(self, watched, address):
        family, sockaddr = address
        kind = 128 if family == socket.AF_INET6 else 8
        self.seq = (self.seq + 1) % 65536
        self.sent[self.seq] = (watched, time.monotonic())
        try:
            self.sock(family).sendto(struct.pack("!BBHHH", kind, 0, 0, 0, self.seq), sockaddr)
        except OSError:
            pass

    def receive(self, sock, now):
        try:
            data = sock.recv(256)
        except OSError:
            return
        if len(data) >= 8 and data[0] in (0, 129):
            entry = self.sent.pop(struct.unpack("!H", data[6:8])[0], None)
            if entry:
                entry[0].echoed(time.monotonic() - entry[1], now)


def receive(args):
    os.makedirs(args.status_dir, exist_ok=True)
    hosts = {}
    for spec in args.host:
        name, _, echo = spec.partition("=")
        hosts[name] = Watched(name, echo or None, args)
    listener = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM)
    listener.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 0)
    listener.bind(("::", args.port))
    echo = Echo()
    addresses = {}
    tick = time.monotonic()
    resolved = -3600.0
    while True:
        if time.monotonic() - resolved >= 60:
            resolved = time.monotonic()
            for w in hosts.values():
                if w.echo:
                    try:
                        info = socket.getaddrinfo(w.echo, None, type=socket.SOCK_DGRAM)
                        addresses[w.name] = (info[0][0], info[0][4])
                    except OSError:
                        pass
        ready, _, _ = select.select([listener, *echo.socks.values()], [], [], max(tick - time.monotonic(), 0))
        now = time.time()
        for sock in ready:
            if sock is listener:
                data = listener.recv(MAX_DATAGRAM + 1)
                try:
                    s = decode(data)
                except ValueError as e:
                    print(f"host-sampler: dropped a datagram: {e}", file=sys.stderr)
                    continue
                if s["h"] in hosts:
                    hosts[s["h"]].sample(s, now)
            else:
                echo.receive(sock, now)
        if time.monotonic() >= tick:
            tick += 1
            cutoff = time.monotonic() - 10
            echo.sent = {k: v for k, v in echo.sent.items() if v[1] >= cutoff}
            for w in hosts.values():
                if w.name in addresses:
                    echo.send(w, addresses[w.name])
                w.tick(now)


def main():
    parser = argparse.ArgumentParser(prog="host-sampler")
    sub = parser.add_subparsers(dest="command", required=True)
    s = sub.add_parser("send")
    s.add_argument("--to", required=True)
    s.add_argument("--host", required=True)
    s.add_argument("--root", default="")
    s.add_argument("--store")
    s.add_argument("--builds")
    s.add_argument("--daemon-cgroup")
    s.add_argument("--boot-id")
    r = sub.add_parser("receive")
    r.add_argument("--port", type=int, required=True)
    r.add_argument("--state-dir", required=True)
    r.add_argument("--status-dir", required=True)
    r.add_argument("--host", action="append", required=True)
    r.add_argument("--silent-after", type=float, default=15)
    r.add_argument("--stall-after", type=float, default=5)
    r.add_argument("--keep-days", type=int, default=14)
    r.add_argument("--post")
    args = parser.parse_args()
    if args.command == "receive":
        for spec in args.host:
            if not HOST.fullmatch(spec.partition("=")[0]):
                parser.error(f"malformed host {spec}")
    return send(args) if args.command == "send" else receive(args)


if __name__ == "__main__":
    sys.exit(main())
