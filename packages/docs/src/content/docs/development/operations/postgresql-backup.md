---
title: PostgreSQL backups
description: "How magnetite's PostgreSQL databases, the accounts of Kanidm and Rauthy, what people wrote in ironstar and the files of Gitea, Synapse and Omnigent reach R2 every night, what PostgresqlBackupStale means and what to do about it, how to restore one database, all of them, Kanidm, Rauthy or ironstar, the off-host drill, and the checklist for turning the backup on."
---

This runbook covers the nightly off-host backup of a host's PostgreSQL databases, its Kanidm server, its Rauthy servers and its ironstar servers, `flake.modules.nixos.postgresql-backup` in `modules/nixos/postgresql-backup.nix` (openspec change `back-up-postgresql-off-host`).
It also covers the backup of what Gitea, Synapse (the Matrix server) and Omnigent keep in files beside their databases, `flake.modules.nixos.service-files-backup` in `modules/nixos/service-files-backup.nix`. That is a job of its own, described in "The services' files".
Today magnetite is the only host running PostgreSQL, and the only one running Kanidm or Rauthy, whose one server there is `rauthy-main`.

## What is and is not backed up

Backed up, every night:
- every database in `services.postgresql.ensureDatabases` except those of parked services (`vanixiets.postgresqlCollation.parkedDatabases`). On magnetite these are gitea, gitea-mq, matrix-synapse, niks3, nixbot and omnigent;
- the roles and their password hashes, as `globals.sql`;
- Kanidm's newest online backup: its people, groups, memberships and OAuth2 clients, with their credentials;
- `rauthy-main`'s newest nightly copy: its people with their passkeys, its apps, its settings and its signing keys, and `deletions.txt`, the accounts deleted so far by number;
- where the host runs one, each ironstar's newest nightly copy, `ironstar-<name>`, with all its tables; an instance with made-up data (`madeUpData`) is left out.
- where the host runs one, each totum's newest nightly copy, under the name of its unit, with the files beside its questions; one whose entry in `vanixiets.totumCopies` says `upload = false`, as the stage's does, is left out.

Each of these services' copies goes into one file, `/var/lib/<service>-backup/copy.tar.age`, encrypted with age. Beside it stands a one-line file in plain text, `version`, with the service's version and the copy's name. `<service>` is `kanidm`, `rauthy-main`, `ironstar-<name>` or the unit of a totum.
Of ironstar, everything said below about Rauthy's copy holds, except that its folder `tables` stands in the place of the list of deletions, and that nothing in it is encrypted a second time.

A second job uploads, every night as well, what services keep in files beside their databases:
- Gitea's repositories, `/var/lib/gitea/repositories`, and `/var/lib/gitea/data` with the LFS objects, attachments and avatars;
- Synapse's media, `/var/lib/matrix-synapse/media_store`, and its signing key, `homeserver.signing.key` beside it;
- Omnigent's artifacts, `/var/lib/omnigent/artifacts`;
- the key `/var/lib/gitea/custom/conf/secret_key`, with which Gitea encrypts values in its database, such as the secrets of one-time codes and the passwords of mirrors. Without it those values are lost although the database is restored.

Not backed up:
- what Gitea makes anew by itself: `app.ini`, which comes from the configuration, the other secrets beside `secret_key`, and `/var/lib/gitea/data/jwt`, the key that signs tokens for apps whose people sign in through Gitea. After a restore they sign in there again;
- Omnigent's logs, cache and crash reports;
- niks3's NARs, which are already in R2;
- the services' clan vars, which are already in the repository, Rauthy's encryption key among them;
- a parked service's database while it stays parked.

The recovery point is up to 24 h for PostgreSQL: there is no WAL archiving.
For Kanidm and Rauthy it is up to 25 h: their copies are written at 02:00 UTC and are the newest until the next night's run ends.
For the services' files it is about 24 h: they are copied at 05:00 UTC.

### Who can read the copies

restic encrypts everything on magnetite before it leaves.
Reading the bucket's files takes the repository password and access to the bucket.
The password's readers are the custodian keys, which are the two root keys and the recovery key, and magnetite itself. They can read PostgreSQL's dumps, Gitea's repositories, Synapse's media and Omnigent's artifacts.

Synapse's signing key and Gitea's `secret_key` are encrypted once more before restic takes them, for the same three keys as the copies of Kanidm and Rauthy below. Whoever has the first can speak in the Matrix server's name.

The copies of Kanidm, Rauthy, ironstar and totum are encrypted once more before restic takes them.
Only the two root keys and the recovery key open that layer, made with age.
Whoever is root on magnetite can read these services' own databases and the copies on its disk, but not the ones in the bucket.
The keys are read from `sops/users/root/key.json` and `sops/users/recovery/key.json`; the host's machine check fails when one of them is missing or any other key is added.

**Without one of these three keys nobody can restore any of the four from the bucket.**
A copy opens only with a key it was made for. After a root key is replaced, keep the former one until the last copy made for it has expired, about six months after the deploy that brought the new key.

This guards the bucket and the repository's password, not the machine: magnetite's disk holds Rauthy's copies of the last three days and Kanidm's last seven in the clear.
Each night's file is stored whole, because an encrypted file shares nothing with the one before; at about 60 KB for Kanidm and a megabyte for Rauthy that is nothing.
No unencrypted copy of either was ever uploaded: no revision of `modules/nixos/postgresql-backup.nix` on `main` named one before the encryption was there.

Kanidm's copy holds, once decrypted, in the clear:
- names, mail addresses, groups and sessions;
- **the private keys Kanidm signs sessions and tokens with** (`DbValueKeyInternal` in `server/lib/src/be/dbvalue.rs` of Kanidm 1.12.4);
- every OAuth2 client's secret;
- reset links not used yet;
- where a person has them, the secrets of one-time codes and of RADIUS.

Passwords are in Kanidm's copy as Argon2id hashes, passkeys as public halves.

Rauthy's copy holds:
- names, e-mail addresses and the public halves of passkeys;
- people's roles and groups;
- people's address, telephone number and date of birth, where they entered them;
- from which IP addresses and browsers people signed in, and when;
- the apps and their addresses;
- the one-time links not used yet.

The signing keys and client secrets in Rauthy's copy are encrypted with the key in clan var `rauthy-main-encryption-1`, which the custodian keys and magnetite can open. There is no password in the copy, because this server accepts none.

**A deleted account stays in the copies.** Weekly and monthly copies keep it for up to about six months, in Kanidm's and in Rauthy's, and nothing removes one person from a copy already made. After that no snapshot shows the copy, but its encrypted bytes can lie in the bucket somewhat longer: restic's clean-up leaves a file that is still partly in use alone while at most 5% of the repository is unused. Rauthy's own copies on magnetite's disk go after three days, Kanidm's after seven newer ones.
Restoring an old copy brings a deleted account or credential back. After a restore `rauthy-main deletions` names the accounts that are back.
Kanidm keeps no such list, and nothing warns before or after its restore: whoever restores it has to know which people were removed since that night, and compares `kanidm person list` with that.

## The nightly backup

At 02:30 UTC (with up to 15 min of random delay, and at the next boot if a night was missed) the timer starts `restic-backups-postgresql.service`:

