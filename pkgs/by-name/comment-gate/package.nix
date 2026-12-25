{
  lib,
  writers,
  writeText,
  makeWrapper,
  symlinkJoin,
  runCommand,
  python3,
  git,
  jujutsu,
  uncomment-bin,
}:
let
  source = builtins.readFile ./comment_gate.py;
  unwrapped = writers.writePython3Bin "comment-gate" {
    flakeIgnore = [ "E501" ];
  } source;
  tools = [
    git
    jujutsu
    uncomment-bin
  ];

  # Each mutant removes one property of how a change reaches the gate; the
  # self-test must fail exactly the scenario whose label `label` reads.
  label =
    constant:
    lib.removeSuffix "\"" (
      lib.removePrefix "${constant} = \"" (
        lib.findFirst (lib.hasPrefix "${constant} = \"")
          (throw "comment-gate mutant: ${constant} no longer occurs in comment_gate.py")
          (lib.splitString "\n" source)
      )
    );
  mutant =
    name: from: to:
    assert lib.assertMsg (lib.hasInfix from source)
      "comment-gate mutant ${name}: `${from}` no longer occurs in comment_gate.py";
    writeText "comment-gate-mutant-${name}.py" (builtins.replaceStrings [ from ] [ to ] source);
  hookJudgesUnrouted = "staged, base, pathspec = False, \"HEAD\", literal";
  mutants = [
    {
      name = "staged-passes-in-jj";
      program = mutant "staged-passes-in-jj" "if args.staged and jj_change_unseen(root):" "if False:";
      scenario = label "JJ_NOTHING_STAGED";
    }
    {
      name = "hook-judges-the-whole-index";
      program =
        mutant "hook-judges-the-whole-index" "staged, pathspec = True, literal"
          "staged, pathspec = True, []";
      scenario = label "HOOK_SPLIT";
    }
    {
      name = "hook-ignores-unrouted-edits";
      program =
        mutant "hook-ignores-unrouted-edits" "if is_jj_checkout(root) and index_matches_head(root):"
          "if False:";
      scenario = label "HOOK_UNROUTED_NAMED";
    }
    {
      name = "hook-judges-unnamed-files";
      program =
        mutant "hook-judges-unnamed-files" hookJudgesUnrouted
          "staged, base, pathspec = False, \"HEAD\", []";
      scenario = label "HOOK_UNNAMED";
    }
    {
      name = "hook-judges-routed-edits";
      program =
        mutant "hook-judges-routed-edits" hookJudgesUnrouted
          "staged, base, pathspec = False, \"HEAD^\", literal";
      scenario = label "HOOK_ROUTED";
    }
    {
      name = "hook-without-files-judges-the-tree";
      program =
        mutant "hook-without-files-judges-the-tree" "if args.hook and not args.pathspec:"
          "if False:";
      scenario = label "HOOK_NO_FILES";
    }
  ];

  comment-gate = symlinkJoin {
    name = "comment-gate";
    paths = [ unwrapped ];
    nativeBuildInputs = [ makeWrapper ];
    postBuild = ''
      mkdir -p $out/share/comment-gate
      cp -r ${./fixtures} $out/share/comment-gate/fixtures
      wrapProgram $out/bin/comment-gate \
        --prefix PATH : ${lib.makeBinPath tools} \
        --set COMMENT_GATE_FIXTURES $out/share/comment-gate/fixtures
    '';
    # prose-gate imports it.
    passthru.module = ./comment_gate.py;
    passthru.tests.self-test =
      runCommand "comment-gate-self-test" { nativeBuildInputs = [ python3 ] ++ tools; }
        ''
          ${lib.getExe comment-gate} self-test
          ${lib.concatMapStrings (m: ''
            if python3 ${m.program} self-test ${./fixtures} > mutant.log 2>&1; then
              echo "mutant ${m.name}: the self-test passed against it"
              exit 1
            fi
            if [ "$(grep '^FAIL ' mutant.log | cut -d: -f1)" != ${lib.escapeShellArg "FAIL ${m.scenario}"} ]; then
              cat mutant.log
              echo "mutant ${m.name}: the self-test did not fail exactly the scenario ${lib.escapeShellArg m.scenario}"
              exit 1
            fi
            echo "mutant ${m.name}: the self-test fails only the scenario ${lib.escapeShellArg m.scenario}"
          '') mutants}
          touch $out
        '';
    meta = {
      description = "Fail a change whose added comments carry ids, dates, measurements, history or banners";
      license = lib.licenses.mit;
      mainProgram = "comment-gate";
    };
  };
in
comment-gate
