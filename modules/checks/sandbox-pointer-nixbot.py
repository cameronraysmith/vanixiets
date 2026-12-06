"""A stand-in for nixbot's HTTP interface, for checks.sandbox-pointer-rehearsal.

argv: FIXTURES MAP PORT_FILE LOG REQUEST_TOKEN AUDIENCE SIGNATURE

It serves the build records in FIXTURES with every occurrence of a word in
MAP's first column replaced by the word beside it, so that the recorded
trees, commits and manifest path become the rehearsal's own. The first path
segment names the scenario, which composes the build list and the details
from those records; a second segment `+refused` makes the id-token route
answer 403. Each request is appended to LOG as `METHOD PATH`.

Every scenario lists four pages of 50 builds, the last with has_next false,
so a program reading more than three pages is visible in LOG.
"""

import copy
import json
import os
import sys
import base64
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

fixtures, mapping, port_file, log, request_token, audience, signature = sys.argv[1:]
REPO = "/api/repos/github/cameronraysmith/vanixiets/builds"
PAGE = 50

with open(mapping) as f:
    words = [line.split() for line in f if line.strip()]


def load(name):
    with open(os.path.join(fixtures, name)) as f:
        text = f.read()
    for real, local in words:
        text = text.replace(real, local)
    return json.loads(text)


records = {n: load(f"build-{n}.json") for n in (4040, 4063, 3812, 3809, 4015)}
manifest_attr = next(a for a in records[4063]["attributes"] if a["attr"].endswith(".sandbox-manifest"))


def grafted(n):
    """Build n with 4063's manifest attribute added; the fixtures of builds
    4040, 3812 and 4015 carry none."""
    record = copy.deepcopy(records[n])
    record["attributes"].append(copy.deepcopy(manifest_attr))
    return record


def renumbered(record, number, out=None):
    record = copy.deepcopy(record)
    record["build"]["id"] = number + 136
    record["build"]["number"] = number
    if out is not None:
        manifest(record)["outputs"]["out"] = out
    return record


def manifest(record):
    return next(a for a in record["attributes"] if a["attr"].endswith(".sandbox-manifest"))


def edited(n, edit):
    record = copy.deepcopy(records[n])
    edit(record)
    return record


def scenario(name):
    """(the records listed on page 1, or on page 4 for `beyond`, and the
    record whose id the token names, None for none), or None."""
    tip = grafted(4040)
    reused = records[4063]
    if name in ("batch-tip", "beyond"):
        return [tip], tip
    if name == "reused":
        return [reused, tip], reused
    if name == "cancelled":
        return [records[3809], grafted(3812)], None
    if name == "merge-tree":
        return [grafted(4015)], None
    if name == "differing":
        return [renumbered(reused, 4070, os.environ["MANIFEST_B"]), reused], None
    if name == "same-path":
        return [renumbered(reused, 4070), reused], None
    if name == "failed-attribute":
        record = edited(4063, lambda r: manifest(r).update(status="failed"))
    elif name == "absent-attribute":
        record = records[4040]
    elif name == "build-failed":
        record = edited(4063, lambda r: r["build"].update(status="failed"))
    elif name == "missing-field":
        record = edited(4063, lambda r: r["build"].pop("tree_hash"))
    elif name == "wrong-name":
        record = edited(4063, lambda r: manifest(r)["outputs"].update(out=os.environ["WRONG_NAME"]))
    elif name == "bad-manifest":
        record = edited(4063, lambda r: manifest(r)["outputs"].update(out=os.environ["MANIFEST_BAD"]))
    elif name == "two-attributes":
        record = edited(4063, lambda r: r["attributes"].append(copy.deepcopy(manifest(r))))
    elif name == "fresh":
        record = edited(4063, lambda r: manifest(r).update(status="succeeded", cached=False))
    elif name == "drv-manifest":
        record = edited(4063, lambda r: manifest(r)["outputs"].update(out=os.environ["MANIFEST_DRV"]))
    elif name in ("detail-other-id", "detail-other-tree"):
        record = records[4063]
    else:
        return None
    return [record], record


def served_detail(name, record):
    """The detail served for a listed record: the record itself, except in
    the scenarios whose detail disagrees with its list entry."""
    if name == "detail-other-id":
        return edited(4063, lambda r: r["build"].update(id=r["build"]["id"] + 1))
    if name == "detail-other-tree":
        return edited(4063, lambda r: r["build"].update(tree_hash="d" * 40))
    return record


def filler(page, i):
    n = 9000 - page * PAGE - i
    return {"id": n + 136, "number": n, "status": "succeeded", "branch": "main", "pr_number": None,
            "commit_sha": "e" * 40, "tree_hash": "f" * 40}


def b64(data):
    return base64.urlsafe_b64encode(json.dumps(data).encode()).rstrip(b"=").decode()


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def answer(self, code, body):
        data = json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def route(self, method):
        with open(log, "a") as f:
            f.write(f"{method} {self.path}\n")
        name, _, rest = self.path.lstrip("/").partition("/")
        name, _, mode = name.partition("+")
        found = scenario(name)
        if found is None:
            return self.answer(404, {"detail": "no such scenario"})
        listed, attached = found
        rest = "/" + rest
        if method == "POST" and rest == "/api/v1/id-token":
            if self.headers.get("Authorization") != f"Bearer {request_token}":
                return self.answer(401, {"detail": "invalid task token"})
            body = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))))
            if mode == "refused" or body.get("audience") != audience or attached is None:
                return self.answer(403, {"detail": "this run cannot request identity tokens"})
            claims = {"aud": audience, "build_id": attached["build"]["id"], "sha": "0" * 40, "ref": "refs/heads/main"}
            token = f"{b64({'alg': 'RS256', 'typ': 'JWT'})}.{b64(claims)}.{signature}"
            return self.answer(200, {"token": token, "expires_at": "2026-12-06T23:59:59+00:00"})
        if method != "GET" or not rest.startswith(REPO):
            return self.answer(404, {"detail": "Not Found"})
        tail = rest[len(REPO):]
        if tail.startswith("?page="):
            page = int(tail[len("?page="):])
            items = [filler(page, i) for i in range(PAGE)]
            if page == (4 if name == "beyond" else 1):
                items[: len(listed)] = [r["build"] for r in listed]
            return self.answer(200, {"items": items, "page": page, "has_next": page < 4})
        for record in listed:
            if tail == f"/{record['build']['number']}":
                return self.answer(200, {**served_detail(name, record), "effects": []})
        return self.answer(404, {"detail": "Build not found"})

    def do_GET(self):
        self.route("GET")

    def do_POST(self):
        self.route("POST")


server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
with open(port_file + ".tmp", "w") as f:
    f.write(str(server.server_address[1]))
os.rename(port_file + ".tmp", port_file)
server.serve_forever()
