"""sandbox-pointer: move the signed `sandbox-pointer` branch to a pushed main commit.

Usage:
  sandbox-pointer --remote URL --signers FILE --rev COMMIT
    --nixbot-repo FORGE/OWNER/NAME --audience AUDIENCE --system SYSTEM...
    --substituters URLS --trusted-public-keys KEYS

Run for the pushed main commit C by the sandbox-pointer effect, with the
signing key's private half in SANDBOX_POINTER_SIGNING_KEY and the variables
nixbot gives an effect: NIXBOT_API_URL, and NIXBOT_ID_TOKEN_REQUEST_URL with
NIXBOT_ID_TOKEN_REQUEST_TOKEN when the effect declares an audience. It
clones main from URL (commits and trees, no blobs), refuses a C not on main,
and does nothing, exiting 0, when the branch's Main: commit is C or descends
from it.

Otherwise it takes each SYSTEM's `checks.<SYSTEM>.sandbox-manifest` output
from nixbot's record of a build whose tree_hash is C's tree, whatever the
record's commit_sha, branch and pr_number:
  - with the id-token variables, the build named by the `build_id` claim of
    one id token, found among the newest PAGES pages of the build list;
  - without them, or when the token request fails, every succeeded build of
    C's tree on those pages, which must name one path per system.
A build not found, of another tree, not succeeded, or whose manifest
attribute is missing, doubled, not succeeded or skipped_local, or without
outputs.out, leaves the branch as it is and exits non-zero.

The id token's payload is read without verifying its signature. The claim
is trusted only to choose which record to fetch: the record is used only
when its tree is C's tree, which C's own clone supplies, so a wrong claim
can make the run fail but cannot make it name another tree's outputs.

Each manifest is realised from the caches into a scratch store and read
there; then a dry run of every manifest and every path a manifest names,
against a second scratch store holding none of them, must list nothing under
"don't know how to build these paths". The dry run exits 0 when it lists
paths, so that block, not the exit code, is the miss.

The new head holds one file, `pointer`, with the current head as its parent,
carries `Main: <C>`, is signed with SANDBOX_POINTER_SIGNING_KEY as an SSH
signature in namespace `git`, and is pushed without force only after
`git verify-commit` accepts it against FILE. Neither token nor the key is
printed, logged or written outside the program's private directory, and
the key and both tokens leave the environment before any child process
starts.
"""

import argparse
import base64
import json
import os
import re
import subprocess
import sys
import tempfile
import http.client
import urllib.error
import urllib.request

from deploy_branch import (
    SHA,
    Refusal,
    clone,
    fetch_branch,
    git,
    is_ancestor,
    main_of,
    push,
    require_verified,
)

BRANCH = "sandbox-pointer"
PAGES = 3
ACCEPTED = ("succeeded", "skipped_local")
MISSING = "don't know how to build these paths"
STORE_PATH = r"/nix/store/[0-9a-df-np-sv-z]{32}-"
NAME = re.compile(r"^[0-9A-Za-z+\-._?=]+$")
SETUP_APPS = ("sandbox-setup", "claude-sandbox-setup")

# Every field the program reads from nixbot's answers, by the model or
# function that defines it in nixbot's source: the response models of
# web/api_routes.py, the id-token route's answer (web/workload_routes.py,
# `id_token`), the token's claims (workload_identity.py, `claims`) and an
# attribute's outputs, keyed by output name. Reads go through `field`, and
# checks.x86_64-linux.sandbox-pointer-fields compares this table with the
# locked nixbot and the fixtures.
READS = {
    "BuildPage": ("items", "has_next"),
    "Build": ("id", "number", "status", "tree_hash"),
    "BuildDetail": ("build", "attributes"),
    "Attribute": ("attr", "system", "status", "outputs"),
    "Outputs": ("out",),
    "IdTokenAnswer": ("token",),
    "IdTokenClaims": ("build_id",),
}


def field(record, model, name):
    if name not in READS[model]:
        raise AssertionError(f"{model}.{name} is not in READS")
    if not isinstance(record, dict) or name not in record:
        raise Refusal(f"nixbot's answer has no {model}.{name}")
    return record[name]


def request(url, body=None, bearer=None):
    headers = {"Accept": "application/json"}
    data = None
    if body is not None:
        headers["Content-Type"] = "application/json"
        data = json.dumps(body).encode()
    if bearer is not None:
        headers["Authorization"] = f"Bearer {bearer}"
    req = urllib.request.Request(url, data=data, headers=headers, method="POST" if body is not None else "GET")
    try:
        with urllib.request.urlopen(req, timeout=60) as answer:
            return json.load(answer)
    except urllib.error.HTTPError as e:
        raise Refusal(f"{req.get_method()} {url} answered {e.code}")
    except (urllib.error.URLError, http.client.HTTPException, OSError) as e:
        raise Refusal(f"{req.get_method()} {url} failed: {getattr(e, 'reason', e)}")
    except ValueError:
        raise Refusal(f"{req.get_method()} {url} answered with no JSON")


