## ADDED Requirements

### Requirement: A549 — Raycast v2 reads its preferences once, at its first launch in an account, then keeps its settings in its own database

It is true of Raycast v2, independent of what this fleet builds, that an account's `com.raycast.macos` preferences set Raycast's settings at its first launch in that account, after which Raycast keeps its settings in its own database, keeping a change made in Raycast and ignoring a changed preference.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Observed on stibnite in a fresh account, Raycast 2.14.1, 2026-12-01

- **WHEN** `raycastPreferredWindowMode = compact` and `popToRootTimeout = 90` were imported before Raycast's first launch, Pop to Root was then changed in Raycast from 90 to 30 seconds, and the window mode was rewritten to `default` in the preference
- **THEN** the first launch showed the compact window; Pop to Root was 30 seconds after a quit and relaunch while the preference still held 90; and the window stayed compact at the next launch

#### Scenario: Raycast reads a preference after its first launch

- **WHEN** a Raycast release applies a changed `com.raycast.macos` preference to an account that has launched it before, at a relaunch or while it runs
- **THEN** this assumption is void; the `per-user-mac-preferences` requirement `What a person changes in Raycast stays theirs` loses its discharge, and every activation would reset what the person set in Raycast to the declared value until the keys are moved to the person's record or removed

#### Scenario: Raycast ignores the preferences at its first launch

- **WHEN** a fresh account's first launch of a Raycast release does not take a declared value, such as the window mode
- **THEN** this assumption is void for that key; the `per-user-mac-preferences` requirement `A new account starts Raycast from crs58's settings` loses its discharge for it

### Requirement: A550 — SkipInitialSetup and ReplaceDefaultLauncher work from the account's own preferences and apply once

It is true of Raycast v2, independent of what this fleet builds, that `SkipInitialSetup` and `ReplaceDefaultLauncher` in an account's own domain make its first launch skip the walkthrough and take ⌘Space from Spotlight, once, as `raycast_ManagedLauncherPolicyApplied` records.
Where Raycast had launched before, this is only believed (vendor page).
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: An account that had already launched Raycast

- **WHEN** the keys first appear in an account that had launched Raycast before, which holds no `raycast_ManagedLauncherPolicyApplied`
- **THEN** the policy is believed to run once at the next launch and change nothing: `SkipInitialSetup` does nothing past the walkthrough, and `ReplaceDefaultLauncher` acts only on the factory ⌥Space; not yet observed

#### Scenario: Observed on stibnite in a fresh account, Raycast 2.14.1, 2026-12-01

- **WHEN** both keys were imported into the account's own domain before Raycast's first launch
- **THEN** Raycast skipped its walkthrough (`raycast_OnboardingSkipped = 1`), answered ⌘Space, set Spotlight's shortcut (symbolic hotkey 64, absent before) to `enabled = 0` and wrote `raycast_ManagedLauncherPolicyApplied = 1`

#### Scenario: The vendor's documentation is read

- **WHEN** Raycast's MDM deployment page (manual.raycast.com/enterprise/mdm-deployment) is read
- **THEN** it documents the keys for configuration profiles, applied once on the first launch after a key is present, with `ReplaceDefaultLauncher` acting only while Raycast is on its factory ⌥Space; the belief about already-launched accounts rests on this page alone, not yet observed

#### Scenario: The keys work only from a configuration profile

- **WHEN** a Raycast release's first launch in a fresh account shows the walkthrough, or leaves Raycast off ⌘Space or Spotlight on it, with both keys in the account's own domain
- **THEN** this assumption is void; the `per-user-mac-preferences` requirement `A new account starts Raycast from crs58's settings` loses its discharge for the walkthrough and the shortcut

#### Scenario: The keys apply again

- **WHEN** an account that already uses Raycast has its walkthrough shown again, or its launcher shortcut or Spotlight's changed, at a launch after the keys are written
- **THEN** this assumption is void; the `per-user-mac-preferences` requirement `What a person changes in Raycast stays theirs` loses its discharge for the launcher shortcut, and the affected person's record sets both keys to `null`

### Requirement: A551 — Raycast v1 is not covered until it is upgraded to v2

It is believed of Raycast, independent of what this fleet builds, that Raycast v1, which argentum runs today, keeps its settings in stores of its own layout and does not take the keys written for v2, so an account on argentum is covered by them only once argentum runs Raycast v2, which its cask does not install by itself because Raycast updates itself.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: none recorded yet; to be observed on argentum before and after its upgrade to Raycast v2, in an account that has not launched Raycast.

#### Scenario: Raycast v1 takes the keys

- **WHEN** Raycast v1's first launch in a fresh account skips its walkthrough or takes a declared value
- **THEN** this assumption is void as a limit, and the manual upgrade is no longer needed for the keys to apply

#### Scenario: argentum still runs Raycast v1

- **WHEN** a person first launches Raycast on argentum while it runs v1
- **THEN** the `per-user-mac-preferences` requirement `A new account starts Raycast from crs58's settings` does not hold for that account, and whether its first launch of v2 after the upgrade still takes the keys is unknown

### Requirement: Designations for Raycast's first launch

The corpus SHALL provide one designation record for each term the Raycast requirements of `per-user-mac-preferences` introduce, recording the term, the phenomenon it denotes and whether that phenomenon is world-only, shared or machine-only, in addition to the records of the requirement `Grounded vocabulary for behavioral requirements`.

#### Scenario: The added designation records are read

- **WHEN** the designation records this requirement adds are read
- **THEN** they are the rows of this table

| Term | Sense | Phenomenon it denotes | Status |
|---|---|---|---|
| Raycast | — | the launcher application people on the Macs open with a keyboard shortcut to search, run commands and manage windows | world-only |
| walkthrough | Raycast | the introductory screens Raycast shows at its first launch in an account unless told to skip them | world-only |
| launcher shortcut | — | the key combination that opens Raycast, or Spotlight, in one account | shared |
| Spotlight | — | macOS's own search, which ⌘Space opens in an account until something turns its shortcut off | world-only |
| first launch | Raycast | the first time Raycast starts in one account, before which it holds no settings of its own for that account | world-only |
| Raycast's import | — | Raycast's own command that brings a person's exported settings and data into an account, run by that person | world-only |
| seeded setting | — | a Raycast setting whose value the fleet writes into an account's preference store for Raycast to take at its first launch there, and which Raycast does not read afterwards | shared |

#### Scenario: A term resolves to two phenomena

- **WHEN** a term in this table is found to denote two phenomena in the repository's vocabulary
- **THEN** it is split into two rows with senses, as the requirement `Grounded vocabulary for behavioral requirements` requires
