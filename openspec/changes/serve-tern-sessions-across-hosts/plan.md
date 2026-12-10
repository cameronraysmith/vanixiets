# Tern sessions across hosts Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Part 1 adds a hand-supplied Linux Tern package `stencil-tern`, an install recipe that runs it through a root-owned profile link on NixOS hosts only, per-host Tern records, a viewer home aspect with managed settings, a fleet obligation that no host's package list holds Tern, and a check `tern`; part 2, held, observes where sessions run on pyrite and then adds and enables the session-host module there.

**Architecture:** A `requireFile` package excluded from per-package checks, whose missing archive fails any CI build that takes it; an install app that refuses a Mac and realises the package as root on one NixOS host, setting `/nix/var/nix/profiles/tern`; a data file `flake.lib.tern.hosts`; a home aspect publishing Tern's paths and writing `settings.json` through `managedConfigs`; a fleet obligation judged in every machine check and witnessed on literal data; in part 2 a named NixOS module whose system unit runs the profile link and checks the installed version against the package's.

**Tech Stack:** Nix (flake-parts, import-tree), home-manager, NixOS modules, fleet obligations, `writeShellApplication`, just.

**Spec:** `openspec/changes/serve-tern-sessions-across-hosts/design.md`, `specs/tern-session-hosting-interface/spec.md`, `specs/tern-session-hosting/spec.md`, `specs/world-assumptions/spec.md`, `tasks.md`.

## Global Constraints

- `pname = "stencil-tern"`, version `0.9.44`, `meta.mainProgram = "tern"`; Linux archive `Tern-0.9.44-linux-x86_64.tar.gz` hash `sha256-4cxeL33med8l0cQVXZxkFBKBw6egJwjQ+5zBh8noKEc=`; no darwin derivation; the macOS archive `Tern-0.9.44-macos-arm64.zip` sha256 `40b1f19bcc99c85bcf8cdc8508529ce6e2e1742a10c71405af6dda5944e005b9` kept as `passthru` data.
- The package is `stencil-tern`, not `tern`, because nixpkgs has an unrelated `tern`; no mutant or module may write `pkgs.tern`, which would name that tool.
- Never commit a Tern build id or download address.
- Nothing installs Tern on a Mac; Tern runs only from `/nix/var/nix/profiles/tern` on a NixOS host.
- Option names `vanixiets.tern.{configDir,stateDir,cacheDir,carlyDir,fontSize,plugins}` and `vanixiets.ternRemote.*` are read by other work; announce any rename before making it.
- Part 1 creates no credential and starts no unit; part 2 writes no unit before tasks.md 8.1 to 8.3 are recorded.
- A mutant is caught when the judge's output for it carries that guard's message, for the obligation that obligation's message for that host and list; a check passes only when every mutant is caught and the unmutated cases raise no message.
- Evaluate drvPaths you compare with `nix-stock`, and run builds on a NixOS host through `nix-build-locked`.
- Each new check gets a `testSizes.checks` entry; a new package gets size entries on `x86_64-linux` and `aarch64-darwin`.

## Review Focus

- A future edit interpolates `${pkgs.stencil-tern}` into a unit: in part 2 the module assertion and its mutant catch it; in part 1 nothing does except the `requireFile` build failure on nixbot, which is the intended backstop.
- The obligation forces a derivation the machine check did not force (for instance by reading more than `pname` of a package): Task 4's comparison against a baseline taken after the aspect must show it does not.
- A home with no viewer record, or a standalone home with null `osConfig`, still receives settings: Task 3's check covers both.
- The install app is run for a Mac, or dispatches the unpack to a remote builder: Task 5's test asserts the darwin refusal and `--builders ''` on a command run as root.
- A wrong archive is supplied: Task 5's test asserts the app exits before contacting the host.

---

### Task 1: Pinned package and exclusion (tasks.md 1.1, 2.1-2.3)

