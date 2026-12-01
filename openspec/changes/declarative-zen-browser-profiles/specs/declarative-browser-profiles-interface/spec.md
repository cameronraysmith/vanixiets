## ADDED Requirements

### Requirement: The fleet baseline

`flake.modules.homeManager.zen-browser` (`modules/home/zen-browser/default.nix`) SHALL import `inputs.zen-browser.homeModules.beta`, SHALL name no account, person or host, and SHALL define each baseline key at `lib.mkDefault` priority, exactly as the scenarios list them, exported as `flake.lib.zenBrowserBaseline`, the one source the aspect and the obligation read. It SHALL set no `search`, `containers`, `spaces`, `keyboardShortcuts`, `userChrome` or `mods` value of its own.

#### Scenario: The baseline prefs and policies

- **WHEN** `flake.lib.zenBrowserBaseline` is evaluated
- **THEN** its prefs are:
  - `signon.rememberSignons = false`;
  - `extensions.formautofill.addresses.enabled = false` and `extensions.formautofill.creditCards.enabled = false`;
  - `network.trr.mode = 5` and `doh-rollout.disable-heuristics = true`;
  - `toolkit.legacyUserProfileCustomizations.stylesheets = true`;
  - on darwin only, `app.update.auto = false`.

  Its policies are `DisableTelemetry = true` and `DisableAppUpdate = true`.

#### Scenario: The baseline add-ons

- **WHEN** `flake.lib.zenBrowserBaseline`'s `ExtensionSettings` is evaluated
- **THEN** it holds one entry per baseline add-on decided in design D12:

  | add-on | id | slug |
  |---|---|---|
  | Bitwarden | `{446900e4-71c2-419f-a6a7-df9c091e268b}` | `bitwarden-password-manager` |
  | uBlock Origin | `uBlock0@raymondhill.net` | `ublock-origin` |
  | Foxy Calculator | `{b5267224-4e4f-4f5c-bd35-3b1a79bef84a}` | `foxy-calculator` |
  | Paperpile | `firefox-production@paperpile.com` | `paperpile-addon` |
  | Raindrop.io | `jid0-adyhmvsP91nUO8pRv0Mn2VKeB84@jetpack` | `raindropio` |
  | Dark Reader | `addon@darkreader.org` | `darkreader` |
  | DownThemAll! | `{DDC359D1-844A-42a7-9AA1-88A850A938A8}` | `downthemall` |

  Each entry is `{ install_url = "https://addons.mozilla.org/firefox/downloads/latest/<slug>/latest.xpi"; installation_mode = "normal_installed"; }`

#### Scenario: A home with no person choices

- **WHEN** `programs.zen-browser.profiles.default` and `programs.zen-browser.policies` are evaluated for a fixture home of a person whose `zenBrowser` is empty
- **THEN** they hold exactly the baseline, `search.engines`, `containers` and `spaces` are empty, and `keyboardShortcuts` is `[ ]`

#### Scenario: No account in the shared module

- **WHEN** `rg -n 'crs58|cameron|stibnite|pyrite|v390cpau|3vrjsd9j' modules/home/zen-browser` runs
- **THEN** it finds nothing

### Requirement: Person data lives on the person entity

`modules/home/zen-browser/person.nix` SHALL declare `flake.users.<account>.zenBrowser` by re-declaring `options.flake.users` as `attrsOf (submodule { options.zenBrowser = …; })`, with the fields the scenarios list, all defaulting to empty or null. A person's values SHALL be written only in `modules/home/users/<account>/zen-browser.nix`.
The option's `apply` SHALL assert the key rules of the scenario "Keys are asserted", since `attrsOf` cannot type keys.

#### Scenario: The fields have their types

- **WHEN** the `zenBrowser` submodule is read
- **THEN** it declares:
  - `extensions : attrsOf (strMatching "[a-z0-9][a-z0-9-]*")`, the AMO slug keyed by add-on id;
  - `settings : attrsOf (oneOf [ bool int str ])`;
  - `search : submodule { default : nullOr str; aliases : attrsOf str; hidden : listOf str; engines : attrsOf (submodule { name; url; alias; }); }`;
  - `containers : attrsOf (submodule { id : ints.positive; color : enum of Firefox's nine colours; icon : enum of its thirteen icons; })`;
  - `spaces : attrsOf (submodule { id : lowercase UUID without braces; icon : nullOr str; position : ints.unsigned; container : nullOr ints.positive; })`;
  - `keyboardShortcuts : listOf (submodule { id; key : nullOr str; modifiers : listOf (enum [ "accel" "alt" "control" "meta" "shift" ]); disabled : bool; })`;
  - `userChrome : lines`;
  - `homepage : nullOr str`

#### Scenario: Keys are asserted

- **WHEN** the `apply` of `zenBrowser` runs
- **THEN** it fails for:
  - an `extensions` key that is neither `{<36 hex or dash>}` nor `<name>@<domain>`;
  - a `settings` key in the refused class: one that begins with `services.sync.` or `identity.`, one that begins with `signon.` and is not `signon.rememberSignons`, or one that contains `token`, `password` or `secret`

