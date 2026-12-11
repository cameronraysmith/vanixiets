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
  --offline --no-webui --reasoning off -np 2 -c 16384 --host <socket>
  ```

  - Slot 1 holds the conversation, slot 2 the transcription session.
  - The package carries the `llama-cpp` store path, so the program run is pinned.
- **Rationale:** `--offline` stops any download. Two slots let transcription run beside the conversation, at 8192 tokens each.
- **Memory:** after one call on stibnite with three slots (`-np 3 -c 24576`, build 12977, Q4_K_M with mmproj Q8_0), `footprint` reported llama-server's `phys_footprint` at 1250 MB, with a peak of 1318 MB. Its resident size was 2.31 GiB, which includes the memory-mapped weights. The call held a handed-on turn and a spoken final answer. Two slots need at most that.
- **Unix socket:** the pinned build accepts one. `llama-server --help` of `/nix/store/vwmy721s4am1cn5mczsr3p69k5724za6-llama-cpp-1.1.1` reads: "`--host HOST` IP addresses to listen on, comma-separated, or UNIX socket paths ending in .sock".

### D4: One call is two llama-server sessions; only social turns stay with the voice

- **Choice:**
  - The conversation session gets the instructions from omp's `session.update`, followed by the bridge's own lines: every question is handed on outside the conversation, the voice never answers about the person's work from its own knowledge, and it never asks for files or paths. It also gets `output_modalities: ["audio","text"]`, and no tools.
  - Only the transcription session hears the person's audio. The conversation session receives text: the words of a social turn, or a note that the turn was handed on. So the voice cannot answer a question it was never given.
  - A fixed rule in the bridge, `stays_with_voice`, decides each transcribed turn. The voice answers a turn only when, lower-cased and with punctuation, the assistant's names and spoken filler removed, it equals one whole phrase from a short list of greetings, thanks, goodbyes, acknowledgements and call checks. It compares whole phrases rather than words, so a request built from the same words, "can you test this" or "can you see it", is not social. Every other turn is handed on with its transcription, and the voice is told, in a user message, to say exactly "On it."
    - That includes every question, general knowledge too, and yes, no and sure, which answer the coding agent.
  - A turn with no words, or no transcription within 3 s, makes the voice ask the person to say it again.
- **Rationale:** the voice model knows nothing about the person. omp sends it no conversation or work context: nothing in omp 19.4.11's `packages/coding-agent/src/` calls `buildSessionContextAppend`. Asked about a code from the person's own decision queue, it answered with confidence about chess. So the voice may answer only what needs no knowledge at all.
  - Leaving the decision to the voice model failed. With the `delegate` tool in the conversation session, it stopped calling it once the session held an answered turn, and asked for the repository URL instead (stibnite, omp's live instructions, q1 then q3).
  - A separate routing request in a fresh context failed too. Against 19 transcribed turns on stibnite, 13 of them needing the person's context, the routing prompt of the first build handed on 1 of the 13. A rewritten prompt naming the battery's own codes, with the last four turns added, handed on 9. Another rewrite handed on 13 of 18 such turns in a battery of 27. Prompts classifying into two words under a grammar did worse. Each was measured with the pinned build and weights.
  - The rule fails safe: a social turn it misses is handed on, which costs the coding agent one short answer, and never reaches the voice as a question.
  - With the rule alone, the voice still heard each question's audio and sometimes answered it after being told the turn was handed on: "Paris", and a self-introduction for the question about a work code. Once the voice received only text, three hand runs against omp's peer handed on that question, "What is the capital of France?" and the refactor request each time, and the voice said only "On it." to each; the greeting was answered.
- **What this reverses:** the change first promised that the voice answers short general questions itself, within a tenth of a second. It no longer does. The local model now only hears, transcribes, greets and speaks.
- **Cost:** every turn except a social one is a full turn of the session's model. That turn has its tokens, its provider's price, and its latency of seconds rather than the voice's tenth of a second, and its prompt goes wherever that model runs, as a typed prompt would.

### D5: Turn detection and half-duplex audio

- **Choice:**
  - omp's Opus is decoded and resampled to 16 kHz mono PCM16.
  - An energy detector opens a turn above a threshold and closes it after 600 ms below it; the bridge then commits the turn to the transcription session, and asks the voice for a reply once the turn is decided (D4).
  - Microphone audio is dropped while reply audio is queued or playing, and for 300 ms after.
  - Reply audio (24 kHz) is resampled to 48 kHz and paced as 20 ms frames on the outgoing track.
- **Rationale:** barge-in without echo cancellation would make the model answer its own voice.
- **Alternatives considered:** Silero VAD through onnxruntime: better detection, but a second model in the closure.

### D6: Event mapping

| From | Event | Becomes |
|---|---|---|
| llama | `session.updated` (conversation) | `session.started {session.id: <call id>}` |
| llama | `response.output_text.delta` | `output_transcript.added {item.text: delta}` |
| llama | `response.done` (text present) | `turn.done {turn: {role: assistant, transcript}}` |
| llama | transcription `conversation.item.input_audio_transcription.completed` | `input_transcript.added` then `turn.done {role: user}`, then the turn is decided by `stays_with_voice` (D4) |
| bridge | any turn that is not only social | `delegation.created {item: {type: delegation, target: client, id: del_<call>_<turn>, content: [{input_text: <the turn's transcription>}]}}`, then a user message telling the voice it is handed on, and `response.create` |
| bridge | a social turn | `conversation.item.create` user `input_text` with the turn's words, then `response.create` |
| bridge | no words, or none within 3 s | a user message asking the voice to have the person repeat, and `response.create` |
| omp | `delegation.context.append` without channel | `conversation.item.create` user `input_text` with omp's text as sent (it begins `"Agent Final Message":`, which omp's live instructions explain), then `response.create` |
| omp | `delegation.context.append` with `channel: "commentary"` | dropped |
| omp | `session.context.append` | `conversation.item.create` user `input_text` |
| omp | `session.close` | close both sessions and the peer |
| llama | `error` | `error {message}` |

- omp sends a final answer in chunks of at most 500 bytes with no end marker. The bridge joins chunks that arrive within 300 ms of each other.
- **Observed end to end:** hand runs on stibnite drove omp 19.4.11's own native peer, loaded from `pi_natives.darwin-arm64.node`, against the bridge with synthetic speech. They showed:
  - with the earlier routing request, a factual question answered by the voice, its first text 520–720 ms after the end of speech;
  - the coding request handed on 914 ms after the end of speech, carrying "Please refactor the payment module in my repository and run its test suite.";
  - the voice saying "I'm on it.";
  - a final answer appended by the test spoken back 1.46 s later.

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
  - a question yields `delegation.created` with the transcription, and a social turn is answered by the voice;
  - a final append yields a spoken answer;
  - an aiortc offer answered by the bridge carries `a=setup:passive` and only the 127.0.0.1 candidate;
  - refusal to start with a listening address other than loopback, or a llama address other than a Unix socket.
- **Mutants:** in the package's style (`secret-rotation-report`), each must make its named test fail:
  - question kept by the voice;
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
