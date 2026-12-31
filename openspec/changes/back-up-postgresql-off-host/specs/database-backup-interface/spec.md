## ADDED Requirements

### Requirement: The dump units cover the backup set

On every NixOS host with `vanixiets.postgresqlBackup.enable` and `services.postgresql.enable`, the evaluated `services.postgresqlBackup.databases` SHALL equal `services.postgresql.ensureDatabases` minus `vanixiets.postgresqlCollation.parkedDatabases`, with `compression = "none"` and `location` equal to `flake.lib.postgresqlBackup.location` (`/var/backup/postgresql-nightly`).

#### Scenario: magnetite's dumps are evaluated

- **WHEN** magnetite's configuration is evaluated with the backup on and cognee parked
- **THEN** `services.postgresqlBackup.databases` is `gitea`, `gitea-mq`, `matrix-synapse`, `niks3`, `nixbot` and `omnigent` in some order, and compression is `"none"`

#### Scenario: a host without PostgreSQL

- **WHEN** cinnabar's configuration is evaluated
- **THEN** it has no `postgresqlBackup-*`, `postgresql-dump-globals` or `restic-backups-postgresql` unit

### Requirement: The dump units have no timer of their own

No `postgresqlBackup-<db>` unit SHALL have a non-empty `startAt`, so `systemd.timers` SHALL hold no `postgresqlBackup-*` timer on any host.

#### Scenario: timers are evaluated

- **WHEN** magnetite's `systemd.timers` is evaluated
- **THEN** it has `restic-backups-postgresql` and no `postgresqlBackup-*` attribute

### Requirement: Roles are dumped beside the databases

A oneshot `postgresql-dump-globals.service`, running as `postgres` and requiring `postgresql.target`, SHALL write `pg_dumpall --globals-only` to `<location>/globals.sql` through an in-progress file under umask 0077.

#### Scenario: the unit is evaluated

- **WHEN** magnetite's `systemd.services.postgresql-dump-globals` is evaluated
- **THEN** its `serviceConfig.Type` is `"oneshot"`, its `User` is `"postgres"`, and its script writes `globals.sql` under `/var/backup/postgresql-nightly` only after `pg_dumpall` succeeds

### Requirement: The backup job reaches its R2 repository

`services.restic.backups.postgresql` SHALL have `repository` `s3:https://1ece4a9a8f092f8cbdd679d22b9ecb1f.r2.cloudflarestorage.com/sciexp-postgresql-backup/<hostName>`, `extraOptions` containing `s3.bucket-lookup=path` and `s3.region=auto`, `initialize = true` and `createWrapper = true`.

#### Scenario: the repository is evaluated

- **WHEN** magnetite's `services.restic.backups.postgresql.repository` is evaluated
- **THEN** it ends in `/sciexp-postgresql-backup/magnetite`

### Requirement: The backup job runs nightly and catches up a missed night

The job's `timerConfig` SHALL hold `OnCalendar = "*-*-* 02:30:00 UTC"`, `RandomizedDelaySec = "15m"` and `Persistent = true`.

#### Scenario: the timer is evaluated

- **WHEN** magnetite's `systemd.timers.restic-backups-postgresql.timerConfig` is evaluated
- **THEN** it holds exactly those three settings

### Requirement: The backup job starts every dump

The job's `backupPrepareCommand` SHALL run `systemctl start --wait` on every `postgresqlBackup-<db>.service` of the backup set and on `postgresql-dump-globals.service`, and SHALL exit non-zero when any of them fails.

#### Scenario: a dump fails during the prepare step

- **WHEN** one `postgresqlBackup-<db>.service` fails while `restic-backups-postgresql.service` starts
- **THEN** the prepare step exits non-zero, restic's `backup` command does not run, and `restic-backups-postgresql.service` is failed

### Requirement: The backup job uploads exactly the dump files

The job's `paths` SHALL equal `<location>/<db>.sql` for each database of the backup set plus `<location>/globals.sql`. For each service of the host that writes its own copy, which are a Kanidm server and every `vanixiets.rauthy.<name>`, its `dynamicFilesFrom` SHALL add `flake.lib.postgresqlBackup.versionFile <service>` and `flake.lib.postgresqlBackup.encryptedCopy <service>`, when the version file exists, and nothing otherwise.

