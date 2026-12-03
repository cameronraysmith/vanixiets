# NixOS VM tests

NixOS VM tests run full virtual machines with real init systems, network stacks, and disk layouts to validate system-level behavior that cannot be tested in pure derivations.
This reference covers the framework architecture, driver API, multi-machine patterns, debugging techniques, and clan-core extensions.

## Architecture

The NixOS test framework transforms a test definition into a runnable derivation through a 6-stage pipeline.

### Entry point

`runNixOSTest` (or the legacy `nixosTest`) accepts a test definition containing `nodes` (machine configurations), `testScript` (Python code), and optional metadata.
`runNixOSTest` is the preferred entry point as it provides better error messages and supports the `class = "nixosTest"` module system.

```nix
checks.mytest = pkgs.testers.runNixOSTest {
  name = "mytest";

  nodes = {
    server = { config, pkgs, ... }: {
      services.nginx.enable = true;
      networking.firewall.allowedTCPPorts = [ 80 ];
    };
    client = { config, pkgs, ... }: {
      # minimal client config
    };
  };

  testScript = ''
    start_all()
    server.wait_for_unit("nginx.service")
    server.wait_for_open_port(80)
    client.succeed("curl -f http://server")
  '';
};
```

### Module evaluation

`lib.evalModules` with `class = "nixosTest"` evaluates the test definition.
Each node gets its own NixOS module evaluation with the `test-instrumentation.nix` module injected.
This module configures the backdoor service, sets panic-on-OOM, uses a deterministic clock, and disables network gateways for isolation.

### Node VM derivations

`qemu-vm.nix` produces a QEMU virtual machine derivation for each node.
Each VM gets a virtio-serial device connected to a UNIX domain socket for the backdoor channel.
The VM boots with a minimal kernel configuration optimized for test speed: no unnecessary modules, small memory footprint, and fast boot parameters.

### Driver construction

`driver.nix` wraps all node VMs and the test script into the `nixos-test-driver` derivation.
The driver is a Python program that manages VM lifecycle, network setup, and test execution.
VLANs are created using `vde_switch` instances managed by the `VLan` class.

### Test derivation

`run.nix` produces the final test derivation.
This derivation requires two sandbox features: `kvm` for hardware-accelerated virtualization and `nixos-test` for the test framework's special sandbox permissions.
The derivation runs the driver, which boots the VMs, executes the test script, and produces a result directory.

### Python driver runtime

At runtime, the driver creates QEMU virtual machine processes connected via virtio-serial sockets.
Each `QemuMachine` object manages one VM's lifecycle and communicates with it through the backdoor socket.
Network connectivity between VMs uses `vde_switch` instances that simulate Ethernet segments.


## The virtio-console backdoor

The backdoor is the primary mechanism for test interaction with VMs.
`test-instrumentation.nix` configures a systemd service that opens `/dev/hvc0` (the first virtio console) and connects it to a root shell.
The Python driver connects to the corresponding UNIX socket on the host side.

All driver commands (`succeed()`, `fail()`, `execute()`) send shell commands through this channel and read back stdout, stderr, and the exit code.
The backdoor bypasses the VM's network stack entirely, so commands work even when networking is misconfigured or unavailable.

This channel is also used for file transfer between the host and guest.
The driver can copy files into the VM for test fixtures and extract files (logs, screenshots) from the VM for test output.


## Python test driver API

The driver provides methods on each machine object and global functions for test orchestration.

`start_all()` boots all defined VMs in parallel and waits for them to reach multi-user target.
Individual machines can be started with `machine.start()`.

`machine.succeed(command)` executes a shell command in the VM and asserts a zero exit code.
Returns stdout.
Multiple commands can be chained with semicolons.

`machine.fail(command)` executes a command and asserts a non-zero exit code.
Useful for testing that unauthorized access is denied or that invalid configurations are rejected.

