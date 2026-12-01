## ADDED Requirements

### Requirement: Designations for declarative browser profiles

The corpus SHALL provide one designation record for each term the `declarative-browser-profiles` requirements introduce, recording the term, its sense, the phenomenon it denotes and whether that phenomenon is world-only, shared or machine-only, in addition to the records of the requirement `Grounded vocabulary for behavioral requirements`.

#### Scenario: The added designation records are read

- **WHEN** the designation records this requirement adds are read
- **THEN** they are the rows of this table

| Term | Sense | Phenomenon it denotes | Status |
|---|---|---|---|
| browser | — | the Zen web browser a person uses at a host's panel | world-only |
| browser profile | world | the one collection of a person's browser settings and browsing state that the browser opens for that person's account on one host | shared |
| browser profile | nix | a `programs.zen-browser.profiles.<name>` declaration in a home configuration | machine-only |
| browser choice | — | a setting a person has decided on for their browser: an add-on they keep, a preference, a search engine and its keyword, a container, a workspace's name and icon, a keyboard shortcut, a style rule, a start page | world-only |
| fleet baseline | browser | the browser choices every person who takes the browser on this fleet gets unless they decide otherwise, made for the fleet rather than for one person | world-only |
| browsing state | — | what accumulates in a browser profile from use: open and pinned tabs, history, cookies, saved logins, sync sign-in, add-on data, and add-on enabled or disabled state | world-only |
| add-on | — | a browser extension a person installs from Mozilla's add-on catalogue | world-only |
| adoption | browser profile | a host's existing browser profile becoming the one its declared browser choices apply to, keeping its browsing state | world-only |
| browser opt-in | — | the one statement that a person's account on a host takes the browser with its fleet baseline and that person's browser choices | shared |

#### Scenario: A term resolves to two phenomena

- **WHEN** a term in this table is found to denote two phenomena in the repository's vocabulary
- **THEN** it is split into two rows with senses, as the requirement `Grounded vocabulary for behavioral requirements` requires

### Requirement: A541 — Firefox-family browsers on macOS read enterprise policies from the application's user defaults domain

It is true of Firefox-family browsers on macOS, independent of what this fleet builds, that with `EnterprisePoliciesEnabled` true in the application's defaults domain (`app.zen-browser.zen` for Zen), the browser reads its enterprise policies from that domain at launch, including user-level defaults written without a configuration profile.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: Mozilla's policy templates document macOS policies as `defaults` keys under the bundle id gated by `EnterprisePoliciesEnabled`. The home-manager module writes exactly that for `darwinDefaultsId` (`home-manager` `modules/programs/firefox/mkFirefoxModule.nix:1168-1174` at the locked revision). The zen-browser flake's signed darwin mode relies on it (`hm-module/package.nix` header). [INFERENCE: not yet observed for the Zen 1.25b cask on stibnite; checked by the adoption tasks.]

#### Scenario: Zen ignores user-level policies

- **WHEN** after the first activation on stibnite, `about:policies` in Zen shows no active policies while `defaults read app.zen-browser.zen EnterprisePoliciesEnabled` prints 1
- **THEN** this assumption is void, and the `declarative-browser-profiles` requirement `Every opted-in person gets the fleet baseline` loses its discharge for add-ons on darwin hosts

### Requirement: A542 — A Firefox-family browser refuses to open a profile last used by a newer version of itself

It is true of Firefox-family browsers, independent of what this fleet builds, that a profile whose `compatibility.ini` records a newer application version than the one starting is refused by downgrade protection: the browser warns and offers a new profile, unless the downgrade is explicitly allowed.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: nixpkgs' Firefox wrapper exposes `MOZ_ALLOW_DOWNGRADE` for exactly this protection (`pkgs/applications/networking/browsers/firefox/wrapper.nix:334` at the locked nixpkgs). On 2026-12-01 stibnite's primary profile records `LastVersion=1.25b_20261129013403`, while the zen-browser flake input ships beta 1.24.3b.

#### Scenario: An older build opens a newer profile without complaint

- **WHEN** a Zen build older than a profile's recorded `LastVersion` opens that profile without a downgrade warning
- **THEN** this assumption is void, and the `declarative-browser-profiles-interface` requirement `On darwin the browser application is the host's, not the home's` loses the argument for keeping the Homebrew cask instead of the flake's application

### Requirement: A543 — The zen-browser flake writes a workspace's id with braces and matches existing workspaces by that form

It is true of the zen-browser flake's home-manager module at the locked revision, independent of what this fleet builds, that it writes a declared space's `uuid` as `{<id>}` into `zen-sessions.jsonlz4` and matches existing rows by that written id, so a workspace stored without braces is not matched by its declaration.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: `0xc000022070/zen-browser-flake@8fff5095:hm-module/session/spaces.nix:110` (`uuid = "{${s.id}}"`); the session store upserts by row id (`hm-module/session/store.nix` header). On 2026-12-01 stibnite's `main` workspace is stored as `0108b344-28ca-4eaf-bdef-a9fcdde2efe8` without braces, and the other four with braces. [INFERENCE: the matching rule is read from source; it is checked against a copy of the session file in the adoption tasks.]

#### Scenario: A brace-less workspace is matched by its declaration

- **WHEN** the flake's writer, run against a copy of a session file holding a brace-less workspace, updates that workspace instead of adding a second one
- **THEN** this assumption is void, and the restriction in `declarative-browser-profiles-interface` requirement `Workspaces are declared only by their stored ids` may be lifted

