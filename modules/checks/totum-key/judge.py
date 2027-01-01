"""Judge two runs of the generator of a totum key: <one> <two> <seen> <output>.

`one` and `two` are the folders it wrote, `seen` the arguments and environment
of every program it called, `output` what it printed. Prints the first fault
found, never a key, and exits with 1.
"""

import hashlib
import re
import sys
from pathlib import Path


def fault(one: Path, two: Path, seen: bytes, output: bytes) -> str | None:
    for folder in (one, two):
        if sorted(p.name for p in folder.iterdir()) != ["fingerprint", "key"]:
            return "other files than key and fingerprint"
        key = (folder / "key").read_bytes()
        fingerprint = (folder / "fingerprint").read_bytes()
        if not re.fullmatch(rb"totum_key_[0-9a-f]{64}", key):
            return "form of the key"
        if not re.fullmatch(rb"sha256:[0-9a-f]{64}", fingerprint):
            return "form of the fingerprint"
        if fingerprint.decode() != "sha256:" + hashlib.sha256(key).hexdigest():
            return "fingerprint of another text"
        digits = key.removeprefix(b"totum_key_")
        if digits in seen:
            return "the key in arguments or environment"
        if digits in output:
            return "the key in the output"
    if (one / "key").read_bytes() == (two / "key").read_bytes():
        return "the same key twice"
    return None


if __name__ == "__main__":
    one, two, seen, output = map(Path, sys.argv[1:])
    found = fault(one, two, seen.read_bytes(), output.read_bytes())
    if found:
        print(found)
        sys.exit(1)