#### Scenario: paths are evaluated

- **WHEN** magnetite's `services.restic.backups.postgresql.paths` is evaluated
- **THEN** it holds exactly seven files, the six `<db>.sql` files and `globals.sql` under `/var/backup/postgresql-nightly`, and no `.prev` file or directory

### Requirement: A service's own copy is checked before it is uploaded

For each service that writes its own copy, `kanidm` and `rauthy-<name>`, the backup job's prepare step SHALL remove `/var/lib/<service>-backup/version` and `copy.tar.age` beside it and start `<service>-backup-check.service`. The check SHALL fail unless the newest copy is at most 24 h old and complete, and SHALL otherwise write its version and the file's name to that file, on one line.

Kanidm's `online_backup.schedule` SHALL be 02:00 UTC daily.

#### Scenario: a file is cut short

- **WHEN** the newest backup file ends early
- **THEN** `rauthy-<name>-backup-check.service` fails, its journal says that the file is incomplete, and no version file exists

### Requirement: A service's own copy is encrypted before it is uploaded

The check SHALL write an accepted copy, with `deletions.txt` if there is one, as a tar archive encrypted with age to `/var/lib/<service>-backup/copy.tar.age`, before it writes the version file. The recipients SHALL be exactly the public keys in `sops/users/root/key.json` and `sops/users/recovery/key.json`, in `/etc/postgresql-backup/own-copy-recipients`.

#### Scenario: the keys that open a copy

- **WHEN** each service's restore test decrypts an uploaded copy, made for three throwaway keys, with each of them and with a machine's key
- **THEN** each of the three opens it, two of the YubiKey root keys' kind in software and one of the recovery key's, and the machine's is refused

### Requirement: No plain copy leaves the service's own directory

The job SHALL upload no plain copy, and the check SHALL write none to the disk. When encrypting fails or leaves no encrypted file, the check SHALL fail and write no version file.

#### Scenario: a snapshot is searched for a name

- **WHEN** all files of a snapshot are restored and searched, inside compressed ones too, for a name that stands in the copy
- **THEN** it is found in none of them, and it is found in the encrypted file once that is decrypted

#### Scenario: encrypting fails

- **WHEN** age ends with an error, or succeeds and writes nothing
- **THEN** that service's copy is not uploaded, the run fails and names it, and every other copy is stored

### Requirement: A copy the host could not restore is refused

`rauthy-<name>-backup-check` SHALL also fail, and write no version file, when the copy was written by a newer Rauthy than the host's, and `kanidm-backup-check` when it is not of the release series of the host's Kanidm package.

#### Scenario: a copy of a newer Rauthy

- **WHEN** the host went back to an older Rauthy after the copy was made
- **THEN** `rauthy-<name>-backup-check.service` fails, and its journal names both versions

### Requirement: A missing list of deletions does not stop the accounts

`rauthy-<name>-backup-check` SHALL fail when `deletions.txt` beside the copy is missing or more than 24 h old, after it has written the version file, and SHALL name the list in its journal.

#### Scenario: the list is missing

- **WHEN** the job runs while `deletions.txt` is missing and the copy is in order
- **THEN** the new snapshot holds the copy and its version file, and `rauthy-<name>-backup-check` and `restic-backups-postgresql` are failed

### Requirement: A refused copy fails the job after the other uploads

The last `ExecStart` command of `restic-backups-postgresql.service`, after restic's `backup`, `forget --prune` and `check`, SHALL record the time of `postgresql` and of each service whose check succeeded, and SHALL fail and name every service whose check failed.

#### Scenario: a copy is stale

- **WHEN** the job runs while Rauthy's newest copy is 25 h old
- **THEN** the new snapshot holds PostgreSQL's files and none of Rauthy, `rauthy-<name>-backup-check` and `restic-backups-postgresql` are failed, the time of `postgresql` is new and that of `rauthy-<name>` unchanged

