import asyncio
import hashlib
import json
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import bridge  # noqa: E402


def omp(actions):
    return [m for t, m in actions if t == "omp"]


def conv(actions):
    return [m for t, m in actions if t == "conv"]


class Mapping(unittest.TestCase):
    def setUp(self):
        self.m = bridge.Mapper("rtc_test")

    def test_session_started_once(self):
        first = self.m.from_conv({"type": "session.updated", "session": {}})
        again = self.m.from_conv({"type": "session.updated", "session": {}})
        self.assertEqual(omp(first), [{"type": "session.started", "session": {"id": "rtc_test"}}])
        self.assertEqual(again, [])

    def test_a_reply_streams_then_finishes(self):
        added = self.m.from_conv({"type": "response.output_text.delta", "delta": "Paris"})
        done = self.m.from_conv({"type": "response.done"})
        self.assertEqual(omp(added), [{"type": "output_transcript.added", "item": {"text": "Paris"}}])
        self.assertEqual(omp(done), [{"type": "turn.done", "turn": {"role": "assistant", "transcript": "Paris"}}])

    def test_reply_audio_goes_to_the_speaker(self):
        self.assertEqual(self.m.from_conv({"type": "response.output_audio.delta", "delta": "AAA="}), [("audio", "AAA=")])

    def test_a_transcribed_segment_shows_at_once_and_waits_for_dispatch(self):
        self.m.segment_committed()
        out = self.m.from_asr({"type": "conversation.item.input_audio_transcription.completed",
                               "transcript": " what is the capital of France "})
        self.assertEqual(omp(out), [
            {"type": "input_transcript.added", "item": {"text": "what is the capital of France"}}])
        out = self.m.dispatch()
        self.assertEqual(omp(out)[0], {"type": "turn.done", "turn": {"role": "user",
                                                                     "transcript": "what is the capital of France"}})
        self.assertEqual(self.created(out), [{"type": "delegation", "target": "client", "id": "del_rtc_test_0",
                                              "content": [{"type": "input_text", "text": "what is the capital of France"}]}])

    def created(self, actions):
        return [m["item"] for m in omp(actions) if m["type"] == "delegation.created"]

    def transcribed(self, words):
        self.m.segment_committed()
        return self.m.from_asr({"type": "conversation.item.input_audio_transcription.completed", "transcript": words})

    def test_only_the_transcription_session_hears_the_person(self):
        self.assertEqual(self.m.segment_committed(), [("asr", {"type": "input_audio_buffer.commit"})])

    def test_social_turns_stay_with_the_voice(self):
        for words in ("Hello!", "Hey Carly, how are you?", "Thanks, that's all.", "Can you hear me?",
                      "Okay, got it.", "Good morning", "bye"):
            with self.subTest(words=words):
                self.assertTrue(bridge.stays_with_voice(words))

    def test_every_question_about_the_persons_work_is_handed_on(self):
        for words in ("What's X42?", "What is decision X42 about?", "What's on my todo list?",
                      "And what did we decide about it?", "How is pull request 5040 doing?",
                      "Is the tincr migration done yet?", "What are my agents working on?",
                      "yes", "sure, go ahead", "Who wrote Hamlet?", "Can you test this?",
                      "How much is it?", "Is this working?", "Thank you, now run the tests",
                      "Can you see it?"):
            with self.subTest(words=words):
                self.assertFalse(bridge.stays_with_voice(words))

    def test_a_social_turn_is_answered_once_from_its_words(self):
        self.transcribed("hi")
        out = self.m.dispatch()
        self.assertEqual(conv(out), [bridge._user_message("hi"), {"type": "response.create"}])
        self.assertEqual(self.created(out), [])
        self.assertEqual(self.m.dispatch(), [])

    def test_an_untranscribed_turn_is_asked_again(self):
        self.transcribed(" ")
        out = self.m.dispatch()
        self.assertEqual(conv(out), [bridge._user_message(bridge.NOT_HEARD), {"type": "response.create"}])
        self.assertEqual(self.m.dispatch(), [])

    def test_an_upstream_error_reaches_omp(self):
        out = self.m.from_conv({"type": "error", "error": {"message": "boom"}})
        self.assertEqual(omp(out), [{"type": "error", "message": "boom"}])

    def test_session_context_becomes_a_user_message(self):
        out = self.m.from_omp({"type": "session.context.append", "content": [{"type": "input_text", "text": "hi"}]})
        self.assertEqual(conv(out)[0]["item"]["content"], [{"type": "input_text", "text": "hi"}])

    def test_session_close_closes(self):
        self.assertEqual(self.m.from_omp({"type": "session.close"}), [("close", None)])


