{
  lib,
  stdenvNoCC,
  makeWrapper,
  runCommand,
  writeText,
  python3,
  jujutsu,
  git,
  gh,
  gitleaks,
  openssh,
  comment-gate,
  prose-gate,
  vanixiets-root,
}:
let
  tools = [
    jujutsu
    git
    gh
    openssh
    vanixiets-root
  ];

  source = builtins.readFile ./publish.py;
  judgeCall = "    judge_commits(judged)\n";
  pushCall = "        push(checkout, args.change, rev, args.bookmark, published)\n";
  mutantOf =
    text: name: from: to:
    assert lib.assertMsg (lib.all (
      part: lib.hasInfix part text
    ) from) "vanixiets-publish mutant ${name}: the text it replaces no longer occurs";
    writeText "publish-mutant-${name}.py" (builtins.replaceStrings from to text);
  mutant = mutantOf source;
  gitleaksDefaults = "${gitleaks.src}/config/gitleaks.toml";
  scanCall = "    scan_for_secrets(rev, main, dict(zip(commits, descriptions)), shown)\n";
  scanMutant = name: from: to: {
    file = "secret_scan.py";
    program = mutantOf (builtins.readFile ./secret_scan.py) name [ from ] [ to ];
  };
  # Each mutant breaks one property of the gates' place in publish or of the
  # secret scan, and the named test must fail on an assertion against it.
  mutants = {
    secret-scan-after-push = {
      program =
        mutant "secret-scan-after-push"
          [ scanCall pushCall ]
          [
            ""
            (pushCall + "    " + scanCall)
          ];
      test = "test_secret_in_one_commit_of_three_blocks_before_anything_is_pushed";
    };
    secret-scan-of-the-net-difference = {
      program =
        mutant "secret-scan-of-the-net-difference"
          [ "added_lines(commit, base, commit)" ]
          [ "added_lines(commit, main, rev)" ];
      test = "test_secret_added_and_removed_again_is_found";
    };
    secret-scan-skips-messages = {
      program =
        mutant "secret-scan-skips-messages"
          [ "message(commit, description)" ]
          [ "message(commit, \"\")" ];
      test = "test_secret_in_a_commit_message_is_found_and_not_printed";
    };
    secret-scan-skips-title-and-body = {
      program =
        mutant "secret-scan-skips-title-and-body"
          [ "message(name, text)" ]
          [ "message(name, \"\")" ];
      test = "test_secret_in_the_title_or_the_lead_is_found";
    };
    secret-scan-skips-merges = {
      program =
        mutant "secret-scan-skips-merges"
          [ "base = parents[0] if parents" ]
          [ "base = commit if len(parents) > 1 else parents[0] if parents" ];
      test = "test_secret_only_in_a_merge_commit_is_found";
    };
    secret-scan-miscounts = {
      program = mutant "secret-scan-miscounts" [ "if scanned != set(carried):" ] [ "if False:" ];
      test = "test_a_commit_the_scan_was_not_given_stops";
    };
    secret-scan-stops-at-a-git-warning =
      scanMutant "secret-scan-stops-at-a-git-warning" "    return result.stdout\n"
        "    return b\"\" if result.stderr else result.stdout\n"
      // {
        test = "test_secret_beside_a_git_warning_is_found";
      };
    secret-scan-passes-without-gitleaks =
      scanMutant "secret-scan-passes-without-gitleaks" "result = _run(\n            [gitleaks,"
        "if not os.path.exists(gitleaks):\n            return [], []\n        result = _run(\n            [gitleaks,"
      // {
        test = "test_missing_gitleaks_stops";
      };
    secret-scan-passes-a-failing-gitleaks =
      scanMutant "secret-scan-passes-a-failing-gitleaks" "if result.returncode != LEAKS:" "if False:"
      // {
        test = "test_failing_gitleaks_stops";
      };
    secret-scan-reports-its-planted-token =
      scanMutant "secret-scan-reports-its-planted-token" "if line > last:"
        "read.add(index)\n        if False:"
      // {
        test = "test_clean_stack_is_scanned_and_published";
      };
    secret-scan-ignores-the-configuration = {
      program =
        mutant "secret-scan-ignores-the-configuration"
          [ "secret_scan.scan(texts, config)" ]
          [ "secret_scan.scan(texts, b\"[extend]\\nuseDefault = true\\n\")" ];
      test = "test_allowed_line_and_path_are_published";
    };
    configuration-change-unsaid = {
      program =
        mutant "configuration-change-unsaid"
          [ "body = note + pull_request_body(lead, descriptions)" ]
          [ "body = pull_request_body(lead, descriptions)" ];
      test = "test_a_new_pull_request_says_that_the_scan_configuration_changes";
    };
    configuration-change-unsaid-later = {
      program = mutant "configuration-change-unsaid-later" [ "    elif note:\n" ] [ "    elif False:\n" ];
      test = "test_an_open_pull_request_says_that_the_scan_configuration_changes";
    };
    scan-stops-at-a-git-warning =
      scanMutant "scan-stops-at-a-git-warning" "    return result.stdout\n"
        "    return b\"\" if result.stderr else result.stdout\n"
      // {
        class = "StagedScan";
        test = "test_secret_beside_a_git_warning_is_found";
      };
    scan-ignores-an-error-line =
      scanMutant "scan-ignores-an-error-line" "if FAILURE.search(log):" "if False:"
      // {
        class = "StagedScan";
        test = "test_an_error_line_with_the_usual_exit_status_stops";
      };
    scan-accepts-an-unread-text =
      scanMutant "scan-accepts-an-unread-text" "        if index in read:" "        if True:"
      // {
        class = "StagedScan";
        test = "test_a_text_missing_from_the_report_stops";
      };
    scan-tolerates-an-unread-file =
      scanMutant "scan-tolerates-an-unread-file"
        "or not any(pattern.search(path) for pattern in patterns)"
        "or text.path == b\"message\""
      // {
        class = "StagedScan";
        test = "test_a_file_skipped_for_another_reason_than_its_path_stops";
      };
    scan-hides-a-listed-path-that-was-read =
      scanMutant "scan-hides-a-listed-path-that-was-read" "        else:\n            number ="
        "        elif not any(pattern.search(os.fsdecode(text.path)) for pattern in patterns):\n            number ="
      // {
        class = "StagedScan";
        test = "test_a_listed_path_that_gitleaks_reads_is_judged";
      };
    scan-takes-any-listed-path-for-allowed =
      scanMutant "scan-takes-any-listed-path-for-allowed" "both = allowlist" "both = False and allowlist"
      // {
        class = "StagedScan";
        test = "test_a_file_skipped_for_another_reason_than_its_path_stops";
      };
    scan-accepts-another-rule-for-its-token =
      scanMutant "scan-accepts-another-rule-for-its-token" "if rule == CANARY_RULE:" "if True:"
      // {
        class = "StagedScan";
        test = "test_a_configuration_that_disables_the_rule_of_the_token_stops";
      };
    scan-accepts-a-silenced-token =
      scanMutant "scan-accepts-a-silenced-token" "if result.returncode != LEAKS:"
        "if result.returncode == 0:\n            return [], allowed\n        if result.returncode != LEAKS:"
      // {
        class = "StagedScan";
        test = "test_a_configuration_that_allows_the_token_stops";
      };
    scan-keeps-archive-names =
      scanMutant "scan-keeps-archive-names" "ARCHIVE.sub(b\"_\", name)" "name"
      // {
        class = "StagedScan";
        test = "test_secret_in_a_file_named_like_an_archive_is_found";
      };
    scan-trusts-the-names-of-lock-files =
      scanMutant "scan-trusts-the-names-of-lock-files" "    if again:\n" "    if False:\n"
      // {
        class = "StagedScan";
        test = "test_only_paths_the_repository_allows_are_left_out";
      };
    tree-scan-passes-over-links =
      scanMutant "tree-scan-passes-over-links" "data = os.readlink(path)" "continue"
      // {
        class = "TreeScan";
        test = "test_every_file_is_scanned";
      };
    tree-scan-ignores-a-whole-file =
      scanMutant "tree-scan-ignores-a-whole-file" "if f\"{f.path}:{f.rule}:{f.line}\" not in entries"
        "if not any(f.path in entry for entry in entries)"
      // {
        class = "TreeScan";
        test = "test_an_ignored_finding_passes_and_its_neighbour_does_not";
      };
    tree-scan-reads-no-ignore-file =
      scanMutant "tree-scan-reads-no-ignore-file" "entries = ignored(root)" "entries = set()"
      // {
        class = "TreeScan";
        test = "test_an_ignored_finding_passes_and_its_neighbour_does_not";
      };
    scan-writes-one-large-file =
      scanMutant "scan-writes-one-large-file" "WINDOW = 90_000" "WINDOW = 90_000_000"
      // {
        class = "StagedScan";
        test = "test_secret_across_two_pieces_of_a_long_line_is_found";
      };
    gate-skipped = {
      program = mutant "gate-skipped" [ judgeCall ] [ "" ];
      test = "test_comment_gate_blocks_before_anything_is_pushed";
    };
    gate-after-push = {
      program =
        mutant "gate-after-push"
          [ judgeCall pushCall ]
          [
            ""
            (pushCall + "    " + judgeCall)
          ];
      test = "test_comment_gate_blocks_before_anything_is_pushed";
    };
    prose-gate-skipped = {
      program = mutant "prose-gate-skipped" [ "in GATES:" ] [ "in GATES[:1]:" ];
      test = "test_prose_gate_blocks_before_anything_is_pushed";
    };
    publishes-another-repository = {
      program =
        mutant "publishes-another-repository"
          [ "\"--own\", args.command]).returncode != 0:" ]
          [ "\"--own\", args.command]).returncode == 7:" ];
      test = "test_refuses_in_a_directory_of_another_repository";
    };
    tip-only = {
      program = mutant "tip-only" [ "judge_commits(judged)" ] [ "judge_commits(judged[-1:])" ];
      test = "test_comment_gate_judges_every_commit_not_only_the_tip";
    };
    unfinished-gate-passes = {
      program =
        mutant "unfinished-gate-passes"
          [ "elif result.returncode != 0:" ]
          [ "elif result.returncode not in (0, 2):" ];
      test = "test_comment_gate_that_cannot_finish_stops";
    };
  };