### Requirement: A544 — Which profile a Firefox-family browser opens depends on MOZ_LEGACY_PROFILES

It is true of Firefox-family browsers, independent of what this fleet builds, that without `MOZ_LEGACY_PROFILES` the browser opens its installation's default from `installs.ini` and rewrites `profiles.ini`, and with `MOZ_LEGACY_PROFILES=1` opens the `profiles.ini` profile marked `Default=1`.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: nixpkgs' Firefox `wrapper.nix:330` sets `MOZ_LEGACY_PROFILES=1`; the Homebrew cask is unwrapped. On 2026-12-01 stibnite's `profiles.ini` marks an empty profile `Default=1`, yet Zen opens `Profiles/3vrjsd9j.Default (release)`, its installs' `Default=` in `installs.ini`.

#### Scenario: The cask follows profiles.ini

- **WHEN** the Zen cask, started without `MOZ_LEGACY_PROFILES`, opens the profile marked `Default=1` in `profiles.ini` rather than its install's default in `installs.ini`
- **THEN** this assumption is void, and the `declarative-browser-profiles-interface` requirements `On darwin the browser application is the host's, not the home's` and `The profile guard refuses an activation that would write into a profile the browser does not open` must be re-decided

### Requirement: A545 — Add-ons installed from Mozilla's catalogue update themselves

It is true of a Firefox-family browser, independent of what this fleet builds, that it updates add-ons from addons.mozilla.org on its own schedule whatever URL first installed them, and that a `normal_installed` policy entry installs an absent add-on but does not re-enable one the person disabled.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: Mozilla's `ExtensionSettings` policy documentation (`installation_mode` values). On 2026-12-01 stibnite's add-ons are at versions newer than any declared pin would be (for example Bitwarden 2026.11.0), with Refined GitHub disabled while installed. [INFERENCE: the not-re-enabled half is checked in the adoption tasks.]

#### Scenario: A disabled add-on is re-enabled by its policy entry

- **WHEN** after an activation, an add-on the person had disabled is enabled again while its policy entry says `normal_installed`
- **THEN** this assumption is void, and the `declarative-browser-profiles` requirement `Browsing state survives adoption and every later deploy` loses its discharge for add-on enabled state

### Requirement: A546 — The browser writes prefs.js from user.js at every start

It is true of Firefox-family browsers, independent of what this fleet builds, that at each start the browser applies every preference in the profile's `user.js` over `prefs.js`, so a value changed in the browser's settings, or by sync, holds only until the next start.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: Mozilla's documented preference loading order (defaults, then `prefs.js`, then `user.js`). The home-manager module delivers `settings` as `user.js` (`mkFirefoxModule.nix:1209`).

#### Scenario: A user.js value does not return after a restart

- **WHEN** a pref declared in `user.js` and changed in `about:config` keeps the changed value after the browser restarts
- **THEN** this assumption is void, and the `declarative-browser-profiles` requirement `A person's browser choices follow them` loses its discharge for preferences

### Requirement: A547 — Firefox Sync is signed in on stibnite's primary profile with every engine on

It is true, as observed on 2026-12-01, that the primary Zen profile of crs58 on stibnite is signed in to Firefox Sync with no engine declined, so add-ons and preferences sync with the person's other devices.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: the scenario "Observed on 2026-12-01" quotes the lines read; the inventory that recorded them is kept outside the repository.

#### Scenario: Observed on 2026-12-01

- **WHEN** `~/Library/Application Support/zen/Profiles/3vrjsd9j.Default (release)` was read on stibnite on 2026-12-01, without reading the account file itself
- **THEN** `ls -la` listed `signedInUser.json` (5364 bytes, modified Dec 1 00:00), and `prefs.js` held `user_pref("services.sync.declinedEngines", "");`, `user_pref("services.sync.engine.addresses", true);`, `user_pref("services.sync.engine.creditcards", true);` and `services.sync.addons.lastSync` and `services.sync.prefs.lastSync` entries (values redacted)

#### Scenario: Sync is signed out or an engine is declined

- **WHEN** the profile is signed out of Sync, or its add-ons or preferences engine is declined
- **THEN** this assumption is void, and the risk that sync changes a declared preference between starts no longer applies to that profile

### Requirement: A548 — Homebrew skips an auto-updating cask unless asked greedily

It is true of Homebrew, independent of what this fleet builds, that `brew upgrade` leaves a cask that declares `auto_updates true` at its installed version unless `--greedy` is given, and that the `zen` cask declares `auto_updates true`.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: `brew info --cask zen --json=v2` on stibnite on 2026-12-01 reports `auto_updates=true` at 1.25b; Homebrew's documentation of `--greedy`. The repository's `homebrew.onActivation.upgrade = false` (`modules/darwin/homebrew.nix`) and its `just host upgrade-cask` recipe (`justfiles/host.just:26-28`, `brew upgrade --cask --greedy <cask>`) name the deliberate path.

#### Scenario: A plain brew upgrade moves the zen cask

- **WHEN** a plain `brew upgrade` on a Mac moves the `zen` cask to a newer version
- **THEN** this assumption is void, and the `declarative-browser-profiles-interface` requirement `The fleet baseline` loses the argument that disabling the in-app updater leaves `just host upgrade-cask zen` as the one way Zen changes version on a Mac
