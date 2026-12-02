## 0. Ordering

- [x] 0.1 Land after `per-user-mac-defaults`. Both changes modify the `host-user-attachment-interface` requirement `One home-manager integration aspect per class`, and both edit `modules/system/home-manager-integration.nix`. Rebase this change's code and its delta onto the sibling's once the sibling lands, and at archive apply this delta after the sibling's. The sibling owns `modules/README.md` §How a named module reaches a configuration (line 109), which it words as "standalone home, plus the integration's class home parts, plus the imports its attachment's fields select, plus extraImports". This change references that sentence and does not edit it. — verify: `openspec validate declarative-zen-browser-profiles --strict` passes after the rebase, and the delta's darwin `imports` form contains `map (n: flake.modules.homeManager.${n}) config.flake.darwinHomeParts`.
- [x] 0.2 Session 80590 is editing `modules/machines/nixos/pyrite/default.nix` and `modules/checks/pyrite-desktop.nix`. Before tasks 2.2, 2.3 and 3.3 (which touch `modules/lib/hosts.nix` and depend on `pyrite-desktop.nix`), rebase onto that work once it is on `trunk()`, or ask its owner. — verify: `jj --ignore-working-copy log -r 'trunk()' -n 20` shows the session's commits as ancestors of this chain before 2.2 starts.

## 1. Ground the vendored surface

- [x] 1.1 Record the vendored option paths the design relies on at the locked revisions, in `plan.md` §Grounding:
  - zen-browser-flake `8fff5095`: `profiles.<n>.{settings,search,containers,containersForce,spaces,spacesForce,keyboardShortcuts,userChrome,path}`, `policies`, `package`, `configPath`, `darwinDefaultsId`;
  - home-manager: the profiles.ini `home.file` key, `"${configPath}/profiles.ini"`.

  — verify: for each path on pyrite's cameron home, `nix eval` its `.declarations` (reached through `nixosConfigurations.pyrite.options.home-manager.users.type.getSubOptions [ ]`) and record the printed files. Every path resolves; otherwise stop and revise the design.
- [x] 1.2 Read pyrite's Zen config root (`ssh pyrite.zt cat ~/.config/zen/profiles.ini`, `ls ~/.config/zen`) and record whether `v390cpau.Default Profile` is the `Default=1` profile. — verify: the fact is recorded in `plan.md`; if pyrite's default is another profile, stop and ask.

## 2. Person and pair data

- [x] 2.0 The person steering's answer on design D12 is recorded: confirmed as proposed on 2026-12-01.
  - Baseline (7): Bitwarden, uBlock Origin, Foxy Calculator, Paperpile, Raindrop.io, Dark Reader, DownThemAll!.
  - crs58's record (5): Refined GitHub, Violentmonkey, Mergify, Hackertab, Bitly.
  - Rabby stays manual.

  — verify: design D12 says "decided", and the interface scenario `The baseline add-ons` lists the seven.
- [x] 2.1 Write `modules/home/zen-browser/person.nix`. It re-declares `options.flake.users` as `attrsOf (submodule { options.zenBrowser = …; })` with the fields of `Person data lives on the person entity`, and an `apply` asserting the add-on id keys and the refused-pref class. — verify:
  - `nix eval .#users.crs58.zenBrowser --json` prints the empty defaults;
  - throwaway trees with an `extensions."not an id"` key, and with `settings."services.sync.username"`, each fail naming `flake.users.crs58.zenBrowser.<field>.<key>`.
- [x] 2.2 Add `zenBrowser` to the attachment in `modules/lib/host-users.nix`. Its `apply`, in the style of `admin`/`uid`, fails when the host's `tags` is null (a phone; test that first, `modules/lib/hosts.nix:79`) or lacks `"workstation"`. Set it for `stibnite.users.crs58` and `pyrite.users.cameron`, and remove `zen-browser` from pyrite's hand-written `extraImports`. — verify:
  - `nix eval --json .#fleet.hosts --apply 'hs: builtins.mapAttrs (_: h: builtins.mapAttrs (_: a: a.zenBrowser) h.users) hs'` shows exactly the two non-null entries;
  - a throwaway `magnetite.users.cameron.zenBrowser.profilePath = "x"` fails naming magnetite's tags, and the same on a phone record fails naming null tags rather than throwing a type error.
