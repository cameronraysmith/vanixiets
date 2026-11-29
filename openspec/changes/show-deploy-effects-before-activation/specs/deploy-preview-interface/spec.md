## ADDED Requirements

### Requirement: This capability states its own trust boundary

The properties in this capability SHALL be read as guarantees only about what `clan-update-ask` prints and asks between building a host's new system and running `clan machines update`, from the clone's evaluation, the new and running systems' store paths and the output of commands it runs on the target at that moment. None is an end-to-end guarantee about the update.

#### Scenario: activation does more than the readings showed
- **WHEN** an update restarts a unit that dry activation did not list
- **THEN** this capability is not violated, because what activation then does is outside its boundary; the readings were what dry activation printed

### Requirement: What lies outside the trust boundary is named

This capability SHALL claim nothing about: secrets clan uploads outside sops-nix's manifest (vars files needed for activation or partitioning); launchd plists edited on a Mac after its last activation; accounts the running system declares and the new one drops, a known gap, since showing them needs an evaluation of the running revision, which the tool does not make; CI work that starts after the reading; activation steps other than those read.

#### Scenario: an activation-phase secret changes
- **WHEN** a vars file needed for activation changes owner
- **THEN** the secrets lines do not show it, and this capability is not violated

#### Scenario: the new system drops a declared account
- **WHEN** the running system declares a user that the new system no longer declares
- **THEN** the accounts lines do not show it, and this capability is not violated

### Requirement: The readings follow the closure diff and precede the question

After the closure diff and before any question, the tool SHALL print the secrets, service, boot, account and, where it applies, CI readings, then a summary of hard stops, and SHALL change nothing on the host before the answer.

#### Scenario: an update is declined
- **WHEN** the tool runs against cinnabar and the answer is `n`
- **THEN** the closure diff is followed by the five readings, and `/run/current-system` on cinnabar is unchanged

### Requirement: The new configuration is read from the clone and the host is read on the target

Every fact about the new configuration SHALL be evaluated from the throwaway clone at `origin/main`, and every fact about the running system or the host SHALL be read by commands run on the target as its deploy user, the local host included.

#### Scenario: the working copy differs from origin/main
- **WHEN** the working copy declares a secret that `origin/main` does not
- **THEN** the secrets lines do not show it

### Requirement: Secrets manifest diff

The tool SHALL print each secret that the new or the running system's sops-nix manifests declare and the other does not, and each declared by both whose path, owner, group or mode differs, with the path, owner, group and mode from each side, marked new, removed or changed.

#### Scenario: a vars file changes owner
- **WHEN** a vars generator's file changes owner from `root` to a service user
- **THEN** a changed line shows its path with both owners

### Requirement: Manifests are found by name and checked against the evaluation

The tool SHALL find each system's sops-nix manifests in its closure as the store paths named `manifest.json` and `manifest-for-users.json` whose JSON has a `secrets` list and a `secretsMountPoint`, and SHALL treat as a failed reading a new system whose found paths differ from its evaluated `sops-nix-manifest` and `sops-nix-users-manifest`, or a running system with more than one candidate for either name. This relies on A395.

#### Scenario: the search finds another file
- **WHEN** the new system's closure holds a `manifest.json` with `secrets` and `secretsMountPoint` other than the evaluated manifest
- **THEN** the hard-stop summary names the secrets reading and the mismatch

### Requirement: A secret whose owner, mode or readable group changes is a hard stop

A secret declared by both systems whose owner (or uid) or mode differs, or whose group (or gid) differs while its mode grants group read, SHALL be a hard stop, named by its secret name and path. A group change on a secret whose mode grants no group read SHALL be shown and SHALL NOT be a hard stop.

#### Scenario: a mode tightens
- **WHEN** a secret's mode changes from `0440` to `0400`
- **THEN** the hard-stop summary names that secret

#### Scenario: the group of a group-readable secret changes
- **WHEN** a secret with mode `0440` changes group from `keys` to another group
- **THEN** the hard-stop summary names that secret

#### Scenario: the group of an owner-only secret changes
- **WHEN** a secret with mode `0400` changes group
- **THEN** a changed line shows both groups and no hard stop is raised for it

### Requirement: Unit actions on NixOS

For a NixOS target, the tool SHALL print the system and user units that `switch-to-configuration dry-activate` of the new system, run on the target, would stop, start, restart and reload, and those it would not restart. This relies on A396.

#### Scenario: a unit file changes
- **WHEN** the update changes a service's unit file
- **THEN** that unit appears under restart

### Requirement: launchd jobs on darwin

For a darwin target, the tool SHALL print the launchd jobs whose plist is in the new system and not the running one (create), in both with different content (reload), or in the running system only (remove), and SHALL say that no dry activation exists there. This relies on A397.

#### Scenario: a launch agent is removed
- **WHEN** the new system drops a user launch agent the running system has
- **THEN** that job appears under remove

