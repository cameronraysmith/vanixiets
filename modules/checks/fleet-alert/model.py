"""Reference model of fleet-alert's instance transition.

checks.x86_64-linux.fleet-alert's property test compares this model with
modules/nixos/fleet-alert/transition.jq over generated timelines: posts
(title, priority, kind, instance id) and state. It is written from the
specification, not translated from the jq.

Prometheus `for` holds over instances of a rule plus its result label set. An
instance resolves after 5 min absent. Frozen time is not absence: after a
freeze the count restarts at the first unfrozen run. A `critical` instance is
re-posted every 24 h, a `warning` never. An `info` is not counted, and has a
RESOLVED only where its rule has a `resolved` annotation.

A failed query on a database freezes every instance whose rule is on that
database. It raises one StoreQueryFailing per failing database, labeled
`database`, which is never frozen. `reporting` and the hosts' last reports are
read from RuleSignalMissing's database. A rule or instance without `database`
is on fleet. A host without system_memory_usage_bytes freezes its instances,
unless their rule sets `storedEvents` true.

RuleSignalMissing is raised per presence selector while an expected host
reports. It is also raised per always-on host absent for 10 min from the last
run it reported on (or the first run the state saw it missing), with no `for`
and no host freeze. R9.1's 24 h count runs over posted FIRINGs and failed.log,
with one AlertBudgetExceeded per 24 h.

More than 3 instances of one rule due for the same kind of post share one,
which counts once. A post refused for itself 3 times for one kind is replaced by
one that names the rule only, shared by all of the rule's instances in that
state. Posts go out by priority, the highest first, and within one
priority by rule and kind.

Alert transitions: `fired` when an instance's phase becomes firing, which
records firedAt, and `resolved` when a firing instance resolves or is
deleted without a RESOLVED post. Each names the rule, the label set as
sorted k=v pairs, the host, the severity and the run's time.
Messages are not modelled.
"""

import copy
import datetime
import json

RESOLVE_AFTER = 300
REPOST_EVERY = 86400
ABSENT_AFTER = 600
GROUP_ABOVE = 3
REFUSED_ENOUGH = 3
BUDGET_WINDOW = 86400
BUDGET_FLEET = 10
BUDGET_HOSTS = {"stibnite": 3, "pyrite": 3}
PRIORITY = {"critical": "high", "warning": "default", "info": "low"}


def instance_id(alert, labels):
    entries = [{"key": key, "value": labels[key]} for key in sorted(labels)]
    return json.dumps([alert, entries], separators=(",", ":"), ensure_ascii=False)


def normalize(state):
    base = {"instances": {}, "hosts": {}, "firings": [], "budgetPostedAt": None, "lastRun": None}
    base.update(copy.deepcopy(state or {}))
    return base


def rule_named(rules, name):
    return next((rule for rule in rules if rule["alert"] == name), None)


# Raised only by the logic below, never from results.
INTERNAL = ("StoreQueryFailing", "RuleSignalMissing")


def store_errors(observations):
    """The databases whose queries failed in the run."""
    return observations.get("storeErrors") or []


def database_of(entry):
    """A rule's or an instance's database; one without the field is on fleet."""
    return entry.get("database") or "fleet"


def reporting_database(rules):
    """The database system_memory_usage_bytes, and so `reporting`, is read from."""
    return database_of(rule_named(rules, "RuleSignalMissing") or {})


def conditions(observations, rules, hosts, now):
    errors = store_errors(observations)
    found = []
    failing = rule_named(rules, "StoreQueryFailing")
    if failing is not None:
        found += [(failing, {"database": database}, "1") for database in errors]
    windows = observations.get("windows") or {}
    results = observations.get("results") or {}
    for rule in rules:
        if database_of(rule) in errors:
            continue
        # A rule with an `expr`, or one whose alert has a results entry (a
        # caller's own query, such as the dead-man's AlertEvaluatorSilent).
        if "expr" not in rule and (rule["alert"] in INTERNAL or rule["alert"] not in results):
            continue
        if rule.get("window") is not None and windows.get(rule["alert"]) is not True:
            continue
        for series in results.get(rule["alert"]) or []:
            labels = {k: v for k, v in series["labels"].items() if k != "__name__"}
            found.append((rule, labels, str(series["value"])))
    missing = rule_named(rules, "RuleSignalMissing")
    if missing is not None:
        reporting = observations.get("reporting") or []
        presence = observations.get("presence") or {}
        for rule in rules:
            if database_of(rule) in errors:
                continue
            for selector in rule.get("presence") or []:
                if presence.get(selector["selector"]):
                    continue
                if any(host in reporting for host in selector["expectedHosts"]):
                    found.append((missing, {"rule": rule["alert"], "selector": selector["selector"]}, "0"))
        if reporting_database(rules) not in errors:
            for host in missing.get("alwaysOn") or []:
                if host not in reporting and now - hosts.get(host, now) >= ABSENT_AFTER:
                    found.append(
                        (dict(missing, **{"for": 0}), {"selector": "system_memory_usage_bytes", "host_name": host}, "0")
                    )
    return found


