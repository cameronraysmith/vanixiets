## Context

crs58 runs Raycast 2.14.1 on stibnite as his launcher. Raycast keeps its state in two places: the `com.raycast.macos` preference domain (the launcher shortcut string, about twenty interface choices, onboarding flags, caches and window frames) and its own SQLCipher databases under `~/Library/Application Support/com.raycast.macos/`, keyed from the account's login keychain. The hotkey preset, Window Management hotkeys, extensions, snippets, quicklinks, aliases and favourites are only in the databases; Raycast's Export and Import Settings & Data is the only way to carry them between accounts.

The other accounts on the Macs have never launched Raycast (christophersmith and raquel on argentum, janettesmith on rosegold; blackphos was not reachable for the survey). argentum still runs Raycast v1 (1.104.39), whose stores have another layout; its cask is `auto_updates`, so `brew bundle` leaves the version to Raycast's own updater.

Raycast's MDM page documents `SkipInitialSetup` and `ReplaceDefaultLauncher` for configuration profiles, applied once on the first launch after they are present, with `ReplaceDefaultLauncher` acting only while Raycast is on its factory ⌥Space.

Observed on stibnite in a fresh account, Raycast 2.14.1, 2026-12-01, with crs58's 21 interface keys plus the two vendor keys imported into the account's own domain before the first launch:

- the first launch skipped the walkthrough (`raycast_OnboardingSkipped = 1`), took ⌘Space, set Spotlight's symbolic hotkey 64 to `enabled = 0` and wrote `raycast_ManagedLauncherPolicyApplied = 1`;
- a seeded `raycastPreferredWindowMode = compact` gave a compact window;
- Pop to Root changed in Raycast from 90 to 30 seconds stayed 30 across a quit and relaunch while the preference still said 90, and the window mode rewritten to `default` in the preference was ignored at the next launch.

So the preferences are first-launch seeds: Raycast copies them into `settings_v2.db` and reads the database afterwards (A549, A550).

## Decisions

### D1. The seed is more keys in the `mac-defaults` aggregate

- **Choice**: `modules/home/mac-defaults/raycast.nix` assigns into `flake.modules.homeManager.mac-defaults` the domain `com.raycast.macos`, each key `lib.mkDefault`, as `app-prefs.nix` does for Helium, Codex and VoiceInk.
- **Boundary**: first-party module over home-manager's vendored `targets.darwin.defaults` writer, which only imports and writes.
- **Why**: the aggregate already reaches every attached account on every Mac through `flake.darwinHomeParts`, and the person's `macDefaults.preferences` and the attachment's `overrides` already reach any key of a freeform domain, so no new person option, home part or obligation clause is needed.

### D2. Which keys

- **Choice**: crs58's 21 interface keys with his live values and types (read with `defaults read` and `defaults read-type` on stibnite on 2026-12-01; all equal to the survey's), plus `SkipInitialSetup = true` and `ReplaceDefaultLauncher = true`.
- **Not written**: `raycastGlobalHotkey` (the launcher comes through `ReplaceDefaultLauncher`, which also turns Spotlight's shortcut off; v2 keeps the shortcut in its database), onboarding flags and `raycast_WelcomeTosAccepted` (writing them would accept the terms of service on a person's behalf), window frames, caches, analytics, migration markers and folder grants, which are per machine or Raycast's own.
- **Boundary**: source-versus-delivered: the keys are delivered into each account's preference store; Raycast's database is not touched.

### D3. Writing on every activation is harmless after the first launch

- **Choice**: the keys are written at every activation, like every other baseline key, with no first-launch guard.
- **Why**: Raycast ignores the domain once it has launched in an account (A549) and records the vendor keys as applied (A550), so the rewrite changes nothing a person sees, and a person's own changes in Raycast stay theirs. The keys are seeds, not settings: they stay in the account's preference store without being Raycast's live setting, so a value in a person's record reaches only an account that has not launched Raycast yet. This differs from the other domains, where the fleet's value returns at the next deploy unless the person sets it in their record.
- **For crs58 and cameron**: Raycast already runs in their accounts, which hold no `raycast_ManagedLauncherPolicyApplied` (crs58's on stibnite read on 2026-12-01). The launcher policy applies once at the first launch after the keys appear, so it most likely runs once at their next launch, and is believed harmless (A550): `SkipInitialSetup` does nothing past the walkthrough, and `ReplaceDefaultLauncher` acts only on the factory ⌥Space, while crs58 is on ⌘Space (`raycastGlobalHotkey = Command-49`). cameron's hotkey on argentum and rosegold is read before those Macs deploy (task 4.3). crs58's 21 interface values equal the declared ones.

### D4. What stays manual

`modules/home/README.md` names it: the hotkey preset, Window Management hotkeys, extensions, snippets, quicklinks and extension logins, through each person's own export and import; and argentum's upgrade from Raycast v1 to v2, by hand, before the keys can apply there (A551).

## Risks / Trade-offs

- A person who launches Raycast before their Mac deploys gets Raycast's factory settings and keeps them; the keys do not reach an account that has already launched (A549).
- A Raycast release that reads the preferences again after the first launch would make every deploy reset what people set in Raycast (A549, `Raycast reads a preference after its first launch`).
