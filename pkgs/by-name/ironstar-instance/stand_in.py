"""Stands in for ironstar in the tests of ironstar-instance.

A build is this program with IRONSTAR_FORM, the form it gives the data, and IRONSTAR_STARTS:
"no" when it never starts, "trial" when it starts on a copy only.
"""

import http.server
import os
import pathlib
import socketserver
import sqlite3
import sys

FORM = int(os.environ["IRONSTAR_FORM"])
if os.environ.get("IRONSTAR_STARTS") == "no":
    sys.exit("this build does not start")
base = sqlite3.connect(os.environ["IRONSTAR_DATABASE"], isolation_level=None)
base.execute("CREATE TABLE IF NOT EXISTS events (what TEXT)")
if base.execute("PRAGMA user_version").fetchone()[0] > FORM:
    sys.exit("the data are of a later form")
base.execute(f"PRAGMA user_version = {FORM}")
if sys.argv[1:] == ["end-sessions"]:
    sys.exit()
# A build may write into a file that is there.
with pathlib.Path(os.environ["IRONSTAR_DATA_DIR"], "table").open("a") as file:
    file.write(f"{FORM} ")
if sys.argv[1:2] == ["try"]:
    sys.exit("telemetry" if "OTEL_SERVICE_NAME" in os.environ else 0)
if os.environ.get("IRONSTAR_STARTS") == "trial":
    sys.exit("this build starts on a copy only")


class Answer(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.end_headers()
        entered = " ".join(what for (what,) in base.execute("SELECT what FROM events"))
        self.wfile.write(f"form {FORM}: {entered}\n".encode())

    def do_POST(self):
        base.execute("INSERT INTO events VALUES (?)", (self.path[1:],))
        self.send_response(200)
        self.end_headers()

    def log_message(self, *_):
        pass


class Server(socketserver.TCPServer):
    """HTTPServer would look up the machine's name, and wait where no name server answers."""

    allow_reuse_address = True


Server(("127.0.0.1", int(os.environ["IRONSTAR_PORT"])), Answer).serve_forever()