def relay(actions):
    return [m for t, m in actions if t == "relay"]


class HandOff(unittest.TestCase):
    WORDS = "refactor the payment module and run its tests"

    def setUp(self):
        self.m = bridge.Mapper("rtc_test")

    def transcribed(self, words):
        self.m.segment_committed()
        return self.m.from_asr({"type": "conversation.item.input_audio_transcription.completed", "transcript": words})

    def created(self, actions):
        return [m for m in omp(actions) if m["type"] == "delegation.created"]

    def final(self, text, item="call_1"):
        return self.m.from_omp({"type": "delegation.context.append", "delegation_item_id": item,
                                "content": [{"type": "input_text", "text": text}]})

    def test_the_hand_off_carries_the_persons_words(self):
        self.transcribed(self.WORDS)
        out = self.m.dispatch()
        self.assertEqual([m["item"] for m in self.created(out)], [{
            "type": "delegation", "target": "client", "id": "del_rtc_test_0",
            "content": [{"type": "input_text", "text": self.WORDS}]}])

    def test_a_hand_off_says_nothing_at_once(self):
        self.transcribed(self.WORDS)
        out = self.m.dispatch()
        self.assertEqual(conv(out), [])
        self.assertEqual(relay(out), [])

    def test_segments_of_one_thought_are_handed_on_once_and_joined(self):
        first = self.transcribed("refactor the payment module")
        second = self.transcribed("and run its tests")
        self.assertEqual(self.created(first) + self.created(second), [])
        out = self.m.dispatch()
        self.assertEqual([m["item"]["content"][0]["text"] for m in self.created(out)], [self.WORDS])
        self.assertEqual(self.created(self.m.dispatch()), [])

    def test_on_it_is_said_only_while_no_answer_has_come(self):
        self.transcribed(self.WORDS)
        item = self.created(self.m.dispatch())[0]["item"]["id"]
        self.assertEqual(relay(self.m.ack(item)), [bridge.ON_IT])
        self.assertEqual(self.m.ack(item), [])

    def test_on_it_is_not_said_once_the_answer_has_come(self):
        self.transcribed(self.WORDS)
        item = self.created(self.m.dispatch())[0]["item"]["id"]
        self.final("Done.", item)
        self.assertEqual(self.m.ack(item), [])

    def test_an_answer_to_one_hand_off_leaves_another_waiting(self):
        self.transcribed("refactor the payment module")
        first = self.created(self.m.dispatch())[0]["item"]["id"]
        self.transcribed("and what is X42")
        second = self.created(self.m.dispatch())[0]["item"]["id"]
        self.final("Done.", first)
        self.assertEqual(relay(self.m.ack(second)), [bridge.ON_IT])

    def test_on_it_is_said_once_per_wait_for_an_answer(self):
        items = []
        for words in ("refactor the payment module", "and what is X42", "go"):
            self.transcribed(words)
            items.append(self.created(self.m.dispatch())[0]["item"]["id"])
        said = [relay(self.m.ack(item)) for item in items]
        self.assertEqual(said, [[bridge.ON_IT], [], []])
        self.final("Done.", items[-1])
        self.transcribed("and the tests")
        later = self.created(self.m.dispatch())[0]["item"]["id"]
        self.assertEqual(relay(self.m.ack(later)), [bridge.ON_IT])

    def test_a_reading_is_heard_but_not_shown_again(self):
        self.m.from_conv({"type": "response.output_text.delta", "delta": "Hi there."})
        read = (self.m.from_relay({"type": "response.output_text.delta", "delta": "Done."})
                + self.m.from_relay({"type": "response.output_audio_transcript.delta", "delta": "Done."})
                + self.m.from_relay({"type": "response.output_audio.delta", "delta": "AAA="})
                + self.m.from_relay({"type": "response.done"}))
        voice = self.m.from_conv({"type": "response.done"})
        self.assertEqual(omp(read), [])
        self.assertEqual([m for t, m in read if t == "audio"], ["AAA="])
        self.assertEqual(omp(voice), [{"type": "turn.done", "turn": {"role": "assistant", "transcript": "Hi there."}}])

    def test_the_final_answer_is_read_aloud_by_the_relay_only(self):
        self.final("Done: 3 tests ")
        self.final("pass.")
        out = self.m.flush_final()
        self.assertEqual(relay(out), ["Done: 3 tests pass."])
        self.assertEqual(conv(out), [])

    def test_commentary_is_not_spoken(self):
        self.m.from_omp({"type": "delegation.context.append", "delegation_item_id": "call_1", "channel": "commentary",
                         "content": [{"type": "input_text", "text": "reading files"}]})
        self.assertEqual(self.m.flush_final(), [])


