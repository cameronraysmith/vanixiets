# Darwin clone tests implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** a Nix-only macOS base on stibnite; a stibnite-only app that clones it, drives it through nixpkgs' test driver over `tart exec`, and runs `darwin-first-activation-reboot` and `darwin-test-account-reset` with their mutants; two gated darwin checks; rows in `devloop.runtime_test_result`; and `apps.test-account-reset` gated on a passing clone run (tasks.md groups 1–9).

**Architecture:**
- `pkgs/by-name/darwin-vm-test` is a Python program. It wraps the pin's `tart` and `harmonia`, and imports `test_driver` from the pin's `nixos-test-driver`, so `TartMachine` subclasses `BaseMachine`.
- `perSystem.darwinVmTests.<name>`, in `modules/vm-tests/darwin/`, holds a reduced nix-darwin configuration, a script, its mutants and its exercised packages.
- The app builds the configuration on stibnite and moves its closure into a resumed clone of `vanixiets-darwin-base`, through a host cache or the exec pipe. It runs the script under the class timer.
- Every run appends a `runtime_test_result` row under `/Users/Shared/vanixiets/darwin-vm-test/`. A run where every case passes also writes records keyed by output path.
- `apps.test-account-reset`'s program becomes `test-account-reset-gate`. It reads those records, owned by the operator account, before it execs the reset.

**Tech Stack:** Tart 2.37.0 (nixpkgs `619c39f6`); openai/tart-guest-agent built with `buildGoModule`; nixpkgs' NixOS test driver (`nixos/lib/test-driver`); nix-darwin's `darwinSystem`; harmonia; flake-parts with import-tree; just.

**Spec:** `openspec/changes/darwin-vm-tests/`: `design.md` (D1–D13), `specs/`, `tasks.md`, `brainstorm.md`, `proposal.md`.

---

## Global Constraints

