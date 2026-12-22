"""Transcribe audio with two local models and reconcile the results.

The README beside this file describes the commands and their files.
"""

import argparse
import array
import difflib
import fcntl
import glob
import hashlib
import http.client
import io
import json
import os
import re
import signal
import socket
import subprocess
import sys
import time
import urllib.parse
import uuid
import wave

GIB = 2**30
RATE = 16000
NEEDED_BYTES = 8 * GIB
WAIT_SECONDS = 600
CONTEXT_TOKENS = "8192"
MAX_OUTPUT_TOKENS = "2048"
EXIT_BUSY = 75
YOUTUBE_HOSTS = {"youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com", "youtu.be"}
# Seconds: longest piece, and how far before its end the cut may fall.
PIECES = {"qwen": (120, 20), "cohere": (35, 5)}
UNPUNCTUATED_WORDS = 90
PARAGRAPH_WORDS = 110

FILLERS = {"uh", "um", "uhm", "hmm", "mm", "ah"}
NEGATIONS = {"not", "no", "never", "cannot", "without", "none", "nobody", "nothing"}
EXPANSIONS = {
    "gonna": "going to", "wanna": "want to", "gotta": "got to", "kinda": "kind of",
    "sorta": "sort of", "it's": "it is", "that's": "that is", "there's": "there is",
    "what's": "what is", "he's": "he is", "she's": "she is", "let's": "let us",
}
SENTENCE_END = re.compile(r"[.?!][\"”’)]*$")


class Refusal(Exception):
    """A condition the caller must resolve; `status` is the exit status."""

    def __init__(self, message, status=1):
        super().__init__(message)
        self.status = status


def say(message):
    print(f"transcribe-audio: {message}", file=sys.stderr, flush=True)


def read(directory, name):
    try:
        with open(os.path.join(directory, name), encoding="utf-8") as f:
            return f.read()
    except FileNotFoundError:
        return None


def write(directory, name, text):
    with open(os.path.join(directory, name), "w", encoding="utf-8") as f:
        f.write(text)


# Models


