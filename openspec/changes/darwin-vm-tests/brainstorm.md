<!--
Raw capture of the decision chain for this change.
No interactive brainstorming session ran. The operator approved opening this change on 2026-12-02, after reading a research report on what makes NixOS VM tests fast and what a Tart-based analog for macOS can and cannot reproduce. The operator fixed the first slice's scope: a suspended base with Nix only, one recipe and a stibnite-only app, nixpkgs' test driver reused, closure transfer through a host cache with a fallback, two tests, an evaluation gate, and classes only after measurement.
The forks below were settled from the repository, the locked and current nixpkgs, Tart's source and the prior art cited. Each fork the operator may want to overturn is repeated as an open question in design.md.
The research report is a session artifact outside the repository. The figures it measured are restated here so this file stands alone.
-->

# Brainstorm: try darwin configurations in disposable macOS clones before any Mac

## Background

Every darwin check builds and evaluates; none activates anything or restarts a Mac.
Each darwin host's toplevel is built per pull request as `checks.aarch64-darwin.darwin-<host>` (`modules/checks/machines.nix:159-165`).
So a configuration can build, pass every check, and still fail when it is activated or when the Mac next restarts.

Several darwin modules exist because such a failure happened on a host:

- `modules/darwin/launchd-wait4path.nix:1-5`: launchd starts a job before the store volume is mounted.
- `modules/darwin/sops-boot-install.nix:1-22`: home secrets are lost at restart on an account that never logs in.
- `modules/darwin/resolver-reload.nix:1-15`: configd keeps the previous generation's resolver flags (#4002).
- `modules/system/fleet-deploy-target.nix:8-11`: a rollback watcher landed in the wrong launchd domain (F84).

### The incident

The test account's reset is the sharpest case.
On 2026-12-02 a whole-home reset run as the test account on stibnite called `tccutil reset`. The system `tccd` took the request and deleted crs58's privacy grants system-wide, and stibnite's keyboards stopped responding minutes later.
This is recorded in the `darwin-test-account` change's world assumption A567, scenario "A tccutil reset reaches every account", and in its task 5.4.
The program had passed its package check, which ran under stubs; the first run with real effects was on a person's Mac.

That teaches one rule: **no live step with system-level effects runs on a person's Mac before it has passed in a clone.**

### What makes NixOS runtime tests fast, and what carries over

The reading is at nixpkgs `4a8ccf8f49fc` (2026-12-02):

- The guest reads the host's store in place: virtiofs on Linux, 9p on darwin, an overlay, and `nix-store --load-db` (`qemu-vm.nix:27`, :933-936, :1228-1262, :1268-1275, :1483-1505).
- It boots the kernel directly (`qemu-vm.nix:942-946`, :1357-1362).
- A virtio-console root shell answers each command in one round trip (`test-instrumentation.nix:19-73`; `machine/__init__.py:1256-1303`, :1417-1462).
- Nix caches the whole result as a derivation (`nixos/lib/testing/run.nix:152-200`).
- systemd-nspawn tests skip the kernel entirely (`nspawn-container/default.nix:89`).

Our measured bar is 37–42 s per QEMU test on pyrite (`modules/vm-tests/greptimedb-oom-order.nix:34-36`, `tuwunel-server-name-guard.nix:27-29`).

A macOS guest under Apple's Virtualization framework can reproduce only some of these:

- It cannot share the store in place with an overlay (no overlayfs).
- It cannot boot without firmware.
- It cannot run inside the Nix sandbox: Nix's darwin profile allows one mach-lookup (`nix: src/libstore/darwin/build/sandbox-defaults.sb:30`).

What Tart (`openai/tart` `2c9bfc44`, packaged 2.37.0 in our nixpkgs pin `619c39f6`) gives instead:

- APFS copy-on-write clones (`Commands/Clone.swift:8-16`).
- Suspend and resume. A clone of a suspended VM carries its saved state (`VMDirectory.swift:207-217`) and keeps its MAC address (`Commands/Clone.swift:120-121`).
- `tart exec` over the guest agent's vsock channel, with the guest's exit status (`Commands/Exec.swift:10-27`, :188-196; `ControlSocket.swift:20`; `Root.swift:163-168`).

### Measured on stibnite (2026-12-02)

- macOS 26.7.1, Apple M5 Pro, 64 GiB, 2.7 TiB free.
- Tart not installed.
- `/run/current-system` is 30.5 GiB in 2,495 paths. A test that activated a real host's toplevel would move tens of GiB per run, so per-run tests must use reduced configurations.

