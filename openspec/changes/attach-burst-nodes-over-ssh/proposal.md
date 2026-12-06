---
linear_story_id: CAM-155
linear_story_identifier: CAM-155
linear_story_title: "Attach burst compute nodes over SSH, with the portal pluggable"
linear_story_url: https://linear.app/cameronraysmith/issue/CAM-155/attach-burst-compute-nodes-over-ssh-with-the-portal-pluggable
linear_story_state: Todo
linear_team: CAM
linear_project: pi-agent-environment
last_synced_state: Todo
last_synced_at: "2026-12-06T00:31:08Z"
review_round: 0
max_review_rounds: 3
attempt_log:
  - { at: "2026-12-06T00:31:08Z", transition: "Backlog->Todo", outcome: "posted", note: "Created CAM-155 in Todo (team CAM, project Agent environment, chosen by the dispatching session because the node is a hosted agent sandbox on the claude-sandbox-bootstrap seam; the person may move it); no CAM story covered it (CAM-112, fleet topology with a new agent host, is adjacent and stays separate); description seeded from proposal.md" }
---

## Why

The person's agent work outgrows the Macs and the fleet hosts in bursts, and the fleet hosts run CI, the cache and telemetry, so agent code should not run there for extra capacity.
A hosted sandbox seam already delivers a published home profile to claude.ai and Antigravity environments, but neither is a machine the person attaches to with their own terminal tools.
A rented Linux node with the profile already in place, reached over SSH with `herdr --remote`, gives that capacity without giving agent code any reach into the fleet, and a portal seam lets omnigent replace herdr later without changing what a node is.

## What Changes

- **A burst node contract.** A node is reachable over SSH under a name, with host identity established without trust on first use; its profile is realised before start (prebuilt image or resumed disk), never installed at boot; credentials reach it at start on a memory-backed path and never touch an image or a resuming disk; the platform enforces its lifetime and idle stop; one command creates or resumes it.
- **A node profile on the hosted-sandbox seam.** A `flake.users` entry, interactive (herdr, omp, Claude Code), holding no fleet secret, built by CI and published to the fleet's cache, activated by the existing substitute-only `sandbox-setup`.
- **One policy value.** A literal in `flake.lib` naming the machine kind and shape, lifetime, idle stop, how the store is carried (image, disk or volume), the name pattern and the rebuild schedule; the create command, the SSH client block and any later portal read it.
- **A create command** in `pkgs/by-name` with an app and a `just` recipe, run by the person under their own Namespace login, and **an SSH client block** generated from the policy (no agent forwarding, no X11, strict host-key checking against its own known-hosts file, a dedicated identity).
- **Portals as adapters.** herdr over SSH now; an omnigent launcher later over the same path, deferred.
- **A comparison of two secret routes for the node**, left for the person to choose: one node-only sops file read by one post-quantum age key that Namespace's vault delivers at start (recommended), or Namespace's vault holding each value; either way the person's freshly generated one-year Anthropic token is the model login.
- **A measurement runbook** (`runbook-measure-namespace-nodes.md`, with its helper files under `runbook/`) the person runs on one paid devbox and one paid instance, to decide devbox versus instance, how the store is carried, how host identity is established and what credential the create command uses; it touches nothing of the person's own SSH configuration and logs out of every login it makes.
- No mesh membership, no fleet credential, no headscale; the reasons and what would change them are recorded.

## Capabilities

### New Capabilities

- `burst-compute-node` (behavioral): what a person gets from a burst node: started or resumed by one action, attachable with its environment present, its host identity verified, credentials only in memory for its running life, nothing on it that the fleet uses elsewhere, a bounded life the platform enforces, no reach into the fleet, and the same contract for whichever portal attaches.
- `burst-compute-node-interface` (interface): the policy value, the node profile and its setup, the create command, the SSH client block, the host-identity check, the secret route and its one-rule anchor, the absence of mesh membership, and the portal seam.
  Trust boundary: these properties guarantee only what the repository builds and what the create command and the client block do on the person's Mac; they do not guarantee that Namespace isolates nodes from one another, keeps its vault values from its own staff, enforces the deadlines it is asked to, or that the person's Mac is free of hostile agents, and they say nothing about what an agent on the node does with what the node is given.

### Modified Capabilities

- `world-assumptions` (world): the facts about Namespace's machines, volumes, secrets and SSH paths, herdr's remote attach, the one-year Anthropic login, the fleet's remote builders and the public repository's ciphertext that the new requirements rely on, each with its violation condition, and the designations for the new vocabulary.

## Impact

- New: `modules/home/users/burst-node/` (profile), an entry in `flake.lib.sandboxSetupProfiles`, `flake.lib.burstNodes` (policy), `pkgs/by-name/burst-node/` with an app and a `just` recipe, the SSH client block in the person's home profile, a start hook on the node, and checks with size classes (`home-manager-burst-node`, the create command's offline tests, the one-rule anchor assertion, the post-quantum install check); in the sops route also `secrets/home-manager/users/burst-node/secrets.yaml` and an anchor and rule in `.sops.yaml`.
- Changed: `checks.x86_64-linux.sops-correspondence` (classifies the new anchor and asserts that a runner-class anchor is named by exactly one rule).
- Outside the repository, run by the person only: one devbox and one instance created and destroyed during the measurement; a Namespace vault value holding the node's age key; a fresh one-year Anthropic token.
- Unchanged: every fleet host, the clan inventory, the host registry, the mesh, nixbot, the binary cache and the omnigent service.
- This change holds planning artifacts only; nothing is built, deployed or created by it.
