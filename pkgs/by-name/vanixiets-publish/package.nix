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
  openssh,
  comment-gate,
  prose-gate,
}:
let
  tools = [
    jujutsu
    git
    gh
    openssh
  ];

  source = builtins.readFile ./publish.py;
  judgeCall = "    judge_commits(judged)\n";
  pushCall = "        push(checkout, args.change, rev, args.bookmark, published)\n";
  mutant =
    name: from: to:
    assert lib.assertMsg (lib.all (
      text: lib.hasInfix text source
    ) from) "vanixiets-publish mutant ${name}: the text it replaces no longer occurs in publish.py";
    writeText "publish-mutant-${name}.py" (builtins.replaceStrings from to source);
  # Each mutant breaks one property of the gates' place in publish,
  # and the named test must fail on an assertion against it.
  mutants = {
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
    fileset = ./publish.py;
  };
  nativeBuildInputs = [ makeWrapper ];
  installPhase = ''
    install -Dm644 publish.py $out/libexec/vanixiets-publish/publish.py
    for command in publish rebuild-join; do
      makeWrapper ${lib.getExe python3} $out/bin/$command \
        --add-flags "$out/libexec/vanixiets-publish/publish.py $command" \
        --prefix PATH : ${lib.makeBinPath tools} \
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
        src = lib.fileset.toSource {
          root = ./.;
          fileset = lib.fileset.unions [
            ./publish.py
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
            cp ${value.program} mutant/publish.py
            if HOME=$TMPDIR python3 mutant/test_publish.py Publish.${value.test} > mutant.log 2>&1; then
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
    license = lib.licenses.mit;
    mainProgram = "publish";
    platforms = lib.platforms.unix;
  };
}