## Decision chain

### Q1. Can the test be a derivation, cached like `vmTests`?

No.
Virtualization.framework runs the VM in an XPC service the default darwin sandbox profile cannot reach.
The macOS disk is tens of GiB outside the store, which would be an untracked input.
A derivation that relaxed the sandbox and read `~/.tart` would claim a cache hit for a test whose base changed.
**Decision:** an impure flake app, run by a just recipe, on stibnite only.

### Q2. Which Mac runs it?

stibnite only.

- It is the operator's workstation with the disk and memory for a 30–60 GB base.
- The other Macs belong to people.
- Apple's licence allows two macOS guests per Mac (A571). The slice runs one guest at a time, leaving the second for the operator.

### Q3. Where does Tart come from?

Our nixpkgs pin's `tart` 2.37.0: a release tarball, signed upstream with the virtualization entitlement, licensed FSL-1.1-ALv2, which permits internal use (A572).
It goes into the app's runtime inputs, so stibnite's configuration does not change.
The Homebrew tap was rejected: it would add a cask to a person's Mac for a tool only the app uses.

### Q4. Which base image?

The operator asked where the base comes from before approving.
Three sources were compared; the sources are cirruslabs/macos-image-templates at `d6a3774b` (2026-10-31) and openai/tart-guest-agent at `6d4bd9c7`, and the digests and sizes were read from ghcr.io on 2026-12-02.

- **(a) `ghcr.io/cirruslabs/macos-tahoe-base`** (`sha256:65c3133a…`, uploaded 2026-11-07, 27.07 GB compressed, 50 GB disk).
  - Cirrus's CI clones the vanilla image, disables System Integrity Protection from recovery (`.github/workflows/base.yml:93-114`, `templates/disable-sip-with-username.pkr.hcl`), then runs `templates/base.pkr.hcl`.
  - That template adds Homebrew and a CI toolchain (:51-74, :103-142), the GitHub Actions runner (:88-91), a `/Users/runner` symlink to `/Users/admin` (:93-101), the guest agent (:174-199) and rows written into admin's TCC database (:201-204).
  - Rejected. With SIP off, TCC and the protected home locations do not behave as on our Macs, and those are what the reset test exists to catch (A567). `runner` is also our test account's name.
- **(b) Our own build from an Apple IPSW** with `tart create --from-ipsw` and a copy of Cirrus's key-typed Setup Assistant template.
  - The IPSW (19.77 GB for 26.6.2) could be a fixed-output store path, and we would choose the version and leave Gatekeeper on.
  - Deferred. It costs about an hour per rebuild, and the key-typed script breaks whenever Apple changes a setup pane.
- **(c) `ghcr.io/cirruslabs/macos-tahoe-vanilla` plus our bake. Recommended.**
  - Digest `sha256:eeec54bfe1f076e27786c5d92b89187a05b1d109b5071eb2dcdf02d596e34640`, uploaded 2026-08-18, 23.99 GB compressed, 50 GB disk.
  - macOS 26.6.2 (25G83), from the template's IPSW (`templates/vanilla-tahoe.pkr.hcl:15`).
  - Past Setup Assistant with `admin`/`admin`, FileVault skipped (:45, :70-73).
  - Screen Sharing and Remote Login on (:90-99), Gatekeeper off (:100-112).
  - Passwordless sudo, automatic login for `admin`, sleep and screen lock off (:128-153).
  - SIP stays on. No Homebrew and no guest agent (A573).

The guest agent decides how the bake supplies `tart exec`.
Its RPC server, which `tart exec` reaches on vsock port 8080, runs only in `--run-agent` or `--run-rpc` mode (openai/tart-guest-agent `internal/command/root.go:80-83`, :189-210).
Cirrus installs it as a LaunchAgent in admin's desktop session, from Homebrew; its LaunchDaemon form only resizes the disk (:76-78; `data/tart-guest-daemon.plist`, `data/tart-guest-agent.plist`).
So on Cirrus's images `exec` runs as `admin` and only after admin's automatic login.
Our bake instead builds the agent from source with Nix and installs it as a root LaunchDaemon in `--run-rpc` mode. That way `exec` needs neither Homebrew nor a login, which matters for a restart case that asserts behaviour before anyone logs in. That this works under a daemon is unmeasured (measurement M6).

