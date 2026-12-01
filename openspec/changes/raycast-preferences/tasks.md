## 1. Evidence

- [x] 1.1 Read crs58's live `com.raycast.macos` values and `defaults read-type` on stibnite for the 21 interface keys — verify: every value equals the survey's
- [x] 1.2 In a fresh account on stibnite (Raycast 2.14.1), import the keys and both vendor keys before the first launch; launch, change Pop to Root in Raycast, rewrite the window mode in the preference, relaunch — verify: walkthrough skipped, ⌘Space taken, Spotlight's hotkey 64 `enabled = 0`, `raycast_ManagedLauncherPolicyApplied = 1`, compact window from the seed, Raycast's own change kept, the rewritten preference ignored

## 2. Implementation

- [x] 2.1 Add `modules/home/mac-defaults/raycast.nix` with the 23 keys at `lib.mkDefault` — verify: `nix eval --json` of `home-manager.users.<account>.targets.darwin.defaults."com.raycast.macos"` for every attachment of the four Macs equals crs58's on stibnite
- [x] 2.2 Add the Raycast paragraph to `modules/home/README.md` (Mac preferences) — verify: it names the manual items and argentum's v1 upgrade

## 3. Checks

- [x] 3.1 Compare crs58's live domain with the evaluated keys in value and type — verify: 21 equal; `SkipInitialSetup` and `ReplaceDefaultLauncher` absent until stibnite deploys
- [x] 3.2 Build `checks.aarch64-darwin.darwin-{stibnite,argentum,rosegold}` and `checks.x86_64-linux.{per-user-mac-defaults-obligations,structure-aspect-parts}` — verify: all pass
- [x] 3.3 `openspec validate raycast-preferences --strict` — verify: valid

## 4. Around each Mac's deploy

- [ ] 4.1 After argentum is upgraded to Raycast v2 and deployed, first launch in raquel's or christophersmith's account — verify: no walkthrough, ⌘Space opens Raycast, Spotlight's hotkey 64 `enabled = 0`, compact-mode favourites and pop-to-root as declared (A550, A551)
- [ ] 4.2 After stibnite deploys, crs58 launches Raycast — verify: shortcut, walkthrough state and settings unchanged (D3)
- [ ] 4.3 Before argentum and rosegold deploy, read cameron's Raycast launcher shortcut on each (`defaults read com.raycast.macos raycastGlobalHotkey` as cameron) and whether `raycast_ManagedLauncherPolicyApplied` is present — verify: ⌘Space (`Command-49`), so `ReplaceDefaultLauncher` has nothing to act on (A550); otherwise set both vendor keys to `null` in cameron's record first

## 5. Archive

- [ ] 5.1 Archive this change only after `per-user-mac-defaults` is archived, and recheck then that A549, A550 and A551 are still free in `openspec/specs/world-assumptions/spec.md` and in every open change — verify: `openspec archive raycast-preferences` succeeds and `openspec validate --specs --strict` passes