1. Its prepare step starts, one at a time, `postgresqlBackup-<db>.service` for every database and then `postgresql-dump-globals.service`. Each writes an uncompressed `pg_dump -C` file, `<db>.sql`, or `globals.sql`, to `/var/backup/postgresql-nightly`, keeping the previous night's `<db>.sql` as `<db>.prev.sql`. If any dump fails, the job fails before uploading anything, so restic never uploads an old dump as tonight's. The step then starts a check for each service that writes its own copy, `kanidm-backup-check.service` and `rauthy-main-backup-check.service`. Each check accepts the newest copy only if it is at most 24 h old, complete and restorable by the version the host runs. It then encrypts the accepted copy through a pipe, Rauthy's together with `deletions.txt`, without writing a second plain copy, and writes that copy's version and name to `/var/lib/<service>-backup/version`. Kanidm's must be of the host's release series; Rauthy's must not be from a newer version. Rauthy's check also fails when `deletions.txt` beside the copy is missing or more than 24 h old, but the accounts are uploaded then too: one copied without the list can be deleted again after a restore, one never copied is lost.
2. `restic unlock` removes the repository's stale locks: one more than 30 minutes old, which a running restic refreshes every 5 minutes, or one taken on this host by a process that is gone (restic 0.20.0, `internal/repository/lock_file.go`). A run interrupted in its prune or check leaves an exclusive lock, and restic refuses a backup while any exclusive lock is in the repository, so this step comes before the backup. It also removes the lock of a restic that is still running when that lock has not been refreshed for 30 minutes. This happens to a restic that is suspended, or cut off from the repository, for that long, and to one on another host whose clock is more than 30 minutes behind this one. It also happens when this host's clock is stepped more than 30 minutes forward. The job is its repository path's only locking writer, so a locking restic run by hand at 02:30 under one of those conditions is the one that could lose its lock.
3. `restic backup` uploads exactly those files, and each other service's encrypted file with its version file, if its check accepted the copy, to the repository `s3:https://1ece4a9a8f092f8cbdd679d22b9ecb1f.r2.cloudflarestorage.com/sciexp-postgresql-backup/<host>`.
4. `restic forget --prune` keeps 7 daily, 4 weekly and 6 monthly snapshots. Restic owns every deletion in the bucket: never add an age-based lifecycle rule to `sciexp-postgresql-backup`, because deleting packs behind restic's back corrupts the repository.
5. `restic check --read-data-subset=10%` reads back a random tenth of the repository, so the whole repository is verified every few weeks.
6. The job records the time for each part whose complete copy it has now uploaded, `postgresql`, `kanidm` and `rauthy-main`, one file each in `/var/lib/postgresql-backup-metrics`, and writes them as `vanixiets_postgresql_backup_last_success_timestamp_seconds{part="…"}` to `postgresql-backup.prom` in node_exporter's textfile directory, `/run/node-exporter-textfile`.
7. If a copy was refused or Rauthy's list is missing or old, the job fails here, with everything else uploaded, pruned and checked, and its journal says which it was.

A failed dump unit, a failed check or a failed job posts a failure notice naming the unit.
The names say what failed:

| Notices | PostgreSQL's copy | The other services' copies |
|---|---|---|
| `kanidm-backup-check` and `restic-backups-postgresql` | uploaded | Kanidm's not uploaded, Rauthy's uploaded |
| `rauthy-main-backup-check` and `restic-backups-postgresql` | uploaded | Kanidm's uploaded; Rauthy's not, or without a fresh list: the check's journal says which |
| `postgresqlBackup-<db>` or `postgresql-dump-globals`, and `restic-backups-postgresql` | not uploaded | not uploaded |
| `restic-backups-postgresql` alone | read its journal | read its journal |

Kanidm writes its backup itself, on the schedule in `modules/nixos/kanidm.nix`, and does not catch up a night on which it was down at 02:00 UTC.
The half hour until the job is assumed to suffice for writing it; a file still being written fails the check as incomplete.
Rauthy writes its copy itself at 02:00 UTC, names it only once it is complete, and does not catch up a night on which it was down. `rauthy-main-deletions.service` writes `deletions.txt` at 02:15 UTC, every night, also when nothing was deleted.

`/var/backup/postgresql-nightly` is its own dataset, `zroot/root/postgresql-dumps`, with auto-snapshot off and a 16G quota.

### The services' files

`restic-backups-service-files.service` starts at 05:00 UTC, with up to 15 min of random delay, and at the next boot, after PostgreSQL's job, if a night was missed.
It uses the same bucket, bucket key and repository password as PostgreSQL's job, and a repository of its own, `<host>-service-files` beside `<host>`.
In one repository, each day's last snapshot alone would be kept, and that would be this job's, without the databases.

1. The job takes the ZFS snapshot `zroot/root/nixos@service-files` and mounts it where only the job sees it. All files are therefore of one instant, while the services go on writing.
2. It puts the two keys into one encrypted file, `/var/lib/service-files-backup/copy.tar.age`, through a pipe.
3. `restic backup` uploads the directories and that file, under the paths they have on the host. The snapshot is then destroyed. If that fails, the journal says so, and the next run destroys it before it begins; if that fails too, the next run fails.
4. `forget --prune` and `check` run with the same settings as for PostgreSQL, and the job records its time as the part `service-files`.

When a directory or a key is missing or is a link, when a key is empty, or when encrypting fails, the job uploads the rest and then fails. Its journal names what is missing. It touches nothing of PostgreSQL's job, which has run by then.

**What does not fit together after a restore, at worst.** The databases are dumped about two and a half hours before the files are copied. What somebody did in between is in the files and not in the database, or the other way round:
- a push is in the repository, while Gitea's activity page does not show it;
- a repository made in between is on the disk, and Gitea does not list it;
- an attachment, picture or repository deleted in between is still listed, and opening it gives an error;
- a push that was running at the instant of the snapshot is missing, and it can leave a file `*.lock` in the repository that refuses the next push to that branch. "Restoring the services' files" removes it.

### Why the timestamp is copied every 60 s

`postgresql-backup-metric.service` runs at boot and then every 60 s from its timer:
- when a part has no recorded time under `/var/lib`, it records the current one;
- then it writes all parts' times into the textfile directory again.

The record lives under `/var/lib` so the last success survives a reboot; the textfile directory is under `/run`, so its copy is lost at every boot and must be restored. The copy is also refreshed every minute, not only after each night's run, because `HostProbeStale` fires on any textfile older than 300 s on a host with a textfile writer. A file written once a night would keep that alert firing all day.

The first recorded time covers a part that is never copied: it is the time the part was first activated, so `PostgresqlBackupStale` reports it 36 h later.

## When PostgresqlBackupStale fires

The alert fires when `time() - vanixiets_postgresql_backup_last_success_timestamp_seconds > 129600` (36 h) has held for 10 min. The night's run either did not happen or never fully succeeded. A run that fails also posts its own unit notice. This alert also covers a timer that never fires.

The alert names the part in its line `part=`, and the other parts of the host without such an alert have a newer copy:
- `part=kanidm` or `part=rauthy-main` alone: PostgreSQL's copies are in the bucket, and only that service has no new complete one;
- `part=service-files`: the job `restic-backups-service-files` has not succeeded; PostgreSQL's job is another one;
- `part=postgresql`, with or without others: for 36 h no run of PostgreSQL's job has reached its end, so none of its parts is current.

On the host, as root:

