# Brainstorm: answer omp's `/live` with a local model on stibnite

Written as a decision log, not as an interactive brainstorming session.
The person steering had already settled the purpose and scope.
The open forks were technical, and each was closed by reading source or by a measurement on stibnite.

## Background

- omp's `/live` opens a voice call. With `live.endpoint` unset it signals Codex with the session's OpenAI sign-in and sends microphone audio there (`packages/coding-agent/src/live/transport.ts`, `#signal`). The live code never consults `disabledProviders`.
- Stibnite's home has no OpenAI sign-in now, so `/live` has no route at all.
- The wanted state: talk to omp by voice, with nothing leaving the Mac, and real work handed to the session's own model.
- Liquid's LFM3-Omni-2B hears and speaks in one 2.2B model. llama.cpp's server, from build b11960, holds a voice conversation with it over the `/v1/realtime` WebSocket, tool calls included. nixpkgs' `llama-cpp` 1.1.1 at this flake's pin is build 12977.
- Measured on stibnite (M5 Pro) with Q4_K_M weights and the Q8_0 projector:

  | Quantity | Value |
  |---|---|
  | First audio after the end of a turn | 77–99 ms (395 ms on the first call) |
  | Resident memory | 2.0–2.1 GB |
  | Idle CPU | none |

- In the same measurement the model's `delegate` call fired for the coding request and for none of the small-talk prompts. In speech mode it paraphrased the request into a narrower one.

## Decisions

**Q1. Can omp talk to llama-server directly?**
No. omp's custom endpoint signals over WebRTC (`POST {base}/realtime/calls` with an SDP offer) and expects Codex's event names on a WebSocket sideband: `delegation.created`, `output_transcript.added`, `turn.done`. llama-server speaks the public OpenAI Realtime events over a plain WebSocket and has no WebRTC.
→ A bridge sits between them.

**Q2. Can the bridge stay on loopback?**
Yes. omp's native peer (`crates/voice/src/live.rs`, webrtc 0.21.1) binds one socket per non-loopback interface and offers no candidates. It connects to the candidates in the answer.
A spike on stibnite answered omp's real peer, loaded from `pi_natives.darwin-arm64.node`, with aiortc 1.15.0 configured for one host candidate, 127.0.0.1:
- ICE paired from omp's interface addresses to 127.0.0.1;
- DTLS completed;
- Opus audio at 48 kHz stereo arrived.

The `oai-events` data channel opened only once the bridge took the DTLS server role (`a=setup:passive`). As DTLS client, aiortc's SCTP association never established with omp's peer.
→ Answer passive, one loopback candidate.

**Q3. What starts and stops the model?**
omp has no hook that runs a program when `/live` starts. The live settings are only `live.voice`, `live.endpoint`, `live.apiKey` and `live.sleepPrevention` (`packages/coding-agent/src/live/settings.ts`). The extension API's `startLive` opens a call and starts nothing else.
→ launchd socket activation. A user agent owns a listening socket on 127.0.0.1:9932, so launchd starts the bridge on the first connection and nothing runs before that. The bridge starts llama-server as its own child and stops it, and then itself, after an idle period.

**Q4. How does llama-server avoid a second TCP listener?**
llama-server accepts a Unix socket path ending in `.sock` as `--host`. The bridge runs it on a socket in a directory only the account can read.

**Q5. What does the delegated request carry?**
The user's own words, not the model's paraphrase. A second llama-server session of type `transcription` transcribes each committed user turn, and the bridge sends that transcription in `delegation.created`.

Which turns to hand on is decided per turn, not by the conversation model. With the `delegate` tool in the conversation session and omp's bundled live instructions, a hand run on stibnite asked "what is the capital of France?" and then for a refactor. The model answered the first, then asked for the repository URL instead of calling the tool. Asked the refactor in a fresh session, it called the tool.
→ Each transcribed turn is routed by a separate text request in a context of its own. The conversation session holds no tools.

That router failed in use. In a call with Tern's Carly the person asked about a code from their own decision queue. The router kept it with the voice, and the voice answered about chess, because omp gives the voice no context about the person. Measured on stibnite, routing prompts in a fresh context handed on at best 13 of 18 turns that needed the person's context.
→ A fixed rule replaces the router: the voice keeps only greetings, thanks, goodbyes, acknowledgements and call checks. Everything else, every question included, goes to the session's model.

**Q6. Barge-in?**
Out of scope. omp's host path may or may not cancel echo. Without cancellation, an energy detector would hear the model's own voice as the user. The bridge ignores microphone audio while it is playing a reply.

**Q7. How is `/live` kept from OpenAI on homes without the service?**
omp offers no setting that turns `/live` off. Every omp home therefore declares a loopback `live.endpoint`:
- the home that runs the bridge points at 127.0.0.1:9932;
- every other home points at 127.0.0.1 port 0, where no process can listen, so `/live` fails to connect.

The routing check judges `live.endpoint` like any other site, against a terms-table entry that lists the loopback hosts.

**Q8. Where do the weights live?**
In `~/.cache/voice-local`, fetched by the bridge at its first start against sha256 values committed beside the package, and never in the Nix store. The licence allows redistribution, but the public binary cache and every CI builder would then carry 1.6 GB.

## Trade-offs

- aiortc needs two private hooks: aioice's host-address function and the DTLS transport's `_role`. An aiortc bump can break them silently. The package test drives a real aiortc offer through the bridge's answer, so a bump that breaks either fails the test.
- Half-duplex speech means the person cannot interrupt a reply.
- The first call after idle waits for the model to load, about 4 s on stibnite.
