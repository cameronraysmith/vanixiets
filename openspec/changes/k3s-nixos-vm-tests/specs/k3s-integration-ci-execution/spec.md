## ADDED Requirements

### Requirement: The tests with virtual machines are runtime tests

Each test of this change that boots a virtual machine SHALL be an attribute of `vmTests.<system>`, where the system is that of the host that runs it, SHALL declare its size class there, and SHALL be run on a machine that can start them, not by a pull request.
Its script SHALL need no more than the 15 minutes of the class `large`; a longer one is split into two tests.

**Commentary**: those with x86_64-linux machines run on pyrite, the fleet's only host with `/dev/kvm`.
**Relies on**: world assumption A32, for magnetite's lack of `/dev/kvm`.

#### Scenario: A test outlasts its class

- **WHEN** a test's script runs longer than the limit of its declared class
- **THEN** the test driver ends it and the test fails

### Requirement: One source gives the tests for both processors

Each runtime test of a cluster from Git SHALL come from one source for x86_64-linux machines and for aarch64-linux machines, and pyrite SHALL run the first with KVM.

**Evidence**: for aarch64-linux, `cluster-local` has run on a Mac and passed. `vmTests.aarch64-darwin` also holds the three `cluster-from-git` tests; they evaluate and have not run.
**Commentary**: a Mac can be the host of the second, by hand. Each ready-made image is pinned with one hash for each processor. A run on a Mac needs a builder for aarch64-linux.

#### Scenario: A test is written for one processor

- **WHEN** a runtime test of a cluster from Git has machines of one processor only
- **THEN** this requirement is open for that test, and its x86_64-linux run is not cited for aarch64-linux

### Requirement: A pull request evaluates each runtime test and runs none

Each runtime test of this change with x86_64-linux machines SHALL have a check that evaluates it, named `vm-test-evaluates-<name>`, and no check SHALL depend on a virtual machine being run.
A green pull request SHALL NOT be cited as evidence that a runtime test passes; a log of a run is.

**Scope**: a pull request does not evaluate the variants for a Mac. It only compares their names with the declared size classes.

#### Scenario: A runtime test stops evaluating

- **WHEN** a change breaks the evaluation of a runtime test
- **THEN** its `vm-test-evaluates-<name>` check fails and the change does not merge

### Requirement: Steps that need the network are not checks

Pinning a program in the fleet's cache and asking the cache for its closure SHALL run outside the Nix build, and a failure SHALL stop the commit from reaching the cluster branch of a real cluster.

**Relies on**: world assumption A13.

#### Scenario: The cache lacks a path

- **WHEN** the cache does not serve one path of a program's closure
- **THEN** the step fails and names the path, and the commit does not reach the cluster branch

### Requirement: The k3d cluster stays as it is

This change SHALL NOT edit `kubernetes/clusters/local*`, `kubernetes/nixidy/`, `kubernetes/tests/local-k3d/`, `modules/nixidy.nix`, `modules/apps/cluster/` or the `integration` job of `.github/workflows/test-cluster.yaml`.

#### Scenario: A change touches the k3d cluster

- **WHEN** a pull request that implements this change shows one of these paths in its diff
- **THEN** review refuses it