- **One chain, one pull request.** Each commit evaluates and passes its checks alone. Edits are made in `@` and routed with `jj squash --into <chain> --use-destination-message --keep-emptied <paths>`.
- **Where things run.** Every `tart` command runs on stibnite and nowhere else. No other Mac is touched. Group 1's clones are made by hand with the pin's `tart` (`nix shell .#legacyPackages.aarch64-darwin.tart` or the pin's store path), never from Homebrew.
- **Announce long runs.** A run expected to exceed 5 minutes is announced first, with its expected duration, what it proves that a cheaper run cannot, and what waits on it. The pull and the bake are such runs. A subagent returns the notice to its orchestrator instead of starting the run.
- **Classes.** Each test is declared `medium` with `measured = false` when it is added, and set from its first run. Group 1's measurements precede the tests.
- **Mutants first.** Every assertion is seen failing on its mutant before its test's passing record is relied on.
- **The rule applies to this work.** No live step with system-level effects is taken on stibnite outside a clone. Group 1's clones are clones; the bake changes only `~/.tart`. A Local Network prompt on stibnite is never answered.
- **One guest.** No `tart run` starts while another macOS guest runs.

## Grounding: the vendored consumers' interfaces

- **NixOS test driver** at the pin, read at nixpkgs `4a8ccf8f`, to be re-read at the pin in task 3.1:
  - `BaseMachine` is abstract in `is_up`, `requires_sync`, `start`, `wait_for_shutdown`, `shutdown` and `_execute(command, check_return, check_output, timeout) -> tuple[int, str]` (`nixos/lib/test-driver/src/test_driver/machine/__init__.py:383-460`, :1004-1011).
  - `retry(fn, timeout)` polls with backoff from 0.1 s to 1 s (:208-246).
  - `succeed`, `fail`, `wait_until_succeeds`, `wait_for_file` and `wait_for_open_port` build on `execute` (:599-662, :873-890, :949-1001).
- **Tart 2.37.0** (cited lines are at `2c9bfc44`; task 1.1 re-reads them at the tag):
  - `tart clone <src> <dst>`; `tart run --no-graphics [--suspendable] <vm>`, run in the background; `tart suspend <vm>`; `tart stop <vm>`; `tart delete <vm>`; `tart list`; `tart ip <vm>`.
  - `tart exec [-i] <vm> <cmd…>` exits with the guest's status (`Commands/Exec.swift:10-27`, :188-196; `Root.swift:163-168`).
  - `tart set <vm> --disk-size <GB>` (`Commands/Set.swift:37-41`).
- **tart-guest-agent** at `6d4bd9c7`: flags `--run-rpc`, `--run-agent`, `--run-daemon`, `--resize-disk`. The RPC server listens on vsock 8080 through `internal/vsock/listener.go:18-41` (`internal/command/root.go:56-83`, :189-210). On darwin it signals its parent unless it runs under Tart (:89-93). `tart exec` has no user, environment or working-directory flags, so commands inherit the daemon's root environment.
- **The reset** at the pin: `pkgs/by-name/test-account-reset/package.nix:20` embeds `flake.lib.testAccounts`; `test-account-reset.sh:41-46` refuses an account, uid or `LocalHostName` its records lack.
- **`devloop.runtime_test_result`**: columns `host`, `test`, `revision`, `drv_path`, `class`, `limit_s`, `outcome`, `script_ms`, `build_ms`, `finished_at` (`modules/clan/services/otel-collector/schema.nix:521-538`). Pyrite ships its file through `devloopRecordFiles` (`modules/nixos/enormous-tests.nix:66-68`); darwin's collector configuration is `modules/lib/otel-collector-darwin.nix:202-285`.
- **harmonia** at the pin. The configuration file's `bind` and `sign_key_paths` are read from the pin's `nixos/modules/services/networking/harmonia.nix` in task 3.3, and the app passes exactly those keys.
- **nix-darwin**: `inputs.nix-darwin.lib.darwinSystem { modules; specialArgs; }`, as the flake's `darwinConfigurations` are built.

## Interface contract

| Kind | Name | Defined in |
|---|---|---|
| Package | `packages.aarch64-darwin.tart-guest-agent` | Task 2.1 |
| Lib | `flake.lib.darwinVmTestBase = { digest; source; agentRevision; }` | Task 2.2 |
| Package / app | `packages.aarch64-darwin.darwin-vm-test`, `apps.aarch64-darwin.darwin-vm-test` (`run <name>`, `bake`) | Task 3.1 |
| Recipes | `just darwin-vm-test name`, `just darwin-vm-test-bake` | Task 3.1 |
| Check | `checks.aarch64-darwin.darwin-vm-test-driver` | Task 3.2 |
| perSystem option | `darwinVmTests.<name> = { configuration; script; mutants; exercised; }`; `testSizes.darwinVmTests.<name>` | Task 4.1 |
| Check | `checks.aarch64-darwin.darwin-vm-test-evaluates-<name>` | Task 4.2 |
| darwinVmTests | `darwin-first-activation-reboot` | Task 6 |
| darwinVmTests | `darwin-test-account-reset` | Task 7 |
| Package | `packages.aarch64-darwin.test-account-reset-gate`, the program of the existing `apps.test-account-reset` | Task 7.3 |
| Row file | `/Users/Shared/vanixiets/darwin-vm-test/runtime-test-result.jsonl` | Tasks 3.1, 8.1 |
| Record | `/Users/Shared/vanixiets/darwin-vm-test/passed/<test>/<output-hash>.json` | Tasks 3.1, 6.3, 7.2 |

---

## Task 1: Evidence and measurements (tasks.md 1.1–1.9)

- [ ] **Step 1:** Read Tart's cited files at tag 2.37.0 and the agent at `6d4bd9c7`; restate any assumption whose lines moved.
- [x] **Step 2:** ~~Copy the pinned digest to the fleet's registry~~ — dropped: Step 3 pulls Cirrus's image by its pinned digest (design D3).
- [ ] **Step 3:** Send the pull notice. Check `tart list` for running guests, then run:
  - `tart clone ghcr.io/cirruslabs/macos-tahoe-vanilla@sha256:eeec54bfe1f076e27786c5d92b89187a05b1d109b5071eb2dcdf02d596e34640 dvt-probe`;
  - `tart run --no-graphics dvt-probe &`;
  - `/usr/bin/ssh admin@$(tart ip dvt-probe) 'sw_vers; csrutil status; ls /opt/homebrew'`.
- [ ] **Step 4:** Remove `/etc/kcpassword` and `autoLoginUser`.
  - Build the agent outside the repository, copy it in with `/usr/bin/scp`, and install it as `/Library/LaunchDaemons/org.vanixiets.tart-guest-rpc.plist` (`--run-rpc`).
  - Record `id -un`, `PATH` and `HOME` through `tart exec` after `tart suspend` and `tart run`, and again after a cold boot.
- [ ] **Step 5:** Take timings M1, M2, M3 and M4 as tasks.md states, leaving any Local Network prompt unanswered. Record each in design.md's Context under a "Measured" heading, with the date.
- [ ] **Step 6:** Run `tart delete dvt-probe`. Confirm `tart list`.

## Task 2: The agent package, the base literals and the fixture host (tasks.md 2.1–2.3)

- [ ] **Step 1:** Write `pkgs/by-name/tart-guest-agent/package.nix` with `buildGoModule` at the recorded revision, null off darwin, then `nix build` it. Expect a `vendorHash` mismatch on the first build; copy the reported hash in.
- [ ] **Step 2:** Write `modules/vm-tests/darwin/base.nix`, then `nix eval --json .#lib.darwinVmTestBase`.
- [ ] **Step 3:** Record the four darwin toplevel drvPaths. Add the `or` default to `modules/darwin/base-essentials.nix:59`, then compare them again and evaluate a `dvt` configuration.
- [ ] **Step 4:** Commit: `feat(darwin-vm-tests): package the Tart guest agent and pin the base source`.

## Task 3: The app, the machine and the driver check (tasks.md 3.1–3.3)

- [ ] **Step 1:** Write the driver check's cases first, against a stub `tart` script that answers from a case table. Run `nix build .#checks.aarch64-darwin.darwin-vm-test-driver` and watch it fail on the missing module.
- [ ] **Step 2:** Write `TartMachine` and make the check pass.
- [ ] **Step 3:** Add the host and guest-count refusals, `run` and `bake`, the clock, the class timer and the row and record writers. Then the app module and the two recipes.
- [ ] **Step 4:** Add the closure transfer, with its two driver-check cases.
- [ ] **Step 5:** Commit: `feat(darwin-vm-tests): drive Tart clones through the NixOS test driver`.

## Task 4: `darwinVmTests` and the evaluation gate (tasks.md 4.1–4.2)

- [ ] **Step 1:** Write the option, the `testSizes` kind and the `aarch64-darwin` comparison in `test-size-classes.nix`, then the throwaway unclassed test (expect an evaluation failure and a check failure naming it).
- [ ] **Step 2:** Write the evaluates checks over toplevel, mutants and exercised packages, then a throwaway failing mutant (expect the check to fail naming the test).
- [ ] **Step 3:** Commit: `feat(darwin-vm-tests): declare clone tests and gate their evaluation`.

## Task 5: The bake (tasks.md 5.1–5.3)

- [ ] **Step 1:** Send the bake notice, then run `just darwin-vm-test-bake`. Read the manifest.
- [ ] **Step 2:** Clone the base and run the reads of the scenario `A fresh bake`, then delete the clone.
- [ ] **Step 3:** Run the stale-Nix refusal from a throwaway tree, and the guest-count refusal with a throwaway guest running.

## Task 6: `darwin-first-activation-reboot` (tasks.md 6.1–6.3)

- [ ] **Step 1:** Write the fixtures, the configuration for host `dvt`, its mutants and the entry `medium`, `measured = false`. Build the toplevel on stibnite.
- [ ] **Step 2:** Write the script case by case: activation, accounts, restart, launchd, secret, resolver.
- [ ] **Step 3:** Run each mutant first, expecting each to fail its own case. Then run the test and expect it to pass.
- [ ] **Step 4:** Set the class from the measured run, `measured = true`. Commit: `test(darwin-vm-tests): try first activation and restart in a clone`.

## Task 7: `darwin-test-account-reset` and the gate app (tasks.md 7.1–7.3)

- [ ] **Step 1:** Write the configuration for host `stibnite` with `runner`, the script and the `tccutil` mutant.
  - The script covers `ifconfig en0 down` then `LocalHostName`, the refusals, the resets, the `TCCAccessReset` log query, and admin's domains and home listing.
  - Run the mutant (expect a failure naming the `TCCAccessReset` entry), then the test (expect a pass and a record). Set the class.
- [ ] **Step 2:** Write `test-account-reset-gate` with its package check, and make it `apps.test-account-reset`'s program. Run the refused and the allowed path in a clone.
- [ ] **Step 3:** Commit: `test(darwin-vm-tests): try the test account's reset in a clone before stibnite`.

## Task 8: Records into the store, the rule documented (tasks.md 8.1–8.4)

- [ ] **Step 1:** Give `flake.lib.otelCollectorDarwin` its record-files argument, set `runtime-test-result` in stibnite's fragment, and add the check's clause and mutant. Reword `RuntimeTestCostDrift`'s summary. Build `checks.x86_64-linux.otel-collector-darwin` and `checks.aarch64-darwin.darwin-stibnite`.
- [ ] **Step 2:** Write the README section and the fragment sentence.
- [ ] **Step 3:** Commit: `docs(darwin-vm-tests): state the clone-first rule for live steps on a Mac`.
- [ ] **Step 4:** After the merge, deploy stibnite and the fleet-alert host, read the alerts, and query `devloop.runtime_test_result` for stibnite's rows. Read back stibnite's state as task 8.4 lists.

## Task 9: Integration verification (tasks.md 9.1–9.2)

- [ ] **Step 1:** Run the refused → passing → allowed sequence of task 9.1 with a fresh reset build.
- [ ] **Step 2:** Open the pull request and read nixbot's darwin check runs.
