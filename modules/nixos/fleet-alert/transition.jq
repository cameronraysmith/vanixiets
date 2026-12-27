# Alert-instance transition for fleet-alert (ADR-009 items 3-7, 17, R9.1;
# design D11, D15; tasks.md 4.2).
#
# Pure: the input is the state (null or {} on a first run), and
# transition($observations; $now; $rules) returns {state, posts, events};
# nothing here reads a clock, a file or the environment, except in_window,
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
# v20); it resolves once the host reports again. Posts carry no topic; the
# caller adds it. The caller posts in order and applies mark_posted($post)
# to the saved state
# after each successful post, so a failed post or a killed run leaves the
# difference for the next run. `events` are the run's alert
# transitions, from the state difference alone: `fired` when an instance's
# phase becomes firing, which also sets its firedAt, and `resolved` when a
# firing instance becomes resolved or is deleted without a RESOLVED post (an
# info instance without a `resolved` text, or one never posted). The evaluator appends them to its
# transition file. modules/checks/fleet-alert/model.py is
# the reference model the property test compares this file with.

def resolve_after: 300;
def repost_every: 86400;
def absent_after: 600;
def budget_window: 86400;
def budget_fleet: 10;
def budget_hosts: { stibnite: 3, pyrite: 3 };

def priority_of($severity):
  { critical: "high", warning: "default", info: "low" }[$severity] // "default";

def instance_id($alert; $labels):
  [$alert, ($labels | to_entries | sort_by(.key))] | tojson;

