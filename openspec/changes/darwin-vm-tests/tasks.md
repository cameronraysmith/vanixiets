## 1. Evidence and measurements before any code

- [x] 1.1 Re-read the Tart lines A568–A574 and A580 cite at the 2.42.0 tag the app runs (the pin packages 2.37.0, read first), and the guest-agent lines A582 cites at the revision to be recorded — verify: each cited line is found at the tag or revision, or its assumption in `specs/world-assumptions/spec.md` is restated with the tag's lines before any later task
- [x] 1.2 ~~Copy the source image to the fleet's registry~~ — dropped: the bake pulls Cirrus's image by its pinned digest (design D3)
- [x] 1.3 Announce, then on stibnite clone Cirrus's image at the digest with the app's Tart 2.42.0, refusing first if `tart list` shows a running macOS guest — verify: notice sent first (expected 20–60 min for 24 GB, the base every later task needs); `/usr/bin/ssh admin@$(tart ip …)` answers; `csrutil status` enabled; `/opt/homebrew` absent; outputs saved outside the repository, dated; A573 recorded
- [x] 1.4 M6: in that clone delete `/etc/kcpassword` and `autoLoginUser`, install the agent built from source outside the repository as a root LaunchDaemon with `--run-rpc`, then record `tart exec <clone> /bin/sh -c 'id -un; echo $PATH; echo $HOME'` after a suspend and resume and after a cold boot — verify: both answer with no login and print the account, `PATH` and `HOME` recorded in A582 and D4; or the failure is recorded and D3 and D4 switch to Cirrus's LaunchAgent layout under admin's automatic login before task 3.1
- [x] 1.5 M1: time resume to the first answered `tart exec true`, and restart to the first answered `tart exec true`, five times each — verify: the ten times saved outside the repository and summarised in design.md
- [x] 1.6 M2: after a resume of a clone suspended more than an hour earlier, read `tart ip`, the guest's `ipconfig getifaddr en0` and `date -u` against stibnite's — verify: lease and clock recorded; A581 recorded
- [x] 1.7 M3: run the pin's harmonia on stibnite bound to the vmnet gateway and, in the clone, `curl` its `nix-cache-info` and `nix copy --from` a 1 GiB closure; never answer a Local Network prompt on stibnite — verify: throughput in MB/s recorded; whether a prompt appeared recorded (A575); if one appeared, it was left unanswered and D6's cache path is removed in favour of the pipe; the listener stopped after
- [x] 1.8 M4: pipe the same closure through `nix-store --export | tart exec -i <clone> nix-store --import` — verify: throughput recorded beside M3's
- [ ] 1.9 M5: evaluate the two reduced configurations as drafted in design D8 and D9 and compute each toplevel's closure size beside their intersection — verify: three sizes recorded; the clone deleted with `tart delete` and `tart list` empty of it

## 2. The guest agent, the base literals and the fixture host

- [x] 2.1 Add `pkgs/by-name/tart-guest-agent/` (buildGoModule at the revision task 1.1 read, `meta.license = licenses.fsl11Asl20`, null off darwin) and its `testSizes.checks` entry on `aarch64-darwin` — verify: `nix build .#packages.aarch64-darwin.tart-guest-agent` succeeds and `result/bin/tart-guest-agent --help` lists `--run-rpc`; `nix eval .#packages.x86_64-linux --apply 'p: p ? tart-guest-agent'` prints `false`
- [x] 2.2 Add `modules/vm-tests/darwin/base.nix` holding the digest, the Cirrus reference and the agent revision as literals, exported as `flake.lib.darwinVmTestBase` — verify: `nix eval --json .#lib.darwinVmTestBase` prints all three
- [x] 2.3 Make `modules/darwin/base-essentials.nix:59` read `hosts.${hostName}.stateVersion or 4`, 4 being every darwin record's value (`modules/lib/hosts.nix:386-457`) — verify: a `darwinSystem` evaluation with host name `dvt` evaluates; the toplevel drvPaths of stibnite, argentum, rosegold and blackphos equal their parent revision's

## 3. The app, the machine class and the driver check