def frozen(alert, labels, database, observations, rules):
    if alert == "StoreQueryFailing":
        return False
    if database in store_errors(observations):
        return True
    if alert == "RuleSignalMissing":
        return False
    if (rule_named(rules, alert) or {}).get("storedEvents") is True:
        return False
    host = labels.get("host_name")
    if host is None:
        return False
    return host not in (observations.get("reporting") or [])


def advance(instance, condition, now):
    if condition is not None:
        rule, labels, _value = condition
        was = instance["phase"] if instance is not None else None
        if instance is None:
            nxt = {
                "alert": rule["alert"],
                "labels": labels,
                "phase": "pending",
                "activeSince": now,
                "firingPostedAt": None,
                "lastPostedAt": None,
            }
        else:
            nxt = copy.deepcopy(instance)
        nxt.update(
            {
                "severity": rule["severity"],
                "for": rule["for"],
                "database": rule.get("database"),
                "lastSeen": now,
                "absenceFrom": now,
            }
        )
        if "resolved" in rule.get("annotations", {}):
            nxt["tellsItsEnd"] = True
        if nxt["phase"] == "resolved":
            nxt["phase"] = "firing"
        if nxt["phase"] == "pending" and now - nxt["activeSince"] >= nxt["for"]:
            nxt["phase"] = "firing"
        if nxt["phase"] == "firing" and was != "firing":
            nxt["firedAt"] = now
        return nxt
    if instance is None or instance["phase"] == "pending":
        return None
    if instance["phase"] == "firing":
        since = instance.get("absenceFrom", instance["lastSeen"])
        if since is None:
            since = now
        if now - since >= RESOLVE_AFTER:
            silent = instance["severity"] == "info" and not instance.get("tellsItsEnd")
            if silent or instance["firingPostedAt"] is None:
                return None
            nxt = copy.deepcopy(instance)
            nxt["phase"] = "resolved"
            return nxt
        return dict(instance, absenceFrom=since)
    return instance


def post_kind(instance, now):
    if instance["phase"] == "firing" and instance["firingPostedAt"] is None:
        return "firing"
    if (
        instance["phase"] == "firing"
        and instance["severity"] == "critical"
        and now - instance["lastPostedAt"] >= REPOST_EVERY
    ):
        return "repost"
    if instance["phase"] == "resolved":
        return "resolved"
    return None


def title(kind, alert, host):
    word = "RESOLVED" if kind == "resolved" else "FIRING"
    return f"[{word}] {alert}" + (f" {host}" if host else "")


def common_host(instances):
    """The host every instance is on, or an empty string."""
    hosts = {instance["labels"].get("host_name") or "" for instance in instances}
    return hosts.pop() if len(hosts) == 1 else ""


