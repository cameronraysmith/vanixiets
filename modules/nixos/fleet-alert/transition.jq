# Alert-instance transition for fleet-alert (ADR-009 items 3-7, 17, R9.1;
# design D11, D15; tasks.md 4.2).
#
# Pure: the input is the state (null or {} on a first run), and
# transition($observations; $now; $rules) returns {state, posts, events};
# nothing here reads a clock, a file or the environment, except clock and in_window,
# which the evaluator runs under TZ=<window zone>. An instance is one rule
# plus its result label set. It fires once its condition has held on every
# run for the rule's `for` (seconds) and resolves once the condition has
# been absent 300 s; a critical instance is re-posted every 24 h, a warning
# never. An info instance is not counted, and posts a RESOLVED only where
# its rule has a `resolved` annotation. A RESOLVED post opens with the rule's `resolved` annotation where it has one
# and with its summary otherwise. A
# database in $observations.storeErrors freezes every instance whose rule is
# on it (a rule or an instance without `database` is on fleet) and raises one
# StoreQueryFailing per failing database, labelled `database` and never
# frozen; `reporting` (system_memory_usage_bytes) and state.hosts come from
# RuleSignalMissing's database, and a host missing from `reporting` freezes
# the instances labelled with it (stand-up-devloop-collection review F7).
# A rule that sets `storedEvents` is exempt from that freeze.
# Frozen time is not absence: absence counts from `absenceFrom`, the run the
# instance was last seen on or, after a freeze, the first unfrozen run (a
# state written before the field existed counts from `lastSeen`). A pending
# instance thawed on this run restarts its `for` at this run.
# StoreQueryFailing and RuleSignalMissing are raised only if $rules lists
# them, with their `for`. RuleSignalMissing also reports each host in its
# `alwaysOn` list that the store answered without for 10 min, counted from
# state.hosts (the last run it reported on, or the first run the state saw
# it missing), with no `for` and no host freeze (ADR-009 item 16, charter
# v20); it resolves once the host reports again. More than group_above
# instances of one rule that would post the same kind at once share one post,
# because ntfy refuses a burst; its `ids` name them all, and it counts as one
# in the alert budget. The caller applies mark_refused($post) when ntfy refuses
# a post for itself; after refused_enough times a post that names only the rule
# takes its place. Posts are ordered by priority, the highest first, so a
# refused rest is the least urgent. Posts carry no topic; the caller adds it.
# The caller applies mark_posted($post) to the saved state after each
# successful post, so a post it could not send, or a killed run, leaves the
# difference for the next run. `events` are the run's alert
# transitions, from the state difference alone: `fired` when an instance's
# phase becomes firing, and `resolved` when a firing instance becomes resolved
# or is deleted without a RESOLVED post (an info instance without a `resolved`
# text, or one never posted). A third, `told`, comes from told_events($post)
# when it is first posted to a person. The evaluator appends them to its
# transition file. modules/checks/fleet-alert/model.py is
# the reference model the property test compares this file with.

# An episode is one alert, from firedAt to the instance's end. A condition
# that returns within episode_gap of that end continues it, with the same
# firedAt; state.ended keeps the episodes that ended so lately.
#
# The alerts of a rule with `audience` "agents" are rows in devloop.alert_event
# for the agents that work on the fleet. One is posted to a person once,
# when it has been open for `tellPersonAfter` seconds or the rule's `tellNow`
# query returns a result. So is one that began more than
# often_above times in `tellPersonAfter`, and one whose row is still missing
# from that table recorded_within seconds after it began. All alerts
# whose rows are missing share one post, which says since when the store did
# not answer. The end of an alert for agents is posted only after such a
# post, and once episode_gap has passed without a return.
#
# A rule's `goesOn` query is its lower threshold (hysteresis): a pending or
# firing instance lasts while it returns the instance, and none begins on it.
# Its `fireNow` query returns a time per host. A pending instance of that host
# fires before its `for` is over unless the time is more than fire_now_slack
# before the instance began. An alert of a rule with `once` is not re-posted.
# $observations.said holds the text of a rule with `say`, by host.
def episode_gap: 1800;
def often_above: 6;
def fire_now_slack: 300;
def recorded_within: 900;
def resolve_after: 300;
def repost_every: 86400;
def absent_after: 600;
def group_above: 3;
def group_shown: 5;
def group_line: 240;
def message_bytes: 3900;
def refused_enough: 3;
def budget_window: 86400;
def budget_fleet: 10;
def budget_hosts: { stibnite: 3, pyrite: 3 };

