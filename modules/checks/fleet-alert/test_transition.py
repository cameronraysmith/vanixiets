"""Property test: transition.jq equals model.py.

Hypothesis generates timelines of runs. Each run has the time step, the
databases whose queries failed (storeErrors, over fleet and devloop) and the
hosts reporting system_memory_usage_bytes. It also has each rule's firing hosts,
the firing units of a rule that has up to eight at once, and the index of the
first post that fails. The posts before that one succeed. That one is refused for
itself and the later ones succeed too, or it and the rest are not tried. One jq process folds each whole timeline through transition and
mark_posted, and the model does the same. Posts, events and state must be equal
at every run.

Further properties are written from the timeline alone and hold both. A RESOLVED
is posted only once an instance has been absent and unfrozen for 5 min. A devloop
failure leaves fleet's posts unchanged. Each failing database has one
StoreQueryFailing. The test is derandomized, with no example database and no
deadline, so it is a pure function of its source and cannot flake the merge
queue.

FLEET_ALERT_JQ_LIB names a directory holding transition.jq.
"""

import json
import os
import subprocess
import sys

from hypothesis import HealthCheck, given, settings
from hypothesis import strategies as st

import model

JQ_LIB = os.environ["FLEET_ALERT_JQ_LIB"]
HOSTS = ["magnetite", "stibnite"]
UNITS = [f"u{n}" for n in range(8)]
T0 = 1793102400


DATABASES = ["fleet", "devloop"]


def rule(alert, seconds, severity, database="fleet"):
    return {
        "alert": alert,
        "database": database,
        "expr": alert.lower(),
        "for": seconds,
        "severity": severity,
        "annotations": {"summary": alert},
        "presence": [],
        "attribution": [],
    }


# Crit, Warn, Info and Told on fleet, Told an info rule with a text for its
# end, Dev on devloop; StoreQueryFailing has no
# database of its own, as in rules.nix. Quiet and Calm are for agents. Disk may
# go on with another condition than it begins with, and fire early. Burst's instances name a unit, and one
# or two hosts.
RULES = [
    rule("Crit", 0, "critical"),
    rule("Warn", 120, "warning"),
    rule("Info", 0, "info"),
    {**rule("Told", 0, "info"), "annotations": {"summary": "Told", "resolved": "over"}},
    rule("Dev", 60, "critical", "devloop"),
    rule("Burst", 0, "warning"),
    {**rule("Quiet", 60, "warning"), "audience": "agents", "tellPersonAfter": 7200},
    {**rule("Calm", 0, "info"), "audience": "agents", "tellPersonAfter": 86400},
    {**rule("Disk", 1200, "critical"), "once": True},
    {
        "alert": "StoreQueryFailing",
        "for": 180,
        "severity": "critical",
        "annotations": {"summary": "store"},
        "presence": [],
        "attribution": [],
    },
]
RULE_NAMES = ["Crit", "Warn", "Info", "Told", "Dev", "Quiet", "Calm", "Disk"]
FLEET_RULE_NAMES = ["Crit", "Warn", "Info", "Told", "Quiet", "Calm", "Disk"]
RULE_DATABASE = {r["alert"]: r["database"] for r in RULES if "database" in r}

DRIVER = r"""
include "transition";
. as $timeline
| reduce $timeline.steps[] as $s ({state: null, posts: [], events: []};
    (.state | transition($s.observations; $s.now; $timeline.rules)) as $r
    | .posts += [$r.posts | map({title, priority, kind: .key.kind, ids: .key.ids})]
    | .events += [$r.events]
    | .state = (reduce ($r.posts | to_entries[]) as $p ($r.state;
                if $s.failAt == null or $p.key < $s.failAt or ($s.refuses and $p.key > $s.failAt) then
                  .told += told_events($p.value) | mark_posted($p.value)
                elif $s.refuses and $p.key == $s.failAt then mark_refused($p.value)
                else . end))
    | .events[-1] += (.state.told // []) | del(.state.told))
"""

INSTANCE_FIELDS = (
    "alert",
    "labels",
    "phase",
    "severity",
    "for",
    "activeSince",
    "lastSeen",
    "absenceFrom",
    "firingPostedAt",
    "lastPostedAt",
    "firedAt",
    "toldPersonAt",
    "resolvedAt",
    "recorded",
    "audience",
    "tellPersonAfter",
    "tellNow",
    "often",
    "once",
    "refused",
)


