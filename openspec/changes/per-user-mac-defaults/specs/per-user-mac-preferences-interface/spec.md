## ADDED Requirements

### Requirement: The mac-defaults home aggregate writes the per-account keys

`flake.modules.homeManager.mac-defaults` (`modules/home/mac-defaults/`) SHALL write the `(domain, key)` pairs nix-darwin formerly wrote for the primary user, through `targets.darwin.defaults` only, each at `lib.mkDefault` on its own key, never on a whole domain, and SHALL NOT set `targets.darwin.currentHostDefaults` save for the modifier mappings below.

Trust boundary: what home-manager is asked to import; the vendored writers' behaviour is the scenario below; per-account storage is A409.

#### Scenario: The vendored writers only write

- **WHEN** home-manager `54f903fd` `modules/targets/darwin/user-defaults/default.nix` and nix-darwin `594c680c` `modules/system/defaults-write.nix` are read, here and at each input bump
- **THEN** they issue only `defaults import` and `defaults write`, never `defaults delete`

#### Scenario: Keys whose home-manager option differs from the stored key

- **WHEN** the global and Finder domains are read
- **THEN** `AppleMetricUnits` is under the domain name `"-g"` as integer `0` and absent from `NSGlobalDomain`, and `com.apple.finder` holds `ShowPathbar` and no `ShowPathBar`

#### Scenario: VoiceInk's exported settings

- **WHEN** `modules/home/mac-defaults/` is listed
- **THEN** `voiceink-settings.json` is beside `app-prefs.nix`, which writes the VoiceInk keys

### Requirement: Keyboard modifier mappings are the one current-host write

`keyboard-modifier-mappings.nix` SHALL write each entry of the person's `macDefaults.keyboardModifierMappings`, at `lib.mkOverride 900` with no baseline, to `targets.darwin.currentHostDefaults.NSGlobalDomain."com.apple.keyboard.modifiermapping.<name>"` as `HIDKeyboardModifierMappingSrc`/`Dst` integer pairs in the person's order.

macOS keeps these remaps only in the current-host store, and activation overwrites a change made in System Settings.

#### Scenario: Only modifier mappings are written to the current host

- **WHEN** `home-manager.users.<account>.config.targets.darwin.currentHostDefaults` is evaluated for crs58 on stibnite and blackphos and cameron on argentum and rosegold
- **THEN** its only non-null key is `NSGlobalDomain."com.apple.keyboard.modifiermapping.12951-6505-0"`, holding crs58's five Moonlander pairs in his order, and its rendering with `lib.generators.toPlist { escape = true; }` equals, for that key, `defaults -currentHost export -g -` read on stibnite as crs58 before the change (same order, `<integer>` values)

#### Scenario: Observed on stibnite in a test account, 2026-12-01

- **WHEN** the five Moonlander pairs, in reverse order, are imported with home-manager's command (`defaults -currentHost import NSGlobalDomain <file>`, run as the account) into a logged-out account while crs58 holds the console, and that account then takes the console by fast user switching
- **THEN** the Moonlander's `HIDKeyboardModifierMappingPairs` (ioreg) keep crs58's order after the import, show the imported order within 2 s of the switch and keep it, and show crs58's order again when crs58 takes the console back; the import leaves the account's other current-host keys unchanged; no replug is needed

#### Scenario: A person without modifier mappings writes no current-host key

- **WHEN** `home-manager.users.raquel.config.targets.darwin.currentHostDefaults` is evaluated on argentum
- **THEN** it has no non-null key, and raquel's `home.activation.setDarwinDefaults` runs no `defaults -currentHost` command

### Requirement: The darwin home parts are a declared list appended by the integration

`flake.darwinHomeParts` SHALL be a top-level option of type `listOf str`, declared in `modules/system/home-manager-integration.nix`, to which `mac-defaults` contributes `[ "mac-defaults" ]`, and the darwin branch of the integration SHALL import `map (n: flake.modules.homeManager.${n}) config.flake.darwinHomeParts` into every attachment's home, after `flake.users.<account>.modules` and before `extraImports` and `overrides`, without naming any part itself.

#### Scenario: The homes of the four Macs are read

- **WHEN** `options.vanixiets.macDefaults` is looked up in each `home-manager.users.<account>` of stibnite, argentum, rosegold and blackphos
- **THEN** it exists for every attachment of each, and for no Omnigent worker home; no standalone `homeConfigurations` entry has it

#### Scenario: A new person is attached