The bake makes first contact through Apple's own `/usr/bin/ssh` as `admin`, which prior art saw get through where Nix's `ssh` was refused (A575).
It then:
- installs the agent;
- turns Gatekeeper back on and Remote Login off;
- installs the fleet's Nix and nothing of nix-darwin;
- seeds the store;
- suspends.

Each run's first activation is therefore nix-darwin's first, as on a fresh Mac.

Version: 26.6.2, against stibnite's 26.7.1. An update inside the bake would make the version depend on the day of the bake, so it is not done; (b) is the route to an exact match.

No option makes the base a store path. The images are 24–27 GB in Tart's own registry layout, the disk must be writable, and saved state is bound to stibnite (A580).
The repository records the source digest, the agent's source revision and the Nix store path as literals. The bake's manifest repeats them, and a run refuses a base whose manifest differs.
lume, which drives Setup Assistant itself, was not chosen: the hour-zero path is not what the two tests need.

### Q5. How does a test talk to the guest?

Through `tart exec`, which needs no network, no SSH and no Local Network permission.

The driver reuses nixpkgs' `test_driver`. `BaseMachine`'s abstract surface (`machine/__init__.py:383-460`, `_execute` at :1004-1011) is implemented by a `TartMachine`, so `succeed`, `fail`, `wait_until_succeeds`, `wait_for_file`, `wait_for_open_port`, the logger and `retry` come unchanged.
`wait_for_unit` has no meaning on macOS. Its analog is `wait_for_launchd(label, domain)`, reading `launchctl print`.

SSH was rejected:

- Prior art saw a Nix-built `ssh` get "No route to host" to a macOS guest while `/usr/bin/nc` connected (A575).
- It would need keys and sshd in the guest.

### Q6. How does the closure get into the guest?

The options, best first:

1. **(a) A host-side cache over NAT. Chosen.**
   - The app starts harmonia from the pin on the host, bound to the vmnet gateway address, signing with a key made at bake time and trusted by the base.
   - The guest substitutes from it, so only missing paths move.
   - The guest connects out to the host, so no host program dials the guest.
2. **(b) `nix-store --export | tart exec -i <clone> sudo nix-store --import`. The fallback.**
   - No network and no keys.
   - Bounded by the agent's 64 KiB HTTP/2 window (`GuestAgentChannel.swift:19-20`).
   - Used when the guest cannot reach the cache within a fixed wait; the run records which path it took.
3. **(c) `nix copy --to ssh-ng://`.** Rejected per Q5.
4. **(d) A read-only virtiofs share of the host's `/nix/store`, registered with `--load-db` as qemu-vm does.**
   - Deferred: whether macOS runs ad-hoc-signed binaries from a virtiofs mount, whether the mount precedes launchd's store-path jobs, and whether it survives suspend are all unmeasured.
   - Read-write shares are excluded outright (A578).

### Q7. What configuration does a test activate?

A reduced nix-darwin configuration per test, composed of the fleet's darwin modules under test plus fixtures. It is not a real host's toplevel (30.5 GiB) and not an entry of `darwinConfigurations`, whose names must match the inventory (`modules/checks/machines.nix:96-97`).

It lives in a new per-system option `darwinVmTests.<name>`, beside `vmTests`, holding the configuration, the script and the class.

### Q8. The first test: `darwin-first-activation-reboot`

These are the failures that hurt most and that only activation and restart show.

On a Mac with Nix and no nix-darwin, the first activation of a configuration with:

- a test-account record and a recorded-uid account;
- a home with secrets installed at boot;
- two resolver zones;
- launchd daemons whose programs are store paths.

Then a restart, then a second activation that changes a resolver file.

Each assertion has a mutant that must fail it:

- an account at its recorded uid plus one: activation stops before it changes the Mac;
- the resolver touch removed: the zone flags stay stale after the second activation;
- the boot-time secrets daemon removed: the secret is absent after restart;
- `org.nixos.activate-system` must exit 0 after restart. This is the failure nix-darwin #1792 reports (open; launchd's `activate-system` refused with `Operation not permitted`).

The wait4path mutant is kept only if it fails in a clone. Whether a clone's store volume ever mounts late is unknown (A579). A mutant that cannot fail would make the case vacuous, so it is measured first and dropped if it passes.

### Q9. The second test: `darwin-test-account-reset`, logged-out cases

The reset's refusals:

- another account;
- another host;
- an unknown application;
- a path in a protected location.

Then an application reset and a whole-home reset of a test account in the clone.