### Requirement: The backup job keeps 7 daily, 4 weekly and 6 monthly copies and checks a tenth each night

The job's `pruneOpts` SHALL be `--keep-daily 7`, `--keep-weekly 4`, `--keep-monthly 6` and `--group-by host`, and its `checkOpts` SHALL be `--read-data-subset=10%`.

#### Scenario: retention is evaluated

- **WHEN** magnetite's `services.restic.backups.postgresql` is evaluated
- **THEN** `pruneOpts` and `checkOpts` hold exactly those values

### Requirement: The backup bucket deletes nothing by age

`modules/terranix/cloudflare.nix` SHALL declare `cloudflare_r2_bucket.sciexp-postgresql-backup` with `lifecycle.prevent_destroy = true`, and SHALL declare no lifecycle rule on that bucket that deletes objects by age.

#### Scenario: a lifecycle rule is proposed

- **WHEN** a change adds an age-based delete rule for `sciexp-postgresql-backup`
- **THEN** it contradicts this requirement and the comment on the bucket resource, and is refused at review

### Requirement: The backup job's R2 key is a clan var of its own

The job's `environmentFile` SHALL be the `env` file of clan vars generator `postgresql-backup-r2`, whose hidden, persisted, undeployed prompts `access-key` and `secret-key` hold an R2 token scoped to `sciexp-postgresql-backup` alone, and which no other service uses.

#### Scenario: the environment file is evaluated

- **WHEN** magnetite's `services.restic.backups.postgresql.environmentFile` is evaluated
- **THEN** it is `clan.core.vars.generators.postgresql-backup-r2.files.env.path`, and no other unit's `EnvironmentFile` names that path

### Requirement: The repository password is a generated clan var

The job's `passwordFile` SHALL be the `password` file of clan vars generator `postgresql-backup-restic`, generated with no prompt.

#### Scenario: the password file is evaluated

- **WHEN** magnetite's `services.restic.backups.postgresql.passwordFile` is evaluated
- **THEN** it is `clan.core.vars.generators.postgresql-backup-restic.files.password.path`

### Requirement: Every backup unit is a notified unit

For every host whose backup is on, `flake.lib.observabilityHosts.<host>.notifiedUnits` SHALL contain `restic-backups-postgresql`, `postgresql-dump-globals`, `postgresqlBackup-<db>` for each database of the backup set and `<service>-backup-check` for each service that writes its own copy.

#### Scenario: a unit is missing from the host table

- **WHEN** a `postgresqlBackup-<db>` unit exists on a host and is absent from that host's `notifiedUnits`
- **THEN** the host's machine check fails naming the unit

### Requirement: A successful run writes its time to the host's one textfile directory

The last `ExecStart` command of `restic-backups-postgresql.service` SHALL write the current Unix time to `/var/lib/postgresql-backup-metrics/<part>` for `postgresql` and for each service whose check succeeded, and then all parts' times by write-then-rename to `postgresql-backup.prom` in `vanixiets.nodeExporter.textfileDirectory`, as `vanixiets_postgresql_backup_last_success_timestamp_seconds` with the label `part`. The module SHALL name itself `postgresql-backup` in `vanixiets.nodeExporter.textfileWriters`, SHALL add no `--collector.textfile.directory` flag of its own, and the series SHALL be in `nodeExporterKeep`.

#### Scenario: the collector wiring is evaluated

- **WHEN** magnetite's configuration is evaluated with the backup on
- **THEN** `vanixiets.nodeExporter.textfileWriters` contains `postgresql-backup`, node_exporter's `extraFlags` carry `--collector.textfile.directory` once, on `vanixiets.nodeExporter.textfileDirectory`, and `flake.lib.otelCollectorSchema.nodeExporterKeep` contains the series name

### Requirement: The last success is seeded and republished

A oneshot `postgresql-backup-metric.service`, wanted by `multi-user.target` and started every 60 s by its timer, SHALL record the current time for each part that has none, and SHALL then write all parts' times into the textfile directory again.

#### Scenario: first activation

