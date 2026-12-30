## Purpose

Keeping each package built from a pinned upstream release current without a person running a script: every new stable release is proposed in an update pull request, with every digest the package needs already derived and checked, and a person decides whether it merges unless the rules name the package as one that merges by itself.

## ADDED Requirements

### Requirement: Each new stable release of a package with a package pin is proposed, in the weekly pull request or in one of its own

For every package pin the dependency updater reads, a release newer than the one the pin records SHALL be proposed in the weekly pull request.
A package that the rules name as merging by itself, or as held for approval on the dependency dashboard, SHALL instead be proposed in an update pull request of its own.
While an update pull request is open, a still newer release SHALL replace the proposal in it rather than open a second one.

**Discharged by**: the `package-version-refresh-interface` requirements `One custom manager reads every package pin and names the package` and `The pin rule fixes the branch, the task and the update window`; resting on world assumptions `A226 — Renovate 44.247.1 ships the jsonata custom manager and custom datasources` and `A229 — Renovate proposes only releases newer than the current one, and no unstable release over a stable one`.

#### Scenario: An upstream publishes a new release

- **WHEN** the upstream of a package with a package pin publishes a stable release newer than the one the package pin records, and the dependency updater runs inside the update window
- **THEN** the weekly pull request proposes that release afterwards, or, for a package that the rules name as merging by itself, an update pull request for that package alone once the release is three days old

#### Scenario: The upstream publishes again before the pull request merges

- **WHEN** an update pull request that proposes a package is open and the package's upstream publishes a newer stable release
- **THEN** the next run that may update the pull request moves it to the newer release, and no second update pull request exists for the package

### Requirement: Package updates never move a package to an older release, or from a stable release to an unstable release

The dependency updater SHALL NOT propose a release older than the one a package pin records, and SHALL NOT propose an unstable release for a package whose package pin records a stable release.

**Discharged by**: world assumption `A229 — Renovate proposes only releases newer than the current one, and no unstable release over a stable one`, together with the `package-version-refresh-interface` requirement `The pin rule fixes the branch, the task and the update window`, which sets no rule that admits unstable releases.

#### Scenario: The upstream publishes a release candidate

- **WHEN** the upstream of a package whose package pin records a stable release publishes an unstable release newer than it
- **THEN** no update pull request proposes the unstable release

#### Scenario: An upstream withdraws its newest release

- **WHEN** an upstream withdraws the release a package pin records, so that its newest remaining release is older
- **THEN** no update pull request proposes the older release, and the operator decides by hand whether to move the package back

### Requirement: Every pushed package update commit is a consistent commit

Every commit the dependency updater pushes for a package update SHALL be a consistent commit as pushed: the package pin SHALL record the proposed release, every artifact's digest SHALL be the digest of that release's artifact for its platform, and every companion file of the package SHALL agree with that release.
No package update SHALL need a follow-up commit or an instruction to a person to become consistent.

**Discharged by**: the `package-version-refresh-interface` requirements `The realizer realizes one version of one package, total over every source and artifact kind`, `The realizer writes only the package pin and the files its typed companions name` and `The pin rule fixes the branch, the task and the update window`; resting on world assumptions `A228 — Renovate compiles a post-upgrade command as a template, admits it only through allowedCommands, and passes the task no forge credential` and `A230 — An upstream's checksum file states the digests of the artifacts it publishes for that release`.

#### Scenario: A package with a companion file is updated

- **WHEN** the dependency updater pushes an update of a package that declares a companion file
- **THEN** the pushed commit carries the package pin, its digests and the companion file for the same release, and the repository's required checks that compare them pass without another commit

#### Scenario: A package publishes binaries for several platforms

- **WHEN** the dependency updater pushes an update of a package used on four platforms
- **THEN** the package pin in the pushed commit records, for each of the four platforms, the digest of that platform's artifact of the proposed release

### Requirement: An update that cannot be completed never lands with a stale digest