def sha256_of(path):
    with open(path, "rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def state_dir():
    base = os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state")
    path = os.path.join(base, "transcribe-audio")
    os.makedirs(path, mode=0o700, exist_ok=True)
    os.chmod(path, 0o700)
    return path


def unwind_on_signals():
    """Make SIGTERM and SIGHUP raise, so a running llama-server is stopped."""

    def leave(number, _):
        raise SystemExit(128 + number)

    for number in (signal.SIGTERM, signal.SIGHUP):
        signal.signal(number, leave)


def verify(path, sha256):
    """Refuse a file whose hash is not the pinned one, and leave it in place."""
    real = os.path.realpath(path)
    st = os.stat(real)
    stamp = [sha256, st.st_size, st.st_mtime_ns]
    record = os.path.join(state_dir(), "verified.json")
    try:
        with open(record, encoding="utf-8") as f:
            known = json.load(f)
    except (FileNotFoundError, ValueError):
        known = {}
    if known.get(real) == stamp:
        return
    actual = sha256_of(real)
    if actual != sha256:
        raise Refusal(
            f"{path} does not match its pinned SHA-256 and is not loaded or deleted\n"
            f"  pinned {sha256}\n  found  {actual}"
        )
    known[real] = stamp
    with open(record + ".tmp", "w", encoding="utf-8") as f:
        json.dump(known, f)
    os.replace(record + ".tmp", record)


def cached(spec, file):
    """The file's path in the Hugging Face cache, or None."""
    from huggingface_hub import try_to_load_from_cache

    path = try_to_load_from_cache(spec["repository"], file["name"], revision=spec["revision"])
    return path if isinstance(path, str) else None


def locate(models, find=cached):
    """Verified paths of every model file, or a refusal naming the download."""
    found = {
        (name, file["role"]): (find(spec, file), file)
        for name, spec in models.items()
        for file in spec["files"]
    }
    if any(path is None for path, _ in found.values()):
        size = sum(f["size"] for path, f in found.values() if path is None)
        raise Refusal(
            f"the speech models are not downloaded ({size / 1e9:.1f} GB missing); "
            "to download them, run: transcribe-audio models fetch"
        )
    for path, file in found.values():
        verify(path, file["sha256"])
    return {key: path for key, (path, _) in found.items()}


def fetch_models(models):
    from huggingface_hub import hf_hub_download

    for spec in models.values():
        for file in spec["files"]:
            path = cached(spec, file)
            if path is None:
                say(f"downloading {file['name']} ({file['size'] / 1e9:.1f} GB) from {spec['repository']}")
                path = hf_hub_download(
                    spec["repository"], file["name"], revision=spec["revision"], token=False
                )
            verify(path, file["sha256"])
            print(path)


# Memory


def total_bytes():
    return os.sysconf("SC_PAGE_SIZE") * os.sysconf("SC_PHYS_PAGES")


def available_bytes():
    if sys.platform == "darwin":
        out = subprocess.run(
            ["/usr/bin/memory_pressure", "-Q"], capture_output=True, text=True, check=True
        ).stdout
        return total_bytes() * int(re.search(r"free percentage: (\d+)%", out)[1]) // 100
    with open("/proc/meminfo", encoding="ascii") as f:
        return int(re.search(r"^MemAvailable:\s+(\d+) kB", f.read(), re.M)[1]) * 1024


def wait_for(ready, total=total_bytes, sleep=time.sleep):
    """Wait until `ready()` returns None; it returns the reason otherwise."""
    if total() <= NEEDED_BYTES:
        raise Refusal(
            f"this host has {total() / GIB:.0f} GiB of memory and a model needs "
            f"{NEEDED_BYTES // GIB} GiB available, so it cannot run here"
        )
    waited = 0
    while (reason := ready()) is not None:
        if waited >= WAIT_SECONDS:
            raise Refusal(f"gave up after {waited // 60} minutes: {reason}", EXIT_BUSY)
        say(f"waiting: {reason}")
        sleep(30)
        waited += 30


def memory_reason(available=available_bytes):
    free = available()
    if free < NEEDED_BYTES:
        return f"{free / GIB:.1f} GiB of memory available, {NEEDED_BYTES // GIB} GiB needed"
    return None


# Audio


def split(samples, longest, search, rate=RATE):
    """Cut before `longest` seconds, at the quietest tenth of the last `search`."""
    longest, search, window = longest * rate, search * rate, rate // 10
    pieces, start = [], 0
    while len(samples) - start > longest:
        end = start + longest
        cut = min(
            range(end - search, end - window, window),
            key=lambda i: sum(v * v for v in samples[i : i + window]),
        )
        pieces.append((start, cut))
        start = cut
    pieces.append((start, len(samples)))
    return pieces


def load_wav(path):
    if not os.path.exists(path):
        raise Refusal(f"{path} is missing; create it with: transcribe-audio fetch")
    with wave.open(path) as w:
        if (w.getframerate(), w.getnchannels(), w.getsampwidth()) != (RATE, 1, 2):
            raise Refusal(f"{path} is not 16 kHz mono 16-bit; create it with: transcribe-audio fetch")
        samples = array.array("h", w.readframes(w.getnframes()))
    if not samples:
        raise Refusal(f"{path} holds no audio")
    return samples


def wav_bytes(samples):
    out = io.BytesIO()
    with wave.open(out, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(samples.tobytes())
    return out.getvalue()


class SocketConnection(http.client.HTTPConnection):
    def connect(self):
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.settimeout(self.timeout)
        self.sock.connect(self.host)


class Server:
    """llama-server for the duration of a `with` block.

    It listens on a Unix socket in `state_dir`, which only this account can open.
    The caller holds the lock there, so no other run uses the same socket.
    Its prompt cache is off: pieces share nothing worth keeping, and it grows by
    up to 8 GiB, past what `wait_for` reserves.
    """

    def __init__(self, program, model, projector, log):
        self.socket = os.path.join(state_dir(), "llama.sock")
        self.log = open(log, "w", encoding="utf-8")
        self.argv = [
            program, "-m", model, "--mmproj", projector, "--offline",
            "-c", CONTEXT_TOKENS, "-np", "1", "--cache-ram", "0",
            "--host", self.socket,
        ]  # fmt: skip

    def request(self, method, path, timeout, body=None, headers=None):
        connection = SocketConnection(self.socket, timeout=timeout)
        try:
            connection.request(method, path, body, {"Host": "localhost", **(headers or {})})
            reply = connection.getresponse()
            return reply.status, reply.read()
        finally:
            connection.close()

    def remove_socket(self):
        if os.path.exists(self.socket):
            os.remove(self.socket)

    def __enter__(self):
        self.remove_socket()
        self.process = subprocess.Popen(self.argv, stdout=self.log, stderr=self.log)
        try:
            deadline = time.monotonic() + 180
            while time.monotonic() < deadline:
                if self.process.poll() is not None:
                    raise Refusal(f"llama-server exited; see {self.log.name}")
                try:
                    if self.request("GET", "/health", 2)[0] == 200:
                        return self
                except (OSError, http.client.HTTPException):
                    pass
                time.sleep(0.3)
            raise Refusal(f"llama-server was not ready in 180 s; see {self.log.name}")
        except BaseException:
            self.__exit__()
            raise

    def __exit__(self, *_):
        self.process.send_signal(signal.SIGINT)
        try:
            self.process.wait(30)
        except subprocess.TimeoutExpired:
            self.process.kill()
            self.process.wait()
        self.remove_socket()
        self.log.close()

    def transcribe(self, audio, fields):
        boundary = uuid.uuid4().hex
        fields = {"temperature": "0", "max_tokens": MAX_OUTPUT_TOKENS, **fields}
        body = "".join(
            f'--{boundary}\r\nContent-Disposition: form-data; name="{k}"\r\n\r\n{v}\r\n'
            for k, v in fields.items()
        ).encode()
        body += (
            f'--{boundary}\r\nContent-Disposition: form-data; name="file"; filename="a.wav"\r\n'
            "Content-Type: audio/wav\r\n\r\n"
        ).encode()
        body += audio + f"\r\n--{boundary}--\r\n".encode()
        status, reply = self.request(
            "POST", "/v1/audio/transcriptions", 900, body,
            {"Content-Type": f"multipart/form-data; boundary={boundary}"},
        )  # fmt: skip
        if status != 200:
            detail = reply[:300].decode(errors="replace")
            raise Refusal(f"llama-server refused a piece: {detail}; see {self.log.name}")
        return " ".join(json.loads(reply)["text"].split())


def run(directory, terms_file, models, server):
    samples = load_wav(os.path.join(directory, "audio.wav"))
    terms = [t.strip() for t in open(terms_file, encoding="utf-8").read().splitlines() if t.strip()]
    paths = locate(models)
    language = json.loads(read(directory, "source.json") or "{}").get("language") or "en"
    fields = {
        "qwen": {"prompt": f"Vocabulary: {', '.join(terms)}."} if terms else {},
        "cohere": {"language": language},
    }
    with open(os.path.join(state_dir(), "lock"), "w", encoding="utf-8") as lock:

        def ready():
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                return "another transcribe-audio run of this user"
            return memory_reason()

        for name in models:
            wait_for(ready)
            pieces = split(samples, *PIECES[name])
            started = time.monotonic()
            log = os.path.join(directory, f"{name}.log")
            with Server(server, paths[name, "model"], paths[name, "projector"], log) as s:
                texts = []
                for number, (start, end) in enumerate(pieces, 1):
                    texts.append(s.transcribe(wav_bytes(samples[start:end]), fields[name]))
                    if not texts[-1]:
                        say(f"{name}: no speech found in piece {number}, from {start // RATE} s")
            write(directory, f"{name}.txt", "\n".join(texts) + "\n")
            say(f"{name}: {len(pieces)} pieces in {time.monotonic() - started:.0f} s")
    write(directory, "terms.txt", "\n".join(terms) + "\n")


# Source


def yt_dlp(program, *arguments, check=True):
    # omp sets NODE_OPTIONS to preload a script, which breaks the JavaScript
    # runtime yt-dlp solves YouTube's challenges with.
    env = {k: v for k, v in os.environ.items() if k not in ("NODE_OPTIONS", "BUN_OPTIONS")}
    result = subprocess.run(
        [program, "--ignore-config", "--no-plugin-dirs", "--no-playlist", "--no-warnings", *arguments],
        env=env,
        stdout=subprocess.PIPE,
    )
    if check and result.returncode:
        raise Refusal("yt-dlp failed; its message is above")
    return result.stdout


def caption_tracks(info):
    """(track holding the best text, track timed word by word), each or None."""
    language = (info.get("language") or "en").split("-")[0]
    same = lambda kind: [k for k in info.get(kind) or {} if k.split("-")[0] == language]  # noqa: E731
    manual = sorted(same("subtitles"), key=len)
    automatic = sorted(same("automatic_captions"), key=lambda k: (not k.endswith("-orig"), len(k)))
    timed = automatic[0] if automatic else None
    return (manual[0] if manual else timed), timed


def caption_words(data):
    """[[word, seconds, starts a speaker turn], ...] from a json3 caption file."""
    words, turn = [], False
    for event in data.get("events", []):
        for segment in event.get("segs", []):
            at = (event.get("tStartMs", 0) + segment.get("tOffsetMs", 0)) / 1000
            for word in segment.get("utf8", "").split():
                if word.startswith(">>"):
                    turn, word = True, word.lstrip(">")
                if re.fullmatch(r"\[.*\]", word) or not word:
                    continue
                words.append([word, at, turn])
                turn = False
    return words


def record(directory, info, duration):
    write(directory, "source.json", json.dumps({
        "title": info.get("title"),
        "url": info.get("webpage_url"),
        "channel": info.get("channel"),
        "uploaded": info.get("upload_date"),
        "language": (info.get("language") or "en").split("-")[0],
        "duration": duration,
        "chapters": [
            [c["start_time"], re.sub(r"^<Untitled Chapter \d+>$", "Untitled", c["title"])]
            for c in info.get("chapters") or []
        ],
        "description": info.get("description"),
    }, indent=2) + "\n")  # fmt: skip


def fetch(source, directory, programs):
    # Absolute, so that ffmpeg does not take a name beginning with "-" as an option.
    directory = os.path.abspath(directory)
    remote = re.match(r"https?://", source)
    if remote and urllib.parse.urlsplit(source).hostname not in YOUTUBE_HOSTS:
        raise Refusal(f"{source} is not on YouTube; download its audio and pass the file")
    if not remote and not os.path.isfile(source):
        raise Refusal(f"{source} is neither a URL nor a file")
    os.makedirs(directory, exist_ok=True)
    path = lambda name: os.path.join(directory, name)  # noqa: E731
    template = lambda name: path("").replace("%", "%%") + name  # noqa: E731
    # Captions alone may be fetched again, for the audio.
    kept = ("audio.wav", "qwen.txt", "cohere.txt") if remote else ("source.json", "audio.wav")
    if any(os.path.exists(path(name)) for name in kept):
        raise Refusal(f"{directory} already holds a source; name an empty directory")
    info, media = {"title": os.path.basename(source)}, source
    try:
        if remote:
            write(directory, "info.json", yt_dlp(programs["yt_dlp"], "-J", "--", source).decode())
            info = json.loads(read(directory, "info.json"))
            text, timed = caption_tracks(info)
            for key in dict.fromkeys(k for k in (text, timed) if k):
                yt_dlp(
                    programs["yt_dlp"], "-q", "--load-info-json", path("info.json"), "--skip-download",
                    "--write-subs", "--write-auto-subs", "--sub-langs", key, "--sub-format", "json3",
                    "-o", template("captions.%(ext)s"), check=False,
                )  # fmt: skip
            track = lambda key: caption_words(json.loads(read(directory, f"captions.{key}.json3") or "{}"))  # noqa: E731
            words = track(text) if text else []
            if os.path.exists(path("captions.txt")):
                say(f"{path('captions.txt')} is written again from YouTube; changes made to it are lost")
            write(directory, "captions.txt", " ".join(w[0] for w in words) + "\n")
            write(directory, "timing.json", json.dumps((track(timed) if timed else []) or words))
            record(directory, info, int(info.get("duration") or 0))
            try:
                yt_dlp(
                    programs["yt_dlp"], "-q", "--load-info-json", path("info.json"),
                    "-f", "bestaudio/best", "-o", template("download.%(ext)s"),
                )  # fmt: skip
            except Refusal:
                rest = (
                    f"its captions are in {directory}, and `transcribe-audio render` can write them"
                    if words
                    else "it has no captions either"
                )
                raise Refusal(f"the audio could not be downloaded; {rest}") from None
            media = glob.glob(glob.escape(directory) + "/download.*")[0]
        done = subprocess.run([
            programs["ffmpeg"], "-v", "error", "-nostdin", "-y", "-i", os.path.abspath(media),
            "-ar", str(RATE), "-ac", "1", "-c:a", "pcm_s16le", path("audio.wav"),
        ])  # fmt: skip
        if done.returncode:
            raise Refusal("ffmpeg could not read the audio")
    finally:
        for pattern in ("download.*", "info.json", "captions.*.json3"):
            for used in glob.glob(f"{glob.escape(directory)}/{pattern}"):
                os.remove(used)
    with wave.open(path("audio.wav")) as w:
        duration = w.getnframes() // RATE
    record(directory, info, duration)
    say(f"{duration // 60} min {duration % 60} s of audio in {directory}")


# Text


def normal(word):
    word = word.lower().replace("’", "'")
    return "".join(c for c in word if c.isalnum() or c == "'").strip("'")


def expand(word):
    """The word as compared, so that spelling variants are not differences."""
    word = EXPANSIONS.get(word, word)
    for ending, full in (("n't", " not"), ("'re", " are"), ("'ve", " have"), ("'ll", " will"), ("'m", " am")):
        if word.endswith(ending):
            word = word[: -len(ending)] + full
    return word


def negations(words):
    return sum(w in NEGATIONS or w.endswith("n't") for w in words)


def matched(a, b):
    return difflib.SequenceMatcher(None, a, b, autojunk=False).get_opcodes()


def draft_text(qwen, cohere):
    """Qwen's text on one line, stutters removed, long unpunctuated runs repaired."""
    text = re.sub(r"\b((?!had\b)[^\W\d_]+)((?:,? \1\b)+)", r"\1", " ".join(qwen.split()))
    words, other = text.split(), cohere.split()
    pairs = {}
    for tag, i, k, l, _ in matched([normal(w) for w in words], [normal(w) for w in other]):
        if tag == "equal":
            pairs.update({i + n: other[l + n] for n in range(k - i)})
    start = 0
    for end in range(len(words) + 1):
        if end < len(words) and not SENTENCE_END.search(words[end]):
            continue
        if end - start > UNPUNCTUATED_WORDS:
            for n in range(start, end):
                mark = re.search(r"[.?!]$", pairs.get(n, ""))
                if mark and words[n][-1].isalnum():
                    words[n] += mark[0]
                if n > start and SENTENCE_END.search(words[n - 1]):
                    words[n] = words[n][:1].upper() + words[n][1:]
        start = end + 1
    return " ".join(words)


def tokens(text):
    """[(compared form, index of the word in text.split())], fillers dropped."""
    out = []
    for n, word in enumerate(text.split()):
        form = normal(word)
        if form and form not in FILLERS and not (out and out[-1][0] == form):
            out.append((form, n))
    return out


def differences(draft, others, terms=()):
    """Every place where a version in `others` reads differently from `draft`."""
    base = tokens(draft)
    listed = {normal(w) for term in terms for w in re.split(r"[\s.]+", term)} - {""}
    versions, spans = {}, []
    for name, text in others.items():
        other = tokens(text)
        low, high = {0: 0}, {len(base): len(other)}
        for tag, i, k, l, m in matched([t[0] for t in base], [t[0] for t in other]):
            low[k], high[i] = min(low.get(k, m), m), max(high.get(i, l), l)
            if tag == "equal":
                for n in range(k - i + 1):
                    low[i + n] = min(low.get(i + n, l + n), l + n)
                    high[i + n] = max(high.get(i + n, l + n), l + n)
            else:
                low[i], high[k] = min(low.get(i, l), l), max(high.get(k, m), m)
                spans.append((i, k))
        versions[name] = (text.split(), other, low, high)
    places = []
    for i, k in sorted(spans):
        if places and i <= places[-1][1]:
            places[-1][1] = max(places[-1][1], k)
        else:
            places.append([i, k])
    words, found = draft.split(), []
    compact = lambda forms: "".join(expand(f) for f in forms).replace(" ", "").replace("'", "")  # noqa: E731
    for i, k in places:
        here = [t[0] for t in base[i:k]]
        readings, forms = {}, {}
        for name, (raw, other, low, high) in versions.items():
            part = other[low[i] : high[k]]
            forms[name] = [t[0] for t in part]
            readings[name] = " ".join(raw[n] for _, n in part)
        differing = [n for n in versions if compact(forms[n]) != compact(here)]
        if not differing:
            continue
        flags = []
        if any(negations(forms[n]) != negations(here) for n in differing):
            flags.append("negation")
        if any(w in listed and not any(w in f for f in forms.values()) for w in here):
            flags.append("word list")
        first = base[i][1] if i < len(base) else len(words)
        last = base[k - 1][1] + 1 if k > i else first
        found.append({
            "differing": differing,
            "flags": flags,
            "words": [first, last],
            "before": " ".join(words[max(0, first - 6) : first]),
            "draft": " ".join(words[first:last]),
            "after": " ".join(words[last : last + 6]),
            "others": readings,
        })  # fmt: skip
    return found


def sources(directory):
    """(draft, {name: other version}, terms) of a directory `run` has filled."""
    qwen, cohere = read(directory, "qwen.txt"), read(directory, "cohere.txt")
    if qwen is None or cohere is None:
        return None
    captions = read(directory, "captions.txt")
    others = {"captions": captions} if captions and captions.strip() else {}
    terms = (read(directory, "terms.txt") or "").splitlines()
    return draft_text(qwen, cohere), {**others, "cohere": cohere}, terms


def compare(directory):
    ready = sources(directory)
    if ready is None:
        raise Refusal(f"{directory} has no model output; run: transcribe-audio run {directory}")
    write(directory, "draft.txt", ready[0] + "\n")
    found = differences(*ready)
    # Numbered before any is left out: the word list decides which are, and a
    # number already in a corrections file must keep its meaning when it grows.
    shown = [(n, d) for n, d in enumerate(found, 1) if d["differing"] != ["captions"] or d["flags"]]
    lines = [
        f"{len(shown)} places to settle; {len(found) - len(shown)} more differ only in the captions"
        " and are left out, so numbers skip.",
        "Each shows the draft in [brackets], then the versions that read it differently.",
    ]
    for number, d in shown:
        flags = f"  <{', '.join(d['flags'])}>" if d["flags"] else ""
        lines.append(f"\n{number}. …{d['before']} [{d['draft']}] {d['after']}…{flags}")
        lines += [f"   {name}: {d['others'][name] or '(nothing)'}" for name in d["differing"]]
    return "\n".join(lines) + "\n"


def correct(draft, corrections, others, terms):
    """Apply corrections by place number or by quoted text, all or none."""
    evidence = [*others.values(), *terms]
    allowed = {normal(w) for text in evidence for w in re.split(r"[\s.]+", text)}
    allowed |= {normal(w) for text in evidence for w in text.split()} | {"unclear", ""}
    found = differences(draft, others, terms)
    offsets = [m.start() for m in re.finditer(r"\S+", draft)] + [len(draft)]
    edits, problems = [], []
    for c in corrections:
        if "place" in c:
            label = f"place {c['place']}"
            if not 1 <= c["place"] <= len(found):
                problems.append(f"{label} does not exist; the last is {len(found)}")
                continue
            place = found[c["place"] - 1]
            if "use" in c and c["use"] not in others:
                problems.append(f"{label}: there is no version {c['use']!r}")
                continue
            replace = place["others"][c["use"]] if "use" in c else c["replace"]
            start, end = (offsets[n] for n in place["words"])
            quoted, spots = draft[start:end], [(start, end)]
            replace = f"{replace} " if replace else ""
        else:
            quoted, replace, times = c["find"], c["replace"], c.get("times", 1)
            label = repr(quoted)
            spots = [m.span() for m in re.finditer(re.escape(quoted), draft)] if quoted else []
            if len(spots) != times:
                problems.append(f"{label} is in the draft {len(spots)} times, not {times}")
        known = allowed | {normal(w) for w in quoted.split()}
        unknown = [
            w for w in replace.split()
            if normal(w) not in known and any(normal(part) not in known for part in w.split("."))
        ]  # fmt: skip
        if unknown:
            problems.append(f"{label}: {' '.join(unknown)!r} is in no version and not on the word list")
        edits += [(start, end, replace) for start, end in spots]
    edits.sort()
    for (_, end, _), (start, stop, _) in zip(edits, edits[1:]):
        if start < end:
            problems.append(f"two corrections overlap at {draft[start:stop]!r}")
    if problems:
        raise Refusal("corrections not applied:\n  " + "\n  ".join(problems))
    out, at = [], 0
    for start, end, replace in edits:
        out += [draft[at:start], replace]
        at = end
    return " ".join("".join([*out, draft[at:]]).split())


def clock(seconds):
    hours, rest = divmod(int(seconds), 3600)
    return f"{hours}:{rest // 60:02}:{rest % 60:02}" if hours else f"{rest // 60}:{rest % 60:02}"


def layout(text, timing, chapters, url):
    """Paragraphs under chapter headings, placed by the captions' times."""
    words = text.split()
    starts = [0] + [n for n in range(1, len(words)) if SENTENCE_END.search(words[n - 1])]
    nearest = lambda n: min(starts, key=lambda s: abs(s - n))  # noqa: E731
    times, breaks = {}, set()
    for tag, i, k, l, m in matched([normal(w) for w in words], [normal(t[0]) for t in timing]):
        for n in range(l, m):
            if timing[n][2]:
                breaks.add(nearest(i + (n - l if tag == "equal" else 0)))
        if tag == "equal":
            times.update({i + n: timing[l + n][1] for n in range(k - i)})
    headings = {}
    if times:
        for at, title in chapters:
            later = [n for n in times if times[n] >= at]
            if at == 0 or later:
                headings.setdefault(nearest(min(later)) if at else 0, []).append((int(at), title))
    sentence, blocks, current = set(starts), [], []
    for n, word in enumerate(words):
        if current and (n in headings or n in breaks or (n in sentence and len(current) >= PARAGRAPH_WORDS)):
            blocks.append(" ".join(current))
            current = []
        for at, title in headings.get(n, []):
            stamp = clock(at)
            if url and "youtube.com/" in url:
                stamp = f"[{stamp}]({url}&t={at}s)"
            blocks.append(f"## {stamp} {title}")
        current.append(word)
    return "\n\n".join([*blocks, " ".join(current)])


def render(directory, corrections):
    details = read(directory, "source.json")
    if details is None:
        raise Refusal(f"{directory}/source.json is missing; run transcribe-audio fetch again, into an empty directory")
    source = json.loads(details)
    ready = sources(directory)
    if ready:
        if corrections is None:
            raise Refusal("name the corrections with --corrections; an empty list is []")
        draft, others, terms = ready
        text = correct(draft, corrections, others, terms)
        against = "YouTube's captions and Cohere Transcribe 2" if "captions" in others else "Cohere Transcribe 2"
        method = [
            f"- Transcript: Qwen3-ASR-1.7B, checked by an agent against {against}, "
            f"{len(corrections)} corrections; not checked by a person",
            f"- Word list: {', '.join(terms) or 'none'}",
        ]
    else:
        if corrections:
            raise Refusal("there is no model output to correct")
        text = " ".join((read(directory, "captions.txt") or "").split())
        if not text:
            raise Refusal("no captions and no model output, so no transcript can be made")
        method = ["- Transcript: captions only, not checked"]
    day = source.get("uploaded")
    header = [f"# {source.get('title') or 'Transcript'}", ""]
    header += [f"- Source: {source['url']}"] if source.get("url") else []
    header += [f"- Channel: {source['channel']}"] if source.get("channel") else []
    header += [f"- Uploaded: {day[:4]}-{day[4:6]}-{day[6:]}"] if day else []
    header += [f"- Duration: {clock(source['duration'])}"] if source.get("duration") else []
    header += method
    timing = json.loads(read(directory, "timing.json") or "[]")
    body = layout(text, timing, source.get("chapters", []), source.get("url"))
    return "\n".join(header) + "\n\n" + body + "\n"


def main(argv=None):
    parser = argparse.ArgumentParser(prog="transcribe-audio", description=__doc__.splitlines()[0])
    for name in ("models", "llama-server", "yt-dlp", "ffmpeg"):
        parser.add_argument(f"--{name}", required=True, help=argparse.SUPPRESS)
    commands = parser.add_subparsers(dest="command", required=True)
    p = commands.add_parser("models", help="show or download the pinned speech models")
    p.add_argument("action", choices=["fetch", "status"])
    p = commands.add_parser("fetch", help="put the audio and captions of a URL or file in a directory")
    p.add_argument("source")
    p.add_argument("directory")
    p = commands.add_parser("run", help="transcribe a fetched directory with both models")
    p.add_argument("directory")
    p.add_argument("--terms", required=True, metavar="FILE", help="names to expect, one per line")
    p = commands.add_parser("compare", help="write draft.txt and list where the versions differ")
    p.add_argument("directory")
    p = commands.add_parser("render", help="apply corrections, write the markdown, delete the audio")
    p.add_argument("directory")
    p.add_argument("--corrections", metavar="FILE", help="JSON list; see the README")
    p.add_argument("--output", required=True, metavar="FILE")
    p.add_argument("--keep-audio", action="store_true")
    a = parser.parse_args(argv)
    with open(a.models, encoding="utf-8") as f:
        models = json.load(f)["models"]
    unwind_on_signals()
    try:
        if a.command == "models":
            if a.action == "fetch":
                fetch_models(models)
            else:
                print("\n".join(locate(models).values()))
        elif a.command == "fetch":
            fetch(a.source, a.directory, {"yt_dlp": a.yt_dlp, "ffmpeg": a.ffmpeg})
        elif a.command == "run":
            run(a.directory, a.terms, models, a.llama_server)
        elif a.command == "compare":
            print(compare(a.directory), end="")
        else:
            corrections = None
            if a.corrections:
                with open(a.corrections, encoding="utf-8") as f:
                    corrections = json.load(f)
            text = render(a.directory, corrections)
            with open(a.output, "w", encoding="utf-8") as f:
                f.write(text)
            audio = os.path.join(a.directory, "audio.wav")
            if not a.keep_audio and os.path.exists(audio):
                os.remove(audio)
    except Refusal as refusal:
        say(refusal)
        return refusal.status
    except KeyboardInterrupt:
        return 130
    return 0


if __name__ == "__main__":
    sys.exit(main())
