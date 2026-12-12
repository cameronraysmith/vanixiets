## Context

omp's `/live` (omp 19.4.11 on stibnite; source read at `6db4edd21a`):
- **Default route:** signals Codex with the session's OpenAI sign-in, unless `live.endpoint` names a server (`packages/coding-agent/src/live/transport.ts`, `#signal`).
- **Custom endpoint:** receives an SDP offer at `POST {base}/realtime/calls`, answers in the body, and names the call in `Location`. omp then opens a WebSocket at `{base}/realtime?call_id=<id>` and sends `session.update` with `instructions`, `audio.output.voice` and `delegation: {type: "client"}`.
- **Events omp reads:** only Codex's (`protocol.ts`, `parseLiveServerEvent`):

  | Event | What it carries |
  |---|---|
  | `session.started` | `session.id` |
  | `input_transcript.added` / `output_transcript.added` | `item.text` |
  | `turn.done` | `turn.role`, `turn.transcript` |
  | `delegation.created` | `item.type`, `item.target`, `item.id`, `item.content[].input_text` |
  | `error` | — |

- **Events omp sends:** `delegation.context.append` (progress with `channel: "commentary"`, the final answer without a channel), `session.context.append` and `session.close`.
- **Delegation:** omp runs a delegation as a turn of the calling session on that session's model (`controller.ts`, `#handleDelegation`).
- **No off switch:** `live.*` holds only `voice`, `endpoint`, `apiKey` and `sleepPrevention` (`settings.ts`). No setting turns `/live` off, and no hook runs a program when a call starts.

omp's native peer (`crates/voice/src/live.rs`, webrtc 0.21.1):
- binds one UDP socket per non-loopback interface;
- offers no ICE candidates;
- sends 48 kHz stereo Opus and receives Opus;
- creates the `oai-events` data channel in-band;
- waits for it to open before the call proceeds (`transport.ts`, `#connect`).

llama.cpp's server, nixpkgs `llama-cpp` 1.1.1 build 12977 at this flake's pin:
- holds a voice conversation with LFM3-Omni-2B on `/v1/realtime`, a WebSocket speaking the public OpenAI Realtime events;
- leaves turn-taking to the client: `input_audio_buffer.append`/`commit`, `response.create`;
- streams `response.output_audio.delta` (PCM16, 24 kHz) and `response.output_text.delta`;
- emits a function call as `response.function_call_arguments.done`;
- transcribes in a session of type `transcription`.

## Goals / Non-Goals

**Goals:**
- `/live` on stibnite's crs58 home answered by LFM3-Omni-2B on the Mac.
- Nothing is sent off the Mac beyond the one-time weight download.
- A request the voice hands on reaches the session's model as the person's own words.
- Nothing runs until a call starts.
- Every omp home's `/live` is held to loopback by the routing check.

**Non-Goals:**
- pyrite, magnetite or any shared server;
- any API key;
- barge-in (interrupting a reply);
- changes to any model role's routing;
- the Omnigent worker homes getting a working `/live`.

## Decisions

### D1: A Python bridge on aiortc, answering as DTLS server with one loopback candidate

- **Choice:** `pkgs/by-name/live-voice-bridge`, a Python program on aiortc 1.15.0, aiohttp and numpy from the flake's nixpkgs.
  - It replaces aioice's host-address enumeration with `["127.0.0.1"]` and sets the DTLS transport's role to `server` before answering, so the answer carries `a=setup:passive` and one host candidate, 127.0.0.1.
  - omp's peer reaches it from its interface addresses as a peer-reflexive pair; the traffic stays on the Mac.
- **Rationale:** measured on stibnite against omp's own peer loaded from `pi_natives.darwin-arm64.node`.
  - With these two settings, ICE and DTLS complete, Opus audio arrives, and the `oai-events` channel opens.
  - As DTLS client, aiortc's SCTP association never established, and omp times out waiting for the channel.
