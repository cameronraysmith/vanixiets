# declarative-zen-browser-profiles Implementation Plan

> **For agentic workers:** Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Every person with a Zen opt-in on a workstation gets the fleet baseline plus their own choices in their existing or new profile. stibnite's hand-made profile is adopted in place without losing browsing state.

**Architecture:**
- The aspect `homeManager.zen-browser` sets the vendored zen-browser home-manager module's options: a `mkDefault` baseline, plus the person's typed record `flake.users.<account>.zenBrowser` at `mkOverride 900`. The aspect declares that record from its own directory.
- `home-manager-integration` imports the aspect for each host-user attachment with `zenBrowser.profilePath`. That field is allowed only on hosts tagged `workstation`.
- On darwin the Homebrew cask, profiles.ini and installs.ini stay Zen's, and a guard package refuses a profile path Zen does not open.
- A fleet obligation pins the baseline and the platform handling.

**Tech Stack:** Nix flake-parts (import-tree), home-manager `mkFirefoxModule`, zen-browser-flake `8fff5095` (`homeModules.beta`), nix-darwin `targets.darwin.defaults`, `writeShellApplication`.

**Spec:** `openspec/changes/declarative-zen-browser-profiles/{design.md,specs/*/spec.md}`; tasks in `tasks.md`.

## Global Constraints

- Land after `per-user-mac-defaults` and rebase onto its `home-manager-integration` and `modules/README.md` text (tasks.md 0.1).
- Priorities: baseline `lib.mkDefault` key by key; person `lib.mkOverride 900`; pair `overrides` plain.
- No secret, sync, identity or credential pref anywhere: the `apply` on `zenBrowser` refuses them.
- No automation or agent deletes a profile, a profile file or the backup (tasks.md 7.6, 8.2).
- Do not edit `modules/home/users/crs58/default.nix` or `secrets/home-manager/users/crs58/secrets.yaml` (another session), nor graphs, planning, pins, bun files, the devshell module, `modules/apps/planning`, `pkgs/by-name/{realize-pin,likec4,planning-diagrams}` or `justfiles/planning.just`.
- Every new check carries a `testSizes.checks` entry beside its definition. New files are `git add`ed before evaluating.
- One commit per task group, each accepted on its own evaluation. Commits are made with the eval `commit` namespace, path-scoped.

## Grounding

Read at the locked revisions; the implementer re-reads before relying on any of these.
- zen-browser-flake `8fff5095` `hm-module/`:
  - `default.nix` imports `mkFirefoxModule` with `platforms.darwin.defaultsId = "app.zen-browser.zen"`, darwin `configPath = "${homeDirectory}/Library/Application Support/Zen"`, linux `"${xdg.configHome}/zen"`;
  - `package.nix` sets `package = mkDefault …` and `policies.{DisableAppUpdate,DisableTelemetry} = mkDefault true`, with `darwin.packageMode` defaulting to `"signed"`;
  - `session/spaces.nix:110` writes `uuid = "{${id}}"`;
  - `activation.nix` skips lock-requiring fragments while `.parentlock` is held (`lsof`).
- home-manager `mkFirefoxModule.nix`:
  - `:266` `package : nullOr package`;
  - `:1168-1174` `targets.darwin.defaults.${darwinDefaultsId} = { EnterprisePoliciesEnabled = true; } // policies`;
  - `:1181` the `home.file."${configPath}/profiles.ini"` key;
  - `:1209` `user.js`;
  - `:1224` `containers.json` (only when containers are declared);
  - `:1229` `search.json.mozlz4` (only when search is enabled).
- Repository:
  - `modules/lib/host-users.nix:38-70` `apply` assertions on host facts;
  - `:119` re-declares `options.flake.fleet.hosts`;
  - `modules/system/home-manager-integration.nix:67-68` composes `imports`;
  - `modules/darwin/resolver-reload.nix:77-90` obligation shape;
  - `modules/checks/machines.nix:38` `registeredObligations`;
  - `modules/lib/judge-check.nix` `mkJudgeCheck`;
  - `modules/home/users/lib.test.nix` in-process test pattern;
  - `modules/lib/hosts.nix` tags (stibnite already `workstation`, pyrite not).