- **WHEN** a throwaway tree adds one attachment for an existing `flake.users` key to a darwin host and nothing else
- **THEN** that account's home on the host imports `mac-defaults`

#### Scenario: The integration names no part

- **WHEN** `modules/system/home-manager-integration.nix` is searched for `mac-defaults`
- **THEN** it is not found; the part reaches homes only through `flake.darwinHomeParts`

#### Scenario: Two features each contribute a part

- **WHEN** a throwaway tree adds a second file contributing `flake.darwinHomeParts = [ "probe-part" ]` together with a `flake.modules.homeManager.probe-part`
- **THEN** the flake evaluates without a "defined multiple times" error, `flake.darwinHomeParts` holds both names, and every attachment's home on each of the four Macs imports both `mac-defaults` and `probe-part`

### Requirement: The person entity carries a typed macDefaults attribute

`modules/home/mac-defaults/person-options.nix` SHALL declare `flake.users.<account>.macDefaults` by re-declaring `options.flake.users` as `attrsOf (submodule { options.macDefaults = …; })`, with `dockApps`, `preferences` and `keyboardModifierMappings`; values SHALL live in `modules/home/users/<account>/mac-defaults.nix`; `meta` SHALL gain nothing; `mac-defaults` SHALL read the person as `flake.users.${flake.lib.accountOf config.home.username}`.

#### Scenario: The option types and defaults

- **WHEN** `options.flake.users.<account>.macDefaults` is read
- **THEN** `dockApps` is `nullOr (listOf (enum (attrNames flake.lib.macApplications)))` with default `null`, `preferences` is a `deferredModule` with default `{ }`, whose option space is home-manager's `targets.darwin.defaults` submodule (`opts-allhosts.nix` at the locked input), and `keyboardModifierMappings` is an `attrsOf (listOf (submodule { Src; Dst; }))` with default `{ }`, whose names match `[0-9]+-[0-9]+-0` and whose `Src` and `Dst` are TN2450 keyboard-page usages (`0x700000000` + a usage up to `0xFF`) or Fn (`0xFF00000003`)

#### Scenario: A modifier mapping outside the type

- **WHEN** a throwaway person's `keyboardModifierMappings` is named `12951-6505` or holds a pair whose `Src` is `57`
- **THEN** evaluating that person's record fails, naming the offending name (the option's `apply`) or value (the type of `Src` and `Dst`)

#### Scenario: The lists are read

- **WHEN** `flake.lib.dockAppsOf <account>` is evaluated for crs58, christophersmith, raquel and janettesmith, and for `flake.lib.accountOf "cameron"`
- **THEN** crs58 (set in `modules/home/users/crs58/mac-defaults.nix`) and cameron hold the 27 names in their former order, and the other three hold the 19 names of `flake.lib.macDockDefaultApps`

#### Scenario: One rule for an unset Dock list

- **WHEN** the modules reading a person's Dock list are searched
- **THEN** `mac-defaults` and `base-mac-dock-apps` both call `flake.lib.dockAppsOf` (defined in `modules/lib/mac-applications.nix`), and no other code tests `macDefaults.dockApps` for `null`

#### Scenario: A preference of the wrong type in a typed domain

- **WHEN** a throwaway person's `macDefaults.preferences` sets `NSGlobalDomain.AppleMeasurementUnits = 3`
- **THEN** evaluating that person's home fails on home-manager's type for that option

#### Scenario: Freeform domains are not type-checked

- **WHEN** a person's `preferences` sets a key in a domain or under a key home-manager does not declare (an application domain such as `net.imput.helium`, the `"-g"` domain, or an undeclared key of a typed domain)
- **THEN** it is accepted under `opts-allhosts.nix`'s `freeformType = attrsOf (attrsOf anything)` without a type check, and only home-manager's declared options are checked

### Requirement: Each person can override any key the aspect writes

Every key `mac-defaults` writes SHALL be settable for one person through that person's `macDefaults.preferences`, at `lib.mkOverride 900`; a key the person defines as `null` SHALL be left unwritten for that person.

#### Scenario: Every baseline key is overridable

- **WHEN** a throwaway person's `preferences` sets every pair the aggregate writes to another value of its type
- **THEN** that person's evaluated `targets.darwin.defaults` holds the person's value for each, and crs58's holds the baseline's

#### Scenario: A person leaves a key alone

- **WHEN** a person's `preferences` defines `NSGlobalDomain."com.apple.swipescrolldirection" = null`
- **THEN** that person's evaluated value for it is `null` and home-manager writes no value for it