**Files:**
- Create: `pkgs/by-name/stencil-tern/package.nix`
- Modify: `modules/checks/packages.nix` (`blacklist`)

**Interfaces:**
- Produces: `packages.x86_64-linux.stencil-tern` with `pname = "stencil-tern"`, `version = "0.9.44"`, `src` the `requireFile`, `$out/bin/tern`, `passthru` holding the macOS archive's name and hash; null elsewhere.

- [ ] **Step 1:** Record the baseline of tasks.md 1.1 into `logs/`.
- [ ] **Step 2:** Run `nix eval --raw .#packages.x86_64-linux.stencil-tern.version`; expected: FAIL, attribute missing.
- [ ] **Step 3:** Write `package.nix`: `requireFile { name; hash; message; }`, unpack with `tar` into `$out`, `autoPatchelfHook` if the binary needs it, null on every other system as `pkgs/by-name/greptimedb-bin` does.
- [ ] **Step 4:** Run the evaluations of tasks.md 2.1; expected: `stencil-tern`, `0.9.44`, the hash, `false` on `aarch64-darwin` and `aarch64-linux`.
- [ ] **Step 5:** Add `stencil-tern` to `blacklist` with the reason comment; run tasks.md 2.2 and 2.3; expected: `false`, both checks pass, `rg` silent.
- [ ] **Step 6:** Route into the chain: `flock /tmp/vanixiets-jj.lock jj squash --from @ --into <chain> --use-destination-message --keep-emptied <paths>`.

### Task 2: Host records (tasks.md 3.1)

**Files:**
- Create: `modules/lib/tern.nix`

**Interfaces:**
- Produces: `flake.lib.tern.hosts : attrsOf { viewer : bool; sessionHost : nullOr { fingerprint : nullOr str; }; }` with pyrite and stibnite only.

- [ ] **Step 1:** Run `nix eval --json .#lib.tern.hosts`; expected: FAIL.
- [ ] **Step 2:** Define the option and the two records.
- [ ] **Step 3:** Run tasks.md 3.1's verification; expected: exactly the two records.
- [ ] **Step 4:** Route into the chain.

### Task 3: Viewer aspect, managed settings and the check `tern` (tasks.md 4.1-4.3)

**Files:**
- Create: the aspect file under `modules/home/` (`flake.modules.homeManager.tern`), `modules/checks/tern.nix`
- Modify: the host-user attachment that routes the aspect to the primary homes

**Interfaces:**
- Consumes: `flake.lib.tern.hosts` (Task 2), `managedConfigs` (`modules/home/modules/managed-configs.nix`), `osConfig ? null`.
- Produces: read-only `vanixiets.tern.configDir`, `stateDir`, `cacheDir`, `carlyDir` (`nullOr str`); `vanixiets.tern.fontSize : int = 15`; `vanixiets.tern.plugins : attrsOf path = { }`; `managedConfigs.tern`; the check `tern`, which Tasks 4 and 5 extend.

- [ ] **Step 1:** Write `checks.x86_64-linux.tern`: evaluate the home module alone (as `modules/checks` does for the zen-browser aspect) with a stub `osConfig` for five cases (viewer with session host, viewer without, `viewer = false`, no record, null `osConfig`); assert the outcomes of tasks.md 4.3; add the mutant declaring `shell` on a viewer without a session host, caught by its rule's message. `testSizes.checks` entry: medium with `measured = false`.
- [ ] **Step 2:** Run `nix build .#checks.x86_64-linux.tern`; expected: FAIL, aspect missing.
- [ ] **Step 3:** Write the aspect: the path options as `readOnly` with per-platform defaults (darwin `~/Library/Application Support/Tern`, `~/Library/Caches/Tern`, `<configDir>/carly`; Linux `${config.xdg.configHome}/tern`, `${config.xdg.stateHome}/tern`, null, null); `managedConfigs.tern` only where the host's record has `viewer = true`, with the settings table, `font_size = cfg.fontSize`, and `shell = "fish"` where the record has a `sessionHost`.
- [ ] **Step 4:** Route the aspect to the primary homes; run tasks.md 4.1 and 4.2 and the check; expected: the values, PASS, mutant caught. Measure the check's evaluation cost and put it, with its conditions, in the commit body.
- [ ] **Step 5:** Route into the chain.

