## ADDED Requirements

### Requirement: No live step with system-level effects runs on a person's Mac before it has passed in a clone

A live step whose effects may be system-level SHALL NOT be taken on a person's Mac until the same program or configuration, in the same build, has a passing record from a clone test that exercises those effects; the test account's reset SHALL refuse to run on a person's Mac without such a record.
This relies on world assumption A579 for what a clone's pass says of a Mac, and on the incident recorded in world assumption A567.

#### Scenario: The reset has passed in a clone

- **WHEN** the operator starts the test account's reset on stibnite and a passing record of the reset test names that exact build of the reset
- **THEN** the reset proceeds

#### Scenario: The reset has not passed in a clone

- **WHEN** the operator starts the test account's reset on stibnite and no passing record names that build
- **THEN** it refuses before changing anything, naming the build it would have run and the clone test to run first

#### Scenario: A live step outside the reset

- **WHEN** an agent proposes a live step with system-level effects on a person's Mac
- **THEN** the proposal cites the passing record of a clone test that exercised it, or it is not taken

### Requirement: A clone test leaves the Mac it runs on as it found it

A clone test SHALL change nothing on stibnite but its own base, its clones, its records and the files its own run builds, SHALL start no service on stibnite that outlives the run, SHALL give no program on stibnite a privacy grant, and SHALL NOT start while another macOS virtual machine runs on stibnite.
This relies on A568, A571, A574, A575 and A576.

#### Scenario: After a run

- **WHEN** a clone test run ends, passing or failing
- **THEN** stibnite's configuration, accounts, privacy grants and running services are as they were before it, and no process the run started is still running

#### Scenario: On another Mac

- **WHEN** a clone test is started on a host other than stibnite
- **THEN** it refuses before creating anything, naming the host

#### Scenario: Another virtual machine is running

- **WHEN** a clone test is started while another macOS virtual machine runs on stibnite
- **THEN** it refuses before creating anything, naming the running machine

### Requirement: A Mac's first activation and its restart are tried in a clone

A configuration made of the fleet's darwin modules under test SHALL be activated on a fresh Mac in a clone and the clone restarted, and the run SHALL pass only when the outcomes its sound-configuration scenario lists all hold.
This relies on A568, A569, A570, A573, A579 and A581.

#### Scenario: The configuration is sound

- **WHEN** the first-activation test runs on the current revision
- **THEN** all of the following hold, and the run leaves a passing record naming the configuration's build:
  - the activation completes;
  - every declared account has its recorded identifier, and no administrative authority it was not given;
  - after the restart, every service the configuration starts at boot is running or has completed;
  - the home's secrets are present after the restart without anyone logging in;
  - a change to name resolution takes effect at the next activation without manual repair.

#### Scenario: An account has another identifier

- **WHEN** the configuration records an account whose identifier on the Mac differs from the recorded one
- **THEN** the activation stops before it changes the Mac, naming the account, and the test fails

#### Scenario: A boot-time service is missing

- **WHEN** the configuration lacks what installs the home's secrets at boot
- **THEN** after the restart the secrets are absent and the test fails, naming them

### Requirement: The test account's reset is tried in a clone without touching any other account

The fleet's own build of the test account's reset SHALL be run in a clone, as stibnite's test account, logged out, through each refusal and each reset mode, with the clone off the network while it bears stibnite's name; the run SHALL pass only when no privacy grant reset was requested during it and another account's preferences and home are unchanged.
This relies on A567, A570, A573 and A583.

#### Scenario: The reset is sound

- **WHEN** the reset test runs on the current revision
- **THEN** each refusal names its cause, both resets complete, no other account's state changes, and the run leaves a passing record naming the reset's build

#### Scenario: The reset requests a privacy grant reset

- **WHEN** the reset under test asks for privacy grants to be reset
- **THEN** the test fails, naming the reset request the clone's log recorded

### Requirement: A clone test carries one size class, measured as soon as it runs, and fails past it

A clone test SHALL carry exactly one size class, declared where the test is defined, marked unmeasured until its first run and then set from that run's measurement; a clone test whose assertions, from the clone's resumption to the last of them, outlast its class SHALL fail and leave no clone running.
This relies on A569 and A581.

#### Scenario: A test without a class

- **WHEN** a clone test is defined with no size class
- **THEN** the repository fails to evaluate, naming the test

#### Scenario: A test that has never run

- **WHEN** a clone test is added and has no measured run
- **THEN** it carries the medium class, marked as unmeasured, until its first run measures it

#### Scenario: A test outlasts its class

- **WHEN** a clone test is still asserting when its class limit elapses
- **THEN** it fails, its clone is stopped and deleted, its result is recorded as timed out, and no passing record is written

### Requirement: Every clone test run is recorded where the fleet's runtime test results are

Every clone test run, passing, failing or timed out, SHALL be recorded in the store of runtime test results beside the NixOS runtime tests' weekly results, with its host, test, revision, class, limit, outcome and times.

#### Scenario: A run ends

- **WHEN** a clone test run ends on stibnite and stibnite's records have been collected
- **THEN** the runtime test results hold one entry for it, with host stibnite and its outcome

### Requirement: A pull request that breaks a clone test's configuration fails

A pull request after which a clone test's configuration no longer evaluates, or after which the machinery driving clone tests no longer behaves as specified, SHALL fail the pull-request gate, naming the test or the machinery, without starting a clone.

#### Scenario: A module change breaks a test configuration

- **WHEN** a pull request changes a darwin module so that a clone test's configuration fails to evaluate
- **THEN** the gate fails, naming the clone test

### Requirement: Every assertion of a clone test is seen failing on a mutant before it is trusted

Each assertion of a clone test SHALL have a mutant that fails it, run before the test's first passing record is relied on; an assertion whose mutant cannot be made to fail in a clone SHALL be removed from the test, with the reason recorded, rather than kept.
This relies on A579.

#### Scenario: A mutant passes

- **WHEN** a mutant meant to fail an assertion passes in a clone
- **THEN** the assertion is removed or rewritten, and the test is not relied on until its mutant fails