### Requirement: The priority ladder replaces lists layer by layer

`mac-defaults` SHALL write baseline values at `lib.mkDefault`, person values (`dockApps` paths and `preferences` keys) at `lib.mkOverride 900`, and leave the attachment's `overrides` at normal priority, so that each layer replaces the one below instead of concatenating with it.

#### Scenario: A person's Dock list replaces the baseline

- **WHEN** a throwaway person sets `dockApps = [ "zen" "slack" ]`
- **THEN** that person's evaluated `com.apple.dock.persistent-apps` is exactly the two tiles for Zen and Slack, in that order

#### Scenario: An override replaces the person's list

- **WHEN** that person's attachment also sets `overrides.targets.darwin.defaults."com.apple.dock".persistent-apps = [ "/Applications/Helium.app" ]`
- **THEN** the evaluated `persistent-apps` on that host is exactly the one Helium tile

### Requirement: The Mac application table

`flake.lib.macApplications` (`modules/lib/mac-applications.nix`) SHALL map each application any Dock list names to a path and exactly one provider, and `flake.lib.macDockDefaultApps` SHALL be defined beside it.

#### Scenario: The table is read

- **WHEN** `flake.lib.macApplications` is evaluated
- **THEN** it holds crs58's 27 applications and `google-chrome` (`/Applications/Google Chrome.app`, cask `google-chrome`), each `{ path; provider; }` with `provider` one of `{ cask = <Homebrew cask name>; }`, `{ mas = <homebrew.masApps name>; }` or `{ system = true; }`, the `system` paths start with `/System/`, and the 27 paths are those nix-darwin wrote before

### Requirement: A Mac installs the cask providers of its people's Dock lists

`flake.modules.darwin.base-mac-dock-apps` (`modules/darwin/mac-dock-apps.nix`, in `flake.lib.darwinBaseParts`) SHALL add to `homebrew.casks` the cask of every `cask`-provided application in `flake.lib.dockAppsOf (accountOf a)` for every attachment `a` of the host, and SHALL NOT add Mac App Store applications.
`base-package-order`'s Brewfile `apply` SHALL collapse identical entries to one and SHALL fail evaluation, naming the entry, on two same-named entries that differ in any option.

#### Scenario: The Brewfiles are read

- **WHEN** `homebrew.casks` names are evaluated for the four Macs at the parent revision and at the change
- **THEN** argentum, rosegold and blackphos gain exactly `google-chrome`, stibnite's are unchanged, and no name appears twice on any Mac

#### Scenario: Two same-named casks disagree

- **WHEN** a throwaway host declares `{ name = "zen"; greedy = true; }` besides the base list's plain `zen`
- **THEN** evaluating its Brewfile fails naming `zen`

#### Scenario: A docked Mac App Store application is missing

- **WHEN** a person's Dock names a `mas`-provided application that the host's `homebrew.masApps` lacks
- **THEN** the `perUserMacDefaults` obligation's clause 4 fails; installing it is a `masApps` entry, since every `mas` provider in the table is already in the base list

### Requirement: The Dock restarts only when its preferences change

`mac-defaults` SHALL add `home.activation.restartDockOnChange`, after `setDarwinDefaults`, which restarts the account's own Dock only when the store path of the rendered `com.apple.dock` plist differs from the one recorded in `$XDG_STATE_HOME/vanixiets/dock-plist`, and then records the new path.

Trust boundary: the step only signals the account's own Dock process; whether the Dock then shows the list is A410.

#### Scenario: The step's text is read

- **WHEN** `home-manager.users.crs58.config.home.activation.restartDockOnChange` is evaluated on stibnite
- **THEN** it is ordered after `setDarwinDefaults`, names the dock plist's store path, and its only process signal is `run /usr/bin/killall -q Dock`, tolerating no running Dock

### Requirement: nix-darwin writes only system-wide settings

`flake.modules.darwin.base-system-defaults` SHALL be defined in the one file `modules/darwin/system-defaults.nix` and SHALL set only `system.defaults.loginwindow`, `system.defaults.SoftwareUpdate` and `system.startup.chime`, with their former values; no darwin module SHALL set another `system.defaults` option. `system.primaryUser` SHALL stay set, for its other readers.

#### Scenario: The primary user's requirements are read

- **WHEN** `system.requiresPrimaryUser` is evaluated for each of the four Macs
- **THEN** it holds no element starting `system.defaults.`, and still holds `homebrew.enable` and `launchd.user.agents.secure-input-watch`

#### Scenario: The other readers of the primary user

