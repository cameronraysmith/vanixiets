## Context

The darwin base part `base-system-defaults` (`modules/darwin/system-defaults/*.nix`, nine files) sets macOS preferences through nix-darwin's `system.defaults`.
At the nix-darwin revision the flake locks (`594c680c429be020d7130cc2b17d43c4760d17c7`), `modules/system/defaults-write.nix` writes each user-scoped domain as `launchctl asuser "$(id -u -- <primaryUser>)" sudo --user=<primaryUser> -- defaults write <domain> <key> <plist>` and restarts that account's Dock (`killall -qu <primaryUser> Dock`) on every activation with a non-empty dock set.
`system.primaryUser` is generated from the attachment with `admin = true` (`modules/system/home-manager-integration.nix`), so the per-account settings reach the admin account only:

| Mac | attachments (`modules/lib/host-users.nix`) | receive the settings today |
|---|---|---|
| stibnite | crs58 (primary, admin) | crs58 |
| argentum | christophersmith (primary), cameron (admin), raquel | cameron |
| rosegold | janettesmith (primary), cameron (admin) | cameron |
| blackphos | raquel (primary), crs58 (admin) | crs58 |

All accounts except stibnite's crs58 set `deploysWithoutScreenSession`: they are usually not logged in when their Mac deploys.
Homebrew casks and Mac App Store apps install into `/Applications` for every account (`modules/darwin/homebrew.nix`), so applications are not the gap; per-account preferences are.

home-manager at the locked revision (`54f903fdaaf5d5720ed36706fe75332af69eb793`) offers `targets.darwin.defaults` and `targets.darwin.currentHostDefaults` (`modules/targets/darwin/user-defaults/`).
For each domain it renders the non-null keys with `lib.generators.toPlist { escape = true; }`, the same renderer nix-darwin uses, to `pkgs.writeText "<domain>.plist"`, and runs `run /usr/bin/defaults import <domain> <file>` in `home.activation.setDarwinDefaults`, after `writeBoundary`.
Its nix-darwin module runs each home's activation as `launchctl asuser "$(id -u <user>)" sudo -u <user> --set-home …/activate`, the same bootstrap context as nix-darwin's per-user writes.
It never restarts the Dock and never calls `activateSettings`; neither does nix-darwin at its locked revision.

Probes on stibnite (macOS 26.7.1, 2026-12-01), on scratch keys only:
- `defaults import` merges by top-level key: a key the imported file lacks stays; a dictionary key in the file replaces the stored dictionary whole. That is the granularity of `defaults write <domain> <key>`.
- `defaults import` accepts `NSGlobalDomain`, `-g` and `Apple Global Domain` as one store; a key imported under any of them reads back under `-g` with its type.

Reference repositories read for placement: `denful/den` at `e52998a` (`docs/explanation/choosing-a-mechanism.mdx`, `modules/aspects/batteries/{host-aspects,primary-user,home-manager}.nix`), `sini/gen` at `857e01c` (`TERMINOLOGY.md`: rules, identity dedup, byte-identity oracle), clan-core at the locked `78d5de23` (`clanServices/users/default.nix`).
Two rounds of revision followed: a review against those three (decisions D3, D4, D5, D7) and corrections from the person steering (D10, D11).

### Classification of every setting

Scope is what `defaults-write.nix` does with the option, not what its name suggests.
"Writes" counts the non-null keys; nulls are skipped by both writers.