def priority_of($severity):
  { critical: "high", warning: "default", info: "low" }[$severity] // "default";

def instance_id($alert; $labels):
  [$alert, ($labels | to_entries | sort_by(.key))] | tojson;

def normalize_state:
  { instances: {}, ended: {}, begun: {}, storeOut: null, hosts: {}, firings: [], budgetPostedAt: null, lastRun: null } + (. // {});

def title($kind; $alert; $host):
  "[\(if $kind == "resolved" then "RESOLVED" else "FIRING" end)] \($alert)"
  + (if $host == "" then "" else " \($host)" end);

# What an instance is about, without the labels every series of a host shares.
def subject:
  .labels
  | (del(.instance, .job, .service_instance_id, .service_name) | if . == {} then null else . end) // .
  | to_entries | sort_by([.key != "host_name", .key]) | map(.value) | join(" ") | gsub("\n"; " ");

# The label set as the transition file and alert_event hold it.
def label_key: .labels | to_entries | sort_by(.key) | map("\(.key)=\(.value)") | join(",");

def label_text: .labels | to_entries | map("\(.key)=\(.value)") | join(", ");

def minutes_of($hhmm): ($hhmm | split(":") | map(tonumber)) as $p | $p[0] * 60 + $p[1];

# jq's localtime gives [year, month, mday, hours, minutes, seconds,
# wday (Sunday 0), yday]; $window.weekday is ISO (Monday 1), and a window
# with `daily` true opens every day instead; end exclusive.
def in_window($window; $now):
  ($now | localtime) as $t
  | ($t[3] * 60 + $t[4]) as $minute
  | ($window.daily == true or (if $t[6] == 0 then 7 else $t[6] end) == $window.weekday)
    and $minute >= minutes_of($window.start)
    and $minute < minutes_of($window.end);

# GreptimeDB 1.3 answers a PromQL value of 7 as "7.0", and 1.2 as "7".
def whole: sub("^(?<n>-?[0-9]{1,16})[.]0$"; .n);

def rule_named($rules; $name): [ $rules[] | select(.alert == $name) ] | .[0];

# A rule is evaluated from $observations.results when it has an `expr` (the
# evaluator's PromQL rules) or when results has an entry for its alert name
# (a caller's own query, such as fleet-deadman's AlertEvaluatorSilent);
# StoreQueryFailing and RuleSignalMissing come only from the logic below.
def internal_rule($alert): $alert | IN("StoreQueryFailing", "RuleSignalMissing");

def store_errors($observations): $observations.storeErrors // [];
def database_of($x): $x.database // "fleet";
def store_failed($observations; $database): any(store_errors($observations) | .[]; . == $database);
def reporting_database($rules): database_of(rule_named($rules; "RuleSignalMissing") // {});

def conditions($observations; $rules; $hosts; $instances; $now):
  ( rule_named($rules; "StoreQueryFailing") as $failing
    | if $failing == null then []
      else [ store_errors($observations) | .[] | {rule: $failing, labels: {database: .}, value: "1"} ] end )
  + [ $rules[] | . as $r
      | select(store_failed($observations; database_of($r)) | not)
      | select(has("expr")
               or ((internal_rule($r.alert) | not) and (($observations.results // {}) | has($r.alert))))
      | select(($r.window == null) or ($observations.windows[$r.alert] == true))
      | ( ($observations.results[$r.alert] // [])
          + [ ($observations.goesOn[$r.alert] // [])[]
              | select($instances[instance_id($r.alert; .labels | del(.__name__))].phase | IN("pending", "firing")) ]
          | unique_by(.labels | del(.__name__)) )[]
      | (.labels | del(.__name__)) as $labels
      | {rule: $r, labels: $labels, value: (.value | tostring | whole),
         tellNow: any(($observations.tellNow[$r.alert] // [])[]; del(.__name__) == $labels),
         fireNow: ([ ($observations.fireNow[$r.alert] // [])[]
                     | select(.labels.host_name == $labels.host_name) | .value | tonumber ] | max),
         said: $observations.said[$r.alert][$labels.host_name // ""]} ]
  + ( rule_named($rules; "RuleSignalMissing") as $missing
      | if $missing == null then [] else
          [ $rules[] | . as $r
            | select(store_failed($observations; database_of($r)) | not)
            | ($r.presence // [])[]
            | select((($observations.presence[.selector] // []) | length) == 0)
            | select(. as $p | any(($observations.reporting // [])[]; . as $h | any($p.expectedHosts[]; . == $h)))
            | {rule: $missing, labels: {rule: $r.alert, selector: .selector}, value: "0"} ]
          + ( if store_failed($observations; reporting_database($rules)) then [] else
                [ ($missing.alwaysOn // [])[] as $h
                  | select(any(($observations.reporting // [])[]; . == $h) | not)
                  | select($now - ($hosts[$h] // $now) >= absent_after)
                  | {rule: ($missing + {for: 0}), labels: {selector: "system_memory_usage_bytes", host_name: $h}, value: "0"} ]
              end )
        end );

# A rule with `storedEvents` true judges rows the store has already received,
# which a host's missing memory sample says nothing about, so its instances
# are not frozen for a silent host; a failing store still freezes them.
def frozen($inst; $observations; $rules):
  if $inst.alert == "StoreQueryFailing" then false
  elif store_failed($observations; database_of($inst)) then true
  elif $inst.alert == "RuleSignalMissing" then false
  elif (rule_named($rules; $inst.alert) // {}).storedEvents == true then false
  elif ($inst.labels.host_name // null) == null then false
  else (($inst.labels.host_name) as $h | any(($observations.reporting // [])[]; . == $h) | not)
  end;

# $earlier is the instance's entry in state.ended, or null.
def advance($inst; $cond; $now; $earlier):
  if $cond != null then
    ($inst.phase // null) as $was
    | ($inst // (if $earlier == null then {} else {firedAt: $earlier.firedAt, toldPersonAt: $earlier.toldPersonAt} end)
              + { alert: $cond.rule.alert, labels: $cond.labels, phase: "pending",
                activeSince: $now, firingPostedAt: null, lastPostedAt: null })
    | . + { severity: $cond.rule.severity, for: $cond.rule.for,
            summary: ($cond.rule.annotations.summary // ""),
            attributed: ((($cond.rule.attribution // []) | length) > 0),
            value: $cond.value, database: $cond.rule.database, lastSeen: $now, absenceFrom: $now,
            audience: ($cond.rule.audience // "person"), tellPersonAfter: $cond.rule.tellPersonAfter,
            tellNow: ($cond.tellNow == true), once: ($cond.rule.once == true), said: $cond.said }
      + (($cond.rule.annotations // {}) | if has("resolved") then { resolvedSummary: .resolved } else {} end)
    | if .phase == "resolved" then .phase = "firing" else . end
    | if .phase == "pending" and (($now - .activeSince) >= .for
        or ($cond.fireNow != null and $cond.fireNow >= .activeSince - fire_now_slack)) then .phase = "firing" else . end
    | if .phase == "firing" and $was != "firing" then
        .firedAt = (if $was == "resolved" and $now - (.resolvedAt // 0) > episode_gap then $now else .firedAt // $now end)
        | del(.resolvedAt)
      else . end
  elif $inst == null then null
  elif $inst.phase == "pending" then null
  elif $inst.phase == "firing" then
    ((if $inst | has("absenceFrom") then $inst.absenceFrom else $inst.lastSeen end) // $now) as $from
    | if ($now - $from) >= resolve_after then
        if ($inst.severity == "info" and $inst.resolvedSummary == null) or $inst.firingPostedAt == null then null
        else $inst | .phase = "resolved" | .resolvedAt = $now end
      else $inst | .absenceFrom = $from end
  else $inst
  end;

def unrecorded($inst; $now): $inst.recorded != true and $now - $inst.firedAt >= recorded_within;

def for_person($inst; $now):
  $inst.audience != "agents" or $inst.tellNow == true
  or $now - $inst.firedAt >= $inst.tellPersonAfter or $inst.often != null or unrecorded($inst; $now);

# Posted only because its row is missing from the store.
def unshown($inst; $now): for_person($inst; $now) and (for_person($inst + {recorded: true}; $now) | not);

def due_kind($inst; $now):
  if $inst.phase == "firing" and $inst.firingPostedAt == null then
    if for_person($inst; $now) then "firing" else empty end
  elif $inst.phase == "firing" and $inst.severity == "critical" and $inst.once != true and ($now - $inst.lastPostedAt) >= repost_every then "repost"
  elif $inst.phase == "resolved" and ($inst.audience != "agents" or $now - $inst.resolvedAt >= episode_gap) then "resolved"
  else empty end;

def span: if . < 7200 then "\(. / 60 | floor) min" elif . < 172800 then "\(. / 3600 | floor) h" else "\(. / 86400 | floor) days" end;

# In a post for a person; run under TZ=America/New_York.
def clock: strflocaltime("%-I:%M %p ET");

# Why an alert for agents is posted to a person, for the text of the post.
def late_text($due; $now):
  if $due[0].kind != "firing" or $due[0].inst.audience != "agents" then empty
  elif ($due | length) == 1 and $due[0].inst.often != null and $now - $due[0].inst.firedAt < $due[0].inst.tellPersonAfter then
    "It has begun \($due[0].inst.often.times) times since \($due[0].inst.often.since | clock)."
  else ($now - ([$due[].inst.firedAt] | min)) as $open
    | select($open >= 60)
    | (if ($due | length) > 1 then "The oldest" else "It" end) + " has stood open for \($open | span)."
  end;

def post_for($id; $inst; $kind; $observations; $now):
  ($inst.labels.host_name // "") as $host
  | { title: title($kind; $inst.alert;
            if $inst.alert == "StoreQueryFailing" then ($inst.labels.database // $host) else $host end),
      priority: priority_of($inst.severity),
      message: ( [ (if $kind == "resolved" then $inst.resolvedSummary // $inst.summary else $inst.summary end),
                   late_text([{inst: $inst, kind: $kind}]; $now),
                   (if $inst.alert == "StoreQueryFailing" then "the store did not answer queries on \($inst.labels.database // "?")" else empty end),
                   (if $kind != "resolved" and $inst.said != null then $inst.said
                    else ($inst | label_text), (if $kind != "resolved" then "value \($inst.value)" else empty end) end),
                   (if $kind != "resolved" and $inst.attributed and $host != ""
                    then ($observations.attribution[$host] // "attribution unavailable") else empty end) ]
                 | map(select(. != "")) | join("\n") ),
      key: { kind: $kind, ids: [$id] } };

# One post for `$due`, [{id, inst, kind}] of one rule and one kind, kept under
# ntfy's 4,096 bytes, past which a message arrives as an attachment. A critical
# rule's names every subject that fits; another's the first ones with their
# values.
def group_post($due; $now):
  $due[0] as $first
  | ($due | length) as $count
  | ([$due[].inst.labels.host_name // ""] | unique | if length == 1 then .[0] else "" end) as $host
  | def more($shown): if $count > $shown then "and \($count - $shown) more, on the dashboard \"Alerts\"" else empty end;
  [ (if $first.kind == "resolved" then $first.inst.resolvedSummary // $first.inst.summary else $first.inst.summary end),
    late_text($due; $now),
    "\($count) at once:" ] as $head
  | { title: (title($first.kind; $first.inst.alert; $host) + " (\($count))"),
      priority: priority_of($first.inst.severity),
      message: ( $head
                 + ( if $first.inst.severity == "critical" then
                       ( reduce ($due[].inst | subject) as $name ({names: [], bytes: ($head | join("\n") | utf8bytelength), full: false};
                           .bytes += ($name | utf8bytelength) + 2
                           | if .full or .bytes > message_bytes then .full = true else .names += [$name] end)
                         | .names ) as $names
                       | [($names | join(", ")), more($names | length)]
                     else
                       [ $due[:group_shown][] | .kind as $kind | .inst
                         | subject + (if $kind == "resolved" then "" else ": \(.value)" end)
                         | gsub("\n"; " ")
                         | if length > group_line then .[:group_line] + "…" else . end ]
                       + [ more(group_shown) ]
                     end )
                 | map(select(. != "")) | join("\n") ),
      key: { kind: $first.kind, ids: [$due[].id] } };

# One post for all alerts for agents whose rows are missing from the store.
def unshown_post($due; $out):
  ($due | length) as $count
  | { title: "[FIRING] Alerts for agents (\($count))",
      priority: (if any($due[].inst; .severity != "info") then "default" else "low" end),
      message: ( [ ( if $out == null or ($out.to != null and $out.to < ([$due[].inst.firedAt] | min)) then "The store answers but does not show"
                     elif $out.to == null then "The store has not answered since \($out.from | clock)"
                     else "The store did not answer from \($out.from | clock) to \($out.to | clock)" end )
                   + (if $out == null or ($out.to != null and $out.to < ([$due[].inst.firedAt] | min)) then " these alerts" else "" end)
                   + ", so the agents were not told of them:" ]
                 + [ $due[:group_shown][] | .inst
                     | "\(.alert) \(subject): \(.value)" | gsub("\n"; " ")
                     | if length > group_line then .[:group_line] + "…" else . end ]
                 + (if $count > group_shown then ["and \($count - group_shown) more, on the dashboard \"Alerts\""] else [] end)
                 | join("\n") ),
      key: { kind: "firing", ids: [$due[].id] } };

# The post that takes the place of one ntfy keeps refusing for itself. Its text
# is fixed but for the rule's name, so nothing in it can be what ntfy refuses.
def replacement_post($due):
  $due[0] as $first
  | { title: title($first.kind; $first.inst.alert; ""),
      priority: priority_of($first.inst.severity),
      message: "The full text of this alert could not be sent. The dashboard \"Alerts\" shows what it is about.",
      key: { kind: $first.kind, ids: [$due[].id] } };

def posts_of($all; $observations; $out; $now):
  [ $all[] | select(.kind == "firing" and .inst.refused == null and unshown(.inst; $now)) ] as $unshown
  | [ (if $unshown == [] then empty else unshown_post($unshown; $out) end),
      (($all - $unshown) | map(.replaced = (.inst.refused.kind == .kind and .inst.refused.times >= refused_enough))
    | group_by([.inst.alert, .kind, .replaced])[]
    | if .[0].replaced then replacement_post(.)
      elif length > group_above then group_post(.; $now)
      else .[] | post_for(.id; .inst; .kind; $observations; $now) end) ]
  | sort_by({ high: 0, default: 1, low: 2 }[.priority]);

# One transition-file record. rule, instance and fired_at name the episode;
# fired_at is absent for an instance from a state written before firedAt
# existed, and told_person_at while no person was sent the episode.
def event($inst; $state; $now):
  ($inst.toldPersonAt // $inst.firingPostedAt) as $told
  | { rule: $inst.alert,
    instance: ($inst | label_key), audience: ($inst.audience // "person"),
    severity: $inst.severity, state: $state, ts: ($now | todate) }
  + (if $inst.labels.host_name != null then {host: $inst.labels.host_name} else {} end)
  + (if $inst.firedAt != null then {fired_at: ($inst.firedAt | todate)} else {} end)
  + (if $told != null then {told_person_at: ($told | todate)} else {} end);

def budget_post($state; $observations; $now):
  ( [ $state.firings[] | {key: "\(.alert) \(.host)", host} ]
    + [ ($observations.failedLog // [])[] | select(.at > $now - budget_window)
        | {key: "FAILED \(.unit) \(.host)", host} ] ) as $all
  | ($all | length) as $total
  | [ budget_hosts | to_entries[] | . as $limit
      | select(([ $all[] | select(.host == $limit.key) ] | length) > $limit.value) ] as $laptops
  | if ($total > budget_fleet or ($laptops | length) > 0)
       and ($state.budgetPostedAt == null or ($now - $state.budgetPostedAt) >= budget_window)
    then ( $all | group_by(.key) | map({key: .[0].key, count: length}) | sort_by(-.count, .key) | .[0] ) as $top
      | [ { title: "[FIRING] AlertBudgetExceeded",
            priority: "default",
            message: "\($total) FIRING posts and failure notices in 24 h exceed the alert budget (10 fleet-wide, 3 per laptop); most firings: \($top.key) (\($top.count)). Nothing is suppressed; review the threshold.",
            key: { kind: "budget", ids: ["AlertBudgetExceeded"] } } ]
    else [] end;

def transition($observations; $now; $rules):
  normalize_state
  | .firings |= map(select(.at > $now - budget_window))
  | .ended |= with_entries(select(.value.at >= $now - episode_gap))
  | .begun |= with_entries(select(.value.times | length > 0) | select(.value.times[-1] >= $now - .value.within))
  | .storeOut |= ( if store_failed($observations; "devloop") or ($observations | has("recorded") and .recorded == null)
                   then (if . != null and .to == null then . else {from: $now, to: null} end)
                   elif . != null and .to == null then .to = $now
                   else . end )
  | . as $state
  | ( conditions($observations; $rules; $state.hosts; $state.instances; $now)
      | map({key: instance_id(.rule.alert; .labels), value: .}) | from_entries ) as $conds
  | ( [ ($state.instances | keys[]), ($conds | keys[]) ] | unique ) as $ids
  | ( reduce $ids[] as $id ({};
        $state.instances[$id] as $inst
        | $conds[$id] as $cond
        | if frozen(($inst // {alert: $cond.rule.alert, labels: $cond.labels, database: $cond.rule.database}); $observations; $rules) then
            (if $inst == null then . else .[$id] = ($inst | .absenceFrom = null) end)
          else
            # A pending instance frozen on the previous run counts its `for`
            # from this run: the store answers a sleeping host's last sample
            # for its lookback, so a condition seen then never held while the
            # host was awake (design D10). Frozen runs leave absenceFrom null.
            ( if $inst != null and $inst.phase == "pending" and ($inst | has("absenceFrom")) and $inst.absenceFrom == null
              then $inst | .activeSince = $now else $inst end ) as $thawed
            | advance($thawed; $cond; $now; $state.ended[$id]) as $next
            | if $next == null then . else .[$id] = ($next
                | if .audience == "agents" and .phase == "firing" and .recorded != true
                     and (. as $i | ($i | label_key) as $key
                          | any(($observations.recorded // [])[]; .rule == $i.alert and .instance == $key and .ts >= $i.firedAt))
                  then .recorded = true else . end) end
          end) ) as $advanced
  | ( reduce ( $ids[] | select($advanced[.].audience == "agents" and $advanced[.].phase == "firing"
                               and ($state.instances[.].phase // null) != "firing") ) as $id ($state.begun;
        $advanced[$id].tellPersonAfter as $within
        | .[$id] = {within: $within, times: ([(.[$id].times // [])[] | select(. > $now - $within)] + [$now])}) ) as $begun
  | ( reduce ( $ids[] | select($begun[.] != null and $begun[.].times[-1] == $now and ($begun[.].times | length) > often_above) ) as $id ($advanced;
        .[$id].often = {times: ($begun[$id].times | length), since: $begun[$id].times[0]}) ) as $instances
  | [ $ids[] as $id
      | $state.instances[$id] as $prev
      | $instances[$id] as $cur
      | if ($cur.phase // null) == "firing" and ($prev.phase // null) != "firing" then {id: $id, inst: $cur, state: "fired"}
        elif ($prev.phase // null) == "firing" and ($cur == null or $cur.phase == "resolved") then {id: $id, inst: $prev, state: "resolved"}
        else empty end ] as $changes
  | ( $state
      | .instances = $instances
      | .begun = $begun
      | reduce ($changes[] | select(.state == "resolved")) as $c (.; .ended[$c.id] =
          {at: $now, firedAt: $c.inst.firedAt, toldPersonAt: ($c.inst.toldPersonAt // $c.inst.firingPostedAt)})
      | .lastRun = $now
      | if store_failed($observations; reporting_database($rules)) then .
        else .hosts += (reduce ($observations.reporting // [])[] as $h ({}; .[$h] = $now)) end
      | reduce ((rule_named($rules; "RuleSignalMissing") // {}).alwaysOn // [])[] as $h (.; .hosts[$h] //= $now) ) as $next
  | { state: $next,
      posts: ( posts_of([ $ids[] as $id
                          | $instances[$id] as $inst
                          | select($inst != null)
                          | select(frozen($inst; $observations; $rules) | not)
                          | {id: $id, inst: $inst, kind: due_kind($inst; $now)} ]; $observations; $next.storeOut; $now)
               + budget_post($next; $observations; $now) ),
      events: [ $changes[] | event(.inst; .state; $now) ] };

# The `told` records of the episodes that $post, before mark_posted, brings to
# a person for the first time. Their ts is a second past the run's:
# alert_event keeps one row per rule, instance and ts, and `fired` may have the
# run's.
def told_events($post):
  normalize_state
  | .lastRun as $t
  | [ $post.key | select(.kind == "firing") | .ids[] ] as $ids
  | [ .instances[$ids[]] | select(. != null and .toldPersonAt == null)
      | event(.toldPersonAt = $t; "told"; $t + 1) ];

def mark_posted($post):
  normalize_state
  | .lastRun as $t
  | if $post.key.kind == "firing" or $post.key.kind == "repost" then
      [ $post.key.ids[] as $id | .instances[$id] | select(. != null) ] as $told
      | reduce ($post.key.ids[] as $id | select(.instances[$id] != null) | $id) as $id (.;
          .instances[$id] |= (.firingPostedAt = (.firingPostedAt // $t) | .lastPostedAt = $t
            | .toldPersonAt = (.toldPersonAt // .firingPostedAt) | del(.refused))
          | del(.begun[$id]))
      | if $told == [] or $told[0].severity == "info" then .
        else .firings += [ {at: $t, alert: $told[0].alert,
                            host: ([$told[].labels.host_name // ""] | unique | if length == 1 then .[0] else "" end)} ] end
    elif $post.key.kind == "resolved" then reduce $post.key.ids[] as $id (.; del(.instances[$id]))
    elif $post.key.kind == "budget" then .budgetPostedAt = $t
    else . end;

# ntfy refused $post for itself. The count is per kind, so an alert's end is
# tried in full again after its beginning was refused.
def mark_refused($post):
  normalize_state
  | reduce ($post.key.ids[] as $id | select(.instances[$id] != null) | $id) as $id (.;
      .instances[$id] |= (.refused = { kind: $post.key.kind,
        times: ((if .refused.kind == $post.key.kind then .refused.times else 0 end) + 1) }));
