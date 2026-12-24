---
linear_story_id: CAM-159
linear_story_identifier: CAM-159
linear_story_title: "Serve Tern sessions across hosts over the private mesh"
linear_story_url: https://linear.app/cameronraysmith/issue/CAM-159/serve-tern-sessions-across-hosts-over-the-private-mesh
linear_story_state: In Progress
linear_team: CAM
linear_project: workstation-parity
last_synced_state: In Progress
last_synced_at: "2026-12-22T08:08:49Z"
review_round: 0
max_review_rounds: 3
attempt_log:
  - { at: "2026-12-10T19:49:50Z", transition: "Backlog->Todo", outcome: "posted", note: "Created CAM-159 in Todo (team CAM, project workstation-parity as decided for this change); no existing issue mentioned Tern; no labels and no assignee, none having been chosen; description seeded from proposal.md; state and project confirmed by read-only view" }
  - { at: "2026-12-22T08:08:49Z", transition: "Todo->In Progress", outcome: "posted", note: "Fired late: the first tasks were ticked by the package commit earlier the same day. Title and description rewritten to the current proposal; one comment" }
---

## Why

The person's Tern sessions live and die with one laptop: closing stibnite's lid or carrying pyrite away ends the work running in them.
Tern can keep sessions on one host and show them on another, so the person can keep long-running work on a host that stays up and reach any host's sessions from any other screen, the phone included.
Every new way into a host must be scoped, stated and owned before it is enabled.

When this change was first written Tern was a closed-beta binary that the fleet's public binary cache must not serve, and much of the plan existed only to keep it out.
Tern is now MIT-licensed and its builds download without an account (A701), so that part of the plan is removed; the rules about who can reach a session host stand for their own reasons.

## What Changes

Three hosts each run a Tern session service, reached only over the fleet's private tincr mesh on UDP 8376 with Stencil's relay off:

| Host | Serves sessions | Has Tern's window | Enabled |
|---|---|---|---|
| stibnite (macOS laptop) | yes, already, from a hand-made launch agent that listens on every interface with the relay up | yes | in this change, by moving that agent to a declared one |
| pyrite (NixOS laptop) | yes | yes | in this change |
| magnetite (headless NixOS server) | yes | no | after pyrite's service has been observed, in this change |

The person's Android phone is a viewer of all three.
Magnetite holds no attach key, so nothing on it attaches to the other two.

Landed, and kept: one record per host of its Tern roles, and a home aspect holding Tern's settings as a file Tern may rewrite, with Tern's paths as read-only options.

Part 1, the package, creates no credential and starts no service:

- On Linux, Tern is an ordinary package, `stencil-tern` (so named because nixpkgs has an unrelated `tern`): Stencil's prebuilt 1.0.1 archive fetched from its public address, built by CI, served by the fleet's public cache, and arriving with each host's deploy. The version, build id and sha256 are pinned in the repository and Renovate proposes each new release.
- A Linux viewer's home installs that package, and its desktop entry runs it.
- What only kept the closed-beta binary out is removed: the hand-added archive, the `tern-install` package, app and recipe, the profile link `/nix/var/nix/profiles/tern`, the exclusion from the per-package checks, and the fleet obligation `ternInNoPackageList`.
- On the Macs, Tern.app comes from Homebrew's cask `stencil-tern`, and Tern keeps updating itself there. Replacing the app ends the program in every pane, so the person at the Mac chooses when. Handing the existing `/Applications/Tern.app` to Homebrew waits for the person's explicit go and for both to hold the same version.

Part 2, the session services on stibnite and pyrite:

- pyrite: observe where a Tern session's shell runs and what it can do, and that a key not in the authorized-keys file is refused between two hosts; then write the session-host NixOS module and its check from that observation and enable it. The module runs a system unit with `User=` set to the person's account (`tern remote serve --user`, no lingering), from the package, listening on pyrite's mesh address only; restarting the unit leaves its sessions running, so a deploy does not end them.
- stibnite: replace the hand-made launch agent with a declared one that listens on the mesh address with the relay off, keeping its label, file and state directory. This waits for the person's explicit go; the phone's first attach over the mesh is checked at that step, with the hand-made agent kept as the way back.
- Each Tern host key and any attach key is registered for rotation in the commit that creates it or first declares it.

