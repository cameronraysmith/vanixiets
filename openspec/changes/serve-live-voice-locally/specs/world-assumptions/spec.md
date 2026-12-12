## ADDED Requirements

### Requirement: A713 — omp sends a voice call to Codex unless a live endpoint is set, and has no setting that turns voice calls off

It is true of omp 19.4.11, independent of what this fleet builds, that `/live` with `live.endpoint` unset signals OpenAI's Codex service with the session's OpenAI sign-in even when `openai-codex` is in `disabledProviders`, that with it set `/live` signals only that server, and that `live` has no setting besides `voice`, `endpoint`, `apiKey` and `sleepPrevention`.

A requirement relying on this assumption SHALL name it.

**Evidence**: omp `6db4edd21a`, `packages/coding-agent/src/live/transport.ts` `#signal` and `settings.ts`; nothing under `src/live/` reads `disabledProviders`.

#### Scenario: omp gains an off switch or honours disabledProviders for /live

- **WHEN** an omp release adds a setting that disables `/live`, or stops signalling Codex when `openai-codex` is disabled
- **THEN** this assumption is void, and the dead loopback endpoint of the `local-live-voice` requirement `No machine sends voice calls to a third party by default` may be replaced by that setting

### Requirement: A714 — omp's live peer offers no candidates and needs the answerer to be the DTLS server for its event channel

It is true of omp 19.4.11's native live peer, independent of what this fleet builds, that it offers no ICE candidates and connects to the answer's, opens the `oai-events` data channel in-band and waits for it, and opens that channel with an aiortc 1.15.0 answerer only when the answerer is the DTLS server.

A requirement relying on this assumption SHALL name it.

**Evidence**: omp `6db4edd21a`, `crates/voice/src/live.rs`. Observed on stibnite against an answer with one 127.0.0.1 candidate: as DTLS client SCTP never established; as DTLS server the channel opened.

#### Scenario: omp's peer changes its candidates or channel setup

- **WHEN** an omp release offers loopback candidates, stops connecting to a loopback answer, or negotiates its data channel out of band
- **THEN** this assumption is void, and the `local-live-voice-interface` requirement `The bridge listens and connects on loopback only` must be re-observed against the new peer

### Requirement: A715 — llama.cpp's server holds a realtime voice conversation with LFM3-Omni-2B on its WebSocket

It is true of llama.cpp build 12977 (nixpkgs `llama-cpp` 1.1.1), independent of what this fleet builds, that it holds a client-turned voice conversation with LFM3-Omni-2B in OpenAI Realtime events on `/v1/realtime` with 24 kHz PCM16 replies, transcribes in a `transcription` session, reports function calls on `/v1/chat/completions`, serves a Unix socket named by `--host`, and downloads nothing under `--offline`.

A requirement relying on this assumption SHALL name it.

**Evidence**: llama.cpp `tools/server/README.md` §"Realtime conversation", PR #31269; measured on stibnite, first audio 77–99 ms after a commit.

#### Scenario: The realtime endpoint changes its events

- **WHEN** a llama.cpp release renames the realtime events, drops function calls in voice sessions, or stops serving the WebSocket on a Unix socket
- **THEN** this assumption is void, and the bridge's event mapping must be re-observed

### Requirement: A716 — The voice model cannot tell which turns need the person's context, and guesses when it lacks it

It is true of LFM3-Omni-2B, independent of what this fleet builds, that it answers a question about something it was never told, such as a code in the person's notes, with confidence; and that, asked to decide with `delegate` which turns need the coding agent, it misses many, both in a conversation and in a fresh routing context.

A requirement relying on this assumption SHALL name it.

**Evidence**: on stibnite with Q4_K_M weights and Tern's Carly, a question about a code from the person's own decision queue was answered as chess strategy. A routing request in a fresh context handed on 1 of 13 transcribed turns that needed the person's context, and a rewritten prompt with the last four turns 9 of 13. In a conversation with omp's live instructions, after an answered question, a coding request was not handed on in two of two runs.

#### Scenario: A voice model that knows its limits

- **WHEN** a later voice model hands on every turn it cannot answer without the person's context, measured on such a battery
- **THEN** this assumption is void, and the fixed rule of the `local-live-voice-interface` requirement `A hand-off carries the transcription of the person's whole thought` may give way to the model's own judgement

### Requirement: A717 — launchd starts a user agent on its socket's first connection

It is true of macOS's launchd on stibnite, independent of what this fleet builds, that:
- a user agent declaring `Sockets` and neither `RunAtLoad` nor `KeepAlive` has its socket bound and listened on by launchd when the agent is loaded;
- its program is started on the socket's first connection;
- the program takes the listening descriptor through `launch_activate_socket`;
- once the program exits, launchd listens again.

A requirement relying on this assumption SHALL name it.

**Evidence**: launchd.plist(5) and launch(3) on macOS.

#### Scenario: launchd stops activating on demand

- **WHEN** a macOS release drops socket activation for user agents
- **THEN** this assumption is void, and the `local-live-voice` requirement `Nothing runs between calls` loses its discharge

### Requirement: Designations for local live voice

The corpus SHALL provide one designation record for each term the `local-live-voice` requirements introduce, in addition to the records of the requirement `Grounded vocabulary for behavioral requirements`.

#### Scenario: The added designation records are read

- **WHEN** the designation records this requirement adds are read
- **THEN** they are the rows of this table

| Term | Sense | Phenomenon it denotes | Status |
|---|---|---|---|
| voice call | coding agent | a spoken conversation a person holds with their coding agent, opened with `/live` | shared |
| local voice model | — | a model that hears and speaks, running on the person's own machine | shared |
| hand-off | voice call | the voice model passing a spoken request to the coding agent session for its own model to do | shared |
| session's model | coding agent | the model the coding agent session that opened the voice call runs its turns on | shared |
| remote voice service | — | a voice model run by another party, such as OpenAI's Codex service | world-only |
| idle | voice call | no voice call open on the machine | shared |
