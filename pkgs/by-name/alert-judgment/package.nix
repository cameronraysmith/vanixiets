# alert-judgment: records whether an alert was real, needed action, and what
# becomes of its rule, in the PostgreSQL database that schema.sql makes, and
# copies its closed-list fields to the telemetry store. The schema is installed
# as share/alert-judgment/schema.sql.
{
  lib,
  writers,
  writeText,
  runCommand,
  symlinkJoin,
  python3,
  postgresql_16,
}:
let
  python = python3.withPackages (p: [ p.psycopg ]);
  unwrapped = writers.writePython3Bin "alert-judgment" {
    libraries = [ python3.pkgs.psycopg ];
    flakeIgnore = [ "E501" ];
  } (builtins.readFile ./alert_judgment.py);

  # Each mutant drops one rule of the schema or the command, and the named test
  # must fail on an assertion against it.
  mutants = {
    cause-not-required = {
      file = "schema.sql";
      from = "  cause_text one_line NOT NULL,\n";
      to = "  cause_text one_line,\n";
      test = "Refusals.test_no_cause";
    };
    judge-not-required = {
      file = "schema.sql";
      from = "  judge one_line NOT NULL,\n";
      to = "  judge one_line,\n";
      test = "Refusals.test_no_judge";
    };
    episodes-not-required = {
      file = "schema.sql";
      from = "    IF (part ->> 'about' = 'episodes') <> (episodes IS NOT NULL) THEN\n";
      to = "    IF false THEN\n";
      test = "Refusals.test_no_episodes";
    };
    unknown-episode-accepted = {
      file = "alert_judgment.py";
      from = "    if missing:\n";
      to = "    if False:\n";
      test = "Refusals.test_an_episode_that_the_store_does_not_have";
    };
    judged-twice = {
      file = "schema.sql";
      from = "    IF judged.episodes > 0 THEN\n";
      to = "    IF false THEN\n";
      test = "Refusals.test_an_episode_already_judged";
    };
    judged-at-once = {
      file = "schema.sql";
      from = "  LOCK TABLE judgment IN SHARE ROW EXCLUSIVE MODE;\n";
      to = "";
      test = "Records.test_two_sessions_at_once_cannot_both_judge_an_episode";
    };
    open-list = {
      file = "schema.sql";
      from = "'cannot_tell')";
      to = "'cannot_tell', 'perhaps')";
      test = "Refusals.test_a_word_outside_a_closed_list";
    };
    change-without-link = {
      file = "schema.sql";
      from = "coalesce(on_rule IN ('change', 'remove'), false) = (rule_link IS NOT NULL)";
      to = "true";
      test = "Refusals.test_a_change_without_a_link";
    };
    keep-without-reason = {
      file = "schema.sql";
      from = "(on_rule IS NOT DISTINCT FROM 'keep') = (keep_reason IS NOT NULL)";
      to = "true";
      test = "Refusals.test_a_rule_kept_without_a_reason";
    };
    real-where-nothing-happened = {
      file = "schema.sql";
      from = "CHECK (NOT (happened = 'nothing' AND \"real\" = 'yes'))";
      to = "CHECK (true)";
      test = "Refusals.test_a_notice_is_not_real_where_nothing_happened";
    };
    reading-less-strict = {
      file = "schema.sql";
      from = "CHECK (NOT tells_only_the_end(reason))";
      to = "CHECK (true)";
      test = "Refusals.test_a_second_reading_is_refused_as_a_judgment_is";
    };
    cannot-tell-copied-as-no = {
      file = "alert_judgment.py";
      from = "WHEN 'no' THEN false END";
      to = "ELSE false END";
      test = "Mirror.test_an_answer_that_nobody_can_give_is_empty_in_the_store_and_a_word_in_the_truth";
    };
    rules-mixed = {
      file = "alert_judgment.py";
      from = "    if len(rules) > 1:\n";
      to = "    if False:\n";
      test = "Refusals.test_episodes_of_several_rules";
    };
    cause-half-replaced = {
      file = "schema.sql";
      from = "  IF standing IS NOT NULL THEN\n";
      to = "  IF false THEN\n";
      test = "Causes.test_a_correction_replaces_the_whole_cause";
    };
    repeated-episode-unnamed = {
      file = "schema.sql";
      from = "(notice_flaw = 'repeats') = (repeats IS NOT NULL)";
      to = "true";
      test = "Refusals.test_a_notice_that_repeats_without_the_episode_it_repeats";
    };
    needed-action-assumed-by-the-database = {
      file = "schema.sql";
      from = "(part ->> 'needed_action')::judgment_answer,\n";
      to = "coalesce(part ->> 'needed_action', 'no')::judgment_answer,\n";
      test = "Refusals.test_needed_action_is_never_assumed";
    };
    needed-action-assumed-by-the-command = {
      file = "alert_judgment.py";
      from = "\"--needed-action\", required=True,";
      to = "\"--needed-action\", default=\"no\",";
      test = "Refusals.test_needed_action_is_never_assumed";
    };
    end-taken-for-a-cause = {
      file = "schema.sql";
      from = "CHECK (NOT tells_only_the_end(cause_text))";
      to = "CHECK (true)";
      test = "Refusals.test_a_cause_that_only_tells_the_end";
    };
    control-characters-in-the-database = {
      file = "schema.sql";
      from = "CHECK (VALUE !~ '[\\u0001-\\u001f\\u007f-\\u009f\\u2028\\u2029]')";
      to = "CHECK (true)";
      test = "Refusals.test_line_breaks_and_control_characters";
    };
    judge-reads-again = {
      file = "schema.sql";
      from = "        AND lower(btrim(judge)) = lower(btrim(entry ->> 'reader'))\n";
      to = "        AND false\n";
      test = "Refusals.test_a_reading_by_the_session_that_judged";
    };
    time-from-the-caller = {
      file = "schema.sql";
      from = "  IF unknown IS NOT NULL THEN\n";
      to = "  IF false THEN\n";
      test = "Refusals.test_what_the_caller_may_not_set";
    };
    account-of-the-owner = {
      file = "schema.sql";
      from = "      session_user,\n      at_time,\n";
      to = "      current_user,\n      at_time,\n";
      test = "Records.test_time_and_account_are_the_connections";
    };
    replaced-twice = {
      file = "schema.sql";
      from = "  CONSTRAINT judgment_replaced_once UNIQUE (replaces),\n";
      to = "";
      test = "Records.test_a_judgment_is_replaced_once";
    };
    judgments-deleted = {
      file = "schema.sql";
      from = "BEFORE UPDATE OR DELETE OR TRUNCATE ON judgment\n";
      to = "BEFORE UPDATE OR TRUNCATE ON judgment\n";
      test = "Records.test_nobody_updates_or_deletes_and_only_the_function_inserts";
    };
    copied-at-another-time = {
      file = "alert_judgment.py";
      from = "\"read_at\": US.format(\"read_at\")";
      to = "\"read_at\": US.format(\"clock_timestamp()\")";
      test = "Mirror.test_a_second_mirror_changes_no_row";
    };
    blind-assumed-by-the-database = {
      file = "schema.sql";
      from = "(entry ->> 'blind')::boolean";
      to = "coalesce((entry ->> 'blind')::boolean, true)";
      test = "Refusals.test_whether_a_reading_was_blind_is_never_assumed";
    };
    blind-assumed-by-the-command = {
      file = "alert_judgment.py";
      from = "\"--blind\", required=True,";
      to = "\"--blind\", default=\"yes\",";
      test = "Refusals.test_whether_a_reading_was_blind_is_never_assumed";
    };
    blind-copied-as-another-value = {
      file = "alert_judgment.py";
      from = "\"blind\": \"blind\"";
      to = "\"blind\": \"true\"";
      test = "Mirror.test_whether_a_reading_was_blind_is_copied_as_stated";
    };
    sentence-copied = {
      file = "alert_judgment.py";
      from = "\"rule\": \"rule::text\"";
      to = "\"rule\": \"cause_text::text\"";
      test = "Mirror.test_no_sentence_and_no_name_reaches_the_store";
    };
  };
  mutant =
    name:
    {
      file,
      from,
      to,
      ...
    }:
    let
      source = builtins.readFile (./. + "/${file}");
    in
    assert lib.assertMsg (lib.hasInfix from source)
      "alert-judgment mutant ${name}: the text it replaces no longer occurs in ${file}";
    writeText "alert-judgment-mutant-${name}" (builtins.replaceStrings [ from ] [ to ] source);