class Nixbot:
    def __init__(self, api, repo):
        self.builds = f"{api.rstrip('/')}/api/repos/{repo}/builds"

    def items(self):
        """The builds on the newest PAGES pages, newest first."""
        for n in range(1, PAGES + 1):
            page = request(f"{self.builds}?page={n}")
            items = field(page, "BuildPage", "items")
            if not isinstance(items, list):
                raise Refusal(f"page {n} of nixbot's build list holds no item list")
            yield from items
            if field(page, "BuildPage", "has_next") is not True:
                return

    def detail(self, item):
        number = field(item, "Build", "number")
        detail = request(f"{self.builds}/{number}")
        build = field(detail, "BuildDetail", "build")
        if field(build, "Build", "id") != field(item, "Build", "id"):
            raise Refusal(f"nixbot's build {number} is not the listed build")
        return detail


def build_id_claim(token):
    try:
        payload = token.split(".")[1]
        claims = json.loads(base64.urlsafe_b64decode(payload + "=" * (-len(payload) % 4)))
    except (IndexError, ValueError):
        raise Refusal("the id token's payload is not a JSON object")
    build_id = field(claims, "IdTokenClaims", "build_id")
    if type(build_id) is not int:
        raise Refusal("the id token's build_id claim is not an integer")
    return build_id


def attached_build(audience, url, request_token):
    """The build_id claim of one id token, or None to search by tree."""
    if not url or not request_token:
        print("sandbox-pointer: no id-token variables; searching the builds by tree")
        return None
    try:
        answer = request(url, {"audience": audience}, request_token)
    except Refusal as e:
        print(f"sandbox-pointer: the id token request failed ({e}); searching the builds by tree")
        return None
    token = field(answer, "IdTokenAnswer", "token")
    if not isinstance(token, str):
        raise Refusal("the id token request answered with no token string")
    build_id = build_id_claim(token)
    print(f"sandbox-pointer: the id token names build id {build_id}")
    return build_id


def manifests_of(detail, systems):
    """system -> the manifest path the record names; raises Refusal unless
    the build succeeded and each system has one usable manifest attribute."""
    build = field(detail, "BuildDetail", "build")
    number = field(build, "Build", "number")
    status = field(build, "Build", "status")
    if status != "succeeded":
        raise Refusal(f"build {number} has status {status}, not succeeded")
    attributes = field(detail, "BuildDetail", "attributes")
    if not isinstance(attributes, list):
        raise Refusal(f"build {number} holds no attribute list")
    found = {}
    for system in systems:
        attr = f"checks.{system}.sandbox-manifest"
        named = [a for a in attributes if field(a, "Attribute", "attr") == attr and field(a, "Attribute", "system") == system]
        if len(named) != 1:
            raise Refusal(f"build {number} has {len(named)} {attr} attributes for {system}, not one")
        status = field(named[0], "Attribute", "status")
        if status not in ACCEPTED:
            raise Refusal(f"build {number}'s {attr} has status {status}, not {' or '.join(ACCEPTED)}")
        outputs = field(named[0], "Attribute", "outputs")
        out = field(outputs, "Outputs", "out")
        if not isinstance(out, str):
            raise Refusal(f"build {number}'s {attr} has no outputs.out")
        found[system] = out
    return found


def same_tree(build, tree):
    return field(build, "Build", "tree_hash") == tree


def by_claim(nixbot, build_id, rev, tree, systems):
    for item in nixbot.items():
        if field(item, "Build", "id") == build_id:
            detail = nixbot.detail(item)
            build = field(detail, "BuildDetail", "build")
            if not same_tree(build, tree):
                raise Refusal(
                    f"build {field(build, 'Build', 'number')}, the one this run is attached to, evaluated tree "
                    f"{field(build, 'Build', 'tree_hash')}, not {rev}'s tree {tree}"
                )
            return manifests_of(detail, systems)
    raise Refusal(f"no matching record for {rev} (tree {tree})")


