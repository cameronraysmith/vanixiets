"""Publish a jj change of this repository as a pull request, and rebuild a development join.

publish [--hold] [--wait] [--print-body] <change> <bookmark> <title> [lead-file]
rebuild-join <join>

Usage and what is deliberately not checked: README.md beside this file.
"""

import argparse
import fcntl
import json
import os
import re
import subprocess
import sys
import tempfile
import time

import secret_scan

OWN_REPOSITORIES = ("cameronraysmith/vanixiets", "sciexp/vanixiets")
OWN_REMOTE = re.compile(rf"github\.com[:/](?:{'|'.join(OWN_REPOSITORIES)})(?:\.git)?/?\Z", re.I)
MAIN = "main@origin"
CONFIG_NOTE = f"This pull request changes `{secret_scan.CONFIG}`, which decides what the secret scan lets through."
WAIT_SECONDS = 60
WAIT_LIMIT_SECONDS = 3 * 60 * 60
PARKED_DIVERGENT_CHANGE = "mxptywwq"
GATES = (
    ("COMMENT_GATE", "comment gate", "state each comment's reason without the id, date, measurement, path or banner the gate names"),
    ("PROSE_GATE", "prose gate", "reword each line the gate names, or write its exception into .prose-exceptions"),
)

_ASCII = re.ASCII
TRAILER = re.compile(r"[A-Za-z][A-Za-z0-9-]*: \S", _ASCII)
BLANK = re.compile(r"\s*\Z", _ASCII)
FENCE = re.compile(r"\s*(`{3,}|~{3,})", _ASCII)
ITEM = re.compile(r"\s*(?:[-*+]|\d+[.)])\s+\S", _ASCII)
INDENTED = re.compile(r"(?: {4}|\t)", _ASCII)
KEPT = re.compile(
    r"(?: {4}|\t)|\s*(?:\||#{1,6}\s|>|<)|\s*(?:-{3,}|\*{3,}|_{3,}|={3,})\s*\Z", _ASCII
)
HARD_BREAK = re.compile(r"(?: {2}|\\)\Z", _ASCII)
LEADING_SPACE = re.compile(r"\A\s+", _ASCII)
SHORT_REFERENCE = re.compile(r"(?<![\w./-])([a-z0-9][\w.-]*/[\w.-]+)[#!]\d+", re.I | _ASCII)
LINK_REFERENCE = re.compile(
    r"(?<![\w.-])(?:(?:www|redirect)\.)?github\.com/([\w.-]+/[\w.-]+)/(?:issues|pull|discussions)/\d+",
    re.I | _ASCII,
)
GATE_ADVISORY = re.compile(r"\S.*?:\d+: B-[A-Z]+: |(?:comment|prose)-gate: not judged: ", _ASCII)


class Stop(Exception):
    """A reason to stop publishing; the message is printed and the exit status is 1."""


def _lines(text):
    lines = text.split("\n")
    if lines and lines[-1] == "":
        lines.pop()
    return [line[:-1] if line.endswith("\r") else line for line in lines]


def _unindent(line):
    return LEADING_SPACE.sub("", line)


def reflow(text):
    """Return a commit body as a pull-request body.

    GitHub renders every newline of a pull-request body as a line break, so
    each paragraph and each list item becomes one line. Fenced and indented
    code, tables, headings, block quotes, rules and lines ending in a markdown
    hard break keep their lines; a closing block of trailer lines stays one per
    line, minus Change-Id. Idempotent.
    """
    lines = _lines(text)
    end = len(lines) - 1
    while end >= 0 and BLANK.match(lines[end]):
        end -= 1
    trailers = end + 1
    while trailers > 0 and TRAILER.match(lines[trailers - 1]):
        trailers -= 1
    if trailers > 0 and not BLANK.match(lines[trailers - 1]):
        trailers = end + 1

    out = []
    buf = None
    in_item = False
    fence = None

    def flush():
        nonlocal buf, in_item
        if buf is not None:
            out.append(buf)
        buf, in_item = None, False

    for i, line in enumerate(lines):
        if fence is not None:
            out.append(line)
            if re.match(r"\s*" + re.escape(fence) + r"\s*\Z", line, _ASCII):
                fence = None
            continue
        opened = FENCE.match(line)
        if opened:
            flush()
            out.append(line)
            fence = opened.group(1)
            continue
        if i >= trailers:
            flush()
            if not line.startswith("Change-Id:"):
                out.append(line)
            continue
        if BLANK.match(line):
            flush()
            out.append("")
            continue
        if ITEM.match(line) and (in_item or not INDENTED.match(line)):
            flush()
            buf, in_item = line, True
            continue
        if in_item and line[:1].isspace():
            buf += " " + _unindent(line)
            continue
        if KEPT.match(line):
            flush()
            out.append(line)
            continue
        if buf is not None and not HARD_BREAK.search(buf):
            buf += " " + _unindent(line)
            continue
        flush()
        buf = line
    flush()
    while out and out[-1] == "":
        out.pop()
    return "".join(line + "\n" for line in out)


