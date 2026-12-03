## ADDED Requirements

### Requirement: The recipe and the app run only on stibnite

`just host darwin-vm-test <name>` and `just host darwin-vm-test-bake` SHALL run `apps.aarch64-darwin.darwin-vm-test` with `run <name>` and `bake`; the app SHALL invoke Tart 2.42.0, the pin's `tart` overridden to that release, by store path, and SHALL exit non-zero before invoking it on any host but `stibnite`, printing the host name.
Trust boundary: what the app observes through `tart` on stibnite; not Tart's or Virtualization.framework's correctness.

#### Scenario: On another host

- **WHEN** `nix run .#darwin-vm-test -- run darwin-first-activation-reboot` runs on argentum
- **THEN** it exits non-zero printing `argentum`, and `tart list` shows no VM it created

#### Scenario: The app's Tart

- **WHEN** the app's wrapper is read
- **THEN** every `tart` it invokes is one `tart` store path, version 2.42.0

### Requirement: A run refuses while another macOS guest runs

Before cloning, `run` SHALL list Tart's VMs and SHALL refuse, naming each running macOS guest, when any is running.

#### Scenario: The operator's guest is running

- **WHEN** `run` starts while another macOS guest is running under Tart on stibnite
- **THEN** it exits non-zero naming that guest, and creates no clone

### Requirement: The packages exist only on darwin

`pkgs/by-name/darwin-vm-test/`, `pkgs/by-name/tart-guest-agent/` and `pkgs/by-name/test-account-reset-gate/` SHALL yield null on every system but `aarch64-darwin`, and each SHALL have a `testSizes.checks` entry for its `package-<name>` check on `aarch64-darwin` only.

#### Scenario: On Linux

- **WHEN** `nix eval .#packages.x86_64-linux --apply 'p: p ? darwin-vm-test || p ? tart-guest-agent || p ? test-account-reset-gate'` runs
- **THEN** it prints `false`

### Requirement: The base source is pinned

`modules/vm-tests/darwin/base.nix` SHALL define `flake.lib.darwinVmTestBase` with:
- the source digest;
- the Cirrus reference `ghcr.io/cirruslabs/macos-tahoe-vanilla` at that digest;
- the guest agent's source revision.

#### Scenario: The source

- **WHEN** `nix eval --json .#lib.darwinVmTestBase` runs
- **THEN** it prints the digest `sha256:eeec54bfe1f076e27786c5d92b89187a05b1d109b5071eb2dcdf02d596e34640`, the Cirrus reference and the agent's revision

#### Scenario: Cirrus serves the digest

- **WHEN** `ghcr.io/cirruslabs/macos-tahoe-vanilla`'s manifest is fetched by that digest
- **THEN** the registry returns it; when it does not, a newer digest is pinned and the base is baked again

### Requirement: The bake makes one suspended base

`darwin-vm-test bake` SHALL create `vanixiets-darwin-base` from Cirrus's image at the recorded digest and install the guest agent as a root `--run-rpc` daemon, the darwin hosts' Nix, the run cache's key and a seeded store, with Gatekeeper on, network time off, no automatic login, Remote Login on for keys only with a guest-local key for `admin`, and nothing of nix-darwin; it SHALL then suspend the VM.

#### Scenario: A fresh bake

- **WHEN** the bake completes
- **THEN** `tart list` shows `vanixiets-darwin-base` suspended, and in a clone of it:
  - `tart exec` answers with no account logged in: `who` is empty, `/dev/console` belongs to root, and no Finder runs;
  - `nix --version` prints the recorded Nix's version;
  - `csrutil status` reports enabled;
  - `/opt/homebrew` and `/run/current-system` do not exist;
  - `/usr/bin/ssh` with the guest-local key reaches `admin@localhost`, and `sudo -n` there runs as root;
  - `systemsetup -getusingnetworktime` reports off, and sshd refuses passwords;
  - `/nix` is mounted from the `Nix Store` container after the recovery container, and the recovery container is still there.

### Requirement: The bake's privileged writes go through the guest-local ssh

The bake SHALL write `/etc/fstab` and remove the automatic login (`/etc/kcpassword` and `autoLoginUser`) only through `/usr/bin/ssh admin@localhost` with `sudo -n`, run from `tart exec`: a command the guest agent runs has no Full Disk Access, and macOS denies it such writes.

#### Scenario: The automatic login survives

- **WHEN** the bake's cold boot leaves an account holding the console
- **THEN** the bake fails, naming what `who`, the console's owner and Finder read, and deletes the base

