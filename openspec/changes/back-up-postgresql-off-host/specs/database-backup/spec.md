## ADDED Requirements

### Requirement: Every unparked service's data is copied off its host every night

Every night, each host that keeps service data for a service that is not a parked service SHALL complete one backup run, which leaves an off-host copy of every such service's service data, together with the service logins those services use to reach it, in backup storage. As long as backup runs succeed, the recovery point SHALL be at most 24 hours.

**Discharged by**: `database-backup-interface` requirements `The dump units cover the backup set`, `Roles are dumped beside the databases`, `The backup job reaches its R2 repository`, `The backup job runs nightly and catches up a missed night`, `The backup job uploads exactly the dump files` and `A host's backup set is pinned by a fleet obligation`; relies on A160, A161 and A163.

#### Scenario: a night on magnetite

- **WHEN** a night passes on magnetite while gitea, gitea-mq, matrix-synapse, nixbot, niks3 and omnigent are not parked
- **THEN** backup storage holds a new off-host copy of each of those six services' service data and of their service logins, taken that night

#### Scenario: a service gains its own service data

- **WHEN** a host's configuration gives a service that is not parked its own service data and leaves it out of the backup run
- **THEN** that host is refused before deploy, with the service's name

### Requirement: An off-host copy holds that night's data

Each off-host copy SHALL hold the service data as it stood during that night's backup run, never an earlier night's, and a backup run that cannot take that night's copy of any one service's service data SHALL fail as a whole rather than store an older copy in its place. What a missing copy of the identity data or of a sign-in server does is stated under the requirements that name them.

**Discharged by**: `database-backup-interface` requirements `The dump units have no timer of their own`, `The backup job starts every dump` and `A restore test drops and restores from the backup job's own copy`.

#### Scenario: data written after yesterday's copy

- **WHEN** a service writes a record after the previous night's backup run and before tonight's
- **THEN** tonight's off-host copy contains that record

#### Scenario: one service cannot be copied

- **WHEN** tonight's copy of one service's service data cannot be taken
- **THEN** the backup run fails, backup storage gains no copy labelled tonight, and the operator receives a failure notice naming that service's copy

### Requirement: The identity provider's data is copied off its host every night

On a host that runs the identity provider, every backup run SHALL also leave an off-host copy of the identity data in backup storage, together with the identity provider's version that restores it. A run that cannot take it SHALL store all other copies and then fail, naming it. As long as backup runs succeed, the recovery point of the identity data SHALL be at most 25 hours.

**Discharged by**: `database-backup-interface` requirements `A service's own copy is checked before it is uploaded`, `The backup job uploads exactly the dump files`, `The repository password is a generated clan var` and `A host's backup set is pinned by a fleet obligation`; relies on A162, A163 and A742.

#### Scenario: the identity data cannot be copied

- **WHEN** tonight's copy of the identity data is missing, more than 24 hours old or incomplete
- **THEN** backup storage gains tonight's copy of every service's service data and none of the identity data, the backup run fails, and the operator receives a failure notice naming the identity data's copy

#### Scenario: a night on magnetite with the identity provider

- **WHEN** a night passes on magnetite while it runs the identity provider
- **THEN** the off-host copy taken that night holds the people, group memberships and application registrations the identity provider held at 02:00 UTC, and names its version

### Requirement: Identity data can be restored from an off-host copy

The operator SHALL be able to restore the identity data from the newest kept off-host copy that holds it, following a documented procedure that an automated test exercises and that takes a restore for successful only when the identity provider reports success.

**Discharged by**: `database-backup-interface` requirement `A restore test restores Kanidm from the backup job's own copy`; relies on A741.

#### Scenario: the newest copy holds no identity data

- **WHEN** the operator follows the procedure after a backup run that left the identity data out
- **THEN** the procedure restores the newest earlier copy that holds it

#### Scenario: a person was removed since the copy

- **WHEN** the identity data is restored from a copy made before a person was removed
- **THEN** the person and their credentials are back, nothing names them, and the procedure tells the operator to compare the people with who should be there

#### Scenario: a restore of nothing

- **WHEN** the restore is given a copy that is missing or cut short
- **THEN** the procedure and the automated test both count the restore as failed

### Requirement: The sign-in servers' data is copied off its host every night

On a host that runs a sign-in server, every backup run SHALL also leave an off-host copy of its accounts, passkeys and registered applications and of the list of accounts deleted so far. A backup run that cannot take that night's copy of one sign-in server SHALL still store all other copies, SHALL leave that one out, and SHALL then fail, naming it. As long as backup runs succeed, the recovery point SHALL be at most 25 hours.

**Discharged by**: `database-backup-interface` requirements `A service's own copy is checked before it is uploaded`, `The backup job uploads exactly the dump files`, `A refused copy fails the job after the other uploads` and `A host's backup set is pinned by a fleet obligation`; relies on A162 and A163.

#### Scenario: one of two sign-in servers has no usable copy

