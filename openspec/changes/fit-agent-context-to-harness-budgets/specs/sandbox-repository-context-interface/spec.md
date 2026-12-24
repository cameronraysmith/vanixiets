## ADDED Requirements

### Requirement: Setup composes the repository's context before it exits

(R1) For a profile whose `flake.lib.sandboxSetupProfiles` entry sets `repositoryContext`, `sandbox-setup` SHALL, after a successful activation and before it exits or starts any step in the background, run the activated home's `apm-context-compile --auto --if-stale` as the profile's user, with `HOME` set to its home, in the git top level of the directory `SANDBOX_CLONE` names, or of its working directory when that is unset, when that holds an `apm.yml` named `vanixiets`.

**Discharged by**: `sandbox-setup-select.sh`, which only `sandbox-setup` includes; `repositoryContext` in the profile table; `apm-context-compile` in the `antigravity` home's packages.

**Relies on**: A622 (the install runs from the repository root); A685.

**Trust boundary**: it guarantees that the files exist when setup exits, unless the line in `setup.log` reports a failure; it does not guarantee that the platform reads them on the conversation's first turn (A682), nor that the checkout is at the commit whose home setup activated.

#### Scenario: A conversation's setup in an Antigravity environment

- **WHEN** `sandbox-setup` finishes for the `antigravity` profile in a fresh environment
- **THEN** the checkout holds `AGENTS.md` and `CLAUDE.md`, and `setup.log`'s last composition line reports exit status 0

### Requirement: The composition is bounded and logged

(R1a) The step of R1 SHALL be stopped after 30 seconds, and SHALL append one line to `setup.log` naming the step, its exit status, its seconds, and the composed `AGENTS.md`'s size and budget.
For a profile that sets `repositoryContext`, setup SHALL instead append one line saying why the step did not run, when the activation did not succeed, git finds no checkout it accepts, or the checkout is another repository.

**Discharged by**: `sandbox-setup-select.sh`.

#### Scenario: The composer hangs

- **WHEN** `apm-context-compile` has not exited 30 seconds after the step started
- **THEN** it is stopped, `setup.log` records the step with the timeout's status and about 30 seconds, and setup continues

#### Scenario: The checkout belongs to another account

- **WHEN** git refuses the checkout because another account owns it
- **THEN** `setup.log` holds the line `repository-context=skipped` with git's reason, and setup continues

### Requirement: Setup writes only the composed files and their stamp into the checkout

(R2) The step of R1 SHALL write nothing into the checkout but `AGENTS.md`, `CLAUDE.md`, `.agents/.context-inputs-sha256` and `.agents/.context-compile-key`, each of which the repository's `.gitignore` ignores.

**Discharged by**: `apm-context-compile`, which writes those four files and stages its work outside the checkout.

**Reconciliation**: `sandbox-closure-pointer-interface` R7b states that `sandbox-setup` writes nothing into the checkout; these four files are the exception, and R7b is restated to name it when the later of the two capabilities is archived.

#### Scenario: The checkout after setup

- **WHEN** setup has finished
- **THEN** `git status --porcelain` in the checkout prints nothing, `.git/config` and `.git/hooks/` are as the platform's clone left them, and direnv reports the checkout's `.envrc` blocked

### Requirement: A failed composition does not fail setup

(R3) A non-zero exit or a timeout of the step of R1 SHALL be recorded in `setup.log` and SHALL NOT change `sandbox-setup`'s exit status or stop its later steps.

**Discharged by**: the step's status handling in `sandbox-setup-select.sh`.

#### Scenario: The composer fails

- **WHEN** `apm-context-compile` exits non-zero during setup
- **THEN** `setup.log` records the status, and setup's own exit status and its later steps are what they would have been without the step

### Requirement: The dev shell's hook finds the stamp setup wrote

(R4) The `apm-context-compile` in a profile's home SHALL be the flake's `packages.<system>.apm-context-compile` at the commit the home was built from, so that the key it records is the one that commit's dev shell compares.

**Discharged by**: the `antigravity` home's reference to the flake's package.

#### Scenario: The person enters the dev shell at the commit setup activated

- **WHEN** the checkout is at the commit whose home setup activated and the person first enters the dev shell
- **THEN** the hook does not run the composer, and `AGENTS.md` and `.agents/.context-compile-key` are unchanged

#### Scenario: The checkout is at another commit

- **WHEN** the checkout's commit differs from setup's and its composer's store path differs too
- **THEN** the hook composes the checkout's own fragments once, and the files are those its dev shell would have written without setup