- **WHEN** magnetite activates the configuration with the backup on for the first time and no part has a recorded time
- **THEN** the unit writes each part's series with that activation's time, and later runs leave the recorded times unchanged and refresh the published copy, so it reappears within a minute of a boot and stays younger than `HostProbeStale`'s 300 s

### Requirement: PostgresqlBackupStale fires when the last success is 36 h old

fleet-alert SHALL carry rule `PostgresqlBackupStale` with `expr = "time() - vanixiets_postgresql_backup_last_success_timestamp_seconds > 129600"`, `for = "10m"`, severity warning, and an annotation naming the restore runbook and `<service>-backup-check`, the unit to look at when the label `part` names a service.

#### Scenario: the promtool case runs

- **WHEN** `checks.x86_64-linux.fleet-alert` runs the rule over a series with `part="rauthy-main"` whose value stops advancing at hour 2, beside one with `part="postgresql"` that advances every 24 h
- **THEN** the rule does not fire at 38 h, when the value is exactly 36 h old, is pending at 38 h 5 min and fires one alert labelled `host_name="magnetite"` and `part="rauthy-main"` at 38 h 11 min, and the other series never fires

#### Scenario: the threshold is mutated

- **WHEN** the rule's threshold is replaced by `1296000`
- **THEN** the promtool case fails and the check reports the `staleThreshold` mutant rejected

### Requirement: The dumps live on their own dataset with auto-snapshot off

While its backup is on, magnetite's disko configuration SHALL declare `zroot/root/postgresql-dumps` at `/var/backup/postgresql-nightly` with `com.sun:auto-snapshot=false` and `quota=16G`, and oneshots `zfs-assert-root-postgresql-dumps-noautosnap` and `zfs-set-root-postgresql-dumps-quota` SHALL enforce both at boot. `services.zfs.autoSnapshot` SHALL keep `hourly = 4`, `daily = 3`, `weekly = 1`.

#### Scenario: the dataset is evaluated

- **WHEN** magnetite's `disko.devices.zpool.zroot.datasets."root/postgresql-dumps".options` is evaluated with the backup on
- **THEN** it holds the mountpoint, `com.sun:auto-snapshot = "false"` and `quota = "16G"`

### Requirement: A restore test drops and restores from the backup job's own copy

`vmTests.x86_64-linux.postgresql-backup-restore` SHALL run `flake.modules.nixos.postgresql-backup` in a container with magnetite's PostgreSQL package and a local restic repository, and SHALL pass only when a restore from the snapshot taken by starting `restic-backups-postgresql.service` alone brings back every row, the role and a sentinel row written after an older dump existed.

#### Scenario: the test runs

- **WHEN** the test seeds two databases and a role, runs every dump unit, inserts a sentinel, starts the backup job, records row counts, drops the databases and role, and restores globals then each dump from the latest snapshot
- **THEN** every row count equals its recorded count, the sentinel and the role exist, the snapshot's paths are exactly the dump files, and both the record and the published copy hold a time later than the test's start

#### Scenario: the prepare step is mutated

- **WHEN** the test runs a node whose `backupPrepareCommand` starts no dumps
- **THEN** the test fails on the sentinel assertion

### Requirement: A restore test restores Kanidm from the backup job's own copy

`vmTests.x86_64-linux.kanidm-backup-restore` SHALL run `flake.modules.nixos.postgresql-backup` in a container with magnetite's Kanidm package, invented accounts and a local restic repository. It SHALL pass only when the newest snapshot holding the version file restores, with the line `Restore Success!`, into an empty directory from which a Kanidm server returns a person and a group membership added after an older backup existed, and an OAuth2 client with its secret.

#### Scenario: faults are planted

- **WHEN** the test runs the job with Kanidm's backup missing, stale, cut short or of another release series, or with an age that fails or writes nothing
- **THEN** each run fails, leaves only Kanidm's recorded time unchanged and uploads `globals.sql`, and the restore from each run's snapshot lacks the line `Restore Success!`

### Requirement: A restore test restores Rauthy from the backup job's own copy

