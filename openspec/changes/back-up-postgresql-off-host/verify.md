# Apply evidence: back-up-postgresql-off-host

Recorded during apply on 2026-11-19 (chain `ylqkynyz`). Builds ran on magnetite with `nix-fast-build --remote magnetite.zt --skip-cached --no-download`. The evaluations ran locally on stibnite (x86_64-linux configurations, evaluated only).

## 1.2 Fixture check

- Red: before `flake.lib.postgresqlBackupObligations` existed, evaluating `checks.x86_64-linux.postgresql-backup-obligations` failed with `attribute 'postgresqlBackupObligations' missing`.
- Green: `checks.x86_64-linux.postgresql-backup-obligations` builds.
- Mutant: with `compressed` expecting 0 problems, evaluation failed with `postgresql-backup-obligations: the judge misjudges compressed`.

## 1.3 Machine check

- Red: with `awaitingSecrets = [ ]`, `nix eval .#checks.x86_64-linux.nixos-magnetite.drvPath` failed with `postgresqlBackupObligations [PostgreSQL runs without vanixiets.postgresqlBackup.enable, and the host is not in flake.lib.postgresqlBackup.awaitingSecrets]`.
- Green: with magnetite awaiting, `nixos-magnetite`, `nixos-cinnabar` and `darwin-stibnite` evaluate. `failures "magnetite"` and `failures "cinnabar"` are `[ ]`.

## 1.4 and 2.2 Evaluated facts

Magnetite was extended with `vanixiets.postgresqlBackup.enable = true`:
- `databases`: `matrix-synapse gitea-mq omnigent nixbot niks3 gitea`; `compression`: `none`.
- `paths`: those six `.sql` files and `globals.sql` under `/var/backup/postgresql-nightly`.
- No `postgresqlBackup-*` timer.
- `restic-backups-postgresql` `timerConfig`: `OnCalendar = *-*-* 02:30:00`, `RandomizedDelaySec = 15m`, `Persistent = true`.
- `pruneOpts`: `--keep-daily 7 --keep-weekly 4 --keep-monthly 6 --group-by host`; `checkOpts`: `--read-data-subset=10%`.
- `repository`: `…/sciexp-postgresql-backup/magnetite`.
- `textfileWriters`: `magnetite-memory-budget postgresql-backup`. One `--collector.textfile.directory` flag, on `/run/node-exporter-textfile`. No failing assertion.
- The `root/postgresql-dumps` options are `mountpoint=/var/backup/postgresql-nightly`, `com.sun:auto-snapshot=false` and `quota=16G`. Both dataset oneshots are `oneshot`. `fileSystems."/var/backup/postgresql-nightly"` exists.

Magnetite as committed has no `postgresql-backup*` generator, no `root/postgresql-dumps` dataset, no dataset oneshot and no `/var/backup/postgresql-nightly` mount. cinnabar has no `restic-backups-postgresql`.

`services.zfs.autoSnapshot` on magnetite: hourly 4, daily 3, weekly 1 (2.3, evaluated part).

## 1.6 Mutants of magnetite with the backup on

The judge read `factsOf` with `awaiting = false`, `secretsGenerated = true` and the 1.5 notified units:
- as configured: `[ ]`;
- `nixbot` removed with `mkForce`: `database nixbot is not in services.postgresqlBackup.databases`;
- `startAt` set: one `postgresqlBackup-<db> has a timer of its own` per dump unit (6);
- `scratch` added to `ensureDatabases`: `postgresqlBackup-scratch is not in the host's notifiedUnits`;
- `scratch` added and parked: `[ ]`;
- the backup on without the vars (real `secretsGenerated`): the single message that the vars of both generators are not in the repository.

## 3.1–3.3 fleet-alert

- `checks.x86_64-linux.fleet-alert` builds, including `promtoolRehearsal` and `fixtureRehearsal`. promtool's log shows `SUCCESS: 18 rules found` and `mutant staleThreshold rejected`.
- Red, rule absent: with the rule renamed, evaluation of the check fails with `fleet-alert check: no rule PostgresqlBackupStale`.
- Red, leg expectation: with the leg expecting `no-such-runbook.md`, its derivation failed with `no posted message carries: no-such-runbook.md`.

## 4.1 Bucket

The `config.tf.json` derivation of `packages.x86_64-linux.terraform` has `cloudflare_r2_bucket.sciexp-postgresql-backup` with `location = enam` and `lifecycle.prevent_destroy = true`. `cloudflare_r2_bucket_lifecycle` holds only `sciexp`. The plan and apply are the operator's (4.2).

