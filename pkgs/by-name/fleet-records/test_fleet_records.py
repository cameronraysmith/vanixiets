import json
import os
import sys
import tempfile
import unittest

import fleet_records as F

M = 60 * F.US
T = 1_798_000_000 * F.US // F.HOUR * F.HOUR  # the beginning of an hour
H0 = T // F.HOUR * F.HOUR


def event(state, first, ts, rule="Disk", instance="job=node,mountpoint=/", host="a", audience=None, told=None, apart=None):
    return {"rule": rule, "instance": instance, "host": host, "severity": "warning", "state": state,
            "fired_at": first, "ts": ts, "audience": audience, "told_person_at": told, "apart": apart or instance or None}


def record(ts, kind=None, host="a", **fields):
    names = "closure previous_closure commit hold release converged rejected".split()
    return dict.fromkeys(names) | {"host": host, "kind": kind, "ts": ts, "by_hand": False} | fields


def request(ts, end, outcome, host="a", closure=None):
    return {"id": f"q{ts // M}", "host": host, "commit": "c", "closure": closure, "outcome": outcome,
            "finished_at": end, "ts": ts}


class Memory:
    """Stands for the store and the collector: rows with one key and one time are one row, the last written."""

    def __init__(self, **sources):
        self.sources, self.broken, self.since = sources, set(), {}
        self.made = {t: {} for t in F.TABLES}

    def rows(self, table, columns, extra=(), when=None, since=None, or_unfinished=False):
        if table in self.broken:
            raise F.Unread(f"{table}: HTTP 500")
        if table in self.made:
            self.since[table] = since
            return [dict(r) for r in self.made[table].values() if since is None or r[when] >= since or or_unfinished and (r["ended_why"] is None or (r["ended_at"] or 0) >= since)]
        rows = [dict(r) for r in self.sources[table] if since is None or r[when] >= since]
        if table == "alert_event":
            self.asked = dict(extra)
            public = self.asked["instance"].split("(")[1].split(")")[0]
            rows = [r if f"'{r['rule']}'" in public else r | {"instance": ""} for r in rows]
        return rows

    def ship(self, folder):
        """Reads every line written so far, as a collector does that begins anew."""
        lines = 0
        for table, (keys, when) in F.TABLES.items():
            path = os.path.join(folder, f"{table}.jsonl")
            if not os.path.exists(path):
                continue
            with open(path) as f:
                for text in f:
                    try:
                        line = json.loads(text)
                    except ValueError:
                        continue
                    lines += 1
                    row = {n: line.get(n) for n in F.COLUMNS[table].split()}
                    for n in F.TIMES & row.keys():
                        if row[n]:
                            row[n] = us(row[n])
                    self.made[table][(*(row[k] for k in keys), row[when])] = row
        return lines


def us(text):
    import datetime

    d = datetime.datetime.fromisoformat(text)
    return int(d.replace(microsecond=0).timestamp()) * F.US + d.microsecond


