{
  lib,
  writeShellApplication,
  writeText,
  runCommand,
  python3,
  llama-cpp,
  yt-dlp,
  ffmpeg-headless,
}:
let
  python = python3.withPackages (p: [ p.huggingface-hub ]);
  source = builtins.readFile ./transcribe_audio.py;
  # Each mutant breaks one promise of the program, and the named test must
  # fail against it.
  mutants = {
    cut-late = {
      from = "range(end - search, end - window, window)";
      to = "range(end, end + search, window)";
      test = "Splitting.test_pieces_cover_the_audio_once_within_the_limit";
    };
    difference-dropped = {
      from = "        if not differing:\n";
      to = "        if len(differing) > 1:\n";
      test = "Comparing.test_a_differing_name_is_listed_with_every_reading";
    };
    negation-unflagged = {
      from = "flags.append(\"negation\")";
      to = "pass";
      test = "Comparing.test_a_differing_negation_is_flagged";
    };
    leaked-name-unflagged = {
      from = "flags.append(\"word list\")";
      to = "pass";
      test = "Comparing.test_a_listed_name_only_the_draft_has_is_flagged";
    };
    any-match-count = {
      from = "if len(spots) != times:";
      to = "if False:";
      test = "Correcting.test_a_correction_that_matches_nothing_is_refused";
    };
    first-match-taken = {
      from = "if len(spots) != times:";
      to = "if len(spots) < times:";
      test = "Correcting.test_a_correction_that_matches_twice_is_refused";
    };
    any-wording = {
      from = "        if unknown:\n";
      to = "        if False:\n";
      test = "Correcting.test_wording_found_in_no_version_is_refused";
    };
    numbers-follow-word-list = {
      from = "for n, d in enumerate(found, 1) if d[\"differing\"] != [\"captions\"] or d[\"flags\"]]";
      to = "for n, d in enumerate([d for d in found if d[\"differing\"] != [\"captions\"] or d[\"flags\"]], 1)]";
      test = "Correcting.test_a_longer_word_list_keeps_every_number";
    };
    neighbouring-place = {
      from = "place = found[c[\"place\"] - 1]";
      to = "place = found[c[\"place\"] - 2]";
      test = "Correcting.test_a_numbered_place_takes_the_named_version";
    };
    signals-ignored = {
      from = "signal.signal(number, leave)";
      to = "signal.signal(number, signal.SIG_DFL)";
      test = "Serving.test_a_terminated_run_stops_its_server";
    };
    state-readable = {
      from = "os.chmod(path, 0o700)";
      to = "pass";
      test = "Serving.test_the_server_is_reached_only_through_a_private_socket";
    };
    socket-left = {
      from = "        self.remove_socket()\n        self.log.close()";
      to = "        self.log.close()";
      test = "Serving.test_the_server_is_reached_only_through_a_private_socket";
    };
    percent-expanded = {
      from = ".replace(\"%\", \"%%\")";
      to = "";
      test = "Fetching.test_a_directory_name_with_a_percent_sign_is_kept";
    };
    relative-directory = {
      from = "directory = os.path.abspath(directory)";
      to = "pass";
      test = "Fetching.test_a_directory_name_beginning_with_a_dash_is_kept";
    };
    details-after-audio = {
      from = "record(directory, info, int(info.get(\"duration\") or 0))";
      to = "pass";
      test = "Fetching.test_captions_survive_a_refused_audio_download";
    };
    audio-overwritten = {
      from = "(\"audio.wav\", \"qwen.txt\", \"cohere.txt\") if remote";
      to = "() if remote";
      test = "Fetching.test_a_directory_with_audio_is_not_fetched_into";
    };
    plugins-loaded = {
      from = "\"--no-plugin-dirs\", ";
      to = "";
      test = "Fetching.test_a_plugin_of_the_user_is_not_loaded";
    };
    any-site = {
      from = "raise Refusal(f\"{source} is not on YouTube; download its audio and pass the file\")";
      to = "raise Refusal(\"yt-dlp failed\")";
      test = "Fetching.test_only_youtube_addresses_are_fetched";
    };
    details-assumed = {
      from = "details = read(directory, \"source.json\")\n";
      to = "details = read(directory, \"source.json\") or \"{}\"\n";
      test = "Rendering.test_a_directory_without_the_details_is_refused";
    };
    captions-unlabelled = {
      from = "- Transcript: captions only, not checked";
      to = "- Transcript: captions";
      test = "Rendering.test_captions_alone_are_labelled_unchecked";
    };
    unchecked-output = {
      from = "        if corrections is None:\n";
      to = "        corrections = corrections or []\n        if False:\n";
      test = "Rendering.test_model_output_is_not_rendered_without_corrections";
    };
    hash-ignored = {
      from = "if actual != sha256:";
      to = "if False:";
      test = "Models.test_a_file_with_another_hash_is_refused_and_kept";
    };
    stamp-ignores-file = {
      from = "if known.get(real) == stamp:";
      to = "if real in known:";
      test = "Models.test_a_verified_file_that_changes_is_checked_again";
    };
    memory-ignored = {
      from = "if free < NEEDED_BYTES:";
      to = "if False:";
      test = "Memory.test_short_memory_ends_in_the_busy_status";
    };
    small-host-waits = {
      from = "if total() <= NEEDED_BYTES:";
      to = "if False:";
      test = "Memory.test_a_host_too_small_is_refused_at_once";
    };
  };
  mutant =
    name:
    { from, to, ... }:
    assert lib.assertMsg (lib.hasInfix from source)
      "transcribe-audio mutant ${name}: the text it replaces no longer occurs in transcribe_audio.py";
    writeText "transcribe-audio-mutant-${name}.py" (builtins.replaceStrings [ from ] [ to ] source);
