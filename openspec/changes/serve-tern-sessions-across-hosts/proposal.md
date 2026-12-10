---
linear_story_id: CAM-159
linear_story_identifier: CAM-159
linear_story_title: "Serve Tern sessions across hosts without publishing the binary"
linear_story_url: https://linear.app/cameronraysmith/issue/CAM-159/serve-tern-sessions-across-hosts-without-publishing-the-binary
linear_story_state: Todo
linear_team: CAM
linear_project: workstation-parity
last_synced_state: Todo
last_synced_at: "2026-12-10T19:49:50Z"
review_round: 0
max_review_rounds: 3
attempt_log:
  - { at: "2026-12-10T19:49:50Z", transition: "Backlog->Todo", outcome: "posted", note: "Created CAM-159 in Todo (team CAM, project workstation-parity as decided for this change); no existing issue mentioned Tern; no labels and no assignee, none having been chosen; description seeded from proposal.md; state and project confirmed by read-only view" }
---

## Why

The person's Tern sessions live and die with one laptop: closing stibnite's lid or carrying pyrite away ends the work running in them.
Tern can keep sessions on one host and show them in a window on another, so sessions kept on pyrite and magnetite outlive any one laptop.
Tern is a closed-beta binary and the fleet's binary cache is public, so the binary must never enter a closure CI builds, and every new way into a host must be scoped, stated and owned before it is enabled.

## What Changes

Part 1, implementable now, creates no credential and starts no service:

- A pinned Tern package for Linux, `stencil-tern` (version 0.9.44 and the hash of its Linux archive, never a build id or download address; named so because nixpkgs has an unrelated `tern`), taken from an archive added by hand and excluded from the per-package CI checks. It has no macOS derivation, since nothing here installs Tern on a Mac; the macOS archive's hash is kept as data.
- An install recipe that realises the pinned package on one NixOS host, as root, with no remote builder, and points a root-owned profile link, `/nix/var/nix/profiles/tern`, at it; that link is how every Tern program on the host is run and what keeps it from garbage collection. It refuses a Mac, so nothing installs on a Mac in this change and the Macs keep the person's own Tern.app.
- One record per host saying whether it is a Tern viewer, a session host, or both: pyrite viewer and session host, stibnite viewer. Magnetite gets its record with part 3. A record can name a machine with no NixOS configuration here, reached over an SSH forward.
- A fleet obligation, judged in every host's machine check, that no host's declared package list holds the Tern package, and a check `tern` holding its mutants and the viewer aspect's rules.
- A viewer home aspect holding Tern's settings as a file Tern may rewrite, not a store link: theme, tabs, prompt, git view, Carly model and the agent-turn notice declared for every viewer; font size declared with a per-host override; `shell` set to fish on session hosts only; the two pane widths left to Tern; nothing else. Any key Tern adds is dropped and named at the next activation, and a setting changed only in Tern's window reverts then unless declared or left to Tern.

Part 2, held, in this change: first, observe on pyrite where a Tern session's shell runs and what it can do, and that a key not in the authorized-keys file is refused between two hosts; then write the session-host NixOS module and its check from that observation, enable it on pyrite, and create the Tern host key and the Tern-only attach key, each registered for rotation in the commit that creates it.
The module runs a system unit with `User=` set to the person's account (`tern remote serve --user`, no lingering), listening on pyrite's address on the tincr interface `tinc-vanixiets` on port 8376 with Stencil's relay off; it runs Tern from the profile link, takes nothing from the Tern package but its version string, and refuses to start, loudly, when the installed version differs from the package's or is absent.

Part 3, a separate later change, enables magnetite after pyrite has served sessions for 14 days without a failed unit or a missed attach, recorded in this change's verify step, under seven stated conditions; its session account is proposed to be a separate account outside wheel, not a Nix trusted user and reading no secret, and becomes the admin account only in the person's words.

What a session host gives an attached viewer: a shell, and any program that shell runs, as the account the session host serves as (on pyrite the person's own account); whether that shell can run sudo and write the account's home, and whether the unit's memory limit binds it, depends on where Tern places a session's shell, which part 2 observes before the unit is written, so this change promises neither sudo nor a sandbox until then.
Attaching needs the Tern-only attach key held by the person.
Transport limit: stibnite-to-pyrite traffic is classical QUIC inside a classical tincr exchange until stibnite's mesh link is post-quantum, weaker than OpenSSH's post-quantum key exchange against traffic recorded now and decrypted later.
A session host's fingerprint is trusted on first use unless read from its console or a trusted SSH session; it is never taken from a first Tern connection.
No Tern binary enters any closure CI builds, because the binary cache is public and the product is closed beta; the build service holds no archive, so a closure that took the package would fail to build there, and on the Macs that holds throughout this change.
Whether each host's Tern state directory, which holds its host key, is backed up is not known and is recorded as open.

## Capabilities

### New Capabilities

- `tern-session-hosting` (behavioral): what the person gets: sessions kept on a session host and attached from a viewer, who an attached viewer acts as, reach confined to the fleet's private mesh, a pinned and verifiable session-host identity, no binary published, bounded memory, and settings that stay as declared.
- `tern-session-hosting-interface` (interface): the pinned package and its exclusion, the profile link and the install recipe, the per-host Tern record, the viewer aspect's settings file and paths, the `ternInNoPackageList` fleet obligation, and the session module's options, unit, version check, firewall and its no-package assertion, each guard with one mutant per guarded property; the `requireFile` source is the end-to-end backstop.
  Trust boundary: these properties guarantee only what the repository evaluates and builds and what the install recipe does on a host; they do not guarantee what Tern's binary does once run (its self-update, what it accepts before authenticating, what it sends anywhere), that Stencil's builds match the recorded hashes' intent, that the mesh's key exchange resists a future quantum adversary on a classical link, that the binary at the profile link is the one the recipe put there (root and every Nix trusted user can replace it), or that a viewer's host is free of hostile software.

### Modified Capabilities

- `world-assumptions` (world): adds A701 to A712 about Tern 0.9.44, the mesh's key exchange and the public binary cache, two of them open until observed on pyrite, and the designations the `tern-session-hosting` requirements use.

## Impact

Part 1 new: `pkgs/by-name/stencil-tern/`, `pkgs/by-name/tern-install/`, `modules/apps/tern-install.nix`, a `tern-install` recipe in `justfiles/host.just`, `modules/lib/tern.nix`, a Tern home aspect under `modules/home/`, the fleet obligation `ternInNoPackageList` judged in every host's machine check, and the check `tern`; edited: `modules/checks/packages.nix` (exclusion and size entries).
Part 2 new: `modules/nixos/tern-remote.nix` and its check, pyrite's import of it, the two rotation-registry entries and the recorded fingerprint.
pyrite and stibnite embed their homes in their system configurations, so the viewer aspect moves both hosts' toplevels and reaches them with their next system deploy, which rewrites Tern's `settings.json` there; on stibnite that writes only inside the account's home, a user-level effect needing no darwin clone test.
No credential is created in part 1, and no unit starts until part 2.
Carly's memory link and sync job, owned elsewhere, read this change's paths and land after it; burst compute nodes as session hosts belong to `attach-burst-nodes-over-ssh`.