| Today's file | Option | Scope | Domain(s) written | Writes | Destination |
|---|---|---|---|---|---|
| `loginwindow.nix` | `loginwindow.*` | system | `/Library/Preferences/com.apple.loginwindow` | 9 (`autoLoginUser`, `LoginwindowText` null) | `modules/darwin/system-defaults.nix` |
| `misc-defaults.nix` | `SoftwareUpdate.AutomaticallyInstallMacOSUpdates` | system | `/Library/Preferences/com.apple.SoftwareUpdate` | 1 | `modules/darwin/system-defaults.nix` |
| `misc-defaults.nix` | `system.startup.chime` | system (NVRAM) | — | 1 | `modules/darwin/system-defaults.nix` |
| `misc-defaults.nix` | `smb.*` | system | — | 0 (all null) | deleted |
| `misc-defaults.nix` | `".GlobalPreferences".*` | user | — | 0 (all null) | deleted |
| `misc-defaults.nix` | `LaunchServices.LSQuarantine` | user | `com.apple.LaunchServices` | 1 | `home/mac-defaults/misc.nix` |
| `misc-defaults.nix` | `spaces.spans-displays` | user | `com.apple.spaces` | 1 | `home/mac-defaults/misc.nix` |
| `nsglobaldomain.nix` | `NSGlobalDomain.*` | user | `-g` | 42 (6 null) | `home/mac-defaults/global-domain.nix` |
| `dock.nix` | `dock.*` incl. `persistent-apps` | user | `com.apple.dock` | 24 | `home/mac-defaults/dock.nix` |
| `finder.nix` | `finder.*` | user | `com.apple.finder` | 11 | `home/mac-defaults/finder.nix` |
| `input-devices.nix` | `magicmouse.MouseButtonMode` | user | `com.apple.AppleMultitouchMouse`, `com.apple.driver.AppleMultitouchMouse.mouse` | 1 + 1 | `home/mac-defaults/input-devices.nix` |
| `input-devices.nix` | `trackpad.*` | user | `com.apple.AppleMultitouchTrackpad`, `com.apple.driver.AppleBluetoothMultitouch.trackpad` | 8 + 8 | `home/mac-defaults/input-devices.nix` |
| `screencapture.nix` | `screencapture.*` | user | `com.apple.screencapture` | 5 | `home/mac-defaults/screencapture.nix` |
| `window-manager.nix` | `WindowManager.*` | user | `com.apple.WindowManager` | 9 | `home/mac-defaults/window-manager.nix` |
| `custom-user-prefs.nix` | `CustomUserPreferences.NSGlobalDomain` | user | `NSGlobalDomain` | 2 (`AppleSpacesSwitchOnActivate` duplicates the global set) | `home/mac-defaults/global-domain.nix` |
| `custom-user-prefs.nix` | `CustomUserPreferences."com.apple.spaces"` | user | `com.apple.spaces` | 1 (duplicates `spaces`) | `home/mac-defaults/misc.nix` |
| `custom-user-prefs.nix` | `"com.apple.ActivityMonitor"`, `"com.apple.menuextra.clock"` | user | those domains | 1, 2 | `home/mac-defaults/misc.nix` |
| `custom-user-prefs.nix` | `"net.imput.helium"`, `"com.openai.codex"`, `"com.steipete.codexbar"`, `"com.prakashjoshipax.VoiceInk"` | user | those domains | 1, 1, 1, 3 | `home/mac-defaults/app-prefs.nix` |

Per-account total: 123 `defaults write` lines on stibnite today (counted in its evaluated `system.activationScripts.userDefaults.text`), 121 distinct `(domain, key)` pairs after the two duplicates, in 17 domains.
System-wide: 10 preference keys and the chime.

## Goals / Non-Goals

**Goals:**
- Every attached person on stibnite, argentum, rosegold and blackphos gets the per-account baseline in their own account, selected by a declared list over the host-user relation, with no per-host or per-person listing.
- Per-person Dock lists and exceptions as typed options on the person entity; per-pair exceptions in the attachment's existing `overrides`; a fixed priority ladder so each layer replaces the one below, lists included.
- stibnite's crs58 (and cameron and blackphos's crs58, the same person) end with byte-identical values for every managed key.
- An obligation that fails a Mac whose configuration regresses.