- stibnite facts (inventory, 2026-12-01):
  - primary profile `Profiles/3vrjsd9j.Default (release)`, named by installs.ini installs `278CDD2020B02885` and `6ED35B3CA1B5D3AF`;
  - cask `zen` 1.25b, `auto_updates`;
  - workspace ids `{f8df4ef3-…}` blank, `0108b344-…` main (no braces), `{30bb03ad-…}` data, `{2a70dd32-…}` web, `{2c6f2134-…}` fin.

The guard is first-party, so no vendored consumer's argument list applies. The session writer in task 4 is vendored. Its probe runs the flake's own activation fragment, built from a fixture home, not a hand-written jq command.

## Review Focus

1. A pair override of a baseline key flagged as drift: pinned by the obligation's pair-override fixture (task 5).
2. A person value silently losing to the baseline, or beating a pair override: pinned by the three-layer test case (task 2.5).
3. An adoption writing into the wrong directory on a Mac: the guard and its fixture check (task 3), and the hand run against the real root (3.6).
4. A duplicate `main` workspace: the copy test (task 4) gates declaring it.
5. pyrite's compact mode staying on: the explicit eval in 2.6 and the observation in 7.2.

---

### Task 0: Ordering (tasks.md 0.1–0.2)

- [ ] **Step 1:** Confirm `per-user-mac-defaults` has landed on `trunk()`: `jj --ignore-working-copy log -r 'trunk()' -n 20`. If it has not, stop and ask Main.
- [ ] **Step 2:** Rebase this change's chain onto trunk, then rerun `openspec validate declarative-zen-browser-profiles --strict`.
- [ ] **Step 3 (0.2):** Confirm that session 80590's edits to `modules/machines/nixos/pyrite/default.nix` and `modules/checks/pyrite-desktop.nix` are on `trunk()` and in this chain's ancestry before Task 2 touches `modules/lib/hosts.nix` or Task 3 builds `pyrite-zen-desktop`. If they are not, ask that session's owner through Main; do not edit those files.

### Task 1: Ground the vendored surface (tasks.md 1.1–1.2)

**Files:** none; findings appended to this plan under "Grounding results".

- [ ] **Step 1:** `nix eval --json .#nixosConfigurations.pyrite.options.home-manager.users.type --apply 't: map (p: (lib.attrByPath p null (t.getSubOptions []).programs.zen-browser).declarations or null) [ ["profiles"] ["policies"] ["package"] ["configPath"] ["darwinDefaultsId"] ]'` (written as an `--impure --expr` with `lib` bound). Record the files.
- [ ] **Step 2:** `ssh pyrite.zt 'cat ~/.config/zen/profiles.ini; ls ~/.config/zen'`. Record whether `v390cpau.Default Profile` has `Default=1`.
- [ ] **Step 3:** No commit (no repository change).

### Task 2: Person and pair data (tasks.md 2.0–2.6)

**Files:**
- Create: `modules/home/zen-browser/person.nix`, `modules/home/zen-browser/lib.test.nix`, `modules/home/users/crs58/zen-browser.nix`.
- Modify: `modules/lib/host-users.nix`, `modules/lib/hosts.nix`.

- [x] **Step 1 (2.0):** Baseline add-ons confirmed (2026-12-01): Bitwarden, uBlock Origin, Foxy Calculator, Paperpile, Raindrop.io, Dark Reader, DownThemAll!. crs58's record: Refined GitHub, Violentmonkey, Mergify, Hackertab, Bitly. Rabby stays manual.
- [ ] **Step 2 (2.1):** In `person.nix`:
  ```nix
  { lib, ... }:
  let
    amoId = "\\{[0-9a-fA-F-]{36}\\}|[A-Za-z0-9._+-]+@[A-Za-z0-9.-]+";
    refused = n: lib.hasPrefix "services.sync." n || lib.hasPrefix "identity." n
      || (lib.hasPrefix "signon." n && n != "signon.rememberSignons")
      || lib.any (w: lib.hasInfix w (lib.toLower n)) [ "token" "password" "secret" ];
    zenBrowser = lib.types.submodule { options = { /* fields per the interface spec */ }; };
  in
  {
    options.flake.users = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule ({ name, ... }: {
        options.zenBrowser = lib.mkOption {
          type = zenBrowser; default = { };
          apply = v:
            let
              badIds = lib.filter (k: builtins.match amoId k == null) (lib.attrNames v.extensions);
              badPrefs = lib.filter refused (lib.attrNames v.settings);
            in
            assert lib.assertMsg (badIds == [ ]) "flake.users.${name}.zenBrowser.extensions.${lib.head badIds}: not an AMO add-on id";
            assert lib.assertMsg (badPrefs == [ ]) "flake.users.${name}.zenBrowser.settings.${lib.head badPrefs}: identity, sync or credential prefs are refused";
            v;
        };
      }));
    };
  }
  ```
  Run `git add`, then `nix eval .#users.crs58.zenBrowser --json`. Expected: the empty record.
