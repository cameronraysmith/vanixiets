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
      program = mutant "question-kept-by-voice" "social = stays_with_voice(thought)" "social = True";
      test = "HandOff.test_the_hand_off_carries_the_persons_words";
    };
    each-segment-handed-on = {
      program =
        mutant "each-segment-handed-on" "return actions + (self.dispatch(sent=True) if sent else [])"
          "return actions + self.dispatch(sent=True)";
      test = "HandOff.test_segments_of_one_thought_are_handed_on_once_and_joined";
    };
    resumed-speech-ignored = {
      program = mutant "resumed-speech-ignored" "            self.dispatch_task.cancel()\n" "";
      test = "WholeThought.test_speech_resumed_within_the_pause_joins_the_thought";
    };
    on-it-despite-answer = {
      program =
        mutant "on-it-despite-answer"
          "self.final.append(text)\n            self.awaiting.discard(ev.get(\"delegation_item_id\"))\n"
          "self.final.append(text)\n";
      test = "HandOff.test_on_it_is_not_said_once_the_answer_has_come";
    };
    on-it-every-hand-off = {
      program = mutant "on-it-every-hand-off" "        if self.acked:\n            return []\n" "";
      test = "HandOff.test_on_it_is_said_once_per_wait_for_an_answer";
    };
    on-it-never-again = {
      program = mutant "on-it-never-again" "            self.acked = False\n" "";
      test = "HandOff.test_on_it_is_said_once_per_wait_for_an_answer";
    };
    relay-over-the-voice = {
      program = mutant "relay-over-the-voice" "                await self.until_voice_is_done()\n" "";
      test = "WholeThought.test_an_answer_waits_for_the_voice_to_finish_its_reply";
    };
    reading-shown-twice = {
      program =
        mutant "reading-shown-twice"
          "        kind = ev.get(\"type\")\n        if kind == \"response.output_audio.delta\":\n            return [(\"audio\", ev.get(\"delta\", \"\"))]\n        if kind == \"error\":\n            return [(\"omp\", {\"type\": \"error\", \"message\": _error_message(ev)})]\n        return []\n"
          "        return self.from_conv(ev)\n";
      test = "HandOff.test_a_reading_is_heard_but_not_shown_again";
    };
    transcription-cut-short = {
      program =
        mutant "transcription-cut-short" "TRANSCRIPTION_LIMIT_SECONDS = 15"
          "TRANSCRIPTION_LIMIT_SECONDS = 3";
      test = "WholeThought.test_a_slow_transcription_still_joins_its_thought";
    };
    voice-over-the-relay = {
      program =
        mutant "voice-over-the-relay"
          "        if self.mapper.voice_would_answer():\n            await self.until_relay_is_done()\n"
          "";
      test = "WholeThought.test_the_voice_waits_for_an_answer_being_read";
    };
    answer-into-conversation = {
      program =
        mutant "answer-into-conversation" ''return [("relay", text)] if text else []''
          ''return [("conv", _user_message(text)), ("conv", {"type": "response.create"})] if text else []'';
      test = "HandOff.test_the_final_answer_is_read_aloud_by_the_relay_only";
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
    license = lib.licenses.asl20;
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