```bash
systemctl list-timers restic-backups-postgresql restic-backups-service-files
systemctl status restic-backups-postgresql restic-backups-service-files 'postgresqlBackup-*' postgresql-dump-globals '*-backup-check'
journalctl -u restic-backups-postgresql -u restic-backups-service-files -u '*-backup-check' --since -2d
for part in postgresql kanidm rauthy-main service-files; do echo "$part: $(date -d @"$(cat /var/lib/postgresql-backup-metrics/$part)")"; done
```

Then fix the cause and start a run by hand, of the job that failed:

```bash
systemctl start restic-backups-postgresql
systemctl start restic-backups-service-files
```

Common causes:
- a dump failed: read its unit's journal;
- Kanidm's backup was refused: `kanidm-backup-check`'s journal gives the reason, and `journalctl -u kanidm --since -2d | grep -i backup` shows what Kanidm did. A run started by hand succeeds only once Kanidm has written a new backup, at the next 02:00 UTC;
- Rauthy's copy was refused: `rauthy-main-backup-check`'s journal gives the reason. If its list is old or missing, `systemctl start rauthy-main-deletions` writes it. If the copy is, `journalctl -u rauthy-main --since -2d | grep -i backup` shows what Rauthy did, and an administrator can have a new one made on the page `/auth/v1/admin/config/backups`;
- a file of a service is missing: `restic-backups-service-files`' journal names it. If the service was removed or keeps it elsewhere now, correct `filesOf` in `modules/nixos/service-files-backup.nix`;
- the former ZFS snapshot cannot be destroyed (`dataset is busy`): something on the host still uses `zroot/root/nixos@service-files`. `zfs holds zroot/root/nixos@service-files` and `grep -l service-files /proc/[0-9]*/mounts` show what;
- R2 refused the key: the token was revoked or rescoped;
- the repository is locked by a restic that is still running, or by one whose lock is less than 30 minutes old, which the job's own `unlock` leaves: `restic-postgresql --no-lock list locks` and `restic-postgresql --no-lock cat lock <id>` show its host, pid and time; once it has stopped, `restic-postgresql unlock`;
- the dataset is full: `zfs list zroot/root/postgresql-dumps`.

The alert resolves within a few minutes after the next successful run, once the metric unit has copied the new time.

If `postgresql-backup-metric.service` itself fails, `HostProbeStale` fires for magnetite instead; read its journal.

## Listing snapshots

On the host, as root, the job's wrapper carries the repository, key and password:

```bash
restic-postgresql snapshots
restic-postgresql ls latest
restic-service-files snapshots      # the services' files, a repository of their own
restic-service-files ls latest
```

The newest snapshot need not hold a copy of Kanidm or Rauthy.
The newest one that does is the last of those holding the version file:

```bash
restic-postgresql snapshots --path /var/lib/kanidm-backup/version
restic-postgresql snapshots --path /var/lib/rauthy-main-backup/version
```

Each day keeps its last snapshot only, so a run without one of them replaces an earlier one of the same day that had it.

For yesterday's data without R2, the previous dump of each database is still on disk as `/var/backup/postgresql-nightly/<db>.prev.sql`, next to the current `<db>.sql`.

## Restoring one database in place

As root on the host, for database `<db>`:

1. Fetch the dump:

   ```bash
   restic-postgresql restore latest --include /var/backup/postgresql-nightly/<db>.sql --target /tmp/r
   ```

   Use a snapshot ID from `restic-postgresql snapshots` instead of `latest` for an older night.
2. Stop the service that owns the database and everything that writes to it, for example `systemctl stop gitea` for `gitea`, `systemctl stop nixbot` for `nixbot`.
3. Drop and reload. The dump recreates the database with its owner and options, so load it while connected to `postgres`:

   ```bash
   sudo -u postgres dropdb '<db>'
   cat /tmp/r/var/backup/postgresql-nightly/<db>.sql | sudo -u postgres psql -X -v ON_ERROR_STOP=1 -d postgres
   ```

   The dump is piped from root because the restored directories are readable by root only.
4. If glibc's collation version changed between the dump and now, `PostgresqlCollationDrift` names the database. Reindex it before starting the service:

   ```bash
   sudo -u postgres psql -d '<db>' -c 'REINDEX DATABASE "<db>"' -c 'ALTER DATABASE "<db>" REFRESH COLLATION VERSION'
   ```

5. Start the services again and `rm -rf /tmp/r`.

### Restoring under a scratch name

To inspect an old copy beside the live database, rename it in the dump before loading. The dump names the database in its `CREATE DATABASE`, `ALTER DATABASE` and `\connect` lines; check them first, since names with a hyphen are quoted:

```bash
grep -n -E '^(CREATE|ALTER) DATABASE|^\\connect' /tmp/r/var/backup/postgresql-nightly/<db>.sql
sed -e 's/^CREATE DATABASE <db> /CREATE DATABASE <db>_restore /' \
    -e 's/^ALTER DATABASE <db> /ALTER DATABASE <db>_restore /' \
    -e 's/^\\connect <db>$/\\connect <db>_restore/' \
    /tmp/r/var/backup/postgresql-nightly/<db>.sql | sudo -u postgres psql -X -v ON_ERROR_STOP=1 -d postgres
```

Drop `<db>_restore` when done.

## Restoring everything onto a rebuilt host

After a reinstall, the services' modules create their databases empty at PostgreSQL's first start, so each must be dropped before its dump recreates it.

1. Deploy the host. Then stop both backups, `systemctl stop restic-backups-postgresql.timer restic-backups-service-files.timer`, until everything is restored: a run would upload the new, empty services as tonight's copy, and `latest` would then find those. Stop every service using PostgreSQL. Leave `postgresql.service` running.
2. Fetch all files: `restic-postgresql restore latest --target /tmp/r`.
3. Load the roles first. `globals.sql` recreates `postgres` and the service roles, which already exist, so expect one `already exists` error per such role; its `ALTER ROLE` lines still set the passwords:

   ```bash
   cat /tmp/r/var/backup/postgresql-nightly/globals.sql | sudo -u postgres psql -X -d postgres
   ```

4. For each database: `sudo -u postgres dropdb '<db>'`, then load its dump as in "Restoring one database in place".
5. Reindex where `PostgresqlCollationDrift` names a database, start the services, and remove `/tmp/r`.

Restore the files of Gitea, Synapse and Omnigent as in the next section, before you start these three services in step 5.
Restore Kanidm and Rauthy as in the sections after it, then start the timers again with `systemctl start restic-backups-postgresql.timer restic-backups-service-files.timer`.

## Restoring the services' files

The files of Gitea, Synapse and Omnigent, on a rebuilt host or after files were lost.
Restore the databases first if they are lost too.
What the services wrote since the copy is moved aside, not deleted.
`vmTests.x86_64-linux.service-files-backup-restore` follows these steps with invented accounts. Nobody has followed them yet with a copy from the bucket.

You need root on the host, and only for the two keys a root key (a YubiKey with its PIN) at your Mac.
For a single service, leave the others out of steps 1, 4 and 5.

1. On the host, as root, stop the services:

   ```bash
   systemctl stop gitea matrix-synapse omnigent
   ```

