"""unclean-boot-guard: record how each boot ended and hold work after repeated resets.

    unclean-boot-guard boot --state-dir DIR --host NAME --notice-file FILE
                            [--hold-file FILE --count N --window SECONDS
                             --release COMMAND] [--boot-id ID] [--now EPOCH]
    unclean-boot-guard shutdown --state-dir DIR

`boot` runs once early in each boot. The previous boot ended cleanly when
<state-dir>/running is absent, since `shutdown` removes it at a clean
shutdown; any other content but this boot's id means the previous boot ended
without one (a reset, a power cut, a panic). The boot is appended to
<state-dir>/history as `<boot-id> <epoch> clean|unclean`, the last 50 kept,
and `running` is written with this boot's id.

With --hold-file, when this boot follows an unclean end and, counting it, at
least --count boots that followed one started within the last --window
seconds, the hold file is created. A history line that does not parse counts
as one such boot, since the history cannot show it was not one. Nothing here
removes the hold file: a person does, after reading why the host reset.

After every unclean end the notice file holds one line for a person, naming
the host and, when the hold file exists, that work is held and --release.
A second `boot` in the same boot (the unit restarted) records nothing and
writes no notice. Every file is replaced through a rename and synced with its
directory, so a reset during a write leaves the old or the new content. Exit 1 when a file cannot be read
or written.
"""

import argparse
import os
import re
import sys
import time

KEEP = 50
LINE = re.compile(r"([0-9a-f-]{1,64}) ([0-9]+) (clean|unclean)")


def replace(path, text):
    tmp = f"{path}.tmp"
    with open(tmp, "w") as f:
        f.write(text)
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, path)
    d = os.open(os.path.dirname(path) or ".", os.O_RDONLY)
    try:
        os.fsync(d)
    finally:
        os.close(d)


def read_history(path):
    """Return the parsed entries and whether any line failed to parse."""
    try:
        with open(path, "rb") as f:
            raw = f.read()
    except FileNotFoundError:
        return [], False
    try:
        text = raw.decode()
    except UnicodeDecodeError:
        return [], True
    entries, corrupt = [], False
    for line in text.splitlines():
        m = LINE.fullmatch(line)
        if m:
            entries.append((m[1], int(m[2]), m[3]))
        else:
            corrupt = True
    return entries, corrupt


def boot(args):
    state = args.state_dir
    history_path = os.path.join(state, "history")
    running_path = os.path.join(state, "running")
    hold = args.hold_file
    boot_id = args.boot_id
    if boot_id is None:
        with open("/proc/sys/kernel/random/boot_id") as f:
            boot_id = f.read().strip()
    now = int(time.time()) if args.now is None else args.now
    os.makedirs(state, exist_ok=True)

    entries, corrupt = read_history(history_path)
    if any(e[0] == boot_id for e in entries):
        replace(running_path, boot_id + "\n")
        print(f"unclean-boot-guard: boot {boot_id} is already recorded")
        return 0

    try:
        with open(running_path) as f:
            previous = f.read().strip()
        unclean = previous != boot_id
    except FileNotFoundError:
        unclean = False

    end = "unclean" if unclean else "clean"
    earlier = sum(
        1 for e in entries if e[2] == "unclean" and 0 <= now - e[1] <= args.window
    )
    held_before = bool(hold) and os.path.exists(hold)
    hold_now = bool(hold) and unclean and 1 + earlier + corrupt >= args.count
    if hold_now and not held_before:
        replace(hold, f"{now} {boot_id}\n")
    entries = (entries + [(boot_id, now, end)])[-KEEP:]
    replace(history_path, "".join(f"{i} {t} {s}\n" for i, t, s in entries))
    replace(running_path, boot_id + "\n")

    held = held_before or hold_now
    print(f"unclean-boot-guard: the boot before {boot_id} ended {end}; held: {held}")
    if unclean:
        notice = f"{args.host}: the previous boot ended without a clean shutdown."
        if held_before:
            notice += f" Held work stays held. Release: {args.release}"
        elif hold_now:
            minutes = args.window // 60
            reason = f"{1 + earlier + corrupt} unclean ends within {minutes} minutes"
            if corrupt:
                reason += ", counting an unreadable history as one"
            notice += f" Work is held ({reason}). Release: {args.release}"
        replace(args.notice_file, notice + "\n")
    return 0


def shutdown(args):
    try:
        os.remove(os.path.join(args.state_dir, "running"))
    except FileNotFoundError:
        pass
    return 0


def main():
    parser = argparse.ArgumentParser(prog="unclean-boot-guard")
    sub = parser.add_subparsers(dest="command", required=True)
    b = sub.add_parser("boot")
    b.add_argument("--state-dir", required=True)
    b.add_argument("--host", required=True)
    b.add_argument("--notice-file", required=True)
    b.add_argument("--hold-file")
    b.add_argument("--boot-id")
    b.add_argument("--now", type=int)
    b.add_argument("--count", type=int, default=2)
    b.add_argument("--window", type=int, default=3600)
    b.add_argument("--release", default="remove the hold file")
    s = sub.add_parser("shutdown")
    s.add_argument("--state-dir", required=True)
    args = parser.parse_args()
    try:
        return boot(args) if args.command == "boot" else shutdown(args)
    except OSError as e:
        print(f"unclean-boot-guard: {e}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