- [ ] **Step 3:** Run the two throwaway mutants from tasks.md 2.1. Expected: each fails with its message.
- [ ] **Step 4 (2.2):** In `host-users.nix`'s `attachmentModule`, add:
  ```nix
  zenBrowser = lib.mkOption {
    type = types.nullOr (types.submodule { options.profilePath = lib.mkOption { type = types.strMatching "[^/]+"; }; });
    default = null;
    apply = v:
      assert lib.assertMsg (v == null || (host.tags != null && lib.elem "workstation" host.tags))
        "${at}.zenBrowser: set on a host whose tags (${builtins.toJSON host.tags}) are null or lack \"workstation\"";
      v;
    description = "The Zen profile directory this pair adopts or creates; non-null selects the parts flake.attachmentFieldParts.zenBrowser names.";
  };
  ```
  Then set `stibnite.users.crs58.zenBrowser.profilePath = "3vrjsd9j.Default (release)";` and `pyrite.users.cameron.zenBrowser.profilePath = "v390cpau.Default Profile";`, and delete `zen-browser` from pyrite's `extraImports`.
- [ ] **Step 5 (2.3):** Add `"workstation"` to pyrite's tags. Compare `inventoryMembers` before and after for every instance and role: `nix eval --json` with an `--apply` mapping instances to roles to `flake.lib.inventoryMembers`, at the parent and at the working copy, then `diff`. Expected: no difference.
- [ ] **Step 6 (2.4):** Write `users/crs58/zen-browser.nix` with `flake.users.crs58.zenBrowser = { extensions = { … }; settings = { … }; search = { … }; keyboardShortcuts = [ … ]; userChrome = '' … ''; };`, copying values from the current module and the inventory's §2a. Include `"zen.view.compact.enable-at-startup" = false;`.
- [ ] **Step 7 (2.5):** Write `lib.test.nix` after `home/users/lib.test.nix`: it evaluates `flake.lib.zenBrowserProfile` on fixtures, folds the three layers with `lib.evalModules` over a minimal `settings` option, and asserts the four cases. Add `testSizes.checks.eval-zen-browser-lib.class = "small";`. Build it.
- [ ] **Step 8 (2.6):** Eval compact mode on both homes and on pyrite at the parent (tasks.md 2.6).
- [ ] **Step 9:** Commit with the subject `feat(zen-browser): add person and pair data for Zen profiles`.

### Task 3: Aspect, integration, guard (tasks.md 3.1–3.6)

**Files:**
- Modify: `modules/home/zen-browser/default.nix`, `modules/system/home-manager-integration.nix`.
- Create: `pkgs/by-name/zen-profile-guard/{package.nix,zen-profile-guard.sh}`, `modules/checks/zen-profile-guard.nix`.

- [ ] **Step 1 (3.1):** In `default.nix`, define `flake.lib.zenBrowserBaseline = { settings = …; darwinSettings = { "app.update.auto" = false; }; policies = { DisableTelemetry = true; DisableAppUpdate = true; }; extensions = { <id> = "<slug>"; … }; };` and `flake.lib.zenBrowserProfile = person: { settings, search?, containers?, spaces?, keyboardShortcuts, userChrome, extensionSettings }`. In the home module:
  ```nix
  programs.zen-browser = {
    enable = true;
    package = lib.mkIf isDarwin null;
    policies = lib.mapAttrs (_: lib.mkDefault) baseline.policies // {
      ExtensionSettings = lib.mapAttrs (_: lib.mkDefault) (installed baseline.extensions)
        // lib.mapAttrs (_: lib.mkOverride 900) profile.extensionSettings;
    };
    profiles.default = lib.mkMerge [
      { settings = lib.mapAttrs (_: lib.mkDefault) (baseline.settings // lib.optionalAttrs isDarwin baseline.darwinSettings); }
      (lib.mapAttrsRecursive (_: lib.mkOverride 900) profile.profileOptions) # one mkOverride per leaf the person sets
    ];
  };
  home.file."${config.programs.zen-browser.configPath}/profiles.ini".enable = lib.mkIf isDarwin (lib.mkForce false);
  ```
  `profile` is `flake.lib.zenBrowserProfile flake.users.${flake.lib.accountOf config.home.username}.zenBrowser`. Apply priorities per leaf, not to whole submodules, so that `search.engines` keys merge.