class SendPhrase(unittest.TestCase):
    def setUp(self):
        self.m = bridge.Mapper("rtc_test", send_phrase="send it")

    def transcribed(self, words):
        self.m.segment_committed()
        return self.m.from_asr({"type": "conversation.item.input_audio_transcription.completed", "transcript": words})

    def created(self, actions):
        return [m["item"]["content"][0]["text"] for m in omp(actions) if m["type"] == "delegation.created"]

    def test_a_pause_does_not_hand_on_a_thought(self):
        self.transcribed("refactor the payment module")
        self.assertEqual(self.m.dispatch(), [])

    def test_the_phrase_hands_on_the_whole_thought_without_itself(self):
        self.transcribed("refactor the payment module")
        self.m.dispatch()
        out = self.transcribed("and run its tests. Send it.")
        self.assertEqual(self.created(out), ["refactor the payment module and run its tests."])

    def test_a_greeting_is_still_answered_after_a_pause(self):
        self.transcribed("Hello")
        self.assertEqual(conv(self.m.dispatch()), [bridge._user_message("Hello"), {"type": "response.create"}])


class Spoken(unittest.TestCase):
    def test_the_answer_is_read_as_written_without_omps_label_or_markup(self):
        text = '"Agent Final Message": The build is **green** on `magnetite`.'
        self.assertEqual(bridge.spoken_text(text), "The build is green on magnetite.")

    def test_a_long_answer_is_cut_at_a_sentence_and_points_to_the_session(self):
        first = " ".join(["word"] * 50) + "."
        text = first + " " + " ".join(["more"] * 50) + "."
        self.assertEqual(bridge.spoken_text(text), first + " " + bridge.REST_IN_SESSION)

    def test_the_relay_session_holds_only_the_text_to_read(self):
        messages = bridge.relay_messages("Done.")
        self.assertEqual(messages[0]["session"]["instructions"], bridge.RELAY_INSTRUCTIONS)
        self.assertEqual(messages[1:], [bridge._user_message("Done."), {"type": "response.create"}])


class FakePeer:
    """Stands in for an aiortc peer connection; `close` never returns when `hangs`."""

    connectionState = "connected"

    def __init__(self, hangs=False):
        self.hangs = hangs

    def getTransceivers(self):
        return []

    def on(self, event):
        return lambda handler: handler

    async def close(self):
        if self.hangs:
            await asyncio.Event().wait()


class Owner:
    """The part of a Bridge a Call reports to."""

    def __init__(self):
        self.calls = {}

    def ended(self, call):
        self.calls.pop(call.id, None)


class CallLifetime(unittest.TestCase):
    """A call ends, and the bridge can go idle, however its peer or sideband goes away."""

    def call(self, owner, peer):
        call = bridge.Call(owner, "rtc_test", peer, None)
        owner.calls[call.id] = call
        return call

    def test_a_hanging_teardown_still_ends_the_call(self):
        async def run():
            owner = Owner()
            call = self.call(owner, FakePeer(hangs=True))
            closing = asyncio.ensure_future(call.close())
            await asyncio.sleep(0.1)
            ended = call.id not in owner.calls
            closing.cancel()
            return ended

        self.assertTrue(asyncio.run(run()))

    def test_a_call_that_never_gets_a_sideband_ends(self):
        async def run():
            owner = Owner()
            self.call(owner, FakePeer())
            await asyncio.sleep(bridge.SIDEBAND_WAIT_SECONDS + 0.5)
            return owner.calls

        saved, bridge.SIDEBAND_WAIT_SECONDS = getattr(bridge, "SIDEBAND_WAIT_SECONDS", 30), 0.2
        try:
            self.assertEqual(asyncio.run(run()), {})
        finally:
            bridge.SIDEBAND_WAIT_SECONDS = saved

    def dropped_sideband_ends_the_call(self, **server_options):
        """omp opens the sideband, sends one message the bridge is still handling, and leaves."""
        import functools

        import aiohttp
        from aiohttp import test_utils, web

        async def run():
            owner = Owner()
            call = self.call(owner, FakePeer())
            busy = asyncio.Event()

            async def stuck(ev):
                busy.set()
                await asyncio.Event().wait()

            call.from_omp = stuck
            app = web.Application()
            app.router.add_get("/v1/realtime", functools.partial(bridge.Bridge.sideband, owner))
            server = test_utils.TestServer(app, **server_options)
            await server.start_server()
            try:
                async with aiohttp.ClientSession() as session:
                    ws = await session.ws_connect(server.make_url(f"/v1/realtime?call_id={call.id}"))
                    await ws.send_str(json.dumps({"type": "session.update", "session": {}}))
                    await asyncio.wait_for(busy.wait(), 5)
                    await ws.close()
                for _ in range(50):
                    if call.id not in owner.calls:
                        break
                    await asyncio.sleep(0.05)
                return owner.calls
            finally:
                await server.close()

        return asyncio.run(run())

    def test_a_sideband_dropped_mid_message_ends_the_call(self):
        self.assertEqual(self.dropped_sideband_ends_the_call(), {})

    def test_a_cancelled_sideband_handler_ends_the_call(self):
        self.assertEqual(self.dropped_sideband_ends_the_call(handler_cancellation=True), {})