### Task 4: The `ternInNoPackageList` obligation (tasks.md 4.4)

**Files:**
- Modify: `modules/lib/fleet-obligations.nix` or the module defining the judge's `flake.lib` export (register there), `modules/checks/machines.nix` (literal key list), `modules/checks/tern.nix`

**Interfaces:**
- Consumes: nothing of the package but a listed package's `pname`.
- Produces: `fleetObligations.ternInNoPackageList` with `classes = [ "nixos" "darwin" ]`, a judge taking plain host data and returning messages of the form `ternInNoPackageList: <host> <list> holds stencil-tern`.

- [ ] **Step 1:** With Tasks 1-3 in place, record the baseline of tasks.md 4.4: drvPaths and `NIX_SHOW_STATS=1 nix-stock eval` statistics of `nixos-pyrite` and `darwin-stibnite`.
- [ ] **Step 2:** Add to `tern` literal host data for a NixOS and a darwin host and six mutants (one per list per class), each a stub package attribute set with `pname = "stencil-tern"`.
- [ ] **Step 3:** Build the check; expected: FAIL, judge missing.
- [ ] **Step 4:** Write the judge over `environment.systemPackages`, `users.users.<n>.packages` and `home-manager.users.<n>.home.packages`, matching on `pname` only; register it and add its key.
- [ ] **Step 5:** Build the check; expected: PASS with six mutants caught. Re-run Step 1's statistics; expected: no derivation forced that the baseline did not force.
- [ ] **Step 6:** Route into the chain.

### Task 5: Install app and recipe (tasks.md 6.1-6.2)

**Files:**
- Create: `pkgs/by-name/tern-install/package.nix`, `pkgs/by-name/tern-install/tern-install.sh`, `modules/apps/tern-install.nix`
- Modify: `justfiles/host.just`, `modules/checks/packages.nix` (size entries), `modules/checks/tern.nix`, the generated justfile reference

**Interfaces:**
- Consumes: the `stencil-tern` attribute name (Task 1), evaluated at run time.
- Produces: app `tern-install <host> <archive>`; recipe `just host tern-install host archive`; `/nix/var/nix/profiles/tern` on the target NixOS host.

- [ ] **Step 1:** Write a test in the package's `passthru.tests` that runs the script with stub `ssh` and `nix` on PATH: for a darwin host, assert exit non-zero with the NixOS-only message and no other call; with a wrong archive, assert exit non-zero, both hashes on stderr and no `ssh` call; with a matching stub archive, assert the realise command runs as root with `--builders ''`, the profile command sets `/nix/var/nix/profiles/tern`, and the remote script installs a trap removing its temporary directory.
- [ ] **Step 2:** Run it; expected: FAIL.
- [ ] **Step 3:** Write the script and package per tasks.md 6.1, its header stating the stock `nix` on purpose; the recipe is one line running `git+file://$PWD?rev=$(git rev-parse origin/main)#tern-install`.
- [ ] **Step 4:** Add tasks.md 6.2's judgement and mutant to `tern`.
- [ ] **Step 5:** Run the test, `nix build .#checks.x86_64-linux.package-tern-install .#checks.x86_64-linux.justfile-entry-points .#checks.x86_64-linux.tern`; expected: PASS, the new mutant caught.
- [ ] **Step 6:** Route into the chain.

### Task 6: Part 1 integration verification (tasks.md 7.1-7.4)

