---
linear_story_id: CAM-152
linear_story_identifier: CAM-152
linear_story_title: "Give every person on each Mac the fleet's macOS preferences and their own Dock"
linear_story_url: https://linear.app/cameronraysmith/issue/CAM-152/give-every-person-on-each-mac-the-fleets-macos-preferences-and-their
linear_story_state: In Progress
linear_team: CAM
last_synced_state: In Progress
last_synced_at: "2026-12-01T10:43:13Z"
review_round: 0
max_review_rounds: 3
attempt_log:
  - { at: "2026-12-01T09:06:35Z", transition: "Backlog->Todo", outcome: "posted", note: "Created CAM-152 in Todo (team CAM, no label) on proposal.md; no existing CAM story covered per-person Mac preferences; description seeded from proposal.md's Why and What Changes; bind comment posted; state read back as Todo; no linear_project bound by decision (team-only), so the archive-time spec mirror will be skipped" }
  - { at: "2026-12-01T10:43:13Z", transition: "Todo->In Progress", outcome: "posted", note: "CAM-152 moved to In Progress on 2026-12-01 by the steering session after the implementation landed on main; recorded here" }
---

## Why

nix-darwin writes every per-account macOS preference (Dock, Finder, keyboard, trackpad, screenshots, app update policy) only for `system.primaryUser`, the admin account of each Mac.
On argentum only cameron gets them: christophersmith, whose laptop it is, and raquel get none; on rosegold janettesmith gets none; on blackphos raquel gets none.
Each person on a Mac should get the fleet's baseline in their own account, with their own Dock and their own overrides, without changing what stibnite's crs58 has today.

## What Changes

**Per-account preferences**
- From: 121 per-account preference keys in 17 macOS preference domains, written by nix-darwin for the admin account only (`modules/darwin/system-defaults/*.nix`).
- To: the same keys written by home-manager into every attached person's own account on every Mac, from a home aggregate `mac-defaults` that contributes itself to the typed option `flake.darwinHomeParts`, which the darwin home-manager integration appends.
- Impact: admin accounts unchanged; christophersmith, raquel and janettesmith receive crs58's baseline at their Mac's next deploy, with no capture of their current values.

**Per-person data**
- To: a typed `flake.users.<account>.macDefaults` (Dock list, and a `preferences` module typed by home-manager) declared by the feature; values in `modules/home/users/<account>/mac-defaults.nix`; priorities baseline `mkDefault`, person `mkOverride 900`, per-Mac `overrides` normal, so lists are replaced layer by layer. Any baseline key can be overridden per person.

**Dock and applications**
- From: one literal 27-entry list for whoever is admin; a missing application shows a "?" tile.
- To: crs58 keeps his 27; everyone else gets a 19-entry default (crs58's minus nine developer and administration tools, plus Google Chrome). Every Mac installs the providers of its attached people's Dock lists, so argentum, rosegold and blackphos gain Google Chrome and stibnite does not. A Dock naming an application its Mac does not install fails the build. The Dock restarts only when its settings change.

**System-wide settings**
- To: login window, Software Update and the startup chime in one file, `modules/darwin/system-defaults.nix`; the all-null `smb` and `.GlobalPreferences` declarations are deleted. `system.primaryUser` stays for its other readers.

**Regression guard**
- New darwin fleet obligation `perUserMacDefaults` beside the aspect, with a fixture check.

## Capabilities

### New Capabilities
- `per-user-mac-preferences` (stratum: behavioral): every person on every Mac receives the baseline and their own Dock in their own account, can override any baseline preference, has their Dock applications installed wherever they work; system-wide settings stay host-wide; stibnite's crs58 is unchanged.
- `per-user-mac-preferences-interface` (stratum: interface): the aggregate and its keys, the typed `flake.darwinHomeParts` option, the `macDefaults` attribute and priority ladder, the application table, the Dock-provider installs, the Dock restart step, what nix-darwin still writes, the obligation and its check, and the identity comparison. Trust boundary: judged on evaluated configurations and on preference stores read back after a deploy; nothing about whether macOS or an application honours a key, when a process rereads it, whether a cask installs, or keys the fleet does not manage; the writers' write-only behaviour is vendored at the locked revisions.

### Modified Capabilities
- `world-assumptions` (stratum: world): new designations and assumptions A409–A414 (preference stores, the Dock, missing-application tiles, first login of a never-used account).
- `host-user-attachment-interface` (stratum: interface): the integration's generated homes gain the darwin home parts, and the scenario now lists `sharedModules`, which it omitted.
- `aspect-parts-interface` (stratum: interface): `base-system-defaults` becomes a single-file part.
- `browser-relay-delivery-interface` (stratum: interface): the Helium `SUAutomaticallyUpdate` default it names moves to the home aggregate.

## Impact

- Code: `modules/darwin/system-defaults/` (removed), `modules/darwin/system-defaults.nix`, `modules/darwin/mac-dock-apps.nix` and its `darwinBaseParts` entry, `modules/home/mac-defaults/` (aggregate parts, `person-options.nix`, `home-parts.nix`, `obligation.nix`, `voiceink-settings.json`), `modules/lib/mac-applications.nix`, `modules/home/users/crs58/mac-defaults.nix`, `modules/system/home-manager-integration.nix`, `modules/system/package-order.nix` (Brewfile de-duplication), `modules/checks/structure/aspect-parts.nix`, `modules/checks/machines.nix` (`registeredObligations`), a new `modules/checks/per-user-mac-defaults-obligations.nix`, `testSizes.checks`.
- Docs: `modules/README.md` (new "Where an addition goes" row; the integrated-home sentence), `modules/home/README.md`, `packages/docs/src/content/docs/development/context/domain-model.md`.
- Hosts: each Mac changes only when it deploys; stibnite first. Not touched: `modules/home/users/crs58/default.nix`, `meta`, `aliases-fold.nix`, NixOS hosts, clan inventory.