class WholeThought(unittest.TestCase):
    """When a call hands a thought on, and when it says "On it."."""

    WORDS = "refactor the payment module and run its tests"

    def run_call(self, script, timing):
        async def run():
            owner = Owner()
            call = bridge.Call(owner, "rtc_test", FakePeer(), None, timing=timing)
            owner.calls[call.id] = call
            delivered = []

            async def deliver(target, message):
                delivered.append((target, message))

            call.deliver = deliver
            call.delivered = delivered
            try:
                await script(call)
            finally:
                await call.close()
            return delivered

        return asyncio.run(run())

    @staticmethod
    async def heard(call, words):
        await call.send(call.mapper.segment_committed())
        call.segment_ended()
        await call.send(call.mapper.from_asr({"type": "conversation.item.input_audio_transcription.completed",
                                              "transcript": words}))

    @staticmethod
    def handed_on(delivered):
        return [m["item"]["content"][0]["text"] for t, m in delivered
                if t == "omp" and m["type"] == "delegation.created"]

    def test_speech_resumed_within_the_pause_joins_the_thought(self):
        async def script(call):
            await self.heard(call, "refactor the payment module")
            await asyncio.sleep(0.2)
            call.speech_started()
            await asyncio.sleep(0.4)
            await self.heard(call, "and run its tests")
            await asyncio.sleep(0.6)

        delivered = self.run_call(script, bridge.Timing(dispatch_pause=0.4, ack_after=10, segment_end=0))
        self.assertEqual(self.handed_on(delivered), [self.WORDS])

    def test_on_it_follows_a_hand_off_left_unanswered(self):
        async def script(call):
            await self.heard(call, self.WORDS)
            await asyncio.sleep(0.6)

        delivered = self.run_call(script, bridge.Timing(dispatch_pause=0.1, ack_after=0.3, segment_end=0))
        self.assertEqual([m for t, m in delivered if t == "relay"], [bridge.ON_IT])

    def test_no_on_it_once_the_answer_has_come(self):
        async def script(call):
            await self.heard(call, self.WORDS)
            await asyncio.sleep(0.2)
            await call.send(call.mapper.from_omp({"type": "delegation.context.append",
                                                  "delegation_item_id": "del_rtc_test_0",
                                                  "content": [{"type": "input_text", "text": "Done."}]}))
            await asyncio.sleep(0.4)

        delivered = self.run_call(script, bridge.Timing(dispatch_pause=0.1, ack_after=0.3, segment_end=0))
        self.assertNotIn(("relay", bridge.ON_IT), delivered)

    def test_a_transcription_later_than_the_wait_is_still_handed_on(self):
        async def script(call):
            await call.send(call.mapper.segment_committed())
            call.segment_ended()
            await asyncio.sleep(0.4)
            await call.send(call.heard_from_asr({"type": "conversation.item.input_audio_transcription.completed",
                                                 "transcript": self.WORDS}))
            await asyncio.sleep(0.4)

        saved, bridge.TRANSCRIPTION_LIMIT_SECONDS = bridge.TRANSCRIPTION_LIMIT_SECONDS, 0.1
        try:
            delivered = self.run_call(script, bridge.Timing(dispatch_pause=0.1, ack_after=10, segment_end=0))
        finally:
            bridge.TRANSCRIPTION_LIMIT_SECONDS = saved
        self.assertEqual(self.handed_on(delivered), [self.WORDS])

    def test_a_slow_transcription_still_joins_its_thought(self):
        async def script(call):
            await self.heard(call, "refactor the payment module")
            await call.send(call.mapper.segment_committed())
            call.segment_ended()
            await asyncio.sleep(3.5)
            await call.send(call.heard_from_asr({"type": "conversation.item.input_audio_transcription.completed",
                                                 "transcript": "and run its tests"}))
            await asyncio.sleep(0.4)

        delivered = self.run_call(script, bridge.Timing(dispatch_pause=0.1, ack_after=10, segment_end=0))
        self.assertEqual(self.handed_on(delivered), [self.WORDS])

    def test_the_voice_waits_for_an_answer_being_read(self):
        async def script(call):
            call.relaying = True
            await self.heard(call, "thanks")
            await asyncio.sleep(0.4)
            replied_while_reading = [m for t, m in call.delivered if t == "conv"]
            call.relaying = False
            await asyncio.sleep(0.3)
            self.assertEqual(replied_while_reading, [])

        delivered = self.run_call(script, bridge.Timing(dispatch_pause=0.1, ack_after=10, segment_end=0))
        self.assertEqual([m for t, m in delivered if t == "conv"],
                         [bridge._user_message("thanks"), {"type": "response.create"}])

    def test_an_answer_waits_for_the_voice_to_finish_its_reply(self):
        async def run():
            owner = Owner()
            call = bridge.Call(owner, "rtc_test", FakePeer(), None)
            owner.calls[call.id] = call
            started = []

            async def relay_once(text):
                started.append((text, call.mapper.conversing))

            call.relay_once = relay_once
            call.mapper.conversing = True
            call.relays.put_nowait("Done.")
            reading = asyncio.ensure_future(call.read_aloud())
            await asyncio.sleep(0.3)
            before = list(started)
            call.mapper.from_conv({"type": "response.done"})
            await asyncio.sleep(0.3)
            reading.cancel()
            await call.close()
            return before, started

        before, after = asyncio.run(run())
        self.assertEqual(before, [])
        self.assertEqual(after, [("Done.", False)])