#### Scenario: Malformed person data fails evaluation

- **WHEN** a throwaway tree sets, one at a time, an add-on id key `not an id`, a space id `main`, a container colour `grey`, and a setting `services.sync.username`, then evaluates `flake.users.<account>.zenBrowser`
- **THEN** each evaluation fails naming the account and the field, and `builtins.tryEval` of the same read returns `success = false` (A301)

#### Scenario: crs58's data reproduces today's declared values

- **WHEN** `flake.lib.zenBrowserProfile flake.users.crs58.zenBrowser` is evaluated
- **THEN**:
  - its extensions are the current module's 12 entries minus the seven baseline ones: Refined GitHub, Violentmonkey, Mergify, Hackertab and Bitly;
  - its search engines, aliases, hidden list and default equal the current module's;
  - its keyboard shortcuts equal the current module's 18 entries;
  - its userChrome equals the current module's

#### Scenario: Compact mode is off at startup on both of crs58's hosts

- **WHEN** `programs.zen-browser.profiles.default.settings."zen.view.compact.enable-at-startup"` is read for stibnite's crs58 home and pyrite's cameron home
- **THEN** both are false, pyrite's changes from true at the parent revision, and neither attachment's `overrides` sets it

### Requirement: Three layers, least to most specific

The aspect SHALL apply `flake.lib.zenBrowserProfile (flake.users.${flake.lib.accountOf config.home.username}.zenBrowser)` to `programs.zen-browser.profiles.default` and `programs.zen-browser.policies.ExtensionSettings` at `lib.mkOverride 900`, over the baseline at `lib.mkDefault`. A pair's exceptions SHALL be written only in that attachment's `overrides`, at normal priority. The mapper SHALL write search, homepage, containers and spaces only as the scenarios state.

#### Scenario: Conditional writes

- **WHEN** the mapper output is read for fixture persons
- **THEN** `search.force` is true exactly when the person declares a search engine, alias, hidden engine or default; `containersForce` and `spacesForce` are false; and `browser.startup.homepage` with `browser.startup.page = 1` are set exactly when `homepage` is non-null

#### Scenario: Each layer beats the one below

- **WHEN** a fixture person sets `settings."network.trr.mode" = 2`, and a fixture pair of that person sets it to 3 in `overrides`
- **THEN** the pair's home has 3, another home of the same person without that override has 2, and a person without the setting has 5

#### Scenario: Alias accounts share one record

- **WHEN** `programs.zen-browser.profiles.default.settings` is read for pyrite's cameron home and stibnite's crs58 home
- **THEN** the two are equal except for platform-keyed baseline keys (`app.update.auto` on darwin) and keys a pair's `overrides` set

### Requirement: The opt-in is a field of the host-user attachment

A non-null `zenBrowser` on a host-user attachment SHALL be the only way a home receives `flake.modules.homeManager.zen-browser`, through `flake.attachmentFieldParts.zenBrowser`, which also sets `programs.zen-browser.profiles.default.path` to `profilePath`. The field's `apply` SHALL fail, naming host, account and tags, when the host's `tags` are null or lack `"workstation"`. No person's `aggregates` SHALL contain the aspect.

#### Scenario: The opted-in pairs

- **WHEN** the attachments with a non-null `zenBrowser` are listed
- **THEN** they are pyrite `cameron` with `"v390cpau.Default Profile"` and stibnite `crs58` with `"3vrjsd9j.Default (release)"`, each home's `profiles.default.path` equals its `profilePath`, and both hosts' tags contain `workstation`

#### Scenario: A server cannot opt in

- **WHEN** a throwaway tree sets `magnetite.users.cameron.zenBrowser.profilePath = "x"`
- **THEN** evaluating that attachment fails naming `flake.fleet.hosts.magnetite.users.cameron.zenBrowser` and magnetite's tags

#### Scenario: Servers have no Zen

- **WHEN** `programs.zen-browser.enable or false` is read for cameron's home on magnetite and for crs58's standalone homes
- **THEN** it is false

### Requirement: On darwin the browser application is the host's, not the home's

On a darwin home the aspect SHALL set `programs.zen-browser.package = null` and disable the profiles.ini `home.file` entry with `lib.mkForce false`, leaving Zen's installation to the `zen` cask of `darwin.base-homebrew` and its policies to `targets.darwin.defaults."app.zen-browser.zen"` (A541, A542, A544). On a Linux home it SHALL leave the vendored module's wrapped `zen-beta` package and its home-manager-owned profiles.ini in place.

#### Scenario: stibnite's home installs no Zen

- **WHEN** `home-manager.users.crs58` of `darwinConfigurations.stibnite` is evaluated
- **THEN** `programs.zen-browser.finalPackage` is null, no `home.packages` entry has a name starting with `zen`, the profiles.ini `home.file` entry is disabled, and `targets.darwin.defaults."app.zen-browser.zen".EnterprisePoliciesEnabled` is true

