# checks.x86_64-linux.fleet-converge-observations: the writer as built
# against fleet-alert's fixture store, its output read by advance-waves as
# built, and the rendered queries judged for their time bounds and host IN
# lists; then each mutant below, from the writer's source or the rendering
# with one property removed, which must fail with its property's message.
# argentum observes, so the converging hosts are the other four. It reaches
# no forge or store.
{ config, lib, ... }:
let
  inherit (config.flake.lib)
    advanceWavesConfig
    advanceWavesConfigOf
    fleetConvergeObservationsConfigOf
    fleetConvergence
    ;
  source = builtins.readFile ../../pkgs/by-name/fleet-converge-observations/fleet_converge_observations.py;
  observing = advanceWavesConfigOf (lib.remove "argentum" fleetConvergence.hosts);
  render =
    waves:
    fleetConvergeObservationsConfigOf {
      inherit (waves) converging silentSeconds;
      sentinel = "magnetite";
      storeUrl = "@store@";
      output = "@output@";
    };
  fixture = render observing;
  deployed = render advanceWavesConfig;
  nobody = render (advanceWavesConfigOf [ ]);
  # What the judge expects of each rendering, written out rather than
  # rendered: the records' host clause and the hosts `reporting` lists.
  hostsWhere =
    hosts:
    if hosts == [ ] then
      "WHERE false AND"
    else
      "WHERE host IN (${lib.concatMapStringsSep ", " (h: "'${h}'") hosts}) AND";
  fixtureExpects = {
    records = hostsWhere [
      "cinnabar"
      "magnetite"
      "pyrite"
      "rosegold"
    ];
    reporting = [
      "cinnabar"
      "magnetite"
      "pyrite"
      "rosegold"
    ];
  };
  deployedExpects =
    let
      converging = lib.sort lib.lessThan (
        lib.subtractLists fleetConvergence.observeOnly fleetConvergence.enrolled
      );
    in
    {
      records = hostsWhere converging;
      reporting = lib.sort lib.lessThan (lib.unique (converging ++ [ "magnetite" ]));
    };
  nobodyExpects = {
    records = hostsWhere [ ];
    reporting = [ "magnetite" ];
  };
  # name -> [ from to ]: each removes the property its name says.
  mutants = {
    missing-host-key = [
      ''if host in newest else None for host in config["queries"]["reporting"]["hosts"]}''
      ''for host in config["queries"]["reporting"]["hosts"] if host in newest}''
    ];
    in-place = [
      "os.replace(temporary, path)"
      ''(open(path, "w").write(open(temporary).read()), os.unlink(temporary))''
    ];
    credential = [
      ''return {"asOf": iso(as_of),''
      ''return {"store": f"{config['user']}:{password}", "asOf": iso(as_of),''
    ];
    query-text = [
      ''return {"asOf": iso(as_of),''
      ''return {"queries": config["queries"], "asOf": iso(as_of),''
    ];
    stale-store-trusted = [
      ''if seen is None or (as_of - seen).total_seconds() > sentinel["maxAgeSeconds"]:''
      "if seen is False:"
    ];
  };
  # The message each mutant must fail with.
  expected = {
    missing-host-key = "the observations do not say when rosegold last reported";
    in-place = "the output was rewritten in place";
    credential = "the output holds the store password";
    query-text = "the output holds query text";
    stale-store-trusted = "a stale sentinel let the writer write";
  };
  mutate =
    name:
    { from, to }:
    assert lib.assertMsg (lib.hasInfix from source)
      "fleet-converge-observations: mutant ${name} no longer matches the program";
    builtins.replaceStrings [ from ] [ to ] source;
  # Renderings with one bound removed or widened, judged like the real ones.
  reword =
    name: query: from: to:
    assert lib.assertMsg (lib.hasInfix from
      fixture.queries.${query}.sql
    ) "fleet-converge-observations: rendering mutant ${name} no longer matches the rendering";
    lib.recursiveUpdate fixture {
      queries.${query}.sql = builtins.replaceStrings [ from ] [ to ] fixture.queries.${query}.sql;
    };
  unbounded = {
    converged-unbounded =
      reword "converged-unbounded" "records" " AND ts >= now() - INTERVAL '30 days'"
        "";
    rejections-aged-out =
      reword "rejections-aged-out" "records"
        "(kind = 'rejected' OR (kind = 'converged' AND ts >= now() - INTERVAL '30 days'))"
        "kind IN ('converged', 'rejected') AND ts >= now() - INTERVAL '30 days'";
    whole-plan =
      reword "whole-plan" "records" "WHERE host IN ('cinnabar', "
        "WHERE host IN ('argentum', 'cinnabar', ";
    reports-of-a-day =
      reword "reports-of-a-day" "reporting" "INTERVAL '30 days'"
        "INTERVAL '86400 seconds'";
    reporting-unbounded-hosts =
      reword "reporting-unbounded-hosts" "reporting"
        "WHERE host_name IN ('cinnabar', 'magnetite', 'pyrite', 'rosegold') AND "
        "WHERE ";
  };
  unboundedExpected = {
    converged-unbounded = "records: converged lines have no time bound";
    rejections-aged-out = "records: rejected lines are time-bounded";
    whole-plan = "records: scans hosts that do not converge";
    reports-of-a-day = "reporting: does not read 30 days";
    reporting-unbounded-hosts = "reporting: no host IN list";
  };
in
{
  perSystem =
    {
      pkgs,
      self',
      system,
      ...
    }:
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        fleet-converge-observations.class = "small";
      };
      checks.fleet-converge-observations =
        let
          writers = {
            real = self'.packages.fleet-converge-observations;
          }
          // lib.mapAttrs (
            name: pair:
            # The mutated text, not a file written by a derivation: nixbot
            # evaluates without import from derivation.
            self'.packages.fleet-converge-observations.override {
              programText = mutate name {
                from = lib.elemAt pair 0;
                to = lib.elemAt pair 1;
              };
            }
          ) mutants;
          databases = builtins.listToAttrs (
            map (q: lib.nameValuePair q.sql q.database) (
              builtins.attrValues fixture.queries ++ builtins.attrValues deployed.queries
            )
          );
        in
        assert lib.assertMsg
          (
            fleetConvergence.hosts == [
              "argentum"
              "cinnabar"
              "magnetite"
              "pyrite"
              "rosegold"
            ]
          )
          "fleet-converge-observations: its fixture rows are written for the hosts argentum, cinnabar, magnetite, pyrite and rosegold";
        pkgs.runCommand "fleet-converge-observations"
          {
            nativeBuildInputs = [
              pkgs.git
              pkgs.jq
              pkgs.python3
            ];
            fixture = builtins.toJSON fixture;
            deployed = builtins.toJSON deployed;
            nobody = builtins.toJSON nobody;
            databases = builtins.toJSON databases;
            observing = builtins.toJSON observing;
            fleetWaves = builtins.toJSON advanceWavesConfig;
            unbounded = builtins.toJSON unbounded;
            passAsFile = [
              "fixture"
              "deployed"
              "nobody"
              "databases"
              "observing"
              "fleetWaves"
              "unbounded"
            ];
          }
          ''
            export HOME=$TMPDIR GIT_CONFIG_NOSYSTEM=1
            cd "$TMPDIR"
            fail() { echo "FAIL: $*"; return 1; }

            # judge CONFIG RECORDS-WHERE REPORTING-HOSTS: rejections are read
            # whatever their age and convergences for a bounded time, both
            # for the converging hosts only; `reporting` scans a bounded time
            # for exactly the hosts it lists.
            judge() {
              local rec rep
              rec=$(jq -r .queries.records.sql "$1")
              rep=$(jq -r .queries.reporting.sql "$1")
              grep -qF "(kind = 'rejected' OR (" <<<"$rec" || fail "records: rejected lines are time-bounded" || return 1
              grep -qF "(kind = 'converged' AND ts >= now() - INTERVAL '" <<<"$rec" \
                || fail "records: converged lines have no time bound" || return 1
              grep -qF "$2 (kind" <<<"$rec" || fail "records: scans hosts that do not converge" || return 1
              grep -Eq "greptime_timestamp >= now\(\) - INTERVAL '30 days'" <<<"$rep" \
                || fail "reporting: does not read 30 days" || return 1
              grep -Eq "WHERE host_name IN \('[a-z0-9-]+'(, '[a-z0-9-]+')*\) AND" <<<"$rep" \
                || fail "reporting: no host IN list" || return 1
              [ "$(jq -c .queries.reporting.hosts "$1")" = "$3" ] || fail "reporting: lists $(jq -c .queries.reporting.hosts "$1")" || return 1
              [ "$(grep -Eo "IN \('[^)]*\)" <<<"$rep")" \
                = "$(jq -r '"IN (" + (.queries.reporting.hosts | map(@sh "\(.)") | join(", ")) + ")"' "$1")" ] \
                || fail "reporting: its hosts are not the hosts it scans"
            }
            judge "$fixturePath" ${
              lib.escapeShellArgs [
                fixtureExpects.records
                (builtins.toJSON fixtureExpects.reporting)
              ]
            } || exit 1
            judge "$deployedPath" ${
              lib.escapeShellArgs [
                deployedExpects.records
                (builtins.toJSON deployedExpects.reporting)
              ]
            } || exit 1
            judge "$nobodyPath" ${
              lib.escapeShellArgs [
                nobodyExpects.records
                (builtins.toJSON nobodyExpects.reporting)
              ]
            } || exit 1
            ${lib.concatMapStrings (name: ''
              jq '.["${name}"]' "$unboundedPath" >unbounded.json
              said=$(judge unbounded.json ${
                lib.escapeShellArgs [
                  fixtureExpects.records
                  (builtins.toJSON fixtureExpects.reporting)
                ]
              }) && { echo "rendering mutant ${name} passed the judge"; exit 1; }
              grep -qF ${lib.escapeShellArg unboundedExpected.${name}} <<<"$said" \
                || { echo "rendering mutant ${name} failed otherwise: $said"; exit 1; }
              echo "rendering mutant ${name}: $said"
            '') (builtins.attrNames unbounded)}

            # The fixture store: fleet-alert's, answering each rendered query
            # at the step in ./step, with rows timed from now.
            now_ms=$(( $(date +%s) * 1000 ))
            h=3600000
            d1=$(printf 'd%.0s' {1..40}); m1=$(printf '1%.0s' {1..40})
            d2=$(printf 'e%.0s' {1..40}); m2=$(printf '2%.0s' {1..40})
            records_sql=$(jq -r '.queries.records.sql' "$fixturePath")
            reporting_sql=$(jq -r '.queries.reporting.sql' "$fixturePath")
            deployed_records_sql=$(jq -r '.queries.records.sql' "$deployedPath")
            deployed_reporting_sql=$(jq -r '.queries.reporting.sql' "$deployedPath")
            # cinnabar's rejection is 40 days old and still read.
            jq -n --argjson now "$now_ms" --argjson h "$h" --arg rec "$records_sql" --arg rep "$reporting_sql" \
              --arg drec "$deployed_records_sql" --arg dep "$deployed_reporting_sql" \
              --arg d1 "$d1" --arg m1 "$m1" --arg d2 "$d2" --arg m2 "$m2" '
              def table($cols; $rows): {records: {schema: {column_schemas: $cols}, rows: $rows}};
              def recs($rows): table([{name: "host", data_type: "String"}, {name: "kind", data_type: "String"},
                {name: "converged", data_type: "String"}, {name: "rejected", data_type: "String"},
                {name: "commit", data_type: "String"}, {name: "ts", data_type: "TimestampMillisecond"}]; $rows);
              def seen($rows): table([{name: "host", data_type: "String"}, {name: "ts", data_type: "TimestampMillisecond"}]; $rows);
              (recs([["cinnabar", "rejected", null, $d2, $m2, ($now - 960 * $h + 7)],
                     ["pyrite", "converged", $d1, null, $m1, ($now - 3 * $h + 123)]])) as $records
              | (seen([["cinnabar", ($now - 2 * $h)], ["magnetite", ($now - 60000)], ["pyrite", ($now - 120000)]])) as $seen
              | {good: {($rec): $records, ($rep): $seen},
                 "store-fails": {($rec): $records, ($rep): {status: 500}},
                 "sentinel-stale": {($rec): $records, ($rep): seen([["magnetite", ($now - 700000)], ["pyrite", ($now - 120000)]])},
                 deployed: {($drec): recs([]), ($dep): seen([["magnetite", ($now - 60000)]])}}' >responses.json
            echo good >step
            python3 ${./fleet-alert/fixture_server.py} --responses responses.json --databases "$databasesPath" \
              --step-file step --port-file port >server.log 2>&1 &
            server=$!
            for _ in $(seq 50); do [ -s port ] && break; sleep 0.1; done
            [ -s port ] || { cat server.log; echo "the fixture store did not start"; exit 1; }
            store=http://127.0.0.1:$(cat port)
            mkdir credentials
            printf '%s' 00112233445566778899aabbccddeeff >credentials/regulator-password # gitleaks:allow
            export CREDENTIALS_DIRECTORY=$TMPDIR/credentials
            jq --arg s "$store" --arg o "$TMPDIR/out/observations.json" '.storeUrl = $s | .output = $o' "$fixturePath" >writer.json
            jq --arg s "$store" --arg o "$TMPDIR/deployed-out/observations.json" '.storeUrl = $s | .output = $o' "$deployedPath" >deployed-writer.json

            # advance-waves as built, against a remote with no deploy branch: an
            # accepted file ends the run with exit 0 and nothing to move.
            git init -q --bare origin.git
            git -C origin.git -c user.name=f -c user.email=f@example.invalid commit-tree \
              "$(git -C origin.git hash-object -t tree -w /dev/null)" -m main >main.sha
            git -C origin.git update-ref refs/heads/main "$(cat main.sha)"
            echo 'deploy@vanixiets namespaces="git" ssh-ed25519 AAAAfixture' >allowed
            waves() { # CONFIG FILE [NOW]
              ${lib.getExe self'.packages.advance-waves} --remote "file://$TMPDIR/origin.git" --allowed-signers allowed \
                --config "$1" --observations "$2" ''${3:+--now "$3"} 2>&1
            }
            iso() { jq -nr --argjson ms "$1" '(($ms / 1000 | floor | todate | sub("Z$"; "")) + "." + (($ms % 1000) + 1000 | tostring | .[1:]) + "Z")'; }

            # good WRITER: the output's shape, content and mode; advance-waves
            # accepts it, and refuses it stale or cut short.
            good() {
              local said
              echo good >step
              rm -f out/observations.json
              "$1" writer.json || fail "the writer failed on good rows" || return 1
              [ "$(ls -A out)" = observations.json ] || fail "the output directory holds $(ls -A out)" || return 1
              [ "$(stat -c %a out/observations.json)" = 640 ] || fail "the output's mode is $(stat -c %a out/observations.json)" || return 1
              ! grep -qF 00112233445566778899aabbccddeeff out/observations.json || fail "the output holds the store password" || return 1
              ! grep -qiE 'select|deploy_record|system_memory' out/observations.json || fail "the output holds query text" || return 1
              jq -e '
                def ts: type == "string" and test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}[.][0-9]{3}Z$");
                def sha: type == "string" and test("^[0-9a-f]{40}$");
                def host: type == "string" and test("^[a-z0-9-]+$");
                (keys == ["asOf", "records", "reporting"]) and (.asOf | ts)
                and all(.records[]; (keys - ["host", "kind", "converged", "rejected", "commit", "ts"]) == []
                  and (.host | host) and (.kind == "converged" or .kind == "rejected") and (.ts | ts)
                  and all(.converged, .rejected, .commit; . == null or sha))
                and all(.reporting | to_entries[]; (.key | host) and (.value == null or (.value | ts)))' out/observations.json >/dev/null \
                || fail "the output holds more than host names, commit ids and times: $(cat out/observations.json)" || return 1
              said=$(waves "$observingPath" out/observations.json) \
                || fail "advance-waves refused the output: $said" || return 1
              grep -qF "deploy does not exist" <<<"$said" || fail "advance-waves did not get past the observations: $said" || return 1
              jq -e --arg d1 "$d1" --arg m1 "$m1" --arg d2 "$d2" --arg m2 "$m2" \
                --arg t1 "$(iso $((now_ms - 960 * h + 7)))" --arg t2 "$(iso $((now_ms - 3 * h + 123)))" \
                --arg tc "$(iso $((now_ms - 2 * h)))" --arg tm "$(iso $((now_ms - 60000)))" --arg tp "$(iso $((now_ms - 120000)))" '
                .records == [{host: "cinnabar", kind: "rejected", rejected: $d2, commit: $m2, ts: $t1},
                             {host: "pyrite", kind: "converged", converged: $d1, commit: $m1, ts: $t2}]
                and .reporting == {cinnabar: $tc, magnetite: $tm, pyrite: $tp, rosegold: null}' \
                out/observations.json >/dev/null || fail "the output is not the fixture rows: $(cat out/observations.json)" || return 1
              stale=$(( $(date -u -d "$(jq -r .asOf out/observations.json)" +%s) + 1801 ))
              said=$(waves "$observingPath" out/observations.json "$(date -u -d "@$stale" +%Y-%m-%dT%H:%M:%SZ)") \
                && { fail "advance-waves accepted the output 1801 s old"; return 1; }
              grep -qF "more than 1800 s ago" <<<"$said" || fail "a stale output was refused otherwise: $said" || return 1
              head -c "$(( $(stat -c %s out/observations.json) / 2 ))" out/observations.json >partial.json
              said=$(waves "$observingPath" partial.json) && { fail "advance-waves accepted half the output"; return 1; }
              grep -qF "no wave branch moved" <<<"$said" || fail "a partial output was refused otherwise: $said" || return 1
            }

            # atomic WRITER: a second run replaces the file by a rename, so a
            # reader holding the first one reads it whole.
            atomic() {
              echo good >step
              "$1" writer.json || fail "the writer's first run failed" || return 1
              cp out/observations.json first.json
              local inode; inode=$(stat -c %i out/observations.json)
              exec 3<out/observations.json
              "$1" writer.json || fail "the writer's second run failed" || return 1
              [ "$(stat -c %i out/observations.json)" != "$inode" ] || { exec 3<&-; fail "the output was rewritten in place"; return 1; }
              cmp -s first.json /dev/fd/3 || { exec 3<&-; fail "a reader of the first file saw it change"; return 1; }
              exec 3<&-
              [ "$(ls -A out)" = observations.json ] || fail "the output directory holds $(ls -A out)"
            }

            # kept WRITER STEP TEXT: a failing run writes nothing and leaves the
            # previous file.
            kept() {
              local said
              echo good >step
              "$1" writer.json || fail "the writer's first run failed" || return 1
              cp out/observations.json before.json
              echo "$2" >step
              said=$("$1" writer.json 2>&1) && { fail "$3"; return 1; }
              grep -qF "nothing written" <<<"$said" || fail "$2: the writer failed otherwise: $said" || return 1
              cmp -s before.json out/observations.json || fail "$2: the previous file changed" || return 1
              [ "$(ls -A out)" = observations.json ] || fail "$2: the output directory holds $(ls -A out)"
            }

            # deployed WRITER: before any host has converged the file holds no
            # record, and the fleet's advance-waves configuration accepts it.
            deployed() {
              local said
              echo deployed >step
              "$1" deployed-writer.json || fail "the writer failed on the deployed rendering" || return 1
              jq -e '.records == [] and (.reporting | keys) == $hosts' \
                --argjson hosts ${lib.escapeShellArg (builtins.toJSON deployedExpects.reporting)} deployed-out/observations.json >/dev/null \
                || fail "the deployed output is not near empty: $(cat deployed-out/observations.json)" || return 1
              said=$(waves "$fleetWavesPath" deployed-out/observations.json) \
                || fail "advance-waves refused the deployed output: $said"
            }

            cases() {
              rm -rf out deployed-out && mkdir out deployed-out
              atomic "$1" && good "$1" \
                && kept "$1" store-fails "the writer succeeded while the store failed a query" \
                && kept "$1" sentinel-stale "a stale sentinel let the writer write" \
                && deployed "$1"
            }

            cases ${lib.getExe writers.real} || exit 1
            grep -E '^(UNEXPECTED|VIOLATION)' server.log && { echo "the fixture store saw an unexpected query"; exit 1; }
            ${lib.concatMapStrings (name: ''
              said=$(cases ${lib.getExe writers.${name}} 2>&1) && { echo "mutant ${name} passed every case"; exit 1; }
              grep -qF ${lib.escapeShellArg expected.${name}} <<<"$said" \
                || { echo "mutant ${name} failed otherwise: $said"; exit 1; }
              echo "mutant ${name}: $(grep -F FAIL <<<"$said" | tail -1)"
            '') (builtins.attrNames mutants)}
            kill "$server"
            touch $out
          '';
    };
}