2. Choose the snapshot and fetch it. `latest` is the newest. Take an ID from `restic-service-files snapshots` instead for an older night, or when a rebuilt host has already uploaded its own empty directories:

   ```bash
   snapshot=latest
   mkdir -m 700 /root/f /root/f-before
   restic-service-files restore $snapshot --target /root/f
   ls /root/f/var/lib /root/f/var/lib/service-files-backup
   ```

   The first directory has `gitea`, `matrix-synapse`, `omnigent` and `service-files-backup`, and the last one holds `copy.tar.age`. If one is missing, that night's run failed; take an older snapshot.
3. Fetch the two keys, unless the files `/var/lib/matrix-synapse/homeserver.signing.key` and `/var/lib/gitea/custom/conf/secret_key` survived. A rebuilt host has made new ones at its first start, which are of no use. On the Mac with the root key plugged in, in this repository's dev shell and in bash, with the same snapshot; type the PIN when asked and touch the key when it blinks:

   ```bash
   snapshot=latest
   ssh cameron@magnetite.sciexp.internal sudo restic-service-files dump \
       $snapshot /var/lib/service-files-backup/copy.tar.age \
     | with-root-key --alone sh -c 'age -d -i "$SOPS_AGE_KEY_FILE"' \
     | ssh cameron@magnetite.sciexp.internal sudo tar -x -C /root/f
   ```

   Go on only if no command printed an error.
4. On the host, put everything in place. What was not fetched stays as it is. The first part of each path is also the name of the account that owns it:

   ```bash
   for path in gitea/repositories gitea/data gitea/custom/conf/secret_key \
       matrix-synapse/media_store matrix-synapse/homeserver.signing.key omnigent/artifacts; do
     [ -e /root/f/var/lib/$path ] || { echo "$path was not fetched"; continue; }
     service=${path%%/*}
     mkdir -p /root/f-before/${path%/*}
     if [ -e /var/lib/$path ]; then mv /var/lib/$path /root/f-before/$path; fi
     mv /root/f/var/lib/$path /var/lib/$path
     chown -R $service:$service /var/lib/$path
   done
   find /var/lib/gitea/repositories -name '*.lock' -print -delete
   ```

   The last line removes what a push left that was running when the copy was made. It usually prints nothing.
5. Start the services:

   ```bash
   systemctl start gitea matrix-synapse omnigent
   ```

6. Check them. Clone a repository, with an LFS file if it has one, and open an old picture in a Matrix room. Synapse must name the restored signing key, so these two commands print the same name after `ed25519:` and `ed25519 `:

   ```bash
   curl -s http://127.0.0.1:8008/_matrix/key/v2/server | grep -o 'ed25519:[A-Za-z0-9_]*' | sort -u
   cut -d ' ' -f 1,2 /var/lib/matrix-synapse/homeserver.signing.key
   ```

7. Remove the fetched files, which hold the keys and private data: `rm -rf /root/f`. Remove `/root/f-before` once nothing in it is missed.

## Decrypting a service's copy from the bucket

For Kanidm and Rauthy, when no copy on magnetite's own disk will do.
Magnetite fetches the encrypted file, your Mac decrypts it with the root key, and magnetite receives the copy; no plain file is written on the Mac.
It takes the PIN and one touch for each service.

On magnetite, as root, make the directory, `/root/k` for Kanidm or `/root/r` for Rauthy:

```bash
mkdir -m 700 /root/k
```

On the Mac with the root key plugged in, in this repository's dev shell, which has `age`, and in bash. Type the PIN when asked and touch the key when it blinks:

```bash
service=kanidm into=/root/k     # or: service=rauthy-main into=/root/r
ssh cameron@magnetite.sciexp.internal sudo restic-postgresql dump \
    --path /var/lib/$service-backup/version latest /var/lib/$service-backup/copy.tar.age \
  | with-root-key --alone sh -c 'age -d -i "$SOPS_AGE_KEY_FILE"' \
  | ssh cameron@magnetite.sciexp.internal sudo tar -x -C $into
```

Not plain `latest`: the newest snapshot may hold no copy of the service. For an older night, or when a rebuilt host has already uploaded its own empty server, replace `--path /var/lib/$service-backup/version latest` by an ID from "Listing snapshots".
Go on only if no command printed an error.
On magnetite, `restic-postgresql dump --path /var/lib/<service>-backup/version latest /var/lib/<service>-backup/version` prints the version that wrote the copy.

## Restoring Kanidm

Kanidm restores only a backup of its own release series, 1.12 for example, and the version file beside the encrypted copy says which that is.
A restore replaces every account, membership and client with the copy's; what changed since is lost.

As root on the host:

1. Get a plain copy. While magnetite's disk lives, take one of its own last seven; nothing needs to be fetched or decrypted:

   ```bash
   ls -l /var/lib/kanidm/backups
   mkdir -m 700 /root/k
   cp /var/lib/kanidm/backups/backup-<time>.json.gz /root/k/
   ```

   Otherwise take the newest one from the bucket, with one touch, as in "Decrypting a service's copy from the bucket". Either way the copy itself names its release series:

   ```bash
   gzip -dc /root/k/backup-*.json.gz | jq -r .version
   ```

2. Read the host's Kanidm and its configuration from the unit, and compare the versions:

   ```bash
   read -r kanidmd config < <(systemctl cat kanidm | sed -n 's/^ExecStart=\([^ ]*\) server -c \(.*\)$/\1 \2/p')
   "$kanidmd" version
   ```

   If the first two numbers differ from the copy's, stop and see "Restoring a backup from another Kanidm version".
3. Stop Kanidm and set its database aside:

   ```bash
   systemctl stop kanidm
   mkdir -m 700 /root/kanidm-before
   mv /var/lib/kanidm/kanidm.db* /root/kanidm-before/
   ```

4. Restore as the `kanidm` user, so that the new database belongs to it:

   ```bash
   install -o kanidm -g kanidm -m 0600 /root/k/backup-*.json.gz /var/lib/kanidm/restore.json.gz
   runuser -u kanidm -- "$kanidmd" database restore -c "$config" /var/lib/kanidm/restore.json.gz 2>&1 | grep -F 'Restore Success!'
   ```

   The restore worked only if this prints a line with `Restore Success!`. `kanidmd` also exits 0 when it could not open the file, so never go by its exit status. Without the line, run the command again without `grep`, read the error, and put the files of `/root/kanidm-before` back before starting Kanidm.
5. Start Kanidm. Its start sets the `admin` and `idm_admin` passwords and the declared clients' secrets from the clan vars again:

   ```bash
   systemctl start kanidm
   systemctl start kanidm-site-branding
   ```

6. Remove again the people who were removed since that night. Kanidm keeps no list of them, so compare `kanidm person list` with who should be there.
7. Check a person and a group as in the [Kanidm runbook](/development/operations/identity/kanidm/), and sign in to one application.
8. Remove the plain copies, which hold credentials: `rm -rf /root/k /root/kanidm-before /var/lib/kanidm/restore.json.gz`.

### Restoring a backup from another Kanidm version

Kanidm upgrades one release series at a time and refuses to restore another's backup.
Restore with the series the copy names, then upgrade step by step:

1. In a checkout, find the commits that changed the series: `git log --oneline -G 'kanidmWithSecretProvisioning_' -- modules/nixos/kanidm.nix`.
2. Take the commit whose `modules/nixos/kanidm.nix` names the copy's series, and deploy the host from it.
3. Restore as above.
4. Deploy each later series in turn, and `main` last.

### If a plain copy of Kanidm leaked