class Answer(unittest.TestCase):
    def test_the_answer_is_passive_with_one_loopback_candidate(self):
        from aiortc import RTCPeerConnection

        async def run():
            bridge.restrict_to_loopback()
            offerer = RTCPeerConnection()
            offerer.addTransceiver("audio", direction="sendrecv")
            offerer.createDataChannel("oai-events")
            await offerer.setLocalDescription(await offerer.createOffer())
            pc = await bridge.answer_offer(offerer.localDescription.sdp, bridge.make_output_track())
            sdp = pc.localDescription.sdp
            await pc.close()
            await offerer.close()
            return sdp

        sdp = asyncio.run(run())
        lines = sdp.splitlines()
        setups = [line for line in lines if line.startswith("a=setup:")]
        candidates = {(line.split()[4], line.split()[7]) for line in lines if line.startswith("a=candidate:")}
        self.assertTrue(setups)
        self.assertEqual(set(setups), {"a=setup:passive"})
        self.assertEqual(candidates, {("127.0.0.1", "host")})
        audio = sdp.split("m=audio", 1)[1].split("\nm=", 1)[0]
        self.assertIn("a=sendrecv", audio)


class RuntimeDir(unittest.TestCase):
    @unittest.skipUnless(sys.platform == "darwin", "the per-user temporary directory is a Darwin confstr")
    def test_without_tmpdir_the_account_temp_dir_is_used(self):
        from unittest import mock

        with mock.patch.dict(os.environ, {}, clear=True):
            path = bridge.user_temp_dir()
        self.assertTrue(path.startswith("/var/folders/") or path.startswith("/private/var/folders/"), path)
        self.assertEqual(os.stat(path).st_uid, os.getuid())


