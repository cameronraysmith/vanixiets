"""alert-judgment: record what an alert was worth, and copy it to the store.

The truth is the PostgreSQL database that schema.sql makes. The store holds the
episodes, which this program only reads, and a copy of each judgment without
its sentences and names, so that dashboards can count.

The database refuses what it can see is wrong. This program adds what only the
store knows, whether an episode exists and which rule it belongs to, and says
each refusal in plain words. It asks the store before it writes anything.

Exit status: 0 done, 1 refused or not answered, 2 wrong usage.
"""

import argparse
import datetime
import json
import os
import sys
import unicodedata
import urllib.error
import urllib.parse
import urllib.request

import psycopg
from psycopg.rows import dict_row
from psycopg.types.json import Jsonb

ANSWER = ["yes", "no", "cannot_tell"]
HAPPENED = ["fault", "planned_work", "trial", "nothing", "not_found"]
NOTICE_FLAW = ["none", "too_sensitive", "looks_back", "missing_read_as_value", "repeats"]
ON_RULE = ["keep", "change", "merge", "remove"]
READING_ON_RULE = [*ON_RULE, "none"]
JUDGE_KIND = ["agent", "person"]

CAUSE_FIELDS = {"cause", "happened", "done"}
RULE_FIELDS = {
    "rule", "episodes", "from", "to", "unreported", "wanted", "real", "needed_action", "notice_flaw", "repeats",
    "on_rule", "why", "link", "into", "replaces",
}
CAUSE_HELP = """\
Record one cause that made several rules fire. The file has the sentence and
what happened once, and for each rule its episodes and its own answers. The
fields are the options of `add`, which `add --help` explains:

  {
    "cause": "a backup that was never pruned filled the disk",
    "happened": "fault",
    "done": "pruned the old backups",
    "rules": [
      {"rule": "DiskFilling", "episodes": ["0123456789abcdef"],
       "real": "yes", "needed_action": "yes", "notice_flaw": "none",
       "on_rule": "keep", "why": "it came a day before the disk was full"},
      {"rule": "PoolFilling", "from": "2030-01-01T00:00:00Z", "to": "2030-01-02T00:00:00Z",
       "real": "yes", "needed_action": "no", "notice_flaw": "repeats", "repeats": "0123456789abcdef",
       "on_rule": "merge", "into": "DiskFilling"}
    ]
  }

All judgments are recorded, or none. To correct a cause, give the whole cause
again, with a rule for each of its judgments that names it: "replaces": 12.
"""

# The database's constraints by name, as the caller reads them.
REFUSALS = {
    "line_says_something": "a text is empty",
    "line_is_one_line": "a text has a line break or another control character",
    "episode_number_form": "an episode's number is 16 digits of 0-9 and a-f",
    "cause_tells_more_than_the_end": "that only says that the alert ended; say what made it fire",
    "nothing_is_not_real": "where nothing happened, the notice cannot have been real",
    "repeats_names_an_episode": "a notice that repeats names the episode it repeats (--repeats), and no other does",
    "unreported_has_what_and_span": "an incident that no rule reported needs what happened, --from and --to, and episodes have none of them",
    "span_runs_forward": "--from must lie before --to",
    "episodes_have_a_rule": "a judgment about episodes names their rule",
    "rule_is_decided_on": "--on-rule (what to do with the rule) is needed when a judgment concerns a rule, and only then",
    "keep_has_a_reason": "keeping a rule needs a reason (--why), and nothing else takes one",
    "change_has_a_link": "changing or removing a rule needs the link to the change (--link), and nothing else takes one",
    "link_is_one_word": "a link has no spaces",
    "merge_names_another_rule": "merging a rule needs the other rule (--into), and nothing else takes one",
    "judgment_replaced_once": "that judgment is replaced already; replace the newer one",
    "judgment_replaces_fkey": "there is no judgment with the number to replace",
    "judgment_reading_judgment_fkey": "there is no judgment with that number",
}