### Requirement: The Nix store has a container of its own

The bake SHALL put the Nix store on an APFS container of its own in the free space after the recovery container, since macOS refuses to delete the recovery container while System Integrity Protection is on and the image's free space lies after it. It SHALL refuse any disk layout but the source image's before adding a partition, and fail when the container comes out more than 1 GB short of the free space.

#### Scenario: The disk holds another layout

- **WHEN** `diskutil list -plist disk0` shows anything but the ISC container, the system's APFS container and the recovery container, in that order
- **THEN** the bake refuses, naming the partitions it found, adds no partition and deletes the base

### Requirement: The bake records a manifest, and a run refuses a stale base

The bake SHALL write `manifest.json` beside the base, holding the digest, the agent and Nix store paths, the seed's toplevels, the key's fingerprint, the Nix store container's size, the system container's free space, and the guest's `sw_vers`, `csrutil status`, `spctl --status` and `fdesetup status`; `run` SHALL refuse before cloning, naming both values, when the digest or either store path differs from the current revision's.

#### Scenario: The Nix pin moved

- **WHEN** a revision changes the darwin hosts' Nix and `run` is started without a new bake
- **THEN** it refuses before cloning, naming the manifest's Nix store path and the revision's

### Requirement: `TartMachine` runs the test driver's commands through `tart exec` as root

`TartMachine`, a subclass of the pin's `test_driver.machine.BaseMachine`, SHALL run each command through `tart exec <clone> /bin/bash -c` with the Nix profile first on `PATH`, `HOME=/var/root`, the directory `/` and `set -euo pipefail`, and SHALL return the guest's exit status, read from the command's `EXIT` trap, and its standard output.
Trust boundary: `tart exec`'s report (A570); commands run as root in the agent daemon's environment (A582).

#### Scenario: A failing command

- **WHEN** a script calls `machine.succeed("false")`
- **THEN** it raises `RequestedAssertionFailed` naming the command and exit code 1

#### Scenario: The environment

- **WHEN** a script calls `machine.succeed("id -un; echo $HOME; command -v nix")`
- **THEN** it returns `root`, `/var/root` and a path under `/nix`

#### Scenario: The stream ends without the guest's status

- **WHEN** `tart exec` exits 0 without the `EXIT` trap's line on standard error
- **THEN** the command raises `RequestedAssertionFailed` naming it

### Requirement: `TartMachine` waits on launchd jobs and restarts

`TartMachine` SHALL add `wait_for_launchd(label, domain="system", timeout)`, which retries `launchctl print <domain>/<label>` and raises at once on a job not running with a non-zero last exit code, and `restart()`, which runs `shutdown -r now` without `sudo` and waits until `tart exec` fails and then succeeds.

#### Scenario: A job that exited with an error

- **WHEN** `wait_for_launchd("org.example.job")` runs while `launchctl print system/org.example.job` shows the job not running with last exit code 78
- **THEN** it raises at once, naming the label and 78, without waiting for its timeout

#### Scenario: A restart

- **WHEN** a script calls `machine.restart()`
- **THEN** it returns once `tart exec <clone> true` succeeds after having failed, and the log records the gap in seconds

### Requirement: `TartMachine` refuses the driver's systemd and display helpers

`TartMachine` SHALL raise `NotImplementedError` from the inherited `systemctl`, `wait_for_unit`, `get_unit_info`, `get_unit_property`, `require_unit_state`, `start_job`, `stop_job`, `send_key`, `send_chars`, `screenshot`, `wait_for_x`, `wait_for_window` and `get_screen_text`, naming the darwin replacement or that the clone has no display.

#### Scenario: A NixOS habit

- **WHEN** a script calls `machine.wait_for_unit("sshd")`
- **THEN** it raises `NotImplementedError` naming `wait_for_launchd`

### Requirement: The guest's clock is set from stibnite's

After each resume and restart, and before any further assertion, the app SHALL set the guest's clock to stibnite's UTC time through `tart exec`, and SHALL NOT contact a network time server.

#### Scenario: After resume

- **WHEN** a clone resumes from a base suspended a day earlier
- **THEN** before the first assertion, the guest's `date -u +%s` is within 2 s of stibnite's

### Requirement: The closure reaches the guest from a host cache

For each run the app SHALL start the pin's harmonia on stibnite, bound to the clone's vmnet gateway and signing with the bake's key, and run `nix copy --from http://<gateway>:<port> <toplevel>` in the guest; it SHALL stop harmonia when the run ends, and SHALL never answer a Local Network prompt on stibnite.

