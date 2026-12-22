import array
import json
import os
import re
import signal
import stat
import subprocess
import sys
import tempfile
import unittest
import unittest.mock

import transcribe_audio as t

QWEN = "We host it on a knot. The change edge is stable. You can write to it. It runs on tangled.sh today."
COHERE = "We host it on a not. The change ID is stable. You can't write to it. It runs on tingle.sh today."
CAPTIONS = "we host it on a not the change ID is stable you can write to it it runs on tingle.sh today"


OTHERS = {"captions": CAPTIONS, "cohere": COHERE}


class Directory(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.dir = os.path.join(temporary.name, "work")
        os.mkdir(self.dir)
        os.environ["XDG_STATE_HOME"] = os.path.join(temporary.name, "state")

    def fill(self, **files):
        for name, text in files.items():
            t.write(self.dir, name.replace("_", "."), text)


FAKE_SERVER = f"""#!{sys.executable}
import http.server, os, socketserver, sys

class Handler(http.server.BaseHTTPRequestHandler):
    def answer(self):
        self.rfile.read(int(self.headers.get("Content-Length", 0)))
        self.send_response(200)
        self.end_headers()
        self.wfile.write(b'{{"text": " heard  it "}}')
    do_GET = do_POST = answer
    def log_message(self, *_): pass

socketserver.UnixStreamServer(sys.argv[sys.argv.index("--host") + 1], Handler).serve_forever()
"""

FAKE_YT_DLP = f"""#!{sys.executable}
import os, sys

if "--ignore-config" not in sys.argv:
    sys.exit("the user's configuration is read")
if "-J" in sys.argv:
    print('{{"title": "A talk", "channel": "A channel", "duration": 61, "language": "en",'
          ' "automatic_captions": {{"en-orig": [{{"ext": "json3"}}]}}}}')
elif "--skip-download" in sys.argv:
    with open(sys.argv[sys.argv.index("-o") + 1] % {{"ext": "en-orig.json3"}}, "w") as f:
        f.write('{{"events": [{{"tStartMs": 0, "segs": [{{"utf8": "hello there"}}]}}]}}')
elif os.path.exists(os.path.join(os.path.dirname(sys.argv[0]), "refused")):
    sys.exit("HTTP Error 403: Forbidden")
else:
    open(sys.argv[sys.argv.index("-o") + 1] % {{"ext": "webm", "id": "x"}}, "w").close()
"""

FAKE_FFMPEG = f"""#!{sys.executable}
import sys, wave

if sys.argv[-1].startswith("-"):
    sys.exit("Unrecognized option")
with wave.open(sys.argv[-1], "wb") as w:
    w.setparams((1, 2, 16000, 0, "NONE", None))
    w.writeframes(bytes(32000))
"""

HOLD_SERVER = """
import sys, time
import transcribe_audio as t
t.unwind_on_signals()
with t.Server(sys.argv[1], "m", "p", sys.argv[2]) as s:
    print(s.process.pid, flush=True)
    time.sleep(60)
"""


class Serving(Directory):
    def setUp(self):
        super().setUp()
        self.program = os.path.join(self.dir, "llama-server")
        t.write(self.dir, "llama-server", FAKE_SERVER)
        os.chmod(self.program, 0o755)
        self.log = os.path.join(self.dir, "log")

    def test_the_server_is_reached_only_through_a_private_socket(self):
        os.makedirs(os.path.join(os.environ["XDG_STATE_HOME"], "transcribe-audio"), mode=0o755)
        with t.Server(self.program, "m", "p", self.log) as server:
            self.assertEqual(server.transcribe(b"", {}), "heard it")
            self.assertTrue(stat.S_ISSOCK(os.stat(server.socket).st_mode))
            private = stat.S_IMODE(os.stat(os.path.dirname(server.socket)).st_mode)
        self.assertEqual(private, 0o700)
        self.assertFalse(os.path.exists(server.socket))

    def test_a_terminated_run_stops_its_server(self):
        for number in (signal.SIGTERM, signal.SIGHUP):
            with self.subTest(number):
                holder = subprocess.Popen(
                    [sys.executable, "-c", HOLD_SERVER, self.program, self.log],
                    cwd=os.path.dirname(os.path.abspath(t.__file__)),
                    stdout=subprocess.PIPE,
                    text=True,
                )
                with holder:
                    server = int(holder.stdout.readline())
                    holder.send_signal(number)
                    holder.wait(30)
                try:
                    os.kill(server, signal.SIGKILL)
                    alive = True
                except ProcessLookupError:
                    alive = False
                self.assertFalse(alive)
                self.assertEqual(holder.returncode, 128 + number)
                self.assertFalse(os.path.exists(os.path.join(t.state_dir(), "llama.sock")))


class Fetching(Directory):
    def fetched(self, name):
        programs = {"yt_dlp": FAKE_YT_DLP, "ffmpeg": FAKE_FFMPEG}
        for program, text in programs.items():
            t.write(self.dir, program, text)
            programs[program] = os.path.join(self.dir, program)
            os.chmod(programs[program], 0o755)
        before = os.getcwd()
        self.addCleanup(os.chdir, before)
        os.chdir(self.dir)
        try:
            t.fetch("https://youtu.be/x", name, programs)
        except (t.Refusal, IndexError):
            return []
        return sorted(os.listdir(os.path.join(self.dir, name)))

    def test_captions_survive_a_refused_audio_download(self):
        t.write(self.dir, "refused", "")
        self.assertEqual(self.fetched("v"), [])
        video = os.path.join(self.dir, "v")
        self.assertEqual(sorted(os.listdir(video)), ["captions.txt", "source.json", "timing.json"])
        text = t.render(video, None)
        for part in ("# A talk\n", "- Channel: A channel\n", "- Duration: 1:01\n", "hello there"):
            self.assertIn(part, text)
        os.remove(os.path.join(self.dir, "refused"))
        self.assertIn("audio.wav", self.fetched("v"))

    def test_a_directory_with_audio_is_not_fetched_into(self):
        self.assertIn("audio.wav", self.fetched("v"))
        self.assertEqual(self.fetched("v"), [])

    def test_a_directory_name_with_a_percent_sign_is_kept(self):
        self.assertIn("audio.wav", self.fetched("a%(id)s"))

    def test_a_directory_name_beginning_with_a_dash_is_kept(self):
        self.assertIn("audio.wav", self.fetched("-notes"))

    def test_a_plugin_of_the_user_is_not_loaded(self):
        plugin = os.path.join(self.dir, "yt-dlp/plugins/probe/yt_dlp_plugins/extractor")
        loaded = os.path.join(self.dir, "loaded")
        os.makedirs(plugin)
        t.write(plugin, "probe.py", f"open({loaded!r}, 'w').close()")
        info = {"id": "x", "title": "t", "extractor": "generic", "url": "http://localhost/x", "ext": "webm"}
        t.write(self.dir, "info.json", json.dumps(info))
        with unittest.mock.patch.dict(os.environ, XDG_CONFIG_HOME=self.dir):
            t.yt_dlp(
                os.environ["YT_DLP"], "-q", "--load-info-json", os.path.join(self.dir, "info.json"),
                "--skip-download",
            )  # fmt: skip
        self.assertFalse(os.path.exists(loaded))

    def test_only_youtube_addresses_are_fetched(self):
        for url in ("https://example.com/v", "https://youtube.com@example.com/v", "https://youtube.com.example.com/"):
            with self.subTest(url), self.assertRaisesRegex(t.Refusal, "not on YouTube"):
                t.fetch(url, self.dir, {"yt_dlp": "/nonexistent", "ffmpeg": "/nonexistent"})


class Splitting(unittest.TestCase):
    def test_pieces_cover_the_audio_once_within_the_limit(self):
        rate = 100
        samples = array.array("h", [1000] * (95 * rate))
        samples[27 * rate : 27 * rate + 10] = array.array("h", [0] * 10)
        pieces = t.split(samples, 30, 5, rate)
        self.assertEqual(pieces[0], (0, 27 * rate))
        self.assertEqual([p[0] for p in pieces[1:]] + [len(samples)], [p[1] for p in pieces])
        self.assertLessEqual(max(b - a for a, b in pieces), 30 * rate)


class Comparing(unittest.TestCase):
    def place(self, wanted):
        found = t.differences(QWEN, OTHERS, ["knot", "Tangled", "tangled.sh"])
        matching = [p for p in found if wanted(p)]
        self.assertEqual(len(matching), 1, found)
        return matching[0]

    def test_a_differing_name_is_listed_with_every_reading(self):
        place = self.place(lambda p: p["draft"] == "edge")
        self.assertEqual(place["others"], {"captions": "ID", "cohere": "ID"})
        self.assertTrue(place["before"].endswith("The change"))

    def test_a_differing_negation_is_flagged(self):
        place = self.place(lambda p: p["others"]["cohere"] == "can't")
        self.assertIn("negation", place["flags"])

    def test_a_listed_name_only_the_draft_has_is_flagged(self):
        self.assertIn("word list", self.place(lambda p: p["draft"] == "knot.")["flags"])

    def test_spelling_variants_are_not_differences(self):
        others = {"cohere": "We are going to use mono repos and it is, um, fine."}
        self.assertEqual(t.differences("We're gonna use monorepos and it's fine.", others), [])

    def test_a_long_unpunctuated_stretch_takes_the_other_versions_marks(self):
        words = [f"word{chr(97 + n % 26)}{chr(97 + n // 26)}" for n in range(120)]
        other = " ".join(w + "." if n % 10 == 9 else w for n, w in enumerate(words))
        self.assertEqual(t.draft_text(" ".join(words), other).count("."), 12)


class Correcting(Directory):
    def test_a_correction_that_matches_nothing_is_refused(self):
        with self.assertRaisesRegex(t.Refusal, "0 times"):
            t.correct(QWEN, [{"find": "change age", "replace": "change ID"}], OTHERS, [])

    def test_a_correction_that_matches_twice_is_refused(self):
        with self.assertRaisesRegex(t.Refusal, "2 times"):
            t.correct("a b a", [{"find": "a", "replace": "b"}], {}, [])

    def test_wording_found_in_no_version_is_refused(self):
        with self.assertRaisesRegex(t.Refusal, "in no version"):
            t.correct(QWEN, [{"find": "edge", "replace": "identifier"}], OTHERS, [])

    def test_corrections_apply_in_place(self):
        fixes = [{"find": "tangled.sh", "replace": "tngl.sh"}, {"find": "edge", "replace": "[unclear]"}]
        text = t.correct(QWEN, fixes, OTHERS, ["tngl.sh"])
        self.assertIn("The change [unclear] is stable.", text)
        self.assertIn("runs on tngl.sh today.", text)

    def test_a_numbered_place_takes_the_named_version(self):
        number = 1 + [p["draft"] for p in t.differences(QWEN, OTHERS)].index("edge")
        text = t.correct(QWEN, [{"place": number, "use": "cohere"}], OTHERS, [])
        self.assertEqual(text, QWEN.replace("edge", "ID"))

    def test_a_longer_word_list_keeps_every_number(self):
        self.fill(
            source_json="{}",
            qwen_txt="We use cloud jj here. The change edge is stable.",
            cohere_txt="We use cloudjj here. The change ID is stable.",
            captions_txt="we use cloud j here the change ID is stable",
        )
        number = lambda: re.search(r"(\d+)\. .*\[edge\]", t.compare(self.dir))[1]  # noqa: E731
        before = number()
        self.assertNotIn("[jj]", t.compare(self.dir))
        t.write(self.dir, "terms.txt", "Cloud JJ\n")
        self.assertIn("<word list>", t.compare(self.dir))
        self.assertEqual(number(), before)
        text = t.render(self.dir, [{"place": int(before), "use": "cohere"}])
        self.assertIn("The change ID is stable.", text)

    def test_a_missing_word_is_put_in_its_place(self):
        others = {"cohere": "It is all still open."}
        fixed = t.correct("It is still open.", [{"place": 1, "use": "cohere"}], others, [])
        self.assertEqual(fixed, "It is all still open.")

    def test_a_place_that_does_not_exist_is_refused(self):
        with self.assertRaisesRegex(t.Refusal, "does not exist"):
            t.correct(QWEN, [{"place": 0, "use": "cohere"}], OTHERS, [])


class Rendering(Directory):
    def test_captions_alone_are_labelled_unchecked(self):
        self.fill(source_json=json.dumps({"title": "T", "duration": 61}), captions_txt=CAPTIONS)
        self.assertIn("- Transcript: captions only, not checked\n", t.render(self.dir, None))

    def test_model_output_is_not_rendered_without_corrections(self):
        self.fill(source_json="{}", qwen_txt=QWEN, cohere_txt=COHERE)
        with self.assertRaisesRegex(t.Refusal, "--corrections"):
            t.render(self.dir, None)

    def test_a_directory_without_the_details_is_refused(self):
        self.fill(captions_txt=CAPTIONS)
        with self.assertRaisesRegex(t.Refusal, "source.json is missing"):
            t.render(self.dir, None)

    def test_an_unknown_duration_is_left_out(self):
        self.fill(source_json=json.dumps({"title": "T", "duration": 0}), captions_txt=CAPTIONS)
        self.assertNotIn("Duration", t.render(self.dir, None))

    def test_times_past_an_hour_show_the_hour(self):
        self.assertEqual([t.clock(59), t.clock(4024)], ["0:59", "1:07:04"])

    def test_nothing_to_render_is_refused(self):
        self.fill(source_json="{}")
        with self.assertRaisesRegex(t.Refusal, "no transcript can be made"):
            t.render(self.dir, None)

    def test_chapters_and_speaker_turns_follow_the_captions_times(self):
        words = "One two three. Four five six. Seven eight nine."
        timing = [[w, n * 10.0, w == "Seven"] for n, w in enumerate(words.split())]
        text = t.layout(words, timing, [[0, "Start"], [30, "Middle"]], None)
        self.assertEqual(
            text, "## 0:00 Start\n\nOne two three.\n\n## 0:30 Middle\n\nFour five six.\n\nSeven eight nine."
        )


class Models(Directory):
    def model(self, content):
        self.fill(model_gguf=content)
        return os.path.join(self.dir, "model.gguf")

    def test_a_file_with_another_hash_is_refused_and_kept(self):
        path = self.model("altered")
        with self.assertRaisesRegex(t.Refusal, "pinned SHA-256"):
            t.verify(path, t.hashlib.sha256(b"original").hexdigest())
        self.assertTrue(os.path.exists(path))

    def test_a_verified_file_that_changes_is_checked_again(self):
        path, pinned = self.model("original"), t.hashlib.sha256(b"original").hexdigest()
        t.verify(path, pinned)
        self.model("a longer altered file")
        with self.assertRaises(t.Refusal):
            t.verify(path, pinned)

    def test_absent_models_are_refused_naming_the_download(self):
        models = {"m": {"files": [{"role": "model", "name": "x", "size": 1, "sha256": ""}]}}
        with self.assertRaisesRegex(t.Refusal, "transcribe-audio models fetch"):
            t.locate(models, find=lambda spec, file: None)


class Memory(unittest.TestCase):
    def wait(self, total, available):
        slept = []
        ready = lambda: t.memory_reason(lambda: available(len(slept)) * t.GIB)  # noqa: E731
        try:
            t.wait_for(ready, total=lambda: total * t.GIB, sleep=slept.append)
        except t.Refusal as refusal:
            return refusal.status, sum(slept)
        return 0, sum(slept)

    def test_short_memory_ends_in_the_busy_status(self):
        self.assertEqual(self.wait(64, lambda n: 7), (t.EXIT_BUSY, 600))

    def test_memory_that_frees_up_lets_the_run_start(self):
        self.assertEqual(self.wait(64, lambda n: 9 if n == 2 else 7), (0, 60))

    def test_a_host_too_small_is_refused_at_once(self):
        self.assertEqual(self.wait(8, lambda n: 7), (1, 0))


if __name__ == "__main__":
    unittest.main()
