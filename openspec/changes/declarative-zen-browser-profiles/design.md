## Context

- **Current state.** `flake.modules.homeManager.zen-browser` (`modules/home/zen-browser/default.nix`) imports the vendored `inputs.zen-browser.homeModules.beta` (0xc000022070/zen-browser-flake `8fff5095`, beta 1.24.3b, built on home-manager's `mkFirefoxModule`). It writes one person's prefs, 12 AMO extensions, search engines, shortcuts and userChrome into `profiles.default` at `v390cpau.Default Profile`.
  Only pyrite cameron imports it, through `extraImports` in `modules/lib/host-users.nix`. `checks.x86_64-linux.pyrite-zen-desktop` (`modules/checks/pyrite-desktop.nix:41`) pins one wrapped `zen-beta` in that home.
- **stibnite.** crs58's primary profile `Profiles/3vrjsd9j.Default (release)` is hand-made. It was last opened by the Homebrew cask's 1.25b, and it is selected by installs.ini rather than profiles.ini.
  Sync is signed in. There are 275 tabs, of which 173 are pinned and 12 essentials, and five workspaces.
  The inventory (`logs/zen-profile-inventory-20261201-030129.md`, untracked) lists what matches, differs and is missing.
- **Constraints.** No secrets in a profile. Every derivation is a `pkgs/by-name` package. Per-person data on the person entity, behaviour in an aspect reached through the relation, no username in a shared module. Host-wide system settings stay in darwin/NixOS aspects. Clan services only for multi-host roles.
- **Sibling change.** `per-user-mac-defaults` uses the same per-person convention. It modifies the `host-user-attachment-interface` requirement `One home-manager integration aspect per class`, and it introduces the rule that the integration names no feature: `flake.darwinHomeParts : listOf str`, a typed top-level option for the same reason as `flake.attachmentFieldParts`. This change modifies that requirement too, lands second, and rebases its delta onto the sibling's text at archive.
  The sibling words `modules/README.md` §How a named module reaches a configuration (line 109) as "standalone home, plus the integration's class home parts, plus the imports its attachment's fields select, plus extraImports". This change relies on that wording and does not edit it.
- **Concurrent work.** Session 80590 is editing `modules/machines/nixos/pyrite/default.nix` and `modules/checks/pyrite-desktop.nix`. Implementation tasks touching `pyrite-desktop.nix` or `modules/lib/hosts.nix` rebase onto that work first (tasks.md 0.2).
- **Stakeholders.** crs58/cameron now. Later, the other people with homes: christophersmith, janettesmith, raquel, tara.
- **References for the reviewer.**
  - den `docs/src/content/docs/explanation/choosing-a-mechanism.mdx` (class key vs quirk vs policy) and `guides/aspect-settings.mdx:23-31` (the aspect declares a typed slot on the entity; the entity sets it);
  - gen `TERMINOLOGY.md` §gen-settings (layered fold, least to most specific, positional last-wins);
  - clan-core `clanServices/` at `78d5de23b` (no browser service; `users` is NixOS-only, A343);
  - the registry's own precedent for re-declaring an entity option from another file: `modules/lib/host-users.nix:119` re-declares `options.flake.fleet.hosts` with a submodule that merges into `lib/hosts.nix`'s (`openspec/changes/archive/2026-11-27-type-the-fleet-host-registry/brainstorm.md:59`).

## Goals / Non-Goals

**Goals:**
- One baseline every opted-in person gets, on darwin and NixOS.
- A person's own choices (extensions beyond baseline, prefs, engines, containers, workspaces, shortcuts, userChrome, homepage) stated once on the person and applied in each of their Zen homes.
- Adopt stibnite's existing profile in place, with no loss of browsing state, and with a backup of every file the first activation replaces.
- Opting in is one attachment entry per host and account, allowed only on a workstation host.
- Checks that fail on baseline drift, on malformed person data, and, at activation, on a profile path that is not the one Zen selects.

**Non-Goals:**
- Declaring pins, essentials, folders, tabs, history, logins, cookies, sync sign-in, extension storage or extension settings.
- Pinning extension versions.
- Declaring mods or the toolbar layout.
- Replacing the darwin Homebrew cask with the flake's app.
- Deleting stibnite's unused profiles. No automation and no agent deletes them; the person steering removes them in a manual session after the backup (D11, task 7.6).
- A clan service.
- Implementing anything in this change unit.

## Decisions

Each decision names the den or clan concept it uses, what a new person or host needs, and the boundary it sits on: **vendored vs first-party** (the zen-browser flake and home-manager vs our modules), **source vs delivered** (what the repository declares vs what lands in the profile directory and the defaults domain).

### D1: Use the vendored zen-browser home-manager module on both platforms
- **Choice**: keep `inputs.zen-browser.homeModules.beta` as the only writer of profile files. Our aspect sets its options and never writes profile files itself. The one exception is disowning profiles.ini on darwin (D3).
- **Concept**: the aspect `homeManager.zen-browser` carries `homeManager` class content (den aspect with a class key).
- **Boundary**: vendored vs first-party. Upstream owns the file formats and the state writers (customKeys.json, spaces, zen-themes.json); first-party owns values only. A flake bump changes delivery without changing our source, so the obligation in D9 judges the upstream options' final values, not files.
- **Alternatives**: a first-party user.js writer was rejected; it duplicates upstream and cannot upsert Zen's session-store rows. Policies only was rejected; they cannot express most `zen.*` prefs or workspaces.

### D2: On darwin, `package = null` and the Homebrew cask stays; on Linux, the wrapped flake package
- **Choice**: the aspect sets `programs.zen-browser.package = lib.mkIf isDarwin null`. The cask stays in `darwin.base-homebrew`'s list as a host-wide darwin aspect. Policies reach the cask through `targets.darwin.defaults."app.zen-browser.zen"` with `EnterprisePoliciesEnabled = true`, which `mkFirefoxModule` emits whenever `darwinDefaultsId` is set (`mkFirefoxModule.nix:1168-1174`), independently of the package.
  Linux keeps the flake's wrapped `zen-beta`, with policies baked into the unwrapped derivation by the flake.
- **Concept**: host-wide app installation is a darwin aspect (system scope); the profile is the home aspect's job (home scope).
- **New host**: a Mac already has the cask through `base-homebrew`; a NixOS host needs nothing beyond the attachment.
- **Boundary**: source vs delivered. On darwin the delivered policies are user defaults, read by Zen at launch (A541, not yet observed for Zen; task 7.4). The update switch also has a user.js fallback that does not depend on A541 (D7).
- **Alternatives**: the flake's signed darwin app was rejected. It is 1.24.3b against the profile's 1.25b, so it would trip downgrade protection (A542), and it would put a second app on the same bundle id.

### D3: profiles.ini and installs.ini: home-manager owns them on Linux, Zen owns them on darwin
- **Choice**: on darwin the aspect sets `home.file."${configPath}/profiles.ini".enable = lib.mkForce false`. The cask is not wrapped with `MOZ_LEGACY_PROFILES`, so Zen selects the profile through installs.ini and rewrites profiles.ini itself (A544). On Linux nothing changes: home-manager writes profiles.ini and the wrapper sets `MOZ_LEGACY_PROFILES=1`.
- **Concept**: platform policy inside the aspect, keyed on the home's `pkgs.stdenv.hostPlatform`, not on a host name.
- **New darwin person**: launch Zen once so it creates and selects a profile, then record that directory in the attachment (D6). The guard in D8 refuses an activation until the two agree.
- **Boundary**: source vs delivered. On darwin the source no longer decides which profile is selected; it only declares which directory it writes into, and the guard checks that the two agree.
- **Alternatives**: a launchd agent running `launchctl setenv MOZ_LEGACY_PROFILES 1` was rejected. It is a gui-domain agent, forbidden on `deploysWithoutScreenSession` accounts (`modules/home/core/launchd-domains.nix`), and it changes profile selection for every Firefox-family app on the account. Letting home-manager own a read-only profiles.ini on darwin was rejected because Zen writes it at start.

### D4: Three layers folded least to most specific, at three explicit priorities
- **Choice**: three layers, each at its own priority:
  - **baseline**: written in the aspect at `lib.mkDefault` (1000), key by key;
  - **person**: the person's mapped values at `lib.mkOverride 900`;
  - **pair**: exceptions in the attachment's existing `overrides`, at normal priority (100), so a pair beats its person without `mkForce`.

  This is the module system's priority merge used as a layered fold: positional, last wins, the gen-settings shape. Attribute-set options (`settings`, `search.engines`, `containers`, `spaces`, `policies.ExtensionSettings`) merge by key across layers. `keyboardShortcuts` is a list and concatenates; the flake upserts by `id`.
- **Concept**: aspect (baseline), entity data (person), relation (pair).
- **Baseline content** (fleet-wide, not one person's taste):
  - policies: `DisableTelemetry = true`; `DisableAppUpdate = true` (D7); `ExtensionSettings` for the seven baseline add-ons decided in D12 (Bitwarden, uBlock Origin, Foxy Calculator, Paperpile, Raindrop.io, Dark Reader, DownThemAll!), each `normal_installed` from AMO `latest`;
  - prefs: `signon.rememberSignons = false`, `extensions.formautofill.addresses.enabled = false` and `extensions.formautofill.creditCards.enabled = false`, because Bitwarden is the fleet's password manager;
  - prefs: `network.trr.mode = 5` and `doh-rollout.disable-heuristics = true`, because fleet names under `.zt` resolve only through the host resolver, which DNS over HTTPS would bypass;
  - prefs: `toolkit.legacyUserProfileCustomizations.stylesheets = true`, so a person's userChrome applies;
  - prefs, darwin only: `app.update.auto = false` (D7).
- **Not baseline**: search, containers, spaces, shortcuts and userChrome are written only when the person declares them, so a new adopter's hand-made engines and containers are never replaced by an empty declaration.
- **Alternatives**:
  - Making everything person data, with no baseline, was rejected; it loses the fleet posture.
  - Putting crs58's taste in the baseline was rejected; it imposes one person on everyone.
  - Writing person values at normal priority was rejected: a pair override would then need `mkForce`, and `mkForce` in `overrides` would also beat anything later meant to be stronger.

### D5: Person data is a typed option on the person entity, declared by the feature
- **Choice**: `modules/home/zen-browser/person.nix` re-declares `options.flake.users = lib.mkOption { type = lib.types.attrsOf (lib.types.submodule { options.zenBrowser = …; }); }`. That submodule merges into `modules/home/users/lib.nix`'s `flake.users` submodule, exactly as `modules/lib/host-users.nix:119` merges `users` into `flake.fleet.hosts`.
  `zenBrowser` has these fields, all defaulting to empty or null:
  - `extensions : attrsOf (strMatching amoSlug)`, keyed by add-on id;
  - `settings : attrsOf (oneOf [ bool int str ])`;
  - `search : { default; engines; hidden; aliases; }`;
  - `containers` (id, colour enum, icon enum);
  - `spaces` (UUID id, icon, position, container);
  - `keyboardShortcuts`;
  - `userChrome : lines`;
  - `homepage : nullOr str`.

  `attrsOf` cannot type its keys, so the option's `apply` asserts that every `extensions` key is an AMO id (`{uuid}` or `name@domain`) and that no `settings` key is in the refused identity, sync or credential class. Each failure names `flake.users.<account>.zenBrowser.<field>.<key>`.

  A pure function, `flake.lib.zenBrowserProfile`, maps the record to upstream `profiles.default.*` and `policies.ExtensionSettings` values. The aspect reads `flake.users.${flake.lib.accountOf config.home.username}.zenBrowser`. Values are written in a per-person file, `modules/home/users/<account>/zen-browser.nix`, which defines `flake.users.<account>.zenBrowser`.
- **Concept**: den's aspect-settings slot. The aspect declares the typed slot on the entity, the entity sets it, and "adding a setting to an aspect never touches the host schema" (den `aspect-settings.mdx:23-31`). It is also den's quirk for "extension lists": data an aspect reads. The alias `cameron` resolves to the `crs58` entity through `accountOf`, so one person record serves both accounts.
- **New person**: nothing, for the baseline. To add choices, write their `zen-browser.nix`.
- **Boundary**: first-party source. The mapping to upstream options is the only coupling to the vendored option names, and its in-process test pins them.
- **Shared convention**: the same shape as `per-user-mac-defaults`. Per-person data for a feature is a typed option at `flake.users.<account>.<feature>`, declared in that feature's own directory.
- **Alternatives**:
  - Writing `programs.zen-browser.*` in `users/<name>/default.nix` was rejected: those options exist only in homes that import the aspect, so every server home would fail to evaluate.
  - A `deferredModule` field was rejected: it is untyped until a home is evaluated, so malformed data would surface only in machine checks.
  - Declaring the field in `users/lib.nix` was rejected: it would put a feature's schema in the person registry's file, the coupling the aspect-settings pattern exists to avoid.

### D6: The opt-in is a per-pair attachment field, restricted to workstations and imported by the integration
- **Choice**: `modules/lib/host-users.nix` adds `zenBrowser : nullOr (submodule { profilePath : strMatching "[^/]+"; })`, default null, to the attachment. Like `admin` and `uid` (`host-users.nix:38-70`), its `apply` asserts a host fact: a non-null value requires the host's `tags` to be non-null and to contain `"workstation"`. A phone's `tags` is null (`modules/lib/hosts.nix:79`), so the null case is tested first. The failure names `flake.fleet.hosts.<host>.users.<account>.zenBrowser` and the host's tags.

  The integration names no feature. The modules an attachment field brings in are declared beside the feature, in a typed table `flake.attachmentFieldParts : attrsOf (functionTo (listOf raw))`, keyed by attachment field name. The function maps a non-null field value to the home modules it selects.
  - The table's option is declared once, generically, in `system/home-manager-integration.nix`.
  - It is a top-level `flake` option, not `flake.lib`, because `flake.lib` is `lazyAttrsOf raw` (`modules/lib/option.nix`), which cannot merge keys contributed from several files.
  - `modules/home/zen-browser/default.nix` contributes `flake.attachmentFieldParts.zenBrowser = v: [ flake.modules.homeManager.zen-browser { programs.zen-browser.profiles.default.path = v.profilePath; } ]`.

  `flake.modules.{nixos,darwin}.home-manager-integration`, the only writer of homes (`system/home-manager-integration.nix:67-68`), maps the table generically. It concatenates, for every key whose attachment value is non-null, that key's function applied to the value. The result goes after the class home parts (`map (n: flake.modules.homeManager.${n}) config.flake.darwinHomeParts` on darwin) and before `extraImports` and `overrides`, following the sibling's README wording.
  pyrite's hand-written `extraImports` loses `zen-browser`. stibnite gains `zenBrowser.profilePath = "3vrjsd9j.Default (release)"`, pyrite `zenBrowser.profilePath = "v390cpau.Default Profile"`.
  `modules/lib/hosts.nix` adds `"workstation"` to pyrite's tags; stibnite already carries it. No clan service selects `workstation` today, and task 2.3 checks that the inventory's role members do not change.
- **Concept**: a relation record, the host-user pair, whose mark triggers an include (den's `policy.include` keyed on the relation). The rule "field → modules" is declared beside the behaviour, as a policy is in den. The one aspect that writes homes applies the rule generically, so the attachment stays data and the integration names no feature, which is the `darwinHomeParts` rule from `per-user-mac-defaults`.
  `omnigraphClient` is the precedent for a per-pair mark that a consumer reads. The profile directory is a fact of the pair because it differs per host for one person, and adopting the wrong directory risks data. The tag assertion is a host fact, like `admin`'s darwin-only rule.
- **New person or host**: exactly one entry on a host tagged `workstation`. On NixOS a fresh name works, because home-manager creates the directory and selects it through profiles.ini. On darwin it is the directory Zen created (D3).
- **New feature selected by an attachment field**: one `flake.attachmentFieldParts.<field>` entry beside the feature, and no edit to the integration.
- **Alternatives**:
  - An aggregate entry was rejected: aggregates are person-wide, so it would put Zen on magnetite, galena, cinnabar, electrum and scheelite and on every standalone home.
  - The attachment submodule appending to its own `extraImports` was rejected: it makes the relation write home composition, which `home-manager-integration` alone does.
  - The integration importing `homeModules.zen-browser` by name was rejected: the integration would name a feature.
  - A tag-only policy (every attachment on a workstation gets Zen) was rejected: the profile path is still per pair, and adoption must be deliberate.

### D7: Extensions from AMO by policy, unpinned; app updates only on purpose
- **Choice**: keep the source the repository already uses: `https://addons.mozilla.org/firefox/downloads/latest/<slug>/latest.xpi` through `policies.ExtensionSettings`, `installation_mode = "normal_installed"`. A person can disable or remove an add-on, its storage is untouched, and the policy works the same on both platforms.
  `DisableAppUpdate = true` on both platforms (the flake's default). On Linux the store owns the version. On darwin, activation never upgrades a cask, and the repository upgrades casks deliberately (`homebrew.onActivation.upgrade = false`, `just host upgrade-cask zen`); `brew upgrade` alone skips the `auto_updates` cask (A548).
  On darwin the baseline also writes `app.update.auto = false` to user.js. That keeps automatic updates off even if A541 fails and the policy never arrives. It is today's stibnite value.
- **Concept**: baseline policy content in the aspect. The darwin app's version is the system-level cask's, upgraded by the existing recipe.
- **Boundary**: source vs delivered. The source declares which add-ons a person has; the delivered version is AMO's and changes by auto-update (A545).
- **Alternatives**:
  - Pinned XPIs as pkgs/by-name fetches were rejected: AMO auto-update supersedes the pin after the first install, so the pin is only true once.
  - `force_installed` was rejected: it blocks removal, and it reinstalls a disabled add-on's state on every policy change.
  - `extensions.packages` was rejected: it is sideloaded into the profile and needs a store-path XPI per add-on.

### D8: A guard package refuses a darwin activation whose profile path is not Zen's selection
- **Choice**: `pkgs/by-name/zen-profile-guard/` is a `writeShellApplication` with `coreutils` and `gnugrep`. It takes the config root and the declared path.
  - If `installs.ini` exists and no section's `Default=` equals `Profiles/<path>`, it exits non-zero, printing the defaults found.
  - If `installs.ini` is absent, it warns and exits 0, for a darwin account that has never launched Zen.

  The aspect runs it as a home-manager activation step before `checkLinkTargets`, on darwin only. On Linux, profiles.ini is home-manager's, so the path is selected by construction.
- **Concept**: a first-party derivation consumed by the home, a package per the placement rule.
- **Boundary**: source vs delivered, the one runtime check of delivered state. It reads installs.ini and writes nothing.
- **Alternatives**: no guard was rejected, because a typo silently creates an empty directory Zen ignores. An activation that rewrites installs.ini was rejected, because changing which profile Zen opens is exactly the data-loss risk.

### D9: Checks
- **Type layer**: malformed person or pair data fails evaluation of `flake.users` or `flake.fleet.hosts`, through option types and the `apply` assertions (D5, D6). Examples: a bad add-on id key, a non-UUID space id, an unknown container colour, a sync-class pref name, a `zenBrowser` on a host without `workstation`.
- **In-process**: `modules/home/zen-browser/lib.test.nix` tests `flake.lib.zenBrowserProfile` with the `home/users/lib.test.nix` pattern, as `checks.x86_64-linux.eval-zen-browser-lib`. It covers:
  - a fixture person whose output keeps the baseline and adds its own;
  - a person value beating a baseline key;
  - a malformed mutant whose `builtins.tryEval` fails (A301).
- **Rung 1**: `flake.lib.zenBrowserObligations.failures` in `modules/home/zen-browser/obligations.nix` (the `darwin/resolver-reload.nix:77-90` shape), registered as `fleetObligations.zenBrowserObligations` and in `registeredObligations` (`modules/checks/machines.nix:38`). For each home of a checked host whose attachment has `zenBrowser`, it fails when:
  - a baseline extension id is missing from `policies.ExtensionSettings`;
  - a baseline pref's winning definition is neither the aspect's baseline, the person mapping, nor the pair's `overrides` (judged from the option's definitions and their files). A pair's override of a baseline key passes;
  - `DisableAppUpdate` is not true, or, on darwin, `app.update.auto` is not false;
  - on darwin, `finalPackage` is not null or profiles.ini is not disowned;
  - on Linux, `finalPackage` is not `zen-beta`;
  - `profiles.default.path` is not the attachment's `profilePath`;
  - a pref name in the refused class appears in the final settings.

  Its fixtures and mutants are one `flake.lib.mkJudgeCheck` check, `checks.x86_64-linux.zen-browser-obligations`, with a mutant per clause, a pair-override fixture that must pass, and the expected failure counts.
- **Rung 2**: `checks.x86_64-linux.zen-profile-guard` runs the guard against fixture config roots: a matching installs.ini, a mismatching one (must fail), and none (warns and passes). The package also gets the generated `package-zen-profile-guard` check, with `testSizes` entries on both gated systems, `x86_64-linux` and `aarch64-darwin`.
- **Kept**: `checks.x86_64-linux.pyrite-zen-desktop` (one wrapped `zen-beta` in pyrite cameron's home).
- **What the checks cannot see**: Zen applying a pref or policy at runtime, sync changing a pref between launches, an AMO slug going away, and a darwin account that never launched Zen (the guard warns, it does not fail).

### D10: Den, the registry and clan-core
- **Den and the registry agree.** Den's aspect-settings pattern has the aspect declare its typed slot on the entity. The registry already merges an entity option re-declared from another file (`host-users.nix:119` on `flake.fleet.hosts`). So the feature declares `flake.users.<account>.zenBrowser` in its own directory (D5), the convention shared with `per-user-mac-defaults`. The relation's mark is read by the home-writing aspect (D6), as `omnigraphClient` is read by its consumer.
- **Drift from den.** The feature keys (`zenBrowser` here, `macDefaults` from `per-user-mac-defaults`) sit beside the person entity's own fields rather than under a reserved namespace like den's `settings.<aspectPath>`, so a feature name can collide with an entity field; such a collision fails evaluation as a duplicate option declaration.
- **Clan.** Multi-host behaviour is an inventory service with roles, and accounts come from the `users` service. A browser profile has no roles and no cross-host traffic, and `users` creates NixOS accounts only (A343), so it cannot carry the darwin home. **Den's relation-triggered aspect wins.**
  The `workstation` tag is a registry fact that clan's inventory also carries. The opt-in asserts it, but no clan role selects it (task 2.3 checks membership is unchanged).
  No clan vars are needed, because no secret enters the profile (D5 refuses sync and credential prefs). Clan-core being in maintenance mode (A360) argues against new coupling.

### D11: Answers settled by the person steering
- Compact mode is off at startup for crs58 everywhere, pyrite included: `zen.view.compact.enable-at-startup = false` in crs58's person data, with no per-pair override. pyrite changes from on to off (task 2.6, scenario `Compact mode is off at startup on both of crs58's hosts`).
- All Firefox Sync engines stay on. The risk that sync changes a declared pref between starts is accepted (A546, A547).
- Nothing is deleted by automation or by an agent. The four unused stibnite profiles are reviewed and deleted together with the person steering present, after the pre-adoption backup. Task 7.6 lists each path with its size and last use, for that review.

### D12: Which installed add-ons are fleet baseline and which are crs58's own (decided)
The inventory lists 12 add-ons that are installed on stibnite and listed on AMO. The test for the baseline: useful to anyone on the fleet, no developer or account-specific purpose, and harmless when unused (`normal_installed`, removable).

| Add-on | Id | AMO slug | Layer | Why |
|---|---|---|---|---|
| Bitwarden Password Manager | `{446900e4-71c2-419f-a6a7-df9c091e268b}` | `bitwarden-password-manager` | baseline | the fleet's password manager (`bitwarden-key-pins`, the Bitwarden App Store app in `base-homebrew`); the baseline turns browser password saving off |
| uBlock Origin | `uBlock0@raymondhill.net` | `ublock-origin` | baseline | blocks ads and trackers, a security posture for everyone |
| Foxy Calculator | `{b5267224-4e4f-4f5c-bd35-3b1a79bef84a}` | `foxy-calculator` | baseline | general utility, no account; requested by the person steering |
| Paperpile | `firefox-production@paperpile.com` | `paperpile-addon` | baseline | the household's reference manager; requested; inert until signed in |
| Raindrop.io | `jid0-adyhmvsP91nUO8pRv0Mn2VKeB84@jetpack` | `raindropio` | baseline | bookmark manager; requested; inert until signed in |
| Dark Reader | `addon@darkreader.org` | `darkreader` | baseline | general readability and accessibility, no account |
| DownThemAll! | `{DDC359D1-844A-42a7-9AA1-88A850A938A8}` | `downthemall` | baseline | general download manager, no account |
| Refined GitHub | `{a4c4eda4-fb84-4a84-b4a1-f7c1cbf2a1ad}` | `refined-github-` | crs58 | developer tool for GitHub; disabled on stibnite |
| Violentmonkey | `{aecec67f-0d10-4fa7-b7c7-609a2db280cf}` | `violentmonkey` | crs58 | runs arbitrary user scripts; a capability to opt into, not to hand everyone |
| Mergify | `d1b33d6a57c463f0daef4abfb625edddd1c2d5d9@mergify.com` | `mergify` | crs58 | developer merge-queue tool |
| Hackertab | `{f8793186-e9da-4332-aa1e-dc3d9f7bb04c}` | `hackertab-dev` | crs58 | replaces the new-tab page with developer news, which would impose on others |
| Bitly | `extension@bitly.com` | `bitly-shorten` | crs58 | tied to a personal Bitly account |

Rabby Wallet is installed but not on AMO, so it cannot be declared. The four user-disabled add-ons (Vimium, Unhook, Enhancer for YouTube, AdGuard) stay manual.
The person steering confirmed this split as proposed (2026-12-01): seven baseline add-ons, five in crs58's record, and Rabby stays manual.

## Risks / Trade-offs

- [Risk] Declaring a space whose stored uuid lacks braces (stibnite `main`) creates a duplicate workspace, because the flake writes `{id}` (A543). → Mitigation: run the flake's writer on a copy of `zen-sessions.jsonlz4` before declaring any space (tasks group 4); `main` stays undeclared until that test settles it.
- [Risk] The search engine file is replaced without a backup when the person declares engines (`search.force`). → Mitigation: a pre-adoption backup of search.json.mozlz4 and the other touched files (Migration step 2); the declared engines equal stibnite's.
- [Risk] Zen running during activation: the state writers skip and print a notice, while home.file links still land. → Mitigation: the runbook closes Zen first, and a later activation applies the skipped fragments.
- [Risk] Firefox Sync's prefs and add-ons engines can change a declared pref, or reinstall a removed add-on, between launches. → Accepted (D11): user.js reapplies at every launch.
- [Risk] A541 is unverified for Zen: Zen may not read policies from the user defaults domain. → Mitigation:
  - `app.update.auto = false` in user.js keeps updates off regardless;
  - task 7.4 observes `about:policies`;
  - if policies do not arrive, the baseline add-ons fall back to being installed by hand on darwin, and the obligation's darwin policy clause is dropped (task 7.5).
- [Risk] Adding `workstation` to pyrite's tags could move pyrite into a clan role that selects that tag. → Mitigation: none selects it today; task 2.3 compares `flake.lib.inventoryMembers` for every service role before and after.
- [Trade-off] Extensions are unpinned, so builds do not reproduce add-on versions. → Accepted: AMO auto-update would supersede any pin (A545).
- [Trade-off] On darwin a new person must launch Zen once before opting in. → Accepted: the alternative (D3) needs a gui agent forbidden on several accounts.
- [Trade-off] pyrite's profile gains crs58's stibnite-only prefs (right-side tabs, workspace indicator, ml, print defaults) and changes compact-at-startup from on to off, because both accounts are one person (D11).

## Migration Plan

Deployment order: **pyrite, then stibnite**. The tag edit changes the shared registry, but no consumer reads `workstation` for pyrite except the new assertion, so no other host's behaviour changes. Both deploys are home-only, plus pyrite's inventory tag.
1. Land the change after `per-user-mac-defaults`, rebasing onto its `home-manager-integration` text. `just drv-diff` shows:
   - pyrite's home differs only in the intended prefs;
   - stibnite's home gains the Zen files, defaults and guard;
   - no system closure changes beyond those homes.
2. **stibnite pre-adoption backup** (by hand, Zen closed): copy these from `Profiles/3vrjsd9j.Default (release)` to `~/Library/Application Support/zen/adoption-backup-<date>/`:
   - search.json.mozlz4, containers.json, customKeys.json, zen-themes.json, zen-sessions.jsonlz4, `zen-sessions-backup/`;
   - `chrome/`, prefs.js, extensions.json;
   - profiles.ini and installs.ini from the config root.

   Check the copy with `ls -la`. Deleting the unused profiles is a separate manual session with the person steering (task 7.6).
3. Deploy pyrite (`just host update-ask pyrite`). With Zen closed, open Zen and confirm `about:policies` and the declared prefs, then read every alert posted since the deploy started.
4. Deploy stibnite (`just host darwin stibnite`) with Zen closed. The guard passes. home.file moves `chrome/userChrome.css` aside as `.before-home-manager`. Then open Zen and check:
   - the 5 workspaces, 173 pins and 12 essentials are intact;
   - `about:policies` lists the baseline;
   - `about:support` names the same profile directory.
5. **Rollback**: revert the attachment entry and redeploy. That removes the links (user.js, chrome) and the guard. It leaves the `app.zen-browser.zen` defaults keys in place, because home-manager writes them with `defaults import`, which merges and never deletes; remove them by hand as the account: `defaults delete app.zen-browser.zen EnterprisePoliciesEnabled; defaults delete app.zen-browser.zen ExtensionSettings; defaults delete app.zen-browser.zen DisableAppUpdate; defaults delete app.zen-browser.zen DisableTelemetry`. Then restore any file from the step 2 backup. Zen's own selection was never changed, so no profile switch is needed.

## Open Questions

1. Recreate or rename the `main` workspace so all five can be declared? Recommendation: decide after the writer test in group 4.
2. Should a later change declare the toolbar layout (`extensionButtons`) and mods from a pinned theme-store package? Recommendation: not now. The layout carries stale buttons and the one mod is disabled.
3. Refined GitHub stays declared while disabled on stibnite. Task 7.4 observes that `normal_installed` leaves it disabled (A545). If it does not, move it out of crs58's data.
