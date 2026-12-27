# NixOS VM and container tests

Whether a test needs a container or a VM is in `SKILL.md`, "Choosing among integration regulators".

- [A test](#a-test)
- [Builder settings](#builder-settings)
- [Practice checklist](#practice-checklist)
- [Reference tests by scenario](#reference-tests-by-scenario)
- [The `.drvPath` footgun](#the-drvpath-footgun)
- [Debugging](#debugging)
- [Where the framework is](#where-the-framework-is)

## A test

```nix
pkgs.testers.runNixOSTest {
  name = "mytest";
  containers.server = {
    services.nginx.enable = true;
    networking.firewall.allowedTCPPorts = [ 80 ];
  };
  containers.client = { };
  testScript = ''
    start_all()
    server.wait_for_unit("nginx.service")
    server.wait_for_open_port(80)
    with subtest("the client reaches the server"):
        client.succeed("curl -f http://server")
  '';
}
```

For a VM, declare the machine under `nodes` instead of `containers`.
In a clan test the clan machines go under `containers.<name>`, or under `nodes.<name>` with `clan.test.useContainers = false`; the wrong one of the two stops evaluation with an error that says so.

- `start_all()` starts the machines and does not wait for a service; wait for the unit or port that the case needs.
- The waiting methods time out after 15 minutes by default, so give each its own timeout.
- The driver talks to a VM through a virtio console, not the network, so commands work while the guest's network is broken.
- `virtualisation.vlans = [ 1 2 ];` attaches a machine to networks.
  Its address on VLAN `v` is `192.168.<v>.<n>`, where `n` numbers all machines of the test in alphabetical order, so adding a machine can change addresses: use names.
- A VM has 1024 MiB of memory unless `virtualisation.memorySize` says otherwise.
  `virtualisation.emptyDiskImages` adds disks.

clan-core has helpers in `lib/test/`: `minify.nix` for smaller systems, `sops.nix` and `age.nix` for secrets fixtures, `mkEvalCheck.nix` for a check that only evaluates.

## Builder settings

Every test needs the builder feature `nixos-test`, which Nix has by default.
A VM also needs `kvm`.
Nix adds it by default only where `/dev/kvm` is accessible, but NixOS lists it on every host.
On a host without `/dev/kvm`, set `system-features` with `lib.mkForce` to a list without it, or that host accepts VM tests it cannot run.
A container needs `uid-range`, which a NixOS builder gets from:

```nix
{
  nix.settings = {
    extra-system-features = [ "uid-range" ]; # also holds where a host forces system-features
    experimental-features = [ "auto-allocate-uids" "cgroups" ];
    auto-allocate-uids = true;
  };
}
```

A remote builder must also list the features in its `nix.buildMachines` entry.
With no builder that has them, the build fails.

## Practice checklist

For writing or reviewing a VM or container test.
A source is named where the rule surprises.

### Right tool

1. Use one only for a property that needs a running init system, real networking between services, kernel features, boot, `specialisation` switching, setuid, or several machines.
2. Use a container unless `SKILL.md`, "Choosing among integration regulators", lists the property for QEMU.
   Containers share VLANs too, each a bridge with a veth per container.
3. Cover parsing and decision logic in the package's unit tests; this test covers integration only.

### Structure

4. Build it with `pkgs.testers.runNixOSTest`, set `node.pkgs` to the repository's shared package set, which makes `nixpkgs.*` read-only, and group cases with `with subtest(...)`.
5. Commit no `skipTypeCheck` and no `skipLint`.
6. Commit no `enableDebugHook` and no `sshBackdoor`.
7. Declare its size class beside it and an evaluation-only check for it on the gate; the class sets `globalTimeout`.
   Run it on the builder itself, as [test-sizes.md](test-sizes.md), "Measuring one run", says, or the daemon may give it to another.

### Determinism and timing

8. Wait on conditions, never fixed sleeps: `wait_for_unit`, `wait_for_open_port`, `wait_until_succeeds` with explicit timeouts, and `polling_condition` to fail early.
9. Shorten the intervals of the services under test, and reach time-driven expiry by stepping the clock or by configuration.
10. Keep cases independent; document those that depend on order, and what a failing one takes down with it.
11. A test that outgrows its class loses waits or is split, as [test-sizes.md](test-sizes.md) says; it does not move to a looser class.

### Store, closures, caches

12. Build the systems a guest switches to on the host, as `specialisation`s or as another node's `system.build.toplevel`, and activate them with `switch-to-configuration`.
    Evaluate in the guest only when that is what is tested.
13. When the guest evaluates a flake, register every input's source at its locked narHash in `additionalPaths`, take outputs only from a test cache, and set `max-jobs = 0` and `builders = ""`, so that a miss fails instead of building.
    - `max-jobs = 0` refuses every local build, `preferLocalBuild` included, whatever the setting's description says (Nix, `derivation-building-goal.cc`).
    - A derivation with `allowSubstitutes = false` (the NixOS toplevel, every `writeText*` and `runCommandLocal` output) is not substituted when Nix realizes it as a derivation, so it fails here.
      Set `always-allow-substitutes = true`, or realize output paths (Nix, `derivation-goal.cc`).
14. Ship no closure over a bare `.drv` into the guest, and a realized build closure only when the guest builds; see [The `.drvPath` footgun](#the-drvpath-footgun).
15. Build caches with `pkgs.mkBinaryCache` and sign them, since it does not: `nix store sign --store file://… --key-file` on a copy, or harmonia with `signKeyPaths`.
    Keep `require-sigs` on, trust only that key, make the test cache the only substituter, and pass no `--no-check-sigs`.
16. Judge presence and absence by the guest's Nix database (`nix-store --check-validity`, `nix path-info`), never by `test -e`: the mounted host store shows every path of the test's closure, registered or not.
    Keep paths that must be absent out of the `testScript`'s string context (`builtins.unsafeDiscardStringContext`), since `useNixStoreImage` copies every path the script names.
17. Use `useNixStoreImage` only when the mounted host store cannot serve; the image is rebuilt, uncached, on every run.
18. Harden a guest that runs Nix for offline use: `connect-timeout`, `hashed-mirrors = null`, `flake-registry = ""`, pinned `substituters`.

### Network and security

19. Give the guests no route out: no default gateway or nameserver beyond the test VLANs.
20. Use fixtures for secrets (generated keys, or clan vars generated by clan-core's executor), never real ones, and nothing that gitleaks would flag.
21. Test the production module with only the overrides the test needs, each named and justified, and no stand-in for the code under test.

### Meaning

22. Each case can fail: a mutant, a named check whose mutant covers it, or an argument that the assertion's negation is reachable ([check-vacuity.md](check-vacuity.md)).
    Assert outcomes (state, logs, records), not only that a command ran.
23. Comments state present constraints only: no history, ids or measurements (`preferences-style-and-conventions` §Code comments).

## Reference tests by scenario

Copy the closest before writing a new one.
Paths are in nixpkgs, `nixos/tests/`, unless they begin with `clan-core:`.

- Switching systems: `switch-test.nix`, with toplevels and `specialisation`s built on the host; `nix/upgrade.nix`, to a `specialisation`, offline.
- Substituting from a cache: `harmonia.nix`, a signed cache over HTTP.
  Take only `mkBinaryCache` and the substitution log from `binary-cache.nix`: it turns signature checks off and tests absence with `[ ! -d ]`.
- Evaluating a flake in the guest: `clan-core:checks/flash/flake-module.nix`, with inputs registered and passed by `--override-input`; `clan-core:checks/update/flake-module.nix`, with inputs in a `closureInfo`.
- Building offline in the guest: `nixos-rebuild-store-path.nix`, `nixos-rebuild-specialisations.nix`, `nixos-rebuild-target-host.nix` (two nodes), `installer.nix` (`extraDependencies`), `clan-core:checks/update/flake-module.nix`.

## The `.drvPath` footgun

What a `.drvPath` brings into the guest depends on its string context.

- **A bare `.drv`**, `builtins.unsafeDiscardOutputDependency x.drvPath`: do not ship it.
  `closureInfo` adds the outputs of every `.drv` in the graph, so the closure fails to build when one is missing on the builder, and silently includes them when all are there.
- **`x.drvPath` with its context**, as `system.includeBuildDependencies` ships it: the whole realized build closure, down to the bootstrap tools, with `x`'s own outputs.
  It is right only when the guest builds.
  In a substitution test a cache miss would then build in the guest, and the test would pass without substituting anything.
- **A substitution test** registers the running system's closure and, for evaluation, only the flake inputs' sources, sets `max-jobs = 0` (rule 13), and judges by the guest's database (rule 16).

## Debugging

- **A missing path.** A sandboxed test that needs store paths gets them from `closureInfo { rootPaths = [ … ]; }`.
  One that is left out shows as a failed download, not as a missing input.
  `nix build --dry-run` inside the test lists the paths it would fetch; add each to `rootPaths`.
- **A failing VM test.** Build and run the driver outside the sandbox, where it has a Python prompt with the machines as objects:

  ```bash
  nix build .#vmTests.x86_64-linux.mytest.driverInteractive
  ./result/bin/nixos-test-driver
  ```

  `server.shell_interact()` opens a shell in the VM, `server.screenshot("debug")` saves the screen, and `--keep-machine-state` keeps the disks between runs.
- **A failing container test.** It has no interactive mode; while it runs, its log names an `nsenter` command that enters each container.
  `enableDebugHook = true;` pauses a sandboxed test at its first failure, or at `debug.breakpoint()` in the script, and prints how to enter the sandbox; do not commit it (rule 6).
  clan-core's `pkgs/testing/inject_network.py` gives a paused container test a network, so that `nix build --dry-run` in it shows the missing paths.

## Where the framework is

In nixpkgs: `nixos/doc/manual/development/writing-nixos-tests.section.md` (the manual, with every driver method), `nixos/lib/testing/`, `nixos/lib/test-driver/`, `nixos/modules/virtualisation/qemu-vm.nix`, `pkgs/build-support/binary-cache/default.nix`.
In clan-core: `docs/src/guides/contributing/testing.md`, `lib/clanTest/flake-module.nix`, `lib/test/`.
