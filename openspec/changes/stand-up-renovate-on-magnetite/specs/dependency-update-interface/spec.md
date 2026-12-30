## ADDED Requirements

### Requirement: The updater runs on a fixed schedule within a bounded envelope

magnetite's evaluated configuration SHALL enable the nixpkgs `services.renovate` module for `sciexp/ironstar` and `sciexp/vanixiets`, on the schedule `*-*-* *:17:00` with up to ten minutes of timer jitter, with at most four commits per run, and with a unit run-time ceiling of fifty-five minutes, shorter than the forge credential's lifetime.

#### Scenario: The evaluated settings and timer are read

- **WHEN** `services.renovate.settings`, `systemd.services.renovate.serviceConfig` and `systemd.timers.renovate.timerConfig` are read from magnetite's evaluated configuration
- **THEN** the settings carry `platform` `github`, `repositories` exactly the served repositories, today `["sciexp/ironstar","sciexp/vanixiets"]`, `autodiscover` false, `onboarding` false, `requireConfig` `required`, `binarySource` `global`, `repositoryCache` `enabled` and `prCommitsPerRunLimit` `4`; the timer carries `OnCalendar` `*-*-* *:17:00` and `RandomizedDelaySec` `10min`; and the unit carries `Nice=10`, `CPUWeight=20`, `IOWeight=20`, `MemoryHigh=4G`, `MemoryMax=8G` and `RuntimeMaxSec=55min`

#### Scenario: The timer fires during a run

- **WHEN** `renovate.timer` elapses while `renovate.service` is still active
- **THEN** no second instance starts, because the unit is still active, under world assumption `A115 — systemd does not start an already-active service when its timer elapses`

### Requirement: The application key is read only by a privileged pre-start step

The App's private key SHALL be readable on magnetite only by root and SHALL be read only by a `+`-prefixed pre-start step of `renovate.service`, which mints a per-run installation token for the repositories in `services.renovate.settings.repositories` alone, naming them in the request, that reaches the Renovate process through a file in the unit's runtime directory that only the unit's own user and root can read; the token SHALL appear in no process's arguments, and the key SHALL appear in no unit credential, settings file or store path.

#### Scenario: The rendered unit is read

- **WHEN** the rendered `renovate.service` unit and the generator `renovate-github-app-secret-key` are read from magnetite's evaluated configuration
- **THEN** the unit has exactly one `+`-prefixed `ExecStartPre`, no `LoadCredential`, `services.renovate.credentials` is empty, `RuntimeDirectory=renovate` has mode `0700`, the script assigns `RENOVATE_TOKEN` from `/run/renovate/token` before `exec renovate`, and the generator's `key.pem` is owned by root with no `restartUnits`

#### Scenario: The sandboxed process looks for the key

- **WHEN** a process running as the unit's dynamic user, under the unit's sandbox, tries to open the key file's path
- **THEN** the open is refused, because the file is root-owned with mode `0400` and the dynamic user is neither root nor in a group with access

#### Scenario: The forge's answer lists other repositories

- **WHEN** the answer to the request for a token lists a repository more or less than those served, or lists none
- **THEN** `renovate.service` fails before Renovate starts, names both lists in the journal and keeps no token

#### Scenario: A run starts after the token file was left behind

- **WHEN** `renovate.service` starts
- **THEN** the pre-start step overwrites the token file with a freshly minted token, from which the main script and git's credential helper read during the run

### Requirement: The forge application holds a fixed permission set over the served repositories alone

The GitHub App `sciexp-renovate` SHALL hold exactly a fixed list of permissions, SHALL have its webhook inactive, SHALL have one installation, at `sciexp`, which selects at least the served repositories, and SHALL NOT be a bypass actor on their rulesets.
Each repository's rules SHALL ask for nothing the App lacks permission for.

#### Scenario: The App and its installation are read from the forge

- **WHEN** the App, its installations, and the served repositories' rulesets are read through the forge's API
- **THEN** the permissions are Contents write, Pull requests write, Issues write, Commit statuses read, Checks read and Metadata read, and no other; the webhook is inactive; the single installation lists every repository in `services.renovate.settings.repositories`, and the token of a run opens no other; and no ruleset's bypass actors include the App