- [x] 2.3 Add `"workstation"` to pyrite's `tags` in `modules/lib/hosts.nix`; stibnite already has it. — verify: `nix eval --json` of `flake.lib.inventoryMembers` for every instance and role in `flake.clan.inventory.instances`, at the parent and at the change, is equal. Today no service selects `workstation`; `wifi` selects NixOS laptops, and pyrite is already one.
- [x] 2.4 Write `modules/home/users/crs58/zen-browser.nix` defining `flake.users.crs58.zenBrowser`:
  - extensions: the add-ons 2.0 assigns to crs58, with their slugs;
  - settings: the 2a prefs of the inventory, including `zen.view.compact.enable-at-startup = false`, `zen.tabs.vertical.right-side = true`, `zen.glance.activation-method = "none"`, the workspace-indicator prefs, `browser.ml.enable = true` and the print-to-PDF defaults;
  - search, keyboardShortcuts and userChrome copied from the current module;
  - no spaces yet.

  Do not edit `users/crs58/default.nix`, which another session owns. `git add` before evaluating.
  — verify: `nix eval .#users.crs58.zenBrowser.extensions --json | jq 'keys'` lists the 2.0 crs58 set.
- [x] 2.5 Write `modules/home/zen-browser/lib.test.nix`, which tests `flake.lib.zenBrowserProfile` in-process as `checks.x86_64-linux.eval-zen-browser-lib`, with a size class. Cases:
  - the empty person yields only the baseline;
  - a person value at priority 900 beats the baseline, and a pair override beats the person;
  - declaring engines sets `search.force`;
  - a malformed key fails under `builtins.tryEval`.

  — verify: `nix build .#checks.x86_64-linux.eval-zen-browser-lib` succeeds; changing one expected value makes it fail.
- [x] 2.6 Compact mode is off at startup for crs58 everywhere, with no per-pair override: pyrite changes from on to off. — verify: `nix eval` of `settings."zen.view.compact.enable-at-startup"` prints false for stibnite's crs58 home and for pyrite's cameron home, true for pyrite at the parent revision, and `rg -n 'compact' modules/lib/host-users.nix` finds nothing.

## 3. The aspect, the integration and the guard

- [x] 3.1 Rewrite `modules/home/zen-browser/default.nix`:
  - export `flake.lib.zenBrowserBaseline` (D4, with the 2.0 add-ons and darwin `app.update.auto = false`) and `flake.lib.zenBrowserProfile`;
  - set the baseline at `mkDefault` and the person's mapped values at `mkOverride 900`;
  - on darwin set `package = null` and disable the profiles.ini `home.file` entry;
  - remove every person value and the hard-coded `path`.

  — verify:
  - `nix eval .#darwinConfigurations.stibnite.config.home-manager.users.crs58.programs.zen-browser.finalPackage` prints null;
  - the profiles.ini entry's `enable` prints false;
  - `settings."app.update.auto"` prints false on stibnite and is absent on pyrite;
  - `rg -n 'crs58|cameron|stibnite|pyrite|v390cpau|3vrjsd9j' modules/home/zen-browser` finds nothing.
- [x] 3.2 Declare `options.flake.attachmentFieldParts : attrsOf (functionTo (listOf raw))` (default `{ }`) in `modules/system/home-manager-integration.nix`, and map it generically into each home's `imports`: after the class home parts (`map (n: flake.modules.homeManager.${n}) config.flake.darwinHomeParts` on darwin) and before `extraImports` and `overrides`, naming no feature. In `modules/home/zen-browser/default.nix` contribute `flake.attachmentFieldParts.zenBrowser = v: [ flake.modules.homeManager.zen-browser { programs.zen-browser.profiles.default.path = v.profilePath; } ]`. — verify:
  - `nix eval` of `programs.zen-browser.profiles.default.path` prints each pair's `profilePath`;
  - `programs.zen-browser.enable or false` is false for cameron on magnetite;
  - `rg -n zen modules/system/home-manager-integration.nix` finds nothing;
  - `nix eval --json .#attachmentFieldParts --apply builtins.attrNames` prints `["zenBrowser"]`;
  - a throwaway field `x` with a parts entry reaches only its attachment's home (interface scenario `A new field-selected feature needs no integration edit`).