- [ ] **Step 2:** Run the three evals of tasks.md 3.1 and the `rg`.
- [ ] **Step 3 (3.2):** In `system/home-manager-integration.nix`, declare `options.flake.attachmentFieldParts = lib.mkOption { type = lib.types.attrsOf (lib.types.functionTo (lib.types.listOf lib.types.raw)); default = { }; };`. In the integration's `users = lib.mapAttrs`, set `imports = flakeConfig.flake.users.${account}.modules ++ classParts ++ fieldParts attachment ++ attachment.extraImports ++ [ attachment.overrides ];`, where `classParts` is the sibling's `map (n: flakeConfig.flake.modules.homeManager.${n}) flakeConfig.flake.darwinHomeParts` on darwin and `[ ]` on NixOS, and `fieldParts = a: lib.concatLists (lib.mapAttrsToList (field: parts: lib.optionals (a.${field} != null) (parts a.${field})) flakeConfig.flake.attachmentFieldParts);`. In `modules/home/zen-browser/default.nix`, add `flake.attachmentFieldParts.zenBrowser = v: [ config.flake.modules.homeManager.zen-browser { programs.zen-browser.profiles.default.path = v.profilePath; } ];`. Run the evals of tasks.md 3.2, including the throwaway field `x`.
- [ ] **Step 4 (3.3):** `nix build --no-link --print-out-paths` of pyrite's cameron `home-files` at the parent (`git+file://$PWD?rev=<parent>`) and the working copy; `diff` the two `user.js` files. Expected: compact true→false, plus the listed stibnite prefs. Build `checks.x86_64-linux.pyrite-zen-desktop`.
- [ ] **Step 5 (3.4):** In `zen-profile-guard.sh`:
  ```bash
  root=$1 path=$2 ini="$root/installs.ini"
  if [[ ! -e $ini ]]; then echo "zen-profile-guard: $ini absent; launch Zen once, then record its profile" >&2; exit 0; fi
  if grep -Fxq "Default=Profiles/$path" "$ini"; then exit 0; fi
  echo "zen-profile-guard: no install in $ini opens Profiles/$path; it names:" >&2
  grep '^Default=' "$ini" >&2 || true
  exit 1
  ```
  `package.nix` is `writeShellApplication { name = "zen-profile-guard"; runtimeInputs = [ coreutils gnugrep ]; text = builtins.readFile ./zen-profile-guard.sh; }`. Add `testSizes.checks.package-zen-profile-guard` for `x86_64-linux` and `aarch64-darwin`. Wire `home.activation.zenProfileGuard = lib.hm.dag.entryBefore [ "checkLinkTargets" ] ''${lib.getExe pkgs.zen-profile-guard} ${lib.escapeShellArg cfg.configPath} ${lib.escapeShellArg cfg.profiles.default.path}'';` on darwin.
- [ ] **Step 6 (3.5):** `modules/checks/zen-profile-guard.nix` defines `checks.x86_64-linux.zen-profile-guard`: a `runCommand` that writes three roots and asserts exit codes 0, 1 and 0, plus the size entry. Build it, then invert one expectation and confirm it fails.
- [ ] **Step 7 (3.6):** `nix run .#zen-profile-guard -- "$HOME/Library/Application Support/zen" "3vrjsd9j.Default (release)"; echo $?` and the same with `wrong`. Record both outputs here.
- [ ] **Step 8:** Commit with the subject `feat(zen-browser): split the Zen aspect into a baseline and a person layer`.

### Task 4: Workspaces on a copy (tasks.md 4.1–4.3)

