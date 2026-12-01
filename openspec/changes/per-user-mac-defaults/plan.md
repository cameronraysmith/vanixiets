# per-user-mac-defaults Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Write the per-account macOS preferences into every attached person's account on every Mac through home-manager, with typed per-person overrides and Dock lists whose applications each Mac installs, leaving the admin accounts' values byte-identical.

**Architecture:** A home aggregate `mac-defaults` writes the 121 keys with `targets.darwin.defaults`; it contributes itself to the typed option `flake.darwinHomeParts`, which the darwin integration appends; `flake.users.<account>.macDefaults`, declared by the feature, carries each person's Dock list and a `preferences` module typed by home-manager; a darwin base part installs the providers of the attached people's Dock lists; nix-darwin keeps only the system-scope keys; an obligation beside the aspect guards it all.

**Tech Stack:** Nix flake-parts modules (import-tree), nix-darwin `594c680c`, home-manager `54f903fd`, Homebrew, macOS `defaults`.

**Spec:** `openspec/changes/per-user-mac-defaults/{design.md,specs/per-user-mac-preferences/spec.md,specs/per-user-mac-preferences-interface/spec.md}`; tasks in `tasks.md`.

## Global Constraints

- No preference value, type or domain changes for crs58 and cameron; no key moves to `-currentHost`. The one current-host write is a person's per-keyboard modifier mappings (`macDefaults.keyboardModifierMappings`, `NSGlobalDomain."com.apple.keyboard.modifiermapping.<VendorID>-<ProductID>-0"`), which macOS keeps only in that store; crs58's Moonlander entry equals his stored value.
- `AppleMetricUnits` under domain `"-g"` as integer `0`; Finder writes `ShowPathbar`.
- Priorities: baseline `lib.mkDefault` per key; person `lib.mkOverride 900`; attachment `overrides` normal.
- Person data only in `flake.users.<account>.macDefaults`, declared in `modules/home/mac-defaults/person-options.nix`, valued in `modules/home/users/<account>/mac-defaults.nix`; resolved with `flake.lib.accountOf`; `meta` and `aliases-fold.nix` untouched.
- `home-manager-integration` never names a part; it declares `flake.darwinHomeParts : listOf str` and maps `config.flake.darwinHomeParts`.
- Do not edit `modules/home/users/crs58/default.nix` or files other sessions own.
- Every new check has a `testSizes.checks` entry; `git add` new files before evaluating; one commit per task.

## Review Focus

1. A home-manager typed option coercing or rejecting one of the 121 values: task 6's set comparison with a mutant.
2. Equal-priority list concatenation (`persistent-apps`): the two ladder scenarios in task 3.
3. A person docking an application one of their Macs lacks: `base-mac-dock-apps` installs it; obligation clause 4 catches a regression.
4. A person attached to a Mac without `mac-defaults`: obligation clause 2.
5. Brewfile duplicates once Dock providers are added: the de-duplicating `apply` and task 4.3's no-duplicate check.

---

### Task 1: Parent-revision evidence (tasks.md 1)

**Files:** none in the repository; outputs under `/tmp/per-user-mac-defaults/<parent-rev>/`.

- [ ] **Step 1:** Write the extraction as a `nix eval --json` expression over `darwinConfigurations.<host>.config.system.defaults`, mapping scopes to domains as `defaults-write.nix` does (trackpad and magicmouse to two domains each; `dock` minus `expose-group-by-app`), dropping nulls, rendering with `lib.generators.toPlist { escape = true; }`.
- [ ] **Step 2:** Run it for the four Macs. Expected: 121 entries each.
- [ ] **Step 3:** Save `defaults.text`, `requiresPrimaryUser` and `homebrew.casks` names per Mac.
- [ ] **Step 4:** On stibnite, export crs58's 17 domains and the managed keys' types.

### Task 2: Table and person attribute (tasks.md 2)

**Files:** Create `modules/lib/mac-applications.nix`, `modules/home/mac-defaults/person-options.nix`, `modules/home/users/crs58/mac-defaults.nix`.