Then the property the incident broke: the other accounts' privacy grants, preferences and home are unchanged, read from the system and per-user TCC databases and the admin account's home before and after.

The "logged in" refusal and the "running application" refusal need a desktop session as the test account. They are deferred with the other desktop-session tests.

### Q10. How is the rule held, not just stated?

Each passing run writes a record keyed by the store paths it exercised: the test configuration's toplevel, and for the reset test the `test-account-reset` package.

The `test-account-reset-*` recipes, which perform the live step the incident came from, refuse when no passing record names the reset package they would run.
A live step elsewhere cites the passing run in its task's verification.
A recipe check was chosen over a check inside the program: the program must stay usable in the clone itself.

### Q11. Size classes

No class is declared from an estimate.
The research estimated 2–4 minutes per run against 37–42 s for a NixOS test, which is unmeasured.
Six measurements become tasks before any class is set:

1. Resume-to-exec and restart-to-exec time.
2. The NAT lease and the clock after resume.
3. Harmonia throughput, guest from host, and whether the host-side listener meets a Local Network prompt.
4. `tart exec -i` pipe throughput.
5. Each reduced configuration's closure delta against the seeded base.
6. Whether the agent's RPC server answers `tart exec` as a root LaunchDaemon in `--run-rpc` mode, after resume and from boot with no login, and as which account its commands run.

The test's timer then covers its script, from resume to the last assertion, restart included. The closure transfer depends on the cache, like a NixOS test's node builds (`modules/vm-tests/default.nix:4-11`). It is recorded beside the time, and stays inside the timer until measurement 5 shows its size.

### Q12. What gates a pull request?

`checks.aarch64-darwin.darwin-vm-test-evaluates-<name>`: a text file of the test configuration's toplevel drvPath, as `vm-test-evaluates.nix` does for `vmTests`, so drift fails a pull request without a VM.

A second gated check, `darwin-vm-test-driver`, runs the `TartMachine` class against a stub `tart` in the darwin sandbox. It proves the protocol (exit status, output, timeout, launchd parsing) without a guest, and catches a nixpkgs bump that changes `BaseMachine`.

## Trade-offs

- A run is minutes, not seconds; it is a hand-run gate before a live step, never a per-edit loop.
- Results are not cached by Nix. The passing record is ours and keyed by store path, so a base rebuilt underneath it is not seen. The base's digest and bake inputs are recorded in each record to make that visible.
- One guest at a time: no multi-node test in this slice.

## Out of scope, with reasons