in
stdenvNoCC.mkDerivation {
  pname = "vanixiets-publish";
  version = "0.1.0";
  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./publish.py
      ./secret_scan.py
    ];
  };
  nativeBuildInputs = [ makeWrapper ];
  installPhase = ''
    install -Dm644 -t $out/libexec/vanixiets-publish publish.py secret_scan.py
    install -Dm644 -t $out/share/vanixiets-publish ${gitleaksDefaults}
    makeWrapper ${lib.getExe python3} $out/bin/scan-staged-secrets \
      --add-flags $out/libexec/vanixiets-publish/secret_scan.py \
      --prefix PATH : ${lib.makeBinPath [ git ]} \
      --set VANIXIETS_GITLEAKS ${lib.getExe gitleaks} \
      --set VANIXIETS_GITLEAKS_DEFAULTS $out/share/vanixiets-publish/gitleaks.toml
    for command in publish rebuild-join; do
      makeWrapper ${lib.getExe python3} $out/bin/$command \
        --add-flags "$out/libexec/vanixiets-publish/publish.py $command" \
        --prefix PATH : ${lib.makeBinPath tools} \
        --set VANIXIETS_GITLEAKS ${lib.getExe gitleaks} \
        --set VANIXIETS_GITLEAKS_DEFAULTS $out/share/vanixiets-publish/gitleaks.toml \
        --set VANIXIETS_COMMENT_GATE ${lib.getExe comment-gate} \
        --set VANIXIETS_PROSE_GATE ${lib.getExe prose-gate}
    done
  '';

  passthru.tests.self-test =
    runCommand "vanixiets-publish-self-test"
      {
        nativeBuildInputs = [ python3 ] ++ tools;
        VANIXIETS_COMMENT_GATE = lib.getExe comment-gate;
        VANIXIETS_PROSE_GATE = lib.getExe prose-gate;
        VANIXIETS_GITLEAKS = lib.getExe gitleaks;
        VANIXIETS_GITLEAKS_DEFAULTS = gitleaksDefaults;
        src = lib.fileset.toSource {
          root = ./.;
          fileset = lib.fileset.unions [
            ./publish.py
            ./secret_scan.py
            ./test_publish.py
            ./fake_gh.py
            ./fixtures
          ];
        };
      }
      ''
        cp -r $src tests
        chmod -R u+w tests
        HOME=$TMPDIR python3 tests/test_publish.py
        ${lib.concatMapStrings (
          { name, value }:
          ''
            rm -rf mutant
            cp -r tests mutant
            cp ${value.program} mutant/${value.file or "publish.py"}
            if HOME=$TMPDIR python3 mutant/test_publish.py ${value.class or "Publish"}.${value.test} > mutant.log 2>&1; then
              echo "mutant ${name}: ${value.test} passed against it"
              exit 1
            fi
            if ! grep -q '^FAIL: ${value.test} ' mutant.log; then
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
    description = "Publish a jj change of vanixiets as a pull request and enqueue it, and rebuild a development join";
    license = lib.licenses.asl20;
    mainProgram = "publish";
    platforms = lib.platforms.unix;
  };
}