## 5.1–5.2 Restore test

- `vmTests.x86_64-linux.postgresql-backup-restore` passes on magnetite (nspawn container, uid-range):
  - recorded row counts `{'alpha': '501', 'beta': '300'}`, restored `{'alpha': '501', 'beta': '300'}`;
  - the sentinel and role `app` were restored, and `alpha` is owned by `app`;
  - the snapshot paths are `alpha.sql`, `beta.sql` and `globals.sql`;
  - both `backup.prom` and the published `postgresql-backup.prom` hold `1795113857`, after the test's start.
- `vmTests.x86_64-linux.postgresql-backup-restore.prepareStartsNoDumps` builds. The mutant's own run failed with `AssertionError: sentinel missing: the snapshot holds a dump older than the backup run`, with restored `alpha` at 500 rows against 501 recorded.

## 1.1, 1.5 and 5.3 On main

Read on `main` at `4a6f8205a80e` on 2026-12-24:
- 1.1: `flake.lib.postgresqlBackup` and `flake.lib.postgresqlBackupObligations` are in `modules/nixos/postgresql-backup.nix`; 1.2, 1.3 and 1.6 above show the judge's behaviour.
- 1.5: magnetite's `notifiedUnits` holds the eight backup units, and the two dataset oneshots reach it through `flake.lib.zfsBootInvariants.magnetite`. The merge queue requires `nixos-magnetite`, `fleet-alert` and `otel-envelope` to build.
- 5.3: the module's header and the runbook both name `vmTests.x86_64-linux.postgresql-backup-restore` as the test to rerun.

## 7.4 Off-host drill

Run by the operator on stibnite on 2026-12-23 at 23:19 America/New_York (2026-12-24 04:17 UTC): passed, 26 of 26 judgements, 103 s.
The transcript follows; only the temporary directory and the log's own path are shortened.
The script was the one now at `scripts/postgresql-restore-drill/`, which differs only in where it keeps its comparison values and logs, in how `expected.sh` takes its directory, and in comments.
Against the real bucket it has not yet run in this form.

```text
== Preparing (no key needed yet)
comparison values: night of 2026-12-23 (UTC), the only thing here that came from magnetite
scratch volume: encrypted, not indexed, not backed up: $TMPDIR/pgdrill.YyCgoS/v
repository: https://github.com/cameronraysmith/vanixiets at 4a6f8205a80e
from the repository's nixpkgs: postgres (PostgreSQL) 16.16, restic 0.20.0, sops 3.13.3
scratch server: private socket only, listen_addresses is ''
   (9 s)

== Unlocking and fetching from the bucket
NOW: type the PIN when asked, then touch the key when it blinks. This happens for two values,
     so 2 touches; the PIN once, or twice if it is asked again. Nothing on screen asks for the touch.
both values opened (14 s). You are done; the rest runs alone.
snapshot 07bd9c14 of 2026-12-23T02:40:21, one of 11
restic check, reading every byte: no errors were found (17 s)
restored 677 MB (6 s)
information: the bucket holds 98 objects, 1074576210 bytes
information: asked for the bucket's expiry rules with this key: HTTP 403
credentials forgotten: the process that held them has ended; they were never written to disk, an environment or a command line
   (39 s)

== Loading into the scratch server
pass  the snapshot of 2026-12-23 is present and lists all seven files
pass  restic check --read-data
pass  roles load with no error but the expected 'role "postgres" already exists' (0 others)
pass  gitea loads without an error (1 s)
pass  gitea-mq loads without an error (0 s)
pass  matrix-synapse loads without an error (0 s)
pass  niks3 loads without an error (13 s)
pass  nixbot loads without an error (26 s)
pass  omnigent loads without an error (0 s)
   (40 s)

== Comparing with magnetite's dump files of 2026-12-23
pass  gitea.sql: SHA-256 equals magnetite's file
pass  gitea-mq.sql: SHA-256 equals magnetite's file
pass  matrix-synapse.sql: SHA-256 equals magnetite's file
pass  niks3.sql: SHA-256 equals magnetite's file
pass  nixbot.sql: SHA-256 equals magnetite's file
pass  omnigent.sql: SHA-256 equals magnetite's file
pass  globals.sql: SHA-256 equals magnetite's file
pass  roles: 9 restored, 9 expected
pass  no unexpected database
pass  gitea: 117 tables, 795 rows; 0 tables with a wrong count or checksum
pass  gitea-mq: 5 tables, 1393 rows; 0 tables with a wrong count or checksum
pass  matrix-synapse: 177 tables, 1484 rows; 0 tables with a wrong count or checksum
pass  niks3: 10 tables, 899914 rows; 0 tables with a wrong count or checksum
pass  nixbot: 15 tables, 1312319 rows; 0 tables with a wrong count or checksum
pass  omnigent: 27 tables, 2654 rows; 0 tables with a wrong count or checksum
   (3 s)

== Gitea itself reads its restored database
pass  gitea doctor opens the database, accepts its schema version and finishes its consistency check
pass  gitea lists 3 accounts, the database holds 3
   (1 s)

== Clean-up
nothing left: no scratch server, no mounted volume, no attached image, no directory $TMPDIR/pgdrill.YyCgoS

RESULT: PASSED: all six databases and the roles came back from the off-host copy of 2026-12-23 (103 s in all)
```