def project(state):
    state = model.normalize(state)
    return {
        "instances": {
            iid: {field: instance.get(field) for field in INSTANCE_FIELDS}
            for iid, instance in state["instances"].items()
        },
        "ended": state["ended"],
        "begun": state["begun"],
        "storeOut": state["storeOut"],
        "hosts": state["hosts"],
        "firings": state["firings"],
        "budgetPostedAt": state["budgetPostedAt"],
        "lastRun": state["lastRun"],
    }


def build(steps):
    now = T0
    built = []
    known = []
    for step in steps:
        now += step["dt"]
        # What alert_event shows: each condition of Quiet some run saw before.
        shown = [{"rule": "Quiet", "instance": f"host_name={host}", "ts": at} for at, host in known]
        known += [(now, host) for host in step["results"]["Quiet"]]
        built.append(
            {
                "now": now,
                "failAt": step["failAt"],
                "refuses": step["refuses"],
                "observations": {
                    "storeErrors": step["storeErrors"],
                    "reporting": step["reporting"],
                    "presence": {},
                    "results": {
                        alert: [{"labels": {"host_name": host}, "value": "1"} for host in hosts]
                        for alert, hosts in step["results"].items()
                    }
                    | {
                        "Burst": [
                            {"labels": {"host_name": HOSTS[n % step["spread"]], "unit": UNITS[n]}, "value": "1"}
                            for n in step["burst"]
                        ]
                    },
                    "tellNow": {"Quiet": [{"__name__": "x", "host_name": host} for host in step["tellNow"]]},
                    "goesOn": {"Disk": [{"labels": {"host_name": host}, "value": "2"} for host in step["goesOn"]]},
                    "fireNow": {"Disk": [{"labels": {"host_name": host}, "value": str(now - step["ago"])} for host in step["fireNow"]]},
                    "recorded": shown if step["recorded"] else None,
                    "failedLog": [],
                },
            }
        )
    return {"rules": RULES, "steps": built}


def run_jq(timeline):
    done = subprocess.run(
        ["jq", "-c", "-L", JQ_LIB, DRIVER],
        input=json.dumps(timeline),
        capture_output=True,
        text=True,
        check=True,
    )
    result = json.loads(done.stdout)
    return {"posts": result["posts"], "events": result["events"], "state": project(result["state"])}


def run_model(timeline):
    state = None
    posts = []
    events = []
    for step in timeline["steps"]:
        state, planned, happened = model.transition(state, step["observations"], step["now"], timeline["rules"])
        events.append(happened)
        posts.append(
            [
                {"title": p["title"], "priority": p["priority"], "kind": p["key"]["kind"], "ids": p["key"]["ids"]}
                for p in planned
            ]
        )
        for at, post in enumerate(planned):
            if step["failAt"] is None or at < step["failAt"] or (step.get("refuses") and at > step["failAt"]):
                events[-1] = events[-1] + model.told_events(state, post)
                state = model.mark_posted(state, post)
            elif step.get("refuses") and at == step["failAt"]:
                state = model.mark_refused(state, post)
    return {"posts": posts, "events": events, "state": project(state)}


step_strategy = st.fixed_dictionaries(
    {
        "dt": st.sampled_from([60, 60, 60, 120, 300, 900, 3600, 86400]),
        "storeErrors": st.sampled_from([[], [], [], [], ["devloop"], ["fleet"], ["devloop", "fleet"]]),
        "reporting": st.sampled_from([HOSTS, HOSTS, HOSTS, ["magnetite"], ["stibnite"], []]),
        "results": st.fixed_dictionaries(
            {name: st.lists(st.sampled_from(HOSTS), unique=True) for name in RULE_NAMES}
        ),
        "burst": st.one_of(st.just([]), st.lists(st.integers(0, 7), unique=True), st.just(list(range(8)))),
        "spread": st.sampled_from([1, 1, 2]),
        "tellNow": st.sampled_from([[], [], [], ["magnetite"], HOSTS]),
        "recorded": st.sampled_from([True, True, False]),
        "goesOn": st.sampled_from([HOSTS, HOSTS, [], ["stibnite"]]),
        "fireNow": st.sampled_from([[], [], [], HOSTS]),
        "ago": st.sampled_from([0, 300, 360, 7200]),
        "failAt": st.one_of(st.none(), st.integers(min_value=0, max_value=3)),
        "refuses": st.booleans(),
    }
)


