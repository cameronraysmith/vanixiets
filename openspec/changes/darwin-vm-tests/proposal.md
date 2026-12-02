## Why

Every darwin check builds or evaluates; none activates a configuration or restarts a Mac, so activation and boot failures are first met on a person's Mac.
On 2026-12-02 the test account's reset, which had passed its stubbed package check, ran `tccutil reset` on stibnite and deleted crs58's privacy grants system-wide.
The lesson is a rule: no live step with system-level effects runs on a person's Mac before it has passed in a clone.
Disposable macOS clones on stibnite make that rule cheap to follow for the two classes that hurt most: a Mac's first activation and restart, and the test account's reset.

## What Changes

**A clone runner on stibnite**
- New: `just host darwin-vm-test <name>` runs `apps.aarch64-darwin.darwin-vm-test`.
  - The app is impure, runs on stibnite only, and is never part of `checks`.
  - It refuses while another macOS guest runs.
  - It uses Tart 2.42.0, the nixpkgs pin's package on the newer release, whose control socket no longer leaks a descriptor per `tart exec`.
- New: a `bake` mode makes the base `vanixiets-darwin-base`.
  - The source is Cirrus's `macos-tahoe-vanilla`, pinned by a digest recorded in the repository and mirrored to `ghcr.io/cameronraysmith`. It is macOS 26.6.2 past setup, with an admin account and System Integrity Protection on, and no Homebrew or guest agent.
  - The bake adds the Tart guest agent, built by Nix and run as a root daemon. It turns Gatekeeper on and Remote Login off. It installs the fleet's Nix, a seeded store and a trusted cache key. No nix-darwin is installed.
  - It then suspends. Each run clones the base, which resumes on start, and deletes the clone afterwards.
  - Rejected: Cirrus's `macos-tahoe-base`, whose System Integrity Protection is off and which carries a CI toolchain. Deferred: a base built from Apple's IPSW.
- New: a `TartMachine` class implementing nixpkgs' `test_driver` `BaseMachine` over `tart exec`.
  - Its commands run as root with a set `PATH` and `HOME`.
  - It adds `wait_for_launchd` in place of `wait_for_unit`.
  - The driver's systemd and display helpers raise.
- New: the test configuration's closure reaches the guest from a harmonia cache the app runs on the host over Tart's NAT.
  - If the guest cannot reach the cache, the app falls back to `nix-store --export | tart exec -i … nix-store --import`.
  - A Local Network prompt on stibnite is never answered.

**Two tests, in `modules/vm-tests/darwin/`**
- `darwin-first-activation-reboot`, on a reduced nix-darwin configuration of the fleet's darwin modules for a fixture host, checks:
  - first activation on a Mac with Nix only;
  - accounts at their recorded uids;
  - after a restart: launchd boot jobs, home secrets present at boot with no login, and `activate-system` exiting 0;
  - a resolver change taking effect.
  A mutant must fail each assertion.
- `darwin-test-account-reset` runs the fleet's own reset package as `runner` (uid 502), logged out, on a clone named stibnite with its network interface down.
  - It checks the reset's refusals, an application reset and a whole-home reset.
  - The clone's log must show no `TCCAccessReset` request during the run, and admin's preference domains and top-level home listing must be unchanged.
  - A `tccutil` mutant must fail it.

**Gates, records and the rule**
- New `aarch64-darwin` checks:
  - `darwin-vm-test-evaluates-<name>`: each test, each mutant and each exercised package evaluates.
  - `darwin-vm-test-driver`: the scripts compile, and `TartMachine` behaves against a stub `tart`.
- New: every run appends a row in `devloop.runtime_test_result`'s shape to a shared file. The darwin collector library gains record files like NixOS's, and stibnite ships the row file to that table. Passing runs also write records keyed by output path under `/Users/Shared/vanixiets/`, a directory owned by the operator account.
- Changed: `apps.test-account-reset` becomes the gate itself, with no second name.
  - Its program has the reset's output path built in, and runs the reset only when an operator-owned passing record names that output.
  - The `test-account-reset-*` recipes are unchanged.
  - `RuntimeTestCostDrift`'s summary no longer names only pyrite's weekly run.
- Size classes: each test is declared medium and unmeasured when added, then set from its first run. Six measurements, each a task, precede the tests.
- `modules/darwin/base-essentials.nix` reads the host's state version with the default 4, so a fixture host evaluates.

