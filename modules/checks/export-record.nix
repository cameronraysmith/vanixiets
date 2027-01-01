# checks.x86_64-linux.export-record: pkgs/by-name/export-record as built,
# against a PostgreSQL with nixbot's schema (the pinned input's migrations), a
# repository made here and logs compressed as nixbot's are. Each mutant below,
# the program with one rule removed, must fail the test named for it.
{
  config,
  inputs,
  lib,
  ...
}:
let
  mutate = config.flake.lib.rehearsalMutant;
  program = builtins.readFile ../../pkgs/by-name/export-record/export_record.py;
  # name -> what the mutant replaces, and the test that must fail against it.
  mutants = {
    always-changed = {
      program = [
        "bool(touched)"
        "True or touched"
      ];
      test = "a_push_that_changed_the_member_and_one_that_did_not";
    };
    last-commit-alone = {
      program = [
        ''f"{before}..{commit}"''
        ''f"{commit}^..{commit}"''
      ];
      test = "a_push_of_several_commits_changed_what_any_of_them_touched";
    };
    own-effect-alone = {
      program = [
        "(commit in place and"
        "(False and commit in place and"
      ];
      test = "two_pushes_exported_together";
    };
    held-is-published = {
      program = [
        "state=(?:pushed|same|behind-[0-9]+)"
        "state="
      ];
      test = "an_effect_that_was_green_and_held_the_commit_published_nothing";
    };
    last-effect-counts = {
      program = [
        "for e in exports if"
        "for e in reversed(exports) if"
      ];
      test = "the_first_effect_that_holds_a_push_counts";
    };
    any-export-holds = {
      program = [
        "place.get(here, -1) > place[commit]"
        "True"
      ];
      test = "a_later_push_is_not_in_an_earlier_export";
    };
    lost-push-exported = {
      program = [
        "commit in place and place.get(here, -1) > place[commit]"
        "place.get(here, -1) > place.get(commit, -1)"
      ];
      test = "a_push_that_main_no_longer_has";
    };
    written-again = {
      program = [
        ''if push["commit"] not in known]''
        "]"
      ];
      test = "each_push_is_written_once_and_a_cut_line_is_made_good";
    };
    cut-line-spoils-the-next = {
      program = [
        ''lines = "\n" + lines''
        "pass"
      ];
      test = "each_push_is_written_once_and_a_cut_line_is_made_good";
    };
  }
  //
    lib.mapAttrs
      (_: program: {
        inherit program;
        test = "only_pushes_to_main_of_the_repository_and_its_own_effect_count";
      })
      {
        requests-too = [
          " AND w.payload ->> 'pr_number' IS NULL"
          ""
        ];
        tags-too = [
          " AND w.payload ->> 'tag' IS NULL"
          ""
        ];
        every-branch = [
          "w.payload ->> 'branch' = p.default_branch"
          "true"
        ];
        every-repository = [
          " AND w.payload ->> 'forge_repo_id' = p.forge_repo_id"
          ""
        ];
        checks-too = [
          "e.kind = 'push' AND "
          ""
        ];
        failed-too = [
          "e.status = 'succeeded'"
          "true"
        ];
        every-effect = [
          "regexp_replace(e.name, '^.*[.]', '') = 'publish-' || :'member'"
          "true"
        ];
        every-project = [
          "JOIN project p ON p.id = e.project_id"
          "JOIN project p ON true"
        ];
        every-member = [
          "{re.escape(member)}"
          "[a-z-]+"
        ];
        quoted-lines-too = [
          "^PUBLISHED"
          "PUBLISHED"
        ];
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
      testSizes.checks.export-record = {
        class = "medium";
        measured = false;
      };
      checks.export-record =
        let
          tests = ./export-record/test_export_record.py;
        in
        pkgs.runCommand "export-record"
          {
            nativeBuildInputs = [
              pkgs."postgresql_${config.flake.lib.devloopCollection.postgresqlMajor}"
              pkgs.git
              (pkgs.python3.withPackages (python: [ python.zstandard ]))
            ];
          }
          ''
            export HOME=$TMPDIR GIT_CONFIG_NOSYSTEM=1
            git config --global user.name test
            git config --global user.email test@example.invalid

            export PGHOST=$TMPDIR PGDATA=$TMPDIR/data PGUSER=postgres PGDATABASE=nixbot
            initdb -U postgres --auth=trust >initdb.log
            pg_ctl -w -o "-k $TMPDIR -c listen_addresses= -c fsync=off" -l postgres.log start
            createdb nixbot
            for migration in ${inputs.nixbot}/nixbot/nixbot/migrations/*.sql; do
              psql -Xq1 -v ON_ERROR_STOP=1 -f "$migration" >/dev/null
            done

            PROGRAM=${lib.getExe self'.packages.export-record} python3 ${tests}
            # against NAME TEST PROGRAM: the test must fail on an assertion.
            against() {
              if PROGRAM="python3 $3" python3 ${tests} "Exports.test_$2" >mutant.log 2>&1; then
                echo "mutant $1: test_$2 passed against it"
                exit 1
              fi
              if ! grep -q "^FAIL: test_$2 " mutant.log; then
                cat mutant.log
                echo "mutant $1: test_$2 did not fail on an assertion"
                exit 1
              fi
              echo "mutant $1: test_$2 fails"
            }
            ${lib.concatStrings (
              lib.mapAttrsToList (name: change: ''
                against ${name} ${change.test} ${
                  builtins.toFile "export-record-${name}.py" (mutate name program change.program)
                }
              '') mutants
            )}
            pg_ctl -m immediate stop >/dev/null
            touch $out
          '';
    };
}