**Interfaces:**
- Produces: `flake.lib.macApplications : attrsOf { path; provider; }`; `flake.lib.macDockDefaultApps : listOf str` = `helium zen google-chrome linear raindrop skim livepdfviewer calibre zotero claude obsidian bitwarden obs element discord zoom whatsapp slack system-settings`; `flake.lib.dockAppsOf : account -> listOf str`; `flake.users.<a>.macDefaults.{dockApps, preferences}`.

- [ ] **Step 1:** `nix eval .#users.raquel.macDefaults`. Expected: FAIL, missing.
- [ ] **Step 2:** Write the table (28 entries), the default list, and the one null rule: `flake.lib.dockAppsOf = account: let d = config.flake.users.${account}.macDefaults.dockApps; in if d == null then config.flake.lib.macDockDefaultApps else d;`.
- [ ] **Step 3:** Write `person-options.nix`:

```nix
{ config, lib, inputs, ... }:
{
  options.flake.users = lib.mkOption {
    type = lib.types.attrsOf (lib.types.submodule {
      options.macDefaults = {
        dockApps = lib.mkOption {
          type = lib.types.nullOr (lib.types.listOf (lib.types.enum (lib.attrNames config.flake.lib.macApplications)));
          default = null;
          description = "This person's Dock applications, in order; null means flake.lib.macDockDefaultApps (read only through flake.lib.dockAppsOf). Every Mac the person is attached to installs their cask providers.";
        };
        preferences = lib.mkOption {
          type = lib.types.deferredModule;
          default = { };
          description = "This person's values in the option space of home-manager's targets.darwin.defaults; written at mkOverride 900, a defined null leaves the key unwritten.";
        };
      };
    });
  };
}
```

- [ ] **Step 4:** Set crs58's 27 names; rerun step 1. Expected: `null` for raquel; 27 names for crs58.
- [ ] **Step 5:** `brew info --cask --json=v2` per cask on stibnite. Expected: the table's `.app` names.
- [ ] **Step 6:** Commit.

### Task 3: The home aggregate (tasks.md 3)

**Files:** Create the home-module files of `modules/home/mac-defaults/`; move `voiceink-settings.json`.

