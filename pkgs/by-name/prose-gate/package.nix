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
  uncomment-bin,
  vale,
  comment-gate,
}:
let
  slop = fetchFromGitHub {
    owner = "Syntaf";
    repo = "vale-llm-slop";
    rev = "v0.1.0";
    hash = "sha256-cZFy3YZbIVWJYs43Y0/PI4mgTmWaSX/IOyZMqD55Y7c=";
  };
  tools = [
    git
    jujutsu
    uncomment-bin
    vale
  ];

  source = builtins.readFile ./prose_gate.py;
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
        mutant "judges-untouched-lines" "changed = [n for n in on if n in added]"
          "changed = [n for n in on if n]";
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
      test = "test_misspelled_rule_in_the_configuration_stops";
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
      test = "test_modals_never_touch_a_specification";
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
    root = ./.;
    fileset = lib.fileset.unions [
      ./prose_gate.py
      ./vale.ini
      ./styles
    ];
  };
  nativeBuildInputs = [ makeWrapper ];
  installPhase = ''
    runHook preInstall
    share=$out/share/prose-gate
    mkdir -p $share/styles $out/libexec/prose-gate
    cp -r styles/Prose ${slop}/styles/Slop ${slop}/styles/STE $share/styles/
    cp ${slop}/LICENSE $share/LICENSE.vale-llm-slop
    substitute vale.ini $share/vale.ini --subst-var-by styles $share/styles
    cp prose_gate.py $out/libexec/prose-gate/
    cp ${comment-gate.module} $out/libexec/prose-gate/comment_gate.py
    makeWrapper ${lib.getExe python3} $out/bin/prose-gate \
      --add-flags $out/libexec/prose-gate/prose_gate.py \
      --prefix PATH : ${lib.makeBinPath tools} \
      --set PROSE_GATE_CONFIG $share/vale.ini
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
        cp ${./test_prose_gate.py} tests/test_prose_gate.py
        python3 tests/test_prose_gate.py
        ${lib.concatMapStrings (
          { name, value }:
          ''
            cp ${value.program} tests/prose_gate.py
            if python3 tests/test_prose_gate.py Gate.${value.test} > mutant.log 2>&1; then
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
    license = lib.licenses.mit;
    mainProgram = "prose-gate";
    platforms = lib.platforms.unix;
  };
})