A copy from the bucket is no use to a finder without a root key or the recovery key. This section is for a plain one, or for the case that they have such a key.
With the signing keys in it the finder can make a valid session for any account, `idm_admin` included, so this is urgent at any age of the copy. See "If a backup leaks" for what else to renew.
The commands were tried on a throwaway server with Kanidm 1.12.4, not on magnetite.

Log in as both administrators first, as in the [Kanidm runbook](/development/operations/identity/kanidm/): `admin` may change the domain, `idm_admin` the clients.

1. Revoke the domain's keys. This signs everybody out and makes new keys at once. `show` lists them as `key_internal_data: <id>: valid …`; revoke each valid one:

   ```bash
   kanidm system domain show --name admin | grep key_internal_data
   kanidm system domain revoke-key <id> --name admin
   ```

   Revoking the `jws_es256` key ends your own login too. Log in again as both, and go on with the keys that are left.
2. Revoke the keys of each client in `kanidm system oauth2 list --name idm_admin`. `rotate-cryptographic-keys` is not enough, because it keeps the former keys valid:

   ```bash
   kanidm system oauth2 get <client> --name idm_admin | grep key_internal_data
   kanidm system oauth2 revoke-cryptographic-key <client> <id> --name idm_admin
   ```

3. Make new client secrets. They come from clan vars, which Kanidm takes in at its start, so do not use `reset-basic-secret`. The deploy restarts Kanidm and the app that holds the secret:

   ```bash
   for name in synapse omnigent perses gitea sso; do
     clan vars generate magnetite --generator kanidm-oauth2-$name --regenerate
   done
   ```

4. In the same deploy, make new passwords for the two administrators, `--generator kanidm-admin-password` and `--generator kanidm-idm-admin-password`. Their hashes are of long random passphrases, so this is a precaution.
5. End the apps' sessions, which outlast Kanidm's: the gateway's (a new `sso-cookie-secret`), Matrix's, Omnigent's, Perses' and Gitea's.
6. Look for what the finder may have done meanwhile: `kanidm person list`, the members of each group, and each person's credentials, `kanidm person credential status <person>`.
7. A person who has a password in Kanidm changes it, one with one-time codes sets them up anew, and a RADIUS secret is made anew. The household's people have passkeys only.

What need not be renewed, and why:
- **Passkeys**: the copy has only their public halves. The private halves never leave the person's device.
- **Reset links**: they end by themselves, after 24 hours at most. Only with a younger copy, look in step 6 for a passkey nobody knows.

A restore of a copy from before these steps brings the former keys back as valid. Do them again after it.

## Restoring Rauthy

The same steps serve a damaged database and a rebuilt host with an empty disk.
A restore replaces every account, passkey and app with the copy's; what changed since is lost.

| What is needed | Who opens it |
|---|---|
| the repository password and the bucket key | magnetite, from the secrets its deploy brought; no touch |
| Rauthy's encryption key, `rauthy-main-encryption-1` | the same; no touch |
| the plain copy, from magnetite's own disk while it lives | root there; no touch |
| the plain copy, from the bucket | a root key or the recovery key: with a root key the PIN and one touch |
| magnetite's own machine key, only when the host is installed anew | a root key, with its PIN and touches, during the installation |

The encryption key must be the one the copy was written with, which is the one in the repository. Never generate a new one for a rebuilt host: the copy's signing keys and client secrets could then not be read.
The passkeys work only at the name they were made for, `auth.scientistexperience.net`.

So far this restore has been tried only in `vmTests.x86_64-linux.rauthy-backup-restore`, with invented accounts. Nobody has fetched a real copy from the bucket until the drill below has passed once with Rauthy in it.

As root on the host:

1. Get a plain copy. While magnetite's disk lives, take one of its own copies, made in the last three days; nothing needs to be fetched or decrypted:

   ```bash
   ls -l /var/lib/rauthy-main/state_machine/backups
   mkdir -m 700 /root/r
   cp /var/lib/rauthy-main/state_machine/backups/{backup_node_1_<time>.sqlite,deletions.txt} /root/r/
   ```

   Otherwise take the newest one from the bucket, with one touch, as in "Decrypting a service's copy from the bucket".

   Keep the files' names: the copy's name says when it was made, and the first line of `deletions.txt` when the list was written. Step 2 compares the two.
2. Restore it. The command stops the server, starts it on the copy and waits until it answers; if it does not, the former database comes back and the command fails:

   ```bash
   ls -l /root/r
   rauthy-main restore /root/r/backup_node_1_<time>.sqlite
   ```

   It refuses, and changes nothing, when `deletions.txt` beside the copy is missing, older than the copy or without its first line, because deleted accounts could then come back unnamed. Look for a newer list in another snapshot; to go on without one, use `rauthy-main restore --without-deletions <file>`.

3. Do the two things it prints: sign in and press "Invalidate All Sessions", then delete again the accounts it lists as `IS BACK`. It takes in the `deletions.txt` beside the copy. After the loss of the disk it does not know the accounts deleted since that night's run.
4. Remove the plain copy, which holds everybody's address: `rm -rf /root/r`.

A copy written by an older Rauthy is brought up to date at its first start; `restic-postgresql dump --path /var/lib/rauthy-main-backup/version latest /var/lib/rauthy-main-backup/version` prints the version.
One written by a newer Rauthy needs that version: deploy the commit whose `pkgs/by-name/rauthy/pin.json` names it.

## Restoring ironstar

While the host's disk lives, its own copies of the last three days are in `/var/lib/ironstar-<name>/backups`.
Otherwise make `/root/i` on the host and decrypt the copy from the bucket as in "Decrypting a service's copy from the bucket", with `service=ironstar-<name> into=/root/i`.
The database and its tables then lie side by side there, and one command restores both:

```bash
ironstar-<name> restore /root/i/ironstar_<time>.db
rm -rf /root/i
```

