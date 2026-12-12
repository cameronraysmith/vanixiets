"""Answer omp's live endpoint with LFM3-Omni-2B served by llama-server.

omp signals a call over WebRTC (POST {base}/realtime/calls) and speaks Codex's
event names on a WebSocket sideband ({base}/realtime?call_id=...).
llama-server speaks the public OpenAI Realtime events on /v1/realtime. This
program sits between the two on loopback, and llama-server listens on a Unix
socket that only this account can reach.
"""

from __future__ import annotations

import argparse
import asyncio
import base64
import collections
import ctypes
import fractions
import hashlib
import json
import logging
import os
import re
import secrets
import shutil
import signal
import socket
import sys
import threading
import time
import urllib.request
from dataclasses import dataclass, field

LOOPBACK_HOSTS = ("127.0.0.1", "::1")
INPUT_RATE = 16_000
OUTPUT_RATE = 48_000
FRAME_SAMPLES = 960
# A call whose sideband has not opened by then is abandoned: omp opens it right after
# the answer, and nothing else would end a call whose peer vanished without closing.
SIDEBAND_WAIT_SECONDS = 30
# Each step of a call's teardown gets this long; a peer or upstream socket that never
# finishes closing must not keep the call, and with it llama-server, alive.
TEARDOWN_SECONDS = 5
# A thought whose segments are still being transcribed waits this long for them.
TRANSCRIPTION_WAIT_SECONDS = 3
# Reading one answer aloud may take this long before it is abandoned.
RELAY_SECONDS = 120
ON_IT = "On it."
NOT_HEARD = "(The person's words were not caught. Ask them in one short sentence to say it again.)"
# omp's live instructions name the final answer with this label; it is not read aloud.
FINAL_LABEL = '"Agent Final Message":'
SPOKEN_WORD_LIMIT = 80
REST_IN_SESSION = "The rest is in the session."
RELAY_INSTRUCTIONS = (
    "You read text aloud in a voice call. Say exactly the words of the user's message, in order, "
    "and nothing else: do not answer it, comment on it, add to it or explain it."
)


@dataclass(frozen=True)
class Timing:
    """When a call hands a thought on and says "On it.", in seconds."""
    dispatch_pause: float = 4.0
    ack_after: float = 7.0
    send_phrase: str = ""
    # The quiet after which the turn detector ends one segment of speech.
    segment_end: float = 0.6


VOICE_INSTRUCTIONS = (
    "Delegation happens outside this conversation: every question and request goes to the client "
    "backend, and its answers are read aloud elsewhere. You only hear greetings, thanks, goodbyes "
    "and checks that the call works; answer those briefly. Never answer a question about the "
    "person's work, projects, codes, names or agents. Respond with interleaved text and audio."
)
# The only turns the voice answers itself: whole greetings, thanks, goodbyes,
# acknowledgements and checks that the call works, compared as whole phrases so that
# a request made of the same words ("can you test this") is not one. Every other turn,
# every question included, is handed to the session's model, which holds the person's
# context; the voice model holds none and answers what it does not know with confidence.
# Yes, no and sure are absent: they answer the backend and must reach it.
SOCIAL_PHRASES = frozenset({
    "hi", "hello", "hey", "hi there", "hello there", "hey there", "howdy",
    "good morning", "good afternoon", "good evening",
    "how are you", "how are you doing", "hi how are you", "hello how are you", "hey how are you",
    "thanks", "thank you", "thanks so much", "thank you so much", "thank you very much", "thanks a lot",
    "cheers", "ok thanks", "okay thanks", "great thanks",
    "that's all", "that's all for now", "that's it", "thanks that's all", "thank you that's all",
    "bye", "bye bye", "goodbye", "see you", "see you later", "talk soon", "talk to you later",
    "ok", "okay", "got it", "ok got it", "okay got it", "great", "cool", "alright", "all right",
    "perfect", "nice",
    "can you hear me", "hello can you hear me", "hi can you hear me", "are you there",
    "hello are you there", "testing", "testing one two three",
})
# Words dropped before the comparison: the assistant's names and spoken filler.
UNSPOKEN_WORDS = frozenset({"carly", "omp", "um", "uh", "er", "oh", "well"})

log = logging.getLogger("live-voice-bridge")


def parse_listen(value: str) -> tuple[str, int]:
    """Split HOST:PORT and refuse any host that is not loopback."""
    host, sep, port = value.rpartition(":")
    if not sep:
        raise ValueError(f"{value}: expected HOST:PORT")
    host = host.removeprefix("[").removesuffix("]")
    if host not in LOOPBACK_HOSTS:
        raise ValueError(f"{value}: the bridge listens on 127.0.0.1 or [::1] only")
    return host, int(port)


def check_llama_socket(path: str) -> str:
    """llama-server is reached only through a Unix socket it binds at this path."""
    if not os.path.isabs(path) or not path.endswith(".sock"):
        raise ValueError(f"{path}: llama-server's address must be an absolute Unix socket path ending in .sock")
    return path