class Episodes(unittest.TestCase):
    def of(self, *events):
        return [(e["fired_at"] // M, e["ended_at"] and e["ended_at"] // M, e["ended_why"]) for e in F.episodes(events, {}, {"HostOOMKill"})]

    def test_a_beginning_of_the_old_form_and_its_end(self):
        self.assertEqual(self.of(event("fired", None, 0), event("resolved", 0, 9 * M)), [(0, 9, "not_known")])

    def test_one_that_returns_is_open_again(self):
        self.assertEqual(self.of(event("fired", 0, 0), event("resolved", 0, 5 * M), event("fired", 0, 20 * M)), [(0, None, None)])

    def test_the_order_of_the_rows_does_not_matter(self):
        self.assertEqual(self.of(event("fired", 0, 20 * M), event("resolved", 0, 5 * M), event("fired", 0, 0)), [(0, None, None)])

    def test_told_neither_opens_nor_closes(self):
        rows = event("fired", 0, 0), event("resolved", 0, 5 * M), event("told", 0, 6 * M, audience="agents", told=6 * M)
        self.assertEqual(self.of(*rows), [(0, 5, "not_known")])
        e = F.episodes(rows, {}, {})[0]
        self.assertEqual((e["audience"], e["told_person_at"]), ("agents", 6 * M))

    def test_one_that_began_anew_had_ended(self):
        self.assertEqual(self.of(event("fired", None, 0), event("fired", None, 90 * M)), [(0, None, "not_known"), (90, None, None)])

    def test_an_end_without_a_beginning_is_no_episode(self):
        self.assertEqual(self.of(event("resolved", 0, 5 * M), event("resolved", None, 7 * M)), [])

    def test_a_rule_that_looks_back_ends_by_the_clock(self):
        self.assertEqual(self.of(event("fired", None, 0, rule="HostOOMKill"), event("resolved", 0, 9 * M, rule="HostOOMKill"))[0][2], "window_passed")

    def test_a_changed_window_does_not_change_what_was_said(self):
        rows = [event("fired", None, 0), event("resolved", 0, 9 * M)]
        before = F.episodes(rows, {}, {"Disk"})
        self.assertEqual(F.episodes(rows, {}, {}, before)[0]["ended_why"], "window_passed")

    def test_the_number_is_that_of_the_trial(self):
        e = F.episodes([event("fired", None, 1_798_398_744 * F.US, rule="R", instance="job=x,unit=u", host="h")], {}, {})[0]
        self.assertEqual((e["episode"], e["subject"]), (F.number("evaluator", "R", "host=h,unit=u", "2026-12-27T19:12:24Z"), "unit=u"))

    def test_two_ports_of_one_thing_are_open_while_one_is(self):
        one, two = "job=x,unit=u", "job=y,unit=u"
        rows = [event("fired", None, 0, instance=one), event("fired", None, 0, instance=two), event("resolved", 0, 5 * M, instance=two)]
        self.assertEqual(self.of(*rows), [(0, None, None)])

    def test_open_wins_over_an_end_whose_time_is_not_known(self):
        one, two = "job=x,unit=u", "job=y,unit=u"
        rows = [event("fired", None, 0, instance=one), event("fired", None, 9 * M, instance=one), event("fired", None, 0, instance=two)]
        for order in (rows, rows[::-1]):
            self.assertEqual(self.of(*order), [(0, None, None), (9, None, None)])

    def test_one_of_two_ports_told_is_told(self):
        rows = [event("fired", None, 0, instance="job=x,unit=u"), event("fired", None, 0, instance="job=y,unit=u"),
                event("told", 0, 7 * M, instance="job=y,unit=u", audience="person", told=7 * M), event("told", 0, 8 * M, instance="job=x,unit=u", told=8 * M)]
        e = F.episodes(rows, {}, {})[0]
        self.assertEqual((e["audience"], e["told_person_at"]), ("person", 7 * M))

    def key(self, name, state, first, ts):
        return event(state, first, ts, rule="Login", instance="", apart=name)

    def test_two_keys_on_one_host_do_not_end_each_other(self):
        self.assertEqual(self.of(self.key("A", "fired", None, 0), self.key("B", "fired", None, 5 * M)), [(0, None, None), (5, None, None)])

    def test_two_keys_at_one_moment_are_open_while_one_is(self):
        rows = [self.key("A", "fired", None, 0), self.key("B", "fired", None, 0), self.key("B", "resolved", 0, 5 * M)]
        self.assertEqual(self.of(*rows), [(0, None, None)])
        self.assertEqual(self.of(*rows, self.key("A", "resolved", 0, 9 * M)), [(0, 9, "not_known")])

    def test_the_first_telling_and_the_last_severity(self):
        rows = [event("fired", 0, 0), event("told", 0, 6 * M, told=6 * M), event("told", 0, 8 * M, told=8 * M), event("resolved", 0, 9 * M) | {"severity": "critical"}]
        e = F.episodes(rows, {}, {})[0]
        self.assertEqual((e["told_person_at"], e["severity"]), (6 * M, "critical"))

    def test_the_version_that_ran_when_it_began(self):
        versions = {"Disk": [(0, "v1"), (5 * M, "v2"), (9 * M, "v3")]}
        self.assertEqual([e["rule_version"] for e in F.episodes([event("fired", None, 5 * M)], versions, {})], ["v2"])
        self.assertEqual([e["rule_version"] for e in F.episodes([event("fired", None, -M)], versions, {})], [None])

    def test_logins_on_two_hosts_at_once_are_two(self):
        rule = "SshLoginWithUndeclaredKey"
        rows = [event("fired", None, 0, rule=rule, instance=""), event("fired", None, 0, rule=rule, instance="", host="b")]
        self.assertEqual(len(F.episodes(rows, {}, {})), 2)


class Deploys(unittest.TestCase):
    def of(self, records, requests=(), now=100 * F.HOUR):
        return [(d["way"], d["ended"], d["changed"]) for d in F.deploys(records, requests, now)]

    def switch(self, ts, new="s2", old="s1"):
        return record(ts, closure=new, previous_closure=old)

    def test_nothing_is_healthy_for_want_of_bad_news(self):
        self.assertEqual(self.of([self.switch(M)]), [("not_known", "not_known", "yes")])

    def test_a_release_that_was_reached(self):
        self.assertEqual(self.of([self.switch(M), record(2 * M, "converged", closure="s2", converged="r", commit="c")]), [("release", "healthy", "yes")])

    def test_a_release_that_went_back(self):
        self.assertEqual(self.of([self.switch(M), record(2 * M, "rejected", rejected="r", commit="c"), self.switch(3 * M, "s1", "s2")]),
                         [("release", "rolled_back", "yes"), ("way_back", "not_known", "yes")])

    def test_a_later_or_another_system_is_no_way_back(self):
        begun = [self.switch(M), record(2 * M, "rejected", rejected="r", commit="c")]
        for ts, new in ((3 * M, "s3"), (2 * F.HOUR, "s1")):
            self.assertEqual(self.of([*begun, self.switch(ts, new, "s2")])[1], ("not_known", "not_known", "yes"))

    def test_an_alert_without_labels_is_an_episode(self):
        self.assertEqual(len(F.episodes([event("fired", None, 0, instance=None), event("fired", None, 0)], {}, {})), 2)

    def test_a_release_that_was_reached_is_that_system(self):
        self.assertEqual(self.of([self.switch(M), record(2 * M, "converged", closure="s3", converged="r")]), [("not_known", "not_known", "yes")])

    def test_a_rejection_without_a_switch_is_a_row_of_its_own(self):
        no = record(300 * M, "rejected", rejected="r", commit="c2")
        own = ("release", "unhealthy", "no")
        self.assertEqual(self.of([self.switch(M), no]), [("not_known", "not_known", "yes"), own])
        held = record(0, "hold", closure="s2", hold="h", commit="c1", by_hand=True)
        self.assertEqual(self.of([held, self.switch(M), no | {"ts": 5 * M}]), [("by_hand", "not_known", "yes"), own])
        good = record(2 * M, "converged", closure="s2", converged="r1", commit="c1")
        self.assertEqual(self.of([self.switch(M), good, no | {"ts": 5 * M}]), [("release", "healthy", "yes"), own])

    def test_the_same_system_again_changed_nothing_and_did_not_go_back(self):
        self.assertEqual(self.of([self.switch(M, "s1"), record(2 * M, "rejected", rejected="r")]), [("release", "unhealthy", "no")])

    def test_a_hold_explains_only_its_own_system_and_hour(self):
        for hold in (record(0, "hold", closure="s3", hold="h"), record(-F.HOUR, "hold", closure="s2", hold="h"), record(0, "hold", host="b", closure="s2", hold="h")):
            self.assertEqual(self.of([hold, self.switch(M)]), [("not_known", "not_known", "yes")])

    def test_a_request_is_matched_with_its_own_host_and_system(self):
        unknown = ("not_known", "not_known", "yes")
        for q in (request(0, 2 * M, "deployed", host="b", closure="s2"), request(0, 2 * M, "deployed", closure="s3"), request(2 * M, 3 * M, "deployed", closure="s2"),
                  request(-3 * M, -M, "deployed", closure="s2")):
            self.assertEqual(self.of([self.switch(M)], [q])[0], unknown)

    def test_a_request_that_goes_on_is_left_alone(self):
        self.assertEqual(self.of([self.switch(M)], [request(0, None, None)]), [("not_known", "not_known", "yes")])

    def test_a_start_of_the_machine_is_no_deploy(self):
        self.assertEqual(self.of([self.switch(M, old=None)]), [("boot", "not_known", "not_known")])

    def test_by_hand_and_by_request(self):
        for hand, way in ((True, "by_hand"), (False, "request")):
            self.assertEqual(self.of([record(0, "hold", closure="s2", hold="h", by_hand=hand), self.switch(M)]), [(way, "not_known", "yes")])

    def test_a_hold_that_was_released_before_explains_nothing(self):
        records = [record(0, "hold", closure="s2", hold="h"), record(1, "release", release="h"), self.switch(M)]
        self.assertEqual(self.of(records), [("not_known", "not_known", "yes")])

    def test_a_request_does_not_change_the_key(self):
        records = [self.switch(5 * M)]
        without = F.deploys(records, [], 0)[0]
        told = F.deploys(records, [request(4 * M, 6 * M, "deployed", closure="s2")], 0)[0]
        self.assertEqual((told["deploy"], told["began"]), (without["deploy"], without["began"]))
        self.assertEqual((told["way"], told["ended"]), ("request", "healthy"))

    def test_the_switch_back_is_no_deploy(self):
        records = [self.switch(5 * M), self.switch(7 * M, "s1", "s2")]
        self.assertEqual(self.of(records, [request(4 * M, 8 * M, "rolled-back")]), [("request", "rolled_back", "yes"), ("way_back", "not_known", "yes")])

    def test_a_refused_request_is_shown_at_once(self):
        for word in ("refused", "unreachable", "busy"):
            self.assertEqual(self.of([], [request(0, M, word)], now=M), [("request", word, "no")])

    def test_another_one_waits_for_the_record_of_the_host(self):
        self.assertEqual(self.of([], [request(0, M, "unhealthy")], now=2 * M), [])
        self.assertEqual(self.of([], [request(0, M, "unhealthy")], now=2 * F.HOUR), [("request", "unhealthy", "not_known")])

    def test_only_the_system_that_ran_already_changed_nothing(self):
        for closure, changed in (("s2", "no"), ("s3", "not_known"), (None, "not_known")):
            got = self.of([self.switch(0)], [request(9 * M, 10 * M, "deployed", closure=closure)], now=2 * F.HOUR)
            self.assertEqual(got[1], ("request", "healthy", changed))


class Rules(unittest.TestCase):
    system = {"commit": "c", "activated_at": 9 * M}

    def of(self, rules, known):
        return [(r["rule"], r["change"]) for r in F.rule_changes(rules, known, self.system)]

    def known(self, rule, change="added", at=M):
        return {"rule": rule["alert"], "rule_version": F.version_of(rule), "change": change, "changed_at": at}

    a, b = {"alert": "A", "expr": "x > 1"}, {"alert": "B", "expr": "y"}

    def test_the_first_run_calls_nothing_new(self):
        self.assertEqual(self.of([self.a, self.b], []), [("A", "recorded"), ("B", "recorded")])

    def test_added_changed_removed(self):
        self.assertEqual(self.of([self.a | {"expr": "x > 2"}, {"alert": "C"}], [self.known(self.a), self.known(self.b)]), [("A", "changed"), ("B", "removed"), ("C", "added")])

    def test_a_better_sentence_is_no_change(self):
        self.assertEqual(self.of([self.a | {"annotations": {"summary": "new"}}], [self.known(self.a)]), [])

    def test_removed_only_once_and_back_again(self):
        gone = [self.known(self.a), self.known(self.a, "removed", 2 * M)]
        self.assertEqual(self.of([], gone), [])
        self.assertEqual(self.of([self.a], gone), [("A", "added")])


class Runs(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)
        self.expr, self.closure, self.rules = "x", "s2", None
        self.store = Memory(
            alert_event=[event("fired", None, T)],
            deploy_record=[record(T - M, closure="s2", previous_closure="s1", commit=None)],
            deploy_request=[],
        )

    def run_at(self, now):
        sys.stdout = open(os.devnull, "w")
        try:
            return F.run(self.store, self.rules or [{"alert": "Disk", "expr": self.expr, "subjectPrivate": False}], {"host": "a", "closure": self.closure, "since": T}, self.dir.name, now)
        finally:
            sys.stdout.close()
            sys.stdout = sys.__stdout__

    def lines(self, table):
        path = os.path.join(self.dir.name, f"{table}.jsonl")
        with open(path) as f:
            return f.read().splitlines()

    def test_a_second_run_writes_only_the_look(self):
        self.assertEqual(self.run_at(T), [])
        self.store.ship(self.dir.name)
        self.assertEqual(self.run_at(T + 5 * M), [])
        self.assertEqual([len(self.lines(t)) for t in ("episode", "deploy", "rule_change")], [1, 1, 1])

    def test_a_run_before_the_lines_arrived_does_no_harm(self):
        self.run_at(T)
        self.run_at(T + M)
        self.store.ship(self.dir.name)
        self.assertEqual([len(self.store.made[t]) for t in F.TABLES], [1, 1, 1, 4])

    def test_an_end_is_written_and_taken_back(self):
        self.run_at(T)
        self.store.ship(self.dir.name)
        self.store.sources["alert_event"] += [event("resolved", T, T + 5 * M)]
        self.run_at(T + 6 * M)
        self.store.ship(self.dir.name)
        self.assertEqual([r["ended_at"] for r in self.store.made["episode"].values()], [T + 5 * M])
        self.store.sources["alert_event"] += [event("fired", T, T + 9 * M)]
        self.run_at(T + 10 * M)
        self.store.ship(self.dir.name)
        self.assertEqual([(r["ended_at"], r["ended_why"]) for r in self.store.made["episode"].values()], [(None, None)])

    def test_a_line_that_was_cut_off_is_made_good(self):
        self.run_at(T)
        path = os.path.join(self.dir.name, "episode.jsonl")
        with open(path, "rb+") as f:
            f.truncate(os.path.getsize(path) - 20)
        self.store.ship(self.dir.name)
        self.assertEqual(self.store.made["episode"], {})
        self.run_at(T + M)
        self.store.ship(self.dir.name)
        self.assertEqual(len(self.store.made["episode"]), 1)

    def test_a_source_that_is_not_read_makes_no_rows_and_is_told(self):
        self.store.broken = {"alert_event"}
        self.assertEqual(self.run_at(T), ["alert_event: HTTP 500"])
        self.assertFalse(os.path.exists(os.path.join(self.dir.name, "episode.jsonl")))
        self.store.ship(self.dir.name)
        self.assertEqual({r["source"]: r["ended"] for r in self.store.made["look"].values()},
                         {"alert_event": "failed", "deploy_record": "complete", "deploy_request": "complete", "rules": "complete"})

    def test_unread_requests_change_no_deploy_and_no_rule(self):
        self.store.sources["deploy_request"] = [request(T - 2 * M, T, "deployed", closure="s2")]
        self.run_at(T)
        self.store.ship(self.dir.name)
        self.assertEqual([r["ended"] for r in self.store.made["deploy"].values()], ["healthy"])
        self.store.broken, self.expr = {"deploy_request"}, "y"
        self.assertEqual(self.run_at(T + 2 * F.HOUR), ["deploy_request: HTTP 500"])
        self.store.ship(self.dir.name)
        self.assertEqual([r["ended"] for r in self.store.made["deploy"].values()], ["healthy"])
        self.assertEqual(len(self.store.made["rule_change"]), 1)
        self.assertEqual([r["ended"] for k, r in sorted(self.store.made["look"].items()) if k[0] == "rules"], ["complete", "failed"])

    def test_a_table_that_is_not_read_is_not_written(self):
        self.store.broken = {"episode"}
        self.assertEqual(self.run_at(T), ["episode: HTTP 500"])
        self.assertFalse(os.path.exists(os.path.join(self.dir.name, "episode.jsonl")))

    def test_what_is_older_than_the_span_stays_as_it_was_written(self):
        self.store.sources["deploy_record"].insert(0, record(T - 30 * M, "hold", closure="s2", hold="h", commit="c"))
        self.run_at(T)
        self.store.ship(self.dir.name)
        first = {t: dict(self.store.made[t]) for t in ("episode", "deploy")}
        self.assertEqual([r["way"] for r in first["deploy"].values()], ["request"])
        for later in (F.SPAN - M, F.SPAN - M // 2, F.SPAN + F.HOUR, F.SPAN + 2 * F.DAY):
            self.run_at(T + later)
            self.store.ship(self.dir.name)
            self.assertEqual({t: self.store.made[t] for t in first}, first)

    def test_an_open_alert_of_any_age_stays_listed_and_gets_its_end(self):
        def stands():
            self.store.ship(self.dir.name)
            return [(r["fired_at"], r["ended_at"], r["ended_why"]) for r in self.store.made["episode"].values()]

        self.run_at(T)
        self.run_at(T + 91 * F.DAY)
        self.assertEqual(stands(), [(T, None, None)])
        self.store.sources["alert_event"] += [event("resolved", T, T + 100 * F.DAY)]
        self.run_at(T + 100 * F.DAY + M)
        self.assertEqual(stands(), [(T, T + 100 * F.DAY, "not_known")])
        self.assertEqual(len(self.lines("episode")), 2)
        self.store.sources["alert_event"] += [event("fired", T, T + 100 * F.DAY + 9 * M)]
        self.run_at(T + 100 * F.DAY + 10 * M)
        self.assertEqual(stands(), [(T, None, None)])

    def test_an_open_alert_of_any_age_ends_with_its_rule(self):
        self.run_at(T)
        self.store.ship(self.dir.name)
        later = T + 95 * F.DAY
        self.rules, self.closure = [{"alert": "Other", "subjectPrivate": False}], "s3"
        self.store.sources["deploy_record"] += [record(later, closure="s3", previous_closure="s2")]
        self.run_at(later + M)
        self.store.ship(self.dir.name)
        self.run_at(later + 6 * M)
        self.store.ship(self.dir.name)
        self.assertEqual([r["ended_why"] for r in self.store.made["episode"].values()], ["rule_removed"])

    def spans(self, now, **spans):
        path = os.path.join(self.dir.name, "evaluated")
        with open(path, "w") as f:
            json.dump(spans, f)
        sys.stdout = open(os.devnull, "w")
        try:
            troubles = F.run(self.store, [{"alert": "Disk", "expr": "x", "subjectPrivate": False}], {"host": "a", "closure": "s2", "since": T}, self.dir.name, now, path)
        finally:
            sys.stdout.close()
            sys.stdout = sys.__stdout__
        self.store.ship(self.dir.name)
        rows = sorted((r["covers_from"], r["covers_to"], r["ended"]) for r in self.store.made["look"].values() if r["source"] == "alerts")
        return troubles, [((a - H0) // M, (b - H0) // M, w) for a, b, w in rows]

    def test_the_hours_in_which_the_rules_were_evaluated_have_no_gap(self):
        s = (H0 - 60 * M) // F.US
        for now in (57, 62, 118, 121):
            out = self.spans(H0 + now * M, since=s, until=(H0 + (now - 1) * M) // F.US, before=None)
        self.assertEqual(out, ([], [(-60, 0, "complete"), (0, 60, "complete"), (60, 120, "complete")]))

    def test_hours_that_this_program_missed_are_filled_in_later(self):
        at = lambda m: (H0 + m * M) // F.US
        self.spans(H0 + 31 * M, since=at(0), until=at(30), before=None)
        self.assertEqual(self.spans(H0 + 331 * M, since=at(0), until=at(330), before=None)[1],
                         [(60 * h, min(60 * h + 60, 330), "complete") for h in range(6)])
        out = F.evaluated({"since": at(-200 * 24 * 60), "until": at(330)}, H0 + 331 * M)
        self.assertEqual((len(out), out[0]["ran_at"] > H0 + 331 * M - F.SPAN), (2160, True))

    def test_a_silent_evaluator_is_a_gap_that_grows_and_ends(self):
        at = lambda m: (H0 + m * M) // F.US
        self.spans(H0 + 21 * M, since=at(0), until=at(20), before=None)
        self.assertEqual(self.spans(H0 + 40 * M, since=at(0), until=at(20), before=None)[1], [(0, 20, "complete"), (20, 40, "failed")])
        self.assertEqual(self.spans(H0 + 55 * M, since=at(50), until=at(54), before=at(20))[1],
                         [(0, 20, "complete"), (20, 50, "failed"), (50, 54, "complete")])

    def test_without_the_evaluators_file_nothing_is_said_of_it(self):
        self.assertEqual(self.run_at(T), [])
        self.store.ship(self.dir.name)
        self.assertFalse([k for k in self.store.made["look"] if k[0] == "alerts"])
        self.assertEqual(self.spans(T + M, since=None)[0][0].split(": ")[1], "TypeError")

    def test_it_asks_for_ninety_days_and_for_every_rule(self):
        self.run_at(T)
        self.assertEqual(self.store.since, dict.fromkeys(("episode", "deploy", "look"), T - 90 * F.DAY) | {"rule_change": None})

    def test_only_an_open_alert_of_the_evaluator_ends_with_its_rule(self):
        e = {"watcher": "evaluator", "rule": "Gone", "ended_why": None, "ended_at": None}
        others = [e | {"ended_why": "not_known"}, e | {"watcher": "unit_notifier"}, e | {"rule": "Runs"}]
        gone = [{"rule": r, "change": "removed", "changed_at": 7} for r in ("Gone", "Runs")]
        self.assertEqual(F.of_removed_rules([e, *others], {"Runs"}, gone), [e | {"ended_at": 7, "ended_why": "rule_removed"}])

    def test_a_system_not_yet_on_record_is_told_and_no_error_for_an_hour(self):
        self.closure = "s3"
        self.assertEqual(self.run_at(T + 30 * M), [])
        self.store.ship(self.dir.name)
        self.assertEqual([r["ended"] for k, r in self.store.made["look"].items() if k[0] == "rules"], ["failed"])
        self.assertEqual(self.store.made["rule_change"], {})
        self.assertEqual(len(self.run_at(T + 61 * M)), 1)

    def test_a_system_not_on_record_does_not_matter_while_the_rules_are_the_same(self):
        self.run_at(T)
        self.store.ship(self.dir.name)
        self.closure = "s3"
        self.assertEqual(self.run_at(T + 3 * F.HOUR), [])
        self.expr = "y"
        self.assertEqual(len(self.run_at(T + 4 * F.HOUR)), 1)

    def looks(self, *times):
        for t in times:
            self.run_at(t)
            self.store.ship(self.dir.name)
        return [(r["covers_from"] - T, r["covers_to"] - T, r["ended"]) for k, r in sorted(self.store.made["look"].items()) if k[0] == "alert_event"]

    def test_the_look_of_an_hour_grows(self):
        self.assertEqual(self.looks(T, T + 5 * M, T + 10 * M), [(0, 10 * M, "complete")])

    def test_a_pause_is_told(self):
        self.assertEqual(self.looks(T, T + 40 * M), [(0, 40 * M, "partly")])

    def test_a_failed_run_does_not_carry_the_look_on(self):
        self.looks(T)
        self.store.broken = {"alert_event"}
        self.assertEqual(self.looks(T + 5 * M), [(0, 0, "partly")])

    def test_only_the_subject_of_a_rule_that_says_so_leaves_the_store(self):
        self.rules = [{"alert": "Disk", "subjectPrivate": False}, {"alert": "Login", "subjectPrivate": True}]
        self.run_at(T)
        self.assertEqual(self.store.asked["instance"], """CASE WHEN "rule" IN ('Disk') THEN CAST("instance" AS STRING) ELSE '' END""")

    def test_two_keys_are_two_and_neither_is_written(self):
        self.rules = [{"alert": "Login", "subjectPrivate": True}]
        self.store.sources["alert_event"] = [event("fired", None, T + i * M, rule="Login", instance=f"key={k}") for i, k in enumerate("AB")]
        self.run_at(T + 5 * M)
        lines = [json.loads(x) for x in self.lines("episode")]
        self.assertEqual([x.get("ended_why") for x in lines], [None, None])
        self.assertFalse(any("key" in x or "apart" in x or "subject" in x for x in map(str, lines)))

    def test_a_rule_that_does_not_say_is_named_and_makes_no_episode(self):
        self.rules = [{"alert": "Disk"}]
        self.assertEqual(self.run_at(T), ["rules: Disk without subjectPrivate, true or false"])
        self.assertEqual(self.store.asked["instance"], """CASE WHEN "rule" IN ('') THEN CAST("instance" AS STRING) ELSE '' END""")
        self.store.ship(self.dir.name)
        self.assertEqual(self.store.made["episode"], {})

    def test_an_alert_ends_with_its_rule(self):
        self.run_at(T)
        self.store.ship(self.dir.name)
        self.rules = [{"alert": "Other", "subjectPrivate": False}]
        self.assertEqual(self.run_at(T + 5 * M), [])
        self.store.ship(self.dir.name)
        self.assertEqual([(r["subject"], r["ended_at"], r["ended_why"]) for r in self.store.made["episode"].values()], [("mountpoint=/", T - M, "rule_removed")])
        self.run_at(T + 10 * M)
        self.assertEqual(len(self.lines("episode")), 2)


if __name__ == "__main__":
    unittest.main()