@settings(
    derandomize=True,
    database=None,
    deadline=None,
    max_examples=200,
    print_blob=False,
    suppress_health_check=[HealthCheck.too_slow, HealthCheck.data_too_large],
)
@given(st.lists(step_strategy, min_size=1, max_size=40))
def test_transition_matches_model(steps):
    timeline = build(steps)
    expected = run_model(timeline)
    actual = run_jq(timeline)
    for index, (want, got) in enumerate(zip(expected["posts"], actual["posts"])):
        assert want == got, f"run {index}: model posts {want}, transition.jq posts {got}"
    for index, (want, got) in enumerate(zip(expected["events"], actual["events"])):
        assert want == got, f"run {index}: model events {want}, transition.jq events {got}"
    assert expected["state"] == actual["state"], (
        f"final state differs:\nmodel {json.dumps(expected['state'], sort_keys=True)}\n"
        f"jq    {json.dumps(actual['state'], sort_keys=True)}"
    )


def without_expr(timeline):
    """The same timeline with every non-internal rule's `expr` removed."""
    rules = [{k: v for k, v in r.items() if k != "expr"} for r in timeline["rules"]]
    return {"rules": rules, "steps": timeline["steps"]}


# A rule with no `expr` whose alert has a results entry (the dead-man's
# AlertEvaluatorSilent) is evaluated exactly as the same rule with an `expr`:
# the generated results always hold an entry for each of RULE_NAMES.
@settings(
    derandomize=True,
    database=None,
    deadline=None,
    max_examples=100,
    print_blob=False,
    suppress_health_check=[HealthCheck.too_slow, HealthCheck.data_too_large],
)
@given(st.lists(step_strategy, min_size=1, max_size=40))
def test_rule_without_expr_matches_rule_with_expr(steps):
    timeline = build(steps)
    stripped = without_expr(timeline)
    assert run_jq(stripped) == run_jq(timeline), "transition.jq: a rule without expr differs from its expr twin"
    assert run_model(stripped) == run_model(timeline), "model: a rule without expr differs from its expr twin"


# A rule with no `expr` and no results entry produces nothing, and results
# entries named StoreQueryFailing or RuleSignalMissing are never read.
def test_rule_without_expr_or_results_is_silent():
    silent = {k: v for k, v in rule("Silent", 0, "critical").items() if k != "expr"}
    missing = {
        "alert": "RuleSignalMissing",
        "for": 0,
        "severity": "warning",
        "annotations": {"summary": "missing"},
        "presence": [],
        "attribution": [],
    }
    series = [{"labels": {"host_name": "magnetite"}, "value": "1"}]
    steps = []
    for n, results in enumerate(
        [{}, {"Other": series}, {"StoreQueryFailing": series, "RuleSignalMissing": series}, {}] * 2
    ):
        steps.append(
            {
                "now": T0 + 300 * (n + 1),
                "failAt": None,
                "observations": {
                    "storeErrors": [],
                    "reporting": HOSTS,
                    "presence": {},
                    "results": results,
                    "failedLog": [],
                },
            }
        )
    timeline = {"rules": [silent, model.rule_named(RULES, "StoreQueryFailing"), missing], "steps": steps}
    for name, got in (("transition.jq", run_jq(timeline)), ("model", run_model(timeline))):
        assert all(posts == [] for posts in got["posts"]), f"{name}: posts {got['posts']}"
        assert got["state"]["instances"] == {}, f"{name}: instances {got['state']['instances']}"


def unobserved_resolves(timeline, posts):
    """The RESOLVED posts not preceded by RESOLVE_AFTER seconds of observed absence.

    Written from the timeline alone (design D11, D15; review F7): an instance
    is frozen on a run when its rule's database is in storeErrors or its host
    does not report (StoreQueryFailing never), seen when unfrozen and in the
    results, and absent otherwise; StoreQueryFailing for a database is seen
    exactly when that database failed.
    Absence counts from the run it was last seen on or, after a freeze, from
    the first unfrozen run; a RESOLVED is due once that count reaches
    RESOLVE_AFTER, and stays due, across later freezes, until it is seen.
    """
    candidates = {
        model.instance_id("StoreQueryFailing", {"database": database}): ("StoreQueryFailing", None, database)
        for database in DATABASES
    }
    for alert in RULE_NAMES:
        for host in HOSTS:
            candidates[model.instance_id(alert, {"host_name": host})] = (alert, host, RULE_DATABASE[alert])
    since = dict.fromkeys(candidates)
    due = dict.fromkeys(candidates, False)
    found = []
    for index, (step, planned) in enumerate(zip(timeline["steps"], posts)):
        observations, now = step["observations"], step["now"]
        errors = observations["storeErrors"]
        for iid, (alert, host, database) in candidates.items():
            if alert == "StoreQueryFailing":
                frozen, seen = False, database in errors
            else:
                frozen = database in errors or host not in observations["reporting"]
                seen = not frozen and host in [
                    s["labels"]["host_name"] for s in observations["results"][alert]
                ]
            if frozen:
                since[iid] = None
            elif seen:
                since[iid], due[iid] = now, False
            else:
                if since[iid] is None:
                    since[iid] = now
                if now - since[iid] >= model.RESOLVE_AFTER:
                    due[iid] = True
        found += [
            f"run {index}: {post['title']}" for post in planned if post["kind"] == "resolved" and not all(due.get(iid, True) for iid in post["ids"])
        ]
    return found


