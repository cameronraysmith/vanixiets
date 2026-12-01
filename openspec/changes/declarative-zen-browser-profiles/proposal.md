---
linear_story_id: CAM-153
linear_story_identifier: CAM-153
linear_story_title: "Declare Zen browser profiles as a shared baseline plus each person's own choices"
linear_story_url: https://linear.app/cameronraysmith/issue/CAM-153/declare-zen-browser-profiles-as-a-shared-baseline-plus-each-persons
linear_story_state: In Progress
linear_team: CAM
last_synced_state: In Progress
last_synced_at: "2026-12-01T10:43:13Z"
review_round: 0
max_review_rounds: 3
attempt_log:
  - { at: "2026-12-01T09:06:35Z", transition: "Backlog->Todo", outcome: "posted", note: "Created CAM-153 in Todo (team CAM, no label) on proposal.md; no existing CAM story covered Zen browser profiles; description seeded from proposal.md's Why and What Changes; bind comment posted; state read back as Todo; no linear_project bound by decision (team-only), so the archive-time spec mirror will be skipped" }
  - { at: "2026-12-01T10:43:13Z", transition: "Todo->In Progress", outcome: "posted", note: "first tasks.md checkboxes ticked in the implementation commit; CAM-153 moved to In Progress in Linear by the steering session and read back" }
---

## Why

The steering person's primary Zen profile on stibnite is configured by hand. A copy of part of it is declared for pyrite only, in a module that hard-codes one person's prefs and extensions. Nothing stops the two from drifting apart, and nobody else can take Zen without copying that person's choices. The inventory shows about 30 settings, 12 extensions, the search engines, the shortcuts and userChrome already match. That is the moment to split the declaration into a shared baseline plus per-person choices, adopt the stibnite profile without losing data, and let others opt in with one entry.

## What Changes

**Zen aspect**
- From: `homeManager.zen-browser` holds crs58's prefs, extensions, engines, shortcuts and userChrome, with pyrite's profile path written in.
- To: the aspect holds only the fleet baseline, at `mkDefault`:
  - password-manager and DNS posture;
  - telemetry and update policy, with a user.js update fallback on Macs;
  - seven everyday add-ons, confirmed by the person steering (Bitwarden, uBlock Origin, Foxy Calculator, Paperpile, Raindrop.io, Dark Reader, DownThemAll!).

  It reads the person's choices from `flake.users.<account>.zenBrowser`, which it declares from its own directory, at `mkOverride 900`. Per-pair `overrides` come last. On darwin it leaves the Homebrew cask, profiles.ini and installs.ini to Zen and sets policies through the user defaults domain. On Linux it keeps the wrapped flake package.
- Reason: one baseline for everyone, the person's choices on the person, host facts on the relation.
- Impact: pyrite keeps its values except the settled changes (compact mode off at startup, plus stibnite-only prefs); stibnite gains a declared profile.

**Opting in**
- From: `extraImports = [ zen-browser ]` plus a path written in the aspect.
- To: one attachment field, `flake.fleet.hosts.<host>.users.<account>.zenBrowser.profilePath`. It is allowed only on a host tagged `workstation`, and `home-manager-integration` reads it to import the aspect.
- Impact: pyrite's attachment moves to the field and pyrite gains the `workstation` tag; stibnite gains one entry.

**Adoption guard and checks**
- Added: a guard package that refuses a darwin activation whose declared profile is not the one Zen selects.
- Added: type and `apply` constraints on person and pair data, an in-process mapper test, and the fleet obligation `zenBrowserObligations` over every checked host with a Zen attachment.
- Manual only: the backup, and the deletion of unused profiles together with the person steering. No automation deletes anything.

## Capabilities

### New Capabilities

- `declarative-browser-profiles` (behavioral): every person who opts in gets the fleet baseline plus their own choices in an existing or new browser profile, without losing browsing state, and stateful data stays manual.
- `declarative-browser-profiles-interface` (interface): the person option, the attachment field and its tag rule, the integration's import, the aspect's layering and platform handling, the guard and the obligation.
  Trust boundary: these judge what the repository declares and what an evaluation reaches, plus the guard's reading of installs.ini at activation. They do not show that Zen applies a policy or pref at runtime, that sync does not change a pref between launches, or that an add-on's AMO listing still exists.

### Modified Capabilities

- `host-user-attachment-interface` (interface): the attachment gains the `zenBrowser` field, which asserts the host's `workstation` tag; `home-manager-integration` imports the aspect for such attachments. This lands after `per-user-mac-defaults`, which modifies the same integration requirement.
- `world-assumptions` (world): designations for browser profiles, plus assumptions about Firefox-family profile selection, downgrade protection, policy delivery on macOS, AMO auto-update, the Zen session writer's id form, sync and Homebrew's update rule.

## Impact

- Code:
  - `modules/home/zen-browser/` (the baseline, the person option in `person.nix`, the mapper, the obligation, the mapper test);
  - `modules/lib/host-users.nix` (the attachment field; the pyrite and stibnite entries);
  - `modules/lib/hosts.nix` (pyrite's `workstation` tag);
  - `modules/system/home-manager-integration.nix` (the import);
  - the new `modules/home/users/crs58/zen-browser.nix` (person data);
  - the new `pkgs/by-name/zen-profile-guard/`;
  - `modules/checks/machines.nix` (`registeredObligations`), and the size-class entries.
- Existing check `pyrite-zen-desktop` is unchanged.
- Hosts: pyrite (home prefs; inventory tag, which changes no role membership) and stibnite (the home gains the Zen files, defaults and guard). No system closure changes beyond those homes.
- No secrets, no clan service, no new flake input.