def pull_request_body(lead, descriptions):
    """Return the body of a pull request carrying commits with these descriptions, oldest first.

    The reflowed lead, when not empty, comes first. One commit contributes its
    reflowed body; with more, each commit's subject is a `###` heading over its
    reflowed body.
    """
    sections = []
    if lead.strip():
        sections.append(reflow(lead).rstrip("\n"))
    several = len(descriptions) > 1
    for description in descriptions:
        subject, _, rest = description.partition("\n")
        body = reflow(rest.lstrip("\n")).rstrip("\n")
        if several:
            sections.append(f"### {subject}" + (f"\n\n{body}" if body else ""))
        elif body:
            sections.append(body)
    return "\n\n".join(sections) + "\n" if sections else ""


def foreign_references(label, text):
    """Return each line of text citing another GitHub repository's issue, pull request or discussion, prefixed by label.

    GitHub turns each such citation into a backlink on that issue, which
    notifies its participants.
    """
    found = []
    for line in _lines(text):
        repositories = [m.group(1) for m in SHORT_REFERENCE.finditer(line)]
        repositories += [m.group(1) for m in LINK_REFERENCE.finditer(line)]
        if any(r.lower() not in OWN_REPOSITORIES for r in repositories):
            found.append(f"  {label}: {line}")
    return found


class Checkout:
    """The jj checkout in the current directory, its git remote and its forge."""

    def __init__(self, lock_path):
        self.lock_path = lock_path
        self._held = None

    def _run(self, argv, check=True, capture=True):
        result = subprocess.run(argv, text=True, capture_output=capture)
        if check and result.returncode != 0:
            detail = (result.stderr or result.stdout or "").strip() if capture else ""
            raise Stop(f"{' '.join(argv[:3])} failed (exit {result.returncode}): {detail}")
        return result

    def locked(self):
        return _Lock(self)

    def jj(self, *args, check=True):
        """Run jj holding the checkout's lock, the lock other sessions take around their jj commands."""
        with self.locked():
            return self._run(["jj", *args], check=check)

    def jj_read(self, *args):
        return self.jj("--ignore-working-copy", *args).stdout

    def git(self, *args, check=True):
        return self._run(["git", *args], check=check)

    def gh(self, *args, check=True):
        return self._run(["gh", *args], check=check)

    def commit_ids(self, revset, reversed_=False):
        args = ["log", "-r", revset, "--no-graph", "-T", 'commit_id ++ "\\n"']
        if reversed_:
            args.append("--reversed")
        return self.jj_read(*args).split()

    def description(self, commit):
        return self.jj_read("log", "-r", commit, "--no-graph", "-T", "description")

    def remote_branch(self, name):
        out = self.git("ls-remote", "--heads", "origin", f"refs/heads/{name}").stdout.split()
        return out[0] if out else None


class _Lock:
    """flock(2) on the checkout's lock file, re-entrant within this process."""

    def __init__(self, checkout):
        self.checkout = checkout
        self.owner = False

    def __enter__(self):
        if self.checkout._held is None:
            handle = open(self.checkout.lock_path, "a")
            fcntl.flock(handle, fcntl.LOCK_EX)
            self.checkout._held = handle
            self.owner = True
        return self

    def __exit__(self, *_):
        if self.owner:
            self.checkout._held.close()
            self.checkout._held = None