def normalize_state:
  { instances: {}, hosts: {}, firings: [], budgetPostedAt: null, lastRun: null } + (. // {});

def title($kind; $alert; $host):
  "[\(if $kind == "resolved" then "RESOLVED" else "FIRING" end)] \($alert)"
  + (if $host == "" then "" else " \($host)" end);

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

def conditions($observations; $rules; $hosts; $now):
  ( rule_named($rules; "StoreQueryFailing") as $failing
    | if $failing == null then []
      else [ store_errors($observations) | .[] | {rule: $failing, labels: {database: .}, value: "1"} ] end )
  + [ $rules[] | . as $r
      | select(store_failed($observations; database_of($r)) | not)
      | select(has("expr")
               or ((internal_rule($r.alert) | not) and (($observations.results // {}) | has($r.alert))))
      | select(($r.window == null) or ($observations.windows[$r.alert] == true))
      | ($observations.results[$r.alert] // [])[]
      | {rule: $r, labels: (.labels | del(.__name__)), value: (.value | tostring)} ]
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

def advance($inst; $cond; $now):
  if $cond != null then
    ($inst.phase // null) as $was
    | ($inst // { alert: $cond.rule.alert, labels: $cond.labels, phase: "pending",
                activeSince: $now, firingPostedAt: null, lastPostedAt: null })
    | . + { severity: $cond.rule.severity, for: $cond.rule.for,
            summary: ($cond.rule.annotations.summary // ""),
            attributed: ((($cond.rule.attribution // []) | length) > 0),
            value: $cond.value, database: $cond.rule.database, lastSeen: $now, absenceFrom: $now }
      + (($cond.rule.annotations // {}) | if has("resolved") then { resolvedSummary: .resolved } else {} end)
    | if .phase == "resolved" then .phase = "firing" else . end
    | if .phase == "pending" and ($now - .activeSince) >= .for then .phase = "firing" else . end
    | if .phase == "firing" and $was != "firing" then .firedAt = $now else . end
  elif $inst == null then null
  elif $inst.phase == "pending" then null
  elif $inst.phase == "firing" then
    ((if $inst | has("absenceFrom") then $inst.absenceFrom else $inst.lastSeen end) // $now) as $from
    | if ($now - $from) >= resolve_after then
        if ($inst.severity == "info" and $inst.resolvedSummary == null) or $inst.firingPostedAt == null then null
        else $inst | .phase = "resolved" end
      else $inst | .absenceFrom = $from end
  else $inst
  end;

def post_for($id; $inst; $now; $observations):
  ($inst.labels.host_name // "") as $host
  | ( if $inst.phase == "firing" and $inst.firingPostedAt == null then "firing"
      elif $inst.phase == "firing" and $inst.severity == "critical" and ($now - $inst.lastPostedAt) >= repost_every then "repost"
      elif $inst.phase == "resolved" then "resolved"
      else empty end ) as $kind
  | { title: title($kind; $inst.alert;
            if $inst.alert == "StoreQueryFailing" then ($inst.labels.database // $host) else $host end),
      priority: priority_of($inst.severity),
      message: ( [ (if $kind == "resolved" then $inst.resolvedSummary // $inst.summary else $inst.summary end),
                   (if $inst.alert == "StoreQueryFailing" then "the store did not answer queries on \($inst.labels.database // "?")" else empty end),
                   ($inst.labels | to_entries | map("\(.key)=\(.value)") | join(", ")),
                   (if $kind != "resolved" then "value \($inst.value)" else empty end),
                   (if $kind != "resolved" and $inst.attributed and $host != ""
                    then ($observations.attribution[$host] // "attribution unavailable") else empty end) ]
                 | map(select(. != "")) | join("\n") ),
      key: { kind: $kind, id: $id } };

# One transition-file record. instance is the label set as sorted k=v pairs;
# fired_at, on a resolution, is when the instance started firing, absent for
# an instance from a state written before firedAt existed.
def event($inst; $state; $now):
  { rule: $inst.alert,
    instance: ($inst.labels | to_entries | sort_by(.key) | map("\(.key)=\(.value)") | join(",")),
    severity: $inst.severity, state: $state, ts: ($now | todate) }
  + (if $inst.labels.host_name != null then {host: $inst.labels.host_name} else {} end)
  + (if $state == "resolved" and $inst.firedAt != null then {fired_at: ($inst.firedAt | todate)} else {} end);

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
            key: { kind: "budget", id: "AlertBudgetExceeded" } } ]
    else [] end;

def transition($observations; $now; $rules):
  normalize_state
  | .firings |= map(select(.at > $now - budget_window))
  | . as $state
  | ( conditions($observations; $rules; $state.hosts; $now)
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
            | advance($thawed; $cond; $now) as $next
            | if $next == null then . else .[$id] = $next end
          end) ) as $instances
  | ( $state
      | .instances = $instances
      | .lastRun = $now
      | if store_failed($observations; reporting_database($rules)) then .
        else .hosts += (reduce ($observations.reporting // [])[] as $h ({}; .[$h] = $now)) end
      | reduce ((rule_named($rules; "RuleSignalMissing") // {}).alwaysOn // [])[] as $h (.; .hosts[$h] //= $now) ) as $next
  | { state: $next,
      posts: ( [ $ids[] as $id
                 | $instances[$id] as $inst
                 | select($inst != null)
                 | select(frozen($inst; $observations; $rules) | not)
                 | post_for($id; $inst; $now; $observations) ]
               + budget_post($next; $observations; $now) ),
      events: [ $ids[] as $id
                | $state.instances[$id] as $prev
                | $instances[$id] as $cur
                | if ($cur.phase // null) == "firing" and ($prev.phase // null) != "firing" then event($cur; "fired"; $now)
                  elif ($prev.phase // null) == "firing" and ($cur == null or $cur.phase == "resolved") then event($prev; "resolved"; $now)
                  else empty end ] };

def mark_posted($post):
  normalize_state
  | .lastRun as $t
  | if $post.key.kind == "firing" or $post.key.kind == "repost" then
      .instances[$post.key.id] as $inst
      | if $inst == null then .
        else .instances[$post.key.id] = ($inst | .firingPostedAt = (.firingPostedAt // $t) | .lastPostedAt = $t)
          | if $inst.severity == "info" then .
            else .firings += [ {at: $t, alert: $inst.alert, host: ($inst.labels.host_name // "")} ] end
        end
    elif $post.key.kind == "resolved" then del(.instances[$post.key.id])
    elif $post.key.kind == "budget" then .budgetPostedAt = $t
    else . end;