# Frozen time is not absence: a RESOLVED is posted only after RESOLVE_AFTER
# seconds of absence observed while neither the store nor the instance's
# host is frozen, in transition.jq and in the model alike.
@settings(
    derandomize=True,
    database=None,
    deadline=None,
    max_examples=200,
    print_blob=False,
    suppress_health_check=[HealthCheck.too_slow, HealthCheck.data_too_large],
)
@given(st.lists(step_strategy, min_size=1, max_size=40))
def test_resolve_follows_unfrozen_absence(steps):
    timeline = build(steps)
    found = {
        name: unobserved_resolves(timeline, run(timeline)["posts"])
        for name, run in (("transition.jq", run_jq), ("model", run_model))
    }
    assert not any(found.values()), "RESOLVED before 5 min of unfrozen absence: " + "; ".join(
        f"{name}: {', '.join(runs)}" for name, runs in found.items() if runs
    )


def every_post_succeeds(timeline):
    """The timeline with no failed post, so removing one database's posts cannot shift another's."""
    return {"rules": timeline["rules"], "steps": [dict(step, failAt=None) for step in timeline["steps"]]}


def without_devloop_failures(timeline):
    """The same timeline with devloop removed from every run's storeErrors."""
    steps = []
    for step in timeline["steps"]:
        errors = [database for database in step["observations"]["storeErrors"] if database != "devloop"]
        steps.append(dict(step, observations=dict(step["observations"], storeErrors=errors)))
    return {"rules": timeline["rules"], "steps": steps}


def on_fleet(post):
    alert, entries = json.loads(post["ids"][0])
    return alert in FLEET_RULE_NAMES or (
        alert == "StoreQueryFailing" and entries == [{"key": "database", "value": "fleet"}]
    )


def fleet_posts(result):
    return [[post for post in run if post["kind"] != "budget" and on_fleet(post)] for run in result["posts"]]


# A devloop failure leaves every fleet instance as it is without it (review
# F7): fleet's posts, StoreQueryFailing for fleet among them, are those of
# the same timeline with devloop removed from every run's storeErrors.
@settings(
    derandomize=True,
    database=None,
    deadline=None,
    max_examples=200,
    print_blob=False,
    suppress_health_check=[HealthCheck.too_slow, HealthCheck.data_too_large],
)
@given(st.lists(step_strategy, min_size=1, max_size=40))
def test_failure_freezes_only_its_database(steps):
    timeline = every_post_succeeds(build(steps))
    twin = without_devloop_failures(timeline)
    for name, run in (("transition.jq", run_jq), ("model", run_model)):
        assert fleet_posts(run(timeline)) == fleet_posts(run(twin)), f"{name}: a devloop failure changed fleet's posts"


# StoreQueryFailing is one instance per failing database, labelled with it,
# and its title names that database.
@settings(
    derandomize=True,
    database=None,
    deadline=None,
    max_examples=200,
    print_blob=False,
    suppress_health_check=[HealthCheck.too_slow, HealthCheck.data_too_large],
)
@given(st.lists(step_strategy, min_size=1, max_size=40))
def test_store_query_failing_is_keyed_by_database(steps):
    timeline = build(steps)
    allowed = {model.instance_id("StoreQueryFailing", {"database": database}) for database in DATABASES}
    for name, run in (("transition.jq", run_jq), ("model", run_model)):
        got = run(timeline)
        failing = [
            post
            for posts in got["posts"]
            for post in posts
            if post["kind"] != "budget" and json.loads(post["ids"][0])[0] == "StoreQueryFailing"
        ]
        ids = {iid for post in failing for iid in post["ids"]}
        ids |= {iid for iid, inst in got["state"]["instances"].items() if inst["alert"] == "StoreQueryFailing"}
        assert ids <= allowed, f"{name}: StoreQueryFailing instances {sorted(ids - allowed)}"
        titles = [
            post["title"]
            for post in failing
            if not post["title"].endswith(" StoreQueryFailing " + json.loads(post["ids"][0])[1][0]["value"])
        ]
        assert not titles, f"{name}: StoreQueryFailing titles without their database {titles}"


