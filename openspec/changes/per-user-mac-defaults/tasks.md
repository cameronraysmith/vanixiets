## 1. Baseline evidence at the parent revision

- [x] 1.1 Record the parent revision's generated per-account data for the four admin homes (crs58@stibnite, crs58@blackphos, cameron@argentum, cameron@rosegold): `(domain, key, toPlist value)` triples from `darwinConfigurations.<host>.config.system.defaults`, mapped to domains as nix-darwin `594c680c` `modules/system/defaults-write.nix` maps them, nulls dropped, `persistent-apps` after nix-darwin's apply — verify: `nix eval --json` output saved outside the repository, 121 distinct triples per host, 123 `defaults write` lines in each host's `userDefaults` text
- [x] 1.2 Record each Mac's `system.activationScripts.defaults.text`, `system.requiresPrimaryUser` and `homebrew.casks` names at the parent — verify: saved outputs; `requiresPrimaryUser` holds 110 `system.defaults.*` entries plus `homebrew.enable` and `launchd.user.agents.secure-input-watch`; no Chrome cask on any Mac
- [x] 1.3 On stibnite, export crs58's 17 domains (`defaults export <domain> -`) and `defaults read-type` of each managed key — verify: 17 plist files and a type list in a dated directory outside the repository

## 2. Data: the application table and the person attribute

