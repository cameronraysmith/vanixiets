## Context

### Current state

Every darwin check evaluates or builds.
Each darwin host's toplevel is built per pull request as `checks.aarch64-darwin.darwin-<host>` (`modules/checks/machines.nix:159-165`).
Runtime tests exist only for NixOS: `vmTests.x86_64-linux.*` on pyrite (kvm) or magnetite (uid-range), on demand, outside the gate (`modules/README.md:451-511`).
They are wrapped with a `globalTimeout` at their class limit (`modules/vm-tests/default.nix:42-50`) and evaluated per pull request through `vm-test-evaluates-<name>` (`modules/checks/vm-test-evaluates.nix:1-21`, :119-130).

What no check can show on a Mac is runtime: activation actually running, launchd, Directory Services, configd, and what survives a restart.
Several darwin modules record such a failure met on a host:

- `modules/darwin/launchd-wait4path.nix:1-5`;
- `modules/darwin/sops-boot-install.nix:1-22`;
- `modules/darwin/resolver-reload.nix:1-15` (#4002);
- `modules/system/fleet-deploy-target.nix:8-11` (F84).

The test account's reset passed its stubbed package check, then ran `tccutil reset` as the test account on stibnite and deleted crs58's privacy grants system-wide (the `darwin-test-account` change's A567, scenario "A tccutil reset reaches every account"; its task 5.4).

### What the NixOS runtime tests' speed rests on, and what transfers

At nixpkgs `4a8ccf8f49fc`:

| NixOS mechanism | Source | On a macOS guest |
|---|---|---|
| Host store shared in place (virtiofs/9p), overlay, `nix-store --load-db` | `qemu-vm.nix:27`, :933-936, :1228-1262, :1268-1275, :1483-1505 | No overlayfs; a read-only share is unproven (D6) |
| Direct kernel boot, no bootloader | `qemu-vm.nix:942-946`, :1357-1362 | Firmware boot; replaced by resume (D5) |
| Console root shell, one round trip per command | `test-instrumentation.nix:19-73`; `machine/__init__.py:1256-1303` | `tart exec` (D4) |
| Result is a derivation, cached by inputs | `nixos/lib/testing/run.nix:152-200` | Not possible (D1) |
| nspawn skips the kernel | `nspawn-container/default.nix:89` | None |

Our QEMU tests take 37–42 s per build with the driver built (`modules/vm-tests/greptimedb-oom-order.nix:34-36`, `tuwunel-server-name-guard.nix:27-29`).
The research estimate of 2–4 minutes per clone run is an inference; the clone's own times are measured in [Measurements](#measurements), and D10 sets each class from a run.

### Requirements and the world they rest on

| Req | Statement (behavioral, `darwin-clone-tests`) | Rests on | Breaks if it fails | Discharged by |
|---|---|---|---|---|
| R1 | No live step with system-level effects runs on a person's Mac before it has passed in a clone | A567 (the incident), A579 | a program's first real effects land on a person's Mac | the passing records and the gated `test-account-reset` app (D11); the task convention (D11) |
| R2 | A clone test leaves the Mac it runs on as it found it, apart from its base, its clones and its records | A568, A571, A574, A575, A576 | the test itself becomes a live step | the app's own footprint, read back by task 8.4; no Local Network prompt answered (D6); the clone off the network while named stibnite (D9) |
| R3 | A Mac's first activation and its restart behaviour are tried in a clone | A568–A570, A573, A579, A581, A582 | activation and boot failures are first met on a person's Mac | `darwin-first-activation-reboot` (D8) |
| R4 | The test account's reset is tried in a clone without touching any other account | A567, A573, A583 | a reset reaches another account again | `darwin-test-account-reset` (D9) |
| R5 | A clone test carries one class, measured as soon as it runs, and fails when its script outlasts the class | A569, A581 | a clone test grows unannounced, or stays classed from a guess | D10 |
| R6 | A pull request that stops a clone test's configuration evaluating fails | — | a test rots between hand runs | `darwin-vm-test-evaluates-<name>`, `darwin-vm-test-driver` (D12) |
| R7 | Every assertion of a clone test is seen failing on a mutant before it is trusted | A579 | a case passes vacuously | the mutant lists (D8, D9) |
| R8 | Every clone test run is recorded where the fleet's runtime test results are | — | a clone test's cost drifts unseen | the run rows and stibnite's collector receiver (D11) |

### Stakeholders

- The operator: runs the tests and makes the live steps.
- Agents: propose live steps and must cite a passing run.
- The people whose Macs receive the configurations: argentum, rosegold, blackphos.
- stibnite: runs the clones and is also a person's Mac.

## Goals / Non-Goals

**Goals:**
- A disposable clone of a Nix-only Mac, resumed in seconds, driven through the same Python API as the NixOS tests.
- Two tests that cover the two failure classes the fleet has already paid for: first activation with restart, and the reset.
- The rule held in code where the incident happened (the `test-account-reset` app gated on a passing record), and stated where agents read it.
- A pull-request gate that keeps both tests, their mutants and their scripts evaluating, and a check that keeps the driver honest across nixpkgs bumps.
- Every clone test classed, and each class measured as soon as the test runs.
- Clone tests' results in `devloop.runtime_test_result`, beside the NixOS runtime tests'.

**Non-Goals:**
- A Nix-cached result. A clone test is not a derivation (D1).
- Desktop-session tests, Homebrew casks, comin, multi-node, and a virtiofs store share (Open Questions 3–5 for when each returns).
- Activating a real host's toplevel per run: stibnite's is 30.5 GiB (measured 2026-12-02).
- Upgrading any Mac to macOS 27. Unattended login matters only for deferred tests, and nix-darwin #1792 is still open.
- Testing first boot from stock macOS (Setup Assistant): the base is past it (A573).

## Decisions

### D1: an impure flake app on stibnite, never a derivation

- **Choice**: `apps.aarch64-darwin.darwin-vm-test`, a Python program in `pkgs/by-name/darwin-vm-test/`, run as `just host darwin-vm-test <name>` and `just host darwin-vm-test-bake` from `justfiles/host.just`, whose recipes live under the `host` module.
  - It refuses on any host but stibnite, naming the host.
  - It never appears under `checks`, `vmTests` or `packages` as a test result.
- **Rationale**: a Virtualization.framework guest cannot start inside Nix's darwin sandbox (A576), and the base disk is tens of GiB outside the store. A derivation that relaxed the sandbox would claim a cache hit for a test whose base changed.
- **Boundary**: source-versus-delivered. The app is delivered through the flake, not through stibnite's configuration, so a run needs no deploy and leaves stibnite's generation alone.
- **Alternatives considered**:
  - A `requiredSystemFeatures = [ "apple-virt" ]` derivation with `__noChroot`: impure in fact while cached as pure.
  - A shell script: it would re-implement `retry`, logging and the assertion API that nixpkgs' driver already has.

### D2: Tart 2.42.0, the pin's package on a newer release, in the app's runtime inputs

- **Choice**: `pkgs.tart` at the pin (`bd5b7d01`, `pkgs/by-name/ta/tart/package.nix`, version 2.37.0, `licenses.fsl11Asl20`), with `allowUnfree` already set (`modules/nixpkgs/base-defaults.nix:63`), overridden in `pkgs/by-name/darwin-vm-test/package.nix` to the 2.42.0 release archive. It is invoked by store path from the app. Tart keeps its VMs in `~/.tart`.
- **Rationale**:
  - FSL-1.1-ALv2 names internal use a permitted purpose (A572).
  - The release binary carries the virtualization entitlement.
  - A runtime input keeps stibnite's configuration unchanged.
  - 2.37.0's control socket does not pass a side's EOF on to the other, so each `tart exec` leaks a descriptor until the VM process crashes after about 250 of them (openai/tart#1410, fixed by #1411 in 2.42.0). The bake alone sends more than that (seven per build user, 32 users), and a `restart()` polls `tart exec true` once a second. 2.42.0 also holds the agent channel's HTTP/2 window at 64 KiB (A570), recovers from transient accept errors on the control socket (#1351), and no longer fails `tart stop` when the VM exits just before SIGKILL (#1441).
- **Boundary**: vendored. Tart's behaviour was read from its source at `2c9bfc44`, re-read at the 2.37.0 tag (`9bb2af24`) and again at the 2.42.0 tag (`6430e84a`) in task 1.1. Where they differ, the 2.42.0 tag wins and the assumption is restated; the line numbers below are that tag's.
- **Alternatives considered**: the Homebrew tap `openai/tools/tart`, which adds a cask to a person's Mac for one app's use; 2.42.0 through an overlay, which would change `pkgs.tart` for every consumer of the package set rather than for the app.

### D3: the base comes from Cirrus's vanilla Tahoe image by digest, plus our own bake of the guest agent and Nix

- **Choice**: the source is `ghcr.io/cirruslabs/macos-tahoe-vanilla@sha256:eeec54bfe1f076e27786c5d92b89187a05b1d109b5071eb2dcdf02d596e34640`, macOS 26.6.2 (25G83). Its contents beyond stock macOS are A573's: `admin`/`admin` with automatic login and passwordless sudo, FileVault skipped, Screen Sharing and Remote Login on, Gatekeeper off, System Integrity Protection on, no Homebrew and no guest agent.

  `darwin-vm-test bake` does the following:
  1. Runs `tart clone` of that digest from Cirrus's registry (below).
  2. Sets the disk to 100 GB (`tart set --disk-size`). The system's APFS container is not grown: macOS refuses to delete the recovery container that follows it while System Integrity Protection is on, and the image's free space lies after the recovery container. That free space becomes the Nix store's own container (step 6). The recovery container stays, so `tart run --recovery` keeps working on the base and its clones.
  3. Makes first contact through Apple's `/usr/bin/ssh` as `admin`.
  4. Installs the Tart guest agent, built with Nix from openai/tart-guest-agent at a revision the repository records (`pkgs/by-name/tart-guest-agent/`), as the root LaunchDaemon `org.vanixiets.tart-guest-rpc` running `--run-rpc`.
     - In that mode the agent opens only its virtio-socket listener (A582).
     - On macOS it signals its parent to stop unless it runs under Tart (`internal/command/root.go:87-94`), so the base boots only under Tart.
     - Over the same first contact, it generates a root-only key `/var/db/vanixiets/local-ssh-key`, adds its public half to admin's `authorized_keys`, and limits sshd to keys with `PasswordAuthentication no` and `KbdInteractiveAuthentication no` in `/etc/ssh/sshd_config.d/050-vanixiets.conf`.
  5. Runs `spctl --global-enable`, and turns network time off with `systemsetup -setusingnetworktime off`, so the guest's clock follows only the time each run sets from stibnite's (D5). Remote Login stays on, with keys only. It removes the source image's automatic login, `/etc/kcpassword` and `autoLoginUser` (`defaults delete /Library/Preferences/com.apple.loginwindow autoLoginUser`), through the guest-local ssh, and after the cold boot (step 9) checks that no one is logged in: `who` empty, `/dev/console` owned by root, no Finder. A clone's boots then leave no account logged in, as on the fleet's FileVault Macs, and the restart cases see `tart exec` answer before any login (M6).
     - **The guest-local ssh.** A command the agent runs has no Full Disk Access, so macOS denies it some writes, `/etc/fstab` among them (Measurements), and no script can grant that access with System Integrity Protection on. An sshd session holds it while Remote Login is on. So a step that needs it runs as `/usr/bin/ssh -i <that key> admin@localhost 'sudo -n …'` from `tart exec`: the guest's own loopback, which Local Network privacy does not cover, so stibnite opens no ssh connection after the first contact.
     - Remote Login stays on: M7 (Measurements) found that a first activation through `tart exec` is denied a write the operator's path makes, so the activation cases run through the guest-local ssh (D8). The clone's only network is Tart's NAT.
     - The bake leaves sshd's listening address alone. macOS's sshd is socket-activated by launchd, which owns port 22 on every address and ignores sshd's `ListenAddress` in inetd mode, so the setting would restrict nothing while `sshd -T` reported it as set. The only other party on Tart's NAT is the host, which already holds root through `tart exec`, and the only accepted key lives inside the guest.
  6. Installs the fleet's Nix (`modules/system/nix-package.nix`), with `trusted-users` holding root and `admin` and the experimental features the fleet sets. No installer runs: nixpkgs packages no Nix installer tarball, and only a hand install puts the store path that module names into the guest, with no network and no upstream script. Through `tart exec`, as root, the bake:
     - repairs the partition map with `diskutil repairDisk disk0` and fails unless `diskutil verifyDisk disk0` then passes: step 2 enlarges the disk but not its partition map, which `diskutil verifyDisk` reports as too small for its disk and to which `diskutil addPartition` cannot add (Measurements). Only then does it read `diskutil list -plist disk0`, refusing unless it holds exactly the source image's partitions, the ISC container `disk0s1`, the system's APFS container `disk0s2` and the `Apple_APFS_Recovery` container `disk0s3`, with free space after them. It adds an entry `nix` in `/etc/synthetic.conf`, then an APFS container in that free space with `diskutil addPartition disk0s3 APFS 'Nix Store' 0`. It fails unless the container's size read back is less than 1 GB short of that free space, and reaches what step 2 added to the disk (the requested size less the image's own, from `tart get` before `tart set`) less 1 GB, a floor that holds whatever the layout reports as free. It remounts the container's volume `Nix Store` at `/nix`, enables ownership on it, writes an `/etc/fstab` line for its UUID through the guest-local ssh, and installs the LaunchDaemon `org.nixos.darwin-store` that mounts it at boot;
     - creates the group `nixbld` at gid 350 and the users `_nixbld1`–`_nixbld32` from uid 351, the ids nix-darwin checks (`ids.uids.nixbld`, `ids.gids.nixbld`);
     - unpacks that Nix's closure from stibnite's store through `tart exec -i`, registers it with `nix-store --load-db`, fed by `nix-store --dump-db` on stibnite, and checks it with `nix-store --verify --check-contents`;
     - writes `/etc/nix/nix.conf`, points `/nix/var/nix/profiles/default` at that Nix, and starts the `org.nixos.nix-daemon` LaunchDaemon. Each run moves that `nix.conf` to `/etc/nix/nix.conf.before-nix-darwin` once its closure is in, because nix-darwin's activation refuses an `/etc` file it does not recognise;
     - verifies `nix --version` against that Nix's version, and `nix store ping` as root and as `admin`.
  7. Adds the run cache's public key, generated at bake and kept beside the base outside the repository, to `trusted-public-keys`.
  8. Seeds the store with the closure common to the test configurations: their toplevels' intersection at the current revision.
  9. Runs `sync; shutdown -h now` in the guest and waits for the VM to stop, then starts it with `--no-graphics --suspendable`, waits for `tart exec true`, and suspends.

  The base is named `vanixiets-darwin-base`. nix-darwin is never baked; each test activates it from its own closure.

  **Registry.** The bake pulls the pinned digest from `ghcr.io/cirruslabs/macos-tahoe-vanilla` directly. The fleet does not copy the image to a registry of its own and does not redistribute it under the fleet's account. The plan rests on Cirrus keeping that digest; if Cirrus removes it, a newer digest is pinned and the base is baked again.

  **Manifest.** The source digest, the Cirrus reference, the agent's revision and the Nix store path are literals in `modules/vm-tests/darwin/base.nix`. The bake writes them, the seed's toplevels, the key's fingerprint, the base's MAC address from its `config.json`, the Nix store container's size and the system container's free space into `manifest.json` beside the base. The system container holds the homes, `/var` and the guest's temporary files, where the test-account reset cases write. A run refuses, naming both values, when the manifest's digest, agent or Nix differ from the revision's, when `tart list` shows no base, or when the base's MAC differs from the manifest's.
- **Rationale**:
  - System Integrity Protection stays on, as on every Mac in the fleet. TCC and the protected home locations then behave as they do on stibnite (A567), which is what the reset test exists to catch.
  - Nothing else is installed but what `exec` and the tests need.
  - With no nix-darwin generation in the base, each run's activation is nix-darwin's first, the case no host can test again once activated (D8).
  - Suspending skips the boot (A569). The seed keeps the per-run delta to the tests' own paths.
  - The agent as a root daemon in `--run-rpc` mode serves `exec` before any login, which the restart cases need. Cirrus's own layout serves it only from a LaunchAgent in admin's desktop session (A582).
- **Boundary**: vendored-versus-first-party. The image is vendored and pinned by digest, not a store path: it is 24 GB in Tart's own registry layout, its disk must be writable, and the saved state is bound to stibnite (A580). The agent is vendored source built by us. The bake and its manifest are first-party.
- **Alternatives considered**:
  - `ghcr.io/cirruslabs/macos-tahoe-base` (`sha256:65c3133a633fda8753cf1f71f2d55727792d534a2125b0032466563dcc8e58fd`, 27.07 GB) has System Integrity Protection disabled by its CI (`.github/workflows/base.yml:99-109`). It also carries Homebrew and a CI toolchain, the GitHub Actions runner, rows written into admin's TCC database, and `/Users/runner` symlinked to `/Users/admin`, which is our test account's name (`templates/base.pkr.hcl:51-204`).
  - An image of our own from Apple's IPSW (`tart create --from-ipsw` and a copy of Cirrus's key-typed Setup Assistant template): it matches stibnite's macOS version exactly and keeps Gatekeeper on, and the IPSW could be a fixed-output store path. It costs about an hour per rebuild, and the key-typed script breaks whenever Apple changes a setup pane (Open Question 7).
  - Updating the vanilla image to 26.7.1 inside the bake: the version would depend on the day of the bake.
  - Baking nix-darwin in: loses the first-activation case.

### D4: `TartMachine` implements nixpkgs' `BaseMachine` over `tart exec`

- **Choice**: the app imports `test_driver` from the pin's `nixos-test-driver` and subclasses `BaseMachine` (`nixos/lib/test-driver/src/test_driver/machine/__init__.py:381-457`; `_execute` at :1001-1008, nixpkgs `bd5b7d01`).
  - **Starting and stopping.**
    - `start` resumes the clone with `tart run --no-graphics` and waits for `tart exec true`.
    - `shutdown` and `wait_for_shutdown` use `tart stop`.
    - `is_up` uses `tart list`.
    - `requires_sync` returns false.
  - **The command environment.**
    - `tart exec` has no user, environment or working-directory flags, so every command runs as root in the agent daemon's launchd environment (A582). M6 read that environment: account `root`, `PATH=/usr/bin:/bin:/usr/sbin:/sbin`, `HOME` unset, working directory `/`, the same after a resume and after a cold boot with no login.
    - `_execute` therefore runs `tart exec <clone> /bin/bash -c '<prelude>; <cmd>'`, whose prelude exports `PATH=<nix profile>:/usr/bin:/bin:/usr/sbin:/sbin` and `HOME=/var/root`, changes to `/`, sets an `EXIT` trap that prints a newline and then `__dvt_exit=<status>` to stderr, and runs `set -euo pipefail`. The leading newline keeps a stderr line without its own newline from swallowing the marker. `_execute` takes the status from the marker's line, raises when it is missing, returns `(status, stdout)` and logs the rest of stderr. `tart exec`'s own status cannot tell a stream that ended without the guest's exit event, which reads as 0, from the guest's result (A570).
    - A step that must run as an account says so with `sudo -u <account> -H` in its command.
  - **New methods.**
    - `wait_for_launchd(label, domain="system")` retries on `launchctl print <domain>/<label>`. It fails at once when the job's `last exit code` is non-zero and it is not running.
    - `restart()` runs `shutdown -r now` (already root, no `sudo`) without checking the status. It waits until `tart exec` fails and then succeeds again, and logs the gap.
  - **Inherited.** `succeed`, `fail`, `wait_until_succeeds`, `wait_until_fails`, `wait_for_file` and `wait_for_open_port` are used unchanged.
  - **Raising.** The inherited systemd helpers (`systemctl`, `wait_for_unit`, `get_unit_info`, `get_unit_property`, `require_unit_state`, `start_job`, `stop_job`) and the display methods (`send_key`, `send_chars`, `screenshot`, `wait_for_x`, `wait_for_window`, `get_screen_text`) raise `NotImplementedError` naming the darwin replacement or "no display", so a script ported from a NixOS test fails loudly.
- **Rationale**:
  - `tart exec` passes the guest's exit status through (A570) and needs no network.
  - Reusing the driver keeps one assertion vocabulary across NixOS and darwin tests.
  - The driver's retry, one attempt a second until the timeout (`machine/__init__.py:208-248`), carries over.
- **Boundary**: vendored-versus-first-party. `BaseMachine` is an internal class of the vendored driver, not a public API. D12's `darwin-vm-test-driver` check runs `TartMachine` against a stub `tart` in the darwin sandbox, so a pin bump that changes the abstract surface fails a check rather than a hand run.
- **Alternatives considered**:
  - SSH: Local Network privacy blocks Nix-built clients (A575), and it needs keys.
  - A fork of the driver: drifts from the NixOS side.

### D5: boot avoidance by resume, real restarts only where a case needs one

- **Choice**: each run clones the base, then resumes the clone.
  - **One guest at a time.** Before cloning, the app refuses when `tart list` shows any running macOS guest, naming it.
    - Apple's licence allows two (A571), and Virtualization.framework refuses a guest past its limit only once `tart run` is already under way (`Commands/Run.swift:578-600`).
    - Refusing first keeps a run from failing midway and keeps the second guest for the operator.
  - **Clone and resume.** The app runs `tart clone vanixiets-darwin-base dvt-<name>-<stamp>`, which carries the saved state (A568), then `tart run`, which restores it (A569).
  - **Restarts.** A case that judges boot behaviour calls `restart()` and pays one real boot.
  - **Cleanup.** A run deletes its clone at the end, and on failure keeps it only with `--keep`.
  - **Clock.** After each resume and restart, the app sets the guest's clock from stibnite's with `date -u <host time>` before any assertion (A581). It never reaches a network time server, so a clone test's clock depends on stibnite alone.
- **Rationale**:
  - Every clone of one suspended base has the same MAC address, so two at once would share a NAT lease (A568).
  - A clone test already depends on stibnite; a time server would add a second outside party.
- **Alternatives considered**: a cold boot per run, which costs a boot always rather than where a case needs one; random MAC addresses per clone, which discard the saved state (`VMDirectory.swift:223-230`).

### D6: the closure through a host cache, with an exec pipe as fallback

- **Choice**:
  1. For each run, the app starts harmonia from the pin on stibnite, bound to the vmnet gateway address (the guest's default route), port chosen free, serving stibnite's store, signing with the bake key. It refuses, starting nothing, unless that address is a private IPv4 address of one of stibnite's `bridge` interfaces, so an empty or foreign gateway never exposes the store on another interface. It stops harmonia at the end of the run.
  2. In the guest, as root: `nix copy --from http://<gateway>:<port> <toplevel>`.
  3. If the guest cannot fetch the cache's `nix-cache-info` within 10 s, the app instead sends the paths the guest lacks, as `nix-store --export | tart exec -i <clone> nix-store --import`. Those are the paths `nix path-info -r` lists.
  4. The run record holds the path taken, the bytes and the seconds.
- **No Local Network permission on stibnite.**
  - A run never answers a Local Network prompt on stibnite: answering would write a privacy grant into stibnite's own TCC database, a live step with system-level effects.
  - If M3 shows that harmonia's listener raises such a prompt, the export pipe becomes the only path. The cache path is then removed rather than kept behind a grant.
- **Rationale**:
  - Substitution moves only missing paths.
  - The guest connects out to the host on the default NAT (A574), so no host process dials the guest (A575).
  - The fallback needs neither network nor keys, at the agent channel's throughput (A570).
- **Boundary**: source-versus-delivered. The cache serves what stibnite's store holds at run time, so the app first builds the test configuration's toplevel on stibnite.
- **Alternatives considered**:
  - `nix copy --to ssh-ng://`: blocked for Nix-built `ssh` per prior art (A575).
  - A read-only virtiofs share of `/nix/store` registered with `--load-db`: unmeasured whether macOS runs ad-hoc-signed binaries from a virtiofs mount, whether the mount precedes launchd's store-path jobs, and whether it survives suspend (Open Question 5).
  - A read-write share: corrupts data (A578).

### D7: `darwinVmTests`, reduced configurations beside their scripts

- **Choice**: a per-system option `darwinVmTests.<name>`, holding `{ configuration; script; mutants; exercised; }`.
  - It is declared in `modules/vm-tests/darwin/default.nix`, beside the NixOS runtime tests, and transposed to `flake.darwinVmTests.aarch64-darwin`.
  - **`configuration`** is a nix-darwin evaluation (`inputs.nix-darwin.lib.darwinSystem`) of the fleet's darwin modules under test plus fixtures.
    - It is not an entry of `darwinConfigurations`, whose names must match the inventory (`modules/checks/machines.nix:96-97`).
    - The first-activation test's host name is the fixture `dvt`.
    - The reset test's host name is `stibnite`, so the registry's test-account record applies (D9).
  - **`mutants`** maps a mutant's name to its configuration or its replaced package.
  - **`exercised`** lists the packages a passing record names.
  - **`script`** is Python run by the app with `machine` bound to a `TartMachine`.
  - A test with no `testSizes.darwinVmTests` entry fails evaluation, naming it, as `modules/vm-tests/default.nix:42-50` does for `vmTests`.
- **Fixture host.** `modules/darwin/base-essentials.nix:59` reads `hosts.${hostName}.stateVersion` and throws for a host the registry lacks. It gains `or 4`, the value of every darwin record (`modules/lib/hosts.nix:386-457`), in the manner of `modules/darwin/test-accounts.nix:152`, so the fixture host evaluates. Every registry host keeps its own value, and its toplevel's drvPath is unchanged; the four darwin toplevels' drvPaths are compared before and after.
- **Packages.** `pkgs/by-name/darwin-vm-test/`, `pkgs/by-name/tart-guest-agent/` and `pkgs/by-name/test-account-reset-gate/` (D11) yield null off darwin. Each then needs a size-class entry only on `aarch64-darwin` (`modules/README.md:84`).
- **Rationale**:
  - A reduced configuration keeps the delta small (D3) and the cause of a failure narrow.
  - Using the fleet's own modules, not copies, means a module change reaches the test.
  - `vm-tests/` is already the directory `modules/README.md:41` and :46 name for runtime tests.
- **Boundary**: first-party. Fixture values (secrets, uids, resolver zones) are test-only and never reach a host.
- **Alternatives considered**: a real host's toplevel, 30.5 GiB for stibnite (measured); a new top-level `darwin-vm-tests/` directory, which `modules/README.md` would have to add to its exceptions.

### D8: `darwin-first-activation-reboot`

- **Configuration**: host `dvt`, the darwin base parts with no Homebrew, casks or GUI parts, plus:
  - `test-accounts` with a fixture test account `dvttest`;
  - the uid preflight with a fixture recorded account;
  - `sops-boot-install` with a fixture home whose secret is encrypted to a fixture age key, delivered into the clone's home before activation;
  - `resolver-reload` with two fixture zones;
  - `launchd-wait4path` covering a daemon whose program is a store path.
- **Activation context.** Every activation in this test runs through the guest-local ssh as `admin` with `sudo -n`, the context of the path it stands for: an operator's `sudo` activation (`darwin-rebuild switch`, `just activate`) in a terminal or an ssh session, which holds Full Disk Access through sshd. M7 found that a first activation through `tart exec`, the context of a root LaunchDaemon without Full Disk Access and so of comin on nix-darwin, is denied the link `/etc/pam.d/sudo_local`; that is recorded against comin in `converge-fleet-to-main-by-pull` (A588), and this test does not stand for comin-driven activation. The restart cases' boot-time `org.nixos.activate-system` runs as launchd starts it, which is the boot path every Mac takes.
- **Cases, in order**:
  1. Activate through the guest-local ssh. It exits 0. `/etc` holds nix-darwin's links, and the stock shell files are moved aside.
  2. `dscl` shows each declared account at its recorded uid. `dvttest` is not in `admin`.
  3. Restart.
  4. `wait_for_launchd("org.nixos.activate-system")` exits 0. Each `org.nixos.*` daemon is running or exited 0. The home's secret is on its RAM disk with no login.
  5. Activate, through the guest-local ssh, a variant whose second zone's flags differ. `scutil --dns` shows the new flags with no manual touch.
- **Mutants**, each a variant configuration that must fail its own case:
  - a recorded uid plus one: case 1 fails before any change, naming the account;
  - the touch removed from `resolver-reload`: case 5 fails;
  - the boot-time install daemon removed: case 4's secret is absent;
  - the `wait4path` prefix removed from the store-path daemon: kept only if it fails in a clone (A579), otherwise dropped with the measurement recorded.
- **Rationale**: these are the four failures recorded in module headers, plus the nix-darwin #1792 symptom (launchd refusing `activate-system`), and none is visible before activation or restart.

### D9: `darwin-test-account-reset`, the logged-out cases, with the fleet's own reset

- **Configuration**:
  - Host name `stibnite`.
  - The `test-accounts` part, which declares `runner` at uid 502 from the registry, and runner's standalone home.
  - The fleet's own `packages.aarch64-darwin.test-account-reset`, unchanged.
    - That package embeds `flake.lib.testAccounts` (`pkgs/by-name/test-account-reset/package.nix:20`).
    - It refuses any account, uid or `LocalHostName` its records do not hold (`test-account-reset.sh:41-46`).
    - A fixture account on a fixture host would therefore test a different program.
  - **Off the network while named stibnite.** Before the cases, the script runs `ifconfig en0 down` and only then sets the clone's `LocalHostName` to `stibnite` with `scutil --set`. `tart exec` runs over the virtio socket (A570), so the clone keeps answering, and it never advertises `stibnite.local` on stibnite's network. The interface stays down until the clone is deleted.
- **The incident assertion.**
  - **Why not a snapshot.** Reading a TCC database needs Full Disk Access even as root (A583), so a snapshot of TCC rows would fail or pass vacuously.
  - **Why no seeded grant.** A grant seeded for `admin` lives in admin's own TCC database. The incident's lost grants were system-tccd classes (Accessibility, Input Monitoring, Full Disk Access; A567), which no script can seed with System Integrity Protection on. A `tccutil` call run as `runner` would not show against admin's grant, so such a grant would prove nothing.
  - **What is asserted.** The evidence A567 used, alone: `log show --start <run start> --predicate 'eventMessage CONTAINS "TCCAccessReset"'` returns no entry for the run. A match on `process == "tccd"` alone would also catch every routine tccd line.
- **Cases**:
  1. Record the run's start time, `admin`'s preference-domain names (`sudo -u admin defaults domains`) and `admin`'s top-level home listing (`ls -A /Users/admin`).
  2. As `runner` (`sudo -u runner -H`), logged out, the reset refuses:
     - another account: run as `admin`;
     - another host: `LocalHostName` set to `argentum`, then back to `stibnite`;
     - an unknown application;
     - a path in a protected location.
     Each refusal is named.
  3. `app raycast` and then `home` complete.
  4. The log query of the run returns no `TCCAccessReset` entry. `admin`'s preference-domain names and top-level home listing equal case 1's. runner's home holds only the keep-list and what the reset lists as left.
- **Mutant**: the reset package with `tccutil reset All` added, as `mutants.tccutil`. It must fail case 4 on the log query, which is the incident reproduced inside a clone (A583 records that the mutant produces the line).
- **Deferred**: the logged-in refusal and the running-application refusal, which need a desktop session as `runner`.

### D10: classes and measurement

- **Choice**:
  - **Declared at once, measured later.** `testSizes` gains a `darwinVmTests` kind (`modules/checks/test-sizes.nix`). Each test is declared `medium` with `measured = false` when it is added (tasks 6.1 and 7.1), as the size policy declares any runtime test with no run. No evaluation throws while it is unmeasured.
  - **The structural check covers them.** `checks/test-size-classes.nix:83` compares only the Linux `vmTests`; it gains `darwinVmTests` on `aarch64-darwin`.
  - **Six measurements**, run with `tart` directly in a clone of the source image before either test lands:
    - M1: resume-to-exec and restart-to-exec;
    - M2: the NAT lease and the clock after resume;
    - M3: harmonia throughput, guest from host, and whether the host listener raises a Local Network prompt, which is never answered (D6);
    - M4: `tart exec -i` throughput;
    - M5: each configuration's closure delta against the seeded base;
    - M6: with `/etc/kcpassword` and `autoLoginUser` removed in the measurement clone, whether the agent as a root `--run-rpc` daemon answers `tart exec` after resume and after a cold boot, and the `id -un`, `PATH` and `HOME` it reports. The fallback is Cirrus's LaunchAgent layout under admin's automatic login (A582).
  - **Each first measured run sets its test's class**, with `measured = true` (tasks 6.2 and 7.2).
  - **The timer.** The app arms a timer at the class limit when the clone resumes and stops it after the last assertion; closure transfer and restart are inside it. It raises an exception no `except Exception` in a script or the driver catches. When it fires, the app stops and deletes the clone and exits non-zero, and the row records the script time up to then, since `RuntimeTestCostDrift` reads only rows whose `script_ms` is set (`modules/nixos/fleet-alert/rules.nix:776`).
- **The sandbox exception.** A clone test reaches outside any build sandbox: Tart and Virtualization.framework, a harmonia listener on stibnite, and stibnite's clock. This is recorded as the clone tests' exception to the size policy's rule that a runtime test is a derivation, and it is why D1 makes them an app.
- **Rationale**:
  - The size policy judges a runtime test on its script.
  - A restart is part of what D8 proves, so it is script.
  - The closure transfer depends on the cache, like a NixOS test's node builds (`modules/vm-tests/default.nix:4-11`). It is recorded beside the time and, being inside the timer, bounded but not classed (Open Question 2).

### D11: the rule, the records, and the gated reset

- **Records.**
  - The app creates `/Users/Shared/vanixiets` with mode 0755, owned by stibnite's operator account (`flake.lib.hosts.stibnite.deployUser`, `crs58`), and refuses to run if it exists with another owner or a looser mode.
  - Each run writes one row to `/Users/Shared/vanixiets/darwin-vm-test/runtime-test-result.jsonl`.
    - The row has `devloop.runtime_test_result`'s columns (`modules/clan/services/otel-collector/schema.nix:521-538`): `host`, `test`, `revision`, `drv_path`, `class`, `limit_s`, `outcome`, `script_ms`, `build_ms` and `finished_at`.
    - Two columns are filled as follows. `drv_path` holds the test configuration's toplevel output path; the column name is the table's. `build_ms` holds the closure transfer.
  - A passing run also writes `/Users/Shared/vanixiets/darwin-vm-test/passed/<test>/<output-hash>.json` for the toplevel and for each `exercised` package, keyed by output path. It holds the output path, the outcome, the revision, the base manifest, the closure path taken and the row.
  - The directory is readable by every account. The reset runs as logged-out `runner`, and a whole-home reset empties runner's home, so records cannot live in any account's home.
- **Into the telemetry store.**
  - `modules/lib/otel-collector-darwin.nix` hardcodes the `deploy-record` receiver (:202-285). It gains a record-files argument of the shape NixOS's `vanixiets.otelCollector.devloopRecordFiles` has (`modules/clan/services/otel-collector/agent.nix:462-523`): a name mapped to `{ file; table; }`. Each entry renders its `file_log`, its `resource/devloop-<table>` processor and its `logs/devloop-<table>` pipeline. `deploy-record` becomes the default entry.
  - stibnite's collector fragment sets `runtime-test-result` to the row file into `devloop.runtime_test_result`, as pyrite's weekly run ships its file (`modules/nixos/enormous-tests.nix:66-68`).
  - `checks.x86_64-linux.otel-collector-darwin` gains a clause that stibnite's rendered configuration holds the receiver with exactly the table's columns kept, and a mutant dropping a column that fails only that clause.
  - `devloop-ingest` is not re-run. The NixOS receivers and the ingress are unchanged, and the ingress's `routing/logs` already routes every devloop table by its `vanixiets.table` attribute (`modules/clan/services/otel-collector/ingress.nix:181-185`), `runtime_test_result` included.
  - `RuntimeTestCostDrift`'s summary (`modules/nixos/fleet-alert/rules.nix:779`) says "pyrite's weekly run". It is reworded to "its newest recorded runs" so that it reads true for clone tests.
  - The receiver is the only change to stibnite's configuration. The summary's new wording changes the fleet-alert host's configuration, and no alert's query or threshold.
- **The gated reset.**
  - `apps.test-account-reset` (`modules/apps/test-account-reset.nix:8`) itself becomes the gate, in a clean cutover with no second name. Its program is `pkgs/by-name/test-account-reset-gate/`, which has the fleet's `test-account-reset` output path built in.
  - It execs the reset with its arguments only when all of the following hold:
    - `/Users/Shared/vanixiets` and the record file are owned by the operator account;
    - the record `passed/darwin-test-account-reset/<that output's hash>.json` exists;
    - the record's output path equals the built-in one;
    - the record's outcome is `passed`.
  - Otherwise it refuses, naming the path and `just host darwin-vm-test darwin-test-account-reset`.
  - `just host test-account-reset-app` and `just host test-account-reset-home` keep running `.#test-account-reset`. The check is logic, so it lives in the package, not the recipe (`modules/README.md:83`).
  - The clone test runs `packages.aarch64-darwin.test-account-reset`, the ungated program, directly.
- **The rule.**
  - It is stated in the repository-overview agent-context fragment and in `modules/README.md`: no live step with system-level effects runs on a person's Mac (stibnite, argentum, rosegold, blackphos) before it has passed in a clone.
  - A task whose verification is such a live step cites the passing record.
  - A system-level effect is one that reaches beyond the acting account's own home, preferences and keychain: another account, privacy grants, the system's accounts and groups, launchd's system domain, `/etc`, the boot.
- **Rationale**:
  - The reset is the live step the incident came from. The gate checks the exact output it will run, and the reset package stays runnable in a clone.
  - The owner check keeps `runner` from writing a passing record for the reset it is about to run. It does not stop `crs58`, or an agent working as `crs58`, from writing one, and that boundary is intended. A record is evidence that the operator account recorded a passing run, not proof that the run took place.
  - Rows in the table's schema let one alert judge all runtime tests.
- **Alternatives considered**:
  - A check inside the reset program: it would also refuse in the clone.
  - A second app name beside `test-account-reset`: two names for one live step, one of them ungated.
  - Records keyed by drvPath: a rebuilt but identical output would lose its record, and the gate knows outputs, not derivations.
  - Holding `darwin-rebuild` behind a record: it is the deploy path for every Mac, which this slice does not cover beyond the reduced configuration.

### D12: two gated checks on `aarch64-darwin`

- **Choice**:
  - **`checks.aarch64-darwin.darwin-vm-test-evaluates-<name>`** is a `writeText` with its context discarded, as `modules/checks/vm-test-evaluates.nix:119-130` does. It holds the drvPaths of:
    - the test configuration's toplevel;
    - every mutant's toplevel;
    - every `exercised` package, the reset's included.
    There is one check per test, keyed by name, each with a `testSizes.checks` entry beside it. A mutant whose drvPaths equal the test's throws, naming it, since the script could not fail on it.
  - **`checks.aarch64-darwin.darwin-vm-test-driver`** byte-compiles each test's script. It then runs `TartMachine`'s unit cases in the build sandbox against a stub `tart` on `PATH`, covering:
    - exit status passed through, and a `tart exec` that ends without the guest's status raising;
    - stdout returned and stderr logged;
    - `succeed` raising on non-zero;
    - `wait_for_launchd` parsing a running job, an exited job and a missing label;
    - `restart()` waiting out a stub outage;
    - the inherited systemd and display helpers raising;
    - the guest-count refusal;
    - the class timer firing;
    - the closure transfer taking `cache` or, when the stub cache does not answer within the probe, `exec-pipe`, sending nothing to a guest that holds the closure, and leaving no harmonia running;
    - a missing or stale manifest refused, naming both values, before any `tart` call;
    - the `run` and `bake` arguments;
    - the store volume's `/etc/fstab` line written through the guest-local ssh, the stub refusing, as macOS does, a write to `/etc/fstab` sent through `tart exec` itself;
    - the Nix store's container refused on any disk layout but the source image's, before any partition is added, and failed when it comes out more than 1 GB short of the free space;
    - the automatic login removed through the guest-local ssh, and the no-login check failing while an account holds the console.
- **Rationale**: a configuration or mutant that stops evaluating, a script with a syntax error, and a pin bump that breaks the driver all fail a pull request without any VM.

### D13: what stays out, and why

- **Desktop-session tests** (Dock, Raycast seeds, Zen profile guard, secure-input watch, the reset's logged-in and running-application refusals): they need a GUI login as a specific account. Tart's guest provisioning API, which can log an account in automatically, needs macOS 27 on host and guest (`Commands/Run.swift:311-331`), and TCC grants cannot be scripted with System Integrity Protection on.
- **Homebrew casks**: gigabytes downloaded per run.
- **comin**: no darwin host enrolled (`modules/lib/fleet-convergence.nix:39`).
- **Multi-node**: one MAC address per suspended base (A568) and two guests at most (A571).
- **virtiofs store share**: three unmeasured unknowns (D6).
- **macOS 27 on stibnite**: not needed for either test; nix-darwin #1792 is still open.

## Risks / Trade-offs

- [Risk] A resumed clone's NAT lease or clock is wrong (A581). → Mitigation: M2 measures both. D5 syncs the clock before time-dependent cases, and the app renews the lease with `ipconfig set en0 DHCP` if `tart ip` fails.
- [Risk] The host listener meets a Local Network prompt on stibnite. → Mitigation: M3 measures it. The exec-pipe fallback needs no network. The documented exemption (`AllowedEthernetLocalNetworkAddresses`, Tart `docs/faq.md:86-89`) is an operator choice recorded in Open Question 6, not part of this change.
- [Risk] The base differs from the fleet's Macs: it runs macOS 26.6.2 against stibnite's 26.7.1, has no FileVault, and Gatekeeper may stay off if `spctl --global-enable` needs a confirmation the bake cannot give. → Mitigation: the bake reads back `sw_vers`, `fdesetup status`, `spctl --status` and `csrutil status` into the manifest, and every record carries them. A test whose outcome could depend on one of them names it in its trust boundary. An exact match is Open Question 7.
- [Risk] Cirrus removes the pinned digest from its registry, and no new base can be baked from it. → Mitigation: an existing base keeps working, since runs clone it from `~/.tart`. A newer digest of `macos-tahoe-vanilla` is pinned, A573 is re-read against it, and the base is baked again. Copying the image to a registry of the fleet's own would remove this risk but would redistribute Cirrus's image under the fleet's account, which the fleet does not do.
- [Risk] The root daemon form of the guest agent does not serve `exec` (A582). → Mitigation: M6 decides it before the bake is written. The fallback is Cirrus's LaunchAgent layout, with restart cases waiting for admin's automatic login.
- [Risk] A clone's boot differs from a Mac's (store volume timing, FileVault, hardware), so a passing restart case does not cover a person's Mac (A579). → Mitigation: the interface's trust boundary says so. A wait4path mutant that cannot fail is dropped, not kept.
- [Risk] The hand install of Nix (D3 step 6) skips the installer's own checks: an existing `/nix`, a FileVault-encrypted volume, Spotlight and Time Machine exclusions, and the shell profile hooks. → Mitigation: the base is a fresh vanilla image with FileVault skipped (A573); every command reaches Nix by store path or `PATH`, not a shell profile; and the bake verifies `nix --version` and `nix store ping` as root and as `admin`, after the install and again after the cold boot before the suspend.
- [Risk] The base goes stale under the records: the bake changed and the records still name the old base. → Mitigation: each record holds the base manifest, and a run refuses a base whose manifest differs from the revision's.
- [Risk] `BaseMachine` changes at a pin bump. → Mitigation: `darwin-vm-test-driver` (D12).
- [Trade-off] Minutes per run, never seconds; a hand-run gate before live steps, never a per-edit loop. → Accepted: the alternative is the first run on a person's Mac.
- [Trade-off] Results are not cached by Nix. → Accepted: D1; the record is keyed by store path.

## Measurements

Measured on stibnite on 2026-12-02 (local time; 2026-12-03 UTC) with Tart 2.42.0, the app's, in one clone of the pinned digest, all commands run from an ssh session into stibnite. The outputs are saved outside the repository, under `/Users/Shared/vanixiets/darwin-vm-test/measurements/20261202/`.

- **The source image (task 1.3).** `tart clone` of the digest takes 4 min 27 s and leaves 28 GB in Tart's OCI cache and a 50 GB-disk clone. In the clone, Apple's `/usr/bin/ssh` answers as `admin` 15 s after `tart run`; `sw_vers` reads 26.6.2 (25G83), `csrutil status` enabled, `spctl --status` assessments disabled, FileVault off, `/opt/homebrew` absent, `sudo -n` passwordless, `admin` logged in at the console. A573 holds.
- **M6, the agent as a root daemon (task 1.4).** With `/etc/kcpassword` and `autoLoginUser` removed, and the agent at revision `6d4bd9c7` installed only as the LaunchDaemon `org.vanixiets.tart-guest-rpc` running `--run-rpc`, `tart exec` answers 10.3 s after a cold boot and 3.0 s after a suspend and resume. Both times no account is logged in: `who` prints nothing, `/dev/console` belongs to root, no Finder runs, and it stays so 60 s later. `id -un` prints `root`, `PATH` is `/usr/bin:/bin:/usr/sbin:/sbin`, `HOME` is unset and the working directory is `/`, after the resume and after the cold boot alike. D3's daemon layout and D4's prelude stand; the LaunchAgent fallback is not needed.
- **M1, resume and restart (task 1.5).** Five resumes, `tart run` of the suspended clone to the first answered `tart exec true`: 3.07, 3.04, 3.70, 3.04 and 3.75 s. Five restarts, `shutdown -r now` through `tart exec` to the first answered `tart exec true`: 12.74, 13.78, 13.11, 11.70 and 12.02 s, `tart exec` failing from 5.1–5.4 s after the command.
- **M2, lease and clock (task 1.6).** The clone was suspended at 03:39:33 UTC and resumed at 04:40:14 UTC. During that hour, the bake's first attempt cloned the source image and started the clone for a few seconds before it refused (below), so a second VM may have taken a vmnet lease in the hour. At the first answered `tart exec`, the guest reads 03:39:33, 3,647 s behind stibnite, and stays 3,647 s behind for the next 70 s. `tart ip` answers `192.168.64.2` within 0.03 s, and the guest's `en0` keeps `192.168.64.2` from a lease of 3,600 s. D5's clock set from stibnite stands (A581); the lease needed no renewal.
- **M3, the host cache (task 1.7).** The pin's harmonia, bound to `192.168.64.1:<free port>` on `bridge100` and signing with a measurement key, serves the guest's `curl` of `nix-cache-info` in 16 ms. `nix copy --from` moves a 1.30 GB closure (38 paths, `moreutils` with its dependencies, `nix-store --verify-path` clean afterwards) in 4.52 s, 288 MB/s. No Local Network prompt appeared and the unified log holds no Local Network refusal or tccd entry for harmonia; nothing was answered (A575). The listener was stopped and its port closed afterwards. D6's cache path stands.
- **M4, the exec pipe (task 1.8).** The same 1.30 GB through `nix-store --export | tart exec -i <clone> nix-store --import` takes 7.55 s and 7.03 s, 172 and 185 MB/s, every path valid and verified afterwards: about 0.6 of M3's rate.
- **The bake's first attempts (task 5.1).**
  - At `2c05bf7a0` it refused 7 s in, after cloning and starting the base: the guest agent's store path referred to tzdata, mailcap and iana-etc, which Go's nixpkgs patches embed, and the bake copies the agent's binary alone. The agent's closure is now only itself (`allowedReferences = [ ]`).
  - At `791801933` it stopped 24 s in, in D3 step 6: appending the store volume's line to `/etc/fstab` through `tart exec` fails with "Operation not permitted". The kernel logs `System Policy: deny(1) file-write-create /private/etc/fstab`, and `file-write-data` once the file exists; `/usr/sbin/vifs` run the same way is denied too. The same append through Apple's `ssh` as `admin` with `sudo` succeeds, and `/etc/synthetic.conf` and `/Library/LaunchDaemons` accept writes through `tart exec`. tccd names the cause: for the write through `tart exec` it handles `kTCCServiceSystemPolicyAllFiles` (Full Disk Access) from `/usr/local/libexec/tart-guest-agent` as "Denied (Service Policy)", the service allowing no prompt, and records the denial; for the write through `ssh` it handles the same service from `/usr/libexec/sshd-keygen-wrapper` as "Allowed (System Set)", the grant Remote Login's full disk access for remote users gives. A command the root agent daemon runs lacks Full Disk Access, which no script can grant with System Integrity Protection on.
  - Each time the bake's cleanup stopped and deleted the base and removed its key, and `tart list` showed only the source image afterwards.
- **The bake at `9093d371be` (task 5.1).** Run from an export of that revision as `just host darwin-vm-test-bake`, over ssh into stibnite, it completes in 80 s and leaves `vanixiets-darwin-base` suspended, with a 100 GB disk and 26 GB on stibnite's disk.
  - Its own checks pass:
    - `tart exec` answers 5.8 s after the agent's install;
    - the guest-local ssh answers, with `sshd -T` reading `passwordauthentication no` and `kbdinteractiveauthentication no`;
    - network time reads Off;
    - the `/etc/fstab` line is written through the guest-local ssh;
    - `nix-store --verify --check-contents` is clean after the load;
    - `verify_nix` passes after the install, and again after the cold boot, when `tart exec` answers in 16.6 s.
  - The manifest holds:
    - the digest `sha256:eeec54bf…d596e34640` and the Cirrus reference;
    - the agent `s5340lac…-tart-guest-agent-0.15.0-unstable-2026-09-23` at revision `6d4bd9c7`;
    - the Nix `p959r3d9…-nix-2.35.6`;
    - the cache key `vanixiets-darwin-base-1`, fingerprint `818653b9…aa005ec5`;
    - the MAC `72:76:f4:5e:d8:14`;
    - `sw_vers` 26.6.2 (25G83), `csrutil` enabled, `spctl --status` assessments enabled, `fdesetup` FileVault off;
    - an empty seed, since no clone test is declared at that revision.
  - In a clone of it:
    - `tart exec` answers 9.1 s after the resume;
    - `nix --version` prints 2.35.6;
    - `csrutil` reads enabled and `spctl --status` assessments enabled;
    - `/opt/homebrew` and `/run/current-system` are absent;
    - the guest-local ssh reaches `admin` and `sudo -n` runs as root;
    - sshd refuses a login without a key;
    - `/nix` is mounted from the fstab line's volume;
    - `date -u` sets the clock through `tart exec`, the clock reading 27 s behind stibnite before the set;
    - no System Policy denial is logged.
  - Two points fall short of D3 and the interface, so task 5.1 stays open:
    - **Automatic login.** The base keeps the source image's automatic login as `admin`: `/etc/kcpassword` and `autoLoginUser` are present, and after a restart `admin` holds the console when `tart exec` first answers, 19.4 s after the command. So a clone cannot show `tart exec` answering before any login, which the interface scenario `A fresh bake` asks for. M6 showed it only with both removed.
    - **Disk growth.** The disk does not grow: `tart-guest-agent --resize-disk` logs a warning and exits 0 ("failed to resize partition disk0s2 … -69519: … a gap is required in your partition map"), and the APFS container stays 44.1 GB on the 100 GB disk, with 18 GB free.
  - The disk's layout and what may change it, read in throwaway clones of that base:
    - `diskutil list disk0` shows the ISC container `disk0s1` (524 MB), the system's APFS container `disk0s2` (44.1 GB), the `Apple_APFS_Recovery` container `disk0s3` (5.4 GB), then 50.0 GB free.
    - Through the guest-local ssh with `sudo -n`, `diskutil eraseVolume free free disk0s3` and `diskutil apfs deleteContainer disk2` are refused: "This operation is not allowed because the given disk is an APFS Recovery Physical Store" (or Container), "You can override this by running `csrutil disable` from the Recovery OS". `diskutil apfs resizeContainer disk0s2 0` then fails with -69519 again.
    - Through `tart exec`, `diskutil addPartition disk0s3 APFS <name> 0` succeeds and makes a 49,999,998,976-byte container `disk0s4` after the recovery container, 39 kB short of the free space. Its volume unmounts, remounts at another path and takes ownership through `tart exec`.
- **The bake at `b5a96d9c11` (task 5.1).** It stopped 54 s in, when `diskutil addPartition disk0s3 APFS 'Nix Store' 0` through `tart exec` failed after 30 s with "-69822: Couldn't rediscover disk after operation". The cleanup deleted the base and its key.
  - In a throwaway clone of the source image enlarged to 100 GB, `diskutil verifyDisk disk0` reports "-69661: The partition map needs to be repaired because it is too small for its container disk".
  - Through `tart exec`, `printf 'y\n' | diskutil repairDisk disk0` repairs it; `verifyDisk` then passes, and `addPartition` makes the 49,999,998,976-byte container.
  - The earlier probe passed only because it ran in a clone of the base baked with `--resize-disk`, which had run that repair before its own resize failed.
  - Before and after the repair, in another such clone, `diskutil list -plist disk0` reports the same: disk 100,000,000,000 bytes, partitions of 524,288,000, 44,107,001,856 and 5,368,672,256 bytes, so 50,000,037,888 bytes free after the recovery container. The layout read therefore does not show the map's problem, and the bake checks the container against a floor from the sizes it set as well. `tart get` reports the image's disk as 50 before `tart set` and 100 after.
- **The bake at `4ed912856a` (task 5.1).** Run from an export of that revision as `just host darwin-vm-test-bake`, over ssh into stibnite, with `tart list` showing only the source image beforehand, it completes in 84 s and leaves `vanixiets-darwin-base` suspended, with a 100 GB disk and 26 GB on stibnite's disk.
  - Its own checks pass, in this order:
    - `tart exec` answers 5.8 s after the agent's install;
    - the guest-local ssh answers, with sshd taking keys only;
    - Gatekeeper is on, network time is off, and the automatic login is removed;
    - the partition map is repaired and verified (1.3 s together) before `diskutil list -plist disk0` is read and the layout accepted;
    - `diskutil addPartition` makes the store container in 1.0 s;
    - `nix-store --verify --check-contents` is clean after the load;
    - `verify_nix` passes after the install and after the cold boot, when `tart exec` answers in 11.6 s with no one logged in.
  - The manifest holds:
    - the digest `sha256:eeec54bf…d596e34640` and the Cirrus reference;
    - the agent `s5340lac…-tart-guest-agent-0.15.0-unstable-2026-09-23` at revision `6d4bd9c7`;
    - the Nix `p959r3d9…-nix-2.35.6`;
    - the cache key `vanixiets-darwin-base-1`, fingerprint `af5e1b7e…5eac4ec1`;
    - the MAC `72:76:f4:5e:d8:14`;
    - `nixContainerBytes` 49,999,998,976: 38,912 bytes short of the 50,000,037,888 free, and above the floor of 49,000,000,000 (100 GB requested, 50 GB from the image, 1 GB margin);
    - `systemContainerFreeBytes` 19,319,799,808;
    - `sw_vers` 26.6.2 (25G83), `csrutil` enabled, `spctl --status` assessments enabled, `fdesetup` FileVault off;
    - an empty seed, since no clone test is declared at that revision.
  - In a clone of it:
    - `tart exec` answers 5.1 s after the resume with no one logged in: `who` empty, `/dev/console` owned by root, no Finder;
    - `/etc/kcpassword` and `autoLoginUser` are absent;
    - `nix --version` prints 2.35.6, `csrutil` reads enabled, `spctl --status` assessments enabled;
    - `/opt/homebrew` and `/run/current-system` are absent;
    - the guest-local ssh reaches `admin`, and `sudo -n` there runs as root;
    - network time reads Off, `sshd -T` reads `passwordauthentication no` and `kbdinteractiveauthentication no`, and a login without a key is refused;
    - `disk0` holds `disk0s1` ISC, `disk0s2` APFS 44.1 GB, `disk0s3` the recovery container 5.4 GB, and `disk0s4` the 50.0 GB store container, mounted at `/nix` from its fstab line;
    - `date -u` sets the clock through `tart exec`, the clock reading 23 s behind stibnite before the set;
    - after a restart, `tart exec` answers 13.5 s after the command with no one logged in, still so 30 s later, with `/nix` mounted and `nix --version` answering;
    - no System Policy denial is logged.
  - The clone was deleted afterwards.
- **M7, the activation context (task 5.4).** D8's reduced configuration does not exist yet (task 6.1), so the stand-in is a nix-darwin evaluation, built outside the repository at `0256633a01`, of host `dvt` with the base parts `base-essentials`, `base-etc-hosts`, `base-keyboard`, `base-launchd-wait4path`, `base-nix-settings`, `base-pmset`, `base-resolver-reload`, `base-sshd-declaration` (`declaredSshd.serving = true`), `base-system-defaults` and `base-nix-package`. That is D8's base without `test-accounts`, the uid preflight, `sops-boot-install` or fixture zones. Its toplevel is 1.95 GB in 220 paths, sent through `tart exec -i` in 20.5 s. Three clones of the base ran in turn, one guest at a time. Each moved `/etc/nix/nix.conf` aside through `tart exec` and ran the toplevel's `activate`; the third also set `/nix/var/nix/profiles/system` first, as a deploy does. The second ran a copy of `activate` without `set -e` to see every step past a failure, but that copy stops at nix-darwin's own "Unexpected files in /etc" check before any write, so it shows nothing.
  - **Through `tart exec` as root (a root LaunchDaemon without Full Disk Access, comin's context).**
    - The first activation stops in "setting up /etc...": `ln: failed to create symbolic link '/etc/pam.d/sudo_local': Operation not permitted`, exit 1.
    - tccd handles `kTCCServiceSystemPolicyAllFiles` from `/usr/local/libexec/tart-guest-agent` as "Denied (Service Policy)" at that moment.
    - Before it, the activation creates `/run` through `/etc/synthetic.conf`, updates group `nixbld`, sets up users and `/Applications/Nix Apps`, applies patches, links `/etc/bashrc`, `/etc/nix/nix.conf` and `/etc/sudoers.d/10-nix-darwin-extra-config`, and moves `/etc/bashrc` aside. `/etc/zshrc`, `/etc/zprofile` and `/etc/zshenv` are not yet linked.
    - Once that one link is created through the guest-local ssh, a second activation through `tart exec` exits 0. It links `/etc/zshrc`, `/etc/zprofile` and `/etc/zshenv` with the stock files moved aside, writes system defaults, creates and reloads the `org.nixos.activate-system` and `org.nixos.nix-daemon` LaunchDaemons with `launchctl`, configures time, networking, the application firewall, `/etc/hosts`, power and keyboard, and sets nvram.
    - After a restart, `org.nixos.activate-system` exits 0 and `org.nixos.nix-daemon` runs.
  - **Through the guest-local ssh as `admin` with `sudo -n` (an operator's context).** The first activation completes, exit 0, in 12.2 s, with every link above, `/etc/pam.d/sudo_local` included, and the same later steps. tccd logs no denial, and re-activating also exits 0.
  - Not read, because the stand-in configuration exercises none of them: `/etc/shells`, `chsh`, and account creation by `dscl` beyond the build users. Task 5.4 stays open until D8's configuration (task 6.1) is activated the same two ways.
  - Each clone was deleted afterwards.

## Migration Plan

One host change: stibnite's darwin collector gains the `runtime-test-result` file receiver (D11). It takes effect at stibnite's next deploy, which follows the merge as task 8.3. Until then, rows accumulate in the file and the collector reads it from the beginning once deployed. `RuntimeTestCostDrift`'s reworded summary reaches magnetite at its next deploy.

The order of landing is:

1. Measurements M1–M6 (tasks group 1), outside the repository.
2. The app, the driver and its check.
3. The bake.
4. `darwin-first-activation-reboot`.
5. `darwin-test-account-reset` and the gated `test-account-reset` app.
6. The docs, the fragment and stibnite's collector receiver.

Rollback:
- Revert the change, and deploy stibnite to drop the receiver.
- `tart delete vanixiets-darwin-base` and removing `/Users/Shared/vanixiets/darwin-vm-test/` reclaim the disk.
- The rows already in `devloop.runtime_test_result` stay, as pyrite's do.

## Open Questions

1. Should the gated `test-account-reset` app accept an override flag for an emergency reset? This design has none; an operator can run the reset package directly, which the rule forbids but nothing prevents.
2. Should the class timer exclude the closure transfer, as the NixOS timer excludes node builds? D10 keeps it inside until M5 shows its size.
3. When stibnite moves to macOS 27, desktop-session tests can use Tart's unattended login. Which comes first: the reset's logged-in refusal, or the Dock?
4. Is a two-guest multi-node test (the deployer's darwin target) worth a second suspended base?
5. Does a read-only virtiofs `/nix/store` share with `--load-db` beat substitution? It needs one experiment.
6. Should stibnite set `AllowedEthernetLocalNetworkAddresses` if M3 shows a prompt? It is a host change outside this slice.
7. When should the base be rebuilt from Apple's IPSW of stibnite's own macOS version, with Gatekeeper left on? That is option (b) of D3, at about an hour per rebuild and a key-typed setup script to maintain.