- **WHEN** tonight's copy of one sign-in server is missing, more than 24 hours old or incomplete, and the other's is in order
- **THEN** backup storage gains the other's copy and every service's service data, the backup run fails, and the operator receives a failure notice naming the first

### Requirement: A missing list of deleted accounts does not stop the accounts

When a sign-in server's list of deleted accounts is missing or more than 24 hours old, the backup run SHALL still copy the accounts off the host, and SHALL then fail, naming that server.

**Discharged by**: `database-backup-interface` requirement `A missing list of deletions does not stop the accounts`.

#### Scenario: the list of deleted accounts was not written

- **WHEN** a sign-in server's copy is in order and its list of deleted accounts is missing or more than 24 hours old
- **THEN** the accounts are in the off-host copy, the backup run fails, and the operator receives a failure notice naming that server

### Requirement: Only the custodian keys open the off-host copies of accounts

The off-host copy of the identity data and of each sign-in server SHALL be encrypted for the custodian keys and for no other, so that the host that made it cannot read it.

#### Scenario: the host's own key is tried

- **WHEN** somebody who has the host's key and the backup storage's password opens such a copy
- **THEN** no account in it is readable

**Discharged by**: `database-backup-interface` requirements `A service's own copy is encrypted before it is uploaded`, `No plain copy leaves the service's own directory` and `A host's backup set is pinned by a fleet obligation`.

### Requirement: A sign-in server can be restored from an off-host copy

The operator SHALL be able to restore a sign-in server from the newest kept off-host copy that holds it, also onto a host whose disk was lost, with nothing but that copy, the secrets in the repository and one of the custodian keys, following a documented procedure that an automated test exercises. A restore that cannot name every account deleted before the copy was made SHALL not begin without the operator's explicit word.

**Discharged by**: `sign-in-server-interface` requirement `The restore command says what remains`; `database-backup-interface` requirement `A restore test restores Rauthy from the backup job's own copy`; relies on A162.

#### Scenario: the disk is lost

- **WHEN** the host is rebuilt with an empty disk and the procedure is followed
- **THEN** the sign-in server has the accounts of the copy, a token it signed before is valid, and the accounts deleted before the copy are still listed as deleted

### Requirement: The services' files are copied off their host every night

On a host where backups are configured, every night SHALL also leave an off-host copy of the service files, all as they stood at one instant. A failure to take it SHALL NOT keep any service data from being copied. When some service files are missing, the others SHALL still be copied and the operator SHALL receive a failure notice. As long as these copies succeed, the recovery point SHALL be about 24 hours.

**Discharged by**: `database-backup-interface` requirements `The services' files have a backup job of their own`, `The services' files are read from one snapshot`, `A missing file fails the run after the upload` and `The services' files are pinned by a fleet obligation`; relies on A162, A163, A166 and A235.

#### Scenario: a night on magnetite with its files

- **WHEN** a night passes on magnetite
- **THEN** backup storage holds a new off-host copy of the repository server's repositories and large files, the chat server's media and signing key, and the agent server's artifacts

#### Scenario: somebody writes while the copy is taken

- **WHEN** a service changes one of its files after the copy has begun
- **THEN** the off-host copy holds the file as it was when the copy began

#### Scenario: a service's files are gone

- **WHEN** the agent server's artifacts are missing on the host
- **THEN** the other service files are in that night's off-host copy, the operator receives a failure notice, and the off-host copy of the service data is not affected

#### Scenario: a service with files is added to a host

- **WHEN** a configuration turns the repository server on for a host that would not copy its service files
- **THEN** that host is refused before deploy

### Requirement: Only the custodian keys open the off-host copies of the services' keys

The chat server's signing key, and the key with which the repository server encrypts values in its service data, SHALL leave the host only encrypted for the custodian keys and for no other. When they cannot be encrypted, they SHALL NOT be copied, and the operator SHALL receive a failure notice.

**Discharged by**: `database-backup-interface` requirements `The services' keys are encrypted before they are uploaded` and `The services' files are pinned by a fleet obligation`.

#### Scenario: the copy is searched for the keys

- **WHEN** somebody who has the host's key and the backup storage's password searches an off-host copy of the service files
- **THEN** neither key is readable in it

### Requirement: The services' files can be restored from an off-host copy

The operator SHALL be able to restore the service files from the newest off-host copy, also onto a host whose disk was lost, following a documented procedure that an automated test exercises. The keys take one of the custodian keys; everything else takes only the secrets in the repository.

**Discharged by**: `database-backup-interface` requirement `A restore test loses and restores the services' files`; relies on A162.

#### Scenario: the services started anew before the restore

- **WHEN** the repository server and the chat server have already made new keys and empty directories on a rebuilt host, and the procedure is followed
- **THEN** the repository server serves the former repositories and large files, and the chat server serves the former media and signs with its former key

### Requirement: A parked service's data is left out until the service is revived

