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

Alert transitions: `fired` when an instance's phase becomes firing, and
`resolved` when a firing instance resolves or is deleted without a RESOLVED
post. Each names the rule, the label set as sorted k=v pairs, the host, the
severity, the audience, the run's time and the episode's beginning. A third,
`told`, a second later, is the first post of an episode that arrived.

A condition that returns within 30 min of its end continues the episode.

An alert of a rule for agents is a row in the store and is not posted at first.
It is posted to a person once it has been open for the rule's time, or the
rule's second query returns a result, or its row is still missing from the
store 15 min after it began. The same holds once it has begun more than 6
times within the rule's time since it was last posted to a person. All alerts
whose rows are missing share one post. A RESOLVED follows only such a post, and
only 30 min after the end.

A `goesOn` answer stands for the condition of an instance that is waiting or
firing, and of no other. A `fireNow` time no more than 5 min before a waiting
instance's beginning, or after it, ends its wait. `once` allows no re-post.
Messages are not modelled.
"""

import copy
import datetime
import json

RESOLVE_AFTER = 300
EPISODE_GAP = 1800
RECORDED_WITHIN = 900
OFTEN_ABOVE = 6
FIRE_NOW_SLACK = 300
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
    base = {"instances": {}, "ended": {}, "begun": {}, "storeOut": None, "hosts": {}, "firings": [], "budgetPostedAt": None, "lastRun": None}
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


def conditions(observations, rules, hosts, instances, now):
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
        begun = [labels for other, labels, _ in found if other is rule]
        for series in (observations.get("goesOn") or {}).get(rule["alert"]) or []:
            labels = {k: v for k, v in series["labels"].items() if k != "__name__"}
            known = instances.get(instance_id(rule["alert"], labels))
            if known is not None and known["phase"] != "resolved" and labels not in begun:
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


def label_key(labels):
    return ",".join(f"{key}={labels[key]}" for key in sorted(labels))


def follow_episode(before, after, tell_now, observations, earlier, now):
    """Give `after` the fields of its episode, which advance leaves alone."""
    rule_for_agents = after["audience"] == "agents"
    started = before is not None and before["phase"] == "firing"
    if before is None and earlier is not None:
        after["firedAt"], after["toldPersonAt"] = earlier["firedAt"], earlier["toldPersonAt"]
    if after["phase"] == "firing" and not started:
        ended = after.pop("resolvedAt", None)
        if after.get("firedAt") is None or (ended is not None and now - ended > EPISODE_GAP):
            after["firedAt"] = now
    if after["phase"] == "resolved" and started:
        after["resolvedAt"] = now
    if tell_now is not None:
        after["tellNow"] = tell_now
    if rule_for_agents and after["phase"] == "firing" and not after.get("recorded"):
        for row in observations.get("recorded") or []:
            if (row["rule"], row["instance"]) == (after["alert"], label_key(after["labels"])) and row["ts"] >= after["firedAt"]:
                after["recorded"] = True


def why_a_person(instance, now):
    """Why the alert is posted to a person: `rule`, `store` if only because its row is missing, or None."""
    if instance.get("audience") != "agents":
        return "rule"
    age = now - instance["firedAt"]
    if age >= instance["tellPersonAfter"] or instance.get("tellNow") or instance.get("often"):
        return "rule"
    return "store" if age >= RECORDED_WITHIN and not instance.get("recorded") else None


def first_told(instance):
    return instance.get("toldPersonAt") or instance.get("firingPostedAt")


def advance(instance, condition, fire_now, now):
    if condition is not None:
        rule, labels, _value = condition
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
                "audience": rule.get("audience", "person"),
                "tellPersonAfter": rule.get("tellPersonAfter"),
            }
        )
        if "resolved" in rule.get("annotations", {}):
            nxt["tellsItsEnd"] = True
        if nxt["phase"] == "resolved":
            nxt["phase"] = "firing"
        nxt["once"] = rule.get("once") is True
        early = [at for at in fire_now if at >= nxt["activeSince"] - FIRE_NOW_SLACK]
        if nxt["phase"] == "pending" and (early or now - nxt["activeSince"] >= nxt["for"]):
            nxt["phase"] = "firing"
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
        return "firing" if why_a_person(instance, now) else None
    if (
        instance["phase"] == "firing"
        and instance["severity"] == "critical"
        and not instance.get("once")
        and now - instance["lastPostedAt"] >= REPOST_EVERY
    ):
        return "repost"
    if instance["phase"] == "resolved":
        waits = instance.get("audience") == "agents" and now - instance["resolvedAt"] < EPISODE_GAP
        return None if waits else "resolved"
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
        "instance": label_key(labels),
        "audience": instance.get("audience", "person"),
        "severity": instance["severity"],
        "state": state,
        "ts": iso(now),
    }
    if labels.get("host_name") is not None:
        record["host"] = labels["host_name"]
    if instance.get("firedAt") is not None:
        record["fired_at"] = iso(instance["firedAt"])
    if first_told(instance) is not None:
        record["told_person_at"] = iso(first_told(instance))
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
    state["ended"] = {iid: e for iid, e in state["ended"].items() if now - e["at"] <= EPISODE_GAP}
    state_before = state["instances"]
    out = "devloop" in store_errors(observations) or ("recorded" in observations and observations["recorded"] is None)
    was_out = state["storeOut"] is not None and state["storeOut"]["to"] is None
    if out and not was_out:
        state["storeOut"] = {"from": now, "to": None}
    elif was_out and not out:
        state["storeOut"]["to"] = now
    state["begun"] = {iid: b for iid, b in state["begun"].items() if now - b["times"][-1] <= b["within"]}
    conds = {}
    for rule, labels, value in conditions(observations, rules, state["hosts"], state["instances"], now):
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
        fire_now = [
            int(answer["value"])
            for answer in (observations.get("fireNow") or {}).get(alert) or []
            if answer["labels"]["host_name"] == labels.get("host_name")
        ]
        nxt = advance(instance, condition, fire_now, now)
        if nxt is not None:
            tell_now = None
            if condition is not None:
                also = (observations.get("tellNow") or {}).get(alert) or []
                tell_now = labels in [{k: v for k, v in a.items() if k != "__name__"} for a in also]
            nxt = dict(nxt)
            follow_episode(instance, nxt, tell_now, observations, state["ended"].get(iid), now)
            if nxt.get("audience") == "agents" and nxt["phase"] == "firing" and (instance is None or instance["phase"] != "firing"):
                within = nxt["tellPersonAfter"]
                times = [at for at in state["begun"].get(iid, {"times": []})["times"] if at > now - within] + [now]
                state["begun"][iid] = {"within": within, "times": times}
                if len(times) > OFTEN_ABOVE:
                    nxt["often"] = {"times": len(times), "since": times[0]}
            instances[iid] = nxt
    state["instances"] = instances
    state["lastRun"] = now
    if reporting_database(rules) not in store_errors(observations):
        for host in observations.get("reporting") or []:
            state["hosts"][host] = now
    for host in (rule_named(rules, "RuleSignalMissing") or {}).get("alwaysOn") or []:
        state["hosts"].setdefault(host, now)
    due = {}
    unshown = []
    for iid in ids:
        instance = instances.get(iid)
        if instance is None or frozen(instance["alert"], instance["labels"], database_of(instance), observations, rules):
            continue
        kind = post_kind(instance, now)
        if kind is not None:
            if kind == "firing" and why_a_person(instance, now) == "store" and not instance.get("refused"):
                unshown.append(iid)
                continue
            refused = instance.get("refused") or {"kind": None, "times": 0}
            replaced = refused["kind"] == kind and refused["times"] >= REFUSED_ENOUGH
            due.setdefault((instance["alert"], kind, replaced), []).append(iid)
    posts = []
    if unshown:
        loud = any(instances[iid]["severity"] != "info" for iid in unshown)
        posts.append(
            {
                "title": f"[FIRING] Alerts for agents ({len(unshown)})",
                "priority": "default" if loud else "low",
                "key": {"kind": "firing", "ids": unshown},
            }
        )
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
            state["ended"][iid] = {"at": now, "firedAt": before.get("firedAt"), "toldPersonAt": first_told(before)}
    return state, posts + budget_post(state, observations, now), events


def told_events(state, post):
    """The `told` records of a post that arrived, from the state before mark_posted."""
    if post["key"]["kind"] != "firing":
        return []
    at = state["lastRun"]
    told = [state["instances"][iid] for iid in post["key"]["ids"]]
    return [event(dict(i, toldPersonAt=at), "told", at + 1) for i in told if i.get("toldPersonAt") is None]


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
            instance["toldPersonAt"] = first_told(instance)
            instance.pop("refused", None)
        for iid in ids:
            state["begun"].pop(iid, None)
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
