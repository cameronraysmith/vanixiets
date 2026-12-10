## Why

omp's `/live` voice calls go to OpenAI's Codex service unless `live.endpoint` names another server, and the Mac's home has no OpenAI sign-in now, so `/live` has no route at all.
A 2.2B model that hears and speaks, LFM3-Omni-2B, answers on the Mac within a tenth of a second of the end of a turn using about 2 GB of memory, so `/live` can run with nothing leaving the Mac while real work is handed to the session's own model.

## What Changes

- A package `live-voice-bridge`: a program that answers omp's live endpoint (WebRTC signalling and Codex event names) on 127.0.0.1 and holds the conversation with llama.cpp's server over its `/v1/realtime` WebSocket on a Unix socket, starting that server as its own child and stopping both after an idle period. A request the voice model hands on reaches omp as the person's own transcribed words. The weights are fetched at first start into `~/.cache/voice-local`, checked against sha256 values committed beside the package, and never enter the Nix store.
- A home module `live-voice` that declares a launchd user agent owning a listening socket on 127.0.0.1:9932, so launchd starts the bridge on the first connection and nothing runs at login, and that sets omp's `live.endpoint` to it. It is imported on stibnite's crs58 home only.
- omp's home settings: every omp home declares a loopback `live.endpoint`, the dead address 127.0.0.1 port 0 unless the `live-voice` module is imported, because omp has no setting that turns `/live` off and an unset endpoint routes to OpenAI.
- The model-routing judgement covers `/live`: a `local` class in the provider terms table lists the loopback hosts, and the judge fails a home whose `live.endpoint` is unset, not `http`, on any other host, or paired with `live.apiKey`, and fails any model selector on a `local` entry.

## Capabilities

### New Capabilities

- `local-live-voice` (behavioral): a person's voice call to omp is answered on their own machine, hands real work to the session's model in the person's words, and sends nothing off the machine.
- `local-live-voice-interface` (interface): the bridge's endpoints, loopback binding and event mapping, the launchd agent, the weights' pinning, omp's `live.*` settings on every home, and the routing judgement's `live.endpoint` rules.
- `world-assumptions` (world): adds what omp, llama.cpp and the model do regardless of this fleet, and the designations the new requirements use.

### Modified Capabilities

None.

## Impact

- New: `pkgs/by-name/live-voice-bridge/`, `modules/home/ai/live-voice/`.
- Changed:
  - `modules/home/ai/omp/default.nix` (the `live.*` settings);
  - `modules/lib/provider-terms.nix` (a `loopback` entry of class `local`);
  - `modules/lib/omp-model-routing.nix` (the `live.endpoint` rules);
  - `modules/checks/omp-model-routing.nix` (fixtures and mutants);
  - `modules/checks/packages.nix` and `modules/checks/package-tests.nix` (size classes and the package test);
  - `modules/lib/host-users.nix` (`stibnite.users.crs58.extraImports`).
- Hosts:
  - Stibnite takes effect at its next home activation.
  - Every other omp home gets the dead loopback endpoint at its next activation. On a host whose `/live` had no route anyway, that changes nothing a person sees.
- Disk: about 1.6 GB in `~/.cache/voice-local` on stibnite.