- [ ] **Step 1:** Write the domain files from the old darwin files, `lib.mkDefault` on each key.
- [ ] **Step 2:** `person.nix`: `account = flake.lib.accountOf config.home.username`; evaluate `flake.users.${account}.macDefaults.preferences` with `lib.evalModules { modules = [ "${inputs.home-manager}/modules/targets/darwin/user-defaults/opts-allhosts.nix" preferences ]; }` (only home-manager's declared options are type-checked; freeform domains such as app domains and `"-g"` are `attrsOf (attrsOf anything)`) and keep freeform keys plus declared options whose `isDefined`; set `targets.darwin.defaults = lib.mkOverride 900 kept`; set `"com.apple.dock".persistent-apps = lib.mkOverride 900 (map (n: flake.lib.macApplications.${n}.path) (flake.lib.dockAppsOf account))`, over `dock.nix`'s `lib.mkDefault` of the default list (equal for people without a list; different priorities, so no concatenation); declare the read-only marker `vanixiets.macDefaults`.
- [ ] **Step 3:** Ladder tests by throwaway evaluation: person `dockApps = [ "zen" "slack" ]` → two tiles; plus an `overrides` list → exactly that list; a person override of all 121 keys → the person's values; `null` → unwritten; a wrong type → evaluation error.
- [ ] **Step 4:** `dock.nix` restart step after `setDarwinDefaults`, comparing the dock plist's store path (`pkgs.writeText "com.apple.dock.plist"` of the non-null Dock attributes) with `$XDG_STATE_HOME/vanixiets/dock-plist`, then `run /usr/bin/killall -q Dock || true` and recording it.
- [ ] **Step 5:** Commit.

### Task 4: Composition and the darwin side (tasks.md 4)

**Files:** Create `modules/home/mac-defaults/home-parts.nix`, `modules/darwin/system-defaults.nix`, `modules/darwin/mac-dock-apps.nix`; modify `modules/system/home-manager-integration.nix`, `modules/darwin/base.nix` (`darwinBaseParts`), `modules/system/package-order.nix`, `modules/checks/structure/aspect-parts.nix`; delete `modules/darwin/system-defaults/*.nix`.

- [ ] **Step 1:** In `modules/system/home-manager-integration.nix`, declare `options.flake.darwinHomeParts = lib.mkOption { type = lib.types.listOf lib.types.str; default = [ ]; description = "Home-manager modules every attached home on a darwin host imports, by flake.modules.homeManager name."; };`; in `modules/home/mac-defaults/home-parts.nix`, `flake.darwinHomeParts = [ "mac-defaults" ];`; in the integration's darwin users map, `imports = person.modules ++ lib.optionals (class == "darwin") (map (n: homeModules.${n}) flakeConfig.flake.darwinHomeParts) ++ attachment.extraImports ++ [ attachment.overrides ];`. Then evaluate a throwaway second contribution (`[ "probe-part" ]` with its module) and confirm both parts reach every darwin home.
- [ ] **Step 2:** System-scope file; delete the nine files and the `multiFile` entry.
- [ ] **Step 3:** `base-mac-dock-apps`: `homebrew.casks = lib.concatMap (a: lib.concatMap (n: let p = flake.lib.macApplications.${n}.provider; in lib.optional (p ? cask) p.cask) (flake.lib.dockAppsOf (flake.lib.accountOf a))) (lib.attrNames config.home-manager-integration.attachments);` — casks only, since `baseMasApps` is a local `let` in `homebrew.nix` and every `mas` provider is already in it. Brewfile `apply` in `package-order.nix`: stable sort by name, then per name keep one entry if all are identical and `throw "homebrew.casks: ${name} declared twice with different options"` otherwise; reword the header's "entries with the same name keep their definition order".
- [ ] **Step 4:** Evaluate: `defaults.text` equal to Task 1; casks gain `google-chrome` on three Macs only; no duplicate names; structure check passes.
- [ ] **Step 5:** Commit.

### Task 5: The obligation (tasks.md 5)

**Files:** Create `modules/home/mac-defaults/obligation.nix`, `modules/checks/per-user-mac-defaults-obligations.nix`; modify `modules/checks/machines.nix`.

**Interfaces:**
- Produces: `flake.lib.perUserMacDefaultsObligations.failures : name -> hostConfig -> [ str ]`.

- [ ] **Step 1:** Write the fixture check with a correct fixture and four mutants (the clause-4 mutant's host built without `base-mac-dock-apps`, docking a table cask it does not otherwise install); run. Expected: FAIL, judge missing.
- [ ] **Step 2:** Implement the four clauses over `system.requiresPrimaryUser`, `home-manager-integration.attachments`, `home-manager.users.<a>` (marker; `targets.darwin.defaults."com.apple.dock".persistent-apps` app tiles), `homebrew.casks` names and `homebrew.masApps` names.
- [ ] **Step 3:** Register in `fleetObligations` and `registeredObligations`; add the size entry.
- [ ] **Step 4:** Build the fixture check and the four darwin machine checks. Expected: pass.
- [ ] **Step 5:** Commit.

### Task 6: Acceptance and documentation (tasks.md 6, 7)

- [ ] **Step 1:** Change-side extraction for the four admin homes; diff with Task 1. Expected: none; the mutant reports its triple.
- [ ] **Step 2:** `just drv-diff` with the allow-list of tasks.md 6.2.
- [ ] **Step 3:** README row and line 109; home README; domain-model tree; stale-path search. Commit.

### Task 7: Deploys and observations (tasks.md 8, 10)

- [ ] **Step 1:** stibnite: deploy, compare stores, no Chrome; alerts read.
- [ ] **Step 2:** Observe A412 on stibnite.
- [ ] **Step 3:** blackphos, argentum, rosegold: deploy, read back, Chrome present; alerts read after each.
- [ ] **Step 4:** Observe A414 at raquel's first login on argentum.