What it leaves open:
- 7.3: the backup key may not read the bucket's expiry rules (HTTP 403), so their absence is still to be read in the dashboard. The bucket held 98 objects, 1,074,576,210 bytes, at that time.
- The drill used the backup job's own bucket key, which may also write. The script only reads: restic runs with `--no-lock`.

## 8.2 Kanidm restored from the job's own snapshot

This run was made before each part had its own success time. Then a refused backup left the one recorded time unchanged; now it leaves Kanidm's, and PostgreSQL's advances. The test asserts that and has to run again.

`vmTests.x86_64-linux.kanidm-backup-restore` on Pyrite on 2026-12-24, one systemd-nspawn container with Kanidm 1.12.4, restic 0.20.0, invented accounts and a throwaway repository password: passed, 50.60 s of script.
- The run with a good backup uploaded `globals.sql`, the newest backup and the version file, and recorded its time.
- Four faults were planted, each followed by a run of the job. `kanidm-backup-check` named each one: `holds none`, `is 90000 s old`, `is incomplete`, `was written by Kanidm 0.0, and this host runs 1.12.4`. Each run failed after uploading `globals.sql`, with `PostgreSQL's copy is uploaded; Kanidm's is not in it` in its journal and the recorded time unchanged, and the restore from its snapshot lacked the line `Restore Success!`.
- A cut-short file handed straight to `kanidmd` gave no such line either.
- After those four runs, `latest --path /var/lib/kanidm-backup/version` found the first run's snapshot. A server on the database restored from it accepted `idm_admin`'s password and returned the person and the membership added after an older backup, and the OAuth2 client with its secret.
- The runbook's commands then restored the service in place.

`postgresql-backup-restore` and `postgresql-backup-restore-prepare-starts-no-dumps` pass on Pyrite with the changed module, and so do `checks.x86_64-linux.fleet-alert` and `postgresql-backup-obligations`.

It does not show that the real copy restores, that a passkey signs in, or that magnetite writes its backup within half an hour (8.5, 8.6).

## 8.3 The drill's Kanidm part, rehearsed

On stibnite on 2026-12-24, the script's Kanidm step alone, cut from `drill.sh` and run on a backup of invented accounts laid out as restic restores it:
- whole copy: 5 of 5 judgements pass, with 1 person, 1 OAuth2 client and 34 groups with 47 memberships equal;
- copy cut short: `FAIL  no snapshot holds a complete Kanidm backup`;
- version file naming 1.99.0: `FAIL  the repository's nixpkgs has no Kanidm 1.99`;
- a person and a group's members removed from the second backup: people and groups fail, clients pass.

The step that fetches Kanidm's copy from the bucket has not run; the first drill after a night's run is its first run (8.6).

## 10.1 The services' files, before a deploy

- `checks.x86_64-linux.service-files-backup-obligations` and `postgresql-backup-obligations` build. `fleet-alert-promtool` and `fleet-alert-main-rules-clause`, the two parts of `checks.x86_64-linux.fleet-alert` that read the changed rule, build; the rest of that check was not built.
- `nixos-magnetite`, `nixos-cinnabar` and `vm-test-evaluates-service-files-backup-restore` evaluate.
- The program was run on a Mac with stand-ins for `zfs`, `mount` and `umount` and with real restic, tar and age. A complete run uploaded four files and the encrypted one and none of three invented keys. With a missing directory, a link in a key's place and unusable recipients it uploaded the rest, named the fault and ended with 1. A snapshot left over was replaced.

It does not show ZFS, the mount, the unit or a service: that is 10.2, which has not run.
