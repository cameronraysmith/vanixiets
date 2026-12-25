"""Serve an event log as server-sent events: stream-server.py LOG_URL.

The log is a text file with one event per line; an event's id is its line
number. A connection that names a Last-Event-ID gets every event after it, any
other connection the events from now on.
"""

import http.server
import json
import os
import signal
import sys
import time
import urllib.request


def events():
    with urllib.request.urlopen(sys.argv[1], timeout=2) as log:
        return log.read().decode().split("\n")[:-1]


served_by = {"pod": os.environ["POD"], "revision": os.environ["REVISION"]}


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        if self.path == "/health":
            self.end_headers()
            return
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(b"retry: 1000\n\n")
        seen = self.headers.get("Last-Event-ID")
        sent = len(events()) if seen is None else int(seen)
        while True:
            log = events()
            for number, event in enumerate(log[sent:], sent + 1):
                data = json.dumps({"event": event, **served_by})
                self.wfile.write(f"id: {number}\ndata: {data}\n\n".encode())
            sent = max(sent, len(log))
            time.sleep(0.2)

    def log_message(self, *args):
        pass


# The first process of a container gets no default action for this signal.
signal.signal(signal.SIGTERM, lambda *_: os._exit(0))
http.server.ThreadingHTTPServer(("", 8000), Handler).serve_forever()