`vmTests.x86_64-linux.rauthy-backup-restore` SHALL run `flake.modules.nixos.postgresql-backup` in a container with two Rauthy servers and a local restic repository. It SHALL pass only when, after one server's state directory was deleted and a new server had started there, the newest snapshot holding its version file restores through `rauthy-<name> restore` a server with the same administrator's link, on which a token signed before is valid and a deletion recorded before is listed.

#### Scenario: faults are planted in one server's copy

- **WHEN** the test runs the job with that copy missing, stale, cut short or of a newer version, or with its `deletions.txt` missing or stale
- **THEN** each run fails, names that server only, leaves only its recorded time unchanged, and uploads `globals.sql`, the other server's copy and, in the last two cases, this one's

### Requirement: A host's backup set is pinned by a fleet obligation

`flake.lib.postgresqlBackupObligations.failures name hostConfig` SHALL be registered as `fleetObligations.postgresqlBackupObligations`, which `modules/checks/machines.nix` folds into every `nixos-<host>` and `darwin-<host>` check. It SHALL return `[ ]` for a host without PostgreSQL and without a service that writes its own copy. For each such service on a host without PostgreSQL it SHALL return one message. For a host with PostgreSQL it SHALL return one message for each of:
- the backup being off while the host is not in `flake.lib.postgresqlBackup.awaitingSecrets`;
- the backup being on while the host is still in that list;
- the backup being on without both generators' deployed files in the repository;
- each violation of this capability's dump, path, prepare-step and notified-unit requirements;
- Kanidm's online backups being off, the copy of Kanidm or of a Rauthy server missing from the job's `dynamicFilesFrom`, or a plain copy among the job's files;
- a root key or the recovery key missing from the recipients of the encrypted copies, another key among them, or a machine's key among them.

#### Scenario: the fixture check runs

- **WHEN** `checks.x86_64-linux.postgresql-backup-obligations` is built
- **THEN** five fixtures give no problem: the accepted one, one whose parked database is left out, one awaiting its secrets with the backup off, one without PostgreSQL, and one with two services that write their own copies. Each of the mutants missingDatabase, dumpTimer, compressed, pathMissing, prepareMissing, unitNotNotified, notEnabled, awaitingButEnabled, secretsMissing, recipientMissing, ownWritesNone, ownNotUploaded, ownPlainUploaded, ownRecipientMissing, ownRecipientStranger, ownRecipientMachine, ownCheckNotStarted, ownCheckNotNotified and ownWithoutPostgresql gives exactly one

#### Scenario: a database is added without a backup

- **WHEN** magnetite's configuration, with the backup on, gains a database in `ensureDatabases` that the backup set or the host's notified units do not cover
- **THEN** `checks.x86_64-linux.nixos-magnetite` fails naming `postgresqlBackupObligations` and the database's dump unit

### Requirement: The services' files have a backup job of their own

On a host with the backup on that runs Gitea, Synapse or Omnigent, `restic-backups-service-files.service` SHALL run nightly at 05:00 UTC with up to 15 min of random delay, and catch up a missed night after `restic-backups-postgresql.service`. Its repository SHALL be that of PostgreSQL's job with `-service-files` appended, and its password, bucket key, retention and check SHALL be PostgreSQL's. The unit SHALL be a notified unit.

#### Scenario: the job is evaluated

- **WHEN** magnetite's `services.restic.backups.service-files` is evaluated
- **THEN** `repository` ends in `/sciexp-postgresql-backup/magnetite-service-files`, `passwordFile` and `environmentFile` equal those of `services.restic.backups.postgresql`, and `OnCalendar` is `*-*-* 05:00:00 UTC`

#### Scenario: a complete run records its time

- **WHEN** backup, prune and check have all succeeded
- **THEN** the job has written the present time to `/var/lib/postgresql-backup-metrics/service-files`, which is published as `vanixiets_postgresql_backup_last_success_timestamp_seconds{part="service-files"}`

### Requirement: The services' files are read from one snapshot

The job SHALL read every file from the ZFS snapshot `<dataset>@service-files`, which it takes at its start, mounts in its own mount namespace, and destroys after the upload. A run SHALL begin by destroying a snapshot left by a former one and SHALL fail when it cannot.

