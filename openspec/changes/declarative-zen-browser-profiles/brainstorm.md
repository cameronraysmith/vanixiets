<!--
Raw capture. This was a delegated, non-interactive session, so the
brainstorming skill's clarifying questions could not be put to the person
steering. Each question that would have been asked is recorded below with
the answer the evidence supports. The questions only the person can settle
are collected at the end under "Questions for the person steering".
-->

# Brainstorm: declarative Zen browser profiles

## Background

- The person steering uses Zen as their primary browser on stibnite (darwin, account `crs58`). The profile was configured by hand over about two years and is 7.7 GiB.
- pyrite (NixOS, account `cameron`, the same person through `flake.userAliases.cameron = "crs58"`) already has a declarative slice. `modules/home/zen-browser/default.nix` defines `flake.modules.homeManager.zen-browser`, which imports `inputs.zen-browser.homeModules.beta` (0xc000022070/zen-browser-flake, rev `8fff5095`, beta 1.24.3b). It declares 12 AMO extensions through `policies.ExtensionSettings` (`normal_installed`, `latest.xpi`), about 34 prefs, userChrome, search engines and keyboard shortcuts for `profiles.default` at path `v390cpau.Default Profile`.
  It reaches pyrite through `flake.fleet.hosts.pyrite.users.cameron.extraImports` (`modules/lib/host-users.nix`), and `modules/checks/pyrite-desktop.nix` pins "one wrapped Zen Browser in cameron's home" and its desktop entry.
- The pyrite slice was copied from stibnite. The inventory (`logs/zen-profile-inventory-20261201-030129.md`) shows the same values for about 30 prefs, the same userChrome, search engines and shortcuts, and 12 of the 13 enabled extensions.
  It differs in four places: `zen.view.compact.enable-at-startup`, how glance is turned off, the compact-mode modifier text, and Refined GitHub, which is disabled on stibnite.
  stibnite has things the module lacks: vertical tabs on the right, the workspace indicator prefs, `browser.ml.enable`, print-to-PDF defaults, sidebar visibility, the toolbar layout, five workspaces and StoreID `c17bba14`.