### Requirement: Nothing activates on darwin before the answer

For a darwin target, the tool SHALL NOT run `darwin-rebuild check`, `darwin-rebuild activate` or the new system's `activate` before the answer. This relies on A373, under which `darwin-rebuild check` runs the whole activation.

#### Scenario: an update of a Mac is declined
- **WHEN** the tool runs against stibnite and the answer is `n`
- **THEN** stibnite's deploy record has no new entry

### Requirement: Boot artefacts on NixOS

For a NixOS target, the tool SHALL print whether the new system's kernel, initrd, kernel parameters and bootloader installer equal those of the current system (`/run/current-system`), with both values for each that differs, and SHALL say that a reboot is already pending when the booted system's (`/run/booted-system`) kernel differs from the current system's; for a darwin target it SHALL print that the reading does not apply.

#### Scenario: only a userland package changes
- **WHEN** an update changes only a package in the system path
- **THEN** all four print as unchanged

#### Scenario: a kernel is already waiting for a reboot
- **WHEN** the current system's kernel differs from the booted system's and the new system's kernel equals the current system's
- **THEN** the kernel prints as unchanged and the tool says a reboot is already pending

### Requirement: A kernel change on a server is a hard stop

For a NixOS target whose host registry entry has no primary user, a new system whose kernel differs from the current system's SHALL be a hard stop. A changed initrd, kernel parameters or bootloader installer SHALL be shown and SHALL NOT be a hard stop.

#### Scenario: a laptop's kernel changes
- **WHEN** the kernel changes on pyrite, which has a primary user
- **THEN** the kernel prints as changed and no hard stop is raised

#### Scenario: only a server's initrd changes
- **WHEN** an update of cinnabar changes the initrd and not the kernel
- **THEN** the initrd prints as changed and no hard stop is raised

### Requirement: Accounts against the host

The tool SHALL print each user and group the new system declares that the target lacks, whose uid or gid differs from the target's, or whose uid or gid the target gives to another name, with the declared and the target's names and ids.

#### Scenario: a declared uid is taken
- **WHEN** a new user is declared with uid 1001 and uid 1001 belongs to another account on the target
- **THEN** the line names both accounts

### Requirement: CI on the build service's host

When the new system enables nixbot, the tool SHALL print, read just before the question, the processes under nixbot's service other than its main process and its `niks3 push --stdin` uploader, and nixbot's running and queued builds from its queue endpoint read without credentials. CI SHALL be reported busy when that process list is not empty and idle otherwise; queued builds SHALL be printed as waiting either way. This relies on A398.

#### Scenario: only the uploader runs
- **WHEN** magnetite's nixbot runs only its main process and `niks3 push --stdin`
- **THEN** the tool prints that CI is idle

### Requirement: Busy CI is stated in the question

When the CI reading shows work, the question SHALL say that CI on the host is busy. Busy CI SHALL NOT be a hard stop.

#### Scenario: an evaluation is running
- **WHEN** an evaluation is running on magnetite and no hard stop is shown
- **THEN** the tool prints it, the question says CI is busy, and `y` activates

### Requirement: A reading that cannot be taken is a hard stop

A reading that fails SHALL be a hard stop naming its cause: a command missing on the target, a non-zero exit, output the tool does not parse, or a manifest not found where the evaluation says it is.

#### Scenario: the target lacks getent
- **WHEN** `getent` is not on the target's PATH
- **THEN** the hard-stop summary names the accounts reading and `getent`

### Requirement: A hard stop requires the host name

When any hard stop is shown, the tool SHALL activate only on the host name typed in full; any other answer or end of input SHALL leave the host unchanged and name each hard stop that applied.

#### Scenario: y is answered to a hard stop
- **WHEN** a hard stop is shown and the answer is `y`
- **THEN** the host is not activated and the tool says which hard stop applied

### Requirement: A declined update exits 0

An answer that does not activate, with or without a hard stop shown, SHALL leave the host unchanged and exit 0, as a decline does without the readings.

#### Scenario: a hard stop is refused
- **WHEN** a hard stop is shown and the answer is `y`
- **THEN** the tool exits 0 after naming the hard stop

### Requirement: Without a hard stop the question is unchanged

When no hard stop is shown, the tool SHALL ask `Activate <host>? [y/N]` and activate only on `y` or `Y`.

#### Scenario: a clean update
- **WHEN** no hard stop is shown and the answer is `y`
- **THEN** `clan machines update` runs for the host

### Requirement: The comparison is checked against fixtures

A check SHALL run the tool's comparison logic against fixture manifests, dry-activation outputs, boot facts, account tables and CI readings, and SHALL include a mutant per hard stop that the check rejects.

#### Scenario: the owner comparison ignores owners
- **WHEN** the owner comparison is mutated to ignore owners
- **THEN** the check fails
