"""nix-sandbox-reaper: remove Nix build directories whose builder is gone.

    nix-sandbox-reaper [--builds-dir DIR] [--proc DIR] [--min-age SECONDS]

Nix creates each build's directory as <build-dir>/nix-<pid>-<n>, where <pid>
is the process running the build (a nix-daemon worker, or a nix command
building without the daemon), and removes it when that build ends. The
builder dies with that process (PR_SET_PDEATHSIG), so once the process is
gone nothing can use the directory or register what was built in it.

A directory is removed when its name has that form, it is a directory rather
than a symlink, its ctime is at least --min-age seconds old, and no Nix
process holds <pid>: <proc>/<pid> does not exist, or the command name in
<proc>/<pid>/stat begins with neither `nix` nor `.nix` (a wrapped program),
so another program took the pid after the creator died. A pid another Nix
process took keeps the directory. Liveness reads no clock.

The program creates no file, so it works on a file system at its quota,
where unlink still succeeds. Instances may run at once: an entry another
instance removed first is not an error. Exit 1 when a removal failed.
"""

import argparse
import os
import re
import shutil
import sys
import time

NAME = re.compile(r"nix-([1-9][0-9]*)-[0-9]+")
NIX_COMMAND = (b"nix", b".nix")


def command(proc, pid):
    """The command name of the process holding pid, or None when no process
    holds it. Unreadable for any other reason raises."""
    try:
        with open(os.path.join(proc, str(pid), "stat"), "rb") as stat:
            data = stat.read()
    except (FileNotFoundError, ProcessLookupError):
        return None
    # "<pid> (<comm>) <state> ...": the name may hold spaces and parentheses,
    # so it ends at the last ")".
    return data[data.index(b"(") + 1:data.rindex(b")")]


def remove(path, failures):
    def onexc(function, target, exc):
        if isinstance(exc, FileNotFoundError):
            return
        failures.append(f"{target}: {exc}")

    shutil.rmtree(path, onexc=onexc)


def main():
    parser = argparse.ArgumentParser(prog="nix-sandbox-reaper")
    parser.add_argument("--builds-dir", default="/nix/var/nix/builds")
    parser.add_argument("--proc", default="/proc")
    parser.add_argument("--min-age", type=float, default=3600)
    args = parser.parse_args()

    try:
        entries = list(os.scandir(args.builds_dir))
    except FileNotFoundError:
        print(f"{args.builds_dir} does not exist")
        return 0
    now = time.time()
    kept = removed = 0
    failures = []
    for entry in entries:
        match = NAME.fullmatch(entry.name)
        try:
            if not match or not entry.is_dir(follow_symlinks=False):
                continue
            ctime = entry.stat(follow_symlinks=False).st_ctime
        except FileNotFoundError:
            continue
        if now - ctime < args.min_age:
            kept += 1
            continue
        pid = int(match.group(1))
        name = command(args.proc, pid)
        if name is None:
            reason = f"no process holds pid {pid}"
        elif not name.startswith(NIX_COMMAND):
            reason = f"pid {pid} is held by {name.decode(errors='replace')!r}"
        else:
            kept += 1
            continue
        before = len(failures)
        remove(entry.path, failures)
        if len(failures) == before:
            removed += 1
            print(f"removed {entry.path}: {reason}")
    for failure in failures:
        print(f"could not remove {failure}", file=sys.stderr)
    print(f"removed {removed}, kept {kept} live or young")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