- **Desktop-session tests** (Dock, Raycast seeds, Zen profile guard, secure-input watch, the reset's logged-in refusal):
  - They need a GUI login as a specific person or test account.
  - Tart's unattended-login API needs macOS 27 on host and guest (`Commands/Run.swift:311-331`).
  - TCC grants cannot be scripted with System Integrity Protection on.
- **Homebrew casks:** gigabytes of downloads and minutes per run for a class of failure cleanup can show without a VM.
- **comin on darwin:** no darwin host is enrolled (`modules/lib/fleet-convergence.nix:39`).
- **Multi-node darwin** (the deployer's darwin target, a darwin tincr peer): every clone of one suspended base has the same MAC address (A568), and the cap is two guests.
- **Upgrading stibnite to macOS 27:**
  - Not needed. Unattended login only matters for the deferred desktop-session tests.
  - nix-darwin #1792 is still open.
  - The slice runs on macOS 26.7.1 with Tart 2.37.0.

## Review of the first draft (2026-12-02)

A review of the first draft approved landing after the fixes below. They supersede Q8–Q12 where those differ.

It confirmed two points:
- A582: `--run-rpc` opens only an `AF_VSOCK` listener (`internal/command/root.go:189-210`, `internal/vsock/listener.go:18-41`).
- The evaluation gate is sound but narrow.

1. **The reset test runs the fleet's own reset.**
   - The reset embeds the fleet's records (`pkgs/by-name/test-account-reset/package.nix:20`) and refuses any account, uid or `LocalHostName` not in them (`test-account-reset.sh:41-46`).
   - So the clone runs `runner` at uid 502 with `LocalHostName` `stibnite`, and `argentum` for the other-host refusal.
   - The `dvttest@dvt` fixture is dropped from this test.
2. **Not a TCC snapshot.**
   - TCC databases need Full Disk Access even for root, and the vanilla image holds no grants, so a snapshot would fail or pass vacuously.
   - The assertion becomes the evidence A567 used: tccd's unified log shows no `TCCAccessReset` request during the run.
   - One grant is seeded at bake time so there is something to lose, and the `tccutil` mutant must fail on both counts.
3. **Records in a shared place.**
   - The reset runs as logged-out `runner`, and a home reset empties runner's home, so records cannot live in the operator's home.
   - They live under `/Users/Shared/`, keyed by output path, not drvPath.
   - The record check is logic, so it lives in a gate app with the reset's output path built in, not in the justfile (`modules/README.md:83`).
4. **Size classes.**
   - Each test is declared medium with `measured = false` when added, and measured on its first run; evaluation does not throw meanwhile.
   - Clone tests reach outside the sandbox (Tart, harmonia, the clock); that exception is recorded.
   - The guest's clock is set from stibnite only.
   - `checks/test-size-classes.nix:83` compares only Linux `vmTests`; it gains `darwinVmTests` on `aarch64-darwin`.
5. **The fixture host.** `modules/darwin/base-essentials.nix:59` throws for a host the registry lacks; it gains an `or` default.
6. **Gate scope.** The evaluates text also carries each mutant's toplevel and the exercised packages' drvPaths, and the driver check byte-compiles each script.
7. **`TartMachine`'s environment.**
   - `tart exec` has no user, environment or working-directory flags, so commands run as root in the daemon's environment.
   - `TartMachine` sets `PATH` and `HOME`; per-user steps use `sudo -u`; `restart()` drops its `sudo`.
   - The base boots only under Tart, because the agent signals its parent otherwise (`root.go:89-93`).
   - M6 removes automatic login and records `id -un`, `PATH` and `HOME` after resume and after a cold boot. The fallback is Cirrus's LaunchAgent layout.
8. **No Local Network prompt on stibnite.** M3 never answers one: an answer writes a grant into stibnite's TCC. If harmonia raises one, the export pipe is the path.
9. **The mirror.** The pinned digest is mirrored to `ghcr.io/cameronraysmith`, the registry ADR-008 already uses, and the mirror is recorded beside the digest.
10. **One guest at a time.** A run refuses up front while another macOS guest runs, rather than failing mid-run (`Commands/Run.swift:578-600`).
11. **Rows in the table.** Every run writes a row in `devloop.runtime_test_result`'s schema, shipped by stibnite's collector, so `RuntimeTestCostDrift` sees clone tests.

Also from the review:
- The new packages yield null off darwin (`modules/README.md:84`).
- The tests live in `modules/vm-tests/darwin/`.
- `TartMachine` makes the inherited systemd helpers and `send_key` raise.

## Review of the second draft (2026-12-02)

A second review approved landing after these fixes, which supersede the first review's rulings 2, 3 and 5 where they differ.

1. **No seeded grant.**
   - An Automation grant seeded for `admin` lives in admin's own TCC database, and the reset runs as `runner`, so the `tccutil` mutant could not fail it.
   - The incident's lost grants were system-tccd classes.
   - The grant step, its interface requirement and its risk are removed. The log check stands alone, as `log show --start <run start> --predicate 'eventMessage CONTAINS "TCCAccessReset"'`; a `process == "tccd"` match alone would catch routine lines.
2. **The gate is `apps.test-account-reset` itself**, in a clean cutover with no second name.
   - The app creates `/Users/Shared/vanixiets` with mode 0755, owned by the operator account.
   - The gate requires that owner on the directory and the record, and checks the record's output path and outcome, not only its presence.
3. **The darwin collector library takes record files** as NixOS's `devloopRecordFiles` does.
   - stibnite's fragment sets the row file, and `otel-collector-darwin` gains a clause and a mutant.
   - `devloop-ingest` is not re-run, because the ingress already routes every devloop table (`ingress.nix:181-185`).
   - `RuntimeTestCostDrift`'s summary stops naming only pyrite's weekly run.
4. **The clone never advertises `stibnite.local`.** Its interface goes down before its `LocalHostName` is set, and `tart exec` runs over vsock. stibnite's own `LocalHostName` joins the read-back.
5. **The state version's default is 4**, every darwin record's value, with the four-host drvPath comparison kept.
6. **Text:**
   - the gate package joins the darwin-only packages, with its size entry;
   - R2 cites task 8.4;
   - R8 records every run;
   - A582 cites the parent signal at `root.go:89-93`;
   - admin's state is compared by preference-domain names and top-level home listing.
