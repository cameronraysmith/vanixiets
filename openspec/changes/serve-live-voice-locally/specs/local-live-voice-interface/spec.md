## ADDED Requirements

### Requirement: Trust boundary of the local live-voice interface

These properties SHALL be read as guaranteeing only what the repository evaluates and builds, what the bridge does and what the home module declares.

**Trust boundary**: not what omp, its peer or llama-server do beyond A713–A715, not that pinned weights are what Liquid AI meant to publish, not that no other program on the Mac reads the account's loopback traffic or cache, and not that speech is transcribed as the person meant it.

#### Scenario: A guarantee is claimed end to end

- **WHEN** a document states that every voice request reaches the session's model, or that no program on the Mac can hear a call
- **THEN** it contradicts this boundary and is corrected

### Requirement: The bridge listens and connects on loopback only

`live-voice-bridge` SHALL:
- accept omp's signalling only on a listening socket bound to 127.0.0.1;
- answer each SDP offer with `a=setup:passive` and exactly one ICE candidate, a host candidate on 127.0.0.1;
- reach llama-server only through a Unix socket;
- refuse to start when given a listening address other than 127.0.0.1 or `[::1]`, or a llama-server address that is not a Unix socket path.

#### Scenario: An offer is answered

- **WHEN** the bridge answers an aiortc offer in its unit test
- **THEN** the answer's only candidate is `127.0.0.1` with `typ host`, and every media section carries `a=setup:passive`
- Witness: `checks.<system>.package-live-voice-bridge-test-unit`

#### Scenario: A non-loopback address is given

- **WHEN** the bridge is started with `--listen 0.0.0.0:9932` or `--llama http://127.0.0.1:9931`
- **THEN** it exits non-zero before binding or connecting

### Requirement: The bridge reports the call's turns to omp

The bridge SHALL send omp `session.started` once the conversation session is configured, `output_transcript.added` for each text delta of a reply, `turn.done` with role `assistant` when a reply is done, `input_transcript.added` when a segment is transcribed, `turn.done` with role `user` when a thought is dispatched, and `error` for an upstream error.

#### Scenario: A transcribed segment

- **WHEN** the transcription session completes "what is the capital of France"
- **THEN** omp receives `input_transcript.added` carrying that text at once, and `turn.done` with role `user` when the thought is dispatched
- Witness: `checks.<system>.package-live-voice-bridge-test-unit`

#### Scenario: A reply streams

- **WHEN** llama-server sends `response.output_text.delta` "Paris" and then `response.done`
- **THEN** omp receives `output_transcript.added` with text "Paris" and then `turn.done` with role `assistant` and transcript "Paris"
- Witness: `checks.<system>.package-live-voice-bridge-test-unit`

### Requirement: The bridge passes omp's context and close to llama-server

The bridge SHALL forward omp's `session.context.append` text as a user message, drop `delegation.context.append` messages whose channel is `commentary`, and close both upstream sessions on `session.close`.

#### Scenario: Commentary arrives

- **WHEN** omp appends delegation context with channel `commentary`
- **THEN** nothing is sent to the conversation session
- Witness: `checks.<system>.package-live-voice-bridge-test-unit`, with a mutant that speaks commentary failing it

### Requirement: A hand-off carries the transcription of the person's whole thought

Each segment of speech SHALL be transcribed when it ends and SHALL join the thought being heard. A thought SHALL be decided once, when it is dispatched after `dispatchPauseMs` with no speech. A thought that, normalised, equals one whole social phrase from the bridge's list SHALL be answered by the voice. Every other thought SHALL be handed on: `delegation.created` with type `delegation`, target `client`, an id naming the call, and one `input_text` holding the joined transcription.

#### Scenario: A thought spoken in two parts

- **WHEN** "refactor the payment module" and "and run its tests" are transcribed with less than `dispatchPauseMs` of quiet between them
- **THEN** one `delegation.created` carries "refactor the payment module and run its tests"
- Witness: `checks.<system>.package-live-voice-bridge-test-unit`, with mutants that hand each segment on and that ignore resumed speech failing it

#### Scenario: A question about the person's work

- **WHEN** the person's thought is "What's X42?"
- **THEN** `delegation.created` carries "What's X42?", and the voice does not answer it
- Witness: `checks.<system>.package-live-voice-bridge-test-unit`, with a mutant that keeps every thought with the voice failing it

#### Scenario: A greeting

- **WHEN** the person's thought is "Hey Carly, how are you?"
- **THEN** the voice answers it and nothing is handed on

### Requirement: A send phrase holds a thought until it is said

With `sendPhrase` set, a pause SHALL dispatch only a social thought. Any other thought SHALL wait until a transcribed segment ends with the phrase, which SHALL be dropped from the thought, and SHALL then be dispatched at once.

#### Scenario: A send phrase is set

- **WHEN** `sendPhrase` is "send it" and the person pauses after "refactor the payment module", then says "and run its tests. Send it."
- **THEN** nothing is handed on during the pause, and then one `delegation.created` carries "refactor the payment module and run its tests."
- Witness: `checks.<system>.package-live-voice-bridge-test-unit`

### Requirement: The voice hears only words

Only the transcription session SHALL receive the person's audio. The conversation session SHALL receive a social thought's words as text, and nothing about other thoughts. A dispatch with no transcribed words SHALL make the voice ask the person to repeat it.

#### Scenario: A segment ends

- **WHEN** the bridge detects the end of a segment of speech
- **THEN** it commits audio to the transcription session only
- Witness: `checks.<system>.package-live-voice-bridge-test-unit`

