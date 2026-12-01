## ADDED Requirements

### Requirement: The mac-defaults aggregate seeds Raycast's first-launch keys

`modules/home/mac-defaults/raycast.nix` SHALL write, through `targets.darwin.defaults."com.raycast.macos"` of `flake.modules.homeManager.mac-defaults`, each at `lib.mkDefault` on its own key, the 23 keys below with crs58's values and types as read on stibnite, and SHALL NOT write `raycastGlobalHotkey` or any onboarding or terms-of-service key.

Trust boundary: evaluated configurations, and crs58's preference store read with `defaults`; whether and when Raycast reads the keys is A549–A551.

#### Scenario: A person's record reaches the keys

- **WHEN** a person's `macDefaults.preferences` or an attachment's `overrides` sets a `com.raycast.macos` key
- **THEN** its value replaces the baseline's, as for every other baseline key, and no person option or obligation clause exists for Raycast

#### Scenario: The keys are read

- **WHEN** `home-manager.users.crs58.targets.darwin.defaults."com.raycast.macos"` is evaluated on stibnite
- **THEN** it is exactly `SkipInitialSetup = true`, `ReplaceDefaultLauncher = true`, `popToRootTimeout = 90`, `raycastShouldFollowSystemAppearance = true`, `raycastPreferredWindowMode = "default"`, `navigationCommandStyleIdentifierKey = "macos"`, `showFavoritesInCompactMode = true`, `quicklinks_enableAutoFillLink = false`, `quicklinks_enableQuickSearch = false`, `fileSearch_fileSearchScope = "kMDQueryScopeComputer"`, `mainWindowCaptureCopyToClipboard = true`, `mainWindowCaptureOpenQuickAccessOverlay = false`, `mainWindowCaptureShowInFinder = false`, `useHyperKeyIcon = false`, `raycastAlternativeEscape = false`, `raycastWindowEscapeKeyBehavior = 0`, `raycastWindowPresentationMode = 0`, `keepWindowVisibleOnResignKey = false`, `raycast_ShowWindowsImmediately = false`, `raycast_NotesHideWhileScreenSharing = false`, `raycast_WindowCacheMode_v2 = "auto"`, `showGettingStartedLink = false` and `faviconProvider = "legacy"`

#### Scenario: Every account gets the same keys

- **WHEN** the same attribute is evaluated for every attachment of stibnite, argentum, rosegold and blackphos
- **THEN** each equals crs58's on stibnite

#### Scenario: crs58's store already holds the values

- **WHEN** crs58's `com.raycast.macos` domain on stibnite is read with `defaults export` and compared with the declared keys in value and type
- **THEN** the 21 keys other than `SkipInitialSetup` and `ReplaceDefaultLauncher` are equal, and those two are absent until stibnite deploys

#### Scenario: The checks pass

- **WHEN** `checks.aarch64-darwin.darwin-<host>` for stibnite, argentum and rosegold, and `checks.x86_64-linux.per-user-mac-defaults-obligations` and `structure-aspect-parts`, are built
- **THEN** each passes and none reports `perUserMacDefaults`