in
symlinkJoin {
  name = "alert-judgment";
  paths = [ unwrapped ];
  postBuild = ''
    install -Dm444 ${./schema.sql} $out/share/alert-judgment/schema.sql
  '';
  passthru.tests.unit =
    runCommand "alert-judgment-unit"
      {
        nativeBuildInputs = [
          python
          postgresql_16
        ];
        # The stand-in for the store listens on 127.0.0.1.
        __darwinAllowLocalNetworking = true;
        src = lib.fileset.toSource {
          root = ./.;
          fileset = lib.fileset.unions [
            ./alert_judgment.py
            ./schema.sql
            ./test_alert_judgment.py
          ];
        };
      }
      ''
        export HOME=$TMPDIR
        cp -r $src tests
        chmod -R u+w tests
        export PGHOST=$TMPDIR
        initdb -D server -U owner -A trust -E UTF8 --no-locale --no-sync > /dev/null
        pg_ctl -D server -l server.log -w start \
          -o "-c listen_addresses= -c unix_socket_directories=$PGHOST -c fsync=off" > /dev/null
        trap 'pg_ctl -D server -m immediate stop > /dev/null' EXIT
        python3 tests/test_alert_judgment.py
        ${lib.concatMapStrings (
          { name, value }:
          ''
            rm -rf mutant
            cp -r tests mutant
            cp ${mutant name value} mutant/${value.file}
            if python3 mutant/test_alert_judgment.py ${value.test} > mutant.log 2>&1; then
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
    description = "Record whether an alert was real, needed action, and what becomes of its rule";
    license = lib.licenses.asl20;
    mainProgram = "alert-judgment";
    platforms = lib.platforms.unix;
  };
}
