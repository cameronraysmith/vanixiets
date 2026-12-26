"""rehearse.py <program> <mutant>...: run queue-bypass-probe over planted journals."""

import datetime
import json
import os
import pathlib
import subprocess
import sys
import tempfile
import time

NOW = time.time()
# As journalctl does with --unit, --since and --grep, and its exit status 1
# without a match.
JOURNALCTL = f"""#!{sys.executable}
import os, sys
if os.environ.get("DENIED"):
    sys.exit("No journal files were opened due to insufficient permissions.")
args = dict(a.split("=", 1) for a in sys.argv[1:] if "=" in a)
lines = [l.split("\\t", 1) for l in open(os.environ["PLANTED"] + "/" + args["--unit"])]
found = [l for at, l in lines if float(at) >= float(args["--since"][1:]) and args["--grep"] in l]
sys.stdout.writelines(found)
sys.exit(not found)
"""


def sha(n):
    return f"{n:040x}"


def push(ago, repo, n, branch="main", pr=None, tag=None):
    ts = datetime.datetime.fromtimestamp(NOW - ago, datetime.timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")
    return NOW - ago, json.dumps({"ts": ts, "event": "ChangeRequest", "repo_id": repo, "branch": tag or branch, "sha": sha(n), "pr": pr, "tag": tag})


def landing(ago, n, more=""):
    ts = datetime.datetime.fromtimestamp(NOW - ago, datetime.timezone.utc).isoformat(timespec="milliseconds")
    return NOW - ago, f'time={ts} level=INFO msg="batch landed" batch=1 sha={sha(n)} prs=1{more}'


def series(program, directory, nixbot, queue):
    """What one more run writes: the commits by repository, the tags, the unread lines."""
    for unit, lines in (("nixbot.service", nixbot), ("gitea-mq.service", queue)):
        (directory / unit).write_text("".join(f"{at}\t{line}\n" for at, line in lines))
    subprocess.run([program, directory / "repositories.json", directory / "state.json", directory / "out.prom", "acme/served"], check=True)
    text = (directory / "out.prom").read_text().splitlines()
    unread = [int(line.split()[1]) for line in text if line.startswith("vanixiets_queue_bypass_unread_lines ")]
    lines = [line for line in text if line.startswith("vanixiets_queue_outside_push")]
    tags = [line.split("{")[1].split("}")[0] for line in text if line.startswith("vanixiets_tag_push_timestamp_seconds{")]
    return {line.split('repository="')[1].split('"')[0]: int(line.split('commit="')[1].split('"')[0], 16) for line in lines}, tags, *unread


def rehearse(program):
    """The answers of four runs, the later ones over a growing journal."""
    with tempfile.TemporaryDirectory() as d:
        directory = pathlib.Path(d)
        (directory / "journalctl").write_text(JOURNALCTL)
        (directory / "journalctl").chmod(0o755)
        os.environ["PATH"] = f"{d}:{PATH}"
        os.environ["PLANTED"] = d
        (directory / "repositories.json").write_text(json.dumps({"1": "acme/served", "2": "acme/new"}))
        nixbot = [
            push(9000, "2", 1),
            push(8000, "1", 2),
            push(7000, "1", 3, branch="topic"),
            push(6500, "1", 4, pr=7),
            push(6000, "3", 5),
        ]
        queue = [landing(8004, 2)]
        quiet = series(program, directory, nixbot, queue)
        state = json.loads((directory / "state.json").read_text())
        state["until"] = NOW - 5000
        (directory / "state.json").write_text(json.dumps(state))
        # A push past the queue, one that is seconds old, and the other
        # repository's first landing with a push past the queue after it. The
        # commit GitHub gave a stack is not the one the queue names, and two
        # lines, one of each journal, cannot be read. A tag named main is no
        # push to main, and the tags of the other repository are not reported.
        nixbot += [
            push(1100, "1", 10),
            push(3500, "1", 12, tag="main"),
            push(3400, "1", 13, tag='v"1'),
            push(3300, "2", 14, tag="v1"),
            (NOW - 1000, '{"event": "ChangeRequest", "ts": 1'),
        ]
        queue += [landing(1000, 11, ' via="stack merge" pr=1'), (NOW - 900, 'msg="batch landed" sha=')]
        nixbot += [push(4000, "1", 6), push(3000, "2", 7), push(2000, "2", 8), push(5, "1", 9)]
        queue += [landing(3004, 7)]
        outside = series(program, directory, nixbot, queue)
        kept = series(program, directory, nixbot, queue)
        return quiet, outside, kept


PATH = os.environ["PATH"]
outside = {"acme/served": 6, "acme/new": 8}
tags = [f'repository="acme/served",tag="{tag}",commit="{sha(n)}"' for tag, n in (("main", 12), ('v\\"1', 13))]
# The queue's line is within the overlap the next run reads again.
expected = (({}, [], 0), (outside, tags, 2), (outside, tags, 1))
program, *mutants = sys.argv[1:]
got = rehearse(program)
assert got == expected, got
for mutant in mutants:
    got = rehearse(mutant)
    assert got != expected, f"the mutant {mutant} changes nothing"
    print(f"mutant rejected: {got}")

with tempfile.TemporaryDirectory() as d:
    directory = pathlib.Path(d)
    (directory / "journalctl").write_text(JOURNALCTL)
    (directory / "journalctl").chmod(0o755)
    (directory / "repositories.json").write_text("{}")
    run = subprocess.run(
        [program, directory / "repositories.json", directory / "state.json", directory / "out.prom"],
        env={**os.environ, "PATH": f"{d}:{PATH}", "DENIED": "1"},
    )
    assert run.returncode != 0 and not (directory / "out.prom").exists(), "an unreadable journal passed for a quiet one"
print("ok")