Part 3 enables magnetite once pyrite's service has been observed on the host: an attach by a listed key, a refusal of an unlisted one, a restart under a running session, a stop at the memory limit and one revocation. No trial period lies between them. The conditions are in the design's migration plan.

Two keys may attach: the person's login key, for the windows on stibnite and pyrite and accepted on those two hosts alone, and the key the phone's Tern app made, used for Tern alone and listed on all three hosts.
Not decided: whether magnetite's sessions run as `cameron` or as an account without administrator rights. The design's open questions give what each means.

What a session host gives an attached viewer: a shell, and any program that shell runs, as the account the session host serves as (on pyrite and stibnite the person's own account); on pyrite that shell can write the account's home and run `sudo` without a password, so whoever holds a listed key is root there, and until attaches are recorded off the host (design D12) such an attach leaves a record only on pyrite itself, where root can change it. A session is not sandboxed. All Tern sessions on a Linux session host share one memory limit, and reaching it ends every one of them, not only the program that grew.
Transport limit: Tern's own key exchange is classical (A707). Between stibnite, pyrite and magnetite the mesh link beneath it is post-quantum (A706). The phone's mesh links are classical, because its mesh client has no post-quantum exchange, so the phone's sessions are weaker than an OpenSSH connection against traffic recorded now and decrypted later.
A session host's fingerprint is trusted on first use unless read from its console or a trusted SSH session; it is never recorded from a first Tern connection.
Whether each host's Tern state directory, which holds its host key, is backed up is not known and is recorded as open.

## Capabilities

### New Capabilities

- `tern-session-hosting` (behavioral): what the person gets: sessions kept on a session host and attached from a viewer, sessions that outlive a restart of the service, who an attached viewer acts as, reach confined to the fleet's private mesh, a verifiable session-host identity, bounded memory, a Mac's Tern replaced only when the person there chooses, and settings that stay as declared.
- `tern-session-hosting-interface` (interface): the pinned package and its check, the per-host Tern record, the viewer aspect's settings file, paths and package, the Homebrew cask on the Macs, the session module's options, unit, firewall and limits, and stibnite's declared launch agent.
  Trust boundary: these properties guarantee only what the repository evaluates, builds and declares; they do not guarantee what Tern's binary does once run (what it accepts before authenticating, what it sends anywhere, how it updates itself on a Mac), that Stencil's prebuilt archive corresponds to its published source, that the mesh's key exchange resists a future quantum adversary on a classical link, or that a viewer's host is free of hostile software.

### Modified Capabilities

- `world-assumptions` (world): adds A701 to A712 and A736 to A739 about Tern, its Homebrew cask, the mesh's key exchange and the public binary cache, with A703, A711 and A737 observed on pyrite, and the designations the `tern-session-hosting` requirements use.

## Impact

Part 1 edits `pkgs/by-name/stencil-tern/`, `modules/home/tern/`, `modules/lib/tern.nix`, `modules/checks/tern.nix`, `modules/checks/packages.nix`, `modules/checks/machines.nix` and the Mac's Homebrew cask list, and deletes `pkgs/by-name/tern-install/`, `modules/apps/tern-install.nix` and the `tern-install` recipe in `justfiles/host.just`.
Part 2 adds `modules/nixos/tern-remote.nix` and its check, pyrite's import of it, stibnite's launch agent, the rotation-registry entries and the recorded fingerprints.
pyrite embeds its home in its system configuration, so the package enters pyrite's toplevel and is downloaded by its next deploy; the profile link the removed recipe left on pyrite is deleted by hand after that deploy.
Recording stibnite as a session host also makes its Tern settings declare `shell = "fish"`, because the aspect declares that on every session host.
The cask and the launch agent reach beyond the account's own home or end running sessions on a person's Mac, so each waits for the person's explicit go.
Carly's memory link and sync job, owned elsewhere, read this change's paths; burst compute nodes as session hosts belong to `attach-burst-nodes-over-ssh`.
