---
linear_story_id: CAM-151
linear_story_identifier: CAM-151
linear_story_title: "Show what a deploy changes on a host before clan-update-ask activates it"
linear_story_url: https://linear.app/cameronraysmith/issue/CAM-151/show-what-a-deploy-changes-on-a-host-before-clan-update-ask-activates
linear_story_state: Todo
linear_team: CAM
last_synced_state: Todo
last_synced_at: "2026-11-29T02:09:08Z"
review_round: 0
max_review_rounds: 3
attempt_log:
  - { at: "2026-11-29T02:09:08Z", transition: "Backlog->Todo", outcome: "posted", note: "Created CAM-151 in Todo (team CAM, no project) on proposal.md; no CAM story covered it; seeded by CAM-148; description seeded from proposal.md; bind comment posted; awaiting answers to Q1-Q10" }
---

## Why

`clan-update-ask` shows one thing before it asks: the closure diff. A closure diff says which packages change, not what activation will do to the host: which services stop or restart, which secret changes owner or mode, whether a reboot is pending behind a new kernel, whether a declared account collides with one the host already has, or whether magnetite is in the middle of a CI evaluation that the switch would interrupt. Those are the facts that decide whether to answer yes now, later or never, and today they are found after activation. Each can be read from the new system's store paths and the host before anything changes, on the host where the build already runs.

## What Changes

The decisions are in `design.md` (D1-D11); D11 records how each open question was settled.
The change is held to the rules `reduce-justfile-to-entry-points` set for recipe packages: logic lives in `pkgs/by-name/clan-update-ask` with every local command declared and a check where it can go wrong (its D2), the recipe runs the package from `origin/main` (its D3), and clan acts on a throwaway clone, remote work runs on the target, and commands run on the target are checked and have a declared fallback or a named failure (its D12).

**What the tool shows before it asks**
- From: the closure diff (`dix diff`, or `nix store diff-closures` where the target lacks dix), then `Activate <host>? [y/N]`.
- To: under the closure diff, five readings:
  - the secrets manifest diff: each secret sops-nix would install, from the manifests in the running and new systems, with path, owner, group and mode, marked new, removed or changed;
  - what activation would do to services: on NixOS the stop, start, restart and reload lists of `switch-to-configuration dry-activate` run on the target; on darwin, which has no dry activation, the launchd jobs that activation would create, reload or remove, read from the two systems' plists;
  - boot artefacts: whether the kernel, initrd, kernel parameters and bootloader installer equal the running system's (NixOS; darwin says the reading does not apply);
  - accounts: declared users and groups against the host's, with uids and gids;
  - CI on magnetite: nixbot's running and queued builds, evaluations and effects, ignoring its permanent `niks3 push --stdin` worker.
- Reason: these are what activation does to the host, which the closure diff does not show.
- Impact: non-breaking for the interface (`clan-update-ask <host> [clan machines update flags]`); the tool takes longer, by one evaluation of the new facts, one dry activation and a few reads over the existing ssh connection.

**Hard stops**
- From: `y` activates whatever the diff shows.
- To: a secret whose owner or mode changes, or whose group changes while its mode grants group read, a kernel change on a server, or a reading that cannot be taken is a hard stop: the tool names it and activates only when the host name is typed in full; `y` then leaves the host unchanged and the tool exits 0, as for any decline. Busy CI is stated in the question and is not a hard stop.
- Reason: a changed owner or mode locks a service out of its secret at activation; a server boots a new kernel at its next reboot, planned or not, with nobody at it; a failed reading means the tool does not know.
- Impact: breaking for a caller that pipes `y` into the tool; no script in the repository does.

**Shape**
- The comparison logic becomes pure functions over the readings, checked against fixtures with a negative control per hard stop; the readings are gathered on the target by one collector run over ssh, reading only. The package moves from `writeShellApplication` to `writers.writePython3Bin`, as the rule for logic that parses JSON requires (D8).

## Capabilities

### New Capabilities

- `deploy-preview-interface` (stratum: `interface`): what `clan-update-ask` prints between building a host's new system and activating it, where each reading is taken, which findings are hard stops and what answer each requires, and the check over the comparison logic. Trust boundary: the readings are what the clone's evaluation, the new and running systems' store paths and the target's own commands say at the moment they run; the tool claims nothing about what activation then does, about secrets clan uploads outside sops-nix's manifest, about hand-made changes to installed launchd plists, about accounts the running system declares and the new one drops (a known gap), or about CI work that starts after the reading.

### Modified Capabilities

- `world-assumptions` (world): adds A395 to A398, the facts of sops-nix, nixpkgs' dry activation, nix-darwin's launchd step and nixbot's cgroup that the readings rely on, each with its violation scenario.

## Impact

- `pkgs/by-name/clan-update-ask/` (rewritten as Python, with fixtures and tests), `modules/apps/clan-update-ask.nix` (description), the package's `testSizes` entries in `modules/checks/packages.nix`, a new check under `modules/checks/` with its own entry.
- Hosts: none change; the tool reads them. Acceptance runs real updates of magnetite and cinnabar (servers) and of one darwin host.
- Callers: `just host update-ask <host>` (`justfiles/host.just`) keeps its one line; its `[doc]` text, which says the tool updates "only after a yes", gains the hard stop. A person answering a hard stop types the host name.
