"""Tests of alert-judgment against a scratch PostgreSQL and a stand-in for the store.

PGHOST is the socket directory of a server whose superuser `owner` needs no
password; package.nix starts one. The tests drop and make its databases.

The stand-in answers the store's SQL interface from SQLite and, as GreptimeDB
does, replaces a row by a later one with the same key and time.
"""

import contextlib
import http.server
import io
import json
import os
import pathlib
import re
import sqlite3
import tempfile
import threading
import unittest
import urllib.parse

import alert_judgment
import psycopg
from psycopg.types.json import Jsonb

HERE = pathlib.Path(__file__).parent
FIRED = 1893456000000000  # 2030-01-01T00:00:00Z
MINUTE = 60 * 1000000
DISK = ["d000000000000001", "d000000000000002", "d000000000000003"]
UNIT = "a000000000000001"
JUDGMENT = {
    "record": "judgment", "about": "episodes", "episodes": [DISK[0]], "real": "yes", "needed_action": "yes",
    "happened": "fault", "notice_flaw": "none", "cause_text": "old builds filled the disk", "rule": "DiskFilling",
    "on_rule": "keep", "keep_reason": "it came an hour before the disk was full", "judge": "first", "judge_kind": "agent",
}


READING = {
    "record": "reading", "judgment": 1, "real": "no", "needed_action": "no", "happened": "nothing",
    "notice_flaw": "too_sensitive", "on_rule": "change", "reason": "the disk had a day left", "reader": "second",
    "blind": True,
}


SHARED = ("record", "cause_text", "happened", "done", "judge", "judge_kind")


def entry_of(*judgments):
    """The database's entry for judgments of one cause, given flat; the first has what they share."""
    shared = {name: value for name, value in judgments[0].items() if name in SHARED}
    return shared | {"parts": [{n: v for n, v in j.items() if n not in SHARED} for j in judgments]}


def setUpModule():
    with as_role("owner", "postgres") as db:
        for database in ("judgments", "made"):
            db.execute(f"DROP DATABASE IF EXISTS {database} WITH (FORCE)")
        db.execute("DROP ROLE IF EXISTS member, stranger")
        db.execute("CREATE DATABASE made")
    with as_role("owner", "made") as db:
        db.execute((HERE / "schema.sql").read_text())
        db.execute("CREATE ROLE member LOGIN IN ROLE alert_judge")
        db.execute("CREATE ROLE stranger LOGIN")


def conninfo(role, database):
    return f"host={os.environ['PGHOST']} user={role} dbname={database}"


def as_role(role, database="judgments"):
    return psycopg.connect(conninfo(role, database), autocommit=True)


class FakeStore(http.server.ThreadingHTTPServer):
    TABLES = """
        CREATE TABLE episode (episode, rule, host, subject, severity, ended_why, fired_at);
        CREATE TABLE judgment (judgment, about, cause, "real", needed_action BOOLEAN, happened, notice_flaw, on_rule, rule,
          replaces, judge_kind, span_from, span_to, judged_at, PRIMARY KEY (judgment, judged_at));
        CREATE TABLE judgment_episode (judgment, episode, judged_at, PRIMARY KEY (judgment, episode, judged_at));
        CREATE TABLE judgment_reading (judgment, reading, "real", happened, notice_flaw, needed_action BOOLEAN, on_rule, blind BOOLEAN, read_at,
          PRIMARY KEY (judgment, reading, read_at));
    """

    def __init__(self):
        super().__init__(("127.0.0.1", 0), Answer)
        self.db = sqlite3.connect(":memory:", check_same_thread=False, detect_types=sqlite3.PARSE_DECLTYPES)
        self.db.executescript(self.TABLES)
        self.asked = []
        self.databases = []
        self.refuse_writes = False
        self.url = f"http://127.0.0.1:{self.server_port}"
        threading.Thread(target=self.serve_forever, args=(0.01,), daemon=True).start()

    def rows(self, table):
        return sorted(self.db.execute(f"SELECT * FROM {table}").fetchall(), key=repr)


sqlite3.register_converter("BOOLEAN", lambda b: b == b"1")