#### Scenario: The cache is reachable

- **WHEN** a run's guest fetches `nix-cache-info` from the host cache
- **THEN** the toplevel is valid in the guest store, the record names `cache`, and no harmonia process remains after the run

### Requirement: The closure falls back to the exec pipe

When the guest cannot fetch the cache's `nix-cache-info` within 10 s, the app SHALL stream the paths the guest lacks as `nix-store --export | tart exec -i <clone> nix-store --import`, and the run's row SHALL carry the closure transfer's time.

#### Scenario: The cache is unreachable

- **WHEN** the host cache is not reachable from the guest within 10 s
- **THEN** the toplevel is valid in the guest store through the pipe, and the record names `exec-pipe`

### Requirement: Clone tests are declared in `darwinVmTests`

A per-system option `darwinVmTests.<name> = { configuration; script; mutants; exercised; }` in `modules/vm-tests/darwin/default.nix`, transposed to `flake.darwinVmTests.aarch64-darwin`, SHALL hold each clone test, where `configuration` is a nix-darwin evaluation of the fleet's darwin modules with fixtures, outside `darwinConfigurations`.

#### Scenario: The tests are listed

- **WHEN** `nix eval --json .#darwinVmTests.aarch64-darwin --apply builtins.attrNames` runs
- **THEN** it prints `darwin-first-activation-reboot` and `darwin-test-account-reset`, and neither name is in `darwinConfigurations`

### Requirement: A host the registry lacks evaluates with a default state version

`modules/darwin/base-essentials.nix` SHALL read the host's state version as `hosts.${hostName}.stateVersion or 4`, 4 being every darwin record's value, so a configuration whose host name the registry lacks evaluates, while every registry host's toplevel drvPath is unchanged.

#### Scenario: The fixture host

- **WHEN** the first-activation test's configuration, with host name `dvt`, is evaluated
- **THEN** it evaluates, and the toplevel drvPaths of stibnite, argentum, rosegold and blackphos equal those before the change

### Requirement: Each clone test has a size class, and its timer ends the run

Evaluating a clone test SHALL fail, naming it, without a `testSizes.darwinVmTests.<name>` entry, and `checks.aarch64-darwin.test-size-classes` SHALL compare `darwinVmTests`' names with those entries; the app SHALL arm a timer at the class limit when the clone resumes, and when it fires SHALL stop and delete the clone, record `timed_out` and exit non-zero.

#### Scenario: An unclassed test

- **WHEN** a throwaway tree adds `darwinVmTests.x` with no `testSizes.darwinVmTests.x`
- **THEN** evaluating `darwinVmTests.aarch64-darwin.x` fails with a message naming `x`, and `checks.aarch64-darwin.test-size-classes` fails naming it

#### Scenario: The timer fires

- **WHEN** a test's script sleeps past its class limit
- **THEN** the app exits non-zero, `tart list` shows no clone of that run, the row's outcome is `timed_out` with `script_ms` holding the time to the limit, and no passing record is written

### Requirement: `darwin-first-activation-reboot` asserts first activation, restart and resolver reload

The test SHALL activate its configuration, whose host name is the fixture `dvt`, in a clone with no nix-darwin generation, restart the clone, and activate a variant with changed zone flags, asserting each outcome its scenario names.

#### Scenario: The test passes

- **WHEN** the test runs on the current revision
- **THEN** all of the following hold, and a passing record names the configuration's toplevel:
  - activation exits 0;
  - `dscl` shows each declared account at its recorded uid, and the fixture test account is not in `admin`;
  - after `restart()`, `org.nixos.activate-system` exited 0 and every `org.nixos.*` system daemon is running or exited 0;
  - the fixture home's secret is on its boot-time RAM disk with its account not logged in;
  - after the variant's activation, `scutil --dns` shows the new zone flags.

### Requirement: `darwin-first-activation-reboot` has a mutant for each assertion

The test SHALL be run with each of its mutants, each failing on its own assertion alone. The mutants are:
- a recorded uid plus one;
- `resolver-reload` without its touch;
- the fixture home without its boot-time install daemon;
- a store-path daemon without its `wait4path` prefix, kept only while it fails in a clone.

#### Scenario: Each mutant runs

- **WHEN** the test runs with each mutant
- **THEN** the uid mutant fails the first activation before any change, naming the account; the touch mutant fails the resolver assertion; the daemon mutant fails the secret assertion; the `wait4path` mutant fails the daemon assertion, or its passing is recorded and the mutant and assertion are removed