- [ ] **Step 1:** With Zen closed, `cp "<profile>/zen-sessions.jsonlz4" /tmp/zen-copy/`.
- [ ] **Step 2:** Evaluate a fixture home importing the aspect, with `programs.zen-browser.configPath = "/tmp/zen-copy-root"`, `profiles.default.path = "p"` (the copy placed at `/tmp/zen-copy-root/p/`), and spaces declared. Build its activation script and run only the `zen-browser-default` entry's text against the copy.
- [ ] **Step 3:** Decode with the same `lz4` Python one-off used for the inventory, and count spaces, tabs, pinned, essentials and folders. Record the counts.
- [ ] **Step 4:** Repeat with `main` declared and record the count. Then add the allowed spaces to crs58's file.
- [ ] **Step 5:** Commit with the subject `feat(crs58): declare the Zen workspaces`.

### Task 5: Obligation (tasks.md 5.1–5.2)

**Files:** create `modules/home/zen-browser/obligations.nix` and `modules/checks/zen-browser-obligations.nix`; modify `modules/checks/machines.nix`.

- [ ] **Step 1:** `flake.lib.zenBrowserObligations.failures = name: hostConfig: …`. It iterates `config.flake.fleet.hosts.${name}.users` with non-null `zenBrowser`, reads `hostConfig.home-manager.users.<account>`, and evaluates the seven clauses. For the pref clause, read the winning definitions of each baseline key through the home's `options` (`definitionsWithLocations` at the highest priority). A definition passes when it comes from either of two files:
  - `modules/home/zen-browser/default.nix`, which defines both the baseline (priority 1000, value must equal the baseline) and the person layer (priority 900, value must equal the person's record);
  - `modules/lib/host-users.nix`, where the pair's `overrides` are written (any value).
- [ ] **Step 2:** `fleetObligations.zenBrowserObligations = { classes = [ "nixos" "darwin" ]; inherit (config.flake.lib.zenBrowserObligations) failures; };`, and add `"zenBrowserObligations"` to `registeredObligations`.
- [ ] **Step 3:** Build `checks.aarch64-darwin.darwin-stibnite` and `checks.x86_64-linux.nixos-pyrite`.
- [ ] **Step 4:** In `zen-browser-obligations.nix`, call `flake.lib.mkJudgeCheck` with these cases: `clean` (0), `pairOverride` (0), one mutant per clause (1 each). Add the size entry. Build, then drop one expected count and confirm it fails.
- [ ] **Step 5:** Commit with the subject `feat(zen-browser): judge the Zen baseline in the machine checks`.

### Task 6: Documentation (tasks.md 6.1)

- [ ] **Step 1:** Edit `modules/home/README.md` and `modules/README.md` §Accounts and workers on a host as tasks.md 6.1 states. Leave §How a named module reaches a configuration as the sibling worded it.
- [ ] **Step 2:** Build `checks.x86_64-linux.package-vanixiets-docs`.
- [ ] **Step 3:** Commit with the subject `docs(zen-browser): document Zen profiles and the opt-in`.

### Task 7: Deploy and adopt (tasks.md 7.1–7.6)

- [ ] **Step 1:** Write the `drv-delta.txt`, then run `just drv-diff <parent> <tip> openspec/changes/declarative-zen-browser-profiles/drv-delta.txt`. Expected: exit 0.
- [ ] **Step 2:** Main or the person steering deploys pyrite (`just host update-ask pyrite`). Record the observations of tasks.md 7.2 and the alert log read.
- [ ] **Step 3:** The person steering takes the stibnite backup by hand (7.3). The agent may print the exact `cp` lines but does not run them without the person's go-ahead.
- [ ] **Step 4:** Deploy stibnite (`just host darwin stibnite`) with Zen closed, then record the observations of 7.4. If policies are inactive, do 7.5.
- [ ] **Step 5:** The deletion review session (7.6): print the table with fresh `du -sh` and `stat` values. The person steering decides row by row and deletes by hand. Record the decisions here.

### Task 8: Close-out and integration (tasks.md 8, 9)

- [ ] **Step 1:** Resolve the `main` gate note per the task 4 record.
- [ ] **Step 2:** Run tasks.md 9.1–9.3 and record the results.
- [ ] **Step 3:** Leave the adoption backup for the person steering; record their confirmation when given.