### Requirement: The delegation's final answer is read aloud as written

When omp appends a delegation's final answer without a channel, the bridge SHALL NOT give it to the conversation session. It SHALL read it aloud from a new llama-server session whose only input is the instruction to say the text word for word and the text, after removing omp's `"Agent Final Message":` label and markdown, and cutting an answer over 80 words at a sentence with "The rest is in the session."

#### Scenario: The final answer arrives in chunks

- **WHEN** omp appends "Done: 3 tests " and then "pass." to a delegation
- **THEN** the relay is given "Done: 3 tests pass." and the conversation session receives nothing
- Witness: `checks.<system>.package-live-voice-bridge-test-unit`, with a mutant that puts the answer into the conversation session failing it

### Requirement: "On it." only while an answer is late

The bridge SHALL say nothing when it hands a thought on. When `ackAfterMs` passes with no final answer to that hand-off, the relay SHALL read "On it." once.

#### Scenario: The answer comes first

- **WHEN** a final answer arrives before `ackAfterMs`
- **THEN** "On it." is not said
- Witness: `checks.<system>.package-live-voice-bridge-test-unit`, with a mutant that says it anyway failing it

### Requirement: The voice server runs offline on a Unix socket

The bridge SHALL start llama-server from the `llama-cpp` package of the flake's nixpkgs with `--offline`, `--no-webui`, `--reasoning off` and `--host` set to a socket path inside a directory only the account can read, and with the model files from `~/.cache/voice-local`.

#### Scenario: The command line is built

- **WHEN** the bridge builds llama-server's argument list in its unit test
- **THEN** it holds `--offline`, `--no-webui`, `--reasoning off`, and a `--host` ending in `.sock`

### Requirement: The weights are pinned and fetched outside the store

`pkgs/by-name/live-voice-bridge/weights.json` SHALL list, for each model file, its download URL, size and sha256, and no derivation of this repository SHALL fetch or contain those files.
The bridge SHALL use a file in `~/.cache/voice-local` only if its sha256 matches, and SHALL fetch a missing or mismatching file to a temporary name, check it, and only then rename it into place.

#### Scenario: A cached file is corrupt

- **WHEN** `~/.cache/voice-local/LFM3-Omni-2B-Q4_K_M.gguf` does not match its pinned sha256 at bridge start
- **THEN** the bridge fetches it again and starts llama-server only once the fetched file matches

### Requirement: The bridge starts on a connection and exits when idle

The `live-voice` home module SHALL declare a launchd user agent in the `user` domain whose only socket listens on 127.0.0.1:9932, with neither `RunAtLoad` nor `KeepAlive`.
The bridge SHALL stop llama-server and exit once no call has been open for five minutes. A call SHALL count as open only until its sideband closes, its peer connection fails or closes, or 30 s pass after the answer without a sideband, whatever its teardown does.

#### Scenario: The agent is evaluated

- **WHEN** stibnite's system and crs58's home are evaluated
- **THEN** `launchd.agents.live-voice-bridge` has `domain` `user`, and its config has `Sockets.Listeners` with `SockNodeName` `127.0.0.1` and `SockServiceName` `9932`, and neither `RunAtLoad` nor `KeepAlive` is true
- Witness: `checks.aarch64-darwin.darwin-stibnite`

#### Scenario: omp's side of a call goes away

- **WHEN** omp's sideband closes while the bridge is still handling one of its events, or a call's teardown never finishes
- **THEN** the call no longer counts as open, and the bridge exits after the idle period
- Witness: `checks.<system>.package-live-voice-bridge-test-unit`, with mutants that end the call only after teardown, or never close a call without a sideband, failing it

### Requirement: A llama-server left by an earlier bridge is stopped

Before starting llama-server, the bridge SHALL stop the llama-server recorded in `live-voice/llama.lock` under the account's temporary directory while an earlier bridge's server still holds that file's lock, and SHALL signal no recorded pid once the lock is free.

#### Scenario: An earlier bridge was killed

- **WHEN** a process holding the lock is recorded in `llama.lock`
- **THEN** it is stopped before a new llama-server starts, and a pid left in an unlocked file is not signalled
- Witness: `checks.<system>.package-live-voice-bridge-test-unit`

### Requirement: Each omp home points live voice at loopback

Every home that enables omp SHALL declare `live.endpoint`, and no home SHALL declare `live.apiKey`:
- a home importing the `live-voice` module declares `http://127.0.0.1:9932/v1`;
- every other home declares `http://127.0.0.1:0/v1`.

#### Scenario: A home without the module is evaluated

- **WHEN** the Omnigent worker home on magnetite is evaluated
- **THEN** its omp `live.endpoint` is `http://127.0.0.1:0/v1`

### Requirement: The routing judgement holds live voice to loopback

`flake.lib.ompModelRouting.problems` SHALL report a problem for a home whose `live.endpoint` is unset, is not an `http` URL, or names a host absent from the `hosts` of every provider-terms entry of class `local`. It SHALL also report a problem for any declared `live.apiKey`, and for any model selector on a provider of class `local`.
`checks.x86_64-linux.omp-model-routing` SHALL hold a mutant for each of these.

#### Scenario: A remote endpoint is declared

- **WHEN** a fixture declares `live.endpoint = "https://api.openai.com/v1"`
- **THEN** the judge reports exactly one problem naming `live.endpoint` and the host `api.openai.com`
- Witness: `checks.x86_64-linux.omp-model-routing`