def by_tree(nixbot, rev, tree, systems):
    candidates = [item for item in nixbot.items() if same_tree(item, tree) and field(item, "Build", "status") == "succeeded"]
    found = {}
    for item in candidates:
        detail = nixbot.detail(item)
        if not same_tree(field(detail, "BuildDetail", "build"), tree):
            raise Refusal(f"build {field(item, 'Build', 'number')}'s detail names another tree than its list entry")
        for system, path in manifests_of(detail, systems).items():
            found.setdefault(system, set()).add(path)
    if not found:
        raise Refusal(f"no matching record for {rev} (tree {tree})")
    for system, paths in found.items():
        if len(paths) != 1:
            raise Refusal(f"the builds of {rev}'s tree {tree} name different {system} manifests: {' '.join(sorted(paths))}")
    return {system: paths.pop() for system, paths in found.items()}


class Store:
    """A scratch store holding only what nix-store substitutes into it."""

    def __init__(self, root, options, cache):
        self.root = root
        self.options = options
        # The App token's git header stays with git.
        self.env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_CONFIG_")}
        self.env["XDG_CACHE_HOME"] = cache

    def nix_store(self, *args):
        return subprocess.run(
            ["nix-store", "--store", f"local?root={self.root}", *args, *self.options],
            capture_output=True, text=True, env=self.env,
        )

    def read(self, path):
        done = self.nix_store("--realise", path)
        if done.returncode != 0:
            raise Refusal(f"{path} is not served by the caches: {done.stderr.strip()}")
        try:
            with open(self.root + path) as f:
                return f.read()
        except (OSError, UnicodeDecodeError) as e:
            raise Refusal(f"{path} is not a readable text file: {e}")

    def unserved(self, paths):
        """The paths the dry run lists under MISSING."""
        done = self.nix_store("--realise", "--dry-run", *paths)
        listed, in_block = [], False
        for line in done.stderr.splitlines():
            if line.startswith(MISSING):
                in_block = True
            elif in_block and line.startswith("  "):
                listed.append(line.strip())
            else:
                in_block = False
        if done.returncode != 0:
            raise Refusal(f"the dry run exited {done.returncode}: {done.stderr.strip()}")
        return listed


def manifest_paths(text, system):
    """The paths a manifest names, after checking its lines' forms."""
    lines = text.split("\n")
    if lines[-1] != "" or lines[:2] != ["format 1", f"system {system}"]:
        raise Refusal(f"the {system} manifest does not start with `format 1` and `system {system}` or lacks its final newline")
    paths, apps = [], set()
    for line in lines[2:-1]:
        words = line.split(" ")
        if words[0] in ("setup", "home", "devshell") and len(words) == 3 and NAME.match(words[1]):
            name, path = words[1], words[2]
        elif words[0] == "inputs" and len(words) == 2:
            name, path = None, words[1]
        else:
            raise Refusal(f"the {system} manifest line {line!r} is not a setup, home, devshell or inputs line")
        form = STORE_PATH + (re.escape(name) if words[0] == "setup" else "[0-9A-Za-z+\\-._?=]+")
        if not re.fullmatch(form, path) or path.endswith(".drv"):
            raise Refusal(f"the {system} manifest line {line!r} names no store path of the form {form} that is not a .drv")
        if words[0] == "setup":
            apps.add(name)
        paths.append(path)
    if "sandbox-setup" not in apps or not apps <= set(SETUP_APPS):
        raise Refusal(f"the {system} manifest's setup lines name {sorted(apps)}, not sandbox-setup among {list(SETUP_APPS)}")
    return paths


def plan(rev, head):
    """The new head's parents, or the notice that the branch stays."""
    if git("cat-file", "-e", f"{rev}^{{commit}}", check=False).returncode != 0 or not is_ancestor(rev, "refs/heads/main"):
        raise Refusal(f"{rev} is not on main")
    if head is None:
        return []
    previous = main_of(head)
    if previous is None:
        raise Refusal(f"the {BRANCH} head {head[:12]} names no single Main: commit")
    if previous == rev:
        return f"{BRANCH} {head[:12]} already names main {rev[:12]}; nothing to push"
    if git("cat-file", "-e", f"{previous}^{{commit}}", check=False).returncode != 0:
        raise Refusal(f"the {BRANCH} head's Main: commit {previous[:12]} is not on main")
    if is_ancestor(rev, previous):
        return f"{BRANCH} names main {previous[:12]}, which descends from {rev[:12]}; the pointer is newer and stays"
    if not is_ancestor(previous, rev):
        raise Refusal(f"{rev[:12]} does not descend from {BRANCH}'s main {previous[:12]}; the pointer moves only forward")
    return [head]


def signed_commit(text, parents, rev, key, private):
    blob = git("hash-object", "-w", "--stdin", stdin=text).stdout.strip()
    tree = git("mktree", stdin=f"100644 blob {blob}\tpointer\n").stdout.strip()
    path = os.path.join(private, "key")
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, "w") as f:
        f.write(key if key.endswith("\n") else key + "\n")
    try:
        args = ["-c", "gpg.format=ssh", "-c", f"user.signingkey={path}", "commit-tree", "-S", tree]
        for parent in parents:
            args += ["-p", parent]
        return git(*args, "-F", "-", stdin=f"{BRANCH}: main {rev}\n\nMain: {rev}\n").stdout.strip()
    finally:
        os.remove(path)