What the command does and what remains to be done is in [ironstar's own runbook](/development/operations/ironstar/).

## Restoring totum

While the host's disk lives, its own copies of the last three days are in `/var/lib/<unit>/copies`, for the unit `totum-main` as for the stage's `totum-stage`.
The files beside its questions, such as slides, are in the folder `scores` there, each with its SHA-256 as its name.
Otherwise make `/root/t` on the host, decrypt the copy from the bucket as in "Decrypting a service's copy from the bucket", with `service=<unit> into=/root/t`, and move it into that folder with `install -o <unit> -g <unit> -m 600`.

`<program>` is the second path in the unit's `ExecStart`, the one that ends in `/bin/totum`; the first is the script that starts it. The build that runs must not be older than the one that wrote the copy: the first word of the file `version` beside an encrypted copy is that build's SHA-256, which `chosen-build name <program>` prints for the one that runs.

For `totum-stage`, first stop what would start the unit again in the middle: `systemctl stop totum-stage-follow.timer totum-stage-follow.service`. Start the timer again at the end. `totum-main` has no such timer, but after ten minutes without a report `TotumSilent` goes to a phone.

To try a restore, make a fresh copy while the server still runs: `systemctl start <unit>-copy.service`.

```bash
unit=totum-main
before=/root/$unit-before-$(date +%Y%m%dT%H%M%S)
systemctl stop $unit
mkdir -m 700 $before && mv /var/lib/$unit/totum.db* $before/
runuser -u $unit -- <program> put-back /var/lib/$unit/copies/totum_<time>.db /var/lib/$unit/totum.db
systemctl start $unit
```

It has worked when `put-back` ends with 0 and `/health` on the unit's loopback port answers "totum is up". The table `events` then has at least as many rows as in the copy, since `put-back` adds a few of its own. Count them in a second copy, never in the file that the server has open.

Afterwards everybody signs in again, and every access key given out before has to be made anew: an ended one would otherwise work again.
What was written after the copy is lost. The former database in `$before` holds what people wrote; remove it once the restored one is right.
A trial of this on the stage loses nothing, since its data are made up.

The files beside questions stay where they are, in `/var/lib/<unit>/scores`, and nothing removes one. If that folder is lost, bring it back before `put-back`, which otherwise names the slides whose files are missing: `cp -r` the folder `scores` of the copy to `/var/lib/<unit>/scores` and give it to `<unit>` with `chown -R`.

## Restoring without magnetite

A checkout, a root key (a YubiKey with its PIN) and the bucket are enough to read the backups on a workstation.
Each of the two values takes one touch of the key, and Kanidm's and Rauthy's copies one more each. Nothing on screen asks for a touch: the key blinks.

```bash
cd vanixiets   # a checkout of main
vars=vars/per-machine/magnetite
export RESTIC_PASSWORD="$(with-root-key --alone sops decrypt $vars/postgresql-backup-restic/password/secret)"
set -a; source <(with-root-key --alone sops decrypt $vars/postgresql-backup-r2/env/secret); set +a
export RESTIC_REPOSITORY=s3:https://1ece4a9a8f092f8cbdd679d22b9ecb1f.r2.cloudflarestorage.com/sciexp-postgresql-backup/magnetite
restic() { nix run nixpkgs#restic -- -o s3.bucket-lookup=path -o s3.region=auto "$@"; }
restic snapshots
restic restore latest --target /tmp/r                                          # the newest, for PostgreSQL
restic restore latest --path /var/lib/kanidm-backup/version --target /tmp/k    # the newest holding Kanidm
restic restore latest --path /var/lib/rauthy-main-backup/version --target /tmp/y    # the newest holding Rauthy
restic --repo "$RESTIC_REPOSITORY-service-files" restore latest --target /tmp/f    # the files of Gitea, Synapse and Omnigent
unset RESTIC_PASSWORD AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
```

Then load the files as in "Restoring everything onto a rebuilt host", and remove `/tmp/r`, which holds private data and credentials in plain text.
`/tmp/f/var/lib` holds the services' files in plain text too, except the two keys, which are in `service-files-backup/copy.tar.age` there. Bring them to `/root/f` on the new host, decrypt that file as below into the same directory, and go on with step 4 of "Restoring the services' files".
The files of Kanidm and Rauthy in `/tmp/k` and `/tmp/y` are still encrypted. Decrypt each straight onto the host that will run the service, after `mkdir -m 700 /root/k /root/r` there, and go on as in "Restoring Kanidm" and "Restoring Rauthy":

```bash
with-root-key --alone sh -c 'age -d -i "$SOPS_AGE_KEY_FILE" /tmp/k/var/lib/kanidm-backup/copy.tar.age' \
  | ssh <host> sudo tar -x -C /root/k
with-root-key --alone sh -c 'age -d -i "$SOPS_AGE_KEY_FILE" /tmp/y/var/lib/rauthy-main-backup/copy.tar.age' \
  | ssh <host> sudo tar -x -C /root/r
with-root-key --alone sh -c 'age -d -i "$SOPS_AGE_KEY_FILE" /tmp/f/var/lib/service-files-backup/copy.tar.age' \
  | ssh <host> sudo tar -x -C /root/f
```

To run Rauthy on another host than magnetite, that host also needs the encryption key, which takes a fifth touch: `with-root-key --alone sops decrypt $vars/rauthy-main-encryption-1/key/secret`. Bring it there as that host's clan var, never as a file in a checkout. The host has to serve the same name, or no passkey works.

## Restore test

The drill restores all six databases and the roles from the bucket into a scratch PostgreSQL on a Mac and compares them with magnetite's own dump files of the same night.
It also decrypts the newest copies of Kanidm and Rauthy, restores Kanidm's into a scratch database and opens Rauthy's with its key.
At the end it deletes everything again.
The script is `scripts/postgresql-restore-drill/drill.sh`.

### When to run the restore test

Twice a year, in June and in December, and also after:
- a new PostgreSQL major version;
- a new Kanidm release series, once a night's run has uploaded a backup written by it;
- a new encryption key for Rauthy;
- a new root key, once a night's run has made a copy for it;
- a change of the backup tool, or of how the job uses it;
- new keys for the bucket or the repository.

### Running the restore test

It needs a Mac with a root key plugged in, `with-root-key` on the `PATH`, 15 GB of free disk, and SSH to magnetite for the comparison values.
See first how many PIN tries the key has left; `PIN tries remaining` is normally `3/3`:

```bash
ykman piv info
```

Then run the script from a fresh worktree of orbifold's `main`, so that it is not a checkout's edited copy.
Do not run it from the public repository's `main`: the script runs with the root key at hand, and nobody has judged that commit.
Do not leave out the `git fetch`. The script reads the list of release keys from its own worktree, and an edited local branch would bring its own list.
Start in your orbifold checkout. The commands work in bash and in fish:

```bash
git fetch origin main && git worktree add --detach /tmp/restore-drill FETCH_HEAD
/tmp/restore-drill/platform/vanixiets/scripts/postgresql-restore-drill/drill.sh
```

The script takes the encrypted values and the versions of its tools from the newest signed release, the branch `deploy` of the public repository.
It stops before it asks for the key when no release key signed that commit. It prints the time of the signature; stop with Ctrl-C if that is older than you expect.

1. The script reads the comparison values of the last night from magnetite, read-only, unless it has some that are at most 5 days old.
2. When it says `NOW`, type the PIN if asked and touch the key when it blinks. There are five touches, with one more for each older encryption key of Rauthy still in the repository. The first is for the repository password and the second for the bucket key. Then, after a pause in which the copies are fetched, the third is to decrypt Kanidm's copy, the fourth to decrypt Rauthy's and the fifth for Rauthy's encryption key. The PIN is asked once or more often. If no PIN prompt appears within about 15 seconds and the key is not blinking, press Ctrl-C and type nothing.
3. After `You are done` it runs alone. The last line is the result. A run takes about two minutes.

It refuses to start between 02:20 and 02:55 UTC, while the nightly backup runs.
Afterwards remove the worktree with `git worktree remove /tmp/restore-drill`.
The logs, which hold names, counts and checksums but no row and no secret, stay in `~/.local/state/postgresql-restore-drill/runs`.

### Opening a copy with each of the three keys

The script uses only the root key that is plugged in. A copy made for a key nobody holds any more would show itself on the day of the loss, so open one with each key once at every drill, and before the first people register.
One service's copy is enough, because both are encrypted for the same list of keys.
In the dev shell, in bash. The fetch takes no touch, and the file is encrypted:

```bash
service=kanidm     # or rauthy-main
ssh cameron@magnetite.sciexp.internal sudo restic-postgresql dump \
    --path /var/lib/$service-backup/version latest /var/lib/$service-backup/copy.tar.age > /tmp/copy.tar.age
ls modules/home/security/root-key     # one file for each root key, named by its serial
age -d -i modules/home/security/root-key/<serial>.txt /tmp/copy.tar.age | tar -t     # PIN and one touch; once with each root key plugged in
read -rs key     # paste the recovery key's line from the password manager, then press Return
printf '%s\n' "$key" | age -d -i - /tmp/copy.tar.age | tar -t; unset key     # no touch
rm /tmp/copy.tar.age
```

Each time the name of the copy must appear, for Rauthy with `deletions.txt`, and no error. Nothing is written in the clear. In all that is two touches, one on each root key.

### What the restore test proves

`PASSED` means that all of this held for the night compared:
- orbifold, the public repository, a root key, the bucket and nixpkgs were enough to restore;
- magnetite supplied only the values to compare with;
- the snapshot holds all seven files, and `restic check --read-data` read every byte without an error;
- the roles load with one error, `role "postgres" already exists`, and the six databases with none;
- every file's SHA-256, and every table's row count and checksum, equal those of magnetite's dump files of that night;
- Gitea opens its restored database, accepts its schema version and lists as many accounts as the database holds;
- the newest snapshot holding Kanidm has a copy that the root key decrypts, and the Kanidm version named beside it restores it with the line `Restore Success!`. The people, OAuth2 clients, groups and memberships read back from the restored database equal those in the copy. The result line gives that snapshot's time, which can be of an older night than PostgreSQL's;
- the newest snapshot holding Rauthy has a copy that the root key decrypts, with a whole database and its `deletions.txt`. Rauthy's encryption key from the repository opens every signing key and client secret in that copy, and at least one account in it has a passkey. That snapshot's time is in the result line too.

A pass holds for the script at the commit its log names on the line `script:`, and for the release on the line `repository:`. A commit that ends in `-dirty` had changed files, and that pass does not count.

### What the restore test does not prove

- That the services run again, or that the files of Gitea, Synapse and Omnigent come back. The drill does not open their repository.
- That a rebuilt host takes the data. The scratch server runs on macOS, whose text collation differs from the host's.
- That any other night in the repository loads. `restic check` covers all of them, the load only one.
- That Kanidm's copy equals magnetite's database, or that anyone can sign in with it. The drill compares the copy with what Kanidm makes of it, starts no server and prints counts only.
- That Rauthy starts on its copy. The drill reads the file and opens what is encrypted; `vmTests.x86_64-linux.rauthy-backup-restore` starts a server on such a copy, with invented accounts.
- That the bucket has no expiry rule. The backup key may not read the bucket's settings (HTTP 403); look in the Cloudflare dashboard, under the bucket's Settings, Object lifecycle rules.

### After a failure

- `FAILED`: the copy came back but is incomplete or different; the `FAIL` lines name the database and the table, or Kanidm or Rauthy. Keep magnetite's own dump files, and its files in `/var/lib/kanidm/backups` and `/var/lib/rauthy-main/state_machine/backups`, until the cause is known. If only tables with a time column fail, and only on their checksum, suspect the time zone: the drill reads times in UTC, as magnetite's server writes them.
- `NOT COMPLETED`: nothing was shown either way, and the log names the step. A refused bucket key or a wrong repository password would also stop a real restore, so fix it at once.

The script forgets the credentials before it loads anything, keeps the data only on an encrypted disk image, and deletes the image at the end, also after an error or Ctrl-C.
A killed script or a crash skips the clean-up; then run `drill.sh --clean-up`.

## If a backup leaks

What is personal in a readable copy cannot be called back: tell the people whose accounts are in it.
What follows ends what the finder could still do with it.
The databases beside these copies hold secrets of their own services, which this section does not cover.

| What they have | What to renew |
|---|---|
| the bucket key alone | the bucket key. They cannot read the copies, but they can delete them |
| the repository's files or the bucket key, and the repository password | the bucket key and the repository. PostgreSQL's dumps are readable to them; Kanidm's and Rauthy's copies are not, without a root key or the recovery key too |
| the same and a root key or the recovery key, or a plain copy, from `/root/k` or `/root/r` for example | the same as above if they have the password, and the service's part: "If a plain copy of Kanidm leaked" or "Rauthy, after a plain copy leaked" |

### The bucket key and the repository

1. In the Cloudflare dashboard, under R2, Manage R2 API Tokens, revoke the token first and then create a new one as in "Turning the backup on for a host". Then, in a private clone:

   ```bash
   clan vars generate magnetite --generator postgresql-backup-r2 --regenerate
   ```

   Deploy magnetite. Until then the nightly run fails.
2. Start a new repository. This has not been tried. A new password for the old one would not help: every password of a restic repository opens the same key, which encrypts the data and stays the same. In one commit, give the job's `repository` in `modules/nixos/postgresql-backup.nix` another last part, `magnetite-2` for example, from which the repository of the services' files takes its name too, give `scripts/postgresql-restore-drill/drill.sh` the same one, and make a new password:

   ```bash
   clan vars generate magnetite --generator postgresql-backup-restic --regenerate
   ```

   This is the one case in which that generator runs again. The old repository can then be read only with the password from this repository's Git history.
3. Deploy, run `systemctl start restic-backups-postgresql restic-backups-service-files`, and check `restic-postgresql snapshots` and `restic-service-files snapshots`. Delete the two old prefixes in the bucket once the new repositories hold seven nights.

### Rauthy, after a plain copy leaked

Steps 1 and 4 were tried on a throwaway server with Rauthy 0.38.5, the others are from its source and its pages.

Without the encryption key there is one thing to do, and only while the copy is less than three days old.
A one-time link that was not used yet lets whoever opens it register a passkey of their own for that account. The first link of an account is valid for three days, a later one for 30 minutes.

1. End the unused links, as root on magnetite. Rauthy has no button for it, and like `rauthy-main forbid-passwords` this has to remove the caches too:

   ```bash
   sqlite=$(nix build --no-link --print-out-paths nixpkgs#sqlite.bin)/bin/sqlite3
   state=/var/lib/rauthy-main
   systemctl stop rauthy-main
   runuser -u rauthy-main -- "$sqlite" $state/state_machine/db/hiqlite.db 'DELETE FROM magic_links WHERE used = 0'
   rm -rf $state/logs_cache $state/state_machine_cache
   systemctl start rauthy-main
   ```

   Then look in the account's page under Users for a passkey nobody knows. A person whose link was ended asks for a new one on the sign-in page, and `rauthy-main link` prints it.

If they may also have the encryption key, they can sign tokens as the server and read the apps' secrets. Go on, in this order:

2. Give the server a new encryption key: `encryptionKey = "2"` and `olderEncryptionKeys = [ "1" ]` in `modules/machines/nixos/magnetite/rauthy.nix`, `encryptionKeys = [ "2" "1" ]` for its entries in the rotation registry there, then generate it and deploy. The old one stays for the copies made under it.

   ```bash
   clan vars generate magnetite --generator rauthy-main-encryption-2
   ```

3. As an administrator, on `/auth/v1/admin/config/encryption`, move the stored secrets to key `k2`.
4. Replace the signing keys. The button for it on `/auth/v1/admin/config/jwks` is not enough, because Rauthy goes on accepting the former keys until they are 90 days old. Run the block of step 1 again with `'DELETE FROM jwks'`; Rauthy makes new ones at its start.
5. Make a new secret for each app under `confidentialClients` in `modules/machines/nixos/magnetite/rauthy.nix`.

   Then deploy the host of Rauthy and the app, and restart the app, which may remember the former signing keys:

   ```bash
   clan vars generate magnetite --generator rauthy-main-client-<id> --regenerate
   ```

   The secret of an upstream provider is renewed at the provider and entered under Providers.
6. Press "Invalidate All Sessions" under Sessions. Do it last, so that no session outlives the former keys.

What need not be renewed, and why:
- **Passkeys**: the copy has only their public halves. The private halves never leave the person's device.
- **Sessions and refresh tokens, without the encryption key**: the copy names sessions, but the browser's cookie for one is encrypted with that key, and a refresh token counts only with a signature.
- **The secret `rauthy-main-cluster`**: it is not in the copy.

A restore of a copy from before these steps brings the former signing keys, client secrets and links back. Do steps 1 to 6 again after it.

## Never regenerate postgresql-backup-restic

The repository is encrypted under the password in clan var `postgresql-backup-restic/password`, generated once.
Never run `clan vars generate --regenerate` on that generator, and never let a deploy generate it outside the repository. A new password cannot read the existing repository, so every snapshot taken under the old one becomes unreadable. The one exception is a new repository after the password got into wrong hands, above.

If the password is ever lost:
- initialise a new repository under a new prefix in the same bucket;
- keep the old prefix until the new one holds seven nights.

Rotating the R2 key is safe: mint a new token, run `clan vars generate magnetite --generator postgresql-backup-r2 --regenerate`, deploy, and revoke the old token.

## Turning the backup on for a host

The module is off by default (`vanixiets.postgresqlBackup.enable`). Its generators must not exist until their vars are in the repository. `clan machines update` runs every missing generator before it deploys, so an unattended deploy would fail on the hidden prompts or generate the restic password where nobody keeps it. A host waiting for its vars is listed in `flake.lib.postgresqlBackup.awaitingSecrets`, and the machine check accepts it with the backup off.

Before the enable change lands:
1. Create the dump dataset on the host, so its mount does not fail at deploy:

   ```bash
   zfs create -o mountpoint=/var/backup/postgresql-nightly -o com.sun:auto-snapshot=false -o quota=16G zroot/root/postgresql-dumps
   chown postgres: /var/backup/postgresql-nightly && chmod 0700 /var/backup/postgresql-nightly
   ```

2. Apply the bucket: `just terraform plan -target=cloudflare_r2_bucket.sciexp-postgresql-backup`, check it adds exactly one resource, `just terraform apply`, and land the commit that it leaves with the encrypted state.
3. In the Cloudflare dashboard, under R2, Manage R2 API Tokens, create an Account API token:
   - permission: Object Read & Write;
   - scope: the bucket `sciexp-postgresql-backup` only.

The enable change makes four edits together; leaving out any one fails the host's machine check:
1. `vanixiets.postgresqlBackup.enable = true;` in the host's configuration.
2. The host removed from `flake.lib.postgresqlBackup.awaitingSecrets`.
3. The host's `notifiedUnits` in `modules/lib/observability-hosts.nix` gain, sorted with the rest:
   - `restic-backups-postgresql`;
   - `postgresql-dump-globals`;
   - `postgresqlBackup-<db>` for each backed-up database;
   - on magnetite, `zfs-assert-root-postgresql-dumps-noautosnap` and `zfs-set-root-postgresql-dumps-quota`;
   - on a host with Gitea, Synapse or Omnigent, `restic-backups-service-files`;
   - on a host with a Kanidm server, `kanidm-backup-check`, and for each Rauthy server `rauthy-<name>-backup-check`.
4. The generated vars under `vars/per-machine/<host>/postgresql-backup-r2/` and `vars/per-machine/<host>/postgresql-backup-restic/`.

Generate the vars in a private clone of the enable change, not in a working copy that agents or deploys share:

```bash
clan vars generate <host> --generator postgresql-backup-r2
clan vars generate <host> --generator postgresql-backup-restic
clan vars get <host> postgresql-backup-restic/password | wc -c
```

The first command asks for two hidden values, `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`, the token's access key ID and secret access key. Enter them only at those prompts. The second asks nothing. The last prints `44` without printing the password.

**What the deploy begins.** From the first night on, every database and every account of Kanidm and Rauthy is copied off the host, and an account deleted later stays in the weekly and monthly copies for up to about six months. Nothing removes one person from a copy already made. Tell the people whose accounts they are.

After the enable change deploys:
- start `restic-backups-postgresql.service` once by hand and watch its journal;
- check that `restic-postgresql snapshots` lists the dumps and `globals.sql`;
- check that the series for the host appears in the `fleet` database.

## Testing a change to the module

Rerun the restore tests and the mutant after every change to `modules/nixos/postgresql-backup.nix`, `kanidm-backup-restore` also after a new Kanidm release series and `rauthy-backup-restore` also after a new Rauthy version.
All are systemd-nspawn container tests, which need a builder with `uid-range`; on Pyrite, against a source already there (a checkout, or the store path `nix flake archive --to ssh-ng://pyrite.sciexp.internal` prints), keep the build on Pyrite with `--builders ''`:

```bash
ssh pyrite.sciexp.internal nix-build-locked nix build --builders "''" --no-link '<source>#vmTests.x86_64-linux.postgresql-backup-restore'
ssh pyrite.sciexp.internal nix-build-locked nix build --builders "''" --no-link '<source>#vmTests.x86_64-linux.postgresql-backup-restore-prepare-starts-no-dumps'
ssh pyrite.sciexp.internal nix-build-locked nix build --builders "''" --no-link '<source>#vmTests.x86_64-linux.kanidm-backup-restore'
ssh pyrite.sciexp.internal nix-build-locked nix build --builders "''" --no-link '<source>#vmTests.x86_64-linux.rauthy-backup-restore'
```

After a change to `modules/nixos/service-files-backup.nix`, run `service-files-backup-restore`, a QEMU test that needs `kvm` and so Pyrite:

```bash
ssh pyrite.sciexp.internal nix-build-locked nix build --builders "''" --no-link '<source>#vmTests.x86_64-linux.service-files-backup-restore'
```

A further service that keeps files beside its database is one entry in `filesOf` in that module, with its directories and, apart from them, its keys.
A further service that writes its own copy is one entry in `ownCopiesOf` in that module, its check in the host's `notifiedUnits`, and a restore test.

`vmTests.x86_64-linux.postgresql-backup-restore` drops two databases and a role and restores them from the job's own snapshot.
`vmTests.x86_64-linux.postgresql-backup-restore-prepare-starts-no-dumps` runs the same script on a job whose prepare step starts no dumps.
It passes only when the first failure is the sentinel check in the subtest comparing the restored data with the recorded data: the sentinel row was written after the older dump, so the restored database lacks it.
Its log prints the exception it accepted.

`vmTests.x86_64-linux.kanidm-backup-restore` restores invented accounts from the job's own snapshot and queries a server started on the result.
It also plants a missing, a stale, a cut-short and a foreign backup and two ways for the encryption to fail.
It requires of each that the run fails, that PostgreSQL's copy is uploaded, and that the restore lacks the line `Restore Success!`.

`vmTests.x86_64-linux.rauthy-backup-restore` backs up two Rauthy servers on one host and restores one from the job's own snapshot onto an emptied directory. With a planted fault in one server's copy or list, everything else is uploaded, and the run fails and names that server.

In both, a name from the accounts must be nowhere in the snapshot's files, and must be found once the copy is decrypted with the test's own keys.
