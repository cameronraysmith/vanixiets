# Fake GitHub GraphQL API for the pull-request-notes integration test.
# argv: port-file state-dir. Answers the associatedPullRequests query from
# <state-dir>/pulls.json (oid to {number, url, state, baseRefName} list), read
# per request; logs each request's commit count to <state-dir>/requests.
# Without the test token it answers 401, while <state-dir>/fail exists 502.
# An executable <state-dir>/on-query runs once before the next answer,
# standing in for another writer of the notes.
import http.server
import json
import os
import re
import subprocess
import sys

port_file, state = sys.argv[1:3]
OBJECT = re.compile(r'(c\d+): object\(oid: "([0-9a-f]{40})"\)')


class Api(http.server.BaseHTTPRequestHandler):
    def reply(self, status, body):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_POST(self):
        query = json.loads(self.rfile.read(int(self.headers["Content-Length"])))["query"]
        if self.headers.get("Authorization") != "Bearer test-token":
            return self.reply(401, {"message": "Bad credentials"})
        if os.path.exists(f"{state}/fail"):
            return self.reply(502, {"message": "Server Error"})
        hook = f"{state}/on-query"
        if os.access(hook, os.X_OK):
            os.rename(hook, hook + ".ran")
            subprocess.run([hook + ".ran"], check=True)
        if 'repository(owner: "acme", name: "widget")' not in query:
            return self.reply(200, {"data": {"repository": None}})
        with open(f"{state}/pulls.json") as f:
            pulls = json.load(f)
        objects = OBJECT.findall(query)
        with open(f"{state}/requests", "a") as f:
            f.write(f"{len(objects)}\n")
        repository = {
            alias: {"associatedPullRequests": {"nodes": pulls.get(oid, [])}}
            for alias, oid in objects
        }
        return self.reply(200, {"data": {"repository": repository}})

    def log_message(self, *args):
        pass


server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Api)
with open(port_file + ".tmp", "w") as f:
    f.write(str(server.server_port))
os.rename(port_file + ".tmp", port_file)
server.serve_forever()