- [ ] 3.1 Add `pkgs/by-name/darwin-vm-test/` (null off darwin) with `TartMachine` per D4 (root `PATH` and `HOME`, `wait_for_launchd`, `restart()` without `sudo`, the systemd and display helpers raising), the host and guest-count refusals, the clock set from stibnite, the class timer, the row writer, and the `run` and `bake` entry points; `modules/apps/darwin-vm-test.nix`; recipes `darwin-vm-test name` and `darwin-vm-test-bake` in `justfiles/host.just`, run as `just host …` — verify: `nix build .#packages.aarch64-darwin.darwin-vm-test` succeeds; `nix build .#checks.x86_64-linux.justfile-entry-points` passes; with a stubbed host name the app exits non-zero naming the host
- [x] 3.2 Add `modules/checks/darwin-vm-test-driver.nix`: byte-compile every test script, then run the cases of the interface requirements `The driver and the scripts are a gated check against a stub tart` and `The driver check covers the run's refusals, timer, closure transfer and arguments`; with its `testSizes.checks` entry — verify: `nix build .#checks.aarch64-darwin.darwin-vm-test-driver` passes; a throwaway `TartMachine._execute` returning status 0 always fails the exit-status case; a throwaway script with a syntax error fails naming the test
- [ ] 3.3 Add the closure transfer (D6): harmonia on the gateway with the bake key, `nix copy --from` in the guest, the 10 s probe and the exec-pipe fallback, the transfer's time into the row's `build_ms` — verify: a driver-check case with the stub reachable takes `cache`, with it unreachable takes `exec-pipe`, and no stub harmonia process remains after either

## 4. Declaring clone tests and their gates

- [x] 4.1 Add `modules/vm-tests/darwin/default.nix` with `perSystem.darwinVmTests` (`configuration`, `script`, `mutants`, `exercised`; D7), transposed; a `darwinVmTests` kind in `modules/checks/test-sizes.nix`; and `darwinVmTests` on `aarch64-darwin` in `modules/checks/test-size-classes.nix` beside the Linux `vmTests` (:83) — verify: a throwaway `darwinVmTests.x` with no entry fails evaluation naming `x` and fails `checks.aarch64-darwin.test-size-classes` naming it; `nix build .#checks.x86_64-linux.test-size-classes` still passes
- [x] 4.2 Add `modules/checks/darwin-vm-test-evaluates.nix` generating `checks.aarch64-darwin.darwin-vm-test-evaluates-<name>`, each the drvPaths of the test's toplevel, every mutant's toplevel and every `exercised` package, with literal `testSizes.checks` entries — verify: the attribute names list one per test; a throwaway mutant that fails to evaluate fails its test's check naming the test

## 5. The bake