class Refusal(unittest.TestCase):
    def test_a_non_loopback_listen_address_is_refused(self):
        for value in ("0.0.0.0:9932", "192.168.1.2:9932", "[fddb::1]:9932", "localhost:9932"):
            with self.assertRaises(ValueError, msg=value):
                bridge.parse_listen(value)
        self.assertEqual(bridge.parse_listen("[::1]:9932"), ("::1", 9932))
        self.assertEqual(bridge.parse_listen("127.0.0.1:9932"), ("127.0.0.1", 9932))

    def test_llama_is_reached_only_on_a_unix_socket(self):
        for value in ("http://127.0.0.1:9931", "127.0.0.1:9931", "relative/llama.sock"):
            with self.assertRaises(ValueError, msg=value):
                bridge.check_llama_socket(value)

    def test_main_exits_before_binding(self):
        with tempfile.NamedTemporaryFile("w", suffix=".json") as manifest:
            json.dump({"files": []}, manifest)
            manifest.flush()
            code = bridge.main(["--listen", "0.0.0.0:9932", "--llama-server", "/bin/true",
                                "--weights", manifest.name])
        self.assertEqual(code, 2)

    def test_llama_runs_offline_on_its_socket(self):
        argv = bridge.llama_arguments("llama-server", "/c", {"model": "m.gguf", "projector": "p.gguf"},
                                      "/run/live-voice/llama.sock")
        for flag in ("--offline", "--no-webui"):
            self.assertIn(flag, argv)
        self.assertEqual(argv[argv.index("--reasoning") + 1], "off")
        self.assertTrue(argv[argv.index("--host") + 1].endswith(".sock"))


class OrphanedLlama(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.lock = os.path.join(self.dir.name, "llama.lock")

    def tearDown(self):
        self.dir.cleanup()

    def sleeper(self, **kwargs):
        import subprocess

        proc = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(60)"], **kwargs)
        self.addCleanup(proc.wait)
        self.addCleanup(proc.kill)
        return proc

    def orphan(self):
        """A child that inherited the lock from a bridge that then died."""
        fd = bridge.take_llama_lock(self.lock)
        proc = self.sleeper(pass_fds=(fd,))
        os.pwrite(fd, str(proc.pid).encode(), 0)
        os.close(fd)
        return proc

    def test_a_recorded_live_llama_server_is_stopped_before_a_new_start(self):
        import signal
        import threading

        proc = self.orphan()
        taken = []
        taker = threading.Thread(target=lambda: taken.append(bridge.take_llama_lock(self.lock)))
        taker.start()
        self.assertEqual(proc.wait(timeout=5), -signal.SIGTERM)
        taker.join(5)
        self.assertEqual(len(taken), 1)
        os.close(taken[0])

    def test_a_pid_left_in_an_unlocked_file_is_not_signalled(self):
        other = self.sleeper()
        with open(self.lock, "w") as f:
            f.write(str(other.pid))
        os.close(bridge.take_llama_lock(self.lock))
        self.assertIsNone(other.poll())


class Weights(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.source = os.path.join(self.dir.name, "source.bin")
        with open(self.source, "wb") as f:
            f.write(b"weights")
        self.cache = os.path.join(self.dir.name, "cache")

    def tearDown(self):
        self.dir.cleanup()

    def manifest(self, digest):
        return {"files": [{"name": "m.gguf", "url": "file://" + self.source, "size": 7, "sha256": digest}]}

    def test_a_matching_file_is_fetched_into_place(self):
        w = bridge.Weights(self.manifest(hashlib.sha256(b"weights").hexdigest()), self.cache)
        w._fetch()
        self.assertIsNone(w.error)
        self.assertTrue(w.ready())

    def test_a_mismatching_file_is_not_used(self):
        w = bridge.Weights(self.manifest("0" * 64), self.cache)
        w._fetch()
        self.assertIn("does not match", w.error)
        self.assertFalse(os.path.exists(os.path.join(self.cache, "m.gguf")))
        self.assertFalse(w.ready())


class Turns(unittest.TestCase):
    def test_speech_then_silence_ends_a_turn(self):
        import numpy as np

        loud = (np.ones(320) * 3000).astype(np.int16).tobytes()
        quiet = bytes(640)
        d = bridge.TurnDetector()
        sent, ended = [], False
        for chunk in [quiet] * 5 + [loud] * 20 + [quiet] * 40:
            audio, end = d.feed(chunk)
            sent += audio
            ended = ended or end
        self.assertTrue(ended)
        self.assertGreaterEqual(len(sent), 20)

    def test_a_click_is_not_a_turn(self):
        import numpy as np

        loud = (np.ones(320) * 3000).astype(np.int16).tobytes()
        d = bridge.TurnDetector()
        ended = False
        for chunk in [loud] * 3 + [bytes(640)] * 40:
            ended = d.feed(chunk)[1] or ended
        self.assertFalse(ended)


if __name__ == "__main__":
    unittest.main()