**Non-Goals:**
- Changing any preference value, adding keys, or moving a key to `-currentHost`, beyond the per-keyboard modifier mappings of D2, which macOS keeps only in the current-host store.
- Managing keys nobody manages today, or removing keys the fleet stops managing.
- Changing which applications any Mac installs, or what `system.primaryUser` is used for besides user defaults.
- Omnigent worker homes and standalone homes; NixOS desktops (pyrite's pinned applications are `workstation-parity`'s).

## Decisions

### D1: System scope stays in the darwin base; user scope moves to home-manager
- **Choice**: `modules/darwin/system-defaults.nix` defines `flake.modules.darwin.base-system-defaults` with `loginwindow`, `SoftwareUpdate` and `system.startup.chime` only, one file. Every user-scoped option moves to home-manager. `smb` and `.GlobalPreferences` (all null) are deleted.
- **Concept**: den aspect (darwin class) taken by every Mac through `flake.lib.darwinBaseParts`; host-wide settings stay host aspects.
- **Rationale**: these write `/Library/Preferences` or NVRAM as root and apply to the Mac whoever logs in. One file makes `base-system-defaults` a single-file part, so the structure check's `multiFile` entry for it goes.
- **`system.primaryUser` stays**, for what still reads it: Homebrew (`homebrew.enable`, including the `mas` installs of `masApps`), nix-darwin's `launchd.user.agents.*` (today `secure-input-watch`), the passwordless sudo rule (`modules/darwin/base-essentials.nix:16`), colima's `DOCKER_HOST` path (`modules/darwin/colima.nix:450`) and the omnigent host's default account (`modules/darwin/omnigent-host.nix:262`).
- **Alternatives**: keep two files in the directory (a `multiFile` entry for no reason); a clan service for the login window (no roles across hosts).
- **Boundary**: first-party source; delivered system-scope writes unchanged.