class Answer(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        body = self.rfile.read(int(self.headers["Content-Length"])).decode()
        sql = urllib.parse.parse_qs(body)["sql"][0]
        self.server.asked.append(sql)
        query = urllib.parse.parse_qs(urllib.parse.urlsplit(self.path).query)
        self.server.databases.append((query["db"][0], sql))
        status, answer = 200, None
        try:
            if self.server.refuse_writes and sql.startswith("INSERT"):
                raise sqlite3.Error("read only")
            sql = re.sub(r"^INSERT INTO", "INSERT OR REPLACE INTO", sql).replace("::TIMESTAMP(6)", "")
            rows = self.server.db.execute(sql).fetchall()
            answer = {"output": [{"records": {"rows": rows}}]}
        except sqlite3.Error as error:
            status, answer = 400, {"error": str(error)}
        self.send_response(status)
        self.end_headers()
        self.wfile.write(json.dumps(answer).encode())

    def log_message(self, *args):
        pass


class Case(unittest.TestCase):
    def setUp(self):
        with as_role("owner", "postgres") as db:
            db.execute("DROP DATABASE IF EXISTS judgments WITH (FORCE)")
            db.execute("CREATE DATABASE judgments TEMPLATE made")
        self.store = FakeStore()
        self.addCleanup(self.store.db.close)
        self.addCleanup(self.store.server_close)
        self.addCleanup(self.store.shutdown)
        for n, number in enumerate(DISK):
            self.store.db.execute(
                "INSERT INTO episode VALUES (?, 'DiskFilling', 'one', 'mountpoint=/', 'warning', NULL, ?)",
                (number, FIRED + n * 10 * MINUTE),
            )
        self.store.db.execute(
            "INSERT INTO episode VALUES (?, 'UnitFailed', 'two', 'unit=x.service', 'warning', 'restarted', ?)",
            (UNIT, FIRED - MINUTE),
        )

    def run_command(self, *words, store=None):
        out, err = io.StringIO(), io.StringIO()
        argv = ["--truth", conninfo("member", "judgments"), "--store", store or self.store.url, *words]
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            try:
                status = alert_judgment.main(argv)
            except SystemExit as end:
                status = end.code
        return status, out.getvalue(), err.getvalue()

    def add(self, *words, store=None, **changes):
        """`add` with a judgment that is complete but for the changes; None takes an option out."""
        options = {
            "real": "yes", "needed-action": "yes", "happened": "fault", "notice-flaw": "none",
            "cause": "old builds filled the disk", "on-rule": "keep", "why": "it came in time", "judge": "first", "judge-kind": "agent",
        } | {name.replace("_", "-"): value for name, value in changes.items()}
        given = [w for name, value in options.items() if value is not None for w in (f"--{name}", str(value))]
        return self.run_command("add", *(words or ("--episode", DISK[0])), *given, store=store)

    def read(self, number=1, store=None, **changes):
        """`read` with a reading that is complete but for the changes."""
        options = {
            "real": "no", "needed-action": "no", "happened": "nothing", "notice-flaw": "too_sensitive",
            "on-rule": "change", "reason": "the disk had a day left", "reader": "second",
            "blind": "yes",
        } | {name.replace("_", "-"): value for name, value in changes.items()}
        given = [w for name, value in options.items() if value is not None for w in (f"--{name}", str(value))]
        return self.run_command("read", str(number), *given, store=store)

    def counts(self):
        with as_role("owner") as db:
            return tuple(
                db.execute(f"SELECT count(*) FROM {table}").fetchone()[0]
                for table in ("judgment", "judgment_episode", "judgment_reading")
            )

    def refused(self, result, text, before=(0, 0, 0)):
        status, _, err = result
        self.assertNotEqual(status, 0, "the command accepted it")
        self.assertIn(text, err)
        self.assertEqual(self.counts(), before)

    def accepted(self, result):
        self.assertEqual((result[0], result[2]), (0, ""))
        return result[1]

    def direct(self, entry, role="member"):
        with as_role(role) as db:
            entry = entry if entry["record"] == "reading" else entry_of(entry)
            return db.execute("SELECT add_record(%s)", [Jsonb(entry)]).fetchone()[0]

    def database_refuses(self, text, record=JUDGMENT, **changes):
        """The database itself refuses the complete record once changed."""
        entry = {k: v for k, v in (record | changes).items() if v is not None}
        before = self.counts()
        with self.assertRaisesRegex(psycopg.Error, text):
            self.direct(entry)
        self.assertEqual(self.counts(), before)


class Refusals(Case):
    def test_the_complete_judgment_that_the_cases_change_is_accepted(self):
        self.accepted(self.add())
        self.direct(JUDGMENT | {"episodes": [DISK[1]]})
        self.assertEqual(self.counts(), (2, 2, 0))

    def test_no_cause(self):
        self.refused(self.add(cause=None), "--cause")
        self.refused(self.add(cause=" "), "the text is empty")
        self.database_refuses('"cause_text"', cause_text=None)
        self.database_refuses("line_says_something", cause_text=" ")

    def test_no_judge(self):
        self.refused(self.add(judge=None), "--judge")
        self.refused(self.add(judge=""), "the text is empty")
        self.refused(self.add(judge_kind=None), "--judge-kind")
        self.database_refuses('"judge"', judge=None)
        self.database_refuses('"judge_kind"', judge_kind=None)

    def test_no_episodes(self):
        span = ("--from", "2031-01-01T00:00:00Z", "--to", "2031-01-02T00:00:00Z")
        self.refused(self.add("--rule", "DiskFilling"), "no episodes")
        self.refused(self.add("--rule", "DiskFilling", *span), "no episodes")
        self.database_refuses("names at least one", episodes=None)
        self.database_refuses("names at least one", episodes=[])

    def test_an_episode_that_the_store_does_not_have(self):
        self.refused(self.add("--episode", DISK[0], "f" * 16), f"the store has no episode {'f' * 16}")
        self.refused(self.add("--episode", "D1"), "no episode's number")
        self.database_refuses("episode_number_form", episodes=["D1"])

    def test_an_episode_already_judged(self):
        self.accepted(self.add("--episode", *DISK[:2]))
        self.refused(self.add("--episode", *DISK[1:]), "already judged: 1 of these episodes, by judgment 1", (1, 2, 0))
        self.database_refuses("already judged")

    def test_a_word_outside_a_closed_list(self):
        for name, word in (
            ("real", "perhaps"), ("needed_action", "true"), ("happened", "weather"),
            ("notice_flaw", "ugly"), ("on_rule", "mute"), ("judge_kind", "oracle"),
        ):
            with self.subTest(name):
                self.refused(self.add(**{name: word}), "invalid choice")
                self.database_refuses("invalid input", **{name: word})

    def test_the_commands_words_are_the_databases(self):
        with as_role("owner") as db:
            for words, kind in (
                (alert_judgment.ANSWER, "answer"), (alert_judgment.HAPPENED, "happened"),
                (alert_judgment.NOTICE_FLAW, "notice_flaw"), (alert_judgment.ON_RULE, "on_rule"),
                (alert_judgment.READING_ON_RULE, "reading_on_rule"), (alert_judgment.JUDGE_KIND, "judge_kind"),
            ):
                self.assertEqual(words, db.execute(
                    f"SELECT enum_range(NULL::judgment_{kind})::text[]").fetchone()[0])

    def test_every_constraint_of_the_database_has_its_sentence(self):
        with as_role("owner") as db:
            names = {row[0] for row in db.execute(
                "SELECT conname FROM pg_constraint WHERE connamespace = 'public'::regnamespace AND contype <> 'n'")}
        only_ours = {n for n in names if n.endswith("_pkey") or n in ("judgment_episode_judgment_fkey", "judgment_cause_fkey")}
        self.assertEqual(names - only_ours, set(alert_judgment.REFUSALS))

    def test_a_change_without_a_link(self):
        for word in ("change", "remove"):
            self.refused(self.add(on_rule=word, why=None), "needs the link")
            self.database_refuses("change_has_a_link", on_rule=word, keep_reason=None)
        self.refused(self.add(on_rule="change", why=None, link="a change to come"), "a link has no spaces")

    def test_a_rule_kept_without_a_reason(self):
        self.refused(self.add(why=None), "keeping a rule needs a reason")
        self.database_refuses("keep_has_a_reason", keep_reason=None)

    def test_a_rule_merged_into_none_or_itself(self):
        self.refused(self.add(on_rule="merge", why=None), "needs the other rule")
        self.refused(self.add(on_rule="merge", why=None, into="DiskFilling"), "needs the other rule")

    def test_nothing_said_about_the_rule(self):
        self.refused(self.add(on_rule=None, why=None), "--on-rule")
        self.database_refuses("rule_is_decided_on", on_rule=None, keep_reason=None)

    def test_what_happened_and_the_notices_flaw_are_both_said(self):
        self.refused(self.add(happened=None), "--happened")
        self.refused(self.add(notice_flaw=None), "--notice-flaw")
        self.database_refuses('"happened"', happened=None)
        self.database_refuses('"notice_flaw"', notice_flaw=None)

    def test_a_notice_is_not_real_where_nothing_happened(self):
        self.refused(self.add(happened="nothing"), "cannot have been real")
        self.database_refuses("nothing_is_not_real", happened="nothing")
        self.accepted(self.add(happened="nothing", real="no"))
        self.accepted(self.add("--episode", DISK[1], happened="nothing", real="cannot_tell"))

    def test_a_second_reading_is_refused_as_a_judgment_is(self):
        self.accepted(self.add())
        for name, value, text, constraint in (
            ("real", None, "--real", '"real"'),
            ("needed_action", None, "--needed-action", '"needed_action"'),
            ("happened", None, "--happened", '"happened"'),
            ("notice_flaw", None, "--notice-flaw", '"notice_flaw"'),
            ("on_rule", None, "--on-rule", '"on_rule"'),
            ("on_rule", "mute", "invalid choice", "invalid input"),
            ("reason", None, "--reason", '"reason"'),
            ("reader", None, "--reader", '"reader"'),
            ("blind", "perhaps", "invalid choice", "invalid input"),
            ("real", "perhaps", "invalid choice", "invalid input"),
            ("needed_action", "true", "invalid choice", "invalid input"),
            ("happened", "weather", "invalid choice", "invalid input"),
            ("notice_flaw", "ugly", "invalid choice", "invalid input"),
            ("real", "yes", "cannot have been real", "nothing_is_not_real"),
            ("notice_flaw", "repeats", "names the episode it repeats", "repeats_names_an_episode"),
            ("reason", "it timed out", "only says that the alert ended", "cause_tells_more_than_the_end"),
            ("reason", "a\nb", "control character", "line_is_one_line"),
            ("reader", " ", "the text is empty", "line_says_something"),
        ):
            with self.subTest(name=name, value=value):
                self.refused(self.read(**{name: value}), text, (1, 1, 0))
                self.database_refuses(constraint, READING, **{name: value})
        self.refused(self.read(notice_flaw="repeats", repeats="f" * 16), "the store has no episode", (1, 1, 0))
        self.refused(self.read(notice_flaw="repeats", repeats=DISK[0]), "cannot repeat itself", (1, 1, 0))
        self.database_refuses("the caller cannot set: read_at", READING, read_at="2030-01-01")

    def test_whether_a_reading_was_blind_is_never_assumed(self):
        self.accepted(self.add())
        self.refused(self.read(blind=None), "--blind", (1, 1, 0))
        self.database_refuses('"blind"', READING, blind=None)

    def test_a_notice_that_repeats_without_the_episode_it_repeats(self):
        self.refused(self.add(notice_flaw="repeats"), "names the episode it repeats")
        self.refused(self.add(repeats=UNIT), "names the episode it repeats")
        self.refused(self.add(notice_flaw="repeats", repeats="f" * 16), "the store has no episode")
        self.refused(self.add(notice_flaw="repeats", repeats=DISK[0]), "cannot repeat itself")
        self.database_refuses("repeats_names_an_episode", notice_flaw="repeats")
        self.database_refuses("cannot repeat itself", notice_flaw="repeats", repeats=DISK[0])
        self.accepted(self.add("--episode", DISK[1], notice_flaw="repeats", repeats=DISK[0]))

    def test_needed_action_is_never_assumed(self):
        self.refused(self.add(needed_action=None), "--needed-action")
        self.database_refuses('"needed_action"', needed_action=None)

    def test_a_cause_that_only_tells_the_end(self):
        for cause in (
            "The alert ended.", "timed out", "It timed out after 12h", "window_passed", "resolved itself",
            "it cleared on its own after 28 minutes", "The rule's window passed, so it stopped firing.",
        ):
            with self.subTest(cause):
                self.refused(self.add(cause=cause), "only says that the alert ended")
                self.database_refuses("cause_tells_more_than_the_end", cause_text=cause)

    def test_a_cause_that_tells_more_than_the_end(self):
        for number, cause in zip(DISK, (
            "the backup ended late and held the disk", "the probe timed out because the server slept", "磁盘已满",
        )):
            self.accepted(self.add("--episode", number, cause=cause))

    def test_line_breaks_and_control_characters(self):
        for character in "\n\r\t\x1b\x7f\x85\u2028\u2029":
            for name in ("cause", "done", "judge"):
                with self.subTest(name=name, character=character):
                    self.refused(self.add(**{name: f"a{character}b"}), "control character")
                    self.database_refuses("line_is_one_line", **{name.replace("cause", "cause_text"): f"a{character}b"})

    def test_what_the_caller_may_not_set(self):
        for name in ("judged_at", "account", "judgment", "cause"):
            self.database_refuses(f"the caller cannot set: {name}", **{name: "1"})

    def test_a_reading_by_the_session_that_judged(self):
        self.accepted(self.add())
        for reader in ("first", " First "):
            self.refused(self.read(reader=reader), "its own judgment", (1, 1, 0))
            self.database_refuses("its own judgment", READING, reader=reader)
        self.refused(self.read(9), "no judgment", (1, 1, 0))

    def test_episodes_of_several_rules(self):
        result = self.add("--episode", *DISK[:2], UNIT)
        self.refused(result, "one judgment for each")
        self.assertIn(f"DiskFilling: --episode {DISK[0]} {DISK[1]}\n", result[2])
        self.assertIn(f"UnitFailed: --episode {UNIT}\n", result[2])
        self.refused(self.add(rule="UnitFailed"), "belong to DiskFilling, not to UnitFailed")
        self.accepted(self.add("--episode", UNIT, notice_flaw="repeats", repeats=DISK[0]))

    def test_a_time_without_its_zone(self):
        self.refused(
            self.add("--rule", "DiskFilling", "--from", "2030-01-01T00:00:00", "--to", "2030-01-02T00:00:00Z"), "zone")


class Records(Case):
    def test_one_judgment_over_all_episodes_of_a_span(self):
        out = self.accepted(self.add(
            "--rule", "DiskFilling", "--from", "2030-01-01T00:00:00Z", "--to", "2030-01-01T00:20:00Z"))
        self.assertIn("judgment 1: DiskFilling, 2 episodes", out)
        with as_role("member") as db:
            self.assertEqual(
                [row[0] for row in db.execute("SELECT episode::text FROM judgment_episode ORDER BY 1")], DISK[:2])

    def test_an_incident_that_no_rule_reported(self):
        span = ("--from", "2030-01-01T00:00:00Z", "--to", "2030-01-01T02:00:00Z")
        what = ("--unreported", "builds stood still", "--wanted", "BuildStalled")
        self.refused(self.add(*what, on_rule=None, why=None), "--from and --to")
        self.accepted(self.add(*what, *span, on_rule=None, why=None))
        self.assertEqual(self.counts(), (1, 0, 0))
        self.assertIn("builds stood still", self.accepted(self.run_command("show")))

    def test_a_better_judgment_replaces_one_and_leaves_it_as_it_was(self):
        self.accepted(self.add("--episode", *DISK[:2]))
        with as_role("member") as db:
            before = db.execute("SELECT * FROM judgment").fetchone()
        out = self.accepted(self.add(real="no", replaces=1))
        self.assertIn("open again: 1 episode", out)
        with as_role("member") as db:
            self.assertEqual(db.execute("SELECT * FROM judgment WHERE judgment = 1").fetchone(), before)
            self.assertEqual(db.execute("SELECT episode::text, judgment FROM judged_episode").fetchall(), [(DISK[0], 2)])
        self.assertEqual(self.accepted(self.run_command("show")).count("DiskFilling"), 1)

    def test_a_judgment_is_replaced_once(self):
        self.accepted(self.add())
        self.accepted(self.add(replaces=1))
        self.refused(self.add("--episode", DISK[1], replaces=1), "replaced already", (2, 2, 0))
        self.refused(self.add("--episode", DISK[1], replaces=9), "no judgment", (2, 2, 0))

    def test_a_second_reading_is_a_record_of_its_own(self):
        self.accepted(self.add())
        self.accepted(self.read())
        self.assertEqual(self.counts(), (1, 1, 1))
        self.assertIn("real no, needed action no, happened nothing, flaw too_sensitive, rule change: the disk had a day left", self.accepted(self.run_command("show", "1")))

    def test_a_second_reader_sees_the_episodes_without_the_first_answers(self):
        self.accepted(self.add("--episode", *DISK[:2], cause="hint-cause", why="hint-why", judge="hint-judge"))
        out = self.accepted(self.run_command("show", "1", "--blind"))
        self.assertEqual(out.splitlines(), [
            "judgment 1: DiskFilling, 2 episodes",
            f"  2030-01-01T00:00:00Z  {DISK[0]}  one  warning  not_ended  mountpoint=/",
            f"  2030-01-01T00:10:00Z  {DISK[1]}  one  warning  not_ended  mountpoint=/",
        ])
        self.refused(self.run_command("show", "--blind"), "needs the number", (1, 2, 0))

    def test_time_and_account_are_the_connections(self):
        with as_role("member") as db:
            before = db.execute("SELECT clock_timestamp()").fetchone()[0]
        self.accepted(self.add())
        with as_role("member") as db:
            account, judge, at, now = db.execute(
                "SELECT account, judge, judged_at, clock_timestamp() FROM judgment").fetchone()
        self.assertEqual((account, judge), ("member", "first"))
        self.assertTrue(before < at < now)

    def test_nobody_updates_or_deletes_and_only_the_function_inserts(self):
        self.accepted(self.add())
        self.accepted(self.read())
        with as_role("owner") as owner, as_role("member") as member:
            for table, column in (("judgment", "done"), ("judgment_episode", "episode"), ("judgment_reading", "reader")):
                for sql in (f"UPDATE {table} SET {column} = NULL", f"DELETE FROM {table}", f"TRUNCATE {table} CASCADE"):
                    with self.subTest(sql):
                        with self.assertRaisesRegex(psycopg.Error, "insert only"):
                            owner.execute(sql)
                        with self.assertRaises(psycopg.errors.InsufficientPrivilege):
                            member.execute(sql)
                with self.assertRaises(psycopg.errors.InsufficientPrivilege):
                    member.execute(f"INSERT INTO {table} DEFAULT VALUES")
        with self.assertRaises(psycopg.errors.InsufficientPrivilege):
            self.direct(JUDGMENT, role="stranger")
        self.assertEqual(self.counts(), (1, 1, 1))

    def test_two_sessions_at_once_cannot_both_judge_an_episode(self):
        with as_role("member") as one, as_role("member") as two:
            refusals = []

            def second():
                try:
                    two.execute("SELECT add_record(%s)", [Jsonb(entry_of(JUDGMENT | {"judge": "second"}))])
                except psycopg.Error as error:
                    refusals.append(str(error))

            with one.transaction():
                one.execute("SELECT add_record(%s)", [Jsonb(entry_of(JUDGMENT))])
                thread = threading.Thread(target=second)
                thread.start()
                thread.join(0.3)
            thread.join(10)
        self.assertEqual(self.counts(), (1, 1, 0))
        self.assertIn("already judged", "".join(refusals))

    def test_open_lists_what_is_left_by_rule_with_the_oldest_first(self):
        self.accepted(self.add("--episode", DISK[1]))
        out = self.accepted(self.run_command("open")).splitlines()
        self.assertEqual(out[0], "1 judged, 3 open")
        self.assertEqual([w for w in out if w.endswith("open")][1:], ["UnitFailed: 1 open", "DiskFilling: 2 open"])
        self.assertEqual([w.split()[1] for w in out if w.startswith("  ")], [UNIT, DISK[0], DISK[2]])
        self.assertIn("1 judged, 2 open", self.accepted(self.run_command("open", "--rule", "DiskFilling")))


class Causes(Case):
    """One cause that made several rules fire."""

    def cause(self, *rules, **changes):
        rules = rules or ({}, {})
        complete = (
            {"rule": "DiskFilling", "episodes": DISK[:2], "real": "yes", "needed_action": "yes",
             "notice_flaw": "none", "on_rule": "keep", "why": "it came in time"},
            {"rule": "UnitFailed", "from": "2029-12-31T00:00:00Z", "to": "2030-01-01T00:00:00Z", "real": "yes",
             "needed_action": "no", "notice_flaw": "repeats", "repeats": DISK[0], "on_rule": "remove", "link": "abc"},
        )
        rules = [{n: v for n, v in (c | r).items() if v is not None} for c, r in zip(complete, rules)]
        with tempfile.NamedTemporaryFile("w", suffix=".json") as file:
            json.dump({"cause": "old builds filled the disk", "happened": "fault", "rules": rules} | changes, file)
            file.flush()
            return self.run_command("add-cause", file.name, "--judge", "first", "--judge-kind", "agent")

    def test_one_call_judges_several_rules_of_one_cause(self):
        out = self.accepted(self.cause())
        self.assertEqual(out, "judgment 1: DiskFilling, 2 episodes\njudgment 2: UnitFailed, 1 episode\n")
        self.accepted(self.add("--episode", DISK[2]))
        with as_role("member") as db:
            rows = db.execute(
                "SELECT judgment, cause, cause_text::text, needed_action::text FROM judgment ORDER BY 1").fetchall()
        text = "old builds filled the disk"
        self.assertEqual(rows, [(1, 1, text, "yes"), (2, 1, text, "no"), (3, 3, text, "yes")])
        self.accepted(self.run_command("mirror"))
        stored = self.store.db.execute("SELECT judgment, cause FROM judgment ORDER BY judgment").fetchall()
        self.assertEqual(stored, [("1", "1"), ("2", "1"), ("3", "3")])

    def test_all_judgments_of_a_cause_are_added_or_none(self):
        self.refused(self.cause({}, {"on_rule": "keep", "link": None}), "keeping a rule needs a reason")
        self.refused(self.cause({}, {"repeats": "f" * 16}), "the store has no episode")
        self.refused(self.cause({}, {"real": "perhaps"}), "that was rule 2")
        self.refused(self.cause({}, {"needed_action": None}), "--needed-action")
        self.refused(self.cause({}, {"rule": "DiskFilling", "from": None, "to": None, "episodes": [DISK[1]]}),
                     "name the same episode")

    def test_what_happened_is_said_once_for_the_cause(self):
        self.refused(self.cause({}, {"happened": "trial"}), "rule 2: only these fields are known")
        self.refused(self.cause(happened="nothing"), "cannot have been real")
        with self.assertRaisesRegex(psycopg.Error, "the caller cannot set: happened"), as_role("member") as db:
            entry = entry_of(JUDGMENT)
            entry["parts"][0]["happened"] = "trial"
            db.execute("SELECT add_record(%s)", [Jsonb(entry)])

    def test_a_file_that_is_no_cause(self):
        self.refused(self.cause(rules=[]), "the list")
        self.refused(self.cause(judge="other"), "the cause: only these fields")
        self.refused(self.run_command("add-cause", "/dev/null", "--judge", "a", "--judge-kind", "agent"), "/dev/null")

    def test_a_correction_replaces_the_whole_cause(self):
        self.accepted(self.cause())
        self.refused(self.add(replaces=1), "would keep judgment 2", (2, 3, 0))
        self.refused(self.cause({"replaces": 1}, {"replaces": 1, "episodes": None}), "already judged", (2, 3, 0))
        self.accepted(self.cause({"replaces": 1, "episodes": [DISK[0]]}, {"replaces": 2}, happened="trial"))
        with as_role("member") as db:
            new = db.execute("SELECT judgment, cause, replaces FROM judgment WHERE happened = 'trial' ORDER BY 1").fetchall()
        self.assertEqual([row[2] for row in new], [1, 2])
        self.assertEqual({row[1] for row in new}, {new[0][0]})
        self.assertNotIn(new[0][1], (1, 2))


class Mirror(Case):
    TABLES = ("judgment", "judgment_episode", "judgment_reading")

    def stored(self):
        return {table: self.store.rows(table) for table in self.TABLES}

    def test_a_second_mirror_changes_no_row(self):
        self.accepted(self.add("--episode", *DISK))
        self.accepted(self.read())
        out = self.accepted(self.run_command("mirror"))
        self.assertEqual(out, "judgment 1, judgment_episode 3, judgment_reading 1\n")
        once = self.stored()
        self.assertEqual([len(once[table]) for table in self.TABLES], [1, 3, 1])
        self.accepted(self.run_command("mirror"))
        self.assertEqual(self.stored(), once)

    def test_an_answer_that_nobody_can_give_is_empty_in_the_store_and_a_word_in_the_truth(self):
        for number, word in zip(DISK, ("yes", "no", "cannot_tell")):
            self.accepted(self.add("--episode", number, needed_action=word))
            self.accepted(self.read(DISK.index(number) + 1, needed_action=word))
        self.accepted(self.run_command("mirror"))
        for table, key in (("judgment", "judgment"), ("judgment_reading", "reading")):
            stored = self.store.db.execute(f"SELECT needed_action FROM {table} ORDER BY {key}").fetchall()
            self.assertEqual(stored, [(True,), (False,), (None,)])
            with as_role("member") as db:
                kept = db.execute(f"SELECT needed_action::text FROM {table} ORDER BY {key}").fetchall()
            self.assertEqual(kept, [("yes",), ("no",), ("cannot_tell",)])

    def test_a_reading_that_says_none_of_the_rule_is_empty_in_the_store(self):
        self.accepted(self.add())
        self.accepted(self.read(on_rule="none"))
        self.accepted(self.read(on_rule="keep", reader="third"))
        self.accepted(self.run_command("mirror"))
        stored = self.store.db.execute("SELECT on_rule FROM judgment_reading ORDER BY reading").fetchall()
        self.assertEqual(stored, [(None,), ("keep",)])

    def test_whether_a_reading_was_blind_is_copied_as_stated(self):
        self.accepted(self.add())
        self.accepted(self.read(blind="yes"))
        self.accepted(self.read(blind="no", reader="third"))
        self.accepted(self.run_command("mirror"))
        stored = self.store.db.execute("SELECT blind FROM judgment_reading ORDER BY reading").fetchall()
        self.assertEqual(stored, [(True,), (False,)])
        shown = self.accepted(self.run_command("show", "1"))
        self.assertEqual([line.count("not blind") for line in shown.splitlines() if line.startswith("reading")], [0, 1])

    def test_no_sentence_and_no_name_reaches_the_store(self):
        self.accepted(self.add(
            cause="secret-cause", done="secret-done", why="secret-why", judge="secret-judge"))
        self.accepted(self.read(reader="secret-reader", reason="secret-reason"))
        self.accepted(self.add(
            "--unreported", "secret-what", "--wanted", "secret-wanted",
            "--from", "2030-01-01T00:00:00Z", "--to", "2030-01-01T02:00:00Z", on_rule=None, why=None))
        self.accepted(self.run_command("mirror"))
        for sql in self.store.asked:
            self.assertNotIn("secret", sql)
            self.assertNotIn("member", sql)
        self.assertEqual(len(self.store.rows("judgment")), 2)

    def test_a_store_that_does_not_answer_changes_nothing(self):
        silent = "http://127.0.0.1:1"
        self.refused(self.add(store=silent), "nothing recorded: the store does not answer")
        self.accepted(self.add())
        self.accepted(self.run_command("mirror"))
        before = self.stored()
        self.refused(self.add("--episode", DISK[1], store=silent), "does not answer", (1, 1, 0))
        self.refused(self.run_command("mirror", store=silent), "does not answer", (1, 1, 0))
        self.assertEqual(self.stored(), before)

    def test_a_store_that_refuses_the_copy_is_told_and_filled_later(self):
        self.accepted(self.add())
        self.store.refuse_writes = True
        self.refused(self.run_command("mirror"), "answers with an error", (1, 1, 0))
        self.store.refuse_writes = False
        self.accepted(self.run_command("mirror"))
        self.assertEqual(len(self.store.rows("judgment")), 1)

    def test_the_copy_goes_to_the_database_named_for_it(self):
        self.accepted(self.add())
        self.accepted(self.run_command("mirror", "--copy-database", "elsewhere"))
        asked = [name for name, sql in self.store.databases if "judgment" in sql]
        self.assertEqual(set(asked), {"elsewhere"})

    def test_a_row_that_the_truth_does_not_have_is_told(self):
        self.store.db.execute("INSERT INTO judgment_episode VALUES ('7', ?, 1)", (UNIT,))
        self.refused(self.run_command("mirror"), "1 rows exist only in the store")


if __name__ == "__main__":
    unittest.main()
