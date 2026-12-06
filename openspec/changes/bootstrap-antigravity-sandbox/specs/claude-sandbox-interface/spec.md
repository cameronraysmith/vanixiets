## MODIFIED Requirements

### Requirement: The setup box holds a fixed bootstrap

(R3) The setup box SHALL hold a fixed bootstrap generated from `lib/caches.nix`: `#!/bin/bash`; one `nix run` command, split by `\` continuations into lines of at most 200 columns, with the two caches, their keys and `accept-flake-config false`, on `git+https://github.com/cameronraysmith/vanixiets?ref=main&shallow=1#claude-sandbox-setup`; and `exit 0`.

**Relies on**: A170, A175, A184, A187, T5.

**Discharged by**: the `claude-sandbox-setup-script` check.

#### Scenario: The documented bootstrap drifts

- **WHEN** `lib/caches.nix` changes, a bootstrap line exceeds 200 columns with a tab counting 8, or the bootstrap in the app module's comment or the profile's README differs from the lines the check generates
- **THEN** the `claude-sandbox-setup-script` check fails evaluation, naming the wide line or the file

#### Scenario: A commit changes the setup app

- **WHEN** a commit on `main` changes `modules/apps/sandbox-setup.sh`
- **THEN** the setup box is unchanged, and the next environment snapshot runs the changed app

### Requirement: The setup logic is the claude-sandbox-setup app

(R4) The setup logic SHALL be the flake app `claude-sandbox-setup`, declared in `modules/apps/sandbox-setup.nix` with its text in the co-located `sandbox-setup.sh`, built by `writeShellApplication` so that its build shellchecks it.

**Relies on**: A177.

**Discharged by**: the app's build, which the `claude-sandbox-setup-script` check depends on.

#### Scenario: The script has a shellcheck finding

- **WHEN** `modules/apps/sandbox-setup.sh` holds a construct shellcheck reports
- **THEN** the app's build fails, and with it the `claude-sandbox-setup-script` check
