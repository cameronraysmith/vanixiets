"""Stands in for the telemetry store: `store.py <file>` writes down, line by line, each
request with its path, the database it names, and its body with only what can be printed."""

import gzip
import http.server
import re
import sys


class Store(http.server.BaseHTTPRequestHandler):
    def do_GET(self) -> None:
        self.send_response(200)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def do_POST(self) -> None:
        body = self.rfile.read(int(self.headers["Content-Length"]))
        if self.headers.get("Content-Encoding") == "gzip":
            body = gzip.decompress(body)
        said = re.sub(rb"[^ -~]+", b" ", body).decode()
        with open(sys.argv[1], "a") as file:
            file.write(f"{self.path} {self.headers['x-greptime-db-name']} {said}\n")
        self.do_GET()


http.server.ThreadingHTTPServer(("", 4000), Store).serve_forever()