`machine.wait_for_unit(unit)` blocks until the named systemd unit reaches active state.
This is the standard way to wait for services to be ready after boot.

`machine.wait_for_open_port(port)` polls until a TCP connection to the specified port succeeds.
Combines with `wait_for_unit` for services that need time after unit activation to bind their port.

`machine.screenshot(name)` captures the VM's framebuffer as a PNG image.
Useful for debugging graphical applications or capturing error screens.

`machine.get_screen_text()` runs OCR on the current framebuffer content.
Useful for asserting on text displayed in a console or graphical interface without using the backdoor.

`machine.send_key(key)` sends a keyboard input to the VM.
Useful for interacting with boot menus, login prompts, or graphical applications.

`subtest(name, function)` groups assertions into a named section for structured test output.
Subtests appear in the test log with their name, making failures easier to locate.

`retry(function, timeout=N)` retries a function until it succeeds or the timeout expires.
Useful for assertions on eventually-consistent state.


## Multi-machine patterns

Tests can define multiple nodes that communicate over virtual networks.
Each node is a fully independent NixOS VM with its own configuration.

VLANs connect nodes into network segments.
The `vlans` attribute on a node configuration specifies which VLANs the machine is connected to.
Multiple VLANs allow testing network segmentation, routing, and firewall rules.

```nix
nodes = {
  router = { config, ... }: {
    virtualisation.vlans = [ 1 2 ];
    networking.nat = {
      enable = true;
      internalInterfaces = [ "eth2" ];
      externalInterface = "eth1";
    };
  };
  internal = { config, ... }: {
    virtualisation.vlans = [ 2 ];
  };
  external = { config, ... }: {
    virtualisation.vlans = [ 1 ];
  };
};
```

The nixpkgs test suite contains extensive multi-machine examples.
The WireGuard test uses 5 nodes with multiple VLANs to validate mesh networking, including key exchange, peer discovery, and routing through intermediate nodes.
The borgbackup test uses a client/server topology to validate backup creation, repository initialization, and restore workflows.
The data-mesher test validates distributed system behavior across multiple nodes, exercising consensus and replication.

Machine names in the test definition become Python variables in the test script.
A node named `server` in the `nodes` attribute set becomes a `server` object in the test script with the full driver API available.
Naming machines descriptively (e.g., `coordinator`, `worker1`, `worker2` rather than `machine1`, `machine2`, `machine3`) makes test scripts more readable.

Network addressing follows a convention: each VLAN is a `/24` network, and machines receive addresses based on their definition order within that VLAN.
The first machine on VLAN 1 gets `192.168.1.1`, the second gets `192.168.1.2`, and so on.
The `networking.interfaces` module configures these addresses automatically based on the `vlans` attribute.


## Resource requirements

VM tests require specific sandbox features and hardware capabilities.

`kvm` provides hardware-accelerated virtualization.
On Linux, this requires access to `/dev/kvm` (Intel VT-x or AMD-V).
On macOS, QEMU uses HVF (Hypervisor.framework) for acceleration.
Without hardware acceleration, VM tests are prohibitively slow.

`nixos-test` grants the test framework special sandbox permissions needed for VDE switch creation and QEMU device management.

Both features must be enabled in the nix daemon configuration:

```nix
nix.settings.system-features = [ "kvm" "nixos-test" ];
```

`test-instrumentation.nix` configures several isolation and reliability measures.
Panic-on-OOM forces an immediate kernel panic rather than allowing the OOM killer to make unpredictable choices.
A deterministic clock prevents timing-dependent test flakiness.
Network gateway removal ensures VMs communicate only through defined VLANs, preventing accidental internet access.

Memory allocation defaults to 1024 MB per VM.
Tests with multiple large nodes can consume significant host memory.
The `virtualisation.memorySize` option adjusts per-VM allocation.
Similarly, `virtualisation.diskSize` controls the root filesystem size, and `virtualisation.cores` sets the number of virtual CPUs.

