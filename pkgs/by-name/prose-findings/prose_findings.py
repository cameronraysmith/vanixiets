"""Print every finding of the prose gate in the tree of a commit, and their number by area.

Usage: prose-findings COMMIT

The findings go to standard output, the table to standard error. Exit status: 0
however many findings there are, 2 when the gate could not complete.
"""

import collections
import os
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

FINDING = re.compile(r"^(.+?):\d+: [\w-]+(?:\.\w+)?: ")
MARKDOWN = (".md", ".mdx")
# The first area whose test a path passes is its area.
AREAS = [
    ("code comments", lambda p: not p.endswith(MARKDOWN)),
    ("agent instructions", lambda p: p.startswith("modules/home/ai/plugins/agent-context-")),
    ("skills", lambda p: "/.apm/" in p or p.startswith("modules/home/ai/openspec/assets/")),
    ("docs site", lambda p: p.startswith("packages/docs/")),
    ("open OpenSpec changes", lambda p: p.startswith("openspec/changes/")),
    ("specifications", lambda p: p.startswith("openspec/specs/")),
    ("READMEs", lambda p: os.path.basename(p) == "README.md"),
    ("other", lambda p: True),
]


# The gate looks up the commit of each finding one after another, so the files
# are shared out among this many runs of it.
RUNS = 4


def judge(commit, files):
    """The gate's findings in some of a commit's files, or None when it could not complete."""
    paths = [f":(literal){f}" for f in files]
    result = subprocess.run(["prose-gate", "--tree", commit, "--", *paths], capture_output=True, text=True)
    if result.returncode not in (0, 1):
        print(result.stderr, end="", file=sys.stderr)
        return None
    return result.stdout.splitlines()


def main(argv):
    if len(argv) != 1 or argv[0].startswith("-"):
        print(__doc__, file=sys.stderr)
        return 0 if argv in (["-h"], ["--help"]) else 2
    listed = subprocess.run(["git", "ls-tree", "-r", "-z", "--full-tree", "--name-only", argv[0]], stdout=subprocess.PIPE, text=True)
    if listed.returncode != 0:
        return 2
    files = listed.stdout.split("\0")[:-1]
    with ThreadPoolExecutor(RUNS) as pool:
        parts = list(pool.map(judge, [argv[0]] * RUNS, [files[i::RUNS] for i in range(RUNS)]))
    if None in parts:
        return 2
    found = collections.Counter()
    for line in sorted(line for part in parts for line in part):
        print(line)
        path = FINDING.match(line)[1]
        found[next(name for name, holds in AREAS if holds(path))] += 1
    for name, _ in AREAS:
        print(f"{found[name]:7}  {name}", file=sys.stderr)
    print(f"{found.total():7}  in all", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