def single(rule_def, steps):
    """A timeline of one rule, each step (dt, firing hosts, reporting hosts, failAt)."""
    now = T0
    built = []
    for dt, firing, reporting, fail_at in steps:
        now += dt
        built.append(
            {
                "now": now,
                "failAt": fail_at,
                "observations": {
                    "storeErrors": [],
                    "reporting": reporting,
                    "presence": {},
                    "results": {rule_def["alert"]: [{"labels": {"host_name": h}, "value": "1"} for h in firing]},
                    "failedLog": [],
                },
            }
        )
    return {"rules": [rule_def], "steps": built}


def flat_events(result):
    return [(index, e["state"], e.get("fired_at")) for index, run in enumerate(result["events"]) for e in run]


def iso(offset):
    return model.iso(T0 + offset)


# The transitions that post nothing are recorded too: an info instance and a
# firing instance whose FIRING post never succeeded are deleted when they
# end, each with a `resolved` record; both records name when it fired. The
# first post that arrives adds `told`. A pending instance that ends records nothing, and a frozen run records nothing.
def test_events_cases():
    cases = {
        "info": (
            rule("Info", 0, "info"),
            [(60, ["magnetite"], HOSTS, None), (60, [], HOSTS, None), (300, [], HOSTS, None)],
            [(0, "fired", iso(60)), (0, "told", iso(60)), (2, "resolved", iso(60))],
        ),
        "never-posted": (
            rule("Crit", 0, "critical"),
            [(60, ["magnetite"], HOSTS, 0), (60, [], HOSTS, 0), (300, [], HOSTS, 0)],
            [(0, "fired", iso(60)), (2, "resolved", iso(60))],
        ),
        "pending": (
            rule("Warn", 600, "warning"),
            [(60, ["magnetite"], HOSTS, None), (60, [], HOSTS, None), (300, [], HOSTS, None)],
            [],
        ),
        "frozen": (
            rule("Crit", 0, "critical"),
            [(60, ["magnetite"], HOSTS, None), (600, [], ["stibnite"], None), (60, ["magnetite"], HOSTS, None)],
            [(0, "fired", iso(60)), (0, "told", iso(60))],
        ),
    }
    for name, (rule_def, steps, want) in cases.items():
        timeline = single(rule_def, steps)
        for runner, run in (("transition.jq", run_jq), ("model", run_model)):
            got = flat_events(run(timeline))
            assert got == want, f"{name}: {runner} events {got}, want {want}"