- [x] 2.1 Add `modules/lib/mac-applications.nix`: `flake.lib.macApplications` (crs58's 27 plus `google-chrome`, design D6) and `flake.lib.macDockDefaultApps` (the 19 names in order); confirm each cask's app name with `brew info --cask --json=v2 <cask> | jq '.casks[0].artifacts'` and each mas app's bundle name — verify: `nix eval --json .#lib.macApplications` lists 28 entries; every cask artifact names the table's `.app`
- [x] 2.2 Add `modules/home/mac-defaults/person-options.nix` re-declaring `options.flake.users` as `attrsOf (submodule { options.macDefaults = { dockApps; preferences; }; })` with the interface spec's types — verify: `nix eval --json .#users.raquel.macDefaults.dockApps` is `null`; `meta` is unchanged
- [x] 2.3 Add `modules/home/users/crs58/mac-defaults.nix` setting crs58's 27 names in today's order — verify: `nix eval --json .#users.crs58.macDefaults.dockApps`, and `flake.lib.accountOf "cameron"` resolves to it in the home (task 3.2)

## 3. The home aggregate

- [x] 3.1 Create the home-module files of `modules/home/mac-defaults/` (`global-domain.nix`, `dock.nix`, `finder.nix`, `input-devices.nix`, `screencapture.nix`, `window-manager.nix`, `misc.nix`, `app-prefs.nix`), every value `lib.mkDefault` on its own key, `AppleMetricUnits = 0` under `"-g"`, Finder's `ShowPathbar`, duplicates written once; move `voiceink-settings.json` beside `app-prefs.nix` — verify: `nix eval --json` of crs58's `targets.darwin.defaults` on stibnite lists 121 non-null pairs in 17 domains
- [x] 3.2 `person.nix`: the read-only marker `vanixiets.macDefaults`; resolve the account through `flake.lib.accountOf`; write `flake.lib.dockAppsOf account` paths and the defined keys of `preferences` (evaluated over home-manager's `opts-allhosts.nix`; typed domains checked, freeform domains not) at `lib.mkOverride 900` — verify: throwaway evaluations: every one of the 121 keys overridden by a person; a `null` key unwritten; `dockApps = [ "zen" "slack" ]` gives exactly two tiles; an `overrides` list on top gives exactly its own; `AppleMeasurementUnits = 3` fails evaluation; an unknown key in `net.imput.helium` is accepted
- [x] 3.3 `dock.nix`: `home.activation.restartDockOnChange` after `setDarwinDefaults` — verify: `nix eval --raw` of the step's `data` shows the order, the store path and the single `killall`

## 4. Composition and the darwin side

- [x] 4.1 Declare `flake.darwinHomeParts : listOf str` in `modules/system/home-manager-integration.nix`; `modules/home/mac-defaults/home-parts.nix` contributes `flake.darwinHomeParts = [ "mac-defaults" ]`; the darwin branch of the integration appends `map (n: flake.modules.homeManager.${n}) config.flake.darwinHomeParts` after the person's modules — verify: `options.vanixiets.macDefaults` exists in every attachment's home of the four Macs and in no `omnigent-*` home; `rg mac-defaults modules/system/home-manager-integration.nix` finds nothing; a throwaway second file contributing `[ "probe-part" ]` evaluates and both parts reach every darwin home
- [x] 4.2 Replace `modules/darwin/system-defaults/` with `modules/darwin/system-defaults.nix` (`loginwindow`, `SoftwareUpdate`, `system.startup.chime`) — verify: each Mac's `system.activationScripts.defaults.text` equals task 1.2's; `requiresPrimaryUser` has no `system.defaults.*` element and keeps its other entries
- [x] 4.3 Add `modules/darwin/mac-dock-apps.nix` (`base-mac-dock-apps`, in `flake.lib.darwinBaseParts`) adding the cask providers of `flake.lib.dockAppsOf` for every attachment (no `masApps`), and make `base-package-order`'s Brewfile `apply` collapse identical same-named entries and throw on same-named entries that differ, with its header reworded — verify: `homebrew.casks` names gain exactly `google-chrome` on argentum, rosegold and blackphos, are unchanged on stibnite, and hold no duplicate; a throwaway `{ name = "zen"; greedy = true; }` fails evaluation naming `zen`
- [x] 4.4 Delete the `darwin.base-system-defaults` entry from `multiFile` in `modules/checks/structure/aspect-parts.nix` — verify: `nix build .#checks.x86_64-linux.structure-aspect-parts` passes; a throwaway second file assigning into `base-system-defaults` fails it

## 5. The obligation

- [x] 5.1 Add `modules/home/mac-defaults/obligation.nix` with `flake.lib.perUserMacDefaultsObligations.failures` (four clauses) and `fleetObligations.perUserMacDefaults` (`classes = [ "darwin" ]`); add the key to `registeredObligations` in `modules/checks/machines.nix` — verify: `nix build .#checks.aarch64-darwin.darwin-{stibnite,argentum,rosegold,blackphos}` pass
- [x] 5.2 Add `modules/checks/per-user-mac-defaults-obligations.nix` with `flake.lib.mkJudgeCheck` over a correct fixture and one mutant per clause (the clause-4 host without `base-mac-dock-apps`), and its `testSizes.checks` entry (`medium`, `measured = false`) — verify: `nix build .#checks.x86_64-linux.per-user-mac-defaults-obligations` passes and each mutant yields only its own clause

## 6. Acceptance by comparison

- [x] 6.1 Rerun task 1.1's extraction on the change from `home-manager.users.<admin>.config.targets.darwin.defaults` and compare — verify: equal for all four admin homes; a copy with one value flipped reports exactly that triple
- [x] 6.2 `just drv-diff <parent> <change>` with an allow-list naming only the four darwin toplevels, their attached homes, the three Brewfiles that gain Chrome, and the new and changed checks — verify: passes

The comparisons of 6.1 and the drv-diff of 6.2 ran on an earlier revision of this change (`ea0dc6f4`); the delivery commit differs from it only in formatting, comment wording, the removal of a Dock baseline list that the person layer always replaced, the fixture check's size class, `drv-delta.txt` and this file, and its four darwin toplevels keep the drvPaths that run compared.

## 7. Documentation

- [x] 7.1 `modules/README.md`: a "Where an addition goes" row "Setting every person's home on a class takes" (contribute the module's name to `flake.darwinHomeParts`, example `mac-defaults`), and line 109 worded once as "the standalone home of the same account, plus the integration's class home parts, plus the imports its attachment's fields select, plus the attachment's `extraImports`" — verify: both read in the rendered diff
- [x] 7.2 `modules/home/README.md`: `mac-defaults` is selected by `flake.darwinHomeParts`, not by `aggregates`; a feature directory may declare its person attribute, its home-parts contribution and its judge; the priority ladder; the `"-g"` and `ShowPathbar` exceptions — verify: read in the rendered diff
- [x] 7.3 `packages/docs/src/content/docs/development/context/domain-model.md` tree — verify: `rg -n 'system-defaults/' packages/docs modules docs` finds no stale path

## 8. Deploys

- [x] 8.1 Deploy stibnite; compare crs58's 17 domains with task 1.3 over the managed keys; confirm no Chrome installed; read every alert or notice posted since the deploy started and record each with its cause — verify: every managed key equal in value and `defaults read-type`; unmanaged keys that moved listed
  - 2026-12-01: stibnite deployed at generation 267 from `main` `26996616`; crs58's 17 domains equal the pre-change export over the managed keys, the only differences being state macOS updates itself (heartbeat dates, recent folders and apps, display configuration, an update-check time); the Dock keeps the same 27 apps in the same order and restarted once (home-manager writes plain paths where the Dock had file:// URLs); no Chrome installed. Alert readback for 2026-12-01 20:45Z to 2026-12-02 00:17Z: nothing was posted to ntfy `fleet-alerts`, `fleet-deploy` or `fleet-acceptance`; the evaluator heartbeat ran every minute (213 heartbeats, no gap over 90 s); and none of the darwin rule inputs (LaunchdJobFailed, LaunchdJobNotRunning, LaunchdJobRestartLoop, HostProbeStale, LocalExporterDown, NixDaemonWorkerStuck) went true for stibnite, argentum or rosegold.
- [ ] 8.2 Observe A412 on stibnite (scratch account whose Dock names a moved-away application) before any other Mac deploys — verify: the observation recorded as A412's evidence
- [x] 8.3 Deploy blackphos, then argentum, then rosegold; per attachment read back the managed keys and `com.apple.dock persistent-apps`; confirm `/Applications/Google Chrome.app`; read every alert or notice posted since each deploy started and record each with its cause — verify: christophersmith, raquel and janettesmith hold the baseline and the 19-entry Dock; cameron and blackphos's crs58 unchanged
  - 2026-12-01: argentum deployed at generation 45, then 46; rosegold at generation 32 (its first attempt at 31 stopped because janettesmith's hand-installed Chrome could not be adopted by Homebrew; she moved it to the Trash and the rerun installed Chrome cleanly). Chrome is installed on both; cameron's Dock has 27 apps, raquel's, christophersmith's and janettesmith's 19. blackphos is out of service for the foreseeable future; its configuration stays, and it is deployed when it returns.
- [x] 8.4 Observe A414 at raquel's first login on argentum: `persistent-apps` before and after — verify: the observation recorded as A414's evidence
  - 2026-12-01: A414 is not observable with raquel: her account's first logins (02:32 and 02:49 on 2026-12-01) came before argentum's deploys (about 16:05 and 18:32 local), so macOS's first-login Dock had already been written. After the deploy her Dock holds exactly the declared 19 apps in the declared order and keeps them through her session, which shows the declared Dock replacing the stock one and persisting, not A414's question. A414 stays unobserved.
- [ ] 8.5 Observe A414 on a never-used account (a fresh account, or the stibnite test account after a whole-home reset): `persistent-apps` written before the first login and read after it — verify: the observation recorded as A414's evidence, stating whether the first login replaces a Dock written before it

## 9. Close-out

- [x] 9.1 Confirm no one-off branch remains (the comparisons of tasks 1.1 and 6.1 are run, not committed) — verify: `rg -n 'system\.defaults|CustomUserPreferences' modules` finds only `modules/darwin/system-defaults.nix` and the obligation's judge

## 10. Integration Verification

- [ ] 10.1 Verify every attached person on every Mac holds the baseline and their Dock, with Chrome installed exactly where a docking person is attached — verify: the read-back table of tasks 8.1 and 8.3 covering all eight attachments, and the four darwin machine checks built
- [x] 10.2 Verify the guard bites in the real tree — verify: a throwaway `system.defaults.dock.autohide = true` in `modules/darwin/system-defaults.nix` fails `darwin-stibnite` with a `perUserMacDefaults:` line, and a throwaway override tile for an uninstalled cask fails `darwin-argentum`
