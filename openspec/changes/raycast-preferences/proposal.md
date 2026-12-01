## Why

Raycast is crs58's launcher on stibnite: ⌘Space, his window and capture choices, no walkthrough.
The other people on the Macs (christophersmith and raquel on argentum, janettesmith on rosegold) have never launched Raycast, and neither, unverified because blackphos was not surveyed, has raquel on blackphos; so their first launch would show the walkthrough, keep Spotlight on ⌘Space and Raycast on ⌥Space, and start from Raycast's factory settings.
The `per-user-mac-defaults` aspect already writes Mac preferences into every attached account, so Raycast's starting point can be one more set of keys in it.

## What Changes

**Raycast's first-launch settings**
- From: no `com.raycast.macos` keys are written for anyone; crs58's settings exist only in his own account.
- To: `modules/home/mac-defaults/raycast.nix` writes 23 keys into `com.raycast.macos` for every attached account on every Mac, each at `lib.mkDefault`: crs58's 21 interface choices (pop-to-root timeout, appearance, window mode and presentation, navigation style, favourites, quicklink and file-search behaviour, window capture, escape handling, window caching, the getting-started link, the favicon provider) with his values and types, plus Raycast's own `SkipInitialSetup` and `ReplaceDefaultLauncher`.
- Impact: an account that launches Raycast v2 for the first time after its Mac deploys skips the walkthrough, gets ⌘Space with Spotlight's shortcut turned off, and starts from crs58's choices. Raycast keeps its settings in its own database from then on, so a later change a person makes in Raycast stays theirs and a later activation does not undo it. crs58's 21 values on stibnite already equal the declared ones.

**What stays manual**
- `modules/home/README.md` gains a paragraph: the hotkey preset, Window Management hotkeys, extensions, snippets, quicklinks and extension logins come over only through Raycast's own export and import, by each person; argentum's Raycast v1 has to be upgraded to v2 by hand before the keys mean anything there.

Not changed: the person record (`flake.users.<account>.macDefaults.preferences` already reaches `com.raycast.macos`), the `perUserMacDefaults` obligation and its clauses, `raycastGlobalHotkey` and every onboarding or terms-of-service key (not written).

## Capabilities

### Modified Capabilities
- `per-user-mac-preferences` (stratum: behavioral): a person who first launches Raycast on any Mac starts from crs58's Raycast settings with Raycast on ⌘Space and no walkthrough, and what they change in Raycast afterwards stays theirs.
- `per-user-mac-preferences-interface` (stratum: interface): the `mac-defaults` aggregate's `com.raycast.macos` keys, their values, types and priority, and the keys it does not write. Trust boundary: evaluated configurations and the preference store read back as an account's own; not whether or when Raycast reads a key, which is A549–A551, and nothing about Raycast's database.
- `world-assumptions` (stratum: world): new assumptions A549 (Raycast v2 reads the keys once, at its first launch in an account, then owns its settings in its database), A550 (`SkipInitialSetup` and `ReplaceDefaultLauncher` work from the account's own preferences and apply once; believed harmless for accounts that launched Raycast before) and A551 (Raycast v1 is not covered until upgraded), and designations for Raycast's first launch (Raycast, walkthrough, launcher shortcut, Spotlight, first launch, Raycast's import, seeded setting).

## Impact

- Code: `modules/home/mac-defaults/raycast.nix` (new).
- Docs: `modules/home/README.md` (Mac preferences).
- Hosts: each Mac changes when it next deploys: stibnite, blackphos, argentum and rosegold. crs58 and cameron, who already use Raycast, should see no change: crs58's 21 interface values on stibnite equal the declared ones, cameron's were not compared, and in both accounts Raycast no longer reads these keys (A549); the launcher policy most likely runs once at their next launch, and `ReplaceDefaultLauncher` acts only on the factory launcher shortcut, which crs58 does not use and cameron's is read for before his Macs deploy (A550).
- Specs: the `per-user-mac-defaults` change's interface requirement `The mac-defaults home aggregate writes the per-account keys` no longer counts the written pairs or lists their domains; 121 stays only in its identity comparison of the historical move.