- **Proxies:** omp sends a custom endpoint's requests through `PI_PROXY_LIVE`, then `PI_PROXY`, then the standard proxy variables (`transport.ts`, `LIVE_ENDPOINT_PROXY`). None of them is set in crs58's environment on stibnite: not in the shell, not in launchd's user environment (`launchctl getenv`), and no system HTTP proxy is enabled (`scutil --proxy`). So the signalling goes straight to 127.0.0.1. A proxy set later would carry the call through itself; the home module does not set one.
- **Alternatives considered:**
  - A Go bridge on pion: robust interop, but a second toolchain and an Opus binding for one program.
  - Binding the bridge's ICE to a LAN address: a socket reachable from the network, which loopback avoids.

### D2: launchd socket activation; the bridge owns llama-server

- **Choice:** the home module declares `launchd.agents.live-voice-bridge` in the `user` domain with `Sockets.Listeners` on 127.0.0.1:9932 (stream, IPv4), no `RunAtLoad` and no `KeepAlive`.
  - The bridge takes the descriptor through `launch_activate_socket("Listeners")`.
  - On a call it starts `llama-server` as its child, on a Unix socket `<temp>/live-voice/llama.sock` in a 0700 directory. `<temp>` is `$TMPDIR`, or the account's own temporary directory from `confstr(_CS_DARWIN_USER_TEMP_DIR)` when launchd leaves `TMPDIR` unset.
  - It stops the child when no call has been open for 5 minutes, then exits. launchd starts it again on the next connection.
  - **When a call ends:** a call ends when omp's sideband closes, when its peer connection fails or closes, or when no sideband has opened 30 s after the answer. The bridge stops counting the call before any teardown step. Omp's events are handled in order by a separate task, so a handler still waiting on llama-server cannot keep the bridge from seeing the sideband close, and each teardown step is bounded to 5 s.
    - The first activation on stibnite showed why. Its bridge kept two peer connections and llama-server (2.0 GB resident) for over three hours after both of omp's sidebands had closed, and never logged its idle exit. Its sideband handler ended a call only after its read loop returned normally, and the call was dropped only after every teardown step had finished.
    - With the fix, a hand run whose sideband was dropped without `session.close`, peer still open, ended the bridge 26 s later at a 20 s idle limit, with no llama-server left. Unit tests cover a hanging teardown, a sideband dropped mid-message with and without handler cancellation, and a call that never gets a sideband; all four failed on the code before the fix.
  - **A bridge that dies first:** macOS sends a child no signal when its parent dies. Two things stop a llama-server whose bridge was killed, crashed or ran out of memory.
    - launchd kills the processes left in an agent's process group when the agent exits, unless `AbandonProcessGroup` is set (launchd.plist(5)). The module leaves it unset, and llama-server stays in the bridge's group.
    - For a bridge not run by launchd, the bridge takes an exclusive `flock` on `<temp>/live-voice/llama.lock`, writes the child's pid into it, and hands the locked descriptor to llama-server. The lock is held for as long as the bridge or its server lives. If a new bridge finds the file locked, it stops the recorded pid until the lock is free, and only then starts its own server. A pid left in an unlocked file is never signalled, so a reused pid is safe. `ps` is not needed, and it is unavailable in the build sandbox.
    - A hand run on stibnite started a real llama-server holding the lock, then called the bridge's start. The bridge sent SIGTERM to the recorded server, which exited with status 0, then took the lock and started its own.
- **Rationale:** omp has no start hook (Context). Activation by socket means nothing is resident at login.
- **Domain:** `user`, which `modules/home/core/launchd-domains.nix` asks of every agent that does not need the graphical session.
  - The bridge reads no keychain and holds no window. Its microphone and speaker are omp's.
  - llama-server's Metal backend needs no session. A build on stibnite ran the pinned `llama-server --list-devices` as `_nixbld1` under the Nix daemon, with no login session, and it listed `MTL0: Apple M5 Pro`.
  - launchd's `Sockets` key is not limited to the graphical domain: `modules/darwin/shared-reference-tree.nix` declares a socket-activated daemon in the system domain.
- **When the port is held:** home-manager's `launchd-primer` daemon bootstraps the account's `user` domain agents at boot, and activation loads it again. So launchd holds 127.0.0.1:9932 from boot, before any login, and no other process can bind it.
  - The port is free only while the agent is unloaded, for instance during an activation that replaces it. Any account on the Mac could then bind it and receive a call: the person's audio, omp's instructions and the coding agent's answers. On stibnite those accounts are `runner` (502) and `omnigent-cameron` (551), besides system accounts.
  - omp cannot authenticate the server it calls. This window is accepted. In the `gui` domain the port would be free from boot until the account's GUI login; the `user` domain narrows that to the moments the agent is unloaded. Closing it needs an authenticated endpoint, which omp lacks.
  - The reverse, another account calling the bridge, costs only a model start: the bridge serves the call with the same model and hands delegations to whichever omp session made the call.