def iso(seconds):
    return datetime.datetime.fromtimestamp(seconds, datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def event(instance, state, now):
    labels = instance["labels"]
    record = {
        "rule": instance["alert"],
        "instance": ",".join(f"{key}={labels[key]}" for key in sorted(labels)),
        "severity": instance["severity"],
        "state": state,
        "ts": iso(now),
    }
    if labels.get("host_name") is not None:
        record["host"] = labels["host_name"]
    if state == "resolved" and instance.get("firedAt") is not None:
        record["fired_at"] = iso(instance["firedAt"])
    return record


def budget_post(state, observations, now):
    entries = [(f'{f["alert"]} {f["host"]}', f["host"]) for f in state["firings"]]
    entries += [
        (f'FAILED {f["unit"]} {f["host"]}', f["host"])
        for f in observations.get("failedLog") or []
        if f["at"] > now - BUDGET_WINDOW
    ]
    laptops = [
        host for host, limit in BUDGET_HOSTS.items() if sum(1 for _, h in entries if h == host) > limit
    ]
    due = state["budgetPostedAt"] is None or now - state["budgetPostedAt"] >= BUDGET_WINDOW
    if (len(entries) > BUDGET_FLEET or laptops) and due:
        return [
            {
                "title": "[FIRING] AlertBudgetExceeded",
                "priority": "default",
                "key": {"kind": "budget", "ids": ["AlertBudgetExceeded"]},
            }
        ]
    return []


def transition(state, observations, now, rules):
    state = normalize(state)
    state["firings"] = [f for f in state["firings"] if f["at"] > now - BUDGET_WINDOW]
    state_before = state["instances"]
    conds = {}
    for rule, labels, value in conditions(observations, rules, state["hosts"], now):
        conds[instance_id(rule["alert"], labels)] = (rule, labels, value)
    ids = sorted(set(state["instances"]) | set(conds))
    instances = {}
    for iid in ids:
        instance = state["instances"].get(iid)
        condition = conds.get(iid)
        if instance is not None:
            alert, labels, database = instance["alert"], instance["labels"], database_of(instance)
        else:
            alert, labels, database = condition[0]["alert"], condition[1], database_of(condition[0])
        if frozen(alert, labels, database, observations, rules):
            if instance is not None:
                instances[iid] = dict(instance, absenceFrom=None)
            continue
        # design D10: a pending instance frozen on the previous run restarts its `for`.
        if instance is not None and instance["phase"] == "pending" and "absenceFrom" in instance and instance["absenceFrom"] is None:
            instance = dict(instance, activeSince=now)
        nxt = advance(instance, condition, now)
        if nxt is not None:
            instances[iid] = nxt
    state["instances"] = instances
    state["lastRun"] = now
    if reporting_database(rules) not in store_errors(observations):
        for host in observations.get("reporting") or []:
            state["hosts"][host] = now
    for host in (rule_named(rules, "RuleSignalMissing") or {}).get("alwaysOn") or []:
        state["hosts"].setdefault(host, now)
    due = {}
    for iid in ids:
        instance = instances.get(iid)
        if instance is None or frozen(instance["alert"], instance["labels"], database_of(instance), observations, rules):
            continue
        kind = post_kind(instance, now)
        if kind is not None:
            refused = instance.get("refused") or {"kind": None, "times": 0}
            replaced = refused["kind"] == kind and refused["times"] >= REFUSED_ENOUGH
            due.setdefault((instance["alert"], kind, replaced), []).append(iid)
    posts = []
    for (alert, kind, replaced), members in sorted(due.items()):
        together = len(members) > GROUP_ABOVE and not replaced
        for chosen in [members] if together or replaced else [[iid] for iid in members]:
            first = instances[chosen[0]]
            if replaced:
                place = ""
            elif alert == "StoreQueryFailing" and not together:
                # It names its database where a host would stand.
                place = first["labels"]["database"]
            else:
                place = common_host([instances[iid] for iid in chosen])
            posts.append(
                {
                    "title": title(kind, alert, place) + (f" ({len(chosen)})" if together else ""),
                    "priority": PRIORITY.get(first["severity"], "default"),
                    "key": {"kind": kind, "ids": chosen},
                }
            )
    posts.sort(key=lambda post: ["high", "default", "low"].index(post["priority"]))
    events = []
    for iid in ids:
        before = state_before.get(iid)
        after = instances.get(iid)
        was = before["phase"] if before is not None else None
        now_phase = after["phase"] if after is not None else None
        if now_phase == "firing" and was != "firing":
            events.append(event(after, "fired", now))
        elif was == "firing" and now_phase in (None, "resolved"):
            events.append(event(before, "resolved", now))
    return state, posts + budget_post(state, observations, now), events


def mark_posted(state, post):
    state = normalize(state)
    at = state["lastRun"]
    kind, ids = post["key"]["kind"], post["key"]["ids"]
    if kind in ("firing", "repost"):
        told = [state["instances"][iid] for iid in ids if iid in state["instances"]]
        for instance in told:
            if instance["firingPostedAt"] is None:
                instance["firingPostedAt"] = at
            instance["lastPostedAt"] = at
            instance.pop("refused", None)
        if told and told[0]["severity"] != "info":
            state["firings"].append({"at": at, "alert": told[0]["alert"], "host": common_host(told)})
    elif kind == "resolved":
        for iid in ids:
            state["instances"].pop(iid, None)
    elif kind == "budget":
        state["budgetPostedAt"] = at
    return state


def mark_refused(state, post):
    state = normalize(state)
    kind = post["key"]["kind"]
    for iid in post["key"]["ids"]:
        if iid in state["instances"]:
            before = state["instances"][iid].get("refused") or {"kind": None, "times": 0}
            times = before["times"] if before["kind"] == kind else 0
            state["instances"][iid]["refused"] = {"kind": kind, "times": times + 1}
    return state