A parked service's service data SHALL be left out of the backup run while the service is parked, and SHALL be included from the first backup run after the service is revived; the revival SHALL NOT be deployable while its service data is left out.

**Discharged by**: `database-backup-interface` requirement `A host's backup set is pinned by a fleet obligation`.

#### Scenario: cognee is parked

- **WHEN** a backup run happens on magnetite while cognee is a parked service
- **THEN** cognee's service data is not in the off-host copy, and no failure or alert is raised for its absence

#### Scenario: cognee is revived

- **WHEN** a configuration reviving cognee is checked before deploy
- **THEN** it is accepted only if cognee's service data is in the backup run

### Requirement: Off-host copies are kept on a schedule

backup storage SHALL keep, for each host, the off-host copies of the last 7 nights, one per week for the last 4 weeks and one per month for the last 6 months, and SHALL NOT lose a kept copy to anything but this schedule; every night a sample of the stored copies SHALL be read back and checked.

**Discharged by**: `database-backup-interface` requirements `The backup job keeps 7 daily, 4 weekly and 6 monthly copies and checks a tenth each night` and `The backup bucket deletes nothing by age`; relies on A163.

#### Scenario: after eight nights

- **WHEN** eight nights of backup runs have succeeded on magnetite
- **THEN** backup storage holds the last 7 nights' copies and the copy kept for the current week, and the oldest daily copy is gone

#### Scenario: a damaged copy

- **WHEN** a nightly read-back finds a stored copy damaged
- **THEN** that night's backup run fails and the operator receives a failure notice

### Requirement: Off-host copies survive the loss of the host and are readable only with the operator's secrets

An off-host copy SHALL remain restorable after the host that made it and its disk are lost, using only the repository and the operator's own identity, and SHALL be unreadable to anyone holding backup storage's objects without the secrets the operator keeps.

**Discharged by**: `database-backup-interface` requirements `The backup job's R2 key is a clan var of its own` and `The repository password is a generated clan var`; relies on A162 and A163.

#### Scenario: magnetite is gone

- **WHEN** the operator, on a workstation, with a checkout of the repository and their own identity and without magnetite, restores the latest copy of omnigent's service data
- **THEN** the restored data matches what omnigent held at that copy's time

#### Scenario: the objects alone

- **WHEN** someone holds backup storage's objects but none of the operator's secrets
- **THEN** they cannot read any service's data from them

### Requirement: Service data can be restored from an off-host copy

The operator SHALL be able to restore one service's service data, or every service's together with their service logins, from any kept off-host copy into an empty database instance, following a documented procedure that an automated test exercises.

**Discharged by**: `database-backup-interface` requirement `A restore test drops and restores from the backup job's own copy`; relies on A161.

#### Scenario: one service is restored

- **WHEN** the operator restores nixbot's service data from last night's copy by following the procedure
- **THEN** nixbot's service data afterwards matches last night's, and no other service's data changes

#### Scenario: the test restores

- **WHEN** the automated restore test runs after the backup run's mechanism changed
- **THEN** it passes only if every record written before the test's backup run, including one written after an older copy existed, is present after the restore

### Requirement: A failed backup run reaches the operator

A backup run that fails, and each service copy within it that fails, SHALL reach the operator as a failure notice naming the host and what failed, and each such failure SHALL be reported once through that path.

**Discharged by**: `database-backup-interface` requirement `Every backup unit is a notified unit`.

#### Scenario: the upload fails

- **WHEN** a backup run on magnetite cannot reach backup storage
- **THEN** the operator receives a failure notice for magnetite's backup run

### Requirement: An overdue backup reaches the operator

When the service data of a host, its identity data, one of its sign-in servers or its service files have had no complete off-host copy for 36 hours, including a host that has never had one since backups were configured on it, an alert SHALL reach the operator naming the host and whether it is the service data, the identity data, one sign-in server or the service files that have no new copy, and SHALL resolve after the next successful backup run.

**Discharged by**: `database-backup-interface` requirements `A successful run writes its time to the textfile collector`, `A host that never ran a backup is seeded` and `PostgresqlBackupStale fires when the last success is 36 h old`.

#### Scenario: the schedule never fires

- **WHEN** magnetite's nightly backup run does not start for two nights
- **THEN** an alert naming magnetite and pointing at the restore procedure reaches the operator within 36 hours and 15 minutes of the last success

#### Scenario: a run succeeds again

- **WHEN** a backup run then succeeds on magnetite
- **THEN** the alert resolves

### Requirement: Local rollback stays available

A host's local rollback of its service data SHALL keep its current depth (four hourly, three daily and one weekly point), alongside the off-host copies, and the nightly copies' working files SHALL NOT be kept by local rollback.

**Discharged by**: `database-backup-interface` requirement `The dumps live on their own dataset with auto-snapshot off`; relies on A165.

#### Scenario: the depth is read

- **WHEN** magnetite's local rollback points are read after backups are configured
- **THEN** its service data still has four hourly, three daily and one weekly point, and none of them holds the nightly copies' working files
