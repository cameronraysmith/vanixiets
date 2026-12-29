"""What another account sees of the processes: prints each command line that
holds the token, and how many commands of Git it saw at all, until it is
stopped.

onlooker.py TOKEN-FILE RESULT
"""

import json
import sys
from pathlib import Path

token = Path(sys.argv[1]).read_bytes().strip()
with_token, git = set(), set()
while True:
    for file in Path("/proc").glob("[0-9]*/cmdline"):
        try:
            line = file.read_bytes()
        except OSError:
            continue
        words = line.replace(b"\0", b" ").decode(errors="replace")
        if words in with_token | git:
            continue
        if token in line:
            with_token.add(words)
        elif b"git-remote-https" in line:
            git.add(words)
        else:
            continue
        found = {"with token": sorted(with_token), "git": sorted(git)}
        Path(sys.argv[2]).write_text(json.dumps(found))
