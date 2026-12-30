"""A stand-in for github.com and api.github.com: Git over HTTPS and the little of
the API that one run of Renovate asks for. Git needs the token, as a private
repository would, and answers late, so that a look at the process list falls
into each request. What the file other-answer beside the repositories holds takes
the place of that part of the answer to a request for a token.

github.py PORT CERTIFICATE KEY REPOSITORIES TOKEN-FILE
"""

import base64
import json
import os
import re
import ssl
import subprocess
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

port, certificate, key, repositories, token_file = sys.argv[1:]
token = Path(token_file).read_text().strip()
basic = base64.b64encode(f"x-access-token:{token}".encode()).decode()


def head(name):
    git = ["git", "-C", f"{repositories}/{name}.git", "rev-parse", "main"]
    return subprocess.check_output(git, text=True).strip()


class GitHub(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def reply(self, status, body, headers=()):
        self.send_response(status)
        for name, value in headers:
            self.send_header(name, value)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def say(self, status, value):
        self.reply(status, json.dumps(value).encode(), [("Content-Type", "application/json")])

    def body(self):
        if self.headers.get("Transfer-Encoding") != "chunked":
            return self.rfile.read(int(self.headers.get("Content-Length", 0)))
        data = b""
        while size := int(self.rfile.readline(), 16):
            data += self.rfile.read(size)
            self.rfile.readline()
        self.rfile.readline()
        return data

    def git(self, body):
        time.sleep(1)
        if self.headers.get("Authorization") != f"Basic {basic}":
            return self.reply(401, b"", [("WWW-Authenticate", 'Basic realm="GitHub"')])
        path, _, query = self.path.partition("?")
        environment = {
            "PATH": os.environ["PATH"],
            "GIT_PROJECT_ROOT": repositories,
            "GIT_HTTP_EXPORT_ALL": "1",
            "GIT_PROTOCOL": self.headers.get("Git-Protocol", ""),
            "REMOTE_USER": "app",
            "REQUEST_METHOD": self.command,
            "PATH_INFO": re.sub(r"^(/[^/]+/[^/.]+)/", r"\1.git/", path),
            "QUERY_STRING": query,
            "CONTENT_TYPE": self.headers.get("Content-Type", ""),
            "CONTENT_LENGTH": str(len(body)),
            "HTTP_CONTENT_ENCODING": self.headers.get("Content-Encoding", ""),
        }
        backend = subprocess.run(
            ["git", "http-backend"], input=body, env=environment, capture_output=True, check=True
        )
        fields, _, answer = backend.stdout.partition(b"\r\n\r\n")
        headers = dict(line.split(": ", 1) for line in fields.decode().splitlines())
        status = int(headers.pop("Status", "200").split()[0])
        return self.reply(status, answer, headers.items())

    def graphql(self, asked):
        if "viewer" in asked["query"]:
            return {"viewer": {"login": "renovate[bot]", "databaseId": 1}}
        name = "/".join(asked["variables"][part] for part in ("owner", "name"))
        page = {"nodes": [], "pageInfo": {"hasNextPage": False, "endCursor": None}}
        return {
            "repository": {
                "id": "1",
                "sshUrl": f"git@github.com:{name}.git",
                "isFork": False,
                "isArchived": False,
                "nameWithOwner": name,
                "hasIssuesEnabled": False,
                "hasVulnerabilityAlertsEnabled": False,
                "autoMergeAllowed": False,
                "mergeCommitAllowed": False,
                "rebaseMergeAllowed": True,
                "squashMergeAllowed": False,
                "mergeQueue": None,
                "defaultBranchRef": {"name": "main", "target": {"oid": head(name)}},
                "issues": page,
            }
        }

    def answer(self):
        body = self.body()
        if self.headers["Host"].split(":")[0] == "github.com":
            return self.git(body)
        if self.path == "/graphql":
            return self.say(200, {"data": self.graphql(json.loads(body))})
        if self.command == "POST" and re.fullmatch(r"/app/installations/\d+/access_tokens", self.path):
            print("asked for a token:", body.decode(), flush=True)
            opens = [f"sciexp/{name}" for name in json.loads(body)["repositories"]]
            answer = {"token": token, "repositories": [{"full_name": name} for name in opens]}
            other = Path(repositories, "other-answer")
            if other.exists():
                answer |= json.loads(other.read_text())
            return self.say(201, answer)
        if self.command == "POST" and self.path.endswith("/pulls"):
            asked = json.loads(body)
            request = {
                "number": 1,
                "state": "open",
                "title": asked["title"],
                "body": asked["body"],
                "head": {"ref": asked["head"], "sha": "0" * 40, "repo": {"full_name": "sciexp/ironstar"}},
                "base": {"ref": "main"},
                "user": {"login": "renovate[bot]"},
                "labels": [],
                "created_at": "2026-01-01T00:00:00Z",
                "updated_at": "2026-01-01T00:00:00Z",
                "node_id": "1",
            }
            return self.say(201, request)
        if self.command == "GET" and re.search(r"/(pulls|statuses|rules/branches/main)\b", self.path):
            return self.say(200, [])
        return self.say(404, {"message": "Not Found"})

    do_GET = do_POST = do_HEAD = do_PATCH = answer


server = ThreadingHTTPServer(("", int(port)), GitHub)
context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
context.load_cert_chain(certificate, key)
server.socket = context.wrap_socket(server.socket, server_side=True)
server.serve_forever()