- **Environment:** the agent sets `HOME`, so the weights cache `~/.cache/voice-local` never rests on the password-entry fallback of a process started at boot.
- **Alternatives considered:**
  - `RunAtLoad`: always resident.
  - A wrapper around `omp`: omp is started by Tern and others, so a wrapper would miss calls.

### D3: llama-server's arguments

- **Choice:**

  ```
  -m <cache>/LFM3-Omni-2B-Q4_K_M.gguf --mmproj <cache>/mmproj-LFM3-Omni-2B-Q8_0.gguf
  --offline --no-webui --reasoning off -np 3 -c 24576 --host <socket>
  ```

  - Slot 1 holds the conversation, slot 2 the transcription session, slot 3 the relay (D4), at 8192 tokens each.
  - The package carries the `llama-cpp` store path, so the program run is pinned.
- **Rationale:** `--offline` stops any download. Three slots let transcription and the relay run beside the conversation.
- **Memory:** after one call on stibnite with three slots (`-np 3 -c 24576`, build 12977, Q4_K_M with mmproj Q8_0), `footprint` reported llama-server's `phys_footprint` at 1250 MB, with a peak of 1318 MB. Its resident size was 2.31 GiB, which includes the memory-mapped weights. The call held a handed-on turn and a spoken final answer.
- **Unix socket:** the pinned build accepts one. `llama-server --help` of `/nix/store/vwmy721s4am1cn5mczsr3p69k5724za6-llama-cpp-1.1.1` reads: "`--host HOST` IP addresses to listen on, comma-separated, or UNIX socket paths ending in .sock".

### D4: The voice greets; the session's model answers; the relay reads its answers

- **Choice:**
  - The conversation session gets the instructions from omp's `session.update`, followed by the bridge's own lines: every question goes to the backend and its answers are read aloud elsewhere, the voice only greets and answers greetings, thanks and goodbyes, and it never answers about the person's work. It also gets `output_modalities: ["audio","text"]`, and no tools.
  - Only the transcription session hears the person's audio. The conversation session receives text: the words of a social thought, and nothing about hand-offs. So the voice cannot answer a question it was never given.
  - A fixed rule in the bridge, `stays_with_voice`, decides each dispatched thought (D5). The voice answers it only when, lower-cased and with punctuation, the assistant's names and spoken filler removed, it equals one whole phrase from a short list of greetings, thanks, goodbyes, acknowledgements and call checks. It compares whole phrases rather than words, so a request built from the same words, "can you test this" or "can you see it", is not social. Every other thought is handed on with its transcription, and the voice is told nothing.
    - That includes every question, general knowledge too, and yes, no and sure, which answer the coding agent.
  - A dispatch with no words makes the voice ask the person to say it again.
  - **The relay:** omp's final answer never enters the conversation session. Each answer is read aloud from a new llama-server session with no history, whose only input is an instruction to say the text word for word and nothing else, then the text. Before it is read, omp's `"Agent Final Message":` label, fenced code and markdown marks are removed; an answer over 80 words is read up to the last whole sentence within 80 words, followed by "The rest is in the session." Both speak through one track, so they take turns: an answer is read only once the voice has finished its own reply, and a dispatch that would make the voice reply waits until an answer being read has been read and played. Answers are read one at a time.
  - **A reading is heard, not shown again:** omp shows the transcript of every reply the endpoint sends as an assistant message of its own (`#presentAssistantTranscript` in `modes/controllers/live-command-controller.ts`), beside the session's own answer. Read word for word, that transcript repeated the answer in the chat, so a relay reading sends omp its audio and no transcript; "On it." is heard but not shown. omp's call state uses the output audio level and the active hand-off, not transcripts (`#refreshAudioPhase` in `live/controller.ts`). The voice's own replies to greetings keep their transcript.
  - **"On it.":** when a hand-off has had no final answer for `ackAfterMs` (default 7000), the relay reads "On it." once; an answer to that hand-off, matched by omp's `delegation_item_id`, cancels it. It is said at most once per wait: after one "On it.", later hand-offs stay silent until a final answer arrives. On stibnite three hand-offs made inside one agent run each got their own "On it.", three in 14 s.
  - omp 19.5.1 sends one final answer per agent run, tagged with the newest hand-off (`#appendFinalResponse` in `packages/coding-agent/src/live/controller.ts`), so hand-offs made while a run is under way join that run and only its last answer is read aloud. The bridge cannot read answers omp does not send.