### D2: The aspect `flake.modules.homeManager.mac-defaults`, written with `targets.darwin.defaults`
- **Choice**: a home aggregate directory `modules/home/mac-defaults/`; its home-module files (`global-domain.nix`, `dock.nix`, `finder.nix`, `input-devices.nix`, `screencapture.nix`, `window-manager.nix`, `misc.nix`, `app-prefs.nix`, `person.nix`, `keyboard-modifier-mappings.nix`) assign into `flake.modules.homeManager.mac-defaults`. Every baseline value is `lib.mkDefault` on its own key, never on a whole domain. Every baseline and `preferences` key goes through `targets.darwin.defaults`. The one exception is `keyboard-modifier-mappings.nix`: it writes the person's `macDefaults.keyboardModifierMappings` (no baseline) to `targets.darwin.currentHostDefaults.NSGlobalDomain."com.apple.keyboard.modifiermapping.<VendorID>-<ProductID>-0"` at `lib.mkOverride 900`, because macOS keeps a keyboard's modifier remaps only in the current-host store. No other `currentHostDefaults` key is written. `voiceink-settings.json` moves beside `app-prefs.nix`.
- **Concept**: den aspect of the homeManager class; key `vanixiets/homeManager/mac-defaults`, so two import routes apply it once (gen's identity dedup).
- **Rationale**: home-manager runs as each account, renders with the same `toPlist`, and imports at the same per-key granularity (probe in Context). Per-key `mkDefault` keeps a domain's other keys at baseline when one is overridden.
- **Exact-value rules**, from home-manager's typed options (`opts-allhosts.nix`):
  - `AppleMetricUnits` is `nullOr bool` there; stibnite stores integer `0`. It is written under the freeform domain `"-g"` as `0` (the name nix-darwin writes; same store, A411).
  - Finder uses the freeform key `ShowPathbar`, never home-manager's typed `ShowPathBar`, a different key.
  - `persistent-apps` takes app paths; home-manager's `apply` builds nix-darwin's tile dictionaries.
  - the duplicates (`AppleSpacesSwitchOnActivate`, `spans-displays`) become one definition each.
- **Alternatives**: our own `defaults write` script (re-implements a vendored module); `currentHostDefaults` for trackpad keys (moves a value's store; forbidden here); nix-darwin's `system.keyboard` or `hidutil` for the modifier remaps (`UserKeyMapping` applies to every account and does not survive a restart, so it cannot carry one person's choice).
- **Boundary**: vendored writer and renderer used as is; first-party values; D8 checks source and delivered sides.

### D3: Selection: the typed option `flake.darwinHomeParts`, appended by the integration
- **Choice**: a top-level flake option `flake.darwinHomeParts : listOf str`, declared in `modules/system/home-manager-integration.nix` (beside where `flake.attachmentFieldParts` will be declared), to which `mac-defaults` contributes `[ "mac-defaults" ]` (`modules/home/mac-defaults/home-parts.nix`). It is an option, not a `flake.lib` key, because `flake.lib` is `lazyAttrsOf raw` (`modules/lib/option.nix:3-4`): a second feature assigning the same key would fail with "defined multiple times", while `listOf str` concatenates every contribution. The darwin branch of `home-manager-integration` builds each attachment's home as `imports = flake.users.<account>.modules ++ map (n: flake.modules.homeManager.${n}) config.flake.darwinHomeParts ++ extraImports ++ [ overrides ]`, without naming any part, as `modules/darwin/base.nix` maps `darwinBaseParts`. `modules/README.md` gains a "Where an addition goes" row, "Setting every person's home on a class takes", and its integrated-home sentence (line 109) is worded once, so later features never edit it: "the standalone home of the same account, plus the integration's class home parts, plus the imports its attachment's fields select, plus the attachment's `extraImports`".
- **Concept**: a den policy over the host-user relation ("every user of a darwin host includes X", `den.schema.user.includes` with a `{ host, user }` guard); gen's guarded rule. The list is the one place the rule's membership is written; the integration stays the only writer of attached homes.
- **Adoption**: a new person or Mac needs only the attachment entry; a new class-wide home feature adds its name to the list.
- **Alternatives**: each person's `aggregates` (each must remember it; Linux homes would need guards); `home-manager.sharedModules` (reaches Omnigent worker homes); naming `mac-defaults` inside the integration (the integration would know feature contents).
- **Boundary**: first-party; every darwin attached home's `activationPackage` changes.

### D4: Per-person data: `flake.users.<account>.macDefaults`, declared by the feature
- **Choice** (convention shared with the Zen change): one flat attribute per feature on the person entity, declared in the feature's own directory by re-declaring `options.flake.users = lib.mkOption { type = lib.types.attrsOf (lib.types.submodule { options.macDefaults = …; }); }` (`modules/home/mac-defaults/person-options.nix`), the same submodule merge `modules/lib/host-users.nix:119` uses on `flake.fleet.hosts`. `meta` stays identity only.
  - `macDefaults.dockApps : nullOr (listOf (enum (attrNames flake.lib.macApplications)))`, default `null`. The one reading of it is `flake.lib.dockAppsOf account` (`modules/lib/mac-applications.nix`): the person's list, or `flake.lib.macDockDefaultApps` when `null`. `person.nix` and `base-mac-dock-apps` both call it; nothing else tests for `null`.
  - `macDefaults.preferences : deferredModule`, default `{ }`, a module in the option space of home-manager's `targets.darwin.defaults` submodule (its `opts-allhosts.nix` at the locked input): `{ NSGlobalDomain.KeyRepeat = 6; }`. Home-manager's types check values only in its declared options (`NSGlobalDomain`, `com.apple.dock`, `com.apple.finder` and the other typed domains); application domains, `"-g"` and undeclared keys fall under that file's `freeformType = attrsOf (attrsOf anything)` and are unchecked. `person.nix` evaluates it with `lib.evalModules` over that file, keeps the keys the person defined (freeform keys and declared options whose `isDefined`), and writes them at `lib.mkOverride 900`. A defined `null` therefore leaves the key unwritten for that person.
  Values live in `modules/home/users/<account>/mac-defaults.nix`; crs58's sets his 27 `dockApps`. `person.nix` resolves the person as `flake.users.${flake.lib.accountOf config.home.username}`, so cameron reads crs58's record; `aliases-fold.nix` is not widened.
  Through `preferences` a person can override every key the aspect writes, in every domain, and set any other key of those option spaces; through `dockApps` the Dock list. A wrong type in a typed domain and an unknown application fail evaluation.
- **Concept**: typed entity attributes (den: what a parametric aspect reads from `{ user }`), owned by the feature that reads them.
- **Rationale**: data on the person, typed, readable without a home; the feature declares the shape it consumes, so persons stay free of features they do not use. Scoping `preferences` to the defaults option space keeps it to preferences and lets the aspect enforce its priority, which a free home-manager module could not.
- **Alternatives**: fields in `meta` (mixes preferences into identity); an `anything` bag (no type checking); a whole home-manager module (could set anything, at any priority).

### D5: The priority ladder
- **Choice**: baseline `lib.mkDefault` (1000) per key; person data `lib.mkOverride 900` (`dockApps` paths and every `preferences` key); per-pair exceptions in the attachment's `overrides` at normal priority (100).
- **Rationale**: `persistent-apps` is a list; definitions at equal priority concatenate, so a person's list would be appended to the baseline. With strictly ordered priorities the module system keeps only the highest-priority definition: a person's list replaces the baseline, and an override replaces the person's. Scalars follow the same ladder instead of conflicting.
- **Proof**: interface scenarios evaluate a home with a person `dockApps` (result: exactly that list) and with an `overrides` list on top (result: exactly that list).

### D6: Dock lists and missing applications
- **Choice**: `modules/lib/mac-applications.nix` defines `flake.lib.macApplications` (name → `{ path; provider; }`, provider one of `{ cask = …; }`, `{ mas = …; }`, `{ system = true; }`) and `flake.lib.macDockDefaultApps`.

  The table holds crs58's 27 applications plus Google Chrome. ✗ marks the nine administration and developer tools absent from the default:

  | # | Application | Path | Provider | Default |
  |---|---|---|---|---|
  | 1 | NeoHtop | `/Applications/NeoHtop.app` | cask `neohtop` | ✗ process monitor |
  | 2 | WezTerm | `/Applications/WezTerm.app` | cask `wezterm@nightly` | ✗ terminal |
  | 3 | Fork | `/Applications/Fork.app` | cask `fork` | ✗ git client |
  | 4 | JayJay | `/Applications/JayJay.app` | cask `hewigovens/tap/jayjay` | ✗ jj client |
  | 5 | Zed | `/Applications/Zed.app` | cask `zed` | ✗ code editor |
  | 6 | Helium | `/Applications/Helium.app` | cask `helium-browser` | ✓ |
  | 7 | Zen | `/Applications/Zen.app` | cask `zen` | ✓ |
  | 8 | Linear | `/Applications/Linear.app` | cask `linear` | ✓ |
  | 9 | Raindrop.io | `/Applications/Raindrop.io.app` | cask `raindropio` | ✓ |
  | 10 | Skim | `/Applications/Skim.app` | cask `skim` | ✓ |
  | 11 | LivePDFviewer | `/Applications/LivePDFviewer.app` | mas `livepdfviewer` | ✓ |
  | 12 | calibre | `/Applications/calibre.app` | cask `calibre` | ✓ |
  | 13 | Zotero | `/Applications/Zotero.app` | cask `zotero` | ✓ |
  | 14 | Cyberduck | `/Applications/Cyberduck.app` | cask `cyberduck` | ✗ SFTP/S3 transfer |
  | 15 | AgentsView | `/Applications/AgentsView.app` | cask `agentsview` | ✗ coding-agent session viewer |
  | 16 | Claude | `/Applications/Claude.app` | cask `claude` | ✓ |
  | 17 | TablePlus | `/Applications/TablePlus.app` | cask `tableplus` | ✗ database client |
  | 18 | Obsidian | `/Applications/Obsidian.app` | cask `obsidian` | ✓ |
  | 19 | Bitwarden | `/Applications/Bitwarden.app` | mas `bitwarden` | ✓ |
  | 20 | OrbStack | `/Applications/OrbStack.app` | cask `orbstack` | ✗ containers and VMs |
  | 21 | OBS | `/Applications/OBS.app` | cask `obs` | ✓ |
  | 22 | Element | `/Applications/Element.app` | cask `element` | ✓ |
  | 23 | Discord | `/Applications/Discord.app` | cask `discord` | ✓ |
  | 24 | zoom.us | `/Applications/zoom.us.app` | cask `zoom` | ✓ |
  | 25 | WhatsApp | `/Applications/WhatsApp.app` | mas `whatsapp` | ✓ |
  | 26 | Slack | `/Applications/Slack.app` | cask `slack` | ✓ |
  | 27 | System Settings | `/System/Applications/System Settings.app` | macOS | ✓ |
  | — | Google Chrome | `/Applications/Google Chrome.app` | cask `google-chrome` | ✓ (not in crs58's list; D11) |

  The default, 19 entries in this order: Helium, Zen, Google Chrome, Linear, Raindrop.io, Skim, LivePDFviewer, calibre, Zotero, Claude, Obsidian, Bitwarden, OBS, Element, Discord, zoom.us, WhatsApp, Slack, System Settings. raquel, christophersmith and janettesmith take it with no entry. Task 2.1 confirms each cask-to-path pair from Homebrew's artifact data.
- **Missing applications**: new behaviour. Today a Dock naming a missing application shows a "?" tile; after this change the build fails (D7 clauses 3 and 4). Nothing filters at activation, which would make written values depend on host state. An application deleted by hand after a deploy still leaves a placeholder (A412, observed before the family deploys).
- **Concept**: the table is a registry (den quirk: shared data); the default list is shared data; a person's list is an entity attribute.

### D11: A person's Dock applications are installed on every Mac the person is attached to
- **Finding**: no Mac installs Google Chrome today: no `google-chrome` (or any Chrome) cask in `modules/darwin/homebrew.nix`'s `baseCaskApps` or in any host's `custom.homebrew.additionalCasks`, and the evaluated `homebrew.casks` of stibnite, argentum, rosegold and blackphos name none (checked 2026-12-01).
- **Choice**: one per-person list does both jobs. `flake.lib.dockAppsOf (accountOf a)` gives the Dock tiles in the home, and a darwin base part `base-mac-dock-apps` (`modules/darwin/mac-dock-apps.nix`, listed in `flake.lib.darwinBaseParts`) adds to `homebrew.casks` the cask of every `cask`-provided application in it, for every attachment `a` of the host, read from the person records, not from the evaluated homes. Chrome is in the default list and absent from crs58's, so argentum, rosegold and blackphos install it and stibnite does not.
- **Mac App Store providers are left out of the derivation**: `baseMasApps` is a local `let` in `modules/darwin/homebrew.nix` (lines 13 and 69), unreachable from another module, so deriving `masApps` would need each table entry to carry the store id as well. Every `mas` provider in the table (Bitwarden, LivePDFviewer, WhatsApp) is already in that base list, so the smaller choice is casks only; a future docked App Store app that some Mac lacks fails clause 4 until it gets a `masApps` entry.
- **Brewfile duplicates**: `base-package-order`'s Brewfile `apply` collapses identical entries to one, so a cask already in `baseCaskApps` adds nothing, and fails evaluation, naming the entry, on two same-named entries that differ in any option (`greedy`, `args`, …), so a person's Dock can never silently change how a base cask installs. The file's header ("entries with the same name keep their definition order") is reworded to say so.
- **Concept**: data on the user entity provided to the host over the host-user relation: den's user-to-host delivery (`den.lib.policy.provide` with the host as receiver, the shape the `primary-user` battery uses to set `system.primaryUser` from a user scope). The obligation's clause 4 then guards the derivation rather than demanding hand-written host entries.
- **Adoption**: a person who needs an application adds it to their `dockApps` (and, if new, one table row); every Mac they are attached to installs it at its next deploy. crs58's record simply omits Chrome.
- **Alternatives**: `custom.homebrew.additionalCasks = [ "google-chrome" ]` in three host files, with the obligation failing until someone adds it (three literal host entries that drift from the people attached); a separate per-person install list beside `dockApps` (two lists to keep in step for the one case that exists).
- **Boundary**: first-party; the Brewfile of argentum, rosegold and blackphos gains `google-chrome`; stibnite's Brewfile is unchanged.

### D7: Fleet obligation `perUserMacDefaults`, beside the aspect
- **Choice**: judge `flake.lib.perUserMacDefaultsObligations.failures` in `modules/home/mac-defaults/obligation.nix`, registered as `fleetObligations.perUserMacDefaults = { classes = [ "darwin" ]; … }` and added to the literal `registeredObligations` list (`modules/checks/machines.nix:38`). It fails, naming host and account, when:
  1. an element of `system.requiresPrimaryUser` starts with `system.defaults.`, or, when none does, `system.activationScripts.userDefaults.text` is non-empty: at `594c680c` `defaults-write.nix` writes `system.defaults.iCal` for the primary user without listing it in `requiresPrimaryUser`;
  2. an attachment selected by the integration (every attachment of a darwin host) has a home without the aspect's marker option `vanixiets.macDefaults`;
  3. a `com.apple.dock.persistent-apps` app tile's `_CFURLString` is not a `macApplications` path; this can fire only for raw tiles set through `overrides` or `preferences`, because `dockApps` is an enum of the table;
  4. a tile's table entry has a provider the host does not install (cask not in `homebrew.casks` names, mas not in `homebrew.masApps` names); for `dockApps` tiles this fires only if D11's derivation regresses.
  Fixtures and mutants: `checks.x86_64-linux.per-user-mac-defaults-obligations`, `flake.lib.mkJudgeCheck`, a correct fixture and one mutant per clause, with its `testSizes.checks` entry (`medium`, `measured = false`, the class of an unmeasured check in `modules/checks/README.md`). The clause-4 mutant's host is built without `base-mac-dock-apps`; with it, the docked cask would be installed and the clause could not fire.
- **Concept**: fleet obligation, machine-check rung; all four Macs have machine checks.

### D8: Accepting the move: identity for crs58
- Evaluation, parent versus change, for the four admin homes: the parent's `system.defaults` mapped to domains as `defaults-write.nix` maps them (after nix-darwin's `persistent-apps` apply), the change's `targets.darwin.defaults` (after home-manager's), both reduced to `(domain, key, toPlist value)` with nulls dropped and `-g` folded into `NSGlobalDomain`; equal sets of 121, and a one-value mutant must fail (gen's oracle with teeth).
- On stibnite: `defaults export` of the 17 domains before and after; every managed key equal in value and `defaults read-type`; unmanaged keys listed, not judged.
- Not a permanent check: a golden copy would need regenerating on every preference change.

### D9: Dock restart only on change
- **Choice**: `home.activation.restartDockOnChange`, after `setDarwinDefaults`, compares the rendered `com.apple.dock` plist's store path with `$XDG_STATE_HOME/vanixiets/dock-plist`; on a difference, `run /usr/bin/killall -q Dock || true` (the account's own Dock) and records the path. Settled by the person steering.
- **Rationale**: the Dock rereads its preferences at start (A410); restarting on every deploy closes open Dock folders for nothing. Accounts without a screen session have no Dock running.
- **Boundary**: changes delivered behaviour (fewer restarts), not values.

### D10: Settled answers
Settled by the person steering this change, and binding on the implementation:
1. The shared baseline stays crs58's current values for now. No export or capture step precedes the family deploys. Each person can override any key the aspect writes through their own typed `macDefaults` (`preferences`, D4).
2. The default Dock keeps the borderline applications, Linear, Claude and OBS included: it is crs58's list minus NeoHtop, WezTerm, Fork, JayJay, Zed, Cyberduck, AgentsView, TablePlus and OrbStack, plus Google Chrome (D11).
3. A Dock naming an application its Mac does not install fails the build (new behaviour; today it shows a "?" tile).
4. The Dock restarts only when its settings change.
5. janettesmith gets the default Dock.
6. Google Chrome is installed for and docked by janettesmith, raquel and christophersmith, not for crs58 or cameron (D11).
7. The remaining recommendations stand: `AppleMetricUnits` stays integer under `"-g"`; no `activateSettings`; standalone darwin homes do not get `mac-defaults`; the Sparkle `SUAutomaticallyUpdate = false` keys apply to every account; no first-login hook until A414 is observed.

### Where den and clan-core pull apart
- clan-core's `users` service at `78d5de23` has only a per-instance `nixosModule`; it does not reach darwin accounts, which this fleet declares through attachments, and a per-account preference has no roles across hosts and no vars. **Den wins**: a homeManager aspect selected over the host-user relation; no clan service, no vars.
- nix-darwin treats user-scoped preferences as system state for one `system.primaryUser` (A345); den puts a user's own state in the user's class. **Den wins** for preferences; `primaryUser` keeps its other readers (D1).

## Risks / Trade-offs

- [Risk] family members' own settings are overwritten by the baseline at their Mac's first deploy, with no copy kept (D10.1). → Accepted by the person steering; afterwards a person sets what they want in their `macDefaults.preferences`.
- [Risk] a key the fleet stops managing keeps its last value (A413), so dropping a key reverts no one, and rolling back a family Mac does not restore the family accounts' former values. → Accepted; recorded so a rollback is not mistaken for a restore.
- [Risk] a cask a person's Dock adds fails to install (withdrawn upstream). → `brew bundle` reports it at activation, as for any cask today; the obligation does not see install results.
- [Risk] a never-used account's first login resets its Dock over the imported list (A414). → Mitigation: observed on raquel@argentum; the next activation re-imports and the Dock reads it at its next start.
- [Risk] home-manager adds a typed option for one of our freeform keys with another type. → Mitigation: evaluation fails on the type, or D8's comparison fails, before any deploy.
- [Risk] a `preferences` module defines a list key (`persistent-apps`); it is written at 900 and replaces the baseline list, as intended, and clause 3 judges raw tiles.
- [Trade-off] a darwin attached home is no longer the standalone home plus the attachment's imports; README line 109 is reworded (D3).
- [Trade-off] the Dock restarts only on change. Accepted (D10.4).
- [Trade-off] a person's Dock list now decides installs on every Mac the person is attached to (D11). Accepted: it is the only per-person install today, and it keeps the Dock and the installs from drifting apart.

## Migration Plan

Shared data (`base-system-defaults`, the integration, the person records) is read by all four Macs; each changes only when it deploys.

1. Land after D8's evaluation comparison and every darwin machine check pass.
2. stibnite: export crs58's 17 domains, deploy, export, compare (D8); confirm stibnite's Brewfile is unchanged (no Chrome); read every alert or notice posted since the deploy started.
3. Observe A412 on stibnite (scratch account, moved application) before any family Mac deploys.
4. blackphos, then argentum, then rosegold: deploy; confirm Google Chrome is installed; read back each attachment's managed keys and Dock; read alerts posted since each deploy started; observe raquel@argentum's first login (A414).
5. Rollback: deploy the previous generation. Its Brewfile lacks `google-chrome`, so `homebrew.onActivation.cleanup = "uninstall"` removes Chrome; it writes preferences for the admin account only, and the family accounts keep the values written (A413).

## Open Questions

None blocking. Two observations are owed before the family deploys and may reopen a decision: A412 (a missing application's tile) and A414 (first login of a never-used account). `workstation-parity` cites `modules/darwin/system-defaults/*.nix` and "28" Dock applications (there are 27); whichever change lands second updates the references.
