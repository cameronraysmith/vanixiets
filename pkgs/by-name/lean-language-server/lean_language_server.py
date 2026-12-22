"""Run `lake serve` for a client that starts it outside the Lake project.

The client starts its servers in the directory it was opened in, while
`lake serve` has to run in the Lake project, often a subdirectory.

Lean publishes several diagnostics lists for one version of a file while it is
still elaborating it, the first often empty. A client that takes the first list
for a version as the answer would report a broken file as clean. So each time
the client opens or changes a file, its diagnostics are held until Lean answers
`textDocument/waitForDiagnostics` for that version, which it does once it has
published them all; `$/lean/fileProgress` can report a file as done before its
last list.

When a file's worker crashes, Lean answers with an error and nothing is passed
on for that version, even if Lean elaborates it again: the client sees no answer
until the next change.
"""

import json
import subprocess
import sys
import traceback
from contextlib import suppress
from dataclasses import dataclass
from itertools import count
from pathlib import Path
from threading import Lock, Thread

LAKEFILES = ("lakefile.toml", "lakefile.lean")


def find_project(start: Path) -> Path:
    for directory in (start, *start.parents):
        if any((directory / name).exists() for name in LAKEFILES):
            return directory
    pathspecs = [f":(glob)**/{name}" for name in LAKEFILES]
    listed = subprocess.run(
        ["git", "ls-files", "-co", "--exclude-standard", "--", *pathspecs],
        cwd=start,
        capture_output=True,
        text=True,
    ).stdout.splitlines()
    projects = sorted({(start / lakefile).parent for lakefile in listed})
    match projects:
        case [project]:
            return project
        case []:
            sys.exit(f"lean-language-server: no Lake project at, above or below {start}")
        case _:
            names = "\n".join(f"  {project}" for project in projects)
            sys.exit(
                f"lean-language-server: several Lake projects below {start}; "
                f"start in one of them:\n{names}"
            )


def frame(body: bytes) -> bytes:
    return b"Content-Length: %d\r\n\r\n" % len(body) + body


def read_body(stream) -> bytes | None:
    length = 0
    while line := stream.readline():
        if line == b"\r\n":
            return stream.read(length)
        name, _, value = line.partition(b":")
        if name.lower() == b"content-length":
            length = int(value)
    return None


@dataclass
class Version:
    """The version of a file the client last sent, and Lean's latest list for it."""

    number: int
    wait_id: str
    finished: bool = False
    held: bytes | None = None


class Holder:
    """Maps each message of one side to the messages the other side gets."""

    def __init__(self) -> None:
        self.lock = Lock()
        self.ids = count()
        self.files: dict[str, Version] = {}

    def from_client(self, body: bytes) -> list[bytes]:
        message = json.loads(body)
        match message.get("method"):
            case "textDocument/didOpen" | "textDocument/didChange":
                document = message["params"]["textDocument"]
                uri, number = document["uri"], document["version"]
                wait_id = f"lean-language-server/{next(self.ids)}"
                with self.lock:
                    self.files[uri] = Version(number, wait_id)
                wait = {
                    "jsonrpc": "2.0",
                    "id": wait_id,
                    "method": "textDocument/waitForDiagnostics",
                    "params": {"uri": uri, "version": number},
                }
                return [body, json.dumps(wait).encode()]
            case "textDocument/didClose":
                with self.lock:
                    self.files.pop(message["params"]["textDocument"]["uri"], None)
        return [body]

    def from_server(self, body: bytes) -> list[bytes]:
        message = json.loads(body)
        if message.get("method") == "textDocument/publishDiagnostics":
            params = message["params"]
            with self.lock:
                file = self.files.get(params["uri"])
                if file is None:
                    return [body]
                if params.get("version") != file.number:
                    return []
                if file.finished:
                    return [body]
                file.held = body
                return []
        if "method" not in message and str(message.get("id")).startswith(
            "lean-language-server/"
        ):
            return self.finish(message)
        return [body]

    def finish(self, answer: dict) -> list[bytes]:
        """An error answer means Lean gave the version up, so its lists are partial."""
        with self.lock:
            for file in self.files.values():
                if file.wait_id == answer["id"] and "error" not in answer:
                    file.finished = True
                    return [] if file.held is None else [file.held]
        return []


def relay(source, sink, translate) -> None:
    while (body := read_body(source)) is not None:
        for passed in translate(body):
            sink.write(frame(passed))
        sink.flush()


def main() -> int:
    project = find_project(Path.cwd())
    server = subprocess.Popen(
        ["lake", "serve", *sys.argv[1:]],
        cwd=project,
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
    )
    holder = Holder()
    client_failed = False

    def relay_client() -> None:
        nonlocal client_failed
        try:
            relay(sys.stdin.buffer, server.stdin, holder.from_client)
        except Exception:
            client_failed = True
            traceback.print_exc()
        finally:
            # The end of its input is what stops Lean, whose server is a child of lake.
            with suppress(OSError):
                server.stdin.close()

    Thread(target=relay_client, daemon=True).start()
    try:
        relay(server.stdout, sys.stdout.buffer, holder.from_server)
    except BrokenPipeError:
        server.terminate()
    return server.wait() or client_failed


if __name__ == "__main__":
    sys.exit(main())