When the digests or companion files for a proposed release cannot be determined, the update pull request SHALL show that the update failed, and its required checks SHALL fail rather than pass with a digest from an earlier release.

**Discharged by**: the `package-version-refresh-interface` requirements `The realizer leaves every file as it was when it fails or runs out of time` and `Every package pin is validated when the flake is evaluated`; resting on world assumption `A228 — Renovate compiles a post-upgrade command as a template, admits it only through allowedCommands, and passes the task no forge credential`, and on the build service refusing an artifact whose digest does not match its package pin.

#### Scenario: The upstream's checksum file is missing

- **WHEN** a release's checksum file cannot be fetched while the dependency updater prepares an update
- **THEN** the update pull request carries a comment from the dependency updater saying the update failed, and the build service fails the required check that builds the package

### Requirement: A malformed package pin fails a required check before it can merge

A package pin that names no upstream, no release, an artifact kind or source kind the repository does not define, a platform without a digest, or a file outside the package's own directory that no companion entry names SHALL fail a required check of any pull request that contains it.

**Discharged by**: the `package-version-refresh-interface` requirements `Every package pin is validated when the flake is evaluated`, `A file outside the package's directory changes only through a typed companion entry` and `The pin contract and the realizer are each guarded by a small check with a declared size class`.

#### Scenario: A pin loses a platform's digest

- **WHEN** a pull request changes a package pin so that one platform the package is used on has no digest
- **THEN** a required check of that pull request fails naming the package and the missing platform

### Requirement: Each package has exactly one updater

A package whose package pin the dependency updater reads SHALL have no other updater: no script or recipe in the repository SHALL propose or rewrite that package's release, and the flake-input updater SHALL never change its package pin.

**Discharged by**: the `package-version-refresh-interface` requirement `A migrated package keeps no updater of its own`.

#### Scenario: A package migrates

- **WHEN** a package's package pin is first read by the dependency updater
- **THEN** the same commit removes the package's own update script and its entry in the repository's list of update commands

### Requirement: The weekly pull request opens only inside the update window, and package updates open in bounded numbers

The dependency updater SHALL open or update the weekly pull request only inside the update window, Saturday from 2:00 to 3:59 AM in New York.
The update pull requests of single packages SHALL open only from 2:00 to 3:59 AM in New York, unless a person asks for one on the dashboard.
The updater SHALL open at most four update pull requests in any clock hour, and none that waits for a person while three are open.

**Discharged by**: the `package-version-refresh-interface` requirement `The pin rule fixes the branch, the task and the update window`; resting on world assumption `A227 — Renovate 44.247.1 honours schedule and limits inside a package rule and counts them across the repository`, and on the `dependency-update-interface` requirement `The updater runs on a fixed schedule within a bounded envelope`.

#### Scenario: A release appears outside the window

- **WHEN** an upstream publishes a new release on a Tuesday
- **THEN** the weekly pull request does not take it up before the next Saturday at 2:00 AM in New York

#### Scenario: Many packages have new releases at once

- **WHEN** ten packages that merge by themselves have new stable releases at the same time
- **THEN** at most four of their update pull requests are opened per clock hour, and all ten may be open at once

### Requirement: Only named package updates merge by themselves

The dependency updater SHALL give merge authorization only for the updates of packages that the repository's rules name as running as no service, signing nothing and being given no login, and only once the release is three days old.
Every other package update pull request SHALL wait for a person's.
Each one SHALL land only after every required check has passed.

**Discharged by**: the `package-version-refresh-interface` requirement `The pin rule fixes the branch, the task and the update window`, which holds each package update for a person unless a later rule names the package, and the `dependency-update-interface` requirement `The rules name every update that waits for a person, and the updater never labels for the queue`.

#### Scenario: A package update pull request is opened

- **WHEN** the dependency updater opens or updates a package's update pull request
- **THEN** it carries merge authorization only if the rules name the package as one that merges by itself, or a person gave it