### Requirement: `darwin-test-account-reset` runs the fleet's own reset as runner on a clone named stibnite and off the network

The test's configuration SHALL have host name `stibnite` and declare `runner` at uid 502 through the `test-accounts` part; the test SHALL run `ifconfig en0 down` in the clone before it sets the clone's `LocalHostName` to `stibnite`, and SHALL run the fleet's own `packages.aarch64-darwin.test-account-reset`, unchanged, as `runner` with `sudo -u runner -H`, logged out.

#### Scenario: The records the reset reads

- **WHEN** the reset in the test's closure is read
- **THEN** it is the output path of `packages.aarch64-darwin.test-account-reset`, and its records hold `runner` at uid 502 on `stibnite`

#### Scenario: The clone is named stibnite

- **WHEN** the clone's `LocalHostName` reads `stibnite`
- **THEN** `ifconfig en0` in the clone reports the interface down, and `tart exec` still answers

### Requirement: `darwin-test-account-reset` asserts the refusals and that no privacy grant reset is requested

The test SHALL run the reset's refusals and then its `app raycast` and `home` modes, and SHALL assert that `log show --start <run start> --predicate 'eventMessage CONTAINS "TCCAccessReset"'` returns no entry, and that `admin`'s preference-domain names and top-level home listing are unchanged.
Trust boundary: the clone's unified log and `admin`'s listings; not a desktop session's behaviour.

#### Scenario: The reset is sound

- **WHEN** the test runs on the current revision
- **THEN** all of the following hold, and a passing record names the reset's output path:
  - the reset refuses each case, naming its cause: `admin` as the caller, `LocalHostName` set to `argentum`, an unknown application, and a protected path;
  - both resets complete;
  - the log query returns no `TCCAccessReset` entry;
  - `sudo -u admin defaults domains` and `ls -A /Users/admin` print what they printed before the first case.

#### Scenario: The tccutil mutant

- **WHEN** the test runs on the reset with `tccutil reset All` added
- **THEN** it fails, naming the `TCCAccessReset` entry the log query returned

### Requirement: Each clone test's evaluation is a gated check

`checks.aarch64-darwin.darwin-vm-test-evaluates-<name>` SHALL exist for every `darwinVmTests` entry: a text file, with its string context discarded, of the drvPaths of the test's configuration toplevel, each mutant's toplevel and each `exercised` package, building none of them, with a `testSizes.checks` entry beside it. A mutant whose toplevel and `exercised` drvPaths equal the test's SHALL fail that evaluation, naming the mutant.

#### Scenario: A mutant stops evaluating

- **WHEN** a throwaway change makes the resolver mutant of the first-activation test fail to evaluate
- **THEN** `checks.aarch64-darwin.darwin-vm-test-evaluates-darwin-first-activation-reboot` fails to evaluate, with an error naming the test

#### Scenario: A mutant changes nothing

- **WHEN** a throwaway mutant replaces nothing of its test
- **THEN** `checks.aarch64-darwin.darwin-vm-test-evaluates-<name>` fails to evaluate, naming that mutant

### Requirement: The driver and the scripts are a gated check against a stub `tart`

`checks.aarch64-darwin.darwin-vm-test-driver` SHALL byte-compile each test's script and run `TartMachine` in the build sandbox against a stub `tart` first on `PATH`, covering:
- the exit status, a lost one included, and output;
- `succeed` raising, and the refused helpers raising;
- `wait_for_launchd`;
- `restart()`.

#### Scenario: The driver surface changes

- **WHEN** a throwaway `TartMachine` returns exit status 0 for every command
- **THEN** `checks.aarch64-darwin.darwin-vm-test-driver` fails on its exit-status case

#### Scenario: A script does not compile

- **WHEN** a throwaway script holds a syntax error
- **THEN** the check fails naming the test

### Requirement: The driver check covers the run's refusals, timer, closure transfer and arguments

`checks.aarch64-darwin.darwin-vm-test-driver` SHALL also cover, against the same stub `tart`:
- the guest-count refusal;
- the class timer;
- the closure transfer's choice of path and its cleanup;
- the manifest refusals;
- the `run` and `bake` arguments.

#### Scenario: A run case loses its refusal

- **WHEN** a throwaway `run` starts a clone while the stub reports another macOS guest running
- **THEN** `checks.aarch64-darwin.darwin-vm-test-driver` fails on its guest-count case