For tests that require additional disk space (e.g., testing backup systems or large data processing), `virtualisation.emptyDiskImages` creates additional virtual disks attached to the VM.
These disks can be partitioned and mounted within the test script.


## clan-core wrappers

clan-core extends the NixOS test framework with several utilities that simplify test authoring and reduce resource consumption.

### Shared test runner

`clan-nixos-test.nix` provides a shared test runner that integrates with clan's module system.
Tests defined through this runner automatically get clan-specific module imports (inventory, vars, networking) and can test multi-machine clan deployments.

### Container test driver

The container test driver uses systemd-nspawn instead of QEMU for lighter-weight testing.
Container tests boot faster and use less memory than VM tests because they share the host kernel.
The tradeoff is that container tests cannot validate kernel-level behavior, custom kernel modules, or boot sequences.

Container tests are appropriate for service-level integration testing where the kernel is not under test.

### Utilities

`minify.nix` reduces VM image size by stripping unnecessary components.
This speeds up VM creation and reduces disk I/O during tests.

`age.nix` and `sops.nix` provide test helpers for secrets management.
They configure test keys and decryption in the VM environment so that services requiring secrets can be tested without real secret material.

`mkEvalCheck.nix` produces evaluation-only checks that validate NixOS module configuration without building or booting a VM.
These catch type errors and infinite recursion in module definitions at minimal cost.

### flake-module wiring

`flake-module.nix` in clan-core's checks directory demonstrates how to expose VM tests as flake checks.
The module iterates over test definitions and produces `checks.<system>.<test-name>` attributes that `nix flake check` evaluates.


## Practice checklist

Follow this list when writing or reviewing a NixOS VM or container test; each rule names the sources that govern it.
Paths are prefixed with their repository: `nixpkgs:` at `4a8ccf8f49fc`, `clan-core:` at `78d5de23b`, `nix:` (the Nix source) at `a842a882a`, and `vanixiets:` for the vanixiets repository.
Line numbers refer to those revisions and drift as the repositories move.

### Right tool

1. Use a VM or container test only for a property that needs a running init system, real networking between services, kernel features, boot, specialisation switching, setuid, or several machines; anything else belongs in a unit test, a nix-unit invariant, or a build or evaluation check.
    Sources: `clan-core:docs/src/guides/contributing/testing.md:20-31`; SKILL.md §NixOS VM tests.
2. Use a systemd-nspawn container test unless the test needs kernel features or kernel modules, TUN/TAP devices (tincr, zerotier), the boot sequence, disks or other QEMU devices, systemd namespacing options (`ProtectSystem=`, `MountAPIVFS=`), specialisation switching, setuid binaries, or VMs mixed with containers.
    Containers take `virtualisation.vlans` too, each VLAN a bridge with a veth per container, so a multi-machine topology alone does not need QEMU.
    Sources: `nixpkgs:nixos/doc/manual/development/writing-nixos-tests.section.md:135-158,168-176`; `nixpkgs:nixos/modules/virtualisation/nspawn-container/run-nspawn/src/run_nspawn/__init__.py:59-150`; `clan-core:lib/clanTest/flake-module.nix:332-340`; `clan-core:docs/src/guides/contributing/testing.md:156-180`; SKILL.md §Choosing among integration regulators.
3. Cover detailed behaviour (parsing, decision logic) in unit tests of the package; the VM test covers integration only.
    Sources: `clan-core:docs/src/guides/contributing/testing.md:25-31`.

### Structure

4. Build out-of-tree tests with `pkgs.testers.runNixOSTest`, set `node.pkgs` to the fleet package set (which makes `nixpkgs.*` read-only), declare `nodes` or `containers`, and group cases with `with subtest(...)`.
    Sources: `nixpkgs:nixos/doc/manual/development/writing-nixos-tests.section.md:99-134`; `nixpkgs:nixos/lib/testing/nodes.nix:252-273`.