# What the store gets: its columns, each with the expression that gives it.
NEEDED = "CASE needed_action WHEN 'yes' THEN true WHEN 'no' THEN false END"
US = "(extract(epoch FROM {}) * 1000000)::bigint"
MIRROR = {
    "judgment": (
        {
            "judgment": "judgment::text", "about": "about::text", "cause": "cause::text", "real": '"real"::text',
            "needed_action": NEEDED, "happened": "happened::text",
            "notice_flaw": "notice_flaw::text", "on_rule": "on_rule::text", "rule": "rule::text", "replaces": "replaces::text", "judge_kind": "judge_kind::text",
            "span_from": US.format("span_from"), "span_to": US.format("span_to"),
            "judged_at": US.format("judged_at"),
        },
        "judgment",
    ),
    "judgment_episode": (
        {"judgment": "judgment::text", "episode": "episode::text", "judged_at": US.format("judged_at")},
        "judgment_episode JOIN judgment USING (judgment)",
    ),
    "judgment_reading": (
        {
            "judgment": "judgment::text", "reading": "reading::text", "real": '"real"::text',
            "happened": "happened::text", "notice_flaw": "notice_flaw::text", "needed_action": NEEDED,
            "on_rule": "nullif(on_rule::text, 'none')", "blind": "blind", "read_at": US.format("read_at"),
        },
        "judgment_reading",
    ),
}


class Refused(Exception):
    """Nothing was recorded, for the reason given."""


class Silent(Exception):
    """The store gave no answer, or an error."""


class Store:
    """The SQL interface of a GreptimeDB."""

    def __init__(self, url, database):
        self.url = f"{url.rstrip('/')}/v1/sql?" + urllib.parse.urlencode({"db": database})

    def ask(self, sql):
        body = urllib.parse.urlencode({"sql": sql}).encode()
        try:
            with urllib.request.urlopen(self.url, body, timeout=30) as reply:
                answer = json.load(reply)
        except urllib.error.HTTPError as error:
            raise Silent(f"the store answers with an error: {error.read().decode(errors='replace')[:300]}")
        except (OSError, ValueError) as error:
            raise Silent(f"the store does not answer: {error}")
        try:
            return answer["output"][0].get("records", {}).get("rows", [])
        except (KeyError, IndexError, TypeError, AttributeError):
            raise Silent(f"the store answers with an error: {json.dumps(answer)[:300]}")

    def episodes(self, condition="true"):
        columns = ["episode", "rule", "host", "subject", "severity", "ended_why", "fired_at"]
        rows = self.ask(f'SELECT {", ".join(columns)} FROM "episode" WHERE {condition} ORDER BY fired_at, episode')
        return [dict(zip(columns, row)) for row in rows]


def literal(value):
    if value is None:
        return "NULL"
    if isinstance(value, bool):
        return str(value).lower()
    if isinstance(value, int):
        return str(value)
    return "'" + value.replace("'", "''") + "'"


def call(truth, entry):
    """Adds one record through the database's function and returns its numbers."""
    try:
        return truth.execute("SELECT add_record(%s) AS numbers", [Jsonb(entry)]).fetchone()["numbers"]
    except psycopg.Error as error:
        diag = error.diag
        if diag.message_primary is None:
            raise
        if diag.constraint_name in REFUSALS:
            raise Refused(REFUSALS[diag.constraint_name])
        if isinstance(error, psycopg.errors.NotNullViolation):
            raise Refused(f"{diag.column_name} is missing")
        raise Refused(diag.message_primary)


