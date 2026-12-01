## ADDED Requirements

### Requirement: A new account starts Raycast from crs58's settings

A person who first launches Raycast v2 in their account on a Mac after its deploy SHALL find it without its walkthrough, on ⌘Space with Spotlight's shortcut off, and with crs58's interface choices unless their record sets otherwise.
These are first-launch seeds that stay in the account's store without being the live setting, so a value in a person's record reaches only an account that has not launched Raycast yet.
Depends on A549, A550, and A551 for argentum.

#### Scenario: The people who have not launched Raycast

- **WHEN** christophersmith or raquel on argentum, janettesmith on rosegold, or raquel on blackphos (whose Raycast state is unverified: blackphos was not surveyed) first launches Raycast v2 after their Mac's deploy
- **THEN** no walkthrough is shown, ⌘Space opens Raycast and not Spotlight, and Raycast's window mode, pop-to-root timeout and the other declared choices are crs58's

#### Scenario: A person's record sets a seed after their first launch

- **WHEN** a person's record sets a Raycast value after that person has launched Raycast in an account
- **THEN** the value is written into the account's preference store and Raycast keeps the setting it already holds; the value reaches that person only in an account where they have not launched Raycast yet

#### Scenario: argentum before its upgrade

- **WHEN** argentum still runs Raycast v1
- **THEN** this requirement does not hold there until Raycast is upgraded to v2 by hand (A551)

#### Scenario: Settings that only Raycast's import carries

- **WHEN** a new account's Raycast is read for the hotkey preset, Window Management hotkeys, extensions, snippets, quicklinks or extension logins
- **THEN** it has Raycast's factory state for them, and the person brings them over with Raycast's own import

### Requirement: What a person changes in Raycast stays theirs

A setting a person changes in Raycast SHALL remain as they set it across Raycast's relaunches and their Mac's later deploys, including the settings the fleet seeds.
This depends on A549 and A550.

#### Scenario: A person changes a seeded setting

- **WHEN** a person changes the pop-to-root timeout in Raycast and their Mac deploys again
- **THEN** Raycast keeps the person's value

#### Scenario: Accounts already using Raycast

- **WHEN** stibnite's crs58, cameron on argentum or rosegold, or crs58 on blackphos (unverified: blackphos was not surveyed) launches Raycast after their Mac's deploy
- **THEN** their Raycast shortcut, walkthrough state and settings are as they were before the deploy
