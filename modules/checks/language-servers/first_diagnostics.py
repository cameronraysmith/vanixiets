"""Require the first diagnostics list for each version of a Lean file to be the final one.

Usage: first_diagnostics.py PROJECT CASE COMMAND [ARG...]. omp takes the first
list published for a document version as the answer. The slow texts keep Lean
elaborating before it reaches the error on their last line. In the hurried case
each version replaces one Lean is still elaborating, and only the last may get a
list.
"""

import json
import subprocess
import sys
import time
from pathlib import Path
from threading import Timer

TIMEOUT_S = 60

SLOW = "example : True := by\n  sleep 700\n  trivial\n"
FAST_BROKEN = 'def x : Nat := "a"\n'
SLOW_BROKEN = SLOW + "example : 1 = 2 := by decide\n"
FAST_CLEAN = "def x : Nat := 1\n"
SLOW_CLEAN = SLOW + "example : 1 = 1 := by decide\n"

CASES = {
    "opened": [SLOW_BROKEN],
    "edited": [FAST_CLEAN, SLOW_BROKEN, FAST_BROKEN, SLOW_CLEAN, SLOW_BROKEN],
    "hurried": [SLOW_BROKEN, SLOW_CLEAN, SLOW_BROKEN],
}
BROKEN = {FAST_BROKEN, SLOW_BROKEN}


def main() -> int:
    root = Path(sys.argv[1]).resolve()
    hurried = sys.argv[2] == "hurried"
    texts = CASES[sys.argv[2]]
    uri = (root / "Edited.lean").as_uri()
    server = subprocess.Popen(
        sys.argv[3:], cwd=root, stdin=subprocess.PIPE, stdout=subprocess.PIPE
    )
    timer = Timer(TIMEOUT_S, server.kill)
    timer.start()

    def send(**message) -> None:
        body = json.dumps({"jsonrpc": "2.0", **message}).encode()
        server.stdin.write(b"Content-Length: %d\r\n\r\n" % len(body) + body)
        server.stdin.flush()

    def messages():
        length = 0
        while line := server.stdout.readline():
            if line == b"\r\n":
                yield json.loads(server.stdout.read(length))
                continue
            name, _, value = line.partition(b":")
            if name.lower() == b"content-length":
                length = int(value)

    def open_file(version: int, text: str) -> None:
        document = {
            "uri": uri,
            "languageId": "lean4",
            "version": version,
            "text": text,
        }
        send(method="textDocument/didOpen", params={"textDocument": document})

    def judge(version: int, text: str) -> bool:
        for message in received:
            if message.get("method") != "textDocument/publishDiagnostics":
                continue
            published = message["params"]["version"]
            if published != version:
                if hurried:
                    print(f"a list for superseded version {published}")
                    return False
                continue
            errors = [
                diagnostic
                for diagnostic in message["params"]["diagnostics"]
                if diagnostic["severity"] == 1
            ]
            expected = "an error" if text in BROKEN else "no error"
            print(f"version {version}: expected {expected}, got {len(errors)}")
            return bool(errors) == (text in BROKEN)
        print(f"version {version}: no diagnostics published")
        return False

    received = messages()
    try:
        send(
            id=1,
            method="initialize",
            params={"processId": None, "rootUri": root.as_uri(), "capabilities": {}},
        )
        next(message for message in received if message.get("id") == 1)
        send(method="initialized", params={})
        for version, text in enumerate(texts, start=1):
            if version == 1:
                open_file(version, text)
            else:
                send(
                    method="textDocument/didChange",
                    params={
                        "textDocument": {"uri": uri, "version": version},
                        "contentChanges": [{"text": text}],
                    },
                )
            if hurried and version < len(texts):
                time.sleep(0.4)
            elif not judge(version, text):
                return 1
        if hurried:
            return 0
        send(method="textDocument/didClose", params={"textDocument": {"uri": uri}})
        open_file(1, SLOW_BROKEN)
        return not judge(1, SLOW_BROKEN)
    finally:
        timer.cancel()
        server.kill()
        server.wait()


sys.exit(main())