- **WHEN** the modules reading `config.system.primaryUser` are listed
- **THEN** they include Homebrew and its `mas` installs, nix-darwin's `launchd.user.agents`, the sudo rule in `modules/darwin/base-essentials.nix`, colima's `DOCKER_HOST` in `modules/darwin/colima.nix` and the omnigent host's default account in `modules/darwin/omnigent-host.nix`

#### Scenario: The system-scope activation is unchanged

- **WHEN** `system.activationScripts.defaults.text` is evaluated for each Mac at the parent revision and at the change
- **THEN** the texts are equal

### Requirement: The perUserMacDefaults obligation and its check

Every darwin machine check SHALL judge `fleetObligations.perUserMacDefaults` (judge `flake.lib.perUserMacDefaultsObligations.failures` in `modules/home/mac-defaults/obligation.nix`, key in `registeredObligations` of `modules/checks/machines.nix`), and `checks.x86_64-linux.per-user-mac-defaults-obligations` SHALL run the judge through `flake.lib.mkJudgeCheck`.

Trust boundary: evaluated configurations only; not whether an application is on disk or its cask installed.

#### Scenario: The check's size class

- **WHEN** `testSizes.checks.per-user-mac-defaults-obligations` is read
- **THEN** it is `{ class = "medium"; measured = false; }`, the class of a check nixbot has not yet measured

#### Scenario: The clauses

- **WHEN** the judge reads a darwin host configuration
- **THEN** it fails, naming the host and account, on (1) a `system.requiresPrimaryUser` element starting `system.defaults.`, or, when there is none, a non-empty `system.activationScripts.userDefaults.text`, which also catches per-account options that list omits (`system.defaults.iCal`); (2) an attachment whose home lacks the marker option `vanixiets.macDefaults`; (3) an app tile in `com.apple.dock.persistent-apps` whose `_CFURLString` is not a table path, which only a raw tile set through `overrides` or `preferences` can produce, since `dockApps` is an enum of the table; (4) a tile whose table provider is not among the host's `homebrew.casks` or `homebrew.masApps` names, which for `dockApps` tiles only a regression of `base-mac-dock-apps` can produce; (5) a non-null `targets.darwin.currentHostDefaults` key of an attached home outside `NSGlobalDomain` or not matching `^com\.apple\.keyboard\.modifiermapping\.`, which only `overrides` or a regression of the aggregate can produce

#### Scenario: The machine checks pass on the change

- **WHEN** `checks.aarch64-darwin.darwin-<host>` is built for stibnite, argentum, rosegold and blackphos
- **THEN** none reports `perUserMacDefaults`

#### Scenario: Each clause has a mutant

- **WHEN** the fixture check runs its mutants: for clause 1, a host setting `system.defaults.dock.autohide` and a host setting `system.defaults.iCal."first day of week"`; an attachment home without `mac-defaults`; an override tile naming a path absent from the table; for clause 4, a fixture host built without `base-mac-dock-apps` whose attached person docks a table cask that host does not otherwise install; and, for clause 5, an override setting the current-host key `com.apple.controlcenter.BatteryShowPercentage`
- **THEN** each mutant yields exactly its own clause's message, and the correct fixture yields none

### Requirement: The move is accepted on an identity comparison

Before the change lands, the per-account preference data generated for crs58 on stibnite and blackphos and cameron on argentum and rosegold SHALL equal the data generated at the parent revision, and after stibnite's deploy every managed key of crs58 SHALL read back with its former value and type.

Trust boundary: the first comparison covers generated data; the second covers stibnite's stores only; the other Macs' stores are read back at their own deploys.

#### Scenario: The generated sets are compared

- **WHEN** the parent's `system.defaults`, mapped to domains as nix-darwin's `defaults-write.nix` at `594c680c` maps them and passed through nix-darwin's `persistent-apps` apply, and the change's `targets.darwin.defaults`, passed through home-manager's, are each reduced to `(domain, key, lib.generators.toPlist { escape = true; } value)` triples with nulls dropped and `-g` and `NSGlobalDomain` taken as one domain, for the four admin homes
- **THEN** each pair of sets is equal with 121 triples, and a mutant flipping one value on the change's side makes the comparison report that triple

#### Scenario: stibnite's stores are compared

- **WHEN** crs58's 17 domains exported with `defaults export` before and after stibnite's deploy are compared key by key over the managed keys
- **THEN** every managed key matches in value and in `defaults read-type`, and the keys that differ are all unmanaged and are listed