### Requirement: The driver check covers the bake's privileged steps

`checks.aarch64-darwin.darwin-vm-test-driver` SHALL also cover the bake's privileged steps against the same stub `tart`, which refuses, as macOS does, an `/etc/fstab` write sent through `tart exec` itself: the fstab line written through the guest-local ssh, the Nix store's container, and the automatic login's removal.

#### Scenario: The store's container comes out short

- **WHEN** the stub reports the new container 30 GB short of the free space
- **THEN** the check's case fails the store volume before any mount or fstab line

#### Scenario: The disk holds another layout in the stub

- **WHEN** the stub's `diskutil list -plist disk0` shows a partition after the recovery container, or no recovery container
- **THEN** the check's case requires a refusal naming the layout, with no partition added

#### Scenario: An account holds the console

- **WHEN** the stub reports `admin` at the console after the automatic login's removal through the guest-local ssh
- **THEN** the check's case requires the no-login check to fail

### Requirement: Every run leaves a row in `runtime_test_result`'s shape

Each run SHALL append to `/Users/Shared/vanixiets/darwin-vm-test/runtime-test-result.jsonl` one row with exactly `devloop.runtime_test_result`'s columns, where `drv_path` holds the configuration's toplevel output path and `build_ms` the closure transfer.

#### Scenario: A row is written

- **WHEN** a run ends, passing, failing or timed out
- **THEN** the file's last line is a JSON object whose keys are exactly the table's columns, with `host` `stibnite`, the test's name, its class, limit and outcome

### Requirement: The darwin collector ships record files given to it

`flake.lib.otelCollectorDarwin` SHALL take a record-files argument mapping a name to `{ file; table; }`, rendering for each a `file_log` receiver keeping exactly that table's columns, its `resource/devloop-<table>` processor and its `logs/devloop-<table>` pipeline, with `deploy-record` as the default entry; stibnite's fragment SHALL add `runtime-test-result` for the row file.

#### Scenario: The clause and its mutant

- **WHEN** `checks.x86_64-linux.otel-collector-darwin` builds
- **THEN** its new clause passes on stibnite's rendered receiver, and its mutant, which drops one kept column, fails that clause alone

#### Scenario: A row reaches the table

- **WHEN** a run ends after stibnite's deploy and its collector has read the file
- **THEN** `devloop.runtime_test_result` holds a row with `host` `stibnite` and the test's name, class, limit and outcome

### Requirement: The records directory belongs to the operator account

The app SHALL create `/Users/Shared/vanixiets` with mode 0755, owned by `flake.lib.hosts.stibnite.deployUser`, and SHALL refuse to run, naming the path, its owner and its mode, when it exists with another owner or a mode writable by others.

#### Scenario: Another owner

- **WHEN** `/Users/Shared/vanixiets` exists owned by `runner`
- **THEN** `run` exits non-zero naming the path and `runner`, and writes nothing

### Requirement: Passing runs leave records keyed by output path

A run whose every assertion passed SHALL write `/Users/Shared/vanixiets/darwin-vm-test/passed/<test>/<output-hash>.json`, readable by every account, for its toplevel and for each `exercised` package. The record SHALL hold the output path, the outcome, the revision, the base manifest, the closure path taken and the run's row. A failing run SHALL write none.

#### Scenario: A failing run

- **WHEN** any assertion of a run fails
- **THEN** no file is written under that test's `passed` directory

### Requirement: `apps.test-account-reset` runs the reset only after a clone run passed it

`apps.test-account-reset`'s program SHALL be `test-account-reset-gate`, with the reset's output path and the operator account built in. It SHALL exec the reset with its arguments only when:
- `/Users/Shared/vanixiets` and the record file are owned by that account;
- the `darwin-test-account-reset` record for that output exists;
- the record names that output path and outcome `passed`.

Otherwise it SHALL refuse, naming the path and `just host darwin-vm-test darwin-test-account-reset`.

#### Scenario: No record

- **WHEN** `just host test-account-reset-home` runs on stibnite as logged-out `runner` with no passing record for the reset's output
- **THEN** it exits non-zero before the reset runs, naming the output path and the recipe that would produce the record

#### Scenario: A forged or mismatched record

- **WHEN** the record file is owned by `runner`, or names another output path, or holds outcome `failed`
- **THEN** it refuses in the same way, naming which condition failed

#### Scenario: A record exists

- **WHEN** a passing record owned by the operator account names the reset's output path
- **THEN** the reset runs with the recipe's arguments, unchanged