#### Scenario: A served repository's rules are read

- **WHEN** `.github/renovate.json` of a served repository is read
- **THEN** the manager `github-actions` and `vulnerabilityAlerts` are switched off, because the App may neither change a workflow nor read GitHub's security alerts

### Requirement: Update tasks are attached per dependency kind in the repository's configuration

`.github/renovate.json` SHALL attach a complete post-upgrade task chain to each dependency kind whose update leaves a lock file or derived pin behind, as rules placed after every other rule in a fixed order, SHALL disable bun-manager updates of the npm Playwright packages, and SHALL carry no `gitIgnoredAuthors`.

#### Scenario: The repository configuration is read

- **WHEN** `.github/renovate.json` is read
- **THEN** after every other rule it carries, in order: manager `custom.regex` running `nix flake lock` with file filter `flake.lock`; manager `bun` running `nix run .#regenerate-bun-nix` with file filter `bun.nix`; manager `bun` with packages `playwright` and `@playwright/test` and `enabled` false; and manager `custom.regex` with packages `cameronraysmith/playwright-web-flake` and `pietdevries94/playwright-web-flake` running `nix flake lock`, `nix run .#bun-deps -- repin-playwright`, `bun install --ignore-scripts` and `nix run .#regenerate-bun-nix` in that order with file filters `flake.lock`, `packages/docs/package.json`, `bun.lock` and `bun.nix`; every task rule spells out `commands`, `fileFilters` and `executionMode` `branch`; there is no `gitIgnoredAuthors`; and `checks.x86_64-linux.renovate-config` passes with `--strict`

#### Scenario: A rule groups bun and flake-reference updates into one branch

- **WHEN** a rule groups bun-manager and `custom.regex` updates into one branch without its task object being the union of both chains
- **THEN** under A110 that branch runs only one chain, and this requirement is violated

#### Scenario: The Playwright chain is reordered before the generic rule

- **WHEN** the Playwright `custom.regex` rule is placed before the generic `custom.regex` rule
- **THEN** under A110 a Playwright flake bump runs only `nix flake lock`, which is why the order above is part of this requirement

### Requirement: Update task commands are admitted by the allowlist, and a check ties the repository's commands to it

magnetite's evaluated Renovate settings SHALL admit exactly six anchored task commands and no shell execution, and the flake check `renovate-allowed-commands` SHALL fail whenever the repository's or the module's rules ask for a task command those patterns do not admit, or ask for none at all.

#### Scenario: The evaluated allowlist is read

- **WHEN** `services.renovate.settings` is read from magnetite's evaluated configuration
- **THEN** `allowedCommands` is exactly `^nix flake lock$`, `^nix run \.#regenerate-bun-nix$`, `^nix run \.#crate2nix-regen$`, `^nix run \.#bun-deps -- repin-playwright$`, `^bun install --ignore-scripts$` and `^nix run \.#realize-pin -- [a-z0-9][a-z0-9-]* [0-9A-Za-z][0-9A-Za-z.+_-]*$`, and `allowShellExecutorForPostUpgradeCommands`, `allowScripts` and `exposeAllEnv` are unset

#### Scenario: The repository adds a command the instance does not allow

- **WHEN** a rule in `.github/renovate.json` gains a task command that no `allowedCommands` pattern matches
- **THEN** `checks.<system>.renovate-allowed-commands` fails and names the command, before the change can land

#### Scenario: Every task rule is removed

- **WHEN** neither `.github/renovate.json` nor the module's global rules carry any task command
- **THEN** the check fails rather than passing vacuously

### Requirement: The tools on the updater's path match the repository's declarations

`systemd.services.renovate.path` SHALL include `config.nix.package`, the bun derivation the repository's default development shell carries, `bash` and `cargo`, and magnetite's evaluation SHALL fail with an assertion message when that bun's version differs from the version in `package.json`'s `packageManager` field.

#### Scenario: The repository moves to a new bun

- **WHEN** `package.json`'s `packageManager` names a bun version different from the bun on the updater's path
- **THEN** evaluation of magnetite's configuration fails with the assertion's message, so no host is deployed with a bun that could rewrite `bun.lock` differently

#### Scenario: The unit's path is read