class PublishingLock:
    """flock(2) on the publishing lock, held for a whole join rebuild or a publish up to its enqueue, never for `--wait`; the holder's pid is the file's content."""

    NOTICE_SECONDS = 30

    def __init__(self, path):
        self.path = path
        self.handle = None

    def __enter__(self):
        self.handle = open(self.path, "a+")
        last_notice = None
        while True:
            try:
                fcntl.flock(self.handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except BlockingIOError:
                if last_notice is None or time.monotonic() - last_notice >= self.NOTICE_SECONDS:
                    self.handle.seek(0)
                    holder = self.handle.read().strip() or "unknown"
                    print(f"waiting for the publishing lock held by pid {holder} ({self.path})", file=sys.stderr, flush=True)
                    last_notice = time.monotonic()
                time.sleep(1)
        self.handle.truncate(0)
        self.handle.write(f"{os.getpid()}\n")
        self.handle.flush()
        return self

    def __exit__(self, *_):
        self.handle.truncate(0)
        self.handle.close()


def say(message):
    print(message, flush=True)


def resolve(checkout, change):
    ids = checkout.commit_ids(change)
    if len(ids) != 1:
        raise Stop(f"CHANGE_UNRESOLVED {change} resolves to {len(ids)} commits, expected one")
    return ids[0]


def rebase_if_main_moved(checkout, change):
    parents = checkout.commit_ids(f"{change}-")
    main = checkout.commit_ids(MAIN)
    on_main = checkout.commit_ids(f"{change}- & ::{MAIN}")
    if len(parents) == 1 and on_main and parents != main:
        say(f"main moved ({parents[0][:8]} -> {main[0][:8]}): rebasing {change} onto {MAIN}")
        checkout.jj("rebase", "-s", change, "-d", MAIN)


def sign(checkout, change):
    """Sign this author's unsigned commits the pull request carries; jj rebases their descendants."""
    revset = f"({MAIN}..{change}) & mine() & ~signed()"
    if not checkout.commit_ids(revset):
        return
    result = checkout.jj("sign", "-r", revset, check=False)
    if result.returncode != 0:
        raise Stop(f"SIGN_FAILED {change}: {(result.stderr or result.stdout).strip()}; nothing pushed")
    if checkout.commit_ids(revset):
        raise Stop(f"SIGN_FAILED {change}: commits in {MAIN}..{change} are still unsigned; nothing pushed")


def push(checkout, change, rev, bookmark, published):
    """Push rev itself, never the change's later commit, as refs/heads/<bookmark>."""
    with checkout.locked():
        now = checkout.commit_ids(change)
        if now != [rev]:
            raise Stop(f"CHANGED {change}: resolved {rev[:12]} at the start, now {' '.join(i[:12] for i in now) or 'unresolvable'}; nothing pushed")
        if published is None:
            lease = f"--force-with-lease=refs/heads/{bookmark}:"
            checkout.git("push", "--quiet", lease, "origin", f"{rev}:refs/heads/{bookmark}")
        else:
            checkout.git("push", "--quiet", "origin", f"{rev}:refs/heads/{bookmark}")
        checkout.jj("git", "import")
    pushed = checkout.remote_branch(bookmark)
    if pushed != rev:
        raise Stop(f"PUSH_MISMATCH {bookmark}: remote {pushed}, local {rev}")
    say(f"pushed {bookmark} at {rev[:12]}")


def configuration_note(checkout, rev, main):
    """Return the line a pull-request body starts with when a commit it carries changes what the secret scan allows, else nothing."""
    changed = checkout.git("rev-list", "--full-history", rev, f"^{main}", "--", f":(top){secret_scan.CONFIG}").stdout
    return f"{CONFIG_NOTE}\n\n" if changed.strip() else ""


def scan_for_secrets(rev, main, descriptions, shown):
    """Scan everything a push of rev and its pull request make public, before anything is pushed or printed.

    That is the message and the added lines of each commit, given as
    {commit: description}, a merge compared with its first parent, and the
    texts in shown, given as {name: text}. The commits scanned must be the
    ones git would push. No finding, commit subject or text is
    printed, since any of them may hold the secret.
    """
    try:
        carried = secret_scan.git("rev-list", rev, f"^{main}").decode().split()
        texts = [secret_scan.message(name, text) for name, text in shown.items()]
        for commit, description in descriptions.items():
            parents = secret_scan.git("rev-list", "--parents", "-n", "1", commit).decode().split()[1:]
            base = parents[0] if parents else secret_scan.empty_tree()
            texts.append(secret_scan.message(commit, description))
            texts += secret_scan.added_lines(commit, base, commit)
        config = secret_scan.git("cat-file", "blob", f"{rev}:{secret_scan.CONFIG}")
        findings, allowed = secret_scan.scan(texts, config)
        scanned = set(descriptions)
        if scanned != set(carried):
            raise secret_scan.ScanFailed(f"scanned {len(scanned)} commits, but the push carries {len(carried)}")
    except secret_scan.ScanFailed as error:
        raise Stop(f"SECRET_SCAN_FAILED {error}; nothing pushed") from error
    if findings:
        raise Stop(
            "".join(f"SECRET_FOUND {f.where if f.where in shown else f.where[:12]} {f.path}:{f.line}: {f.rule}\n" for f in findings)
            + "remove it from every commit named, and replace it if it is real; for a false finding add gitleaks:allow to its line"
            f" or an entry to {secret_scan.CONFIG}; nothing pushed"
        )
    for commit, path in allowed:
        say(f"secret scan skipped in {commit[:12]} (path is on the allowlist): {path}")
    say(f"secret scan: {len(scanned)} of {len(carried)} commits scanned, no secret found")


def judge_commits(commits):
    """Run each gate on each (commit, description) against the commit's first parent, before anything is pushed.

    Advisory findings are printed; blocking findings in any commit, or a gate that cannot finish, stop the publish.
    """
    stops = []
    for code, name, remedy in GATES:
        gate = os.environ.get(f"VANIXIETS_{code}")
        if not gate:
            raise Stop(f"{code}_FAILED $VANIXIETS_{code} names no {name}: run publish from its package; nothing pushed")
        blocked = []
        for commit, description in commits:
            subject = description.partition("\n")[0]
            label = f"{commit[:12]} {subject}"
            result = subprocess.run([gate, "--base", f"{commit}^", "--head", commit], text=True, capture_output=True)
            advisory = [line for line in result.stderr.splitlines() if GATE_ADVISORY.match(line)]
            if advisory:
                print(f"{name} advisory in {label}:\n" + "\n".join(advisory), file=sys.stderr, flush=True)
            if result.returncode == 1:
                blocked.append(f"{code}_BLOCKED {label}\n{result.stdout.rstrip()}")
            elif result.returncode != 0:
                raise Stop(f"{code}_FAILED {label}: exit {result.returncode}: {(result.stderr or result.stdout).strip()}; nothing pushed")
        if blocked:
            stops.append("\n".join(blocked) + f"\n{remedy}; nothing pushed")
    if stops:
        raise Stop("\n".join(stops))


def refuse_own_repository(checkout):
    remote = checkout.git("remote", "get-url", "origin").stdout.strip()
    if OWN_REMOTE.search(remote):
        raise Stop("LANDS_IN_ORBIFOLD: vanixiets is written from sciexp/orbifold, so make the change below platform/vanixiets there and propose it with `just commits propose`; nothing pushed")


def publish(checkout, args):
    lead = ""
    if args.lead_file:
        with open(args.lead_file) as handle:
            lead = handle.read()

    if args.print_body:
        rev = resolve(checkout, args.change)
        note = configuration_note(checkout, rev, resolve(checkout, MAIN))
        sys.stdout.write(note + pull_request_body(lead, [checkout.description(c) for c in checkout.commit_ids(f"::{rev} ~ ::{MAIN}", True)]))
        return

    published = checkout.remote_branch(args.bookmark)
    checkout.jj("git", "fetch")
    if published is None:
        rebase_if_main_moved(checkout, args.change)
    else:
        say(f"{args.bookmark} already pushed at {published[:12]}: not rebasing it")
    conflicted = checkout.commit_ids(f"(::{args.change} ~ ::{MAIN}) & conflicts()")
    if conflicted:
        raise Stop(f"CONFLICT in {', '.join(c[:12] for c in conflicted)}: nothing pushed")
    sign(checkout, args.change)
    rev = resolve(checkout, args.change)
    commits = checkout.commit_ids(f"::{rev} ~ ::{MAIN}", reversed_=True)
    descriptions = [checkout.description(c) for c in commits]
    main = resolve(checkout, MAIN)
    note = configuration_note(checkout, rev, main)
    body = note + pull_request_body(lead, descriptions)

    shown = {"title": args.title, "branch name": args.bookmark, "pull-request body": body}
    scan_for_secrets(rev, main, dict(zip(commits, descriptions)), shown)

    found = foreign_references("title", args.title)
    found += foreign_references("lead", lead)
    for commit, description in zip(commits, descriptions):
        found += foreign_references(f"commit {commit[:12]}", description)
    if found:
        raise Stop("FOREIGN_REFERENCE: cite another repository's issue or pull request in words, never by number or link\n" + "\n".join(found))

    merges = set(checkout.commit_ids(f"(::{rev} ~ ::{MAIN}) & merges()"))
    judged = [(c, d) for c, d in zip(commits, descriptions) if c not in merges]
    judge_commits(judged)

    if published == rev:
        say(f"{args.bookmark} already at {rev[:12]}")
    else:
        if published is not None and checkout.git("merge-base", "--is-ancestor", published, rev, check=False).returncode != 0:
            raise Stop(f"NOT_FAST_FORWARD {args.bookmark}: remote {published[:12]} is not an ancestor of {rev[:12]}; nothing pushed")
        push(checkout, args.change, rev, args.bookmark, published)

    view = checkout.gh("pr", "view", args.bookmark, "--json", "number,url", "--jq", '"\\(.number) \\(.url)"', check=False)
    if view.returncode != 0:
        with tempfile.NamedTemporaryFile("w", suffix=".md") as body_file:
            body_file.write(body)
            body_file.flush()
            checkout.gh("pr", "create", "--head", args.bookmark, "--base", "main", "--title", args.title, "--body-file", body_file.name)
        view = checkout.gh("pr", "view", args.bookmark, "--json", "number,url", "--jq", '"\\(.number) \\(.url)"')
    elif note:
        current = checkout.gh("pr", "view", args.bookmark, "--json", "body", "--jq", ".body").stdout
        if CONFIG_NOTE not in current:
            with tempfile.NamedTemporaryFile("w", suffix=".md") as body_file:
                body_file.write(note + current)
                body_file.flush()
                checkout.gh("pr", "edit", args.bookmark, "--body-file", body_file.name)
    number, url = view.stdout.split()
    say(f"PR={number} {url}")

    if args.hold:
        say("held: not enqueued")
        return None
    checkout.gh("pr", "merge", number, "--auto", "--rebase", "--match-head-commit", rev)
    say("ENQUEUED")
    return number


def failed_checks(text):
    """Return `<name> <link>` for each failed or cancelled check in `gh pr checks --json name,bucket,link` output."""
    if not text.strip():
        return []
    return [f"{check['name']} {check['link']}" for check in json.loads(text) if check["bucket"] in ("fail", "cancel")]


def wait_for_merge(checkout, number):
    deadline = time.monotonic() + WAIT_LIMIT_SECONDS
    while True:
        state = checkout.gh("pr", "view", number, "--json", "state", "--jq", ".state").stdout.strip()
        if state == "MERGED":
            say("MERGED")
            return
        if state == "CLOSED":
            raise Stop(f"CLOSED: pull request {number} was closed without merging")
        failed = failed_checks(checkout.gh("pr", "checks", number, "--required", "--json", "name,bucket,link", check=False).stdout)
        if failed:
            disabled = checkout.gh("pr", "merge", number, "--disable-auto", check=False).returncode == 0
            raise Stop(
                "".join(f"CHECK_FAILED {check}\n" for check in failed)
                + (f"auto-merge disabled on pull request {number}" if disabled else f"disabling auto-merge on pull request {number} failed")
            )
        if time.monotonic() >= deadline:
            raise Stop(f"NOT_MERGED: pull request {number} still {state} after {WAIT_LIMIT_SECONDS // 3600} h")
        time.sleep(WAIT_SECONDS)


def _changes(checkout, revset):
    out = checkout.jj_read("log", "-r", revset, "--no-graph", "-T", 'change_id ++ " " ++ description.first_line() ++ "\\n"')
    return list(dict.fromkeys(out.splitlines()))


def _working_copy(checkout):
    return [checkout.jj_read("log", "-r", revset, "--no-graph", "-T", 'change_id ++ "\\n"').split() for revset in ("@", "@-")]


def rebuild_join(checkout, args):
    """Restack the join's chains onto main@origin, rebase the join onto main@origin and the chains not yet in main, and describe it `join N=<chains>`.

    A chain whose root is immutable, pushed to a remote branch but not yet on main, is left where it is.
    """
    join = args.join
    with checkout.locked():
        checkout.jj("git", "fetch")
        working_copy = _working_copy(checkout)
        if args.restack:
            divergent = _changes(checkout, f"((::change_id({join}) ~ ::{MAIN}) & divergent()) ~ present(change_id({PARKED_DIVERGENT_CHANGE}))")
            if divergent:
                raise Stop("".join(f"DIVERGENT {change}\n" for change in divergent) + "nothing rebased")
            roots = f"roots((::{join} ~ ::{MAIN}) ~ {join}::)"
            for change in _changes(checkout, f"{roots} & immutable()"):
                say(f"skipped {change} (immutable: pushed but not on main)")
            if checkout.commit_ids(f"{roots} & mutable()"):
                checkout.jj("rebase", "-s", f"{roots} & mutable()", "-d", MAIN)
        checkout.jj("rebase", "-s", join, "-d", f"heads({MAIN} | (parents({join}) ~ ::{MAIN}))")
        chains = checkout.commit_ids(f"parents({join}) ~ ::{MAIN}")
        checkout.jj("describe", "-r", join, "-m", f"join N={len(chains)}")
        moved = _working_copy(checkout)
        if moved != working_copy:
            raise Stop(f"WORKING_COPY_MOVED @ and @- were {working_copy}, now {moved}")
        conflicted = _changes(checkout, f"(::{join} ~ ::{MAIN}) & conflicts()")
    say(f"join N={len(chains)}")
    if conflicted:
        raise Stop("".join(f"CONFLICT {change}\n" for change in conflicted) + "left in place for each change's owner to resolve")


def main(argv=None):
    argv = sys.argv[1:] if argv is None else argv
    lock = argparse.ArgumentParser(add_help=False)
    lock.add_argument("--lock", default=os.environ.get("VANIXIETS_JJ_LOCK", "/tmp/vanixiets-jj.lock"), help="the checkout's jj lock file (default $VANIXIETS_JJ_LOCK or /tmp/vanixiets-jj.lock)")
    lock.add_argument("--publish-lock", default=os.environ.get("VANIXIETS_PUBLISH_LOCK", "/tmp/vanixiets-publish.lock"), help="the publishing lock, held for a join rebuild or a publish up to its enqueue (default $VANIXIETS_PUBLISH_LOCK or /tmp/vanixiets-publish.lock)")
    parser = argparse.ArgumentParser(prog="publish")
    commands = parser.add_subparsers(dest="command", required=True)
    p = commands.add_parser("publish", prog="publish", parents=[lock], help="push a change, open its pull request and enqueue it")
    p.add_argument("--hold", action="store_true", help="open the pull request without enqueueing it")
    p.add_argument("--wait", action="store_true", help="after enqueueing, wait until the pull request is merged")
    p.add_argument("--print-body", action="store_true", help="print the pull-request body of the change and do nothing else")
    p.add_argument("change")
    p.add_argument("bookmark", nargs="?")
    p.add_argument("title", nargs="?")
    p.add_argument("lead_file", nargs="?")
    r = commands.add_parser("rebuild-join", prog="rebuild-join", parents=[lock], help="rebase a development join onto main@origin and its remaining chains")
    r.add_argument("--no-restack", dest="restack", action="store_false", help="only rebase the join itself, leaving each chain on its base")
    r.add_argument("join", help="the join's change id")
    args = parser.parse_args(argv)
    if args.command == "publish" and args.print_body:
        if args.title is not None:
            p.error("--print-body takes <change> [lead-file]")
        args.lead_file = args.bookmark
    elif args.command == "publish" and (args.bookmark is None or args.title is None):
        p.error("needs <change> <bookmark> <title> [lead-file]")

    checkout = Checkout(args.lock)
    try:
        if args.command == "publish" and args.print_body:
            publish(checkout, args)
        else:
            if subprocess.run(["vanixiets-root", "--own", args.command]).returncode != 0:
                return 1
            if args.command == "publish":
                refuse_own_repository(checkout)
            with PublishingLock(args.publish_lock):
                enqueued = (publish if args.command == "publish" else rebuild_join)(checkout, args)
            if args.command == "publish" and args.wait and enqueued is not None:
                wait_for_merge(checkout, enqueued)
    except Stop as stop:
        print(stop, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