in
(writeShellApplication {
  name = "transcribe-audio";
  runtimeInputs = [ python ];
  text = ''
    exec python3 ${./transcribe_audio.py} \
      --models ${./models.json} \
      --llama-server ${lib.getExe' llama-cpp "llama-server"} \
      --yt-dlp ${lib.getExe yt-dlp} \
      --ffmpeg ${lib.getExe ffmpeg-headless} \
      "$@"
  '';
  meta = {
    description = "Transcribe audio with two local speech models and reconcile the results";
    license = lib.licenses.asl20;
    mainProgram = "transcribe-audio";
    platforms = lib.platforms.unix;
  };
}).overrideAttrs
  (old: {
    passthru = (old.passthru or { }) // {
      tests.unit =
        runCommand "transcribe-audio-unit"
          {
            nativeBuildInputs = [ python ];
            YT_DLP = lib.getExe yt-dlp;
            src = lib.fileset.toSource {
              root = ./.;
              fileset = lib.fileset.unions [
                ./transcribe_audio.py
                ./test_transcribe_audio.py
              ];
            };
          }
          ''
            export HOME=$TMPDIR
            cp -r $src tests
            chmod -R u+w tests
            python3 tests/test_transcribe_audio.py
            ${lib.concatStrings (
              lib.mapAttrsToList (name: value: ''
                rm -rf mutant
                cp -r tests mutant
                cp ${mutant name value} mutant/transcribe_audio.py
                if python3 mutant/test_transcribe_audio.py ${value.test} > mutant.log 2>&1; then
                  echo "mutant ${name}: ${value.test} passed against it"
                  exit 1
                fi
                if ! grep -q '^FAIL: ${lib.last (lib.splitString "." value.test)} ' mutant.log; then
                  cat mutant.log
                  echo "mutant ${name}: ${value.test} did not fail on an assertion"
                  exit 1
                fi
                echo "mutant ${name}: ${value.test} fails"
              '') mutants
            )}
            touch $out
          '';
    };
  })