#### Scenario: pyrite's home keeps one wrapped Zen

- **WHEN** `checks.x86_64-linux.pyrite-zen-desktop` and pyrite's machine check are built
- **THEN** they pass unchanged

### Requirement: Only declared files and rows are written

An activation on an adopted profile SHALL write only the files and rows the scenario lists, and a pre-existing file that home-manager would replace by a link SHALL be moved aside with the suffix `before-home-manager` (`system/home-manager-integration.nix`).

#### Scenario: What an activation may write

- **WHEN** the writes of an activation into a profile are listed
- **THEN** they are at most:
  - `user.js`;
  - `chrome/userChrome.css` when the person declares `userChrome`;
  - `search.json.mozlz4` when the person declares search;
  - `containers.json` when the person declares containers;
  - on Linux, `profiles.ini`;
  - the declared entries of `customKeys.json`;
  - the declared space rows of `zen-sessions.jsonlz4`

#### Scenario: The files home-manager links into stibnite's profile

- **WHEN** the `home.file` targets under `Library/Application Support/Zen` of stibnite's crs58 home are listed
- **THEN** they are the profile directory's `.keep`, `user.js`, `chrome/userChrome.css` and `search.json.mozlz4`, and nothing else

### Requirement: Workspaces are declared only by their stored ids

A person's `spaces` entry SHALL use the id under which the browser already stores that workspace. A workspace stored without braces SHALL NOT be declared until a run of the vendored session writer against a copy of the profile's session file shows that it updates rather than duplicates that workspace (A543).

#### Scenario: The writer is run against a copy

- **WHEN** the vendored writer is run with crs58's four braced workspaces declared, against a copy of stibnite's `zen-sessions.jsonlz4`
- **THEN** the copy still holds exactly five workspaces, with the same tab, pin, essential and folder counts as before

### Requirement: The profile guard refuses an activation that would write into a profile the browser does not open

`pkgs/by-name/zen-profile-guard` SHALL provide a program, taking a config root and a profile path, that writes nothing and exits as the scenario states. It SHALL have `testSizes` entries for `package-zen-profile-guard` on `x86_64-linux` and `aarch64-darwin`. On darwin homes the aspect SHALL run it as a home-manager activation step ordered before `checkLinkTargets`.

#### Scenario: The guard's fixtures

- **WHEN** `checks.x86_64-linux.zen-profile-guard` runs the program against a root whose installs.ini has a section with `Default=Profiles/<path>`, one naming only another path, and one with no installs.ini
- **THEN** the first exits 0; the second exits non-zero, printing every `Default=` it found; the third exits 0 with a warning; and the check fails if the second exits 0

### Requirement: The browser obligation

`flake.lib.zenBrowserObligations.failures` (`modules/home/zen-browser/obligations.nix`) SHALL be registered as `fleetObligations.zenBrowserObligations` and in `registeredObligations` of `modules/checks/machines.nix`. It SHALL judge each attachment with a non-null `zenBrowser` on a checked host, failing with one message per broken clause the scenario lists. Its fixtures and one mutant per clause SHALL be one `flake.lib.mkJudgeCheck` check, `checks.x86_64-linux.zen-browser-obligations`.

#### Scenario: The clauses

- **WHEN** the obligation judges a home
- **THEN** it fails when:
  - a `flake.lib.zenBrowserBaseline` extension id is missing from `policies.ExtensionSettings`;
  - a baseline pref's winning definition comes from neither the aspect's baseline, the person mapping, nor the pair's `overrides`;
  - `DisableAppUpdate` is not true, or, on darwin, `app.update.auto` is not false;
  - on darwin, `finalPackage` is not null or the profiles.ini entry is enabled;
  - on Linux, `finalPackage`'s name is not `zen-beta`;
  - `profiles.default.path` differs from the attachment's `profilePath`;
  - a final `settings` name falls in the refused class of `Person data lives on the person entity`

#### Scenario: Each clause has a mutant, and a pair override passes

- **WHEN** `checks.x86_64-linux.zen-browser-obligations` is built
- **THEN** the clean fixture yields no failure, a fixture whose pair `overrides` changes a baseline pref yields no failure, and each mutant yields exactly one failure naming its clause

### Requirement: Trust boundary of the browser-profile interface

The option types, `apply` assertions, mapper test, obligation and guard fixture check SHALL be read as judging only what the repository declares and what an evaluation reaches. The guard SHALL be read as judging only installs.ini at activation time.

#### Scenario: What the interface does not show

- **WHEN** the interface's guarantees are relied on
- **THEN** they do not show:
  - that Zen applies a delivered pref or policy at runtime (A541, A546);
  - that sync does not change a declared pref between starts (A547);
  - that an AMO slug still resolves, or that a `normal_installed` entry leaves a disabled add-on disabled (A545);
  - that the profile on disk is the one a darwin account will open after Zen's next profile-selection change;
  - that a darwin account which never launched Zen will open the declared directory (the guard only warns there)