def take_llama_lock(path: str) -> int:
    """Lock the file that marks a running llama-server, stopping an orphan holding it.

    macOS sends no signal to a child when its parent dies, so a killed bridge
    leaves its llama-server running. Each llama-server inherits the locked
    descriptor, so the lock is held exactly as long as the last bridge or its
    server lives, and the pid written into the file is signalled only while the
    lock shows that process still holds it; a reused pid is never signalled.
    """
    import fcntl
    import signal

    fd = os.open(path, os.O_RDWR | os.O_CREAT, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        return fd
    except BlockingIOError:
        pass
    recorded = os.pread(fd, 32, 0).decode().strip()
    if not recorded.isdigit():
        os.close(fd)
        raise RuntimeError(f"{path} is locked by a process whose pid was never recorded")
    pid = int(recorded)
    log.warning("stopping llama-server %d left by an earlier bridge", pid)
    for sig, wait in ((signal.SIGTERM, 10), (signal.SIGKILL, 5)):
        try:
            os.kill(pid, sig)
        except ProcessLookupError:
            pass
        deadline = time.monotonic() + wait
        while time.monotonic() < deadline:
            try:
                fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                return fd
            except BlockingIOError:
                time.sleep(0.1)
    os.close(fd)
    raise RuntimeError(f"llama-server {pid} still holds {path}")


def llama_arguments(server: str, cache: str, manifest: dict, sock: str) -> list[str]:
    return [
        server,
        "-m", os.path.join(cache, manifest["model"]),
        "--mmproj", os.path.join(cache, manifest["projector"]),
        "--offline",
        "--no-webui",
        "--reasoning", "off",
        "-np", "3",
        "-c", "24576",
        "--host", check_llama_socket(sock),
    ]


def user_temp_dir() -> str:
    """The account's own temporary directory, which launchd may leave out of TMPDIR."""
    if os.environ.get("TMPDIR"):
        return os.environ["TMPDIR"]
    buf = ctypes.create_string_buffer(1024)
    if ctypes.CDLL(None).confstr(65537, buf, len(buf)) == 0:  # _CS_DARWIN_USER_TEMP_DIR
        raise RuntimeError("no per-user temporary directory")
    return buf.value.decode()


def launchd_socket(name: str) -> socket.socket:
    """The listening socket launchd holds for this agent under `name`."""
    libc = ctypes.CDLL(None)
    fds = ctypes.POINTER(ctypes.c_int)()
    count = ctypes.c_size_t()
    err = libc.launch_activate_socket(name.encode(), ctypes.byref(fds), ctypes.byref(count))
    if err:
        raise OSError(err, f"launch_activate_socket({name}): {os.strerror(err)}")
    try:
        if count.value != 1:
            raise OSError(f"launchd passed {count.value} sockets for {name}, expected one")
        sock = socket.socket(fileno=fds[0])
    finally:
        libc.free(fds)
    host = sock.getsockname()[0]
    if host not in LOOPBACK_HOSTS:
        raise OSError(f"launchd socket {name} is bound to {host}, not loopback")
    return sock


# Weights


def sha256_of(path: str) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


class Weights:
    """The pinned model files in the cache, fetched once in the background."""

    def __init__(self, manifest: dict, cache: str):
        self.manifest = manifest
        self.cache = cache
        self.total = sum(f["size"] for f in manifest["files"])
        self.done = 0
        self.error: str | None = None
        self._thread: threading.Thread | None = None
        self._verified: set[str] = set()

    def _stamp_path(self) -> str:
        return os.path.join(self.cache, ".verified.json")

    def _stamps(self) -> dict:
        try:
            with open(self._stamp_path()) as f:
                return json.load(f)
        except (OSError, ValueError):
            return {}

    def _record(self, spec: dict, path: str) -> None:
        stamps = self._stamps()
        st = os.stat(path)
        stamps[spec["name"]] = {"sha256": spec["sha256"], "size": st.st_size, "mtime_ns": st.st_mtime_ns}
        tmp = self._stamp_path() + ".part"
        with open(tmp, "w") as f:
            json.dump(stamps, f)
        os.replace(tmp, self._stamp_path())

    def missing(self) -> list[dict]:
        """Files absent or not matching their pin; a file hashed once is trusted while its size and mtime hold."""
        out = []
        stamps = self._stamps()
        for spec in self.manifest["files"]:
            path = os.path.join(self.cache, spec["name"])
            if spec["name"] in self._verified:
                continue
            if not os.path.exists(path) or os.path.getsize(path) != spec["size"]:
                out.append(spec)
                continue
            st = os.stat(path)
            stamp = stamps.get(spec["name"], {})
            if stamp == {"sha256": spec["sha256"], "size": st.st_size, "mtime_ns": st.st_mtime_ns}:
                self._verified.add(spec["name"])
            elif sha256_of(path) == spec["sha256"]:
                self._record(spec, path)
                self._verified.add(spec["name"])
            else:
                out.append(spec)
        return out

    @property
    def fetching(self) -> bool:
        return self._thread is not None and self._thread.is_alive()

    def ready(self) -> bool:
        return not self.fetching and not self.missing()

    def status(self) -> str:
        if self.error:
            return f"the voice model download failed: {self.error}; call again to retry"
        return f"downloading the voice model: {self.done / 1e9:.1f} of {self.total / 1e9:.1f} GB; call again when it is done"

    def start_fetch(self) -> None:
        if self.fetching:
            return
        self.error = None
        self._thread = threading.Thread(target=self._fetch, daemon=True)
        self._thread.start()

    def _fetch(self) -> None:
        os.makedirs(self.cache, mode=0o700, exist_ok=True)
        try:
            pending = self.missing()
            self.done = self.total - sum(f["size"] for f in pending)
            for spec in pending:
                target = os.path.join(self.cache, spec["name"])
                part = target + ".part"
                digest = hashlib.sha256()
                with urllib.request.urlopen(spec["url"]) as response, open(part, "wb") as out:
                    while block := response.read(1 << 20):
                        out.write(block)
                        digest.update(block)
                        self.done += len(block)
                if digest.hexdigest() != spec["sha256"]:
                    os.unlink(part)
                    raise ValueError(f"{spec['name']} does not match its pinned sha256")
                os.replace(part, target)
                self._record(spec, target)
                self._verified.add(spec["name"])
        except Exception as exc:  # reported to the person on the next call
            self.error = str(exc)
            log.error("weights: %s", exc)


# Mapping between omp's events and llama-server's


@dataclass
class Mapper:
    """Turns events from each side into actions: (target, message) pairs.

    Targets are "omp" (the sideband), "conv" (the conversation session),
    "asr" (the transcription session), "relay" (text to read aloud from a session
    with no history), "audio" (base64 PCM16 at 24 kHz for the outgoing track) and
    "close".

    The person's speech arrives as segments, each transcribed on its own. A thought
    is all segments since the last `dispatch`, joined: a social one (`stays_with_voice`)
    or one with no words is answered by the voice, and every other one is handed on,
    carrying the transcription of what the person said. With a `send_phrase`, only a
    segment ending in it hands a thought on.
    """
    call_id: str
    send_phrase: str = ""
    started: bool = False
    reply: str = ""
    heard: list = field(default_factory=list)
    segments: int = 0
    outstanding: int = 0
    dispatches: int = 0
    awaiting: set = field(default_factory=set)
    conversing: bool = False
    relay_reply: str = ""
    final: list = field(default_factory=list)

    def segment_committed(self) -> list:
        self.segments += 1
        self.outstanding += 1
        return [("asr", {"type": "input_audio_buffer.commit"})]

    def from_conv(self, ev: dict) -> list:
        kind = ev.get("type")
        if kind == "session.updated" and not self.started:
            self.started = True
            return [("omp", {"type": "session.started", "session": {"id": self.call_id}})]
        if kind in ("response.output_text.delta", "response.output_audio_transcript.delta"):
            delta = ev.get("delta", "")
            self.reply += delta
            return [("omp", {"type": "output_transcript.added", "item": {"text": delta}})] if delta else []
        if kind == "response.output_audio.delta":
            return [("audio", ev.get("delta", ""))]
        if kind == "response.done":
            self.conversing = False
            text, self.reply = self.reply.strip(), ""
            return [("omp", {"type": "turn.done", "turn": {"role": "assistant", "transcript": text}})] if text else []
        if kind == "error":
            self.conversing = False
            return [("omp", {"type": "error", "message": _error_message(ev)})]
        return []

    def from_relay(self, ev: dict) -> list:
        """Events of a relay session: its words and audio, under a transcript of their own."""
        kind = ev.get("type")
        if kind in ("response.output_text.delta", "response.output_audio_transcript.delta"):
            delta = ev.get("delta", "")
            self.relay_reply += delta
            return [("omp", {"type": "output_transcript.added", "item": {"text": delta}})] if delta else []
        if kind == "response.output_audio.delta":
            return [("audio", ev.get("delta", ""))]
        if kind == "response.done":
            text, self.relay_reply = self.relay_reply.strip(), ""
            return [("omp", {"type": "turn.done", "turn": {"role": "assistant", "transcript": text}})] if text else []
        if kind == "error":
            return [("omp", {"type": "error", "message": _error_message(ev)})]
        return []

    def from_asr(self, ev: dict) -> list:
        kind = ev.get("type")
        if kind == "conversation.item.input_audio_transcription.completed":
            self.outstanding = max(0, self.outstanding - 1)
            text = (ev.get("transcript") or "").strip()
            sent = False
            if self.send_phrase:
                text, sent = without_send_phrase(text, self.send_phrase)
            actions = []
            if text:
                self.heard.append(text)
                actions.append(("omp", {"type": "input_transcript.added", "item": {"text": text}}))
            return actions + (self.dispatch(sent=True) if sent else [])
        if kind == "error":
            return [("omp", {"type": "error", "message": _error_message(ev)})]
        return []

    def voice_would_answer(self) -> bool:
        """Whether dispatching now would ask the conversation session for a reply."""
        thought = " ".join(self.heard)
        return bool(self.segments) and (not thought or stays_with_voice(thought))

    def dispatch(self, sent: bool = False) -> list:
        """Act on the thought heard since the last dispatch: answer it, ask again or hand it on."""
        thought = " ".join(self.heard)
        if not thought:
            if not self.segments:
                return []
            self.segments = 0
            self.conversing = True
            return [("conv", _user_message(NOT_HEARD)), ("conv", {"type": "response.create"})]
        social = stays_with_voice(thought)
        if self.send_phrase and not sent and not social:
            return []
        self.heard, self.segments = [], 0
        heard = [("omp", {"type": "turn.done", "turn": {"role": "user", "transcript": thought}})]
        if social:
            self.conversing = True
            return heard + [("conv", _user_message(thought)), ("conv", {"type": "response.create"})]
        item_id = f"del_{self.call_id}_{self.dispatches}"
        self.dispatches += 1
        self.awaiting.add(item_id)
        return heard + [("omp", {"type": "delegation.created", "item": {
            "type": "delegation", "target": "client", "id": item_id,
            "content": [{"type": "input_text", "text": thought}],
        }})]

    def ack(self, item_id: str) -> list:
        """Say "On it." for a hand-off whose answer has not begun."""
        if item_id not in self.awaiting:
            return []
        self.awaiting.discard(item_id)
        return [("relay", ON_IT)]

    def from_omp(self, ev: dict) -> list:
        kind = ev.get("type")
        text = "".join(c.get("text", "") for c in ev.get("content", []) if c.get("type") == "input_text")
        if kind == "delegation.context.append":
            if ev.get("channel") == "commentary":
                return []
            self.final.append(text)
            self.awaiting.discard(ev.get("delegation_item_id"))
            return []
        if kind == "session.context.append":
            return [("conv", _user_message(text))] if text else []
        if kind == "session.close":
            return [("close", None)]
        return []

    def flush_final(self) -> list:
        if not self.final:
            return []
        text, self.final = spoken_text("".join(self.final)), []
        return [("relay", text)] if text else []


def without_send_phrase(text: str, phrase: str) -> tuple[str, bool]:
    """`text` without a closing `phrase`, and whether it closed with it."""
    words = re.findall(r"[a-z']+", phrase.lower())
    if not words:
        return text, False
    pattern = r"[\s,;:-]*\b" + r"\W+".join(map(re.escape, words)) + r"\W*$"
    match = re.search(pattern, text, flags=re.IGNORECASE)
    if match is None:
        return text, False
    return text[:match.start()].strip(), True


def spoken_text(text: str) -> str:
    """omp's final answer as it is read aloud: without omp's label or markup, cut when long."""
    text = text.strip()
    if text.startswith(FINAL_LABEL):
        text = text[len(FINAL_LABEL):]
    text = re.sub(r"```.*?```", " ", text, flags=re.DOTALL)
    text = re.sub(r"(?m)^\s*(?:[-+]|\d+\.)\s+", "", text)
    text = re.sub(r"[`*_#>|]", "", text)
    text = " ".join(text.split())
    if len(text.split()) <= SPOKEN_WORD_LIMIT:
        return text
    kept, count = [], 0
    for sentence in re.split(r"(?<=[.!?])\s+", text):
        n = len(sentence.split())
        if count + n > SPOKEN_WORD_LIMIT:
            break
        kept.append(sentence)
        count += n
    if not kept:
        kept = [" ".join(text.split()[:SPOKEN_WORD_LIMIT])]
    return " ".join(kept) + " " + REST_IN_SESSION


def relay_messages(text: str) -> list[dict]:
    """A fresh session's whole input: what to do, the text, and the request to speak it."""
    return [
        {"type": "session.update", "session": {
            "type": "realtime",
            "instructions": RELAY_INSTRUCTIONS,
            "output_modalities": ["audio", "text"],
            "audio": {"input": {"format": {"rate": INPUT_RATE}}},
        }},
        _user_message(text),
        {"type": "response.create"},
    ]


def _user_message(text: str) -> dict:
    return {"type": "conversation.item.create",
            "item": {"type": "message", "role": "user", "content": [{"type": "input_text", "text": text}]}}


def _error_message(ev: dict) -> str:
    err = ev.get("error")
    if isinstance(err, dict):
        return str(err.get("message") or err)
    return str(ev.get("message") or err or "llama-server reported an error")


def conversation_update(instructions: str) -> dict:
    return {"type": "session.update", "session": {
        "type": "realtime",
        "instructions": (instructions.strip() + "\n\n" + VOICE_INSTRUCTIONS).strip(),
        "output_modalities": ["audio", "text"],
        "audio": {"input": {"format": {"rate": INPUT_RATE}}},
    }}


def stays_with_voice(transcription: str) -> bool:
    """Whether a turn is only social, so the voice may answer it without the person's context."""
    spoken = transcription.lower().replace("\u2019", "'")
    words = [w for w in re.findall(r"[a-z']+|\d+", spoken) if w not in UNSPOKEN_WORDS]
    return " ".join(words) in SOCIAL_PHRASES


TRANSCRIPTION_UPDATE = {"type": "session.update", "session": {
    "type": "transcription",
    "audio": {"input": {"format": {"rate": INPUT_RATE}, "transcription": {"language": "en"}}},
}}


# Turn detection


class TurnDetector:
    """Energy detection over 20 ms frames of 16 kHz PCM16."""

    def __init__(self, threshold: float = 0.015, start_frames: int = 2, end_ms: int = 600,
                 min_ms: int = 250, preroll_ms: int = 200):
        self.threshold = threshold
        self.start_frames = start_frames
        self.end_frames = end_ms // 20
        self.min_frames = min_ms // 20
        self.preroll = collections.deque(maxlen=preroll_ms // 20)
        self.active = False
        self.loud = 0
        self.quiet = 0
        self.frames = 0

    def feed(self, chunk: bytes) -> tuple[list[bytes], bool]:
        """Returns the audio to send for this frame and whether the turn ended."""
        import numpy as np

        samples = np.frombuffer(chunk, dtype=np.int16).astype(np.float32) / 32768.0
        level = float(np.sqrt(np.mean(samples * samples))) if samples.size else 0.0
        if not self.active:
            self.preroll.append(chunk)
            self.loud = self.loud + 1 if level >= self.threshold else 0
            if self.loud >= self.start_frames:
                self.active, self.quiet, self.frames = True, 0, len(self.preroll)
                out = list(self.preroll)
                self.preroll.clear()
                return out, False
            return [], False
        self.frames += 1
        self.quiet = self.quiet + 1 if level < self.threshold else 0
        if self.quiet >= self.end_frames:
            self.active, self.loud = False, 0
            return [chunk], self.frames >= self.min_frames + self.end_frames
        return [chunk], False


# WebRTC


def restrict_to_loopback() -> None:
    """aioice offers one host candidate per interface; the bridge offers 127.0.0.1 only."""
    import aioice.ice

    aioice.ice.get_host_addresses = lambda use_ipv4, use_ipv6: ["127.0.0.1"]


def take_dtls_server_role(pc) -> None:
    """omp's peer opens its data channel only when the answerer is the DTLS server."""
    for transceiver in pc.getTransceivers():
        transceiver.receiver.transport._role = "server"
    if pc.sctp is not None:
        pc.sctp.transport._role = "server"


def make_output_track():
    import numpy as np
    from aiortc import MediaStreamTrack
    from av import AudioFrame

    class Speaker(MediaStreamTrack):
        kind = "audio"

        def __init__(self):
            super().__init__()
            self.pcm = bytearray()
            self.pts = 0
            self.t0: float | None = None
            self.audible_until = 0.0

        def push(self, pcm: bytes) -> None:
            self.pcm += pcm

        def playing(self) -> bool:
            return bool(self.pcm) or time.monotonic() < self.audible_until

        async def recv(self):
            if self.t0 is None:
                self.t0 = time.monotonic()
            wait = self.t0 + self.pts / OUTPUT_RATE - time.monotonic()
            if wait > 0:
                await asyncio.sleep(wait)
            need = FRAME_SAMPLES * 2
            if self.pcm:
                chunk = bytes(self.pcm[:need]).ljust(need, b"\0")
                del self.pcm[:need]
                self.audible_until = time.monotonic() + 0.3
            else:
                chunk = bytes(need)
            frame = AudioFrame.from_ndarray(np.frombuffer(chunk, dtype=np.int16).reshape(1, -1),
                                            format="s16", layout="mono")
            frame.sample_rate = OUTPUT_RATE
            frame.pts = self.pts
            frame.time_base = fractions.Fraction(1, OUTPUT_RATE)
            self.pts += FRAME_SAMPLES
            return frame

    return Speaker()


async def answer_offer(offer_sdp: str, speaker=None):
    """A peer connection answering omp's offer: passive DTLS, one loopback candidate."""
    from aiortc import RTCPeerConnection, RTCSessionDescription

    restrict_to_loopback()
    pc = RTCPeerConnection()
    await pc.setRemoteDescription(RTCSessionDescription(offer_sdp, "offer"))
    if speaker is not None:
        # addTrack, not replaceTrack: it makes the offered transceiver
        # sendrecv, where replaceTrack leaves it recvonly and sends nothing.
        pc.addTrack(speaker)
    take_dtls_server_role(pc)
    await pc.setLocalDescription(await pc.createAnswer())
    return pc


# One call


class Call:
    def __init__(self, bridge: "Bridge", call_id: str, pc, speaker, timing: Timing = Timing()):
        self.bridge = bridge
        self.id = call_id
        self.pc = pc
        self.speaker = speaker
        self.timing = timing
        self.mapper = Mapper(call_id, send_phrase=timing.send_phrase)
        self.sideband = None
        self.conv = None
        self.asr = None
        self.http = None
        self.detector = TurnDetector(end_ms=round(timing.segment_end * 1000))
        self.tasks: list[asyncio.Task] = []
        self.dispatch_task: asyncio.Task | None = None
        self.relays: asyncio.Queue = asyncio.Queue()
        self.relaying = False
        self.flush_handle = None
        self.closed = False

        import av

        self.down = av.AudioResampler(format="s16", layout="mono", rate=INPUT_RATE)
        self.up = av.AudioResampler(format="s16", layout="mono", rate=OUTPUT_RATE)

        # The offer was applied before this object existed, so aiortc's
        # "track" event has already fired; the receivers hold the tracks.
        for transceiver in pc.getTransceivers():
            if transceiver.kind == "audio" and transceiver.receiver.track is not None:
                self.tasks.append(asyncio.ensure_future(self.listen(transceiver.receiver.track)))

        @pc.on("connectionstatechange")
        async def on_state():
            if pc.connectionState in ("failed", "closed"):
                await self.close()

        self.tasks.append(asyncio.ensure_future(self.await_sideband()))

    async def await_sideband(self) -> None:
        await asyncio.sleep(SIDEBAND_WAIT_SECONDS)
        if self.sideband is None:
            await self.close()

    async def take_sideband(self, ws) -> None:
        """Read omp's events from `ws` until it closes; the call ends with it.

        Events are handled in order by a separate task, so a handler still waiting on
        llama-server does not keep the loop from seeing the sideband close.
        """
        from aiohttp import WSMsgType

        self.sideband = ws
        events: asyncio.Queue = asyncio.Queue()
        self.tasks.append(asyncio.ensure_future(self.handle_events(events)))
        try:
            async for msg in ws:
                if msg.type == WSMsgType.TEXT:
                    events.put_nowait(msg.data)
        finally:
            await asyncio.shield(self.close())

    async def handle_events(self, events: asyncio.Queue) -> None:
        while True:
            data = await events.get()
            try:
                await self.from_omp(json.loads(data))
            except Exception as exc:
                log.exception("call %s", self.id)
                await self.send([("omp", {"type": "error", "message": str(exc)})])
                await self.close()
                return

    async def send(self, actions: list) -> None:
        for target, message in actions:
            if target == "omp" and isinstance(message, dict) and message.get("type") == "delegation.created":
                self.tasks.append(asyncio.ensure_future(self.ack_when_unanswered(message["item"]["id"])))
            await self.deliver(target, message)

    async def deliver(self, target: str, message) -> None:
        if target == "omp" and self.sideband is not None and not self.sideband.closed:
            await self.sideband.send_str(json.dumps(message))
        elif target == "conv" and self.conv is not None:
            await self.conv.send_str(json.dumps(message))
        elif target == "asr" and self.asr is not None:
            await self.asr.send_str(json.dumps(message))
        elif target == "relay":
            self.relays.put_nowait(message)
        elif target == "audio":
            self.play(base64.b64decode(message))
        elif target == "close":
            await self.close()

    def play(self, pcm24: bytes) -> None:
        import numpy as np
        from av import AudioFrame

        if not pcm24:
            return
        frame = AudioFrame.from_ndarray(np.frombuffer(pcm24, dtype=np.int16).reshape(1, -1),
                                        format="s16", layout="mono")
        frame.sample_rate = 24_000
        for out in self.up.resample(frame):
            self.speaker.push(out.to_ndarray().tobytes())

    async def listen(self, track) -> None:
        pending = bytearray()
        while not self.closed:
            try:
                frame = await track.recv()
            except Exception:
                return
            for out in self.down.resample(frame):
                pending += out.to_ndarray().tobytes()
            while len(pending) >= 640:
                chunk = bytes(pending[:640])
                del pending[:640]
                if self.speaker.playing() or self.conv is None:
                    continue
                was_speaking = self.detector.active
                audio, ended = self.detector.feed(chunk)
                if self.detector.active and not was_speaking:
                    self.speech_started()
                for piece in audio:
                    b64 = base64.b64encode(piece).decode()
                    await self.send([("asr", {"type": "input_audio_buffer.append", "audio": b64})])
                if ended:
                    await self.send(self.mapper.segment_committed())
                    self.segment_ended()

    def speech_started(self) -> None:
        """The person speaks again: the thought is not finished, so nothing is handed on yet."""
        if self.dispatch_task is not None:
            self.dispatch_task.cancel()
            self.dispatch_task = None

    def segment_ended(self) -> None:
        self.speech_started()
        self.dispatch_task = asyncio.ensure_future(self.dispatch_when_quiet())
        self.tasks.append(self.dispatch_task)

    async def dispatch_when_quiet(self) -> None:
        # The detector ended the segment after `segment_end` of quiet already.
        await asyncio.sleep(max(0.0, self.timing.dispatch_pause - self.timing.segment_end))
        self.dispatch_task = None
        deadline = time.monotonic() + TRANSCRIPTION_WAIT_SECONDS
        while self.mapper.outstanding and time.monotonic() < deadline:
            await asyncio.sleep(0.05)
        if self.mapper.voice_would_answer():
            await self.until_relay_is_done()
        await self.send(self.mapper.dispatch())

    async def until_relay_is_done(self) -> None:
        """The voice replies only once a text being read aloud has been read and played."""
        while self.relaying or (self.speaker is not None and self.speaker.playing()):
            await asyncio.sleep(0.05)

    def heard_from_asr(self, ev: dict) -> list:
        """A transcription that arrives after its thought's dispatch starts a dispatch of its own."""
        actions = self.mapper.from_asr(ev)
        if self.dispatch_task is None and self.mapper.heard and not self.mapper.outstanding:
            self.segment_ended()
        return actions

    async def ack_when_unanswered(self, item_id: str) -> None:
        await asyncio.sleep(self.timing.ack_after)
        await self.send(self.mapper.ack(item_id))

    async def configure(self, session: dict) -> None:
        import aiohttp

        await self.bridge.llama_ready()
        self.http = aiohttp.ClientSession(connector=aiohttp.UnixConnector(path=self.bridge.llama_socket))
        self.conv = await self.http.ws_connect("http://llama/v1/realtime", max_msg_size=0)
        self.asr = await self.http.ws_connect("http://llama/v1/realtime", max_msg_size=0)
        await self.asr.send_str(json.dumps(TRANSCRIPTION_UPDATE))
        await self.conv.send_str(json.dumps(conversation_update(session.get("instructions", ""))))
        self.tasks.append(asyncio.ensure_future(self.pump(self.conv, self.mapper.from_conv)))
        self.tasks.append(asyncio.ensure_future(self.pump(self.asr, self.heard_from_asr)))
        self.tasks.append(asyncio.ensure_future(self.read_aloud()))

    async def read_aloud(self) -> None:
        """Speak each text the relay is given, one at a time, each from a session with no history."""
        while True:
            text = await self.relays.get()
            try:
                await self.until_voice_is_done()
                self.relaying = True
                try:
                    await asyncio.wait_for(self.relay_once(text), RELAY_SECONDS)
                finally:
                    self.relaying = False
            except asyncio.CancelledError:
                raise
            except Exception:
                log.warning("call %s: reading an answer aloud failed", self.id, exc_info=True)

    async def until_voice_is_done(self) -> None:
        """Both sessions speak through one track; a text is read only once the voice is silent."""
        while self.mapper.conversing or (self.speaker is not None and self.speaker.playing()):
            await asyncio.sleep(0.05)

    async def relay_once(self, text: str) -> None:
        import aiohttp

        async with self.http.ws_connect("http://llama/v1/realtime", max_msg_size=0) as ws:
            for message in relay_messages(text):
                await ws.send_str(json.dumps(message))
            async for msg in ws:
                if msg.type != aiohttp.WSMsgType.TEXT:
                    continue
                ev = json.loads(msg.data)
                await self.send(self.mapper.from_relay(ev))
                if ev.get("type") in ("response.done", "error"):
                    return

    async def pump(self, ws, handle) -> None:
        import aiohttp

        async for msg in ws:
            if msg.type != aiohttp.WSMsgType.TEXT:
                continue
            ev = json.loads(msg.data)
            if ev.get("type") not in ("response.output_audio.delta", "response.output_text.delta"):
                log.debug("llama %s: %s", "conv" if ws is self.conv else "asr", json.dumps(ev)[:400])
            await self.send(handle(ev))
        await self.close()

    async def from_omp(self, ev: dict) -> None:
        if ev.get("type") == "session.update":
            await self.configure(ev.get("session", {}))
            return
        await self.send(self.mapper.from_omp(ev))
        if self.mapper.final:
            if self.flush_handle is not None:
                self.flush_handle.cancel()
            self.flush_handle = asyncio.get_running_loop().call_later(
                0.3, lambda: asyncio.ensure_future(self.send(self.mapper.flush_final())))

    async def close(self) -> None:
        """End the call: the bridge stops counting it before any teardown step can stall."""
        if self.closed:
            return
        self.closed = True
        self.bridge.ended(self)
        for task in self.tasks:
            if task is not asyncio.current_task():
                task.cancel()
        steps = [ws.close() for ws in (self.conv, self.asr, self.sideband) if ws is not None and not ws.closed]
        if self.http is not None:
            steps.append(self.http.close())
        steps.append(self.pc.close())
        for step in steps:
            try:
                await asyncio.wait_for(step, TEARDOWN_SECONDS)
            except Exception:
                log.warning("call %s: a teardown step did not finish", self.id, exc_info=True)


# The bridge


class Bridge:
    def __init__(self, args, manifest: dict):
        self.args = args
        self.weights = Weights(manifest, args.cache)
        self.manifest = manifest
        self.llama_socket = check_llama_socket(os.path.join(args.runtime_dir, "llama.sock"))
        self.llama_lock = os.path.join(args.runtime_dir, "llama.lock")
        self.llama_lock_fd: int | None = None
        self.llama: asyncio.subprocess.Process | None = None
        self.llama_up: asyncio.Future | None = None
        self.calls: dict[str, Call] = {}
        self.last_activity = time.monotonic()

    async def start_llama(self) -> None:
        os.makedirs(self.args.runtime_dir, mode=0o700, exist_ok=True)
        os.chmod(self.args.runtime_dir, 0o700)
        await self.stop_child()
        self.llama_lock_fd = await asyncio.to_thread(take_llama_lock, self.llama_lock)
        if os.path.exists(self.llama_socket):
            os.unlink(self.llama_socket)
        argv = llama_arguments(self.args.llama_server, self.args.cache, self.manifest, self.llama_socket)
        log.info("starting %s", " ".join(argv))
        self.llama = await asyncio.create_subprocess_exec(*argv, stdin=asyncio.subprocess.DEVNULL,
                                                          pass_fds=(self.llama_lock_fd,))
        os.ftruncate(self.llama_lock_fd, 0)
        os.pwrite(self.llama_lock_fd, str(self.llama.pid).encode(), 0)
        import aiohttp

        deadline = time.monotonic() + 120
        while time.monotonic() < deadline:
            if self.llama.returncode is not None:
                raise RuntimeError(f"llama-server exited with {self.llama.returncode}")
            try:
                async with aiohttp.ClientSession(connector=aiohttp.UnixConnector(path=self.llama_socket)) as s:
                    async with s.get("http://llama/health") as r:
                        if r.status == 200:
                            return
            except (aiohttp.ClientError, OSError):
                pass
            await asyncio.sleep(0.25)
        raise RuntimeError("llama-server did not become healthy within 120 s")

    def llama_ready(self) -> asyncio.Future:
        if self.llama_up is None or (self.llama_up.done() and self.llama_up.exception()):
            self.llama_up = asyncio.ensure_future(self.start_llama())
        return self.llama_up

    async def stop_child(self) -> None:
        if self.llama is not None and self.llama.returncode is None:
            self.llama.terminate()
            try:
                await asyncio.wait_for(self.llama.wait(), 10)
            except asyncio.TimeoutError:
                self.llama.kill()
        self.llama = None
        if self.llama_lock_fd is not None:
            os.close(self.llama_lock_fd)
            self.llama_lock_fd = None

    async def stop_llama(self) -> None:
        await self.stop_child()
        self.llama_up = None

    def ended(self, call: Call) -> None:
        self.calls.pop(call.id, None)
        self.last_activity = time.monotonic()

    async def post_call(self, request):
        from aiohttp import web

        self.last_activity = time.monotonic()
        if not self.weights.ready():
            self.weights.start_fetch()
            return web.Response(status=503, text=self.weights.status())
        self.llama_ready()
        offer = await request.text()
        call_id = f"rtc_{secrets.token_hex(8)}"
        speaker = make_output_track()
        pc = await answer_offer(offer, speaker)
        self.calls[call_id] = Call(self, call_id, pc, speaker, timing=Timing(
            dispatch_pause=self.args.dispatch_pause_ms / 1000,
            ack_after=self.args.ack_after_ms / 1000,
            send_phrase=self.args.send_phrase,
        ))
        return web.Response(status=201, text=pc.localDescription.sdp, content_type="application/sdp",
                            headers={"Location": f"/v1/realtime/calls/{call_id}"})

    async def sideband(self, request):
        from aiohttp import web

        call = self.calls.get(request.query.get("call_id", ""))
        if call is None:
            return web.Response(status=404, text="no such call")
        ws = web.WebSocketResponse(max_msg_size=0)
        await ws.prepare(request)
        await call.take_sideband(ws)
        return ws

    async def idle_watch(self, stop: asyncio.Event) -> None:
        while not stop.is_set():
            await asyncio.sleep(10)
            busy = self.calls or self.weights.fetching
            if busy:
                self.last_activity = time.monotonic()
            elif time.monotonic() - self.last_activity >= self.args.idle_seconds:
                log.info("idle for %d s, exiting", self.args.idle_seconds)
                stop.set()

    async def serve(self, sock: socket.socket) -> None:
        from aiohttp import web

        app = web.Application()
        app.router.add_post("/v1/realtime/calls", self.post_call)
        app.router.add_get("/v1/realtime", self.sideband)
        runner = web.AppRunner(app, handle_signals=False)
        await runner.setup()
        await web.SockSite(runner, sock).start()
        stop = asyncio.Event()
        loop = asyncio.get_running_loop()
        for sig in (signal.SIGTERM, signal.SIGINT):
            loop.add_signal_handler(sig, stop.set)
        watcher = asyncio.ensure_future(self.idle_watch(stop))
        await stop.wait()
        watcher.cancel()
        for call in list(self.calls.values()):
            await call.close()
        await self.stop_llama()
        await runner.cleanup()


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="live-voice-bridge", description=__doc__.splitlines()[0])
    where = parser.add_mutually_exclusive_group(required=True)
    where.add_argument("--launchd-socket", metavar="NAME", help="take the listening socket launchd holds under NAME")
    where.add_argument("--listen", metavar="HOST:PORT", help="listen on loopback HOST:PORT")
    parser.add_argument("--llama-server", required=True, help="path of the llama-server program")
    parser.add_argument("--weights", required=True, help="the pinned weights manifest")
    parser.add_argument("--cache", default=os.path.expanduser("~/.cache/voice-local"))
    parser.add_argument("--runtime-dir", default=os.path.join(user_temp_dir(), "live-voice"))
    parser.add_argument("--idle-seconds", type=int, default=300)
    parser.add_argument("--dispatch-pause-ms", type=int, default=4000,
                        help="quiet after speech before a thought is handed on")
    parser.add_argument("--ack-after-ms", type=int, default=7000,
                        help="say \"On it.\" when a hand-off has had no answer for this long")
    parser.add_argument("--send-phrase", default="",
                        help="hand a thought on only when it ends with these words; a pause then never does")
    parser.add_argument("--verbose", action="store_true", help="log every upstream event except audio and text deltas")
    args = parser.parse_args(argv)
    logging.basicConfig(level=logging.DEBUG if args.verbose else logging.INFO,
                        format="%(asctime)s %(levelname)s %(message)s")
    for noisy in ("aioice", "aiortc", "aiohttp.access"):
        logging.getLogger(noisy).setLevel(logging.WARNING)
    try:
        if args.listen:
            host, port = parse_listen(args.listen)
            family = socket.AF_INET6 if ":" in host else socket.AF_INET
            sock = socket.socket(family, socket.SOCK_STREAM)
            sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            sock.bind((host, port))
            sock.listen(16)
        else:
            sock = launchd_socket(args.launchd_socket)
        args.runtime_dir = os.path.abspath(args.runtime_dir)
        with open(args.weights) as f:
            manifest = json.load(f)
        bridge = Bridge(args, manifest)
    except (OSError, ValueError) as exc:
        print(f"live-voice-bridge: {exc}", file=sys.stderr)
        return 2
    if shutil.which(args.llama_server) is None and not os.access(args.llama_server, os.X_OK):
        print(f"live-voice-bridge: {args.llama_server} is not executable", file=sys.stderr)
        return 2
    asyncio.run(bridge.serve(sock))
    return 0


if __name__ == "__main__":
    sys.exit(main())
