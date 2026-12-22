"""Start each language server and require its answer to `initialize`.

Usage: handshake.py SERVERS.json ROOT, where SERVERS.json maps a server's name
to its argv. Exits 1 and names each server that did not answer.
"""

import json
import os
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from tempfile import TemporaryFile
from threading import Timer

TIMEOUT_S = 40


def read_message(stream) -> dict | None:
    length = None
    while line := stream.readline():
        if line == b"\r\n" and length is not None:
            return json.loads(stream.read(length))
        name, _, value = line.partition(b":")
        if name.lower() == b"content-length":
            length = int(value)
    return None


def failure(argv: list[str], root: Path) -> str | None:
    """Why the server did not answer, or None when it did."""
    uri = root.as_uri()
    request = json.dumps(
        {
            "jsonrpc": "2.0",
            "id": 1,
            "method": "initialize",
            "params": {
                "processId": os.getpid(),
                "rootUri": uri,
                "capabilities": {},
                "workspaceFolders": [{"uri": uri, "name": root.name}],
            },
        }
    ).encode()
    with TemporaryFile() as stderr:
        try:
            server = subprocess.Popen(
                argv,
                cwd=root,
                stdin=subprocess.PIPE,
                stdout=subprocess.PIPE,
                stderr=stderr,
            )
        except OSError as error:
            return str(error)
        timer = Timer(TIMEOUT_S, server.kill)
        timer.start()
        try:
            try:
                server.stdin.write(b"Content-Length: %d\r\n\r\n" % len(request) + request)
                server.stdin.flush()
            except BrokenPipeError:
                pass
            while message := read_message(server.stdout):
                if message.get("id") == 1 and "method" not in message:
                    if "capabilities" in (message.get("result") or {}):
                        return None
                    return f"answered {json.dumps(message)[:500]}"
        finally:
            timer.cancel()
            server.kill()
            server.wait()
        stderr.seek(0)
        said = stderr.read().decode(errors="replace").strip()
        return f"no answer to initialize; stderr: {said[-1000:]}"


def main() -> int:
    servers = json.loads(Path(sys.argv[1]).read_text())
    root = Path(sys.argv[2]).resolve()
    with ThreadPoolExecutor(max_workers=4) as pool:
        results = dict(
            zip(servers, pool.map(lambda argv: failure(argv, root), servers.values()))
        )
    for name, reason in results.items():
        print(f"{name}: {'answers' if reason is None else 'FAILED: ' + reason}")
    return any(results.values())


sys.exit(main())