- [x] 3.3 Diff pyrite's delivered profile against the parent: build the cameron home's `home-files` at the parent and at the change, and `diff` their `user.js`. — verify: the only differences are compact mode true→false and the stibnite prefs that 2.4 adds (list them in the commit message). The `ExtensionSettings` key set gains exactly the baseline add-ons not previously declared. `checks.x86_64-linux.pyrite-zen-desktop` builds.
- [x] 3.4 Add `pkgs/by-name/zen-profile-guard/package.nix`: a `writeShellApplication` with `runtimeInputs = [ coreutils gnugrep ]` implementing the guard, plus `testSizes` entries for `package-zen-profile-guard` on `x86_64-linux` and `aarch64-darwin`. Wire it into the aspect as `home.activation.zenProfileGuard = lib.hm.dag.entryBefore [ "checkLinkTargets" ] …`, on darwin only. — verify: `nix build .#packages.aarch64-darwin.zen-profile-guard .#packages.x86_64-linux.zen-profile-guard`; `nix eval` shows the activation entry on stibnite's home and its absence on pyrite's.
- [x] 3.5 Add `checks.x86_64-linux.zen-profile-guard` with three fixture roots (matching, mismatching, absent installs.ini) and their expected exit codes, plus a size class. — verify: it builds; inverting the mismatching case's expectation makes it fail.
- [x] 3.6 Run the guard by hand against stibnite's real config root, with `3vrjsd9j.Default (release)` and then with `wrong`. It only reads. — verify: exit 0, then exit 1 printing both install defaults; record both outputs in `plan.md`.

## 4. Workspaces, tested on a copy

- [x] 4.1 Copy stibnite's `zen-sessions.jsonlz4` to a temporary directory, with Zen closed. Run the vendored session-store writer from a fixture home that declares crs58's four braced workspaces, with the profile path pointing at the copy, then decode the result. — verify: 5 spaces, 275 tabs, 173 pinned, 12 essentials, 19 folders. If there are 6 spaces, record that A543 holds and keep `main` undeclared.
- [x] 4.2 Run the same writer with `main` also declared. — verify: record the space count in `plan.md`. Declare `main` in 4.3 only if the count is 5.
- [x] 4.3 Add the workspaces 4.1 and 4.2 allow to `modules/home/users/crs58/zen-browser.nix`. — verify: `nix eval .#users.crs58.zenBrowser.spaces --json | jq 'keys'` lists exactly the allowed names.
  Decided on 2026-12-01: workspaces stay undeclared. 4.1 shows that declaring a workspace resets its stored theme and re-sorts the session's tabs (`plan.md` §Grounding results), so no workspace is declared.

## 5. The obligation

- [x] 5.1 Write `flake.lib.zenBrowserObligations.failures` in `modules/home/zen-browser/obligations.nix` (the `darwin/resolver-reload.nix:77-90` shape) with the seven clauses of `The browser obligation`. A baseline pref whose winning definition comes from the pair's `overrides` passes. Register it as `fleetObligations.zenBrowserObligations` and add the key to `registeredObligations` in `modules/checks/machines.nix`. — verify: `nix build .#checks.aarch64-darwin.darwin-stibnite .#checks.x86_64-linux.nixos-pyrite`.
- [x] 5.2 Add `checks.x86_64-linux.zen-browser-obligations` with `flake.lib.mkJudgeCheck`: a clean fixture, a pair-override fixture that must pass, one mutant per clause, the expected failure counts, and a size class. — verify: it builds; dropping a mutant's expected count makes it fail.

## 6. Documentation

- [x] 6.1 Add a section on the browser to `modules/home/README.md`:
  - the baseline in the aspect, and person data declared by the feature at `flake.users.<account>.zenBrowser` and written in `users/<account>/zen-browser.nix`;
  - the opt-in through the attachment field, workstations only, selected through `flake.attachmentFieldParts`;
  - darwin keeps the cask and Zen's own profiles.ini;
  - what stays manual.

  In `modules/README.md` §Accounts and workers on a host, add the field and `flake.attachmentFieldParts`. Do not edit §How a named module reaches a configuration: the `per-user-mac-defaults` wording at line 109 already covers "the imports its attachment's fields select".
  — verify: `rg -n 'zenBrowser' modules/README.md modules/home/README.md` finds both; `checks.<system>.package-vanixiets-docs` builds.

## 7. Deploy and adopt