**Out of scope**
- Desktop-session tests (Dock, Raycast, Zen, secure input, the reset's logged-in refusal): they need a GUI login per account, and TCC grants cannot be scripted.
- Homebrew casks: download-bound.
- comin: no darwin host is enrolled.
- Multi-node: clones of one suspended base share a MAC address.
- The virtiofs store share: unmeasured.
- macOS 27 on stibnite: not needed; unattended login matters only for deferred tests, and nix-darwin #1792 is open.

## Capabilities

### New Capabilities
- `darwin-clone-tests` (stratum: behavioral):
  - No live step with system-level effects runs on a person's Mac before it has passed in a clone.
  - A clone test leaves the Mac it runs on as it found it.
  - A Mac's first activation and restart are tried in a clone.
  - The test account's reset is tried in a clone without touching any other account.
  - A clone test carries one class, measured as soon as it runs, and fails past it.
  - Every run is recorded with the fleet's runtime test results.
  - A pull request that breaks a clone test fails.
  - Every assertion is seen failing on a mutant.
- `darwin-clone-tests-interface` (stratum: interface): the recipe, the app and its refusals, the packages, the pinned and mirrored source, the bake and its manifest, `TartMachine`, the clock, closure transfer and fallback, `darwinVmTests` and its class, the fixture host's state version, the two tests and their mutants, the two gated checks, the rows and the collector's record files, the records and their owner, and the gated reset app.
  - Trust boundary: what the app observes through `tart` and `tart exec` in a clone on stibnite, and what the checks see in the build sandbox.
  - It does not cover how a particular person's Mac differs from the clone: hardware, FileVault, the store volume's mount timing, the user's own state.
  - It does not cover Tart's or Virtualization.framework's correctness, or anything a desktop session would show.

### Modified Capabilities
- `world-assumptions` (stratum: world): assumptions A568–A583, about Tart's clones, saved state and `exec`, Apple's two-guest limit, Tart's licence and packaging, Cirrus's vanilla image, NAT host reachability, Local Network privacy, the darwin sandbox, nested virtualisation, virtiofs read-write shares, a clone's boot as a Mac's, time after resume, the guest agent's modes, and TCC's databases and reset log. It also adds the designations for clone tests.

## Impact

- Code:
  - `modules/vm-tests/darwin/`: option `darwinVmTests`, `base.nix`, the two tests, the reduced configurations, fixtures, mutants.
  - `pkgs/by-name/darwin-vm-test/`, `pkgs/by-name/tart-guest-agent/` and `pkgs/by-name/test-account-reset-gate/`, all null off darwin.
  - `modules/apps/darwin-vm-test.nix`; `modules/apps/test-account-reset.nix`, whose program becomes the gate.
  - `modules/checks/darwin-vm-test-evaluates.nix` and `modules/checks/darwin-vm-test-driver.nix`.
  - `modules/checks/test-sizes.nix` and `modules/checks/test-size-classes.nix`: a `darwinVmTests` kind, compared on `aarch64-darwin`.
  - `modules/darwin/base-essentials.nix`: the state version's default.
  - `modules/lib/otel-collector-darwin.nix`: a record-files argument; stibnite's collector fragment adds `runtime-test-result`.
  - `modules/checks/otel-collector-darwin.nix`: a clause and a mutant for the new receiver.
  - `modules/nixos/fleet-alert/rules.nix`: `RuntimeTestCostDrift`'s summary.
  - `justfiles/host.just`: `darwin-vm-test` and `darwin-vm-test-bake`.
- Docs: `modules/README.md` (a section beside "On-demand VM tests") and the repository-overview agent-context fragment (the rule).
- Hosts: stibnite, at its next deploy, for the collector receiver; the fleet-alert host, at its next deploy, for the summary's wording. No other host's toplevel changes. The base and clones live in `~/.tart`, the rows and records in `/Users/Shared/vanixiets/darwin-vm-test/`.
- Registry: the base source's mirror under `ghcr.io/cameronraysmith/macos-tahoe-vanilla`.
- Depends on: `darwin-test-account` for the reset program and its records; `declare-test-size-classes` for `testSizes`, the class limits and `devloop.runtime_test_result`.