def advance(args, key, api, id_token, private):
    if not SHA.match(args.rev):
        raise Refusal(f"--rev {args.rev!r} is not a full commit id")
    clone(args.remote, private)
    head = fetch_branch(BRANCH)
    parents = plan(args.rev, head)
    if isinstance(parents, str):
        print(f"sandbox-pointer: {parents}")
        return
    tree = git("rev-parse", f"{args.rev}^{{tree}}").stdout.strip()
    nixbot = Nixbot(api, args.nixbot_repo)
    build_id = attached_build(args.audience, *id_token)
    if build_id is None:
        manifests = by_tree(nixbot, args.rev, tree, args.system)
    else:
        manifests = by_claim(nixbot, build_id, args.rev, tree, args.system)

    options = [
        "--option", "substituters", args.substituters,
        "--option", "trusted-public-keys", args.trusted_public_keys,
        "--option", "narinfo-cache-negative-ttl", "0",
    ]
    cache = os.path.join(private, "cache")
    reading = Store(os.path.join(private, "manifests"), options, cache)
    named = []
    for system, path in manifests.items():
        if not re.fullmatch(STORE_PATH + re.escape(f"sandbox-manifest-{system}"), path):
            raise Refusal(f"the {system} manifest path {path} is not a sandbox-manifest-{system} store path")
        named += [path, *manifest_paths(reading.read(path), system)]
    missing = Store(os.path.join(private, "empty"), options, cache).unserved(named)
    if missing:
        raise Refusal("the caches do not serve these paths:\n" + "".join(f"  {p}\n" for p in missing))

    text = "format 1\n" + f"commit {args.rev}\n" + "".join(f"manifest {s} {p}\n" for s, p in manifests.items())
    new = signed_commit(text, parents, args.rev, key, private)
    require_verified(new, args.signers, f"the signed pointer commit does not verify against {args.signers}, so SANDBOX_POINTER_SIGNING_KEY is not a committed signer")
    try:
        push({BRANCH: new})
    except Refusal as e:
        raise Refusal(f"{e}; a push refused as not a fast-forward means a run for another main commit moved {BRANCH} first")
    moved = "created at" if head is None else f"moved from {head[:12]} to"
    listing = ", ".join(f"{s} {p}" for s, p in manifests.items())
    print(f"sandbox-pointer: {BRANCH} {moved} {new[:12]} for main {args.rev[:12]}: {listing}")


def removable(root):
    """Makes the scratch stores' read-only directories removable."""
    for directory, _, _ in os.walk(root):
        if not os.path.islink(directory):
            os.chmod(directory, 0o700)


def main():
    parser = argparse.ArgumentParser(prog="sandbox-pointer")
    parser.add_argument("--remote", required=True)
    parser.add_argument("--signers", required=True)
    parser.add_argument("--rev", required=True)
    parser.add_argument("--nixbot-repo", required=True)
    parser.add_argument("--audience", required=True)
    parser.add_argument("--system", required=True, action="append")
    parser.add_argument("--substituters", required=True)
    parser.add_argument("--trusted-public-keys", required=True)
    args = parser.parse_args()
    sys.stdout.reconfigure(line_buffering=True)
    key = os.environ.pop("SANDBOX_POINTER_SIGNING_KEY", "")
    api = os.environ.pop("NIXBOT_API_URL", "")
    os.environ.pop("NIXBOT_API_TOKEN", None)
    id_token = (os.environ.pop("NIXBOT_ID_TOKEN_REQUEST_URL", ""), os.environ.pop("NIXBOT_ID_TOKEN_REQUEST_TOKEN", ""))
    if not key.strip():
        print("sandbox-pointer: SANDBOX_POINTER_SIGNING_KEY is not set; the pointer is unchanged", file=sys.stderr)
        return 1
    if not api:
        print("sandbox-pointer: NIXBOT_API_URL is not set; the pointer is unchanged", file=sys.stderr)
        return 1
    with tempfile.TemporaryDirectory(prefix="sandbox-pointer.") as private:
        try:
            advance(args, key, api, id_token, private)
        except Refusal as e:
            print(f"sandbox-pointer: {e}", file=sys.stderr)
            print("sandbox-pointer: the pointer is unchanged", file=sys.stderr)
            return 1
        finally:
            removable(private)
    return 0


if __name__ == "__main__":
    sys.exit(main())