- [ ] **Step 1:** Re-evaluate the baseline drvPaths and compare per tasks.md 7.1; expected: homes differ only by the aspect, toplevels only by their homes.
- [ ] **Step 2:** Query pyrite's toplevel closure with `rg -i 'tern-0\.9\.44'` per tasks.md 7.2; expected: nothing.
- [ ] **Step 3:** `openspec validate serve-tern-sessions-across-hosts --strict` on a `git archive` export; expected: valid.

### Task 7: Part 2 observations (tasks.md 8.1-8.3), held

- [ ] **Step 1:** Install on pyrite alone; run the server by hand there; record in a log the session shell's `/proc/self/cgroup`, a write into the home and `sudo -v`'s result, cited as A711's evidence.
- [ ] **Step 2:** Record `tern --version`'s exit status and output in a log, cited as A712's evidence.
- [ ] **Step 3:** From stibnite's Tern.app, attach with an unlisted key (expected: refused) and with the listed key (expected: accepted); record both in a log cited as A703's evidence.
- [ ] **Step 4:** Route the evidence into the chain; nothing later in this plan starts until these three are recorded.

### Task 8: Session module and its check (tasks.md 8.4), held

**Files:**
- Create: `modules/nixos/tern-remote.nix`, `modules/checks/tern-remote-closure.nix`

**Interfaces:**
- Consumes: `pkgs.stencil-tern.version` (a context-free string), `flake.lib.mesh.interface.nixos` (`tinc-vanixiets`) and the host's address on it, the result of Task 7.
- Produces: `flake.modules.nixos.tern-remote`; options `vanixiets.ternRemote.enable : bool`, `user : str`, `listenAddress : str` (default the host's address on `tinc-vanixiets`), `port : port = 8376`, `allow : listOf str = [ user ]`, `relay : enum [ "none" ]`, `authorizedKeysFile : str`, `memoryHigh : str`, `memoryMax : str`, `version : str` (default `pkgs.stencil-tern.version`); system unit `tern-remote`.

- [ ] **Step 1:** Write the check: a `nixosSystem` evaluation with the module enabled (`user = "tester"`, `authorizedKeysFile = "/etc/tern/authorized_keys"`); assert a system unit with `User == "tester"`; `ExecStart` starts with `/nix/var/nix/profiles/tern/bin/tern remote serve` and contains `--relay none`, `--user`, `--listen <addr>:8376`; an `ExecStartPre` exists and no `ConditionPathExists`; the memory limits are on the slice Task 7 named, and the sandbox settings present only in the case design D6 allows; the port is under `tinc-vanixiets` only and in no global list; neither `ExecStart` nor `ExecStartPre` carries string context of a derivation whose `pname` is `stencil-tern`, other context being allowed. One mutant interpolates `${pkgs.stencil-tern}` into `ExecStart`, caught when the judge's output for it carries the assertion's message. `testSizes.checks` entry: medium, `measured = false`.
- [ ] **Step 2:** Run `nix build .#checks.x86_64-linux.tern-remote-closure`; expected: FAIL, module missing.
- [ ] **Step 3:** Write the module per design D6 and D7.
- [ ] **Step 4:** Run the check; expected: PASS, mutant caught.
- [ ] **Step 5:** Route into the chain.

### Task 9: Credentials, enablement and the 14 days (tasks.md 8.5-8.8), held

- [ ] **Step 1:** Create the attach key and its rotation entry in one commit; show one refused attach with another key; `nix build .#checks.x86_64-linux.secret-rotation-registry`; expected: PASS.
- [ ] **Step 2:** Import and enable the module on pyrite; after first start read the fingerprint on the console, record it and the host key's rotation entry and class description in one commit, and say whether pyrite's Tern state directory is backed up; build `secret-rotation-registry` and `nixos-pyrite`; expected: PASS.
- [ ] **Step 3:** Deploy pyrite; read every alert since the deploy started; confirm the unit is active and the closure query prints nothing.
- [ ] **Step 4:** Record 14 daily entries in `verify.md`; part 3 may start only if none records a failed unit or a missed attach.