- [x] 7.1 Run `just drv-diff <parent> <tip>` with a delta file declaring pyrite's cameron home, stibnite's crs58 home, the new checks and package, and the docs package. — verify: exit 0, and no NixOS or darwin system closure differs except through those homes.
- [x] 7.2 Deploy pyrite with `just host update-ask pyrite`, with Zen closed. — verify:
  - `about:policies` lists `DisableTelemetry`, `DisableAppUpdate` and the baseline `ExtensionSettings`;
  - `about:config` shows `zen.view.compact.enable-at-startup = false` and `zen.tabs.vertical.right-side = true`;
  - Zen does not start in compact mode;
  - every ntfy and fleet-alert post since the deploy started is read from the alerting logs and recorded with its cause.
  - 2026-12-01: pyrite is activated from main `e466987f` at generation 143, a switch only, from generation 142, which had been built from a working copy; no units failed; `user.js` keeps `zen.view.compact.enable-at-startup` false.
- [x] 7.3 Take stibnite's pre-adoption backup by hand, with Zen closed: the profile and config-root files listed in design Migration step 2, into `~/Library/Application Support/zen/adoption-backup-<date>/`. — verify: `ls -la` of the backup shows every listed file with the source's size.
  - 2026-12-01: backup in `~/Library/Application Support/zen/adoption-backup-20261201/`: the whole 7.7 GB profile copied with `ditto` plus `profiles.ini` and `installs.ini`; `diff -rq` against the source reports no differences.
- [x] 7.4 Deploy stibnite with `just host darwin stibnite`, with Zen closed. — verify:
  - the activation log shows the guard passing;
  - `chrome/userChrome.css.before-home-manager` exists;
  - `defaults read app.zen-browser.zen EnterprisePoliciesEnabled` prints 1;
  - after opening Zen: `about:policies` is active (records A541); `about:config` shows `app.update.auto = false`; `about:support` names `3vrjsd9j.Default (release)`;
  - 5 workspaces; Refined GitHub still disabled (records the A545 half); pinned and essential counts match the inventory;
  - every alert or notice since the deploy started is read and recorded with its cause.
  - 2026-12-01: stibnite deployed at generation 267; the guard ran before checkLinkTargets and passed; `user.js` holds 48 prefs including compact mode off; `chrome/userChrome.css.before-home-manager` exists; `EnterprisePoliciesEnabled` is 1; the person steering confirmed in Zen on stibnite every in-browser check listed above: `about:policies` is active, `app.update.auto` is false, `about:support` names `3vrjsd9j.Default (release)`, the workspace, pinned and essential counts are as before, and Refined GitHub is still disabled. Alert readback for 2026-12-01 20:45Z to 2026-12-02 00:17Z: nothing was posted to ntfy `fleet-alerts`, `fleet-deploy` or `fleet-acceptance`; the evaluator heartbeat ran every minute (213 heartbeats, no gap over 90 s); and none of the darwin rule inputs (LaunchdJobFailed, LaunchdJobNotRunning, LaunchdJobRestartLoop, HostProbeStale, LocalExporterDown, NixDaemonWorkerStuck) went true for stibnite, argentum or rosegold.
- [x] 7.5 If 7.4 shows `about:policies` inactive, record A541 as violated. Drop the obligation's darwin policy clause, keep `app.update.auto = false`, and note in `modules/home/README.md` that the baseline add-ons are installed by hand on darwin. — verify: the obligation check and the machine checks still build.
  - 2026-12-01: not needed; `about:policies` is active on stibnite, so A541 holds.
- [x] 7.6 **Manual, with the person steering present; no automation and no agent deletes anything.** After 7.3's backup exists, review each unused stibnite profile under `~/Library/Application Support/zen/` for deletion. The data below was read on 2026-12-01; re-read it at the session with `du -sh` and `stat -f %Sm <dir>/prefs.js`:

  | path | profiles.ini name | size | prefs.js last modified | notes |
  |---|---|---|---|---|
  | `Profiles/wqult0xo.Default (twilight)` | Default (twilight) | 132 MiB | 2025-09-22 15:31 | default of the twilight install `9EBD2AC824310766` in installs.ini |
  | `Profiles/ukojmo6p.Default (release)-1` | Initial | 61 MiB | 2025-09-25 13:43 | |
  | `Profiles/3n09jp0f.Cameron` | Cameron | 558 MiB | 2025-09-25 13:45 | |
  | `Profiles/3vrjsd9j.Default (zenbrowser-backup)` | not listed | 679 MiB | 2025-09-25 13:13 | [INFERENCE from its name and date: a backup Zen made of the primary during a 2025-09 migration; contents not read] |

  Not on the list: `Profiles/xakc6jwb.default` (4 KiB, empty, `Default=1` in profiles.ini) and the primary `Profiles/3vrjsd9j.Default (release)`. The person steering deletes each approved directory by hand, with Zen closed; profiles.ini entries are removed through Zen's profile manager (`about:profiles`), not by editing the file.
  — verify: the person steering's decision for each row is recorded in `plan.md` before anything is removed, and `ls Profiles/` afterwards matches those decisions.
  - 2026-12-01: the person steering approved removing all four rows together. They and the empty `xakc6jwb.default` were archived to `~/Library/Application Support/zen-unused-profiles-20261201.tar.zst` (648 MB) and then removed; `Profiles/` now holds only `3vrjsd9j.Default (release)`, and `profiles.ini` lists only that profile. The decision is recorded in `plan.md`.
