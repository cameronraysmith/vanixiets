"""rehearse.py <program> <mutant>...: run tag-push-probe over planted journals."""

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


def push(ago, repo, n, branch="main", pr=None, tag=None):
    ts = datetime.datetime.fromtimestamp(NOW - ago, datetime.timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")
    return NOW - ago, json.dumps({"ts": ts, "event": "ChangeRequest", "repo_id": repo, "branch": tag or branch, "sha": f"{n:040x}", "pr": pr, "tag": tag})


def prepare(d):
    directory = pathlib.Path(d)
    (directory / "journalctl").write_text(JOURNALCTL)
    (directory / "journalctl").chmod(0o755)
    (directory / "repositories.json").write_text(json.dumps({"1": "acme/tagged"}))
    return directory, [directory / "repositories.json", directory / "state.json", directory / "out.prom"]


def rehearse(program):
    """The tags and the number of unread lines of three runs over a growing journal."""
    with tempfile.TemporaryDirectory() as d:
        directory, arguments = prepare(d)
        env = {**os.environ, "PATH": f"{d}:{os.environ['PATH']}", "PLANTED": d}
        answers = []

        def run(lines):
            (directory / "nixbot.service").write_text("".join(f"{at}\t{line}\n" for at, line in lines))
            subprocess.run([program, *arguments], check=True, env=env)
            text = (directory / "out.prom").read_text().splitlines()
            unread = [int(line.split()[1]) for line in text if line.startswith("vanixiets_tag_push_unread_lines ")]
            tags = [line.split("{")[1].split("}")[0] for line in text if line.startswith("vanixiets_tag_push_timestamp_seconds{")]
            answers.append((tags, *unread))

        # A push to main, a pull request, and a tag of another repository.
        lines = [push(8000, "1", 2), push(6500, "1", 4, pr=7), push(6000, "2", 5, tag="v1")]
        run(lines)
        # A tag named main, one with a quote in its name, and a cut-off line.
        lines += [push(20, "1", 12, tag="main"), push(10, "1", 13, tag='v"1'), (NOW - 5, '{"event": "ChangeRequest", "ts": 1')]
        run(lines)
        # The journal has forgotten the tags; the program has not.
        run([])
        return answers


tags = [f'repository="acme/tagged",tag="{tag}",commit="{n:040x}"' for tag, n in (("main", 12), ('v\\"1', 13))]
expected = [([], 0), (tags, 1), (tags, 0)]
program, *mutants = sys.argv[1:]
got = rehearse(program)
assert got == expected, got
for mutant in mutants:
    got = rehearse(mutant)
    assert got != expected, f"the mutant {mutant} changes nothing"
    print(f"mutant rejected: {got}")

with tempfile.TemporaryDirectory() as d:
    directory, arguments = prepare(d)
    denied = subprocess.run([program, *arguments], env={**os.environ, "PATH": f"{d}:{os.environ['PATH']}", "DENIED": "1"})
    assert denied.returncode != 0 and not (directory / "out.prom").exists(), "an unreadable journal passed for a quiet one"
print("ok")