5. Keep lint and type checks on: commit no `skipTypeCheck` and no `skipLint`.
    Sources: `nixpkgs:nixos/lib/testing/driver.nix:208-222`; `nixpkgs:nixos/doc/manual/development/writing-nixos-tests.section.md:344-397`.
6. Commit no debug hooks: `enableDebugHook`, `sshBackdoor`.
    Sources: `nixpkgs:nixos/doc/manual/development/writing-nixos-tests.section.md:465-551`; `nixpkgs:nixos/lib/testing/nodes.nix:142-145`.
7. Declare the test's `testSizes.vmTests` entry and its `vm-test-evaluates-<name>` entry; the class sets the driver's `globalTimeout`.
    Run a QEMU test only on Pyrite, the one builder advertising `kvm`, and a container test on Pyrite with `--builders ''`, without which Pyrite's daemon dispatches it to Magnetite.
    Sources: `vanixiets:modules/README.md:451-516`; `vanixiets:modules/vm-tests/default.nix` (the header comment and the `vmTests` option's `apply`); `vanixiets:modules/checks/vm-test-evaluates.nix:1-33`; `vanixiets:modules/home/ai/plugins/agent-context-vanixiets/.apm/instructions/10-repository-overview.instructions.md:50-52`; `nixpkgs:nixos/lib/testing/driver.nix:164-174`.

### Determinism and timing

8. Wait on conditions, never fixed sleeps: `wait_for_unit`, `wait_for_open_port`, `wait_until_succeeds` with explicit timeouts, and `polling_condition` to fail early.
    A medium or larger test may wait on a service's interval within its class limit; behaviour whose point is the passage of time goes only in the tests kept for it.
    Sources: `nixpkgs:nixos/doc/manual/development/writing-nixos-tests.section.md:218-319`; SKILL.md §Test sizes; `vanixiets:modules/home/ai/plugins/agent-context-vanixiets/.apm/instructions/10-repository-overview.instructions.md:74-75`; [test-sizes.md](test-sizes.md) §When a check outgrows its class.
9. Shorten the intervals of the services under test (settle times, poll periods, timer windows) instead of waiting out production values; reach time-driven expiry by stepping the clock or by configuration, not by real waits.
    Sources: [test-sizes.md](test-sizes.md) §When a check outgrows its class.
10. Keep cases independent where possible; document order-dependent cases and know how a failing case cascades.
    Sources: [test-sizes.md](test-sizes.md) §When a check outgrows its class.
11. Fit the test to its class; a test that outgrows it loses waits or is split, never moved to a looser class.
    Sources: [test-sizes.md](test-sizes.md) §When a check outgrows its class; `vanixiets:modules/home/ai/plugins/agent-context-vanixiets/.apm/instructions/10-repository-overview.instructions.md:58-80`.

### Store, closures, caches

12. Build the systems a guest switches to on the host, as specialisations or another node's `system.build.toplevel`, and activate them with `switch-to-configuration`.
    Evaluate in the guest only when evaluation in the guest is what is under test.
    Sources: `nixpkgs:nixos/tests/switch-test.nix:866-869,909-916`; `nixpkgs:nixos/tests/nix/upgrade.nix:93-95`.
13. When the guest evaluates a flake, register every flake input's source at its locked narHash in `additionalPaths`, take outputs only from a test cache, and set `max-jobs = 0` and `builders = ""` so a cache miss fails instead of building.
    `max-jobs = 0` refuses every local build, `preferLocalBuild` included.
    A derivation with `allowSubstitutes = false` (the NixOS toplevel, every `writeText*` and `runCommandLocal` output) is never substituted when Nix realises it as a derivation, so under `max-jobs = 0` it fails loudly; set `always-allow-substitutes = true`, or realise output paths, which skips the check.
    Sources: `clan-core:checks/update/flake-module.nix:37` and `clan-core:checks/flash/flake-module.nix:161` (registering the inputs only; both tests build in the guest); `nix:src/libstore/build/derivation-building-goal.cc:268-273,405-442`; `nix:src/libstore/build/derivation-goal.cc:94`; `nix:src/libstore/derivation/options.cc:351-354`; `nixpkgs:nixos/modules/system/activation/top-level.nix:61-62`; `nixpkgs:pkgs/build-support/trivial-builders/default.nix:95-96,128-129`.
14. Ship no `.drv` closures (`builtins.unsafeDiscardOutputDependency x.drvPath`) into the guest; ship a realised build closure (`system.includeBuildDependencies`, `x.drvPath` with its context, `.inputDerivation`) only when the guest builds, never in a substitution test.
    See [The `.drvPath` footgun](#the-drvpath-footgun).
    Sources: `nixpkgs:nixos/modules/system/activation/top-level.nix:97-98,323-340`; `nixpkgs:nixos/tests/nix-required-mounts/default.nix:14`; `clan-core:checks/update/flake-module.nix:25-54`.
15. Build caches with `pkgs.mkBinaryCache`, not its internal script, and sign them, since `mkBinaryCache` does not: run `nix store sign --store file://… --key-file` on a copy of its output, or serve it with harmonia and `signKeyPaths`.
    Keep `require-sigs` on, trust only the cache's key, make the test cache the only substituter, and pass no `--no-check-sigs`.
    Sources: `nixpkgs:pkgs/build-support/binary-cache/default.nix:1-52`; `nixpkgs:nixos/tests/harmonia.nix:10-46`; `nix:src/libstore/include/nix/store/globals.hh:270-286`.
16. Judge presence and absence by the guest's Nix database (`nix-store --check-validity`, `nix path-info`), never by `test -e`: the host-store mount (virtiofs on Linux, 9p elsewhere) shows the guest every path in the test derivation's closure, and the guest's database treats unregistered ones as invalid.
    Keep paths that must be absent out of the testScript's string context (`builtins.unsafeDiscardStringContext`), since `useNixStoreImage` copies every path the script references.
    Sources: `nixpkgs:nixos/modules/virtualisation/qemu-vm.nix:27,648-664,1440`; `nixpkgs:nixos/lib/testing/testScript.nix:46-90`.
17. Use `useNixStoreImage` only when the host-store mount cannot serve the test; the image is rebuilt, uncached, on every run.
    Sources: `nixpkgs:nixos/modules/virtualisation/qemu-vm.nix:911-939`.
18. Harden a guest that runs Nix for offline use: `connect-timeout`, `hashed-mirrors = null`, `flake-registry = ""`, and pinned `substituters`.
    Sources: `nixpkgs:nixos/tests/nix/upgrade.nix:25-27`; `nixpkgs:nixos/tests/nixos-rebuild-store-path.nix:18-21`; `clan-core:checks/flash/flake-module.nix:189-195`.

### Network and security

19. Give the guests no route out: no default gateway or nameserver beyond the test VLANs; reach services under test by node name.
    Sources: `nixpkgs:nixos/modules/testing/test-instrumentation.nix:254-256`; `clan-core:docs/src/guides/contributing/testing.md:18`.
20. Use test fixtures for secrets (generated keys, `clan-test-vars-fixture`), never real secrets, and nothing in the test derivation that gitleaks would flag.
    Sources: `vanixiets:modules/vm-tests/clan-test-vars-fixture.nix:1-15`; `vanixiets:modules/home/ai/plugins/agent-context-vanixiets/.apm/instructions/10-repository-overview.instructions.md:37-40`.
21. Exercise the production module with only test-specific overrides, each named and justified; no stand-ins for the code under test.
    Sources: `clan-core:lib/clanTest/flake-module.nix:342-348`.

### Meaning

22. Make each case able to fail: a mutant, a named check whose mutant covers it, or an argument that the assertion's negation is reachable.
    Assert outcomes (state, logs, records), not only that a command ran.
    Sources: [check-vacuity.md](check-vacuity.md).
23. Write the test's comments as present-tense constraints only: no history, ids, or measurements.
    Sources: `vanixiets:modules/home/ai/plugins/agent-context-core/.apm/instructions/080-code-comments.instructions.md:8-11`.

### Reference tests by scenario

Copy the closest of these before writing a new test.

- Switching systems: `nixpkgs:nixos/tests/switch-test.nix` (host-built toplevels and specialisations), `nixpkgs:nixos/tests/nix/upgrade.nix` (switching to a specialisation offline).
- Substituting from a cache: `nixpkgs:nixos/tests/harmonia.nix` (signed cache over HTTP, pinned substituter and key); `nixpkgs:nixos/tests/binary-cache.nix` for `mkBinaryCache` and the substitution log only, since it turns signature checks off and tests absence with `[ ! -d ]`.
- Evaluating a flake in the guest: `clan-core:checks/flash/flake-module.nix` (flake inputs registered and passed with `--override-input`, offline settings), `clan-core:checks/update/flake-module.nix` (flake inputs in a `closureInfo`).
- Offline builds in the guest: `nixpkgs:nixos/tests/nixos-rebuild-store-path.nix`, `nixos-rebuild-specialisations.nix` and `nixos-rebuild-target-host.nix` (`includeBuildDependencies`, the last with two nodes), `nixpkgs:nixos/tests/installer.nix:726-794` (`extraDependencies`), `clan-core:checks/update/flake-module.nix:25-54` (`x.drvPath` with context).


## Hermetic test debugging

Debugging failures in hermetic (sandboxed) VM tests requires specific techniques because the test environment has no network access.
The following patterns are sourced from Mic92's clan blog post "Debugging Offline Nix Builds" (2026-01-29).

### closureInfo for pre-populating the nix store

When a test needs nix store paths inside the sandbox (for example, testing `nix build` within a VM), `closureInfo` computes the full closure of those paths.
The `rootPaths` attribute specifies which store paths to include.

Missing a single dependency in `rootPaths` causes a cascading failure: the sandboxed test attempts to fetch the missing path, fails because there is no network, and the build error is often confusing because it manifests as a download failure rather than a missing input.

### Diagnostic technique

`nix build --dry-run` on the test derivation reports "paths to be fetched from substituters."
This list identifies store paths that the sandbox expects to download, which will fail in a hermetic build.
Each path in this list must be added to `rootPaths` or produced by a build step within the sandbox.

### The `.drvPath` footgun

What a `.drvPath` brings into the guest depends on its string context, and each form fits only one kind of test.

A closure over a bare `.drv`, `builtins.unsafeDiscardOutputDependency x.drvPath`, is host-dependent.
`closureInfo` builds through `exportReferencesGraph`, which adds the outputs of every `.drv` in the graph (Nix `src/libstore/store-api.cc:870-889`).
When any of those outputs is missing on the builder, the closure fails to build (`src/libstore/misc.cc:52`); when they are all present, it silently includes them.
No nixpkgs test ships such a closure.

A closure over `x.drvPath` with its context intact is the realised build closure: every input's outputs, fetched sources included, down to the bootstrap tools, and `x`'s own outputs (Nix `src/libexpr/primops.cc:1784-1801`).
`system.includeBuildDependencies` (`nixos/modules/system/activation/top-level.nix:97-98`) and clan-core's `checks/update/flake-module.nix:25-54` ship it, and it is right only when the guest builds.
In a substitution test it is wrong: with every input present, a cache miss builds the output in the guest and the test passes without substituting anything.

A substitution test therefore registers the running system's closure and, so the guest can evaluate, only the flake inputs' sources at their locked narHash; sets `max-jobs = 0` so a miss fails (rule 13 of the [practice checklist](#practice-checklist) covers what that setting does and does not stop); and judges validity by the guest's Nix database.
The host-store mount shows the guest every path in the test derivation's closure, and the guest's database treats unregistered ones as invalid, so `test -e` proves nothing (rule 16).

### Interactive VM debugging

Building the test driver without running the test:

```bash
nix build .#checks.x86_64-linux.mytest.driver
./result/bin/nixos-test-driver
```

The driver runs outside the nix sandbox, so it has full network access.
VMs started in this mode can download packages, access the internet, and be inspected interactively.
This is useful for exploring failures that are difficult to diagnose from test output alone.

The interactive driver drops into a Python REPL where machine objects are available.
You can manually call `server.succeed("systemctl status nginx")` to inspect service state, `server.screenshot("debug")` to capture the screen, or `server.shell_interact()` to get a direct shell into the VM.
This interactive debugging loop is the most effective way to understand why a test assertion fails, because you can inspect the full system state at the point of failure.

The `--keep-machine-state` flag preserves VM disk images between runs.
This is useful when debugging tests that depend on state accumulated over multiple boot cycles, such as database migration tests or persistent storage tests.

### Container test debugging

For container-based tests, `wait_for_signal()` pauses the test execution at a specific point.
While paused, `inject_network.py` creates a veth pair and uses nsenter to inject network connectivity into the sandbox namespace.
With network injected, `nix build --dry-run` can be run inside the sandbox to identify missing store paths.


## Reference paths

### nixpkgs

The test framework implementation lives in several key locations within the nixpkgs repository.

`nixos/lib/testing/` contains the core framework modules: `run.nix` (test derivation), `driver.nix` (driver construction), `nodes.nix` (VM derivation generation).

`nixos/modules/virtualisation/qemu-vm.nix` defines the QEMU VM module that produces bootable VM derivations with virtio devices, disk images, and kernel configuration.

`nixos/lib/test-driver/` contains the Python driver source code with the `Machine`, `VLan`, and test script execution logic.

`nixos/doc/manual/development/writing-nixos-tests.section.md` is the official documentation for writing NixOS tests, maintained alongside the framework source.

`nixos/lib/testing/testScript.nix` adds every store path the test script references to a node's `additionalPaths` when the node uses a store image.

`nixos/modules/system/activation/top-level.nix` defines `system.includeBuildDependencies`, the realised build closure of a system.

`pkgs/build-support/binary-cache/default.nix` defines `mkBinaryCache`, the public builder for a flat-file binary cache.

`nixos/tests/` holds the reference tests listed under [Reference tests by scenario](#reference-tests-by-scenario).

### clan-core

`lib/flake-parts/clan-nixos-test.nix` provides the shared test runner and clan-specific module integration.

`lib/test/` contains test utilities, container driver, minification, and secrets helpers.

`checks/flake-module.nix` demonstrates the pattern for wiring VM tests into flake checks output.

`lib/clanTest/flake-module.nix` defines `clan.test.useContainers` and the defaults every clan test receives.

`checks/update/flake-module.nix` and `checks/flash/flake-module.nix` evaluate a flake and build offline inside a VM.

`docs/src/guides/contributing/testing.md` states when to write a VM or container test and how to debug one.

### Nix

`src/libstore/build/derivation-building-goal.cc` decides whether a guest may build a derivation locally (`max-jobs`), and `src/libstore/build/derivation-goal.cc` with `src/libstore/derivation/options.cc` whether it may substitute one (`allowSubstitutes`, `always-allow-substitutes`); the `max-jobs` doc string in `worker-settings.hh` exempts `preferLocalBuild`, and the code does not.


## Choosing among integration regulator kinds

VM and container tests are the right tool when validation requires a running operating system.
The following properties require one of them: systemd service activation ordering, firewall and network configuration, multi-machine communication, secrets decryption during system activation, disk layout and mount point configuration, and boot sequence behavior.
A QEMU VM is required only for kernel features or kernel modules, TUN/TAP devices, the boot sequence, disks or other QEMU devices, systemd namespacing options, specialisation switching, setuid binaries, and VMs mixed with containers; everything else, multi-machine VLAN topology included, runs in a systemd-nspawn container test, which is the default.

Pure derivation checks are sufficient and preferred for: library function correctness, CLI tool output, data transformation logic, type checking, formatting, linting, and any validation that can run in a single-process sandbox.

The cost differential is significant.
A pure derivation check might take seconds to build and produces a small, cacheable output.
A VM test takes tens of seconds to minutes, requires KVM acceleration, and produces a larger result directory.
When designing a test suite, start with pure derivation checks and add heavier regulators only for properties that genuinely require system-level validation.

The full escalation ladder for integration regulators has three rungs above pure derivation checks.
Process-compose sits at the bottom of the ladder, container (nspawn) tests in the middle, and full QEMU NixOS tests at the top.
Each rung samples a strictly larger operating envelope than the one below it, and each rung trades portability and cost for that wider envelope.

Process-compose is the regulator kind for the application-composition envelope.
It runs the configured services as host processes under a single orchestrator, with dependency ordering and readiness probes, and asserts on application-layer behavior.
There is no systemd, no NixOS module evaluation, and no kernel namespace isolation beyond what the host already provides.
The regulator is OS-portable across Darwin and Linux, requires no special sandbox features, and produces results in seconds.
It cannot exercise systemd unit ordering, NixOS module behavior, secrets activation, kernel features, or multi-machine network topology — those properties live in the envelopes of the higher rungs.
process-compose is the right regulator when the artifact under test is genuinely host-process-shaped, when the developer loop runs on Darwin and the regulator needs to follow, or when the deployment shape is not yet decided.

Container-based tests (via clan-core's nspawn driver, default `clan.test.useContainers = true`) occupy the middle rung.
They boot faster and use less memory than QEMU-based VM tests, but share the host kernel, which means they cannot test kernel-level behavior.
Container tests are appropriate for service-level integration testing: verifying that systemd units start, ports bind, and services respond to requests, without needing custom kernel modules or network namespace isolation beyond what nspawn provides.
Compared to process-compose, the nspawn regulator covers a strictly larger envelope: the artifacts under test are real systemd units evaluated through the NixOS module system, secrets activation under clan-vars or sops-nix runs as it would on a deployed machine, and unit ordering and dependency semantics are sampled faithfully.
The cost is Linux-only execution and a heavier per-test build.

Full QEMU NixOS tests sit at the top of the ladder.
They are the only regulator that exercises kernel features or kernel modules, TUN/TAP devices, the boot sequence, disks or other QEMU devices, systemd namespacing options, specialisation switching, setuid binaries, and VMs mixed with containers.
The cost is the largest of the three rungs: tens of seconds to minutes per node, `kvm` and `nixos-test` sandbox features required, and linear scaling with the number of nodes.

The escalation rules are concrete.
Start at process-compose if the artifact is host-process-shaped.
Promote to nspawn when the artifact will be deployed as a systemd service on NixOS, when secrets activation under clan-vars or sops-nix is part of the envelope, or when systemd ordering is part of what is being asserted.
Promote to full QEMU only when the test needs kernel features or kernel modules, TUN/TAP devices (tincr, zerotier), the boot sequence, disks or other QEMU devices, systemd namespacing options (`ProtectSystem=`, `MountAPIVFS=`), specialisation switching, setuid binaries, or VMs mixed with containers; multi-machine topology alone stays in a container test.

The choice is not exclusive across a project.
A single artifact can appear in process-compose (for the developer loop), in an nspawn test (for the merge-gate check), and in a full QEMU test (for the multi-machine integration check that runs less often).
Each rung samples a different envelope, and passing all three is stronger evidence than passing any one of them.

See `references/process-compose-checks.md` for the full treatment of the application-composition regulator, including the eval-gate pattern, the executed-test pattern, and the conditions under which a project should escalate to a heavier regulator.
