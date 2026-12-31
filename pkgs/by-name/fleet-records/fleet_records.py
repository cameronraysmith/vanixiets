"""Make the tables of episodes, deploys and rule changes from what the telemetry store already holds.

The dashboards "Alerts" and "Host deployments" show these tables:

- episode: one stretch in which an alert rule held for one subject, from its first firing to its end. It is open
  while `ended_why` is null; an end whose time nobody recorded has `ended_why` and no `ended_at`.
- deploy: one activation of a system on a host, or one request for it that activated nothing. `way` says how it came
  about: `release` (the host's comin took a release by itself), `request` (through the deployer), `by_hand`, `boot`,
  `way_back` (the return to the system before, after a failure).
- rule_change: when a rule was added, changed or removed, with the commit that brought it.
- look: for each source and hour, whether this program could read it. The rows with source `alerts` and subject
  `evaluator` say instead when the alert rules were evaluated; only they tell an hour without alerts from an hour in
  which nobody looked.

A `hold` in deploy_record is what somebody who deploys to a host leaves there, so that comin does not replace the system
until the hold ends; a row of kind `release` ends it early. Everywhere else a release is a signed version of the
servers' configuration, and a row of kind `rejected` says that the host's health check refused one.

Reads the store with an account that can only read, and appends to <out>/<table>.jsonl the rows that the
store does not have yet, or has with other fields. The collector ships these lines. The store upserts on primary key
and time index, and both are derived from the source rows, so every run is idempotent: one may be killed, or start
before the lines of the last one have arrived.

Each run recomputes the episodes and deploys that began in the last 90 days. It also recomputes every older episode that
in the store is open or ended within them, since an alert that fires again soon after its end keeps its first `fired_at`.
Other rows are never written again.

If the tables are emptied and filled anew, set SPAN for that run to the age of the oldest alert that is still open: with
no stored row, one that began before the span is not found.

What the records do not tell is null, or the word not_known. The absence of a failure is never written as healthy.
"""
import argparse
import collections
import datetime
import hashlib
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

US = 1_000_000
HOUR = 3600 * US
DAY = 24 * HOUR
SPAN = 90 * DAY  # recomputed at each run; an episode is until it has been over for as long
PAUSE = 15 * 60 * US  # after a longer pause between two runs the hour's row in `look` says "partly"

# The key of each table and its time. A row is recognized by them, so a change of how they are made writes every row a
# second time. The rest of a row may change.
TABLES = {
    "episode": (("episode",), "fired_at"),
    "deploy": (("deploy",), "began"),
    "rule_change": (("rule", "rule_version"), "changed_at"),
    "look": (("source", "subject"), "ran_at"),
}
COLUMNS = {
    "episode": "episode watcher rule rule_version host subject severity since last_seen told_at audience"
    " told_person_at ended_at ended_why fired_at",
    "deploy": "deploy host way request commit release closure_before closure changed activated_at ended_at ended began",
    "rule_change": "rule rule_version change link changed_at",
    "look": "source subject covers_from covers_to ended missing ran_at",
}
TIMES = {
    "since", "last_seen", "told_at", "told_person_at", "ended_at", "fired_at", "began", "activated_at",
    "changed_at", "covers_from", "covers_to", "ran_at", "ts", "finished_at",
}
PLUMBING = {"host_name", "instance", "job", "service_instance_id", "service_name", "condition", "ts", "limit_s"}
OUTCOME = {"deployed": "healthy", "rolled-back": "rolled_back"}
NOT_REACHED = {"refused", "unreachable", "busy"}


class Unread(Exception):
    """The store did not answer a question about one of its tables."""


