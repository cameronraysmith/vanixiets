# fleet-records: makes the telemetry store's tables of alert episodes, deploys
# and rule changes from the rows the store already holds. It reads with an
# account that can only read and appends the rows as lines for the collector.
{
  lib,
  writers,
  runCommand,
  python3,
}:
let
  source = builtins.readFile ./fleet_records.py;

  # Each mutant breaks one behavior of the program, and the named test must fail on
  # an assertion against it.
  mutants = {
    told-closes = {
      from = ''[r for r in rs if r["state"] in ("fired", "resolved")][-1]'';
      to = "rs[-1]";
      test = "Episodes.test_told_neither_opens_nor_closes";
    };
    lost-end-stays-open = {
      from = "elif any(t > first for t in begun[rule, apart, host]):";
      to = "elif False:";
      test = "Episodes.test_one_that_began_anew_had_ended";
    };
    healthy-by-default = {
      from = ''"changed": "not_known", "ended": "not_known",'';
      to = ''"changed": "not_known", "ended": "healthy",'';
      test = "Deploys.test_nothing_is_healthy_for_want_of_bad_news";
    };
    key-moves-with-the-request = {
      from = "            first.update(fields)\n";
      to = "            first.update(fields, began=q[\"ts\"])\n";
      test = "Deploys.test_a_request_does_not_change_the_key";
    };
    first-run-calls-all-new = {
      from = ''("added" if known else "recorded")'';
      to = ''"added"'';
      test = "Rules.test_the_first_run_calls_nothing_new";
    };
    cut-line-spoils-the-next = {
      from = ''lines = "\n" + lines'';
      to = "pass";
      test = "Runs.test_a_line_that_was_cut_off_is_made_good";
    };
    failed-look-goes-on = {
      from = ''row["covers_to"] = old["covers_to"]'';
      to = "pass";
      test = "Runs.test_a_failed_run_does_not_carry_the_look_on";
    };
    explained-too-late = {
      from = ''"since": begin - DAY'';
      to = ''"since": begin'';
      test = "Runs.test_what_is_older_than_the_span_stays_as_it_was_written";
    };
    error-at-the-first-deploy = {
      from = ''now - system["since"] > HOUR'';
      to = "True";
      test = "Runs.test_a_system_not_yet_on_record_is_told_and_no_error_for_an_hour";
    };
    unsaid-is-public = {
      from = ''not isinstance(r.get("subjectPrivate"), bool)'';
      to = "False";
      test = "Runs.test_a_rule_that_does_not_say_is_named_and_makes_no_episode";
    };
    open-without-its-rule = {
      from = ''"ended_why": "rule_removed"'';
      to = ''"ended_why": None'';
      test = "Runs.test_an_alert_ends_with_its_rule";
    };
    keys-hide-each-other = {
      from = ''groups[r["rule"], r["apart"] or "", '';
      to = ''groups[r["rule"], r["instance"] or "", '';
      test = "Runs.test_two_keys_are_two_and_neither_is_written";
    };
    rejection-charged-to-another = {
      from = ''r["kind"] == "rejected" and r["ts"] - a["ts"] < HOUR'';
      to = ''r["kind"] == "rejected"'';
      test = "Deploys.test_a_rejection_without_a_switch_is_a_row_of_its_own";
    };
    old-open-alert-never-ends = {
      from = " or r.get(\"episode\") in unfinished";
      to = "";
      test = "Runs.test_an_open_alert_of_any_age_stays_listed_and_gets_its_end";
    };
    old-alert-does-not-open-again = {
      from = " or (e[\"ended_at\"] or 0) >= begin";
      to = "";
      test = "Runs.test_an_open_alert_of_any_age_stays_listed_and_gets_its_end";
    };
    missed-hours-stay-missed = {
      from = "range(max(since // HOUR,";
      to = "range(max(now // HOUR - 1,";
      test = "Runs.test_hours_that_this_program_missed_are_filled_in_later";
    };
    silent-evaluator-is-not-told = {
      from = "now if now - until > PAUSE else until";
      to = "until";
      test = "Runs.test_a_silent_evaluator_is_a_gap_that_grows_and_ends";
    };
    unread-requests-are-none = {
      from = "records is not None and requests is not None";
      to = "records is not None and (requests := requests or []) is not None";
      test = "Runs.test_unread_requests_change_no_deploy_and_no_rule";
    };
    all-rows-each-time = {
      from = ''"absent") != r[n]'';
      to = ''"absent") != object()'';
      test = "Runs.test_a_second_run_writes_only_the_look";
    };
  };
  mutant =
    name:
    { from, to, ... }:
    assert lib.assertMsg (lib.hasInfix from source)
      "fleet-records mutant ${name}: the text it replaces no longer occurs in fleet_records.py";
    builtins.toFile "fleet-records-mutant-${name}.py" (builtins.replaceStrings [ from ] [ to ] source);
in
writers.writePython3Bin "fleet-records" {
  flakeIgnore = [
    "E501"
    "W503"
  ];
} source
// {
  passthru.tests.unit = runCommand "fleet-records-unit" { nativeBuildInputs = [ python3 ]; } ''
    mkdir tests
    cp ${./fleet_records.py} tests/fleet_records.py
    cp ${./test_fleet_records.py} tests/test_fleet_records.py
    python3 tests/test_fleet_records.py
    ${lib.concatMapStrings (
      { name, value }:
      ''
        rm -rf mutant
        mkdir mutant
        cp tests/test_fleet_records.py mutant/
        cp ${mutant name value} mutant/fleet_records.py
        if python3 mutant/test_fleet_records.py ${value.test} > mutant.log 2>&1; then
          echo "mutant ${name}: ${value.test} passed against it"
          exit 1
        fi
        if ! grep -q '^FAIL: ${lib.last (lib.splitString "." value.test)} ' mutant.log; then
          cat mutant.log
          echo "mutant ${name}: ${value.test} did not fail on an assertion"
          exit 1
        fi
        echo "mutant ${name}: ${value.test} fails"
      ''
    ) (lib.attrsToList mutants)}
    touch $out
  '';
  meta = {
    description = "Make the tables of alert episodes, deploys and rule changes from the telemetry store's own rows";
    license = lib.licenses.asl20;
    mainProgram = "fleet-records";
    platforms = lib.platforms.unix;
  };
}
