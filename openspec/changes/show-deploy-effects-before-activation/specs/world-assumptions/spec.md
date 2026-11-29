## ADDED Requirements

### Requirement: A395 — sops-nix records each secret's owner, group and mode in manifests named by a fixed name

It is true of sops-nix at the locked revision, independent of what this fleet builds, that a system's secrets are written as a store path named `manifest.json`, its `neededForUsers` secrets on NixOS as one named `manifest-for-users.json`, and that each records every secret's owner, group and mode.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Read at the source at apply

- **WHEN** sops-nix `d5abe5e5` is read at `modules/sops/manifest-for.nix`, `modules/sops/default.nix:568` (`system.build.sops-nix-manifest`), `modules/sops/secrets-for-users/default.nix:87` (`sops-nix-users-manifest`) and `modules/nix-darwin/default.nix:415`
- **THEN** each manifest holds a `secrets` list and a `secretsMountPoint`, and each entry of the list records the secret's `name`, `path`, `owner`, `uid`, `group`, `gid` and `mode`

#### Scenario: Observed on every run of the tool

- **WHEN** the collector searches the new system's closure for store paths named `manifest.json` and `manifest-for-users.json` that carry `secrets` and `secretsMountPoint`
- **THEN** the paths it finds equal the evaluated `sops-nix-manifest` and `sops-nix-users-manifest`

#### Scenario: The manifest is renamed or reshaped

- **WHEN** the new system's evaluated manifest path is not found in its closure by that name, or a found manifest lacks an entry's owner, group or mode
- **THEN** this assumption is void, and the `deploy-preview-interface` requirements `Secrets manifest diff` and `A secret whose owner, mode or readable group changes is a hard stop` lose their discharge until the search is revised

### Requirement: A396 — Dry activation changes nothing and prints its unit lists in a fixed form

It is true of nixpkgs at the locked revision, independent of what this fleet builds, that `switch-to-configuration dry-activate` changes no unit's state and prints, for system and user units, the units a switch would stop, not restart, reload, restart and start, each list under a header line in a fixed form.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

#### Scenario: Read at the source at apply

- **WHEN** nixpkgs `2074cc67` is read at `pkgs/by-name/sw/switch-to-configuration-ng/src/main.rs:1505-1520` and `:1753`
- **THEN** each list is introduced by a line of the form `would <verb> the following [user ]units:`, and dry activation returns at `:1753` before any unit is touched

#### Scenario: Observed by the fixtures from cinnabar

- **WHEN** `dry-activate` of a new system is run on cinnabar as root
- **THEN** every line it prints is one of the list headers or a unit under one, and `/run/current-system` and every unit's state are unchanged

#### Scenario: Dry activation changes or reshapes

- **WHEN** dry activation changes a unit's state, or prints a line the tool does not parse
- **THEN** this assumption is void, and the `deploy-preview-interface` requirement `Unit actions on NixOS` loses its discharge until the parser and the risk of running dry activation are re-examined

### Requirement: A397 — nix-darwin activation reloads a changed launchd job and unloads a dropped one

It is true of nix-darwin at the revision this repository locks (`663d8b96`), independent of what this fleet builds, that activation's launchd step copies and reloads each job plist of the new system that differs from the installed one, and unloads each job the running system had and the new system lacks.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: nix-darwin `663d8b96`: `modules/system/launchd.nix:18-50` and `:101-160`.

#### Scenario: Observed by the update of a Mac

- **WHEN** a Mac is updated with the tool after it listed the launchd jobs to create, reload and remove
- **THEN** every job the activation log reports as created, reloaded or removed was listed

#### Scenario: Activation touches an unlisted job

- **WHEN** a darwin activation starts, reloads or stops a job the prediction did not list, with no plist edited by hand since the last activation
- **THEN** this assumption is void, and the `deploy-preview-interface` requirement `launchd jobs on darwin` loses its discharge until the comparison is re-examined

### Requirement: A398 — nixbot runs its CI work inside its service's cgroup beside one permanent uploader

It is true of nixbot at the revision this repository locks (`Mic92/nixbot` `b0472661`), independent of what this fleet builds, that it runs each evaluation, build and effect in a process inside `nixbot.service`'s cgroup tree, and that besides its main process the only permanent process there is one `niks3 push --stdin` child per uploader.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: nixbot `b0472661`: `nixbot/upload.py:9` and `:283` (the uploader's long-running `niks3 push --stdin`); `modules/nixos/nixbot.nix` (evaluations in a delegated cgroup leaf of `nixbot.service`).

#### Scenario: Observed by the fixtures from magnetite

- **WHEN** nixbot's cgroup process list is read on magnetite once while CI is idle and once while an evaluation runs
- **THEN** the idle list holds the main process and exactly one `niks3 push --stdin`, and the busy list also holds the evaluation

#### Scenario: Another permanent process or work outside the cgroup

- **WHEN** an idle magnetite shows another permanent process in `nixbot.service`'s cgroup tree, or CI work is found running outside it
- **THEN** this assumption is void, and the `deploy-preview-interface` requirement `CI on the build service's host` loses its discharge until the exclusion is revised
