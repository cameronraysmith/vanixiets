# Fleet alert evaluator (ADR-009 Decision items 1-8, 10, 14, 17; R9.1, R9.5;
# design D11-D16, D18; tasks.md 4.3, 4.4).
#
# fleet-alert.timer starts fleet-alert.service every minute. The evaluator
# reads its configuration from the JSON at FLEET_ALERT_CONFIG. It queries
# the store one query at a time as `regulator`, each rule in its own
# `database` and `language` (stand-up-devloop-collection design D2): PromQL
# to /v1/prometheus/api/v1/query with x-greptime-db-name, SQL as POST
# /v1/sql?db=<database> with the form field sql. Each query has the password
# from $CREDENTIALS_DIRECTORY/regulator-password, passed to curl on stdin as
# modules/lib/greptimedb-envelope.nix does, and --max-time
# queryTimeoutSec. A failed query, or the passing of queryDeadlineSec, ends
# querying of that database for the run while other databases' queries
# continue (review F7); the failed databases reach transition.jq as
# storeErrors. That freezes the instances on them and, after 3 min, raises
# one StoreQueryFailing per database. A rule with `tableMayBeAbsent` whose
# table the store does not know has no row instead.
#
# The evaluator reads the notifier's failed.log, applies transition.jq's pure
# transition to state.json and writes the state. It then appends the run's
# alert transitions to the transition file (magnetite's collector ships it
# into devloop.alert_event). After that it posts the heartbeat at priority
# min, then posts each alert through ntfy-send to the configured topic;
# ntfy-send reads the alerter token from NTFY_TOKEN_FILE. The evaluator
# records each successful post with mark_posted, writing the state through a
# temporary file and a rename. The next run retries what is unposted.
# - HTTP 429 (rate limit), or postDeadlineSec, ends the posting. After
#   any other failure the rest is still sent.
# - What these or a post without an answer leave unsent does not fail the run
#   at once, because its failure notice would join the burst, and a deploy cuts
#   the way to ntfy for seconds. The run fails once posts have waited
#   heartbeatGraceSec in runs that sent none.
# - A post that ntfy refuses for itself (another 4xx) fails the run; after a
#   few refusals transition.jq puts one in its place that ntfy can take.
# A run whose heartbeat fails posts nothing else and
# fails only once heartbeatGraceSec passed without an accepted one. A relay or
# a network that restarts therefore does not fail the unit, and one that stays
# away fails it well before the dead-man's 10 min window is empty. A run with a
# store error that posts its heartbeat exits 0.
# - A run that a busy host holds up is ended by fleet-alert-bounded before
#   TimeoutStartSec, and the next one goes on from the state on disk. That
#   fails the unit only once no run has ended by itself for boundQuietSec.
#
# A rule's window is evaluated under TZ=<window zone> with the tz database at
# TZDIR, for that rule only, and the times in the posts are New York's; the
# host's time zone is not used. FLEET_ALERT_NOW, set only by
# checks.x86_64-linux.fleet-alert, replaces the clock.
#
# Site-neutral and free of clan vars, as modules/nixos/greptimedb.nix is:
# the host sets tokenFile and regulatorPasswordFile. The rules come from
# fleet-alert/rules.nix with the host's services.observability-notify.units,
# Gitea's account where the host runs Gitea, and the declared login set
# substituted into SshLoginWithUndeclaredKey at build time
# (fleetAlertDeclaredLogins).
# The check runs flake.lib.fleetAlertEvaluator, the same function, against a
# fixture server with a recording ntfy-send. R9.5 is an assertion below:
# fleet-alert.service runs with MemoryMax = 64M, and a run's worst case,
# max(query deadline + heartbeat, post deadline) + one post + the notifier's
# ExecStartPost post, ends before TimeoutStartSec, which ends before the
# timer's next run.
# The kill order (evaluator 900, store 500, collector 300, this unit 0) is
# asserted by magnetite's configuration, which holds all four.
#
# With services.fleet-alert.deadman.enable, fleet-deadman.timer runs
# fleet-deadman.service every 5 min on the ntfy host. Each run first
# publishes anonymously to the heartbeat topic on ntfy's own listener and
# fails unless ntfy answers 403 (R9.4). It then polls the topic's last
# 10 min and applies transition.jq to the single rule AlertEvaluatorSilent,
# keeping /var/lib/fleet-deadman/state.json. It posts through ntfy-send
# with the alerter credential. The host lists fleet-deadman in
# services.observability-notify.units, so a failed run reaches fleet-alerts
# through the notifier. Assertions below hold R9.4's premise on that host:
# ntfyUrl is ntfy's listener, and ntfy's auth-access refuses an anonymous
# write to both fleet topics, lets alerter write them, and decides no
# host-named topic. flake.lib.fleetAlertDeadmanConfig renders the dead-man's
# configuration, from the option defaults when the check calls it.
{ config, lib, ... }:
let
  flakeLib = config.flake.lib;
  transitionJq = ./fleet-alert/transition.jq;
  jqLib =
    pkgs: transition:
    pkgs.linkFarm "fleet-alert-jq" [
      {
        name = "transition.jq";
        path = transition;
      }
    ];

  # The evaluator's configuration `config` with SshLoginWithUndeclaredKey's
  # placeholder replaced by the declared login set, the VALUES rows in the
  # file `rows`, at build time: the set is a derivation's output, which
  # evaluation never reads. Every other rule passes through jq unchanged.
  # The build fails unless the set holds rows and exactly one rule holds the
  # placeholder exactly once. `program` and `placeholder` are in passthru,
  # so checks.x86_64-linux.fleet-alert can run the program on the inputs it
  # must refuse.
  fleetAlertDeclaredLogins =
    pkgs:
    {
      config,
      rows,
      placeholder ? (flakeLib.fleetAlertRules { inherit lib; }).declaredLoginsPlaceholder,
    }:
    let
      program = pkgs.writeText "fleet-alert-declared-logins.jq" ''
        ($rows | sub("\\s+$"; "")) as $set
        | if ($set | test("^\\(")) then . else error("the declared login set holds no VALUES row") end
        | [.rules[] | select((.expr // "") | contains($p))] as $holding
        | if ($holding | length) == 1 and ($holding[0].expr | split($p) | length) == 2 then .
          else error("exactly one rule must hold \($p) exactly once; \($holding | length) rules hold it") end
        | .rules |= map(if (.expr // "") | contains($p) then .expr |= (split($p) | join($set)) else . end)
      '';
    in
    pkgs.runCommand "fleet-alert-config.json"
      {
        nativeBuildInputs = [ pkgs.jq ];
        passthru = { inherit program placeholder; };
      }
      ''
        jq -c --arg p ${lib.escapeShellArg placeholder} --rawfile rows ${rows} -f ${program} ${config} > $out
      '';

  # The rows of the declared attach keys. With none, as after the last one is
  # withdrawn, a row that equals no attach keeps the rule valid, so it reports
  # every attach and magnetite still builds.
  ternAttachRows =
    pkgs: envelope:
    if envelope == [ ] then
      pkgs.writeText "tern-attach-rows" "('', '', '', '', false, false)\n"
    else
      pkgs.login-envelope-fingerprints.rowsOf envelope;

  fleetAlertEvaluator =
    pkgs:
    {
      ntfySend,
      transition ? transitionJq,
    }:
    pkgs.writeShellApplication {
      name = "fleet-alert";
      runtimeInputs = [
        pkgs.coreutils
        pkgs.curl
        pkgs.jq
      ];
      # `$name` inside the jq programs is a jq variable, not a shell expansion.
      excludeShellChecks = [ "SC2016" ];
      text = ''
        config=''${FLEET_ALERT_CONFIG:?FLEET_ALERT_CONFIG is unset}
        credentials=''${CREDENTIALS_DIRECTORY:?CREDENTIALS_DIRECTORY is unset}
        now=''${FLEET_ALERT_NOW:-$(date +%s)}
        export TZDIR=${pkgs.tzdata}/share/zoneinfo
        # The clock of the texts in transition.jq and nix-store-full.jq.
        export TZ=America/New_York
        jqlib=${jqLib pkgs transition}

        setting() {
          jq -er --arg key "$1" '.[$key]' "$config"
        }
        store_url=$(setting storeUrl)
        # system_memory_usage_bytes, which `reporting` reads, is queried in
        # RuleSignalMissing's database; the run fails without exactly one.
        reporting_database=$(jq -er '[.rules[] | select(.alert == "RuleSignalMissing") | .database]
          | if length == 1 then .[0] else error("the rules must list RuleSignalMissing exactly once") end' "$config")
        user=$(setting user)
        query_timeout=$(setting queryTimeoutSec)
        query_deadline=$(setting queryDeadlineSec)
        post_deadline=$(setting postDeadlineSec)
        topic=$(setting topic)
        heartbeat_topic=$(setting heartbeatTopic)
        state_file=$(setting stateFile)
        failed_log=$(setting failedLog)
        heartbeat_file=$(setting heartbeatFile)
        heartbeat_grace=$(setting heartbeatGraceSec)
        # When a run first sent none of the posts it had; gone after one that
        # sent some or left none.
        waiting_file=$state_file.waiting

        work=$(mktemp -d)
        trap 'rm -rf "$work"' EXIT
        : > "$work/presence.jsonl"
        : > "$work/results.jsonl"
        : > "$work/tell-now.jsonl"
        : > "$work/told.jsonl"
        : > "$work/goes-on.jsonl"
        : > "$work/fire-now.jsonl"
        : > "$work/said.jsonl"
        echo '[]' > "$work/recorded.json"
        : > "$work/windows.jsonl"
        : > "$work/attribution.jsonl"

        # One query of a rule's language in a rule's database: promql as an
        # instant query with x-greptime-db-name, sql as POST
        # /v1/sql?db=<database> with the form field sql. The answer lands in
        # $work/body as a Prometheus vector. An SQL answer must be 200 with
        # exactly one output holding records with a `value` column. Each row
        # becomes one result with that column as its value and every other
        # column as a label (GreptimeTeam/greptimedb@v1.2.1
        # src/servers/src/http.rs:291-338, 395-400). Fails on a transport
        # error, a timeout, any other status or body, or when the query
        # deadline has passed; ask_store below turns a failure into the
        # failure of the query's database for the run. With MAY_BE_ABSENT true,
        # the store's answer for a table it does not know is one without a row.
        # Its words tell: the code beside them is 4001 for a plain query and
        # 3000, as for a wrong column, for a nested one (alert-rule-sql).
        # NAME says in a message
        # what was asked; the expression is never printed, since the last
        # line of a failed run goes to phones
        # (modules/lib/observability-notify-lines.nix).
        query() {
          local language=$1 database=$2 expr=$3 name=$4 may_be_absent=''${5:-false}
          local remaining status
          local -a request
          remaining=$((query_deadline - SECONDS))
          if [ "$remaining" -le 0 ]; then
            echo "fleet-alert: query deadline of ''${query_deadline}s reached" >&2
            return 1
          fi
          if [ "$remaining" -gt "$query_timeout" ]; then
            remaining=$query_timeout
          fi
          # curl reads the expression from a file: one that lists every check is
          # longer than Linux lets one argument be.
          printf %s "$expr" > "$work/query"
          case "$language" in
            promql)
              request=(--header "x-greptime-db-name: $database" --get --data-urlencode "query@$work/query"
                "$store_url/v1/prometheus/api/v1/query")
              ;;
            sql)
              request=(--url-query "db=$database" --data-urlencode "sql@$work/query" "$store_url/v1/sql")
              ;;
            *)
              printf 'fleet-alert: unknown query language %s for %s\n' "$language" "$name" >&2
              return 1
              ;;
          esac
          if ! status=$(printf 'user = "%s:%s"\n' "$user" "$(< "$credentials/regulator-password")" \
            | curl --config - --silent --show-error --max-time "$remaining" \
                --output "$work/answer" --write-out '%{http_code}' "''${request[@]}"); then
            printf 'fleet-alert: the query of %s failed\n' "$name" >&2
            return 1
          fi
          if [ "$may_be_absent" = true ] && [ "$status" = 400 ] && jq -e '.error // "" | contains("Table not found: ")' "$work/answer" > /dev/null; then
            echo '{"status": "success", "data": {"resultType": "vector", "result": []}}' > "$work/body"
            return 0
          fi
          if [ "$status" != 200 ]; then
            printf 'fleet-alert: HTTP %s for the query of %s\n' "$status" "$name" >&2
            return 1
          fi
          if [ "$language" = sql ]; then
            # No output where the answer is not one with records and a value.
            if ! jq -e 'if (.output | length) == 1 and (.output[0] | has("records"))
                and any(.output[0].records.schema.column_schemas[]; .name == "value")
              then .output[0].records as $records
              | [$records.schema.column_schemas[].name] as $columns
              | {status: "success", data: {resultType: "vector", result: [$records.rows[]
                  | [$columns, .] | transpose | map({key: .[0], value: .[1]}) | from_entries
                  | {metric: (del(.value) | map_values(tostring)), value: [null, (.value | tostring)]}]}}
              else empty end' "$work/answer" > "$work/body"; then
              printf 'fleet-alert: no single records answer with a value column for %s\n' "$name" >&2
              return 1
            fi
            return 0
          fi
          mv -f "$work/answer" "$work/body"
          if ! jq -e '.status == "success" and .data.resultType == "vector"' "$work/body" > /dev/null; then
            printf 'fleet-alert: HTTP %s for the query of %s\n' "$status" "$name" >&2
            return 1
          fi
        }

        # Databases whose queries failed this run, each followed by a space
        # (review F7); names come from the rule table and hold no space.
        failed_databases=""

        # ask_store LANGUAGE DATABASE EXPR NAME [MAY_BE_ABSENT]: query EXPR unless DATABASE has
        # already failed this run. A failed query marks DATABASE failed, so
        # its remaining rule, presence and attribution queries are skipped
        # while other databases' queries continue; once the query deadline
        # has passed every query fails, so a database not reached by then
        # counts as failed.
        ask_store() {
          if [[ " $failed_databases" == *" $2 "* ]]; then
            return 1
          fi
          if ! query "$1" "$2" "$3" "$4" "''${5:-false}"; then
            failed_databases+="$2 "
            printf 'fleet-alert: the store did not answer queries on %s; its instances are frozen this run\n' "$2" >&2
            return 1
          fi
        }

        # describe RULE: ask the `fireNow` and `facts` queries of a rule with
        # `goesOn`, and make its alert's text with `say`. $work/met holds the
        # answer of the rule's condition.
        describe() {
          local rule=$1 alert database language fact
          alert=$(jq -r .alert <<< "$rule")
          database=$(jq -r .database <<< "$rule")
          language=$(jq -r .language <<< "$rule")
          if ask_store "$language" "$database" "$(jq -r .fireNow <<< "$rule")" "$alert"; then
            jq -c --arg alert "$alert" '{alert: $alert, result: [.data.result[] | {labels: .metric, value: .value[1]}]}' \
              "$work/body" >> "$work/fire-now.jsonl"
          fi
          : > "$work/facts.jsonl"
          while IFS= read -r fact; do
            if ask_store "$language" "$database" "$(jq -r .value <<< "$fact")" "$alert"; then
              jq -c --argjson fact "$fact" '{key: $fact.key, value: [.data.result[] | {labels: .metric, value: .value[1]}]}' \
                "$work/body" >> "$work/facts.jsonl"
            else
              return 0
            fi
          done < <(jq -c '.facts | to_entries[]' <<< "$rule")
          if [ -s "$state_file" ]; then
            jq --arg alert "$alert" '[.instances[] | select(.alert == $alert)]' "$state_file" > "$work/known.json"
          else
            echo '[]' > "$work/known.json"
          fi
          jq -r .say <<< "$rule" > "$work/say.jq"
          jq -c --argjson now "$now" --slurpfile facts "$work/facts.jsonl" --slurpfile known "$work/known.json" '
            .result[] | (.labels.host_name // "") as $host
            | {host: $host, value, now: $now, facts: ($facts | from_entries),
               since: ([$known[0][] | select(.labels.host_name == $host) | .activeSince] | min // $now)}' "$work/met" \
            | while IFS= read -r fact; do
                jq -c --arg alert "$alert" --arg host "$(jq -r .host <<< "$fact")" --arg text "$(jq -r -f "$work/say.jq" <<< "$fact")" -n \
                  '{alert: $alert, host: $host, text: $text}'
              done >> "$work/said.jsonl"
        }

        # Queries, in this order:
        # - presence selectors, each in the database of the rule naming it, and
        #   system_memory_usage_bytes, what `reporting` reads, in RuleSignalMissing's;
        # - rule expressions, each in its rule's database and language;
        # - where a rule with `tellNow` answered a series, that query, in the
        #   rule's language and database;
        # - a rule's `goesOn`, and its `fireNow` and `facts` where one of the two
        #   conditions answered; `say` makes its text of the facts;
        # - which alerts have a row in alert_event, while an open alert for
        #   agents was not yet found there; without an answer none counts as
        #   found;
        # - attribution, in the attributing rule's database, for the hosts in
        #   the results of rules that name attribution queries.
        # A query whose database has failed is skipped and records nothing.
        collect() {
          local more tell_now selector database language rule alert expr window inside host name label attr_query
          local may_be_absent goes_on
          # Each field ends with a zero byte, so one jq reads all of them.
          while IFS= read -r -d "" selector && IFS= read -r -d "" database; do
            if ask_store promql "$database" "count by (host_name) ($selector)" "the signal $selector"; then
              jq -c --arg selector "$selector" \
                '{selector: $selector, hosts: [.data.result[].metric.host_name // empty]}' \
                "$work/body" >> "$work/presence.jsonl"
            fi
          done < <(jq --raw-output0 --arg reporting "$reporting_database" \
            '[{selector: "system_memory_usage_bytes", database: $reporting}]
              + [.rules[] | .database as $database | .presence[]? | {selector, database: $database}]
              | unique | .[] | .selector, .database' "$config")

          while IFS= read -r -d "" alert && IFS= read -r -d "" database && IFS= read -r -d "" language \
            && IFS= read -r -d "" window && IFS= read -r -d "" may_be_absent && IFS= read -r -d "" goes_on \
            && IFS= read -r -d "" tell_now && IFS= read -r -d "" expr && IFS= read -r -d "" rule; do
            if [ -n "$window" ]; then
              inside=$(TZ=$(jq -r .zone <<< "$window") jq -n -L "$jqlib" \
                --argjson window "$window" --argjson now "$now" \
                'include "transition"; in_window($window; $now)')
              jq -nc --arg alert "$alert" --argjson inside "$inside" \
                '{alert: $alert, inside: $inside}' >> "$work/windows.jsonl"
              if [ "$inside" != true ]; then
                continue
              fi
            fi
            if ask_store "$language" "$database" "$expr" "$alert" "$may_be_absent"; then
              jq -c --arg alert "$alert" \
                '{alert: $alert, result: [.data.result[] | {labels: .metric, value: .value[1]}]}' \
                "$work/body" >> "$work/results.jsonl"
              if [ -n "$goes_on" ]; then
                more=$(jq '.data.result | length' "$work/body")
                if ask_store "$language" "$database" "$goes_on" "$alert"; then
                  jq -c --arg alert "$alert" '{alert: $alert, result: [.data.result[] | {labels: .metric, value: .value[1]}]}' \
                    "$work/body" | tee -a "$work/goes-on.jsonl" > "$work/met"
                  if [ "$((more + $(jq '.result | length' "$work/met")))" -gt 0 ]; then
                    describe "$rule"
                  fi
                fi
                continue
              fi
              if [ -n "$tell_now" ] && jq -e '.data.result != []' "$work/body" > /dev/null \
                && ask_store "$language" "$database" "$tell_now" "$alert"; then
                jq -c --arg alert "$alert" '{alert: $alert, labels: [.data.result[].metric]}' \
                  "$work/body" >> "$work/tell-now.jsonl"
              fi
            fi
          done < <(jq --raw-output0 '.rules[] | select(has("expr"))
            | .alert, .database, .language, (.window // "" | if . == "" then . else tojson end),
              (.tableMayBeAbsent // false), ((.goesOn // "", .tellNow // "", .expr) | sub("\n+\\z"; "")), tojson' "$config")

          if [ -s "$state_file" ] && jq -e 'any(.instances[]; .audience == "agents" and .phase == "firing" and .recorded != true)' \
            "$state_file" > /dev/null; then
            if [[ " $failed_databases" != *" devloop "* ]] \
              && query sql devloop "$(setting recordedQuery)" "the open alerts for agents"; then
              jq -c '[.data.result[] | .metric + {ts: (.value[1] | tonumber)}]' "$work/body" > "$work/recorded.json"
            else
              echo null > "$work/recorded.json"
            fi
          fi

          while IFS= read -r host; do
            if ! [[ "$host" =~ ^[A-Za-z0-9._-]+$ ]]; then
              printf 'fleet-alert: no attribution for host label %q\n' "$host" >&2
              continue
            fi
            while IFS= read -r -d "" name && IFS= read -r -d "" label && IFS= read -r -d "" attr_query \
              && IFS= read -r -d "" database; do
              if ask_store promql "$database" "''${attr_query//<host>/$host}" "the attribution of $host"; then
                jq -c --arg host "$host" --arg name "$name" --arg label "$label" \
                  '{host: $host, name: $name, label: $label, result: .data.result}' \
                  "$work/body" >> "$work/attribution.jsonl"
              fi
            done < <(jq --raw-output0 '[.rules[] | .database as $database | .attribution[]? | . + {database: $database}] | unique | .[]
              | .name, .label // "", (.query | sub("\n+\\z"; "")), .database' "$config")
          done < <(jq -r --slurpfile results "$work/results.jsonl" '
            [.rules[] | select((.attribution // []) | length > 0) | .alert] as $attributed
            | [$results[] | select(.alert as $a | any($attributed[]; . == $a)) | .result[].labels.host_name // empty]
            | unique | .[]' "$config")
        }

        # As before review F7, a command other than a query failing inside
        # collect does not end the run; a failed query marks its database.
        collect || true
        store_errors=$(jq -cn --arg failed "$failed_databases" '$failed | split(" ") | map(select(. != "")) | unique')

        # A missing log is an empty one; an unreadable one fails the run, so
        # a permissions fault cannot undercount the notifier's posts (R9.1).
        if [ -e "$failed_log" ]; then
          if [ ! -r "$failed_log" ]; then
            echo "fleet-alert: $failed_log exists but cannot be read" >&2
            exit 1
          fi
          jq -R -s '[split("\n")[] | select(test("^[0-9]+ [^ ]+ [^ ]+$")) | split(" ")
            | {at: (.[0] | tonumber), unit: .[1], host: .[2]}]' "$failed_log" > "$work/failed.json"
        else
          echo '[]' > "$work/failed.json"
        fi

        jq -n --argjson storeErrors "$store_errors" \
          --slurpfile presence "$work/presence.jsonl" \
          --slurpfile results "$work/results.jsonl" \
          --slurpfile windows "$work/windows.jsonl" \
          --slurpfile tellNow "$work/tell-now.jsonl" \
          --slurpfile recorded "$work/recorded.json" \
          --slurpfile goesOn "$work/goes-on.jsonl" \
          --slurpfile fireNow "$work/fire-now.jsonl" \
          --slurpfile said "$work/said.jsonl" \
          --slurpfile attribution "$work/attribution.jsonl" \
          --slurpfile failed "$work/failed.json" '
          def mb: (tonumber / 1000000 | floor | tostring) + " MB";
          {
            storeErrors: $storeErrors,
            presence: ($presence | map({key: .selector, value: .hosts}) | from_entries),
            reporting: ([$presence[] | select(.selector == "system_memory_usage_bytes") | .hosts[]] | unique),
            results: ($results | map({key: .alert, value: .result}) | from_entries),
            tellNow: ($tellNow | map({key: .alert, value: .labels}) | from_entries),
            recorded: $recorded[0],
            goesOn: ($goesOn | map({key: .alert, value: .result}) | from_entries),
            fireNow: ($fireNow | map({key: .alert, value: .result}) | from_entries),
            said: ($said | group_by(.alert) | map({key: .[0].alert, value: (map({key: .host, value: .text}) | from_entries)}) | from_entries),
            windows: ($windows | map({key: .alert, value: .inside}) | from_entries),
            attribution: ($attribution | group_by(.host) | map({
              key: .[0].host,
              value: (map(.label as $l | "\(.name): " + (.result
                | map((if $l == "" then "" else (.metric[$l] // "?") + " " end) + (.value[1] | mb))
                | join(", "))) | join("\n"))
            }) | from_entries),
            failedLog: $failed[0]
          }' > "$work/observations.json"

        if [ -s "$state_file" ]; then
          cp "$state_file" "$work/state.json"
        else
          echo null > "$work/state.json"
        fi
        jq -n -L "$jqlib" --slurpfile state "$work/state.json" \
          --slurpfile observations "$work/observations.json" \
          --slurpfile config "$config" --argjson now "$now" --arg topic "$topic" '
          include "transition";
          $state[0] | transition($observations[0]; $now; $config[0].rules)
          | .posts |= map({topic: $topic} + .)' > "$work/result.json"

        save_state() {
          cat > "$state_file.tmp"
          mv -f "$state_file.tmp" "$state_file"
        }
        jq .state "$work/result.json" | save_state

        # The transitions follow the state that holds them and precede every
        # post, so a failed post cannot lose one; a run killed between the
        # state and this append does. A failed append fails the run at its
        # end, after its posts.
        unwritten=
        if ! jq -c '.events[]' "$work/result.json" >> "$(setting transitionFile)"; then
          unwritten=1
        fi

        # After the transitions, so the span never covers a run whose
        # transitions are not recorded. A missing or unreadable file begins a
        # new span, and a failed write costs no post. Runs up to 180 s apart
        # belong to one span, so a single failed run does not end it. No error
        # of the store shows that the loop over the rules stopped early, so
        # each rule must have a result or be outside its window.
        evaluated_file=$(setting evaluatedFile)
        unjudged=$(jq -r --slurpfile results "$work/results.jsonl" --slurpfile windows "$work/windows.jsonl" '
          [.rules[] | select(has("expr")) | .alert] - [$results[].alert] - [$windows[] | select(.inside == false) | .alert]
          | join(", ")' "$config") || unjudged="rules it could not count"
        if [ "$store_errors" = '[]' ] && [ -n "$unjudged" ]; then
          echo "fleet-alert: no query failed, but these rules were not evaluated: $unjudged" >&2
        fi
        if [ -z "$unwritten" ] && [ "$store_errors" = '[]' ] && [ -z "$unjudged" ]; then
          if { cat "$evaluated_file" 2> /dev/null || true; } | jq -n --argjson now "$now" '
              ((try (input | select(all(.since, .until; type == "number"))) catch null) // null) as $last
              | if $last == null then {since: $now, until: $now, before: null}
                elif $now - $last.until <= 180 then $last + {until: $now}
                else {since: $now, until: $now, before: $last.until} end' > "$evaluated_file.tmp" \
            && mv -f "$evaluated_file.tmp" "$evaluated_file"; then
            :
          else
            echo "fleet-alert: the file of the evaluated span could not be written" >&2
          fi
        fi

        if ! ${ntfySend} "ok $now" "$heartbeat_topic" -H "Priority: min"; then
          # The file holds when a heartbeat was last accepted, or first failed
          # where none was.
          [ -s "$heartbeat_file" ] || echo "$now" > "$heartbeat_file"
          missing=$((now - $(< "$heartbeat_file")))
          echo "fleet-alert: heartbeat post failed; none accepted for ''${missing}s" >&2
          if [ "$missing" -ge "$heartbeat_grace" ]; then
            exit 1
          fi
          exit 0
        fi
        echo "$now" > "$heartbeat_file"

        sent=
        refused=
        left=
        while IFS= read -r post; do
          if [ "$SECONDS" -ge "$post_deadline" ]; then
            echo "fleet-alert: post deadline of ''${post_deadline}s reached; the rest waits for the next run" >&2
            left=1
            break
          fi
          title=$(jq -r .title <<< "$post")
          if status=$(${ntfySend} "$(jq -r .message <<< "$post")" "$(jq -r .topic <<< "$post")" \
            -H "Title: $title" -H "Priority: $(jq -r .priority <<< "$post")" -o /dev/null -w '%{http_code}'); then
            jq -c -L "$jqlib" --argjson post "$post" 'include "transition"; told_events($post)[]' "$state_file" >> "$work/told.jsonl"
            jq -L "$jqlib" --argjson post "$post" 'include "transition"; mark_posted($post)' "$state_file" | save_state
            sent=1
            continue
          fi
          # The rules' names and not the title, which holds labels.
          names=$(jq -r '[.key.ids[] | . as $id | try fromjson[0] catch $id] | unique | join(", ")' <<< "$post")
          printf 'fleet-alert: the post of %s failed (HTTP %s)\n' "$names" "''${status:-none}" >&2
          case "$status" in
            429)
              left=1
              break
              ;;
            4??)
              refused=1
              jq -L "$jqlib" --argjson post "$post" 'include "transition"; mark_refused($post)' "$state_file" | save_state
              ;;
            *) left=1 ;;
          esac
        done < <(jq -c '.posts[]' "$work/result.json")
        # A run killed before this line loses only the `told` records; the
        # `resolved` record of the same alert has that time as well.
        if ! cat "$work/told.jsonl" >> "$(setting transitionFile)"; then
          unwritten=1
        fi

        if [ "$store_errors" != '[]' ]; then
          printf 'fleet-alert: the store did not answer queries on %s; the instances on them are frozen\n' \
            "$(jq -r 'join(", ")' <<< "$store_errors")" >&2
        fi
        if [ -n "$left" ] && [ -z "$sent" ]; then
          [ -s "$waiting_file" ] || echo "$now" > "$waiting_file"
          waited=$((now - $(< "$waiting_file")))
          echo "fleet-alert: posts have waited for ''${waited}s" >&2
          if [ "$waited" -ge "$heartbeat_grace" ]; then
            exit 1
          fi
        else
          rm -f "$waiting_file"
        fi
        if [ -n "$unwritten" ]; then
          echo "fleet-alert: the transition file could not be written" >&2
        fi
        if [ -n "$refused$unwritten" ]; then
          exit 1
        fi
      '';
    };

  # fleet-alert-bounded LIMIT QUIET STAMP PROGRAM...: runs PROGRAM and ends it
  # after LIMIT seconds. STAMP holds when a run last ended by itself, whatever
  # its status, which is then this one's too. A run that had to be ended fails
  # only once QUIET seconds have passed since that time.
  fleetAlertBounded =
    pkgs:
    pkgs.writeShellApplication {
      name = "fleet-alert-bounded";
      runtimeInputs = [ pkgs.coreutils ];
      text = ''
        limit=$1 quiet=$2 stamp=$3
        shift 3
        code=0
        timeout --kill-after=1 "$limit" "$@" || code=$?
        now=$(date +%s)
        if [ "$code" = 0 ] || [ "$SECONDS" -lt "$limit" ]; then
          echo "$now" > "$stamp"
          exit "$code"
        fi
        [ -s "$stamp" ] || echo "$now" > "$stamp"
        ago=$((now - $(< "$stamp")))
        echo "fleet-alert: this run was ended after ''${limit}s; none has ended by itself for ''${ago}s" >&2
        [ "$ago" -lt "$quiet" ]
      '';
    };

  # AlertEvaluatorSilent (ADR-009 rule table; design D12): raised on the
  # dead-man's host when no heartbeat reached ntfy in the poll window. The
  # poll is its query, so it has no `expr`; transition.jq evaluates it from
  # the results entry the dead-man builds, and the single-rule list enables
  # neither StoreQueryFailing nor RuleSignalMissing.
  alertEvaluatorSilent = {
    alert = "AlertEvaluatorSilent";
    for = 0;
    severity = "critical";
    annotations.summary = "No fleet-heartbeat message reached ntfy in 10 min: the evaluator, its host or its path to ntfy is down, and no other alert can be sent.";
    presence = [ ];
    attribution = [ ];
  };

  # Raised by the dead-man from the status files of host-sampler receivers
  # on its host (modules/nixos/host-sampler/), so the silence of a sampled
  # host is reported by the same runs, state and posts as the evaluator's.
  hostStreamsSilent = {
    alert = "HostStreamsSilent";
    for = 0;
    severity = "critical";
    annotations.summary = "Neither samples nor echo replies from the host reached its host-sampler receiver within the receiver's silence window, and its samples did not end with a clean stop: the host is down, reset or hung. The receiver's records hold its last seconds.";
    presence = [ ];
    attribution = [ ];
  };

  # The defaults of the options below, and the dead-man's configuration
  # rendered from them, so checks.x86_64-linux.fleet-alert rehearses the
  # dead-man without evaluating a host (S3 review F3).
  defaults = {
    topic = "fleet-alerts";
    heartbeatTopic = "fleet-heartbeat";
    ntfyUrl = "http://[::1]:2586";
    evaluatorHost = "magnetite";
  };
  fleetAlertDeadmanConfig =
    {
      ntfyUrl ? defaults.ntfyUrl,
      topic ? defaults.topic,
      evaluatorHost ? defaults.evaluatorHost,
      heartbeatTopic ? defaults.heartbeatTopic,
      samplerStatusFiles ? [ ],
    }:
    {
      inherit
        ntfyUrl
        topic
        evaluatorHost
        heartbeatTopic
        ;
      window = "10m";
      stateFile = "/var/lib/fleet-deadman/state.json";
      rules = [ alertEvaluatorSilent ] ++ lib.optional (samplerStatusFiles != [ ]) hostStreamsSilent;
    }
    // lib.optionalAttrs (samplerStatusFiles != [ ]) { inherit samplerStatusFiles; };

  # ntfy 2.28.0's access decision (world assumption A38;
  # user/manager.go:702-735, user/manager_sqlite.go:90-96): one row decides,
  # rows for the user or `*` whose pattern matches, ordered user DESC,
  # pattern length DESC, write DESC. The decision is null when no row matches,
  # which leaves auth-default-access (cmd/serve.go:53).
  ntfyDecision =
    access: user: topic:
    let
      rows = lib.concatMap (
        entry:
        let
          parts = lib.splitString ":" entry;
          pattern = builtins.elemAt parts 1;
        in
        lib.optional
          (
            builtins.length parts == 3
            && builtins.elem (builtins.head parts) (
              lib.unique [
                user
                "*"
              ]
            )
            && builtins.match (builtins.replaceStrings [ "*" ] [ ".*" ] pattern) topic != null
          )
          {
            user = builtins.head parts;
            length = builtins.stringLength pattern;
            permission = builtins.elemAt parts 2;
          }
      ) access;
      writes =
        row:
        builtins.elem row.permission [
          "rw"
          "read-write"
          "wo"
          "write-only"
          "write"
        ];
      ordered = lib.sort (
        a: b:
        if a.user != b.user then
          a.user > b.user
        else if a.length != b.length then
          a.length > b.length
        else
          writes a && !writes b
      ) rows;
    in
    if ordered == [ ] then null else (builtins.head ordered).permission;

  # The external watch's ping (CAM-76, design D4, D5): one request to the
  # healthchecks.io URL that the curl configuration at
  # FLEET_DEADMAN_PING_CONFIG holds, read by curl on stdin so the URL, a
  # bearer credential, is on no argv. healthchecks.io answers 200 for an
  # unknown or rate-limited check too, so only the body "OK" counts.
  fleetDeadmanPing =
    pkgs:
    {
      curl ? lib.getExe pkgs.curl,
    }:
    pkgs.writeShellApplication {
      name = "fleet-deadman-ping";
      text = ''
        config="''${FLEET_DEADMAN_PING_CONFIG:?}"
        if ! answer=$(${curl} -sS --max-time 10 --retry 2 -K - < "$config"); then
          echo "fleet-deadman: external ping failed" >&2
          exit 1
        fi
        if [ "$answer" != OK ]; then
          echo "fleet-deadman: external ping answered '$answer', expected OK" >&2
          exit 1
        fi
        echo "fleet-deadman: external ping accepted"
      '';
    };

  # The dead-man (design D12, "Failure path"; ADR-009 item 9, R9.4), a
  # function so checks.x86_64-linux.fleet-alert runs it against a loopback
  # ntfy stand-in and a recording ntfy-send. Configuration comes from the
  # JSON file at FLEET_DEADMAN_CONFIG, the token from NTFY_TOKEN_FILE (the
  # unit sets it to its alerter-token credential), and time from
  # FLEET_ALERT_NOW when set, which only the check does.
  fleetAlertDeadman =
    pkgs:
    {
      ntfySend,
      ping ? null,
      transition ? transitionJq,
    }:
    pkgs.writeShellApplication {
      name = "fleet-deadman";
      runtimeInputs = [
        pkgs.coreutils
        pkgs.curl
        pkgs.jq
      ];
      text = ''
        config="''${FLEET_DEADMAN_CONFIG:?}"
        : "''${NTFY_TOKEN_FILE:?}"
        ntfy_url=$(jq -er .ntfyUrl "$config")
        heartbeat_topic=$(jq -er .heartbeatTopic "$config")
        window=$(jq -er .window "$config")
        topic=$(jq -er .topic "$config")
        state_file=$(jq -er .stateFile "$config")
        now="''${FLEET_ALERT_NOW:-$(date +%s)}"
        jqlib=${jqLib pkgs transition}
        # transition.jq writes its times under this zone.
        export TZDIR=${pkgs.tzdata}/share/zoneinfo
        export TZ=America/New_York

        # R9.4 (ADR-009): an anonymous publish to the heartbeat topic must be
        # refused with 403 (binwiederhier/ntfy@v2.28.0
        # server/server_middleware.go:153-171, server/errors.go:156). Any other
        # answer, or none (000), fails the unit before the poll, so OnFailure's
        # notifier reports it and an accepted probe never counts as a heartbeat.
        probe=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 \
          -d "fleet-deadman anonymous-publish probe" "$ntfy_url/$heartbeat_topic" || true)
        if [ "$probe" != 403 ]; then
          echo "fleet-deadman: R9.4: anonymous publish to $heartbeat_topic answered HTTP $probe, expected 403" >&2
          exit 1
        fi
        echo "fleet-deadman: R9.4 probe refused with HTTP 403"

        if ! poll=$(curl -sf --max-time 10 "$ntfy_url/$heartbeat_topic/json?poll=1&since=$window"); then
          echo "fleet-deadman: poll of $heartbeat_topic failed" >&2
          exit 1
        fi
        heartbeats=$(jq -s '[.[] | select(.event == "message")] | length' <<< "$poll")
        echo "fleet-deadman: $heartbeats heartbeat(s) on $heartbeat_topic in the last $window"

        # One instance of the first rule while the window is empty, labelled
        # with the evaluator's host, which counts as reporting so the
        # transition's host freeze never holds it. With samplerStatusFiles,
        # one HostStreamsSilent instance per sampled host whose status file
        # says it is silent and did not stop cleanly; a host whose file is
        # missing or unreadable is not reporting, so its instance is frozen
        # rather than resolved.
        statuses='[]'
        if jq -e 'has("samplerStatusFiles")' "$config" > /dev/null; then
          statuses=$(jq -r '.samplerStatusFiles[]' "$config" | while IFS= read -r file; do
            jq -c . "$file" 2> /dev/null || true
          done | jq -sc .)
        fi
        observations=$(jq -c --argjson heartbeats "$heartbeats" --argjson statuses "$statuses" '{
          storeErrors: [],
          results: ({(.rules[0].alert): (if $heartbeats == 0 then [{labels: {host_name: .evaluatorHost}, value: "1"}] else [] end)}
            + if (.rules | length) > 1 then
                {(.rules[1].alert): [$statuses[] | select(.silent == true and .ended != true) | {labels: {host_name: .host}, value: "1"}]}
              else {} end),
          presence: {},
          reporting: ([.evaluatorHost] + [$statuses[].host] | unique),
          failedLog: []
        }' "$config")
        rules=$(jq -c .rules "$config")
        state='{}'
        if [ -s "$state_file" ]; then
          state=$(< "$state_file")
        fi
        result=$(jq -n -c -L "$jqlib" --argjson state "$state" --argjson observations "$observations" \
          --argjson now "$now" --argjson rules "$rules" --arg topic "$topic" \
          'include "transition"; $state | transition($observations; $now; $rules) | .posts |= map({topic: $topic} + .)')

        write_state() {
          printf '%s\n' "$state" > "$state_file.tmp"
          mv "$state_file.tmp" "$state_file"
        }
        state=$(jq -c .state <<< "$result")
        write_state

        # After each successful post the state records it (mark_posted); a
        # failed post fails the run and stays pending for the next one
        # (design D15).
        while IFS= read -r post; do
          [ -n "$post" ] || continue
          ${ntfySend} "$(jq -r .message <<< "$post")" "$(jq -r .topic <<< "$post")" \
            -H "Title: $(jq -r .title <<< "$post")" \
            -H "Priority: $(jq -r .priority <<< "$post")" || {
            echo "fleet-deadman: post failed: $(jq -r .title <<< "$post")" >&2
            exit 1
          }
          state=$(jq -c -L "$jqlib" --argjson post "$post" 'include "transition"; mark_posted($post)' <<< "$state")
          write_state
        done <<< "$(jq -c '.posts[]' <<< "$result")"
      ''
      # Appended rather than interpolated, so a dead-man without ping keeps
      # the script, and every deployed configuration, byte-identical.
      + lib.optionalString (ping != null) ''
        # The external watch (CAM-76, design D2): the run's last step, so a
        # failed probe, poll or post has already exited non-zero. It pings only
        # with a heartbeat in the window, so the check stays down while the
        # path from magnetite is broken (O4).
        if [ "$heartbeats" -gt 0 ]; then
          ${ping}
        else
          echo "fleet-deadman: no heartbeat in the last $window; no external ping"
        fi
      '';
    };
in
{
  flake.lib = {
    inherit
      fleetAlertBounded
      fleetAlertEvaluator
      fleetAlertDeclaredLogins
      ternAttachRows
      fleetAlertDeadman
      fleetAlertDeadmanConfig
      fleetDeadmanPing
      ;
  };

  flake.modules.nixos.fleet-alert =
    {
      config,
      options,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.services.fleet-alert;

      # greptimedb-envelope's set (modules/nixos/greptimedb.nix:305-326),
      # less its journal group.
      hardening = {
        DynamicUser = true;
        UMask = "0077";
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectKernelLogs = true;
        ProtectControlGroups = true;
        RestrictSUIDSGID = true;
        RestrictAddressFamilies = [
          "AF_UNIX"
          "AF_INET"
          "AF_INET6"
        ];
      };

      rendered = flakeLib.fleetAlertRules {
        inherit lib;
        inherit (cfg.evaluator) checkSizes;
        # Gitea's account on this host, where this host runs Gitea; nowhere
        # else does the evaluator know which host that is.
        giteaLogin =
          if config.services.gitea.enable then
            {
              host = config.networking.hostName;
              account = config.services.gitea.user;
            }
          else
            null;
        # Logins before this time are recorded and not judged; it stays
        # fixed and is never raised to silence a post.
        loginJudgedFrom = "2026-12-20T00:00:00Z";
      };
      # The run's time budget (design D13), read by R9.5's relation below.
      deadlines = {
        queryTimeoutSec = 10;
        queryDeadlineSec = 30;
        postDeadlineSec = 35;
      };
      # ntfy-send bounds each post, the heartbeat and the notifier hook's
      # RESOLVED alike, with curl's -m.
      postTimeoutSec = lib.foldl lib.max 0 (
        map (m: lib.toInt (builtins.head m)) (
          builtins.filter builtins.isList (
            builtins.split "-m ([0-9]+)" (builtins.readFile ../../pkgs/by-name/ntfy-send/ntfy-send.sh)
          )
        )
      );
      seconds =
        s:
        let
          m = builtins.match "([0-9]+)s" s;
        in
        if m == null then null else lib.toInt (builtins.head m);
      timeoutStartSec = seconds (unit.TimeoutStartSec or "");
      periodSec =
        {
          "minutely UTC" = 60;
        }
        .${config.systemd.timers.fleet-alert.timerConfig.OnCalendar} or null;
      # Worst case of one run: posts start before postDeadlineSec, which
      # may come after the query phase and the heartbeat; the last post and
      # the notifier's ExecStartPost hook each take up to postTimeoutSec.
      worstRunSec =
        lib.max (deadlines.queryDeadlineSec + postTimeoutSec) deadlines.postDeadlineSec
        + 2 * postTimeoutSec;
      # fleet-alert-bounded ends a run later than its worst case, and early
      # enough for its --kill-after and the notifier's hook.
      boundSec = 43;
      boundQuietSec = 180;
      evaluatorConfig = fleetAlertDeclaredLogins pkgs {
        config = withDeclaredLogins;
        rows = ternAttachRows pkgs flakeLib.tern.attachEnvelope;
        placeholder = (flakeLib.fleetAlertRules { inherit lib; }).declaredAttachesPlaceholder;
      };
      withDeclaredLogins = fleetAlertDeclaredLogins pkgs {
        config = pkgs.writeText "fleet-alert-config-template.json" (
          builtins.toJSON (
            deadlines
            // {
              inherit (cfg.evaluator) storeUrl topic heartbeatTopic;
              user = "regulator";
              stateFile = "/var/lib/fleet-alert/state.json";
              heartbeatFile = "/var/lib/fleet-alert/heartbeat";
              heartbeatGraceSec = 180;
              transitionFile = flakeLib.devloopCollection.alertTransitionFile;
              evaluatedFile = flakeLib.devloopCollection.alertEvaluatedFile;
              failedLog = "/var/lib/observability-notify/failed.log";
              inherit (rendered) recordedQuery;
              rules = builtins.fromJSON rendered.json;
            }
          )
        );
        rows = pkgs.login-envelope-fingerprints.rowsOf flakeLib.loginEnvelope;
      };
      evaluator = fleetAlertEvaluator pkgs { ntfySend = lib.getExe pkgs.ntfy-send; };
      unit = config.systemd.services.fleet-alert.serviceConfig;

      deadman = fleetAlertDeadman pkgs (
        {
          ntfySend = lib.getExe pkgs.ntfy-send;
        }
        // lib.optionalAttrs (cfg.deadman.pingConfigFile != null) {
          ping = lib.getExe (fleetDeadmanPing pkgs { });
        }
      );
      deadmanConfig = pkgs.writeText "fleet-deadman.json" (
        builtins.toJSON (fleetAlertDeadmanConfig {
          inherit (cfg.deadman)
            ntfyUrl
            topic
            evaluatorHost
            samplerStatusFiles
            ;
          # The option the evaluator posts its heartbeat to; declared
          # whether or not this host runs the evaluator.
          heartbeatTopic = cfg.evaluator.heartbeatTopic;
        })
      );

      # The dead-man's ntfy, on its own host: the access entries R9.4's
      # probe presumes (E9.4), and the listener ntfyUrl names.
      ntfySettings = config.services.ntfy-sh.settings;
      access = ntfySettings.auth-access or [ ];
      anonymous = ntfyDecision access "*";
      alerter = ntfyDecision access "alerter";
      fleetTopics = [
        cfg.evaluator.heartbeatTopic
        cfg.deadman.topic
      ];
      hostTopics = [
        config.networking.hostName
        cfg.deadman.evaluatorHost
      ];
      readOnly =
        p:
        builtins.elem p [
          "ro"
          "read-only"
          "read"
        ];
      readWrite =
        p:
        builtins.elem p [
          "rw"
          "read-write"
        ];
    in
    {
      options.services.fleet-alert.evaluator = {
        enable = lib.mkEnableOption "the fleet alert evaluator (ADR-009)";
        tokenFile = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          description = "Path of the ntfy `alerter` token, loaded as the credential `alerter-token`.";
        };
        regulatorPasswordFile = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          description = "Path of the store's `regulator` password, loaded as the credential `regulator-password`.";
        };
        # The one route by which the check size table reaches a host, so that
        # `just drv-diff` can evaluate a host with another revision's table.
        checkSizes = lib.mkOption {
          type = lib.types.lazyAttrsOf (
            lib.types.submodule {
              options = {
                class = lib.mkOption { type = lib.types.enum (builtins.attrNames flakeLib.testSizeLimits); };
                measured = lib.mkOption { type = lib.types.bool; };
              };
            }
          );
          default = flakeLib.checkSizes;
          defaultText = lib.literalExpression "config.flake.lib.checkSizes";
          description = "Every gated check's declared size class and `measured`, keyed by `checks.<system>.<name>`, from which CheckOutgrewItsClass renders its per-check limits.";
        };
        storeUrl = lib.mkOption {
          type = lib.types.str;
          default = "http://127.0.0.1:4000";
          description = "Base URL of the store's HTTP API.";
        };
        topic = lib.mkOption {
          type = lib.types.str;
          default = defaults.topic;
          description = "ntfy topic for FIRING and RESOLVED posts.";
        };
        heartbeatTopic = lib.mkOption {
          type = lib.types.str;
          default = defaults.heartbeatTopic;
          description = "ntfy topic for the heartbeat each completed run posts at priority min.";
        };
      };

      options.services.fleet-alert.deadman = {
        enable = lib.mkEnableOption "the fleet alert dead-man (fleet-deadman.timer), which probes ntfy's access entries and raises AlertEvaluatorSilent when the heartbeat stops";
        tokenFile = lib.mkOption {
          type = lib.types.str;
          description = "Path of the alerter token, loaded through LoadCredential as alerter-token.";
        };
        ntfyUrl = lib.mkOption {
          type = lib.types.str;
          default = defaults.ntfyUrl;
          description = "ntfy's own listener, reached directly so the anonymous probe and the poll bypass the proxy.";
        };
        topic = lib.mkOption {
          type = lib.types.str;
          default = defaults.topic;
          description = "Topic the dead-man posts AlertEvaluatorSilent to.";
        };
        evaluatorHost = lib.mkOption {
          type = lib.types.str;
          default = defaults.evaluatorHost;
          description = "host_name the AlertEvaluatorSilent instance carries: the host whose evaluator posts the heartbeat.";
        };
        pingConfigFile = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          description = ''
            Path of a curl configuration file holding `url = "<healthchecks.io ping URL>"`,
            loaded through LoadCredential as external-ping. When set, a run that passes
            with a heartbeat in its window pings that URL as its last step (CAM-76).
            A string, never a Nix path, so the URL never enters the store.
          '';
        };
        samplerStatusFiles = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          description = "Status files of host-sampler receivers on this host (services.hostSampler.receiver.statusFiles); each run raises HostStreamsSilent for a sampled host whose file says it is silent without a clean stop.";
        };
      };

      config = lib.mkMerge [
        (lib.mkIf cfg.evaluator.enable {
          assertions = [
            {
              assertion = cfg.evaluator.tokenFile != null && cfg.evaluator.regulatorPasswordFile != null;
              message = "fleet-alert: services.fleet-alert.evaluator.tokenFile and regulatorPasswordFile must be set when the evaluator is enabled.";
            }
            # R9.5 (ADR-009 E9.5): the memory bound, and a run that ends
            # before its timeout, which ends before the next run (design D13).
            {
              assertion = (unit.MemoryMax or null) == "64M";
              message = "fleet-alert: R9.5 requires fleet-alert.service to run with MemoryMax = \"64M\" (ADR-009 E9.5); it has MemoryMax = ${
                builtins.toJSON (unit.MemoryMax or null)
              }.";
            }
            {
              assertion =
                postTimeoutSec > 0
                && timeoutStartSec != null
                && periodSec != null
                && worstRunSec - postTimeoutSec < boundSec
                && boundSec + 1 + postTimeoutSec < timeoutStartSec
                && timeoutStartSec < periodSec;
              message = "fleet-alert: R9.5 requires max(queryDeadlineSec + post timeout, postDeadlineSec) + 1 post timeout < boundSec, boundSec + 1 + 1 post timeout < TimeoutStartSec < timer period; it has boundSec = ${toString boundSec}, max(${toString deadlines.queryDeadlineSec} + ${toString postTimeoutSec}, ${toString deadlines.postDeadlineSec}) + 2 * ${toString postTimeoutSec} = ${toString worstRunSec}, TimeoutStartSec = ${
                builtins.toJSON (unit.TimeoutStartSec or null)
              }, period = ${builtins.toJSON periodSec} s.";
            }
          ];

          systemd.services.fleet-alert = {
            description = "Fleet alert evaluator (ADR-009)";
            # Ordered, never pulled in: a store the operator stopped must
            # surface as StoreQueryFailing (design D12).
            after = [
              "greptimedb.service"
              "greptimedb-schema.service"
              "tincr-${flakeLib.mesh.instance}.service"
            ];
            # A switch would otherwise stop the run in progress and so fail
            # it. The timer's next run has the new unit.
            restartIfChanged = false;
            environment = {
              FLEET_ALERT_CONFIG = "${evaluatorConfig}";
              NTFY_TOKEN_FILE = "%d/alerter-token";
              # The work files lie in memory: on a disk that builds keep busy,
              # one write can wait for longer than the whole run may take.
              TMPDIR = "%t/fleet-alert";
            };
            serviceConfig = hardening // {
              Type = "oneshot";
              ExecStart = lib.escapeShellArgs [
                (lib.getExe (fleetAlertBounded pkgs))
                boundSec
                boundQuietSec
                "/var/lib/fleet-alert/ended"
                (lib.getExe evaluator)
              ];
              StateDirectory = "fleet-alert";
              RuntimeDirectory = "fleet-alert";
              # The transition file is root's and group-writable, so the
              # dynamic user appends to it while the collector, like any
              # reader, can read it; a LogsDirectory of a dynamic user would
              # sit under /var/log/private, which only root can enter. The
              # "-" lets the unit start while tmpfiles has not yet created
              # the file; the run then fails at its append, after the state.
              # Nothing rotates the file: it grows by one line per transition.
              SupplementaryGroups = [ "fleet-alert-transitions" ];
              ReadWritePaths = [ "-${flakeLib.devloopCollection.alertTransitionFile}" ];
              LoadCredential =
                lib.optional (
                  cfg.evaluator.regulatorPasswordFile != null
                ) "regulator-password:${cfg.evaluator.regulatorPasswordFile}"
                ++ lib.optional (cfg.evaluator.tokenFile != null) "alerter-token:${cfg.evaluator.tokenFile}";
              # Last of the four the kernel takes on magnetite: the unit that
              # reports an OOM kill must outlive it (design D12).
              OOMScoreAdjust = 0;
              MemoryMax = "64M";
              TimeoutStartSec = "50s";
            };
          };

          systemd.timers.fleet-alert = {
            description = "Run the fleet alert evaluator every minute";
            wantedBy = [ "timers.target" ];
            timerConfig = {
              # UTC, so a daylight-saving host zone cannot skip an hour.
              OnCalendar = "minutely UTC";
              AccuracySec = "1s";
            };
          };

          users.groups.fleet-alert-transitions = { };
          systemd.tmpfiles.settings.fleet-alert-transitions = {
            ${dirOf flakeLib.devloopCollection.alertTransitionFile}.d = {
              mode = "0755";
              user = "root";
              group = "root";
            };
            ${flakeLib.devloopCollection.alertTransitionFile}.f = {
              mode = "0664";
              user = "root";
              group = "fleet-alert-transitions";
            };
          };
        })

        # The evaluating host's collector ships the transition file into
        # devloop.alert_event; a host without the collector's agent role has
        # no such option.
        (lib.optionalAttrs (options ? vanixiets.otelCollector.devloopRecordFiles) (
          lib.mkIf cfg.evaluator.enable {
            vanixiets.otelCollector.devloopRecordFiles.alert-transition = {
              file = flakeLib.devloopCollection.alertTransitionFile;
              table = "alert_event";
            };
          }
        ))

        (lib.mkIf cfg.deadman.enable {
          # R9.4's premise on the dead-man's own host (E9.4): its probe and
          # poll reach ntfy's listener, which refuses an anonymous write to
          # every fleet topic, lets alerter write each, and leaves
          # host-named topics to auth-default-access.
          assertions = [
            {
              assertion = cfg.deadman.ntfyUrl == "http://${ntfySettings.listen-http or ""}";
              message = "fleet-alert: deadman.ntfyUrl (${cfg.deadman.ntfyUrl}) is not ntfy's listener on this host, http://${
                toString (ntfySettings.listen-http or "<unset>")
              }.";
            }
            {
              assertion = (config.systemd.services.ntfy-sh.serviceConfig.Restart or null) == "always";
              message = "fleet-alert: ntfy-sh.service on the dead-man's host does not have Restart=always.";
            }
            {
              assertion = lib.all (t: anonymous t != null && readOnly (anonymous t)) fleetTopics;
              message = "fleet-alert: ntfy's auth-access ${builtins.toJSON access} does not refuse an anonymous write to ${builtins.toJSON fleetTopics}.";
            }
            {
              assertion = lib.all (t: alerter t != null && readWrite (alerter t)) fleetTopics;
              message = "fleet-alert: ntfy's auth-access ${builtins.toJSON access} does not let alerter write ${builtins.toJSON fleetTopics}.";
            }
            {
              assertion = lib.all (t: anonymous t == null) hostTopics;
              message = "fleet-alert: an entry of ntfy's auth-access ${builtins.toJSON access} sets the access to one of the host-named topics ${builtins.toJSON hostTopics}.";
            }
            {
              assertion =
                cfg.deadman.pingConfigFile == null || !lib.hasPrefix builtins.storeDir cfg.deadman.pingConfigFile;
              message = "fleet-alert: deadman.pingConfigFile is under the Nix store (${toString cfg.deadman.pingConfigFile}); the ping URL is a credential and must come from a secret file.";
            }
          ];

          systemd.services.fleet-deadman = {
            description = "Fleet alert dead-man: R9.4 anonymous-publish probe and heartbeat poll";
            # Ordered, never pulled in: a boot does not probe ntfy or post
            # through caddy before they are up (every post goes to
            # https://ntfy.sciexp.internal), and it never starts a unit the
            # operator stopped; ntfy's outage is CAM-76's (design D12).
            after = [
              "ntfy-sh.service"
              "caddy.service"
              "tincr-${flakeLib.mesh.instance}.service"
            ];
            # As the evaluator's: a switch lets the run in progress end.
            restartIfChanged = false;
            environment = {
              FLEET_DEADMAN_CONFIG = "${deadmanConfig}";
              NTFY_TOKEN_FILE = "%d/alerter-token";
            }
            // lib.optionalAttrs (cfg.deadman.pingConfigFile != null) {
              FLEET_DEADMAN_PING_CONFIG = "%d/external-ping";
            };
            serviceConfig = hardening // {
              Type = "oneshot";
              ExecStart = lib.getExe deadman;
              DynamicUser = true;
              StateDirectory = "fleet-deadman";
              LoadCredential = [
                "alerter-token:${cfg.deadman.tokenFile}"
              ]
              ++ lib.optional (cfg.deadman.pingConfigFile != null) "external-ping:${cfg.deadman.pingConfigFile}";
            };
          };

          # A silence that starts just after a run is seen 10 min later and
          # reported by the next run, inside E9.3's 15 min.
          systemd.timers.fleet-deadman = {
            description = "Five-minute fleet alert dead-man";
            wantedBy = [ "timers.target" ];
            timerConfig = {
              # UTC, so a daylight-saving host zone cannot skip an hour.
              OnCalendar = "*:0/5 UTC";
              AccuracySec = "5s";
            };
          };
        })
      ];
    };
}