#### Scenario: a file changes during the run

- **WHEN** the restore test changes an artifact between the snapshot and the upload
- **THEN** the uploaded artifact has the former content

#### Scenario: a process copies the host's mounts during the run

- **WHEN** a service with a mount namespace of its own starts while the job runs, and outlives it
- **THEN** the job destroys its snapshot

#### Scenario: a former snapshot is busy

- **WHEN** a snapshot of that name is there and cannot be destroyed
- **THEN** the job fails and records no time

### Requirement: The services' keys are encrypted before they are uploaded

The job SHALL pipe Gitea's `secret_key` and Synapse's signing key through tar and age into `/var/lib/service-files-backup/copy.tar.age`, for the recipients in `/etc/postgresql-backup/own-copy-recipients`, and SHALL upload that file. It SHALL upload no plain key, and SHALL leave out Gitea's `data/jwt`.

#### Scenario: the copy is searched

- **WHEN** the restore test searches a restored copy for the content of the three keys
- **THEN** it finds none of them, and the encrypted file opens with each of the three throwaway custodian keys and not with a machine's

#### Scenario: encrypting the keys fails

- **WHEN** age ends with an error
- **THEN** the snapshot holds the directories and no file of keys, and the job fails

### Requirement: A missing file fails the run after the upload

When a directory or key is missing or a link in the snapshot, or a key is empty, the job SHALL name it in its journal, upload the rest, fail, and record no time.

#### Scenario: a directory is missing

- **WHEN** the job runs while Omnigent's artifacts are missing
- **THEN** the new snapshot holds the files of Gitea and Synapse, and `restic-backups-service-files` is failed

### Requirement: The services' files are pinned by a fleet obligation

`flake.lib.serviceFilesBackupObligations.failures` SHALL be registered as `fleetObligations.serviceFilesBackupObligations` for every NixOS host. For a host that runs Gitea, Synapse or Omnigent it SHALL return a message for each of: no backup job, unless the host is in `flake.lib.postgresqlBackup.awaitingSecrets`; a job that is no notified unit; PostgreSQL's repository as the job's; files that do not all lie on one ZFS dataset; a key inside an uploaded directory.

#### Scenario: the services' fixture check runs

- **WHEN** `checks.x86_64-linux.service-files-backup-obligations` is built
- **THEN** the accepted host, one without these services and one awaiting its secrets give no problem, and each of the mutants noJob, notNotified, sharedRepository, twoDatasets, notZfs and keyUploadedPlain gives exactly one

### Requirement: A restore test loses and restores the services' files

`vmTests.x86_64-linux.service-files-backup-restore` SHALL run Gitea and Synapse on a ZFS dataset with invented data, start the job, remove every backed-up file, start the services anew, and follow the runbook's restore with a throwaway root key.

#### Scenario: the test passes

- **WHEN** the test has restored the files
- **THEN** owner, mode and content of every file equal those before the loss, a clone brings the LFS object back, Synapse serves the media file, and it names the former signing key

### Requirement: The backup stays off until the host's vars are in the repository

`vanixiets.postgresqlBackup.enable` SHALL default to `false`. The vars generators `postgresql-backup-r2` and `postgresql-backup-restic` SHALL be declared only where it is set, and a host SHALL set it only in the commit that adds those generators' vars to the repository.

#### Scenario: magnetite before its vars exist

- **WHEN** magnetite is evaluated with `"magnetite"` in `awaitingSecrets` and the backup off
- **THEN** its configuration has no `postgresql-backup*` generator and no backup unit, and `failures "magnetite"` is `[ ]`

#### Scenario: the backup is turned on without the vars

- **WHEN** magnetite sets `vanixiets.postgresqlBackup.enable = true` before `vars/per-machine/magnetite/postgresql-backup-r2/env/secret` and `…/postgresql-backup-restic/password/secret` exist
- **THEN** `checks.x86_64-linux.nixos-magnetite` fails naming `postgresqlBackupObligations` and the missing vars