def iso(us):
    whole = datetime.datetime.fromtimestamp(us // US, datetime.UTC).strftime("%Y-%m-%dT%H:%M:%S")
    return f"{whole}.{us % US:06d}Z" if us % US else f"{whole}Z"


def number(*parts):
    return hashlib.sha256("\n".join(parts).encode()).hexdigest()[:16]


class Store:
    def __init__(self, url, database, user, password):
        self.url = f"{url}/v1/sql?" + urllib.parse.urlencode({"db": database})
        self.headers = {}
        if user:
            import base64

            token = base64.b64encode(f"{user}:{password}".encode()).decode()
            self.headers = {"Authorization": f"Basic {token}"}

    def rows(self, table, columns, extra=(), when=None, since=None, or_unfinished=False):
        """`columns` by name, times as microseconds; `extra`: (name, expression); only from `since` on in the column `when`,
        and with `or_unfinished` also the episodes that are open or ended since then."""
        parts = [f'CAST("{c}" AS BIGINT) AS "{c}"' if c in TIMES else f'"{c}"' for c in columns]
        parts += [f'{expression} AS "{name}"' for name, expression in extra]
        names = [*columns, *(name for name, _ in extra)]
        sql = f'SELECT {", ".join(parts)} FROM "{table}"'
        if since is not None:
            sql += f' WHERE "{when}" >= to_timestamp_micros({since})' + (
                f' OR "ended_why" IS NULL OR "ended_at" >= to_timestamp_micros({since})' if or_unfinished else "")
        body = urllib.parse.urlencode({"sql": sql}).encode()
        try:
            with urllib.request.urlopen(urllib.request.Request(self.url, body, self.headers), timeout=60) as answer:
                got = json.load(answer)["output"][0]["records"]["rows"]
        except urllib.error.HTTPError as e:
            said = e.read().decode(errors="replace").replace(json.dumps(sql)[1:-1], "(the question)")
            raise Unread(f"{table}: HTTP {e.code}: {said[:200]}") from None
        except (OSError, ValueError, KeyError, IndexError) as e:
            raise Unread(f"{table}: {type(e).__name__}") from None
        return [dict(zip(names, r)) for r in got]


def subject_of(instance):
    """The labels without port, job and measured text. A selector may hold commas and is kept as it is."""
    if not instance or "{" in instance:
        return instance or ""
    parts = []
    for p in instance.split(","):
        if re.match(r"^[a-z_]+=", p):
            parts.append(p)
        elif parts:
            parts[-1] += "," + p
    return ",".join(p for p in parts if p.split("=")[0] not in PLUMBING)


def together(a, b):
    """Two instances whose written columns would be the same are one episode: they began at one moment and differ only in
    a port, a job, or a subject that is private. It is open while one of them is, and told when the first of them was."""
    is_open = a["ended_why"] is None or b["ended_why"] is None
    last = max(a, b, key=lambda e: e["ended_at"] or 0)
    told = [e["told_person_at"] for e in (a, b) if e["told_person_at"]]
    return last | {
        "ended_at": None if is_open else last["ended_at"],
        "ended_why": None if is_open else last["ended_why"],
        "audience": a["audience"] or b["audience"],
        "told_person_at": min(told, default=None),
    }


def episodes(events, versions, by_clock, before=()):
    """One episode is all rows of a rule and instance with the same first beginning.

    An alert that fires again soon after it was resolved keeps its first `fired_at`, so one episode can hold several
    pairs of `fired` and `resolved`, and the last of them decides whether it is open. `apart` is a digest of the
    instance: it tells two private subjects from each other and is never written. A row `told` says when the
    person's phone was first sent the alert (`told_person_at`, or the row's own time without it).

    `by_clock` are the rules that look back over a window, so that an end says only that the window has passed.
    `before` are the episodes in the store: while `ended_at` is the same, their `ended_why` stays, also when the rule's
    `endsByClock` has changed since."""
    stands = {e["episode"]: e for e in before}
    groups, begun, out = collections.defaultdict(list), collections.defaultdict(list), {}
    for r in events:
        first = r["ts"] if r["state"] == "fired" and r["fired_at"] is None else r["fired_at"]
        if first is not None:
            groups[r["rule"], r["apart"] or "", r["host"] or "", first].append(r)
    groups = {k: sorted(rs, key=lambda r: r["ts"]) for k, rs in groups.items() if any(r["state"] == "fired" for r in rs)}
    for rule, apart, host, first in groups:
        begun[rule, apart, host].append(first)
    for (rule, apart, host, first), rs in sorted(groups.items()):
        last = [r for r in rs if r["state"] in ("fired", "resolved")][-1]
        end = last["ts"] if last["state"] == "resolved" else None
        why = None
        if end:
            why = "window_passed" if rule in by_clock else "not_known"
        elif any(t > first for t in begun[rule, apart, host]):
            why = "not_known"  # it began anew later, so it had ended; when, was not recorded
        host = host or None
        subject = subject_of(rs[0]["instance"])
        told = [r["told_person_at"] or r["ts"] for r in rs if r["told_person_at"] or r["state"] == "told"]
        e = dict.fromkeys(COLUMNS["episode"].split()) | {
            "episode": number("evaluator", rule, subject if host is None else f"host={host},{subject}", iso(first // US * US)),
            "watcher": "evaluator", "rule": rule, "host": host, "subject": subject or None,
            "severity": last["severity"], "fired_at": first, "ended_at": end, "ended_why": why,
            "audience": next((r["audience"] for r in reversed(rs) if r["audience"]), None),
            "told_person_at": min(told, default=None),
            "rule_version": next((v for t, v in reversed(versions.get(rule, ())) if t <= first), None),
        }
        old = stands.get(e["episode"])
        if end and old and old["ended_at"] == end and old["ended_why"]:
            e["ended_why"] = old["ended_why"]
        same = out.get(e["episode"])
        out[e["episode"]] = together(same, e) if same else e
    return list(out.values())


def of_removed_rules(before, rules, changes):
    """An alert that was open when its rule went has ended with it."""
    gone = {r["rule"]: r["changed_at"] for r in sorted(changes, key=lambda r: r["changed_at"]) if r["change"] == "removed"}
    return [
        e | {"ended_at": gone[e["rule"]], "ended_why": "rule_removed"}
        for e in before
        if e["watcher"] == "evaluator" and e["ended_why"] is None and e["rule"] not in rules and e["rule"] in gone
    ]


def deploys(records, requests, now):
    """One row for each activation, and for each request that activated nothing."""
    out, hosts = [], collections.defaultdict(list)
    for r in sorted(records, key=lambda r: r["ts"]):
        hosts[r["host"]].append(r | {"kind": r["kind"] or "activation"})

    def row(host, began, **fields):
        base = dict.fromkeys(COLUMNS["deploy"].split()) | {
            "deploy": number(host, iso(began)), "host": host, "began": began,
            "way": "not_known", "changed": "not_known", "ended": "not_known",
        }
        out.append(base | fields)

    for host, rs in hosts.items():
        begins = [r for r in rs if r["kind"] == "activation"]
        judged, returned_from = [], None
        for i, a in enumerate(begins):
            until = begins[i + 1]["ts"] if i + 1 < len(begins) else float("inf")
            after = [r for r in rs if a["ts"] < r["ts"] < until]
            reached = next((r for r in after if r["kind"] == "converged" and r["closure"] == a["closure"]), None)
            released = {r["release"] for r in rs if r["kind"] == "release" and r["ts"] < a["ts"]}
            held = next((r for r in reversed(rs) if r["kind"] == "hold" and 0 <= a["ts"] - r["ts"] < HOUR
                         and r["closure"] == a["closure"] and r["hold"] not in released), None)
            # A rejection within the hour is counted as the end of this activation, unless the activation had converged
            # before it, or a hold with another commit explains the activation. Where neither is on record, the
            # rejection may still belong to a later release that never became active; the records do not show it.
            no = next((r for r in after if r["kind"] == "rejected" and r["ts"] - a["ts"] < HOUR), None)
            if no and (reached and reached["ts"] < no["ts"] or held and held["commit"] != no["commit"]):
                no = None
            fields = {"closure": a["closure"], "closure_before": a["previous_closure"], "activated_at": a["ts"]}
            if not a["previous_closure"]:
                row(host, a["ts"], way="boot", **fields)
                returned_from = None
                continue
            fields["changed"] = "no" if a["previous_closure"] == a["closure"] else "yes"
            back = returned_from and a["closure"] == returned_from["to"] and a["ts"] - returned_from["ts"] < HOUR
            returned_from = None
            if back:
                fields["way"] = "way_back"
            elif no:
                judged.append(no)
                fields |= {"way": "release", "release": no["rejected"], "commit": no["commit"],
                           "ended": "rolled_back" if fields["changed"] == "yes" else "unhealthy", "ended_at": no["ts"]}
                returned_from = {"to": a["previous_closure"], "ts": no["ts"]}
            elif held:
                fields |= {"way": "by_hand" if held["by_hand"] else "request", "commit": held["commit"]}
            elif reached:
                fields |= {"way": "release", "release": reached["converged"], "commit": reached["commit"],
                           "ended": "healthy", "ended_at": reached["ts"]}
            row(host, a["ts"], **fields)
        for r in rs:
            if r["kind"] == "rejected" and r not in judged:
                row(host, r["ts"], way="release", release=r["rejected"], commit=r["commit"], changed="no", ended="unhealthy", ended_at=r["ts"])

    way_back = set()
    for q in sorted(requests, key=lambda q: q["ts"]):
        if not q["host"] or q["finished_at"] is None:
            continue
        inside = [r for r in out if r["host"] == q["host"] and r["activated_at"] and r["way"] not in ("boot", "way_back")
                  and q["ts"] <= r["activated_at"] <= q["finished_at"] + US]
        first = next((r for r in inside if not q["closure"] or r["closure"] == q["closure"]), None)
        fields = {"way": "request", "request": q["id"], "commit": q["commit"],
                  "ended": OUTCOME.get(q["outcome"], q["outcome"]), "ended_at": q["finished_at"]}
        if first:
            first.update(fields)
            if fields["ended"] == "rolled_back":  # the switch back is an activation too, and no deploy
                way_back |= {r["deploy"] for r in inside if r["activated_at"] > first["activated_at"]}
        elif fields["ended"] in NOT_REACHED:
            row(q["host"], q["ts"], changed="no", **fields)
        elif now - q["finished_at"] > HOUR:  # by then the host's own record would have arrived
            ran = next((r["closure"] for r in reversed(hosts[q["host"]]) if r["kind"] == "activation" and r["ts"] < q["ts"]), None)
            same = q["closure"] is not None and q["closure"] == ran
            row(q["host"], q["ts"], closure=q["closure"], changed="no" if same else "not_known", **fields)
    for r in out:
        if r["deploy"] in way_back:
            r |= {"way": "way_back", "ended": "not_known", "ended_at": None}
    return out


def version_of(rule):
    """The rule without its texts, so that a better sentence is no change of the rule."""
    judged = {k: v for k, v in rule.items() if k not in ("annotations", "summary", "description", "subjectPrivate", "endsByClock")}
    return hashlib.sha256(json.dumps(judged, sort_keys=True).encode()).hexdigest()[:12]


def rule_changes(rules, known, system):
    """What differs between the rules that run and the newest row of each rule.

    `system` is the activation that brought them, whose time does not change from run to run. Where the store
    knows no rule at all, every rule is `recorded`: it was there before anybody wrote it down."""
    newest = {}
    for r in sorted(known, key=lambda r: r["changed_at"]):
        newest[r["rule"]] = r
    now = {r["alert"]: version_of(r) for r in rules}
    out = []
    for rule in sorted(now.keys() | newest.keys()):
        old = newest.get(rule)
        there = old is not None and old["change"] != "removed"
        if rule not in now:
            change, version = ("removed", old["rule_version"]) if there else (None, None)
        elif not there:
            change, version = ("added" if known else "recorded"), now[rule]
        else:
            change, version = ("changed" if old["rule_version"] != now[rule] else None), now[rule]
        if change:
            out.append({"rule": rule, "rule_version": version, "change": change, "link": system["commit"],
                        "changed_at": system["activated_at"]})
    return out


def look(source, before, now, trouble):
    """The one row for this source and hour, carried on from the run before. `trouble`: what was missing, or None."""
    hour = now // HOUR * HOUR
    old = next((r for r in before if r["source"] == source and r["subject"] == "fleet-records" and r["ran_at"] == hour), None)
    row = {"source": source, "subject": "fleet-records", "covers_from": now, "covers_to": now, "ended": "complete",
           "missing": None, "ran_at": hour}
    if old:
        row |= {k: old[k] for k in ("covers_from", "ended", "missing")}
        if now - old["covers_to"] > PAUSE:
            row |= {"ended": "partly", "missing": "a pause between two runs"}
        if trouble:
            row["covers_to"] = old["covers_to"]
    if trouble:
        row |= {"ended": "partly" if old and old["ended"] != "failed" else "failed", "missing": trouble}
    elif old and old["ended"] == "failed":
        row["ended"] = "partly"
    return row


def evaluated(spans, now):
    """The rows of `look` that say when alerts were evaluated, so that a time without alerts can be called quiet.

    `spans` is the evaluator's own file, in seconds: it has judged every rule at each run from `since` to `until`, and
    before that last at `before` (null if never). A span becomes one row per hour, and a gap becomes one row. Each is
    keyed by its beginning, so it grows from run to run. All hours of the span are made, since this program may have missed some.

    The evaluator begins a new span after a pause of more than 180 s; that limit has to stay below PAUSE, or a gap could
    later be written as complete. The file holds only the last gap, not a history."""
    since, until = spans["since"] * US, spans["until"] * US
    before = spans["before"] * US if spans.get("before") is not None else None
    base = {"source": "alerts", "subject": "evaluator", "missing": None}
    rows = []
    for start in range(max(since // HOUR, (now - SPAN) // HOUR + 1) * HOUR, until, HOUR):
        lo, hi = max(start, since), min(start + HOUR, until)
        if lo < hi:
            rows.append(base | {"covers_from": lo, "covers_to": hi, "ended": "complete", "ran_at": lo})
    for lo, hi in ((before, since), (until, now if now - until > PAUSE else until)):
        if lo is not None and lo < hi:
            rows.append(base | {"covers_from": lo, "covers_to": hi, "ended": "failed", "ran_at": lo + 1,
                                "missing": "no run judged every rule"})
    return rows


def different(table, made, there):
    """The rows of `made` that the store lacks or holds with another field."""
    keys, when = TABLES[table]
    names = COLUMNS[table].split()
    held = {(*(r[k] for k in keys), r[when]): r for r in there}
    return [r for r in made if any(held.get((*(r[k] for k in keys), r[when]), {}).get(n, "absent") != r[n] for n in names)]


def append(path, rows):
    """All lines in one write; after a line that was cut off, on a line of their own. A null is left out of the line, which
    clears the field in the store when the row is written again."""
    if not rows:
        return
    lines = "".join(
        json.dumps({k: iso(v) if k in TIMES else v for k, v in r.items() if v is not None}, ensure_ascii=False) + "\n" for r in rows
    )
    with open(path, "ab+") as f:
        if f.tell():
            f.seek(-1, os.SEEK_END)
            if f.read(1) != b"\n":
                lines = "\n" + lines
        f.write(lines.encode())


def run(store, rules, system, out, now, spans=None):
    """Returns what could not be read or made; an empty list is a good run."""
    troubles, looks = [], []

    def read(table, columns, extra=(), when=None, since=None, or_unfinished=False):
        try:
            rows = store.rows(table, columns.split(), extra, when, since, or_unfinished)
        except Unread as e:
            troubles.append(str(e))
            return None
        return rows

    # The newest change of a rule can be of any age. A deploy is explained by what came up to an hour before it, so
    # the sources are read from a day earlier than what is made of them.
    begin = now - SPAN
    there = {t: read(t, COLUMNS[t], (), when, None if t == "rule_change" else begin, t == "episode")
             for t, (_, when) in TABLES.items()}
    unfinished = {e["episode"]: e["fired_at"] for e in there["episode"] or []
                  if e["ended_why"] is None or (e["ended_at"] or 0) >= begin}
    source = {"when": "ts", "since": begin - DAY}
    # What an alert is about is read only for the rules named in `public`; for the others the store returns a digest.
    # A rule without `subjectPrivate`, or one that no longer runs, gets no new episodes. Its rows stay, but an open one
    # is closed when the rule is gone.
    silent = sorted(r["alert"] for r in rules if not isinstance(r.get("subjectPrivate"), bool))
    if silent:
        troubles.append(f"rules: {', '.join(silent)} without subjectPrivate, true or false")
    known = {r["alert"]: r.get("subjectPrivate") for r in rules if r["alert"] not in silent}
    public = ", ".join("'" + r.replace("'", "''") + "'" for r, private in sorted(known.items()) if not private) or "''"
    events = read("alert_event", "rule host severity state fired_at ts audience told_person_at",
                  [("instance", f'CASE WHEN "rule" IN ({public}) THEN CAST("instance" AS STRING) ELSE \'\' END'),
                   ("apart", "encode(sha256(CAST(\"instance\" AS STRING)), 'hex')")], when="ts", since=min([begin, *unfinished.values()]) - DAY)
    records = read("deploy_record", "host kind closure previous_closure commit hold release converged rejected ts",
                   [("by_hand", "coalesce(\"session\" = 'hand' OR \"session\" LIKE 'repair %', false)")], **source)
    requests = read("deploy_request", "id host commit closure outcome finished_at ts", **source)
    made = {}
    # Without the requests a deploy would lose its known end, and a rule change its commit.
    explained = records is not None and requests is not None
    unknown_system = None if explained else "the deploys were not read, so a change of the rules is not recorded"
    if explained:
        made["deploy"] = deploys(records, requests, now)
    if there["rule_change"] is not None:
        here = [d for d in made.get("deploy", ()) if d["host"] == system["host"] and d["closure"] == system["closure"]]
        if here:
            made["rule_change"] = rule_changes(rules, there["rule_change"], max(here, key=lambda d: d["began"]))
        elif explained and rule_changes(rules, there["rule_change"], {"commit": None, "activated_at": None}):
            unknown_system = "the rules differ, and the running system has no activation on record"
            if now - system["since"] > HOUR:
                troubles.append(f"rule_change: {unknown_system}")
        if events is not None:
            versions = collections.defaultdict(list)
            for r in sorted(there["rule_change"] + made.get("rule_change", []), key=lambda r: r["changed_at"]):
                if r["change"] != "removed":
                    versions[r["rule"]].append((r["changed_at"], r["rule_version"]))
            by_clock = {r["alert"] for r in rules if r.get("endsByClock")}
            before = there["episode"] or []
            made["episode"] = episodes([r for r in events if r["rule"] in known], versions, by_clock, before)
            made["episode"] += of_removed_rules(before, {r["alert"] for r in rules}, there["rule_change"] + made.get("rule_change", []))
    if there["look"] is not None:
        for name, rows in (("alert_event", events), ("deploy_record", records), ("deploy_request", requests)):
            looks.append(look(name, there["look"], now, "the source was not read" if rows is None else None))
        looks.append(look("rules", there["look"], now, unknown_system))
        if spans is not None:
            try:
                with open(spans) as f:
                    looks += evaluated(json.load(f), now)
            except (OSError, ValueError, KeyError, TypeError) as e:
                troubles.append(f"{spans}: {type(e).__name__}")
        made["look"] = looks
    for table, rows in made.items():
        if there[table] is not None:
            when = TABLES[table][1]
            kept = [r for r in rows if r[when] >= begin or table == "rule_change" or r.get("episode") in unfinished]
            fresh = different(table, kept, there[table])
            append(os.path.join(out, f"{table}.jsonl"), fresh)
            print(f"{table}: {len(rows)} made, {len(fresh)} written")
    return troubles


def main():
    p = argparse.ArgumentParser(prog="fleet-records", description=__doc__.split("\n\n")[0])
    p.add_argument("--store", required=True, help="the store's address, http://127.0.0.1:4000")
    p.add_argument("--database", default="devloop")
    p.add_argument("--user", help="an account that can only read")
    p.add_argument("--password-file")
    p.add_argument("--rules", required=True, help="JSON whose field `rules` lists the rules that run")
    p.add_argument("--host", required=True, help="the host whose system brought these rules")
    p.add_argument("--system", required=True, help="that system, a store path or a link to it")
    p.add_argument("--evaluated", help="the evaluator's JSON file with since, until and before, in seconds")
    p.add_argument("--out", required=True, help="the folder for <table>.jsonl")
    a = p.parse_args()
    password = ""
    if a.password_file:
        with open(a.password_file) as f:
            password = f.read().strip()
    with open(a.rules) as f:
        rules = json.load(f)["rules"]
    # The link is made when the system is activated; by an hour later the host's record of that has arrived.
    system = {"host": a.host, "closure": os.path.realpath(a.system), "since": int(os.lstat(a.system).st_mtime) * US}
    troubles = run(Store(a.store, a.database, a.user, password), rules, system, a.out, int(time.time()) * US, a.evaluated)
    for t in troubles:
        print(f"fleet-records: {t}", file=sys.stderr)
    return 1 if troubles else 0


if __name__ == "__main__":
    sys.exit(main())