def utc(us):
    return datetime.datetime.fromtimestamp(us // 1000000, datetime.UTC).strftime("%Y-%m-%dT%H:%M:%SZ")


def printable(text):
    return "".join(c if c.isprintable() else "?" for c in text)


def counted(number, noun):
    return f"{number} {noun}" + ("" if number == 1 else "s")


def named_episodes(store, numbers):
    numbers = list(dict.fromkeys(numbers))
    found = store.episodes(f"episode IN ({', '.join(map(literal, numbers))})")
    missing = sorted(set(numbers) - {e["episode"] for e in found})
    if missing:
        raise Refused(f"the store has no episode {', '.join(missing)}")
    return found


def chosen_episodes(store, args):
    """The episodes that the arguments name, each found in the store."""
    if args.episode:
        return named_episodes(store, args.episode)
    start, stop = (round(t.timestamp() * 1000000) for t in (args.start, args.stop))
    found = store.episodes(
        f"rule = {literal(args.rule)} AND fired_at >= {start}::TIMESTAMP(6) AND fired_at < {stop}::TIMESTAMP(6)"
    )
    if not found:
        raise Refused(f"no episodes: {args.rule} did not fire from {args.start.isoformat()} up to {args.stop.isoformat()}")
    return found


def common_rule(episodes, given):
    """The one rule that all the episodes belong to."""
    rules = {}
    for episode in episodes:
        rules.setdefault(episode["rule"], []).append(episode["episode"])
    if len(rules) > 1:
        each = "".join(f"\n  {rule}: --episode {' '.join(numbers)}" for rule, numbers in rules.items())
        raise Refused(f"the episodes belong to {len(rules)} rules; add one judgment for each, with the same cause if it is one:{each}")
    rule = next(iter(rules))
    if given not in (None, rule):
        raise Refused(f"the episodes belong to {rule}, not to {given}")
    return rule


def answers(args, store):
    """What a judgment and a reading both say about the notices."""
    if args.repeats:
        named_episodes(store, [args.repeats])
    return {
        "real": args.real, "needed_action": args.needed_action,
        "notice_flaw": args.notice_flaw, "repeats": args.repeats, "on_rule": args.on_rule,
    }


def judgment_part(args, store):
    """What one judgment has of its own beside the others of its cause."""
    part = answers(args, store) | {
        "rule": args.rule, "keep_reason": args.why, "rule_link": args.link, "merge_into": args.into,
        "replaces": args.replaces,
    }
    if args.unreported:
        return part | {
            "about": "unreported", "what": args.unreported, "wanted": args.wanted,
            "span_from": args.start.isoformat(), "span_to": args.stop.isoformat(),
        }
    episodes = chosen_episodes(store, args)
    return part | {
        "about": "episodes", "episodes": [e["episode"] for e in episodes],
        "rule": common_rule(episodes, args.rule),
    }


def add(args, truth, store):
    shared = args.parts[0]
    parts = [judgment_part(part, store) for part in args.parts]
    numbers = call(truth, {
        "record": "judgment", "cause_text": shared.cause, "happened": shared.happened, "done": shared.done,
        "judge": shared.judge, "judge_kind": shared.judge_kind, "parts": parts,
    })
    for number, part in zip(numbers, parts):
        if part["about"] == "episodes":
            print(f"judgment {number}: {part['rule']}, {counted(len(part['episodes']), 'episode')}")
        else:
            print(f"judgment {number}: an incident that no rule reported")
    replaced = [part["replaces"] for part in parts if part["replaces"] is not None]
    left = truth.execute(
        """SELECT count(*) AS n FROM judgment_episode
           WHERE judgment = ANY (%s) AND episode NOT IN (SELECT episode FROM judged_episode)""",
        [replaced],
    ).fetchone()["n"]
    if left:
        print(f"open again: {counted(left, 'episode')} of what was replaced")


def read(args, truth, store):
    [number] = call(truth, answers(args, store) | {
        "record": "reading", "judgment": args.judgment, "happened": args.happened,
        "reason": args.reason, "reader": args.reader, "blind": args.blind == "yes",
    })
    print(f"reading {number} of judgment {args.judgment}")


def mirror(args, truth, store):
    """Writes every row under its own key and time, so a second run replaces each row by itself."""
    copy = Store(args.store, args.copy_database or args.store_database)
    with truth.transaction():
        truth.execute("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY")
        tables = {}
        for name, (columns, source) in MIRROR.items():
            chosen = ", ".join(f'{sql} AS "{column}"' for column, sql in columns.items())
            tables[name] = truth.execute(f"SELECT {chosen} FROM {source}").fetchall()
    for name, rows in tables.items():
        names = ", ".join(f'"{column}"' for column in MIRROR[name][0])
        for at in range(0, len(rows), 500):
            values = ", ".join("(" + ", ".join(map(literal, row.values())) + ")" for row in rows[at:at + 500])
            copy.ask(f'INSERT INTO "{name}" ({names}) VALUES {values}')
    for name, rows in tables.items():
        names = ", ".join(f'"{column}"' for column in MIRROR[name][0])
        held = {tuple(row) for row in copy.ask(f'SELECT {names} FROM "{name}"')}
        ours = {tuple(row.values()) for row in rows}
        if held != ours:
            raise Silent(
                f"the store's table {name} differs from the PostgreSQL database: {len(ours - held)} rows are missing "
                f"and {len(held - ours)} rows exist only in the store"
            )
    print(", ".join(f"{name} {len(rows)}" for name, rows in tables.items()))


def episode_line(e):
    words = [
        utc(e["fired_at"]), e["episode"], e["host"] or "-", e["severity"] or "-",
        e["ended_why"] or "not_ended", e["subject"] or "",
    ]
    return printable("  ".join(words)).rstrip()


def show_open(args, truth, store):
    condition = "true" if args.rule is None else f"rule = {literal(args.rule)}"
    episodes = store.episodes(condition)
    judged = {row["episode"] for row in truth.execute("SELECT episode::text FROM judged_episode")}
    left = [e for e in episodes if e["episode"] not in judged]
    print(f"{len(episodes) - len(left)} judged, {len(left)} open")
    rules = {}
    for episode in left:
        rules.setdefault(episode["rule"], []).append(episode)
    for rule, group in rules.items():
        print(f"\n{printable(rule)}: {len(group)} open")
        for e in group:
            print(f"  {episode_line(e)}")


def said(row):
    flaw = row["notice_flaw"] + (f" {row['repeats']}" if row["repeats"] else "")
    return f"real {row['real']}, needed action {row['needed_action']}, happened {row['happened']}, flaw {flaw}, rule {row['on_rule'] or '-'}"


def show_blind(j, truth, store):
    """What a second reader needs to judge the same, and nothing that the first one answered."""
    if j["about"] == "unreported":
        print(f"judgment {j['judgment']}: {j['what']}, {j['span_from']} to {j['span_to']}")
        return
    numbers = [row["episode"] for row in truth.execute(
        "SELECT episode::text FROM judgment_episode WHERE judgment = %s", [j["judgment"]])]
    print(f"judgment {j['judgment']}: {j['rule']}, {counted(len(numbers), 'episode')}")
    for e in named_episodes(store, numbers):
        print(f"  {episode_line(e)}")


def show(args, truth, store):
    if not args.judgment:
        for j in truth.execute(
            """SELECT j.*, (SELECT count(*) FROM judgment_episode e WHERE e.judgment = j.judgment) AS episodes
               FROM judgment j WHERE NOT EXISTS (SELECT FROM judgment r WHERE r.replaces = j.judgment)
               ORDER BY judgment"""
        ):
            about = f"{j['rule']}, {counted(j['episodes'], 'episode')}" if j["about"] == "episodes" else j["what"]
            print(f"{j['judgment']}  cause {j['cause']}, {about}: {said(j)}")
        return
    for number in args.judgment:
        j = truth.execute(
            """SELECT *, (SELECT judgment FROM judgment r WHERE r.replaces = j.judgment) AS replaced_by
               FROM judgment j WHERE judgment = %s""",
            [number],
        ).fetchone()
        if j is None:
            raise Refused(f"there is no judgment {number}")
        if args.blind:
            show_blind(j, truth, store)
            continue
        for name, value in j.items():
            if value is not None:
                print(f"{name}: {value}")
        for e in truth.execute(
            "SELECT episode::text FROM judgment_episode WHERE judgment = %s ORDER BY episode", [number]
        ):
            print(f"episode: {e['episode']}")
        for r in truth.execute("SELECT * FROM judgment_reading WHERE judgment = %s ORDER BY reading", [number]):
            print(f"reading {r['reading']} by {r['reader']}, {r['account']}, {r['read_at']}, {'blind' if r['blind'] else 'not blind'}: {said(r)}: {r['reason']}")
        print()


def line(text):
    if not text.strip():
        raise argparse.ArgumentTypeError("the text is empty")
    if any(unicodedata.category(c) in ("Cc", "Cs", "Zl", "Zp") for c in text):
        raise argparse.ArgumentTypeError("the text has a line break or another control character")
    return text


def episode_number(text):
    if len(text) != 16 or set(text) - set("0123456789abcdef"):
        raise argparse.ArgumentTypeError(f"{text!r} is no episode's number, 16 digits of 0-9 and a-f")
    return text


def moment(text):
    try:
        time = datetime.datetime.fromisoformat(text)
    except ValueError:
        raise argparse.ArgumentTypeError(f"{text!r} is no time such as 2030-01-31T08:00:00Z")
    if time.tzinfo is None:
        raise argparse.ArgumentTypeError(f"{text!r} does not say its zone; add Z for UTC, or an offset")
    return time


def take_answers(command):
    """The options that a judgment and a second reading share."""
    command.add_argument(
        "--real", required=True, choices=ANSWER,
        help="yes: what the notice says was true in the world, also when it came late or the event was planned; "
        "cannot_tell needs its reason like any other answer",
    )
    command.add_argument(
        "--needed-action", required=True, choices=ANSWER,
        help="yes: somebody had to do something that this notice was the first to tell, "
        "and that was not already known and waiting for a person; there is no default",
    )
    command.add_argument(
        "--happened", required=True, choices=HAPPENED,
        help="what happened in the world; not_found instead of a guess, and nothing never with --real yes",
    )
    command.add_argument(
        "--notice-flaw", required=True, choices=NOTICE_FLAW, help="what was wrong with the notice itself",
    )
    command.add_argument(
        "--repeats", type=episode_number, metavar="NUMBER",
        help="with the flaw repeats: the episode that said the same before",
    )


def parser():
    top = argparse.ArgumentParser(
        prog="alert-judgment", description="Record whether an alert was real, needed action, and what becomes of its rule."
    )
    top.add_argument(
        "--truth", default=os.environ.get("ALERT_JUDGMENT_TRUTH"), metavar="CONNINFO",
        help="the PostgreSQL database of the judgments (ALERT_JUDGMENT_TRUTH)",
    )
    top.add_argument(
        "--store", default=os.environ.get("ALERT_JUDGMENT_STORE"), metavar="URL",
        help="the GreptimeDB with the episodes (ALERT_JUDGMENT_STORE)",
    )
    top.add_argument("--store-database", default="devloop", metavar="NAME", help="its database (default: devloop)")
    commands = top.add_subparsers(dest="command", required=True)

    a = commands.add_parser(
        "add", allow_abbrev=False, help="record one judgment of one cause",
        description="Record one judgment of one cause: of episodes by number (--episode), of all episodes of a rule "
        "that fired in a span (--rule, --from, --to), or of an incident that no rule reported (--unreported, --from, --to).",
    )
    a.add_argument("--episode", nargs="+", action="extend", type=episode_number, metavar="NUMBER")
    a.add_argument("--unreported", type=line, metavar="WHAT", help="what happened, in a sentence")
    a.add_argument("--from", dest="start", type=moment, metavar="TIME", help="the span's beginning, with its zone")
    a.add_argument("--to", dest="stop", type=moment, metavar="TIME", help="its end, itself not in the span")
    a.add_argument("--wanted", type=line, metavar="RULE", help="the rule that would have reported the incident")
    a.add_argument("--rule", type=line, help="the rule whose episodes are meant, or that an unreported incident concerns")
    a.add_argument("--on-rule", choices=ON_RULE, help="what becomes of the rule; needed wherever a rule is concerned")
    take_answers(a)
    a.add_argument("--cause", required=True, type=line, help="what made it fire, in a sentence; that it ended is no cause")
    a.add_argument("--done", type=line, help="what was done, in a sentence")
    a.add_argument("--why", type=line, metavar="REASON", help="with keep: why the rule stays as it is")
    a.add_argument("--link", type=line, help="with change or remove: the commit, pull request or issue")
    a.add_argument("--into", type=line, metavar="RULE", help="with merge: the rule that takes over")
    a.add_argument("--judge", required=True, type=line, metavar="SESSION", help="the session that judges")
    a.add_argument("--judge-kind", required=True, choices=JUDGE_KIND)
    a.add_argument("--replaces", type=int, metavar="JUDGMENT", help="number of the earlier judgment that this one replaces")
    a.set_defaults(run=add)

    c = commands.add_parser(
        "add-cause", help="record one cause that made several rules fire, all of its judgments or none",
        formatter_class=argparse.RawDescriptionHelpFormatter, description=CAUSE_HELP,
    )
    c.add_argument("file", metavar="FILE", help="a JSON file, or - for standard input")
    c.add_argument("--judge", required=True, type=line, metavar="SESSION", help="the session that judges")
    c.add_argument("--judge-kind", required=True, choices=JUDGE_KIND)
    c.set_defaults(run=add, one=a)

    r = commands.add_parser("read", help="record a second reading with its own answers, by another session than the judge")
    r.add_argument("judgment", type=int)
    take_answers(r)
    r.add_argument("--on-rule", required=True, choices=READING_ON_RULE, help="what the rule should become; none: nothing to say of a rule")
    r.add_argument("--reason", required=True, type=line, help="why, in a sentence; that the alert ended is no reason")
    r.add_argument("--reader", required=True, type=line, metavar="SESSION")
    r.add_argument(
        "--blind", required=True, choices=["yes", "no"],
        help="yes: the pair was given without either reader knowing the other's answer or a hint of it; there is no default",
    )
    r.set_defaults(run=read)

    o = commands.add_parser("open", help="list the episodes without a judgment, by rule, oldest first")
    o.add_argument("--rule", type=line, help="only this rule, in the counts too")
    o.set_defaults(run=show_open)

    s = commands.add_parser("show", help="print judgments in full, or one line for each that has not been replaced")
    s.add_argument("judgment", type=int, nargs="*")
    s.add_argument("--blind", action="store_true", help="only the episodes, for a second reader, without the first one's answers")
    s.set_defaults(run=show)

    m = commands.add_parser("mirror", help="copy every judgment to the store, without sentences and names")
    m.add_argument(
        "--copy-database", default=os.environ.get("ALERT_JUDGMENT_COPY_DATABASE"), metavar="NAME",
        help="the store's database that takes the copy (ALERT_JUDGMENT_COPY_DATABASE; default: the one with the episodes)",
    )
    m.set_defaults(run=mirror)
    return top


def check_selection(top, args):
    span = args.start is not None and args.stop is not None
    if args.episode and args.unreported:
        top.error("--episode and --unreported exclude each other")
    if args.episode and (args.start or args.stop):
        top.error("--episode names the episodes; --from and --to go with --rule or --unreported")
    if args.wanted and not args.unreported:
        top.error("--wanted goes with --unreported")
    if args.unreported and not span:
        top.error("--unreported needs --from and --to")
    if not args.episode and not args.unreported and not (args.rule and span):
        top.error("no episodes: give --episode, or --rule with --from and --to, or --unreported")
    if span and args.start >= args.stop:
        top.error("--from must lie before --to")


def parts_of_file(top, args):
    """Each rule of the file, read as the options of `add` that its fields are."""
    try:
        with sys.stdin if args.file == "-" else open(args.file, encoding="utf-8") as file:
            cause = json.load(file)
    except (OSError, ValueError) as error:
        top.error(f"{args.file}: {error}")
    if not isinstance(cause, dict) or not isinstance(cause.get("rules"), list) or not cause["rules"]:
        top.error(f"{args.file}: an object with the list \"rules\" is needed; `add-cause --help` has an example")
    shared = {name: value for name, value in cause.items() if name != "rules"}
    parts = []
    for place, rule in [("the cause", shared)] + [(f"rule {n}", r) for n, r in enumerate(cause["rules"], 1)]:
        known = CAUSE_FIELDS if place == "the cause" else RULE_FIELDS
        if not isinstance(rule, dict) or set(rule) - known:
            top.error(f"{args.file}, {place}: only these fields are known: {', '.join(sorted(known))}")
        if place == "the cause":
            continue
        words = [f"--judge={args.judge}", f"--judge-kind={args.judge_kind}"]
        for name, value in (shared | rule).items():
            option = "episode" if name == "episodes" else name.replace("_", "-")
            words += [f"--{option}={v}" for v in (value if name == "episodes" and isinstance(value, list) else [value])]
        try:
            part = args.one.parse_args(words)
            check_selection(args.one, part)
        except SystemExit:
            print(f"alert-judgment: that was {place} of {args.file}; nothing recorded", file=sys.stderr)
            raise
        parts.append(part)
    return parts


def main(argv=None):
    top = parser()
    args = top.parse_args(argv)
    if not args.truth or not args.store:
        top.error("name the database and the store: --truth and --store, or ALERT_JUDGMENT_TRUTH and ALERT_JUDGMENT_STORE")
    if args.command == "show" and args.blind and not args.judgment:
        top.error("show --blind needs the number of a judgment")
    if args.command == "add":
        check_selection(top, args)
        args.parts = [args]
    if args.command == "add-cause":
        args.parts = parts_of_file(top, args)
    try:
        with psycopg.connect(args.truth, autocommit=True, row_factory=dict_row) as truth:
            args.run(args, truth, Store(args.store, args.store_database))
    except Refused as error:
        print(f"alert-judgment: refused: {error}", file=sys.stderr)
        return 1
    except Silent as error:
        nothing = "nothing recorded: " if args.run is add else ""
        print(f"alert-judgment: {nothing}{error}", file=sys.stderr)
        return 1
    except psycopg.Error as error:
        print(f"alert-judgment: the database of the judgments: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except BrokenPipeError:
        os.dup2(os.open(os.devnull, os.O_WRONLY), sys.stdout.fileno())
        sys.exit(0)
