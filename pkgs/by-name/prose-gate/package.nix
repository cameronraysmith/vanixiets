# The gate as a program, with the rules it is given. What lies in kit/ is a copy
# that nobody edits here; README.md says of what and how to compare it.
{
  lib,
  stdenvNoCC,
  fetchFromGitHub,
  makeWrapper,
  runCommand,
  writeText,
  python3,
  git,
  jujutsu,
  # The comment gate and the dev shell have the same package, so a host takes one
  # copy of it.
  uncomment-bin,
  vale,
  # What only the project's top directory holds, or null when that is the repository's.
  projectHas ? null,
}:
let
  # A file of the same name in kit/styles takes the place of one of its rules. The
  # newest release, v0.1.0, lacks four rules that this commit has.
  slop = fetchFromGitHub {
    owner = "Syntaf";
    repo = "vale-llm-slop";
    # renovate: datasource=git-refs depName=Syntaf/vale-llm-slop packageName=https://github.com/Syntaf/vale-llm-slop currentValue=main
    rev = "4dda3ec6426efa219e493d88396ed5c0471f7454";
    hash = "sha256-4B07P6W1bMRjelFVajWB54+G1NzK4j0Z5KKfSZ1+tfU=";
  };
  ai-tells = fetchFromGitHub {
    owner = "tbhb";
    repo = "vale-ai-tells";
    # renovate: datasource=github-releases depName=tbhb/vale-ai-tells
    tag = "v1.37.0";
    hash = "sha256-GwgAMjcxFqjuGqTc8OP5uvJb2jQiRhkIBxM+DQpauME=";
  };
  tools = [
    git
    jujutsu
    uncomment-bin
    vale
  ];

  source = builtins.readFile ./kit/prose_gate.py;
  mutant =
    name: from: to:
    assert lib.assertMsg (lib.hasInfix from source)
      "prose-gate mutant ${name}: `${from}` no longer occurs in prose_gate.py";
    writeText "prose-gate-mutant-${name}.py" (builtins.replaceStrings [ from ] [ to ] source);
  # Each mutant removes one property of the gate, and the named test must fail
  # on an assertion against it.
  mutants = {
    judges-untouched-lines = {
      program =
        mutant "judges-untouched-lines" "(n := document.numbers[i]) in added]"
          "(n := document.numbers[i])]";
      test = "test_untouched_line_passes";
    };
    reports-the-line-vale-names = {
      program = mutant "reports-the-line-vale-names" "if m is None:" "if True:";
      test = "test_folded_frontmatter_names_the_line";
    };
    skips-comments = {
      program = mutant "skips-comments" "if d.path not in skipped]" "if False]";
      test = "test_comments_are_read_and_code_is_not";
    };
    accepts-a-misspelled-rule = {
      program =
        mutant "accepts-a-misspelled-rule"
          ''if not os.path.isfile(os.path.join(styles, style, name + ".yml")):''
          "if False:";
      test = "test_misspelled_rule_stops";
    };
    accepts-a-bad-exception = {
      program = mutant "accepts-a-bad-exception" "if rule not in names:" "if False:";
      test = "test_bad_exception_stops";
    };
    exception-covers-every-file = {
      program =
        mutant "exception-covers-every-file" "(document.path, rule, normal(match)) not in allowed"
          "(rule, normal(match)) not in {a[1:] for a in allowed}";
      test = "test_exception_allows_one_phrase_in_one_file";
    };
    hides-the-path-from-vale = {
      program = mutant "hides-the-path-from-vale" ''"{i}/{d.path}"'' ''"{i}/{os.path.basename(d.path)}"'';
      test = "test_a_section_for_some_paths_holds";
    };
    judges-other-projects = {
      program = mutant "judges-other-projects" "if projects[p] is None}" "if False}";
      test = "test_only_the_project_is_judged_and_by_its_own_exceptions";
    };
    judges-paths-switched-off = {
      program = mutant "judges-paths-switched-off" "attribute == SWITCHED and" "False and";
      test = "test_paths_with_the_attribute_unset_are_named_and_left_out";
    };
    judges-other-messages = {
      program = mutant "judges-other-messages" "if holds and not touched:" "if False:";
      test = "test_a_message_is_judged_when_the_commit_touches_the_project";
    };
    takes-the-marks-of-the-change = {
      program =
        mutant "takes-the-marks-of-the-change" "marks = marks or selection[2]"
          "marks = selection[2]";
      test = "test_a_change_does_not_bring_its_own_marks";
    };
    judges-the-line-alone = {
      program =
        mutant "judges-the-line-alone" "[*on, *whole(document.lines, on, wide.get(rule))]"
          "[*on]";
      test = "test_a_sentence_counts_when_a_neighbouring_line_of_it_changes";
    };
    joins-the-rows-of-a-table = {
      program = mutant "joins-the-rows-of-a-table" "or ROW.match(lines[first]):" "or False:";
      test = "test_a_row_and_an_item_count_by_themselves";
    };
    names-every-text-in-one-command = {
      program =
        mutant "names-every-text-in-one-command" "COMMAND_LENGTH = 500_000"
          "COMMAND_LENGTH = 1 << 40";
      test = "test_more_texts_than_one_command_can_name";
    };
    ignores-the-settings = {
      program = mutant "ignores-the-settings" "if not text.strip():" "if True:";
      test = "test_a_project_sets_a_rule_otherwise";
    };
    hands-on-the-environment = {
      program = mutant "hands-on-the-environment" "env=cg.bare_environment(tmp)," "env=os.environ,";
      test = "test_the_programs_get_no_variable_of_the_caller";
    };
    warnings-stop = {
      program = mutant "warnings-stop" "return 1 if stopping" "return 1 if findings";
      test = "test_a_warning_is_shown_and_stops_nothing";
    };
    passes-over-nothing = {
      program = mutant "passes-over-nothing" "if args.hook and not args.pathspec:" "if False:";
      test = "test_hook_without_files_stops";
    };
    obeys-the-switch = {
      program =
        mutant "obeys-the-switch" ''re.sub(r"\bvale\b", "VALE", "\n".join(document.lines))''
          ''"\n".join(document.lines)'';
      test = "test_switching_vale_off_is_refused_and_has_no_effect";
    };
    ignores-the-switch = {
      program = mutant "ignores-the-switch" "if number in added and SWITCH" "if False and SWITCH";
      test = "test_switching_vale_off_is_refused_and_has_no_effect";
    };
    judges-vendored-files = {
      program = mutant "judges-vendored-files" ''in ("set", "true")'' "in ()";
      test = "test_generated_and_vendored_files_are_named_and_left_out";
    };
  };
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "prose-gate";
  version = "0.1.0";
  src = lib.fileset.toSource {
    root = ./kit;
    fileset = lib.fileset.unions [
      ./kit/prose_gate.py
      ./kit/change.py
      ./kit/styles
    ];
  };
  nativeBuildInputs = [ makeWrapper ];
  installPhase = ''
    runHook preInstall
    share=$out/share/prose-gate
    mkdir -p $share/styles $out/libexec/prose-gate
    cp -r ${slop}/styles/{Slop,STE} ${ai-tells}/styles/{ai-tells,ai-tells-commits} $share/styles/
    chmod -R u+w $share/styles
    cp -r styles/. $share/styles/
    cp ${slop}/LICENSE $share/LICENSE.vale-llm-slop
    cp ${ai-tells}/LICENSE $share/LICENSE.vale-ai-tells
    substitute ${./kit/rules.ini} $share/vale.ini --subst-var-by styles $share/styles
    cp prose_gate.py change.py $out/libexec/prose-gate/
    makeWrapper ${lib.getExe python3} $out/bin/prose-gate \
      --add-flags $out/libexec/prose-gate/prose_gate.py \
      --prefix PATH : ${lib.makeBinPath tools} \
      --set-default PROSE_GATE_CONFIG $share/vale.ini ${
        lib.optionalString (
          projectHas != null
        ) "--set-default PROSE_GATE_PROJECT_HAS ${lib.escapeShellArg projectHas}"
      }
    runHook postInstall
  '';

  passthru.tests.self-test =
    runCommand "prose-gate-self-test"
      {
        nativeBuildInputs = [ python3 ] ++ tools;
        PROSE_GATE_CONFIG = "${finalAttrs.finalPackage}/share/prose-gate/vale.ini";
      }
      ''
        cp -r ${finalAttrs.finalPackage}/libexec/prose-gate tests
        chmod -R u+w tests
        cp ${./kit/prose_gate_test.py} tests/prose_gate_test.py
        python3 tests/prose_gate_test.py
        ${lib.concatMapStrings (
          { name, value }:
          ''
            cp ${value.program} tests/prose_gate.py
            if python3 tests/prose_gate_test.py Gate.${value.test} > mutant.log 2>&1; then
              echo "mutant ${name}: ${value.test} passed against it"
              exit 1
            fi
            if ! grep -q '^FAIL: ${value.test} ' mutant.log || grep -q '^ERROR: ' mutant.log; then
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
    description = "Fail a change whose added or edited prose carries a stock phrase";
    # Some rules in kit/styles are changed copies, and the others are fetched.
    license = with lib.licenses; [
      asl20
      mit
    ];
    mainProgram = "prose-gate";
    platforms = lib.platforms.unix;
  };
})
