# On-demand darwin clone tests

Paths in this file are relative to `modules/`, except those that begin with `modules/` or `pkgs/`.

A darwin clone test runs in a disposable macOS virtual machine on stibnite, cloned from a suspended base and deleted after the run.
Tests are declared as `darwinVmTests.aarch64-darwin.<name>` (`vm-tests/darwin/default.nix`): a reduced nix-darwin configuration of the fleet's modules with fixtures, a script, mutants the script must fail, and the packages a passing run records.
Two are declared, both in `vm-tests/darwin/fleet-convergence.nix`:

- `fleet-convergence`: a Mac that takes signed releases by itself, with nobody logged in and after a restart with a person at the desktop.
- `fleet-convergence-stibnite`: the same for the host name stibnite, whose person must be logged in. It evaluates only while the settings that decide about a release are those of the real stibnite, but for the ones it lists.

The framework is the runner, the guest agent `pkgs/by-name/tart-guest-agent`, the driver check `checks.aarch64-darwin.darwin-vm-test-driver`, the evaluation gate `modules/checks/darwin-vm-test-evaluates.nix`, and the baked base `vanixiets-darwin-base` on stibnite.
The runner is `apps.aarch64-darwin.darwin-vm-test` (`pkgs/by-name/darwin-vm-test`), a Python program over nixpkgs' test driver whose `TartMachine` runs each command as root through `tart exec`; it uses nixpkgs' Tart by store path.

```sh
just host darwin-vm-test-bake                        # the base, once and after it goes stale
just host darwin-vm-test <name>                      # one test
just host darwin-vm-test <name> --mutant <mutant>    # one of its mutants
```

The app runs only on stibnite, as its deploy account, and refuses while another macOS guest runs under Tart: Apple's licence allows two, and the second stays free.

## The base

The base, `vanixiets-darwin-base` in `~/.tart`, is made from Cirrus's `macos-tahoe-vanilla` image, macOS 26.6.2 past setup with System Integrity Protection on, pulled from `ghcr.io/cirruslabs/macos-tahoe-vanilla` by its pinned digest (`flake.lib.darwinVmTestBase`, `vm-tests/darwin/base.nix`); if Cirrus removes that digest, a newer one is pinned and the base baked again.

The bake (`just host darwin-vm-test-bake`) does this:
- it adds the Tart guest agent built from source (`pkgs/by-name/tart-guest-agent`) as a root daemon serving `tart exec` before any login;
- it adds the fleet's Nix installed by hand from stibnite's store, a key the run cache signs with, and a seeded store;
- it turns Gatekeeper on and network time off;
- it removes the image's automatic login as `admin`, so a clone boots with no one logged in;
- it suspends the VM.

The bake installs no nix-darwin.

A command the guest agent runs has no Full Disk Access, so macOS denies it some writes, `/etc/fstab` among them.
The bake therefore gives `admin` a guest-local ssh key and runs such a step as `/usr/bin/ssh admin@localhost 'sudo -n …'` through `tart exec`, on the guest's own loopback.
For this, Remote Login stays on in the base, with sshd taking keys only.

The system's APFS container keeps the image's size, about 44 GB: macOS refuses to delete the recovery container that follows it while System Integrity Protection is on, and the image's free space lies after the recovery container.
The Nix store gets that free space as an APFS container of its own, mounted at `/nix`, once the bake has repaired the partition map that enlarging the disk leaves too small.
The bake refuses any disk layout other than the source image's.
It fails when the store's container comes out more than 1 GB short of the free space or of what the bake added to the disk.
The homes, `/var` and the guest's temporary files stay on the system container, so a test that writes there has its free space, which the manifest records.

The bake writes a manifest beside the base, in `~/.tart/vanixiets-darwin-base/`, holding the base's MAC address, the store container's size and the system container's free space among the rest.
A run refuses the base when its digest, agent or Nix differs from the revision's, when `tart list` shows no base, or when the base's MAC differs from the manifest's.

Each run resumes a clone rather than booting it and sets the guest's clock from stibnite's.
It moves the test configuration's closure into the guest from a harmonia cache bound to the clone's gateway, or through `tart exec` when the guest cannot fetch the cache within 10 seconds.
A Local Network prompt on stibnite is never answered.
A clone can be resumed only while stibnite's screen is unlocked: macOS keeps the key of the saved memory from a locked session, `tart run` ends with "permission denied", and the run waits ten minutes for the guest.

The bake runs from Terminal.app on stibnite or over ssh into stibnite.
The reason is its first contact with the guest, which runs Apple's `ssh`: started from an agent's session or another terminal app, that `ssh` raises the Local Network prompt, and that prompt is never answered.

The manifest refusal passes its driver cases but has not yet run against a clone.

## Records

Records live under the records root `/Users/Shared/vanixiets` (`devloopCollection.darwinVmTestRecordsRoot`), which belongs to stibnite's deploy account with mode 0755; the app refuses to run when it belongs to another account or is writable by others.
Every run appends one row in `devloop.runtime_test_result`'s shape to the root's `darwin-vm-test/runtime-test-result.jsonl` (`devloopCollection.darwinRuntimeTestResultFile`), which stibnite's collector ships into that table beside pyrite's weekly results.
A run whose every assertion passed, and that ran no mutant, also writes the root's `darwin-vm-test/passed/<test>/<output-hash>.json` for the configuration's toplevel and for each exercised package, holding the base's manifest and the closure path taken.
No run has written either file yet.
`apps.test-account-reset` (`pkgs/by-name/test-account-reset-gate`) runs the reset only when such a record of the clone test `darwin-test-account-reset`, owned by that account, names its exact output and the outcome `passed`; that test is not defined, so the app refuses every run.

## Classes and the sandbox exception

Each test declares its class in `testSizes.darwinVmTests` beside its definition; a test with no entry fails evaluation, and `checks.aarch64-darwin.test-size-classes` compares the names with the entries.
A test is declared medium with `measured = false` when added and set from its first run.
The app arms a timer at the class limit when the clone resumes, with the closure transfer and any restart inside it; when it fires, the run ends `timed_out` and the clone is deleted.
A clone test reaches outside any build sandbox, to Tart and Virtualization.framework, a harmonia listener and stibnite's clock.
For that reason it is an exception to the rule that a runtime test is a derivation, and is an app rather than a check.

Every pull request evaluates each test, its mutants and its exercised packages through `checks.aarch64-darwin.darwin-vm-test-evaluates-<name>`, and `checks.aarch64-darwin.darwin-vm-test-driver` compiles every script and runs `TartMachine` against a stub `tart`.
A new clone test needs its `testSizes.darwinVmTests` entry and a `testSizes.checks` entry for its `darwin-vm-test-evaluates-<name>` check.

What a passing run does not cover: how a person's Mac differs from the clone (hardware, FileVault, when the store volume mounts, the person's own state), Tart's or Virtualization.framework's correctness, and anything a desktop session would show.