- [x] 7.7 Deploy the five further darwin pairs only after 7.4 shows `about:policies` active on stibnite: argentum's christophersmith (`aqmuri6r.Default (release)`), cameron (`iflrkznj.Default (release)`) and raquel (`uhlvva1j.Default (release)`), rosegold's cameron (`4b0q10wb.Default (release)`) and janettesmith (`l94ijiyf.Default (release)`), each profile path read from that account's own `installs.ini`. Each deploys with Zen closed for that account. blackphos's accounts (profile names unknown) are not opted in. — verify: before each deploy, the guard run read-only as that account against its config root with its profile path exits 0; after it, the activation log shows the guard passing and the 7.4 browser checks hold for that account.
  - 2026-12-01: argentum (cameron, raquel, christophersmith) and rosegold (cameron, janettesmith) deployed; each account has `user.js` in its declared profile and `EnterprisePoliciesEnabled` = 1; the read-only guard exited 0 against each of the five accounts' real config roots before deploy. Alert readback for 2026-12-01 20:45Z to 2026-12-02 00:17Z: nothing was posted to ntfy `fleet-alerts`, `fleet-deploy` or `fleet-acceptance`; the evaluator heartbeat ran every minute (213 heartbeats, no gap over 90 s); and none of the darwin rule inputs (LaunchdJobFailed, LaunchdJobNotRunning, LaunchdJobRestartLoop, HostProbeStale, LocalExporterDown, NixDaemonWorkerStuck) went true for stibnite, argentum or rosegold. blackphos's accounts are not opted in: blackphos is out of service for the foreseeable future; its configuration stays, and it is deployed when it returns.
  - 2026-12-01: the person steering confirmed the per-account in-browser checks for cameron, raquel and christophersmith on argentum and for cameron and janettesmith on rosegold.

## 8. Close-out

- [x] 8.1 List the one-shot branches this change introduced: the guard's "installs.ini absent" warning (kept: it serves future darwin adopters) and the `main` workspace gate from 4.2. Remove the gate's note if `main` was declared. — verify: `rg -n 'main' modules/home/users/crs58/zen-browser.nix` agrees with the 4.2 record.
- [x] 8.2 The stibnite adoption backup is removed only by the person steering, after they confirm the adopted profile is complete. — verify: their confirmation is recorded in `plan.md`; no task runs `rm` on it.
  - 2026-12-01: the person steering confirmed the adopted profile and approved removing `adoption-backup-20261201`; it is removed. The confirmation is recorded in `plan.md`.

## 9. Integration Verification

- [x] 9.1 Verify one person's choices land in both of their homes, layered correctly: `nix eval --json` the `profiles.default.settings` of stibnite's crs58 home and pyrite's cameron home, and diff them. — verify: equal except darwin's `app.update.auto`; both contain every baseline pref, with the person's value where the person declared one.
- [x] 9.2 Verify opt-in is one entry and is limited to workstations. In a throwaway tree, add `rosegold.users.janettesmith.zenBrowser.profilePath = "test.default"` (rosegold carries `workstation`). — verify: `just drv-diff` shows only rosegold's janettesmith home differing, and the guard is wired there. The same entry on magnetite fails evaluation.
  Accepted evidence: a drvPath comparison in place of `just drv-diff`. With the throwaway entry, only rosegold's system and janettesmith's home drvPaths changed, and the same entry on magnetite was refused at evaluation.
- [x] 9.3 Verify servers take no browser: read `programs.zen-browser.enable or false` for cameron's home on magnetite, galena and cinnabar. — verify: false on all three.