def test_episodes():
    """For whom an episode is, when a person is told of it, and what a return continues.

    Each case is a rule and its runs, (minute, does it hold, does its second
    query hold), with the posts and the records they must make. The store shows
    every beginning unless the case is named for it.
    """
    agents = {**rule("Quiet", 0, "warning"), "audience": "agents", "tellPersonAfter": 7200}
    plain = rule("Plain", 0, "warning")

    def every_ten(first, last, holds=True):
        return [(minute, holds, False) for minute in range(first, last + 1, 10)]

    disk = {**rule("Disk", 1200, "critical"), "once": True}
    low = {"Disk": [{"labels": {"host_name": "magnetite"}, "value": "0.83"}]}

    def flap(count):
        """The condition holds for a minute every 40 minutes, count times."""
        return [(40 * n + part, part == 0, False) for n in range(count) for part in (0, 6)]

    def told_after(text):
        return f"Quiet|{text}|host_name=magnetite|value 1"

    ended = "Quiet|host_name=magnetite"
    cases = {
        "young": (agents, every_ten(0, 110) + every_ten(111, 201, False), [], [(0, "fired", 0, None), (121, "resolved", 0, None)]),
        "two hours": (
            agents,
            every_ten(0, 240) + every_ten(250, 310, False),
            [(120, "firing", told_after("It has stood open for 2 h.")), (280, "resolved", ended)],
            [(0, "fired", 0, None), (120, "told", 0, 120), (250, "resolved", 0, 120)],
        ),
        "second query": (
            agents,
            [(0, True, False), (3, True, True), (4, True, False), (5, True, True)],
            [(3, "firing", told_after("It has stood open for 3 min."))],
            [(0, "fired", 0, None), (3, "told", 0, 3)],
        ),
        "second query at once": (
            agents,
            [(0, True, True), (1, True, True)],
            [(0, "firing", "Quiet|host_name=magnetite|value 1")],
            [(0, "fired", 0, None), (0, "told", 0, 0)],
        ),
        "return in time": (
            agents,
            [(0, True, False), (60, False, False), (90, True, False), (119, True, False), (120, True, False)],
            [(120, "firing", told_after("It has stood open for 2 h."))],
            [(0, "fired", 0, None), (60, "resolved", 0, None), (90, "fired", 0, None), (120, "told", 0, 120)],
        ),
        "return too late": (
            agents,
            [(0, True, False), (60, False, False), (91, True, False), (210, True, False), (211, True, False)],
            [(211, "firing", told_after("It has stood open for 2 h."))],
            [(0, "fired", 0, None), (60, "resolved", 0, None), (91, "fired", 91, None), (211, "told", 91, 211)],
        ),
        "return after it was told": (
            agents,
            [(0, True, True), (10, False, False), (40, True, True), (50, False, False), (79, False, False), (80, False, False)],
            [(0, "firing", "Quiet|host_name=magnetite|value 1"), (80, "resolved", ended)],
            [(0, "fired", 0, None), (0, "told", 0, 0), (10, "resolved", 0, 0), (40, "fired", 0, 0), (50, "resolved", 0, 0)],
        ),
        "not in the store": (
            agents,
            [(0, True, False), (14, True, False), (15, True, False), (16, True, False)],
            [(15, "firing", "The store answers but does not show these alerts, so the agents were not told of them:|Quiet magnetite: 1")],
            [(0, "fired", 0, None), (15, "told", 0, 15)],
        ),
        "store out": (
            agents,
            [(0, True, False), (5, True, False), (15, True, False), (16, True, False)],
            [(15, "firing", "The store has not answered since 8:05 AM ET, so the agents were not told of them:|Quiet magnetite: 1")],
            [(0, "fired", 0, None), (15, "told", 0, 15)],
        ),
        "store out and back": (
            agents,
            [(0, True, False), (5, True, False), (15, True, False), (16, True, False)],
            [(15, "firing", "The store did not answer from 8:05 AM ET to 8:15 AM ET, so the agents were not told of them:|Quiet magnetite: 1")],
            [(0, "fired", 0, None), (15, "told", 0, 15)],
        ),
        "six times": (
            {**agents, "tellPersonAfter": 86400}, flap(6), [],
            [(40 * n + part, state, 40 * n, None) for n in range(6) for part, state in ((0, "fired"), (6, "resolved"))],
        ),
        "seven times": (
            {**agents, "tellPersonAfter": 86400}, flap(7) + [(280, False, False)],
            [(240, "firing", told_after("It has begun 7 times since 8:00 AM ET.")), (280, "resolved", ended)],
            None,
        ),
        "disk filling": (
            disk,
            [(0, True, False), (10, "low", False), (20, "low", False), (1500, "low", False), (1510, False, False)],
            [(20, "firing", "Disk|host_name=magnetite|value 0.83"), (1510, "resolved", "Disk|host_name=magnetite")],
            None,
        ),
        "disk never above": (disk, [(0, "low", False), (30, "low", False)], [], []),
        "disk back in time": (disk, [(0, True, False), (10, False, False), (11, "low", False), (40, "low", False)], [], []),
        "disk clean-up failed": (
            disk,
            [(0, True, False), (3, "low", 2), (4, "low", False), (14, "low", 13)],
            [(3, "firing", "Disk|host_name=magnetite|value 0.83")],
            None,
        ),
        "disk clean-up failed long ago": (disk, [(0, True, -60), (3, "low", -60)], [], []),
        "for a person": (
            plain,
            [(0, True, False), (10, False, False), (40, True, False)],
            [(0, "firing", "Plain|host_name=magnetite|value 1"), (10, "resolved", "Plain|host_name=magnetite"), (40, "firing", "Plain|host_name=magnetite|value 1")],
            [(0, "fired", 0, None), (0, "told", 0, 0), (10, "resolved", 0, 0), (40, "fired", 0, 0)],
        ),
    }
    program = r"""
include "transition";
. as $timeline
| reduce $timeline.steps[] as $s ({state: null, posts: [], events: []};
    (.state | transition($s.observations; $s.now; $timeline.rules)) as $r
    | .posts += [$r.posts[] | [$s.now, .key.kind, (.message | gsub("\n"; "|"))]]
    | .events += $r.events
    | reduce $r.posts[] as $p (.state = $r.state; .events += (.state | told_events($p)) | .state |= mark_posted($p)))
| {posts, events}
"""
    series = [{"labels": {"host_name": "magnetite"}, "value": "1"}]
    for name, (rule_def, runs, posts, events) in cases.items():
        steps = [
            {
                "now": T0 + 60 * minute,
                "observations": {
                    "reporting": HOSTS,
                    "results": {rule_def["alert"]: series if holds is True else []},
                    "goesOn": low if holds == "low" else {},
                    "fireNow": {} if rule_def is not disk or now_too is False else {"Disk": [{"labels": {"host_name": "magnetite"}, "value": str(T0 + 60 * now_too)}]},
                    "tellNow": {rule_def["alert"]: [series[0]["labels"]] if now_too is True else []},
                    "recorded": [] if name == "not in the store" or (name, minute) == ("store out and back", 15) else None if name.startswith("store out") and minute >= 5 else [] if name.startswith("store out") else [
                        {"rule": rule_def["alert"], "instance": "host_name=magnetite", "ts": T0 + 60 * at} for at, held, _ in runs if held and at < minute
                    ],
                },
            }
            for minute, holds, now_too in runs
        ]
        done = subprocess.run(
            ["jq", "-c", "-L", JQ_LIB, program], input=json.dumps({"rules": [rule_def], "steps": steps}), capture_output=True, text=True, check=True
        )
        got = json.loads(done.stdout)
        assert [((now - T0) // 60, kind, text) for now, kind, text in got["posts"]] == posts, f"{name}: posts {got['posts']}"
        if events is None:
            continue
        want = [
            {
                "rule": rule_def["alert"], "instance": "host_name=magnetite", "host": "magnetite", "severity": "warning",
                "audience": rule_def.get("audience", "person"), "state": state, "ts": iso(60 * at + (state == "told")), "fired_at": iso(60 * since),
            }
            | ({} if told is None else {"told_person_at": iso(60 * told)})
            for at, state, since, told in events
        ]
        assert got["events"] == want, f"{name}: records {got['events']}"
        keys = [(e["rule"], e["instance"], e["ts"]) for e in got["events"]]
        assert len(set(keys)) == len(keys), f"{name}: two records under one key of alert_event"


def test_resolved_text():
    """A RESOLVED post opens with the rule's `resolved` text, and without one with its summary; an info rule posts one only with that text."""
    names = ("Plain", "Told", "Unsaid", "Whispered")
    rules = [rule(name, 0, severity) for name, severity in zip(names, ("warning", "warning", "info", "info"))]
    rules[1]["annotations"]["resolved"] = "over"
    rules[3]["annotations"]["resolved"] = "quietly over"
    seen = {"storeErrors": [], "reporting": [], "presence": {}, "failedLog": []}
    firing = {name: [{"labels": {"repository": "r"}, "value": "7"}] for name in names}
    steps = [{"now": T0 + at, "observations": {**seen, "results": results}} for at, results in ((0, firing), (60, {}), (400, {}))]
    program = r"""
include "transition";
. as $timeline
| reduce $timeline.steps[] as $s ({state: null, texts: []};
    (.state | transition($s.observations; $s.now; $timeline.rules)) as $r
    | .texts += [$r.posts[].message | split("\n")]
    | .state = (reduce $r.posts[] as $p ($r.state; mark_posted($p))))
| .texts
"""
    run = subprocess.run(
        ["jq", "-c", "-L", JQ_LIB, program], input=json.dumps({"rules": rules, "steps": steps}), capture_output=True, text=True, check=True
    )
    assert json.loads(run.stdout) == [
        ["Plain", "repository=r", "value 7"],
        ["Told", "repository=r", "value 7"],
        ["Unsaid", "repository=r", "value 7"],
        ["Whispered", "repository=r", "value 7"],
        ["Plain", "repository=r"],
        ["over", "repository=r"],
        ["quietly over", "repository=r"],
    ]


def test_burst():
    """A hundred instances at once are one post under ntfy's limit, behind the critical one; three are three.

    A critical rule's post names every subject that fits.
    """

    def run_of(units, value="7", crits=1, name="h{:03}"):
        observations = {
            "storeErrors": [], "reporting": [*HOSTS, *(name.format(n) for n in range(crits))], "presence": {}, "failedLog": [],
            "results": {
                "Burst": [{"labels": {"host_name": "magnetite", "job": "node", "unit": f"u{n:03}"}, "value": value} for n in range(units)],
                "Crit": [{"labels": {"host_name": name.format(n), "disk": "root"}, "value": "1"} for n in range(crits)],
            },
        }
        program = 'include "transition"; . as $i | null | transition($i.o; $i.now; $i.rules) | .posts'
        done = subprocess.run(
            ["jq", "-c", "-L", JQ_LIB, program],
            input=json.dumps({"o": observations, "now": T0, "rules": RULES}), capture_output=True, text=True, check=True,
        )
        return json.loads(done.stdout)

    crit, burst = run_of(100)
    assert (crit["title"], burst["title"]) == ("[FIRING] Crit h000", "[FIRING] Burst magnetite (100)")
    assert burst["message"].split("\n") == [
        "Burst", "100 at once:", *(f"magnetite u{n:03}: 7" for n in range(5)),
        "and 95 more, on the dashboard \"Alerts\"",
    ]
    assert len(burst["key"]["ids"]) == 100
    assert [post["title"] for post in run_of(3)[1:]] == ["[FIRING] Burst magnetite"] * 3
    longest = run_of(100, "é\n" * 5000)[1]["message"]
    assert len(longest.encode()) < 3000 and longest.count("\n") == 7, len(longest.encode())
    assert run_of(0, crits=7)[0]["message"].split("\n") == [
        "Crit", "7 at once:", ", ".join(f"h{n:03} root" for n in range(7)),
    ]
    cut = run_of(0, crits=400, name="é" * 10 + "{:03}")[0]["message"]
    *_, names, more = cut.split("\n")
    shown = names.count(",") + 1
    assert 3700 < len(cut.encode()) <= 4096 and more == f'and {400 - shown} more, on the dashboard "Alerts"', (len(cut.encode()), more)


def test_whole_numbers():
    """A whole number is posted without its decimal, whichever store version answers, and nothing else is changed."""
    given = {
        "1.0": "1", "15000.0": "15000", "-3.0": "-3", "0.0": "0", "15000": "15000", "0.95": "0.95", "10.05": "10.05",
        "1.20": "1.20", "1e16": "1e16", "10000000000000000000.0": "10000000000000000000.0",
        "median 420.0 s": "median 420.0 s", "7.0\n8.0": "7.0\n8.0",
    }
    for value, want in given.items():
        observations = {"results": {"Burst": [{"labels": {"unit": "u"}, "value": value}]}, "reporting": []}
        program = 'include "transition"; . as $i | null | transition($i.o; $i.now; $i.rules) | .posts[0].message'
        done = subprocess.run(
            ["jq", "-r", "-L", JQ_LIB, program],
            input=json.dumps({"o": observations, "now": T0, "rules": RULES}), capture_output=True, text=True, check=True,
        )
        assert done.stdout == f"Burst\nunit=u\nvalue {want}\n", (value, done.stdout)


if __name__ == "__main__" and sys.argv[1:] == ["episodes"]:
    test_episodes()
elif __name__ == "__main__":
    test_whole_numbers()
    print("ok: a whole number is posted without a decimal")
    test_burst()
    print("ok: a burst of one rule is one post that names the first five and how many more, behind the critical one")
    test_transition_matches_model()
    print("ok: transition.jq equals the reference model on every generated timeline")
    test_events_cases()
    print("ok: info, never-posted, pending and frozen instances record the transitions they made")
    test_episodes()
    print("ok: an alert for agents is told to a person once, when it must be, and a return within 30 min continues its episode")
    test_rule_without_expr_matches_rule_with_expr()
    print("ok: a rule without expr but with a results entry fires and resolves as its expr twin")
    test_rule_without_expr_or_results_is_silent()
    print("ok: a rule without expr or results entry, and results named for internal rules, produce nothing")
    test_resolve_follows_unfrozen_absence()
    print("ok: a RESOLVED follows 5 min of absence observed while neither the store nor the host is frozen")
    test_failure_freezes_only_its_database()
    print("ok: a devloop failure leaves fleet's posts as they are without it")
    test_store_query_failing_is_keyed_by_database()
    print("ok: StoreQueryFailing is one instance per failing database, labelled and titled with it")
    test_resolved_text()
    print("ok: a RESOLVED post opens with the rule's own text for it, where there is one")