- On stibnite Zen is the Homebrew cask from `darwin.base-homebrew` (version 1.25b, `auto_updates=true`; nix-darwin's `onActivation.upgrade = false`). Its profile was last opened by 1.25b, which is newer than the flake's 1.24.3b.
  The profile is selected by `installs.ini` (two install hashes → `Profiles/3vrjsd9j.Default (release)`), while `profiles.ini` marks an empty profile `Default=1`.
- Firefox Sync is signed in with every engine on, including add-ons and prefs.
- The repository composes homes from named aspects. A person's typed record is `flake.users.<name>` (`modules/home/users/lib.nix`). The per-pair relation is `flake.fleet.hosts.<host>.users.<account>` (`modules/lib/host-users.nix`), whose per-pair flags (`omnigraphClient`, `primary`) are declared centrally in that file. Aggregates are person-wide lists, `flake.users.<name>.aggregates`. Clan supplies inventory, vars and multi-host services.
- References read: `denful/den` docs (aspects, choosing-a-mechanism, aspect-settings, quirks), `sini/gen` TERMINOLOGY (gen-settings: layered fold, least to most specific, positional last-wins), clan-core `clanServices/` at `78d5de23b` (no browser or desktop-profile service; `users` creates NixOS accounts only, A343), the zen-browser flake's `hm-module/` and home-manager's `mkFirefoxModule.nix`.

## Decision chain

### Q1. Which module? The flake's home-manager module, a hand-written user.js, or policies only?
The flake's module, which is already in use on pyrite. It is home-manager's `mkFirefoxModule` (profiles.ini, user.js, chrome, containers.json, search.json.mozlz4, extensions, darwin policies through the `app.zen-browser.zen` defaults domain). It adds Zen-specific state writers that upsert into Zen's own files rather than replace them: customKeys.json, spaces/pins/folders in zen-sessions.jsonlz4, zen-themes.json.
A hand-written user.js would re-implement that. Policies alone cannot express prefs Zen does not expose as policies, or workspaces.

### Q2. On darwin, the flake's signed .app or the existing Homebrew cask?
The cask, with `programs.zen-browser.package = null` on darwin.
- The flake's darwin build is 1.24.3b, and the stibnite profile was last opened by 1.25b. Opening a profile with an older version trips Firefox's downgrade protection (A542), which is exactly the data-loss path we must avoid.
- The cask is already a host-wide darwin aspect (`darwin.base-homebrew`) on every Mac. Two Zen apps on one Mac would contest the `app.zen-browser.zen` bundle id and the profile.
- With `package = null`, `mkFirefoxModule` still writes the profile files and, on darwin, the policies into the user's `app.zen-browser.zen` defaults (`mkFirefoxModule.nix:1168-1174`). `finalPackage` becomes null and nothing else in the flake's module reads it (checked: no `finalPackage` reference in `hm-module/`).
- Linux keeps the flake's wrapped package, as pyrite does now.
Rejected: switching stibnite to the flake's signed app. That means a downgrade now, and an upstream lag on every later cask release.

### Q3. Who owns profiles.ini and installs.ini?
- On Linux, home-manager owns profiles.ini, as now. The nixpkgs wrapper sets `MOZ_LEGACY_PROFILES=1` (A544), so the browser obeys profiles.ini's `Default=1` and never tries to write it.
- On darwin with the cask, nothing sets `MOZ_LEGACY_PROFILES`. A read-only, store-linked profiles.ini would fight the browser, which rewrites it. stibnite's selection already lives in installs.ini.
  So on darwin the aspect disowns profiles.ini (`home.file."<configPath>/profiles.ini".enable = mkForce false`) and leaves profiles.ini and installs.ini to Zen. The declared profile path has to name the profile Zen already selects.
- Rejected: a launchd agent running `launchctl setenv MOZ_LEGACY_PROFILES 1`. It is a gui-domain agent, which `deploysWithoutScreenSession` accounts (argentum, rosegold, blackphos raquel) must not run (`modules/home/core/launchd-domains.nix`). It would also change how every Firefox-family app on the account picks its profile.

### Q4. How is the existing hand-made profile adopted without losing data?
- Declare the existing directory as the profile path: `3vrjsd9j.Default (release)` on stibnite, `v390cpau.Default Profile` on pyrite. The module only adds and replaces named files inside it.
- What the first activation touches, file by file:
  - user.js: new on stibnite, so nothing is lost. prefs.js is rewritten by Zen at its next start with user.js applied over it.
  - `chrome/userChrome.css`: exists, with the same content. A home.file collision moves the old file aside with `backupFileExtension = "before-home-manager"` (`system/home-manager-integration.nix:61`).
  - containers.json: only written if the person declares containers. The person declares none, so it is untouched.
  - search.json.mozlz4: only written if the person declares engines. The person declares the same engines, with `force = true`, so it is replaced and no backup is taken. This is the one silent overwrite, and it is mitigated by the pre-adoption backup.
  - customKeys.json, zen-sessions.jsonlz4 (spaces) and zen-themes.json are upserted in place by the flake's state writer, which takes a transient `.backup` and restores it only when the write fails. All three are skipped while the profile lock is held (`hm-module/activation.nix`).
- Hazard found: the flake writes a space's `uuid` as `{<id>}` (`hm-module/session/spaces.nix:110`). stibnite's `main` workspace is stored without braces, so declaring it would create a second `main`.
  Spaces are therefore declared only after the writer has been run against a copy of the session file. `main` stays undeclared until that test shows how the writer treats it.
- A one-time pre-adoption backup of exactly the files above, plus profiles.ini and installs.ini, taken with Zen closed. It is small (about 2 MiB) and is a runbook step, not activation code, because it is needed once per adoption.
- A guard runs before home-manager links files: on darwin, if installs.ini exists and no install's `Default=` names `Profiles/<declared path>`, abort the activation and name the defaults found. Without the guard a typo would silently create an empty directory that Zen ignores. It is a pkgs/by-name package because it is a derivation the home consumes.

### Q5. Where does each layer live (den vocabulary)?
Three layers, folded least to most specific (the gen-settings layered fold; positional, last wins):
1. **Baseline**, in the aspect `homeManager.zen-browser`, at `lib.mkDefault` priority. It holds only what every person on the fleet should get:
   - the policies `DisableTelemetry`; `DisableAppUpdate` (true on both platforms, see Q7); `ExtensionSettings` for Bitwarden and uBlock Origin;
   - the prefs `signon.rememberSignons = false` and the two formautofill switches (Bitwarden is the fleet's password manager: `bitwarden-key-pins`, the Bitwarden App Store app in `darwin.base-homebrew`);
   - `network.trr.mode = 5` and `doh-rollout.disable-heuristics = true`, because fleet names under `.zt` resolve only through the host resolver, which DNS over HTTPS would bypass;
   - `toolkit.legacyUserProfileCustomizations.stylesheets = true`.
   Den: an aspect carrying `homeManager` class content.
2. **Person**, as typed data on the person entity, `flake.users.<name>.zenBrowser`: extra extensions (id → AMO slug), prefs, search engines, containers, spaces, keyboard shortcuts, userChrome and homepage. The aspect reads it for the home's account through `flake.lib.accountOf config.home.username`, and turns it into upstream options at normal priority.
   Den: entity data that an aspect reads. This is den's quirk ("share data … extension lists") and its aspect-settings slot ("adding a setting to an aspect never touches the host schema"). The data is written in a per-person file, `modules/home/users/<name>/zen-browser.nix`.
3. **Pair**, on the host-user relation: a typed field `flake.fleet.hosts.<host>.users.<account>.zenBrowser = { profilePath = …; }`. Setting it is the opt-in. ~~The attachment submodule adds `homeModules.zen-browser` to that pair's `extraImports` and the path to its home.~~ **Superseded:** the integration maps `flake.attachmentFieldParts` generically, and the Zen entry is declared beside the feature (design D6). Pair-only exceptions use the existing `overrides`, at `mkForce` where they contradict the person. **Superseded:** pair overrides are at normal priority over the person's `mkOverride 900` (design D4).
   Den: a relation record that triggers an include (`policy.include` keyed on the relation).

Why not the alternatives:
- An aggregate entry is person-wide. It would put a browser on magnetite, galena and the other servers where cameron has a home, and on every standalone home.
- Writing upstream `programs.zen-browser.*` options in `users/<name>/default.nix` fails to evaluate in every home that does not import the aspect, because the options exist only where the module is imported.
- Declaring the person field in the concern's own file (den's aspect-local slot) would start a second convention. The repository declares every `flake.users` field in `users/lib.nix` and every attachment flag in `host-users.nix` (`omnigraphClient` is the precedent), so both new fields go there. Den's aspect-local declaration loses to "no second convention".

### Q6. What stays manual?
- Sync sign-in, logins, cookies, history, extension storage and settings.
- Pins, essentials and folders: 173 pinned tabs, 12 essentials and 19 folders that change daily are browsing state, not intent.
- Rabby Wallet, which has no AMO listing; the user-disabled add-ons (Vimium, Unhook, Enhancer for YouTube, AdGuard), whose disabled state lives in extensions.json.
- The Bitwarden native-messaging manifest, which the Bitwarden app writes itself.
- Toolbar layout, for now. The module's `extensionButtons` can declare it, but the current layout holds stale buttons, and it is a one-person cosmetic.
- Mods. The flake's mods writer fetches from the theme store's `main` branch with curl during activation: unpinned, network-dependent, and not a derivation. The person's one mod is disabled anyway.
- The unused profiles (twilight, Initial, Cameron, the zenbrowser-backup directory), which the person deletes by hand.

### Q7. Extension sourcing and app updates
- Extensions keep the source the repository already uses: AMO `downloads/latest/<slug>/latest.xpi` through the `ExtensionSettings` policy, `normal_installed`. Policies are the mechanism that works identically on darwin (the defaults domain) and Linux (baked into the unwrapped package).
  Pinning an XPI as a pkgs/by-name fetch would pin only the first install: AMO auto-update moves every signed add-on afterwards (A545). The declarative fact is which add-ons a person has, not their versions.
  `normal_installed` lets a person disable or remove an add-on, and keeps its storage, so a signed-in Bitwarden keeps its vault state.
- `DisableAppUpdate`: the flake defaults it to true. That is right on Linux, where the package comes from the store. On darwin it matches the repository's posture: activation never upgrades a cask (`onActivation.upgrade = false`), and casks are upgraded on purpose with `just host upgrade-cask <cask>`. `brew upgrade` alone skips `auto_updates` casks such as zen. Keep it true everywhere, and update Zen on Macs with `just host upgrade-cask zen`, which replaces today's manual in-menu update (`app.update.auto = false`). Rejected: setting it false on darwin. That would let one app escape the deliberate-upgrade posture.

### Q8. Which people and hosts?
- Now: crs58 on stibnite, adopting `3vrjsd9j.Default (release)`, and cameron on pyrite, moving from the `extraImports` entry to the field with `profilePath = "v390cpau.Default Profile"`. Both read crs58's person data.
- Later: anyone opts in with one attachment line. On NixOS a new profile can be any fresh name, which home-manager creates and selects through profiles.ini. On darwin the person launches Zen once and records the directory Zen created.

### Q9. What fails when something drifts?
- **Malformed person data** fails at evaluation, through the option types:
  - add-on ids match the AMO id grammar (an `{uuid}` or `name@domain` form) and slugs `[a-z0-9-]+`;
  - space and container ids are UUID-shaped, container colours and icons are the browser's enums;
  - pref values are bool, int or string;
  - a pref name in the identity, sync or credential class (`services.sync.*`, `identity.fxaccounts.*`, `signon.*` other than `rememberSignons`) is refused.
  A pure mapper, `flake.lib.zenBrowserProfile`, has an in-process test with a fixture and a malformed mutant that must throw (the `users/lib.test.nix` pattern; A301 makes type errors catchable).
- **Baseline drift** is checked by a fleet obligation, `zenBrowserObligations`, judged in the machine checks on every checked host with a zen attachment:
  - every baseline extension id is in `policies.ExtensionSettings`;
  - every baseline pref's final value is the baseline value or the person's declared override;
  - on darwin, `finalPackage` is null and profiles.ini is disowned; everywhere, `DisableAppUpdate` is true;
  - on Linux, `finalPackage` is `zen-beta`;
  - the profile path is the attachment's.
  Fixtures and mutants run as one `mkJudgeCheck`.
- **A wrong profile path at runtime** is caught by the guard package's fixture check, with one case that must fail.
- The existing ~~`pyrite-desktop`~~ check stays. **Superseded:** the check is `checks.x86_64-linux.pyrite-zen-desktop`, defined in `modules/checks/pyrite-desktop.nix:41`.

### Q10. Do den and clan pull in different directions?
Barely.
- Clan's model for "some hosts do X" is an inventory service with roles. That is right for things with roles on several hosts that talk to each other (otel-collector, nix-builders). A browser profile has no roles and no cross-host traffic, and clan's `users` service creates NixOS accounts only (A343), so it cannot carry darwin homes. Den's relation-triggered aspect wins.
- Clan vars are not used: the profile holds no secrets, and the design forbids them by type.
- Clan-core being in maintenance mode (A360) is a further reason not to couple a person-facing feature to it.

## Questions for the person steering (each with a recommendation)

1. Is `zen.view.compact.enable-at-startup = true` on pyrite deliberate (a host difference) or drift? Recommendation: person value false; if pyrite should start compact, set it with `mkForce` in pyrite's attachment `overrides`.
2. Baseline extensions: only Bitwarden and uBlock Origin, or Dark Reader too? Recommendation: the two. Everything else stays in crs58's person data.
3. Should Refined GitHub stay declared, given it is disabled on stibnite? Recommendation: keep it. `normal_installed` will not re-enable it [INFERENCE from Firefox's policy semantics; checked in tasks].
4. Should the `main` workspace be renamed or recreated in Zen so its uuid carries braces, letting all five workspaces be declared? Recommendation: wait for the writer test (tasks group 4), then decide.
5. Should Firefox Sync's prefs engine be turned off, since synced prefs can override the declared ones until the next launch? Recommendation: leave it on. user.js reapplies at every launch; the person decides.
6. Delete the four unused stibnite profiles? Recommendation: yes, by hand, after the adoption backup. The design does not depend on it.

## Revision after review (2026-12-01)

This section records a review against denful/den, sini/gen and clan-core, and the person steering's answers. It supersedes the matching parts above; design.md is authoritative.

- **Q5 revised.** Per-person data is a typed option at `flake.users.<account>.zenBrowser`, declared in the feature's own directory by re-declaring `options.flake.users` as `attrsOf (submodule { options.zenBrowser = …; })`. This is the merge `modules/lib/host-users.nix:119` already does on `flake.fleet.hosts`, and the slot den's aspect-settings pattern describes. It is the convention shared with `per-user-mac-defaults`. Den and the registry agree, so the earlier "habit beats den" reading is withdrawn. `omnigraphClient` is the precedent for the per-pair mark (Q5 point 3), not for person data.
- **Priorities.** Baseline at `mkDefault`, key by key; person at `mkOverride 900`; pair `overrides` at normal priority. The obligation accepts a pair's override of a baseline key.
- **Selection.** The attachment field stays as the selector, because the profile path is a per-pair fact and adoption risks data. Its `apply` requires the host tag `workstation`, a host fact like `admin`/`uid`. pyrite gains the tag; stibnite has it already. `home-manager-integration` does the import, not the attachment submodule.
- **Update fallback.** `app.update.auto = false` in user.js on Macs, independent of whether Zen reads policies from defaults (A541).
- **Answers from the person steering:**
  - compact mode is off at startup for crs58 everywhere, pyrite included, with no per-pair override;
  - the baseline add-ons should be broader than two, at least Foxy Calculator, Paperpile and Raindrop.io. Design D12 proposes the full split for confirmation;
  - all Sync engines stay on;
  - nothing is deleted by automation or by an agent. The unused profiles are reviewed and deleted by hand with the person steering present, after the backup.