- **WHEN** the unit's path is read from magnetite's evaluated configuration
- **THEN** it contains nix at the daemon's version, bun at `packageManager`'s version, `bash` and `cargo`

### Requirement: The rules name every update that waits for a person, and the updater never labels for the queue

`.github/renovate.json` SHALL set `automerge` to true for the repository as a whole and to false for each update that waits for a person.
While its last rule matches every package and sets `automerge` and `platformAutomerge` to false, every update waits for a person, whatever the other rules say.
It SHALL set `prConcurrentLimit` to 3 for the updates that wait for a person and to 0, no limit, for all others. It SHALL set no `schedule` for the file as a whole, so that an update is proposed at the next hourly run, and `updateNotScheduled` false, so that a weekly pull request changes only on its day.
Neither those rules nor the module's global settings SHALL name the merge queue's label `merge-queue` in `addLabels` or `labels`.

#### Scenario: The updates that wait for a person are read

- **WHEN** the rules are read in their order, in which a later rule wins
- **THEN** `automerge` is false for every update that writes `bun.lock`, for the Playwright flake input, for the flake inputs `nixbot`, `clan-core`, `gitea-mq`, `hermes-agent`, `iets`, `niks3`, `nix-grpc-store`, `sops-nix` and `tincr`, for `comin`, for the Rust nightly channel, for versions written by hand under `modules/`, `pkgs/` and `scripts/`, and for every package pin that the rules do not name as merging by itself

#### Scenario: A package pin that merges by itself is read

- **WHEN** the rules let a package pin merge by itself
- **THEN** its release must be three days old by a date that its supplier cannot write, or for `stencil-tern` by the date in its supplier's record, and `checks.<system>.renovate-config` fails otherwise

#### Scenario: Another served repository's rules are read

- **WHEN** the rules of `sciexp/ironstar` are read
- **THEN** `automerge` is false for the repository as a whole and true only for the one pull request that carries its crates

#### Scenario: Update pull requests are read after a run

- **WHEN** the update pull requests opened by a run are read through the forge's API
- **THEN** none carries the `merge-queue` label, and the updater has switched native auto-merge on only for those whose rules set `automerge` to true

### Requirement: A full dry run writes nothing to the forge and records each would-be commit

While magnetite's evaluated `services.renovate.settings.dryRun` is `full`, a run SHALL create no branch, commit, pull request, comment or issue on any repository it serves, and its journal SHALL record, for each branch it would write, a `DRY-RUN: Would commit files` line naming the file set, together with each task command it ran and any refusal by the allowlist.
While a temporary `branchPrefix` is set for such a run, every branch it would write SHALL be named under that prefix.

#### Scenario: A dry run is started by hand

- **WHEN** the operator starts `renovate.service` with `dryRun` `full`
- **THEN** the forge shows no new branch, pull request, comment or issue from the App, and `journalctl -u renovate.service` shows the minted-token step, each task command executed, and each would-be commit's file set

### Requirement: This capability states its own trust boundary

This capability SHALL state what its properties guarantee and what they do not, and SHALL NOT be described, by itself or in any downstream report, as an end-to-end guarantee that every update commit is consistent or that update pull requests are safe to merge.

#### Scenario: The properties above are read as a set

- **WHEN** the properties of this capability are read as a set
- **THEN** what they establish is that the updater on magnetite is configured for named repositories on a fixed schedule within a bounded envelope, that its application key is reachable only from a privileged pre-start step and its token only from its own process tree for at most one run, that the App holds a fixed permission set over those repositories with no bypass, that the repository asks for task chains per dependency kind which the allowlist admits, that the tools on its path match the repository's declarations, that it gives merge authorization only where the rules allow it, and that a full dry run writes nothing

#### Scenario: What lies outside the boundary is read

- **WHEN** a reader asks what these properties do not establish
- **THEN** they do not establish GitHub's token lifetime, scoping or commit signing (A107, A108), Renovate's task ordering, admission, rule merging or commit-despite-failure behaviour (A109–A111), its treatment of foreign branches and dashboards or its dry-run behaviour (A112, A113), that magnetite's daemon admits the updater's account (A114), that a task command succeeds on a given upstream release, that upstream releases are themselves correct, or that the hosted updater has been stopped, which is an operator act on the forge