- **Rationale:** the voice model knows nothing about the person. omp sends it no conversation or work context: nothing in omp 19.4.11's `packages/coding-agent/src/` calls `buildSessionContextAppend`. Asked about a code from the person's own decision queue, it answered with confidence about chess. So the voice may answer only what needs no knowledge at all.
  - Leaving the decision to the voice model failed. With the `delegate` tool in the conversation session, it stopped calling it once the session held an answered turn, and asked for the repository URL instead (stibnite, omp's live instructions, q1 then q3).
  - A separate routing request in a fresh context failed too. Against 19 transcribed turns on stibnite, 13 of them needing the person's context, the routing prompt of the first build handed on 1 of the 13. A rewritten prompt naming the battery's own codes, with the last four turns added, handed on 9. Another rewrite handed on 13 of 18 such turns in a battery of 27. Prompts classifying into two words under a grammar did worse. Each was measured with the pinned build and weights.
  - The rule fails safe: a social turn it misses is handed on, which costs the coding agent one short answer, and never reaches the voice as a question.
  - With the rule alone, the voice still heard each question's audio and sometimes answered it after being told the turn was handed on: "Paris", and a self-introduction for the question about a work code. Once the voice received only text, it said only "On it." to each.
  - The final answer read inside the conversation session drew the voice's own additions: after the session's model had answered, it said it could not reach external tools or databases, and that it was only processing the text it was given. A session holding nothing but the text and the instruction to read it has no conversation to answer from. In hand runs its spoken transcript matched the text each time; if it ever adds words, the fallback is the system's own speech synthesis, exact but in a different voice.
  - "On it." on every hand-off was said even when the answer followed at once, and twice when a sentence was split; now it is said only when the wait is long enough to need it.
- **What this reverses:** the change first promised that the voice answers short general questions itself, within a tenth of a second. It no longer does. The local model now only hears, transcribes, greets and reads answers aloud.
- **Cost:** every thought except a social one is a full turn of the session's model. That turn has its tokens, its provider's price, and its latency of seconds rather than the voice's tenth of a second, and its prompt goes wherever that model runs, as a typed prompt would.

### D5: Turn detection, whole thoughts and half-duplex audio

- **Choice:**
  - omp's Opus is decoded and resampled to 16 kHz mono PCM16.
  - An energy detector opens a segment above a threshold and closes it after 600 ms below it; the bridge commits each segment to the transcription session at once, so long speech is transcribed as it goes.
  - Nothing is decided per segment. The segments since the last dispatch are one thought, joined in order. The thought is dispatched once there has been no speech for `dispatchPauseMs` (default 4000) after its last segment; speech resumed sooner cancels the dispatch and joins the thought. A dispatch then waits until every segment is transcribed, bounded at 15 s only against a stalled transcription; on stibnite a long final segment took more than 3 s to transcribe after the pause, and a 3 s wait sent the thought in two hand-offs. Speech resumed during that wait no longer cancels it and begins the next thought, because cancelling a send under way could lose or repeat a hand-off. A transcription arriving after the bound starts a dispatch of its own.
  - The transcription wait runs after the dispatch is no longer cancellable, so a clause added while a long segment is still being transcribed, now for up to 15 s rather than 3 s, becomes the next thought and a second hand-off. If that is heard in use, the dispatch stays cancellable until the wait ends and stops being cancellable only just before it is sent.
  - A dispatch with segments but no words asks the person to say it again, so a cough alone is answered so, four seconds later.
  - With `sendPhrase` set, a pause dispatches only a social thought; any other thought waits until a segment ends with the phrase, which is dropped, and is then dispatched at once.
  - Microphone audio is dropped while reply audio is queued or playing, and for 300 ms after.
  - Reply audio (24 kHz) is resampled to 48 kHz and paced as 20 ms frames on the outgoing track.
- **Rationale:** at 600 ms the person's sentences were split and each part handed on alone, "Model." among them. A pause of three to five seconds was asked for, accepting slower hand-offs; 4000 ms is the default, and `services.live-voice-bridge.dispatchPauseMs` sets it. Every hand-off and every greeting reply therefore starts about four seconds after the person stops.
  - Barge-in without echo cancellation would make the model answer its own voice.
- **A spoken trigger, not mute:** omp 19.4.11 toggles mute with Space during `/live` (`ui/apps/live-visualizer/live-visualizer.tsx`) and through RPC `live_mute`, but tells a custom endpoint nothing: `live/transport.ts` mutes only the peer, and the native sender keeps sending a frame of zeros on every tick (`crates/voice/src/live.rs`). In a hand run, a muted peer arrived at the bridge as 50 frames a second with peak amplitude 1, the same as an unmuted peer with nothing to send; noise at about −60 dBFS peaked near 50. Mute is therefore indistinguishable from a silent microphone, and the bridge does not treat it as "send". `sendPhrase` is the deterministic trigger instead, off by default.
- **Alternatives considered:** Silero VAD through onnxruntime: better detection, but a second model in the closure. A hold word extending the pause: it shares the send phrase's transcription risk and still leaves a timeout.

### D6: Event mapping

| From | Event | Becomes |
|---|---|---|
| llama | `session.updated` (conversation) | `session.started {session.id: <call id>}` |
| llama | `response.output_text.delta` | `output_transcript.added {item.text: delta}` |
| llama | `response.done` (text present) | `turn.done {turn: {role: assistant, transcript}}` |
| llama | transcription `conversation.item.input_audio_transcription.completed` | `input_transcript.added` with the segment's words, which join the thought (D5) |
| bridge | a thought that is not only social, when it is dispatched (D5) | `turn.done {role: user}` with the joined thought, then `delegation.created {item: {type: delegation, target: client, id: del_<call>_<n>, content: [{input_text: <the joined transcription>}]}}`; the voice is told nothing |
| bridge | a social thought, when it is dispatched | `turn.done {role: user}`, then `conversation.item.create` user `input_text` with its words and `response.create` on the conversation session |
| bridge | a dispatch with no words | a user message asking the voice to have the person repeat, and `response.create` |
| bridge | a hand-off with no final answer after `ackAfterMs`, when no "On it." has been said since the last final answer | the relay reads "On it." |
| omp | `delegation.context.append` without channel | joined (below), then read aloud by the relay (D4), never put into the conversation session; the reading's audio goes to the call, its transcript nowhere |
| omp | `delegation.context.append` with `channel: "commentary"` | dropped |
| omp | `session.context.append` | `conversation.item.create` user `input_text` |
| omp | `session.close` | close the sessions and the peer |
| llama | `error` | `error {message}` |

- omp sends a final answer in chunks of at most 500 bytes with no end marker. The bridge joins chunks that arrive within 300 ms of each other.
- **Observed end to end:** hand runs on stibnite drove omp 19.4.11's own native peer, loaded from `pi_natives.darwin-arm64.node`, against the bridge with synthetic speech, at the defaults (4000 ms, 7000 ms):
  - a request spoken in two parts, 1.5 s apart, was handed on once, joined, 4.0 s after the last of its audio was sent;
  - with no answer, the relay said "On it." 7.1 s after the hand-off; with an answer 2.5 s after the hand-off, it said nothing but the answer;
  - each answer was read back word for word: the spoken transcript matched the text; a 132-word answer was read up to its third sentence, 66 words, then "The rest is in the session.";
  - with `--send-phrase "send it"`, a 9 s pause handed on nothing, and "and run its test suite. Send it." handed the whole thought on 0.6 s later, without the phrase;
  - a greeting was answered by the voice in each mode.

### D7: Weights

- **Choice:** `pkgs/by-name/live-voice-bridge/weights.json` lists each file's Hugging Face URL, size and sha256, the sha256 being the LFS oid. The bridge reads it from the store.
  - At start the bridge verifies `~/.cache/voice-local/<file>` and fetches a missing or mismatching file to `.part`, checks it, and renames it.
  - No derivation fetches or contains the weights, so no evaluation, build or check downloads them.
- **Disk:** 1,606,472,608 bytes (Q4_K_M 1,099,630,080; projector Q8_0 506,842,528).
- **First call:** the first call fetches 1.6 GB from huggingface.co, a request leaving the Mac at a time the person does not choose. This is accepted. The bridge reports the download in the call rather than leaving a silent wait of minutes.
  - While the weights are absent or being fetched, the bridge answers `POST /realtime/calls` with status 503 and a body such as "downloading the voice model: 0.4 of 1.6 GB". omp shows the person its signalling failure with that body, and the download continues in the bridge; the person calls again once it is done.
  - An `error` event would not serve here, because omp ends the call on any `error`.

### D8: Every omp home declares a loopback `live.endpoint`

- **Choice:** `modules/home/ai/omp/default.nix` sets `live.endpoint = lib.mkDefault "http://127.0.0.1:0/v1"`. The `live-voice` module sets it to `http://127.0.0.1:9932/v1` and `live.voice = "female"`.
- **Rationale:** an unset endpoint routes to OpenAI wherever a sign-in exists. omp has no off switch. Port 0 cannot be listened on, so the call fails at connect on every home without the module, the Omnigent workers included.
  - The person sees omp's signalling failure carrying Bun's `EADDRNOTAVAIL` ("Was there a typo in the url or port?"), observed with Bun 1.4.5's `fetch` to `http://127.0.0.1:0/v1/realtime/calls`.
- **What the declaration does not cover:** `live.endpoint` is an ordinary setting. A repository's `.omp/config.yml` above the global layer can set it to `""`, which sends `/live` to Codex, or to any URL. The routing judgement reads only the home's declaration, the same limit the role routing has.
  - On the Codex route, the live transport resolves the `openai-codex` credential itself (`transport.ts`, `#signal` through `withOAuthAccess`). Nothing under `packages/coding-agent/src/live/` or in `pi-ai`'s `withOAuthAccess` consults `disabledProviders`, so disabling the provider does not stop it.
  - The remaining control is therefore that no Codex sign-in exists on the host. Stibnite's crs58 home has none since `/logout openai-codex`. Whether the Omnigent worker accounts hold one is outside this change, but bears on `/live` there too.
- **Alternatives considered:** a dead port such as 9. On a multi-user host another account could listen there, and on macOS an unprivileged one can.

### D9: The routing judgement covers `live.endpoint`

- **Choice:** `modules/lib/provider-terms.nix` gains `loopback = { class = "local"; hosts = [ "127.0.0.1" "[::1]" ]; … }`, with no `acceptedUses`. The entry is a place a URL may point, not a provider: its comment says no model selector may name it, which the fifth problem below enforces.
- **New problems:**

  | Condition | Problem |
  |---|---|
  | `live.endpoint` unset | `live.endpoint: unset, so /live signals Codex` |
  | Scheme other than `http` | `live.endpoint: <url> is not http` |
  | Host not in a `local` entry's `hosts` | `live.endpoint: <url> is on <host>, which no local entry lists` |
  | `live.apiKey` declared | `live.apiKey: …` |
  | A model selector on a provider of class `local` | `… is on <provider>, which is classed local and serves only live.endpoint` |

- **Unchanged:** `local` is not in `mustBeDisabled`, and no existing class, list or exception changes. The `live` settings sit outside roles and lists, so no existing mutant's count changes.
- **Check fixtures:** `modules/checks/omp-model-routing.nix` adds `live.endpoint = "http://127.0.0.1:0/v1"` to both fixtures.
- **New mutants:**
  - endpoint unset;
  - `https://api.openai.com/v1`;
  - a mesh address `http://[fddb:4344:343b:14b9::1]:9932/v1`;
  - `http://localhost.example.com:9932/v1`;
  - `live.apiKey` set;
  - a role on `loopback/x`;
  - the worker fixture with a remote endpoint.

### D10: Attachment

- **Choice:** `modules/lib/host-users.nix` adds `homeModules.live-voice` to `stibnite.users.crs58.extraImports`. This is the route `modules/README.md` names for a one-home addition.
- **Scope:** the agent is a user agent in crs58's own launchd domain, binding loopback. Nothing system-level changes on the Mac, so no darwin clone test is needed.

### D11: Tests and checks

- **`passthru.tests.unit`:** Python `unittest`, no model, under a minute in the sandbox.
  - event mapping for each row of D6;
  - a thought's segments are handed on once, joined, with the transcription, and a social thought is answered by the voice;
  - speech resumed within the pause joins the thought; a transcription later than the wait is still handed on; "On it." follows only a hand-off left unanswered, and an answer to one hand-off leaves another's "On it." in place;
  - a final append is read aloud by the relay only, without omp's label or markup, and cut at a sentence when long; a reading sends omp its audio and no transcript; the relay waits for the voice's own reply to finish, and the voice's reply waits for an answer being read;
  - with a send phrase, a pause hands nothing on and the phrase hands the whole thought on without itself;
  - an aiortc offer answered by the bridge carries `a=setup:passive` and only the 127.0.0.1 candidate;
  - refusal to start with a listening address other than loopback, or a llama address other than a Unix socket.
- **Mutants:** in the package's style (`secret-rotation-report`), each must make its named test fail:
  - question kept by the voice;
  - each segment handed on by itself;
  - resumed speech ignored by the pending dispatch;
  - "On it." said after the answer came;
  - "On it." said for every hand-off of one wait;
  - "On it." never said again after an answer;
  - the answer put into the conversation session;
  - the relay read over the voice's own reply;
  - a reading sent to omp as a transcript as well;
  - a dispatch that stops waiting for a slow transcription after 3 s;
  - the voice's reply started over an answer being read;
  - social turns matched word by word instead of as whole phrases;
  - active DTLS role;
  - interface host addresses;
  - commentary spoken.
- **Size-class entries:**

  | Check | Systems | Class |
  |---|---|---|
  | `package-live-voice-bridge` | x86_64-linux, aarch64-darwin | medium, `measured = false` |
  | `package-live-voice-bridge-test-unit` | x86_64-linux, aarch64-darwin | medium, `measured = false` |
- **Targeted evaluation:** the change moves every omp home (D8), so three homes are evaluated, each with no assertion failure and the expected endpoint:
  - stibnite's crs58 home: `http://127.0.0.1:9932/v1`;
  - the magnetite Omnigent worker home: `http://127.0.0.1:0/v1`;
  - one sandbox home: `http://127.0.0.1:0/v1`.

  No fleet-wide comparison is made.

## Risks / Trade-offs

- [Risk] aiortc's private `_role` and aioice's `get_host_addresses` change in a bump → Mitigation: the unit test asserts the answer's setup and candidates, so the package test fails before a host gets the bump.
- [Risk] The voice model delegates small talk or misses a request → Mitigation: the request reaches omp in the person's words. The person sees each delegation in the session as a message and can redirect it.
- [Risk] A model reply bleeds into the microphone → Mitigation: half-duplex (D5).
- [Risk] The person is mid-sentence during the 600 ms silence window → Mitigation: the window is a constant in the bridge, tuned after first use.
- [Trade-off] The first call after idle waits about 4 s for the model to load. Accepted, so that nothing stays resident.
- [Trade-off] The first start downloads 1.6 GB from huggingface.co. Accepted. It happens once, and the files are checked against committed hashes.

## Migration Plan

1. Merge. Nixbot builds the package and its test on both gated systems, plus `omp-model-routing` on x86_64-linux.
2. Stibnite: the person activates the home (`just activate` or the usual route). The agent is loaded, and nothing runs.
3. The first `/live` starts the bridge. It fetches or reuses the weights (the existing `~/.cache/voice-local` files match the pinned hashes) and starts llama-server; the call opens about 5 s later.
4. Other homes get the port-0 endpoint at their next activation.
5. Rollback: remove `homeModules.live-voice` from stibnite's `extraImports`. `/live` then fails to connect, as on every other home.

## Open Questions

- Whether omp's host path cancels echo. If it does, barge-in is a later change.
- The silence window and threshold for a real voice, tuned at the person's first use.