- [x] 5.1 Implement `bake` (D3: Cirrus's image at the digest, the agent daemon, the guest-local ssh key with sshd limited to keys and Remote Login left on, Gatekeeper on, network time off, the automatic login removed through the guest-local ssh, Nix on its own container after the recovery container with its `/etc/fstab` line written through the guest-local ssh, the cache key, the seed, suspend, the manifest) and run it — verify: notice sent first (expected 30–60 min); the manifest holds the digest, agent and Nix store paths, the key fingerprint, the base's MAC, the Nix store container's size within 1 GB of the free space it was given, the system container's free space, `sw_vers` 26.6.2, `csrutil` enabled, `spctl --status` reporting enabled (the other bake step that could be denied through `tart exec`), and the `fdesetup` reading; a clone of the base meets the interface scenario `A fresh bake`, `date -u` through `tart exec` included, and after a restart `tart exec` answers with no account logged in; the clone deleted. The bake's own checks are recorded as evidence beside M1 and M6: `tart exec` answering after the agent's install, the guest-local ssh answering with sshd refusing passwords, `nix-store --verify --check-contents` after the load, `verify_nix` (`nix --version`, `nix store ping` as root and as `admin`) after the install and again after the cold boot, and no login after the cold boot
- [ ] 5.2 Change the Nix store path in a throwaway tree and start a run — verify: it refuses before cloning, naming both store paths
- [ ] 5.3 Start a run while a throwaway macOS guest runs under Tart — verify: it refuses naming that guest and creates no clone
- [ ] 5.4 M7, the activation context, before any test case: in a clone of the base, activate the reduced configuration drafted for D8 twice, once through `tart exec` as root and once through the guest's own `/usr/bin/ssh` to `admin@localhost` with `sudo -n`; after each, read `log show --predicate 'eventMessage CONTAINS "System Policy: deny"'` and tccd's lines (`subsystem == "com.apple.TCC"`) — verify:
  - every denial recorded with its path and context, the candidates read being the `/etc` links (`nix/nix.conf`, `shells`, `zshrc`, `pam.d`), `sudoers.d`, `/Library/LaunchDaemons`, `launchctl`, `dscl`, `defaults`, `chsh` and `scutil`;
  - design.md names each test's activation context and the production path it stands for (an operator's `sudo` in a terminal or ssh session; comin as a root LaunchDaemon, the agent's context);
  - if a test needs the ssh context, Remote Login stays on in the base with key-only authentication for `admin`, and D3 and task 5.1 say so;
  - if activation through `tart exec` is denied anywhere, a world assumption about comin on darwin is opened in `converge-fleet-to-main-by-pull` before any Mac is enrolled;
  - the clone deleted.

## 6. `darwin-first-activation-reboot`

- [ ] 6.1 Add the reduced configuration for host `dvt` and its fixtures (D8), its mutants and script, and its `testSizes.darwinVmTests` entry `class = "medium"; measured = false;` — verify: `nix build .#checks.aarch64-darwin.darwin-vm-test-evaluates-darwin-first-activation-reboot` passes; `nix build` of its toplevel succeeds on stibnite; the script asserts that activation got past nix-darwin's `/etc` check, with `/etc/nix/nix.conf.before-nix-darwin` present
- [ ] 6.2 Run each mutant: recorded uid plus one, resolver touch removed, boot-time install daemon removed, `wait4path` prefix removed — verify: notice sent first if a run is expected over 5 min; each of the first three fails on its own assertion only and writes no passing record; the `wait4path` mutant's outcome recorded, and if it passed, the mutant and its assertion removed with the reason in design.md (A579)
- [ ] 6.3 Run the test, then set its class from the run's script time with `measured = true` — verify: every case passes; a passing record names the toplevel's output path; the row holds the closure path's time in `build_ms`; `tart list` shows no clone afterwards; no harmonia process remains; the entry records the measured time beside it
- [ ] 6.4 comin's later activations (A588): in a clone, activate the D8 configuration once through the guest-local ssh, then activate through `tart exec` as root a second configuration that differs from it only outside `/etc/pam.d`; add a mutant whose second configuration adds an entry under `/etc/pam.d` — verify: the second activation exits 0 and `log show` holds no System Policy denial and tccd no `kTCCServiceSystemPolicyAllFiles` denial for it; the mutant fails at that entry's link, naming it; the clone deleted

## 7. `darwin-test-account-reset` and the gated reset

- [ ] 7.1 Add its configuration and its script, and its entry `class = "medium"; measured = false;`.
  - Configuration: host `stibnite`, the `test-accounts` part declaring `runner` at uid 502, runner's standalone home, and the fleet's `packages.aarch64-darwin.test-account-reset` in `exercised`. Its `tccutil` mutant.
  - Script: `ifconfig en0 down` before `LocalHostName` is set to `stibnite`; the refusals, `argentum` included; both resets; `log show --start <run start> --predicate 'eventMessage CONTAINS "TCCAccessReset"'`; `admin`'s `defaults domains` and `ls -A /Users/admin` before and after.
  — verify:
  - its evaluates check passes and lists the reset's drvPath;
  - in the clone, `sqlite3 /Library/Application\ Support/com.apple.TCC/TCC.db .tables` as root is refused (A583);
  - `ifconfig en0` reports the interface down while `LocalHostName` reads `stibnite`.
- [ ] 7.2 Run the `tccutil` mutant, then the test, then set its class with `measured = true` — verify: the mutant fails naming the `TCCAccessReset` entry its log query returned, and writes no passing record; the test passes; a passing record names the reset's output path and outcome `passed`; the measured time recorded beside the entry
- [ ] 7.3 Add `pkgs/by-name/test-account-reset-gate/` (null off darwin; the reset's output path and stibnite's `deployUser` built in; the owner, output-path and outcome checks) with its `testSizes.checks` entry for `package-test-account-reset-gate` on `aarch64-darwin`, and make it the program of `apps.test-account-reset` (`modules/apps/test-account-reset.nix:8`), with no second app name — verify:
  - `nix build .#checks.aarch64-darwin.package-test-account-reset-gate` passes, its cases refusing a missing record, a record owned by another account, a record naming another output path and a record with outcome `failed`, and running a stub reset for a valid record;
  - `nix eval .#apps.aarch64-darwin --apply builtins.attrNames` lists `test-account-reset` and no other reset app;
  - in a clone, as logged-out `runner` with no record, `just host test-account-reset-home` exits non-zero naming the output path and `just host darwin-vm-test darwin-test-account-reset`.

## 8. Records into the store, the rule documented

- [ ] 8.1 Give `flake.lib.otelCollectorDarwin` (`modules/lib/otel-collector-darwin.nix:202-285`) a record-files argument shaped like NixOS's `devloopRecordFiles`, with `deploy-record` as default, and set `runtime-test-result` for `/Users/Shared/vanixiets/darwin-vm-test/runtime-test-result.jsonl` into `devloop.runtime_test_result` in stibnite's collector fragment. Add the clause and its mutant to `checks.x86_64-linux.otel-collector-darwin`. Reword `RuntimeTestCostDrift`'s summary (`modules/nixos/fleet-alert/rules.nix:779`) — verify:
  - `nix build .#checks.x86_64-linux.otel-collector-darwin` passes, and its mutant fails the new clause alone;
  - `nix build .#checks.aarch64-darwin.darwin-stibnite` passes;
  - the toplevel drvPaths of argentum, rosegold and blackphos are unchanged;
  - the rule checks over `RuntimeTestCostDrift` pass;
  - `devloop-ingest` is not run, for the reason D11 records: the NixOS receivers and the ingress are unchanged, and `routing/logs` already routes every devloop table (`ingress.nix:181-185`).
- [ ] 8.2 Add a section "On-demand darwin clone tests" to `modules/README.md` beside "On-demand VM tests": where they run, the base and its source, the recipes, the records and their owner, the classes and the sandbox exception, and the rule; add the rule to the repository-overview agent-context fragment — verify: the fragment's delivered file after stibnite's next activation holds the rule's sentence; the README's link checks pass
- [ ] 8.3 After the merge, deploy stibnite and the fleet-alert host; read every alert or notice posted since each deploy started and record each with its cause — verify: `devloop.runtime_test_result` holds the rows of tasks 6.3 and 7.2 with host `stibnite`; `RuntimeTestCostDrift` evaluates over them without error
- [ ] 8.4 Read back stibnite after the runs of groups 6 and 7 — verify:
  - `/run/current-system` unchanged across the runs;
  - `launchctl list` holds no job the app started;
  - `dscl . -list /Users` as before;
  - `scutil --get LocalHostName` on stibnite still prints `stibnite`, as before the runs;
  - no Local Network prompt answered;
  - `~/.tart` and `/Users/Shared/vanixiets/` (owner `crs58`, mode 0755) are the only additions;
  recorded in design.md.

## 9. Integration Verification

- [ ] 9.1 Verify the rule end to end with a fresh reset build. Change the reset program, then on stibnite:
  1. run `just host test-account-reset-home` as logged-out `runner` (refused);
  2. run `just host darwin-vm-test darwin-test-account-reset` (passes, record written);
  3. run the recipe again (proceeds to the reset's own checks).
  — verify: the three outcomes, in order, with the output path named in the refusal equal to the one in the record
- [ ] 9.2 Verify the gate on a pull request — verify: nixbot's check runs show `checks.aarch64-darwin.darwin-vm-test-evaluates-*`, `darwin-vm-test-driver` and `test-size-classes` succeeded; each class entry's `measured` matches whether a run backs it
