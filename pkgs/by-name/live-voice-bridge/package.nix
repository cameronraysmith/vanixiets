{
  lib,
  writeShellApplication,
  writeText,
  runCommand,
  python3,
  llama-cpp,
}:
let
  python = python3.withPackages (p: [
    p.aiortc
    p.aiohttp
    p.numpy
  ]);
  source = builtins.readFile ./bridge.py;
  mutant =
    name: from: to:
    assert lib.assertMsg (lib.hasInfix from source)
      "live-voice-bridge mutant ${name}: the text it replaces no longer occurs in bridge.py";
    writeText "bridge-mutant-${name}.py" (builtins.replaceStrings [ from ] [ to ] source);
  # Each mutant breaks one promise of the bridge, and the named test must fail
  # on an assertion against it.
  mutants = {
    question-kept-by-voice = {
      program =
        mutant "question-kept-by-voice"
          "self.answer(turn) if stays_with_voice(text) else self.hand_on(turn)"
          "self.answer(turn)";
      test = "HandOff.test_the_hand_off_carries_the_persons_words";
    };
    word-bag-match = {
      program =
        mutant "word-bag-match" ''return " ".join(words) in SOCIAL_PHRASES''
          "return bool(words) and all(w in {x for p in SOCIAL_PHRASES for x in p.split()} for w in words)";
      test = "Mapping.test_every_question_about_the_persons_work_is_handed_on";
    };
    teardown-before-ended = {
      program =
        mutant "teardown-before-ended" "        self.closed = True\n        self.bridge.ended(self)\n"
          "        self.closed = True\n        await self.pc.close()\n        self.bridge.ended(self)\n";
      test = "CallLifetime.test_a_hanging_teardown_still_ends_the_call";
    };
    no-sideband-deadline = {
      program =
        mutant "no-sideband-deadline"
          "        self.tasks.append(asyncio.ensure_future(self.await_sideband()))\n"
          "";
      test = "CallLifetime.test_a_call_that_never_gets_a_sideband_ends";
    };
    active-dtls-role = {
      program = mutant "active-dtls-role" "    take_dtls_server_role(pc)\n" "";
      test = "Answer.test_the_answer_is_passive_with_one_loopback_candidate";
    };
    interface-host-addresses = {
      program =
        mutant "interface-host-addresses"
          "aioice.ice.get_host_addresses = lambda use_ipv4, use_ipv6: [\"127.0.0.1\"]"
          "pass";
      test = "Answer.test_the_answer_is_passive_with_one_loopback_candidate";
    };
    commentary-spoken = {
      program =
        mutant "commentary-spoken" "if ev.get(\"channel\") == \"commentary\":\n                return []"
          "if False:\n                return []";
      test = "HandOff.test_commentary_is_not_spoken";
    };
  };
in
(writeShellApplication {
  name = "live-voice-bridge";
  runtimeInputs = [ python ];
  text = ''
    exec python3 ${./bridge.py} \
      --llama-server ${lib.getExe' llama-cpp "llama-server"} \
      --weights ${./weights.json} \
      "$@"
  '';
  meta = {
    description = "Answer omp's live voice endpoint on loopback with LFM3-Omni-2B served by llama-server";
    license = lib.licenses.mit;
    mainProgram = "live-voice-bridge";
    platforms = lib.platforms.unix;
  };
}).overrideAttrs
  (old: {
    passthru = (old.passthru or { }) // {
      tests.unit =
        runCommand "live-voice-bridge-unit"
          {
            nativeBuildInputs = [ python ];
            # The answer test binds UDP and TCP sockets on 127.0.0.1.
            __darwinAllowLocalNetworking = true;
            src = lib.fileset.toSource {
              root = ./.;
              fileset = lib.fileset.unions [
                ./bridge.py
                ./test_bridge.py
              ];
            };
          }
          ''
            export HOME=$TMPDIR
            cp -r $src tests
            chmod -R u+w tests
            python3 tests/test_bridge.py
            ${lib.concatMapStrings (
              { name, value }:
              ''
                rm -rf mutant
                cp -r tests mutant
                cp ${value.program} mutant/bridge.py
                if python3 mutant/test_bridge.py ${value.test} > mutant.log 2>&1; then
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
    };
  })
