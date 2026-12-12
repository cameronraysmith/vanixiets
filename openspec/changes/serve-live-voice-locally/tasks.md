## 1. Bridge package

- [x] 1.1 `pkgs/by-name/live-voice-bridge/weights.json`: URL, size and sha256 of `LFM3-Omni-2B-Q4_K_M.gguf` and `mmproj-LFM3-Omni-2B-Q8_0.gguf` from the Hugging Face tree API.
- [x] 1.2 `bridge.py`: the signalling server on the launchd socket or `--listen`, the aiortc answer (loopback candidate, DTLS server), audio decode and resampling, turn detection, the two upstream sessions, the per-turn routing request, the event mapping, the hand-off, weight verification and fetch, llama-server's lifetime, the idle exit.
- [x] 1.3 `test_bridge.py`: unittest for every row of the event mapping, routing each turn once, the hand-off carrying the transcription, reading the routing reply, the answer's setup, direction and candidate, refusal of non-loopback addresses, llama-server's argument list.
- [x] 1.4 `package.nix`: a `writeShellApplication` running the bridge with Python (aiortc, aiohttp, numpy) and the `llama-cpp` path; `passthru.tests.unit` with mutants for a forwarded paraphrase, an active DTLS role, interface host addresses and spoken commentary.
- [x] 1.5 Size-class and test entries in `modules/checks/packages.nix` and `modules/checks/package-tests.nix` on both gated systems.
- [x] 1.6 Verify: `nix-stock build` of `packages.aarch64-darwin.live-voice-bridge` and of its `passthru.tests.unit` on aarch64-darwin. Then a hand run on stibnite on 127.0.0.1 against omp's native peer with synthetic audio, recording the events received, and stopping only the pids started.

## 2. Home module and omp settings

- [x] 2.1 `modules/home/ai/live-voice/default.nix`: `flake.modules.homeManager.live-voice` declaring `launchd.agents.live-voice-bridge` (socket 127.0.0.1:9932, no `RunAtLoad`, no `KeepAlive`) and `programs.omp.settings.live` (endpoint 9932, voice `female`).
- [x] 2.2 `modules/home/ai/omp/default.nix`: `live.endpoint` defaults to `http://127.0.0.1:0/v1`.
- [x] 2.3 `modules/lib/host-users.nix`: `homeModules.live-voice` in `stibnite.users.crs58.extraImports`.
- [x] 2.4 Verify: `nix-stock eval` of stibnite's crs58 home `launchd.agents.live-voice-bridge.config` and `programs.omp.settings.live`, and of the magnetite Omnigent worker home's `programs.omp.settings.live`.

## 3. Routing judgement

- [x] 3.1 `modules/lib/provider-terms.nix`: `loopback`, class `local`, `hosts` 127.0.0.1 and `[::1]`, with its sources.
- [x] 3.2 `modules/lib/omp-model-routing.nix`: the `live.endpoint`, `live.apiKey` and `local`-selector problems.
- [x] 3.3 `modules/checks/omp-model-routing.nix`: `live.endpoint` in both fixtures, with IPv4 and IPv6 loopback controls. Mutants: unset, OpenAI, a mesh address, a look-alike host, https on loopback, `live.apiKey`, a role on `loopback/x`, a worker with a remote endpoint.
- [x] 3.4 Verify: `nix-stock build` of `checks.x86_64-linux.omp-model-routing` and `checks.x86_64-linux.test-size-classes` / `checks.aarch64-darwin.test-size-classes`.

## 4. Change hygiene

- [x] 4.1 `prek run --files` on every changed path and `just comment-gate kxxtlnuy`.
- [x] 4.2 `openspec validate serve-live-voice-locally --strict`.

## 5. Whole thoughts and answers read as written

- [x] 5.1 `bridge.py`: segments join one thought, dispatched after `--dispatch-pause-ms` (default 4000) of quiet; `--send-phrase` holds non-social thoughts until said; no hand-off note to the voice; "On it." from the relay after `--ack-after-ms` (default 7000) without an answer; omp's final answer read aloud from a session with no history, label and markdown removed, cut at 80 words; `-np 3`.
- [x] 5.2 `test_bridge.py` and `package.nix`: tests for each, shown failing before the change; mutants: each segment handed on, resumed speech ignored, "On it." after the answer, the answer put into the conversation.
- [x] 5.3 `modules/home/ai/live-voice/default.nix`: `services.live-voice-bridge.dispatchPauseMs`, `ackAfterMs` and `sendPhrase`, passed to the agent's arguments.
- [x] 5.4 Hand runs on 127.0.0.1:9933 against omp's native peer: joined thought, "On it." timing, word-for-word relay, long-answer cut, send phrase, and a muted peer's audio (design D5, D6).

## 6. First use

- [ ] 6.1 After stibnite is activated, the first real `/live` call by voice. launchd starts the bridge on the connection, the bridge finds the weights already in `~/.cache/voice-local` and verifies them, and the call gets a spoken answer to a greeting, one question about the person's own work spoken with a pause inside it and handed on whole, and its answer read back as written. Record llama-server's `phys_footprint` from that call.
- [ ] 6.2 One voice call to Tern's Carly: open Carly and turn on her microphone, with `carly.voice` left empty. Tern's Carly setting reads "Voice needs omp signed in to ChatGPT (Codex), or omp's live.endpoint set to your own realtime server", so her call reaches the bridge through omp's `live.endpoint`.
  - The call is a second client of the same endpoint: it checks that Carly's omp reads the global `live.endpoint`, and that the omp Tern runs is new enough for the endpoint route, which Tern's changelog says "needs an omp update".
  - An empty `carly.voice` uses omp's own `live.voice`; the bridge ignores the voice name.
  - Carly runs the fleet's omp, not one Tern carries. Tern started her as `/nix/store/8q4qs25zp5hq3rgb444i5dbi65250580-omp-19.4.11/lib/omp/omp --mode rpc`, the same omp as `/etc/profiles/per-user/crs58/bin/omp`. Her working directory, `~/Library/Application Support/Tern/carly`, has no `.omp` directory. So an activation updates her omp once Tern restarts her.
  - If that omp is too old for the endpoint route, her call goes to Codex instead. With no Codex sign-in on stibnite it then fails to connect. That is a Tern or omp version finding, not a fault in the bridge.
  - Confirm a spoken answer, and that a hand-off reaches Carly's own session. 6.1 and 6.2 together close the change.
