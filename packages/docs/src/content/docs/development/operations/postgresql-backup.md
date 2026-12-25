---
title: PostgreSQL backups
description: "How magnetite's PostgreSQL databases and Rauthy's accounts reach R2 every night, what PostgresqlBackupStale means and what to do about it, how to restore one database, all of them or Rauthy, the off-host drill, and the checklist for turning the backup on."
---

This runbook covers the nightly off-host backup of a host's PostgreSQL databases and its Rauthy servers, `flake.modules.nixos.postgresql-backup` in `modules/nixos/postgresql-backup.nix` (openspec change `back-up-postgresql-off-host`).
Today magnetite is the only host running PostgreSQL, and the only one running Rauthy, whose one server there is `rauthy-main`.

## What is and is not backed up

Backed up, every night:
- every database in `services.postgresql.ensureDatabases` except those of parked services (`vanixiets.postgresqlCollation.parkedDatabases`). On magnetite these are gitea, gitea-mq, matrix-synapse, niks3, nixbot and omnigent;
- the roles and their password hashes, as `globals.sql`;
- `rauthy-main`'s newest nightly copy: its people with their passkeys, its apps, its settings and its signing keys, and `deletions.txt`, the accounts deleted so far by number. Both go into one file, `/var/lib/rauthy-main-backup/copy.tar.age`, encrypted with age. Beside it stands a one-line file in plain text with the Rauthy version and the copy's name.

Not backed up:
- gitea's repositories and LFS objects;
- synapse's media store and signing key;
- niks3's NARs, which are already in R2;
- the services' clan vars, which are already in the repository, Rauthy's encryption key among them;
- a parked service's database while it stays parked.

Losing magnetite therefore still loses every gitea repository that is not mirrored elsewhere.
The recovery point is up to 24 h for PostgreSQL: there is no WAL archiving.
For Rauthy it is up to 25 h: its copy is written at 02:00 UTC and is the newest until the next night's run ends.

### Who can read the copies

restic encrypts everything on magnetite before it leaves.
Reading the bucket's files takes the repository password and access to the bucket.
The password's readers are the custodian keys, which are the two root keys and the recovery key, and magnetite itself. They can read PostgreSQL's dumps.

Rauthy's copy is encrypted once more before restic takes it, with age, for the two root keys and the recovery key alone.
Whoever is root on magnetite can read Rauthy's own database and the copies of the last three days on its disk, but not the ones in the bucket.
The keys are read from `sops/users/root/key.json` and `sops/users/recovery/key.json`; the host's machine check fails when one of them is missing or any other key is added.

**Without one of these three keys nobody can restore Rauthy from the bucket.**
A copy opens only with a key it was made for. After a root key is replaced, keep the former one until the last copy made for it has expired, about six months after the deploy that brought the new key.

This guards the bucket and the repository's password, not the machine: magnetite's disk holds the last three days in the clear.
Each night's file is stored whole, because an encrypted file shares nothing with the one before; at about a megabyte that is nothing.
No unencrypted copy of Rauthy was ever uploaded: no revision of `modules/nixos/postgresql-backup.nix` on `main` named one before the encryption was there.

Rauthy's copy holds names, e-mail addresses and the public halves of passkeys, people's roles and groups, their address, telephone number and date of birth where they entered them, from which IP addresses and browsers they signed in and when, the apps and their addresses, and the one-time links not used yet. Its signing keys and client secrets are encrypted with the key in clan var `rauthy-main-encryption-1`, which the custodian keys and magnetite can open. There is no password in it, because this server accepts none.

**A deleted account stays in the copies.** Weekly and monthly copies keep it for up to about six months, and nothing removes one person from a copy already made. After that no snapshot shows the copy, but its encrypted bytes can lie in the bucket somewhat longer: restic's clean-up leaves a file that is still partly in use alone while at most 5% of the repository is unused. Rauthy's own copies on magnetite's disk go after three days.
Restoring an old copy brings a deleted account or credential back. After a restore `rauthy-main deletions` names the accounts that are back.

## The nightly flow

At 02:30 UTC (with up to 15 min of random delay, and at the next boot if a night was missed) the timer starts `restic-backups-postgresql.service`:

1. Its prepare step starts, one at a time, `postgresqlBackup-<db>.service` for every database and then `postgresql-dump-globals.service`. Each writes an uncompressed `pg_dump -C` file, `<db>.sql`, or `globals.sql`, to `/var/backup/postgresql-nightly`, keeping the previous night's `<db>.sql` as `<db>.prev.sql`. If any dump fails, the job fails before uploading anything, so restic never uploads an old dump as tonight's. The step then starts `rauthy-main-backup-check.service`. It accepts Rauthy's newest copy only if it is at most 24 h old, complete and not from a newer version than the host's, then encrypts it together with `deletions.txt` through a pipe, without writing a second plain copy, and writes its version and name to `/var/lib/rauthy-main-backup/version`. It also fails when `deletions.txt` beside the copy is missing or more than 24 h old, but the accounts are uploaded then too: one copied without the list can be deleted again after a restore, one never copied is lost.
2. `restic unlock` removes the repository's stale locks: one more than 30 minutes old, which a running restic refreshes every 5 minutes, or one taken on this host by a process that is gone (restic 0.20.0, `internal/repository/lock_file.go`). A run interrupted in its prune or check leaves an exclusive lock, and restic refuses a backup while any exclusive lock is in the repository, so this step comes before the backup. It also removes the lock of a restic that is still running when that lock has not been refreshed for 30 minutes: a restic suspended, or cut off from the repository, that long, one on another host whose clock is more than 30 minutes behind this one, or this host's clock stepped more than 30 minutes forward. The job is its repository path's only locking writer, so a locking restic run by hand at 02:30 under one of those conditions is the one that could lose its lock.
3. `restic backup` uploads exactly those files, and Rauthy's encrypted file with its version file if the check accepted the copy, to the repository `s3:https://1ece4a9a8f092f8cbdd679d22b9ecb1f.r2.cloudflarestorage.com/sciexp-postgresql-backup/<host>`.
4. `restic forget --prune` keeps 7 daily, 4 weekly and 6 monthly snapshots. Restic owns every deletion in the bucket: never add an age-based lifecycle rule to `sciexp-postgresql-backup`, because deleting packs behind restic's back corrupts the repository.
5. `restic check --read-data-subset=10%` reads back a random tenth of the repository, so the whole repository is verified every few weeks.
6. The job records the time for each part whose complete copy it has now uploaded, `postgresql` and `rauthy-main`, one file each in `/var/lib/postgresql-backup-metrics`, and writes them as `vanixiets_postgresql_backup_last_success_timestamp_seconds{part="…"}` to `postgresql-backup.prom` in node_exporter's textfile directory, `/run/node-exporter-textfile`.
7. If Rauthy's copy was refused or its list is missing or old, the job fails here, with everything else uploaded, pruned and checked, and its journal says which it was.

A failed dump unit, a failed check or a failed job posts a failure notice naming the unit.
The names say what failed:

| Notices | PostgreSQL's copy | Rauthy's copy |
|---|---|---|
| `rauthy-main-backup-check` and `restic-backups-postgresql` | uploaded | not uploaded, or uploaded without a fresh list: the check's journal says which |
| `postgresqlBackup-<db>` or `postgresql-dump-globals`, and `restic-backups-postgresql` | not uploaded | not uploaded |
| `restic-backups-postgresql` alone | read its journal | read its journal |

Rauthy writes its copy itself at 02:00 UTC, names it only once it is complete, and does not catch up a night on which it was down. `rauthy-main-deletions.service` writes `deletions.txt` at 02:15 UTC, every night, also when nothing was deleted.

`/var/backup/postgresql-nightly` is its own dataset, `zroot/root/postgresql-dumps`, with auto-snapshot off and a 16G quota.

### Why the timestamp is copied every 60 s

`postgresql-backup-metric.service` runs at boot and then every 60 s from its timer:
- when a part has no recorded time under `/var/lib`, it records the current one;
- then it writes all parts' times into the textfile directory again.

The record lives under `/var/lib` so the last success survives a reboot; the textfile directory is under `/run`, so its copy is lost at every boot and must be restored. The copy is also refreshed every minute, not only after each night's run, because `HostProbeStale` fires on any textfile older than 300 s on a host with a textfile writer. A file written once a night would keep that alert firing all day.

The first recorded time covers a part that is never copied: it is the time the part was first activated, so `PostgresqlBackupStale` reports it 36 h later.

## PostgresqlBackupStale

The alert fires when `time() - vanixiets_postgresql_backup_last_success_timestamp_seconds > 129600` (36 h) has held for 10 min. The night's run either did not happen or never fully succeeded. A run that fails also posts its own unit notice. This alert also covers a timer that never fires.

The alert names the part in its line `part=`, and the other parts of the host without such an alert have a newer copy:
- `part=rauthy-main` alone: PostgreSQL's copies are in the bucket, and only Rauthy has no new complete one;
- `part=postgresql`, with or without the other: for 36 h no run has reached its end, so none is current.

On the host, as root:

```bash
systemctl list-timers restic-backups-postgresql
systemctl status restic-backups-postgresql 'postgresqlBackup-*' postgresql-dump-globals '*-backup-check'
journalctl -u restic-backups-postgresql -u '*-backup-check' --since -2d
for part in postgresql rauthy-main; do echo "$part: $(date -d @"$(cat /var/lib/postgresql-backup-metrics/$part)")"; done
```

Then fix the cause and start a run by hand:

```bash
systemctl start restic-backups-postgresql
```

Common causes:
- a dump failed: read its unit's journal;
- Rauthy's copy was refused: `rauthy-main-backup-check`'s journal gives the reason. If its list is old or missing, `systemctl start rauthy-main-deletions` writes it. If the copy is, `journalctl -u rauthy-main --since -2d | grep -i backup` shows what Rauthy did, and an administrator can have a new one made on the page `/auth/v1/admin/config/backups`;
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
```

The newest snapshot need not hold a copy of Rauthy.
The newest one that does is the last of those holding the version file:

```bash
restic-postgresql snapshots --path /var/lib/rauthy-main-backup/version
```

Each day keeps its last snapshot only, so a run without Rauthy replaces an earlier one of the same day that had it.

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

1. Deploy the host. Then stop the backup, `systemctl stop restic-backups-postgresql.timer`, until everything is restored: a run would upload the new, empty services as tonight's copy, and `latest` would then find those. Stop every service using PostgreSQL. Leave `postgresql.service` running.
2. Fetch all files: `restic-postgresql restore latest --target /tmp/r`.
3. Load the roles first. `globals.sql` recreates `postgres` and the service roles, which already exist, so expect one `already exists` error per such role; its `ALTER ROLE` lines still set the passwords:

   ```bash
   cat /tmp/r/var/backup/postgresql-nightly/globals.sql | sudo -u postgres psql -X -d postgres
   ```

4. For each database: `sudo -u postgres dropdb '<db>'`, then load its dump as in "Restoring one database in place".
5. Reindex where `PostgresqlCollationDrift` names a database, start the services, and remove `/tmp/r`.

Restore Rauthy as in the next section, then start the timer again with `systemctl start restic-backups-postgresql.timer`.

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

   Otherwise take the newest one from the bucket. Magnetite fetches it, your Mac decrypts it with the root key, and magnetite receives it; no plain file is written on the Mac. On magnetite, as root:

   ```bash
   mkdir -m 700 /root/r
   ```

   On the Mac with the root key plugged in, in this repository's dev shell, which has `age`; type the PIN when asked and touch the key when it blinks:

   ```bash
   ssh cameron@magnetite.vanixiets.internal sudo restic-postgresql dump \
       --path /var/lib/rauthy-main-backup/version latest /var/lib/rauthy-main-backup/copy.tar.age \
     | with-root-key --alone sh -c 'age -d -i "$SOPS_AGE_KEY_FILE"' \
     | ssh cameron@magnetite.vanixiets.internal sudo tar -x -C /root/r
   ```

   For an older night, or when a rebuilt host has already uploaded its own empty server, replace `--path /var/lib/rauthy-main-backup/version latest` by an ID from "Listing snapshots".

   Go on only if no command printed an error. Keep the files' names: the copy's name says when it was made, and the first line of `deletions.txt` when the list was written. Step 2 compares the two.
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

## Restoring without magnetite

A checkout, a root key (a YubiKey with its PIN) and the bucket are enough to read the backups on a workstation.
Each of the two values takes one touch of the key, and Rauthy's copy a third. Nothing on screen asks for a touch: the key blinks.

```bash
cd vanixiets   # a checkout of main
vars=vars/per-machine/magnetite
export RESTIC_PASSWORD="$(with-root-key --alone sops decrypt $vars/postgresql-backup-restic/password/secret)"
set -a; source <(with-root-key --alone sops decrypt $vars/postgresql-backup-r2/env/secret); set +a
export RESTIC_REPOSITORY=s3:https://1ece4a9a8f092f8cbdd679d22b9ecb1f.r2.cloudflarestorage.com/sciexp-postgresql-backup/magnetite
restic() { nix run nixpkgs#restic -- -o s3.bucket-lookup=path -o s3.region=auto "$@"; }
restic snapshots
restic restore latest --target /tmp/r                                          # the newest, for PostgreSQL
restic restore latest --path /var/lib/rauthy-main-backup/version --target /tmp/y    # the newest holding Rauthy
unset RESTIC_PASSWORD AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
```

Then load the files as in "Restoring everything onto a rebuilt host" and "Restoring Rauthy", and remove `/tmp/r`, which holds private data and credentials in plain text, and `/tmp/y`.
Rauthy's file in `/tmp/y` is still encrypted. Decrypt it straight onto the host that will run Rauthy, after `mkdir -m 700 /root/r` there:

```bash
with-root-key --alone sh -c 'age -d -i "$SOPS_AGE_KEY_FILE" /tmp/y/var/lib/rauthy-main-backup/copy.tar.age' \
  | ssh <host> sudo tar -x -C /root/r
```

To run Rauthy on another host than magnetite, that host also needs the encryption key, which takes a fourth touch: `with-root-key --alone sops decrypt $vars/rauthy-main-encryption-1/key/secret`. Bring it there as that host's clan var, never as a file in a checkout. The host has to serve the same name, or no passkey works.

## The off-host drill

The drill restores all six databases and the roles from the bucket into a scratch PostgreSQL on a Mac, compares them with magnetite's own dump files of the same night, decrypts the newest Rauthy copy, opens it with its key, and deletes everything again.
The script is `scripts/postgresql-restore-drill/drill.sh`.

### When to run it

Twice a year, in June and in December, and also after:
- a new PostgreSQL major version;
- a new encryption key for Rauthy;
- a new root key, once a night's run has made a copy for it;
- a change of the backup tool, or of how the job uses it;
- new keys for the bucket or the repository.

### Running it

It needs a Mac with a root key plugged in, `with-root-key` on the `PATH`, 15 GB of free disk, and SSH to magnetite for the comparison values.
See first how many PIN tries the key has left; `PIN tries remaining` is normally `3/3`:

```bash
ykman piv info
```

Then run the script from a fresh clone, so that it is the version on `main` and not a checkout's edited copy.
The command works in bash and in fish:

```bash
git clone --depth 1 https://github.com/cameronraysmith/vanixiets /tmp/restore-drill && /tmp/restore-drill/scripts/postgresql-restore-drill/drill.sh
```

1. The script reads the comparison values of the last night from magnetite, read-only, unless it has some that are at most 5 days old.
2. When it says `NOW`, type the PIN if asked and touch the key when it blinks. There are four touches: the first for the repository password, the second for the bucket key, then after a pause, in which the copy is fetched, the third to decrypt Rauthy's copy and the fourth for Rauthy's encryption key, with one more for each older encryption key still in the repository; the PIN is asked once or more often. If no PIN prompt appears within about 15 seconds and the key is not blinking, press Ctrl-C and type nothing.
3. After `You are done` it runs alone. The last line is the result. A run takes about two minutes.

It refuses to start between 02:20 and 02:55 UTC, while the nightly backup runs.
Afterwards remove the clone with `rm -rf /tmp/restore-drill`.
The logs, which hold names, counts and checksums but no row and no secret, stay in `~/.local/state/postgresql-restore-drill/runs`.

### Opening a copy with each of the three keys

The script uses only the root key that is plugged in. A copy made for a key nobody holds any more would show itself on the day of the loss, so open one with each key once at every drill, and before the first people register.
In the dev shell, in bash. The fetch takes no touch, and the file is encrypted:

```bash
ssh cameron@magnetite.vanixiets.internal sudo restic-postgresql dump \
    --path /var/lib/rauthy-main-backup/version latest /var/lib/rauthy-main-backup/copy.tar.age > /tmp/copy.tar.age
ls modules/home/security/root-key     # one file for each root key, named by its serial
age -d -i modules/home/security/root-key/<serial>.txt /tmp/copy.tar.age | tar -t     # PIN and one touch; once with each root key plugged in
read -rs key     # paste the recovery key's line from the password manager, then press Return
printf '%s\n' "$key" | age -d -i - /tmp/copy.tar.age | tar -t; unset key     # no touch
rm /tmp/copy.tar.age
```

Each time the names of the copy and of `deletions.txt` must appear, and no error. Nothing is written in the clear. In all that is two touches, one on each root key.

### What it proves

`PASSED` means that all of this held for the night compared:
- the public repository, a root key, the bucket and nixpkgs were enough to restore; magnetite supplied only the values to compare with;
- the snapshot holds all seven files, and `restic check --read-data` read every byte without an error;
- the roles load with one error, `role "postgres" already exists`, and the six databases with none;
- every file's SHA-256, and every table's row count and checksum, equal those of magnetite's dump files of that night;
- Gitea opens its restored database, accepts its schema version and lists as many accounts as the database holds;
- the newest snapshot holding Rauthy has a copy that the root key decrypts, with a whole database with its `deletions.txt`, Rauthy's encryption key from the repository opens every signing key and client secret in it, and at least one account has a passkey. That snapshot's time is in the result line too.

A pass holds for the script at the commit its log names on the line `repository:`, which is the script that ran when it was started from a fresh clone as above.

### What it does not prove

- That the services run again. What "What is and is not backed up" lists as not backed up is still missing.
- That a rebuilt host takes the data. The scratch server runs on macOS, whose text collation differs from the host's.
- That any other night in the repository loads. `restic check` covers all of them, the load only one.
- That Rauthy starts on its copy. The drill reads the file and opens what is encrypted; `vmTests.x86_64-linux.rauthy-backup-restore` starts a server on such a copy, with invented accounts.
- That the bucket has no expiry rule. The backup key may not read the bucket's settings (HTTP 403); look in the Cloudflare dashboard, under the bucket's Settings, Object lifecycle rules.

### After a failure

- `FAILED`: the copy came back but is incomplete or different; the `FAIL` lines name the database and the table, or Rauthy. Keep magnetite's own dump files, and its files in `/var/lib/rauthy-main/state_machine/backups`, until the cause is known. If only tables with a time column fail, and only on their checksum, suspect the time zone: the drill reads times in UTC, as magnetite's server writes them.
- `NOT COMPLETED`: nothing was shown either way, and the log names the step. A refused bucket key or a wrong repository password would also stop a real restore, so fix it at once.

The script forgets the credentials before it loads anything, keeps the data only on an encrypted disk image, and deletes the image at the end, also after an error or Ctrl-C.
A killed script or a crash skips the clean-up; then run `drill.sh --clean-up`.

## If a copy gets into wrong hands

What is personal in a readable copy cannot be called back: tell the people whose accounts are in it.
What follows ends what the finder could still do with it.
The databases beside these copies hold secrets of their own services, which this section does not cover.

| What they have | What to renew |
|---|---|
| the bucket key alone | the bucket key. They cannot read the copies, but they can delete them |
| the repository's files or the bucket key, and the repository password | the bucket key and the repository. PostgreSQL's dumps are readable to them; Rauthy's copy is not, without a root key or the recovery key too |
| the same and a root key or the recovery key, or a plain copy, from `/root/r` for example | the same as above if they have the password, and Rauthy's part below |

### The bucket key and the repository

1. In the Cloudflare dashboard, under R2, Manage R2 API Tokens, revoke the token first and then create a new one as in "Turning the backup on for a host". Then, in a private clone:

   ```bash
   clan vars generate magnetite --generator postgresql-backup-r2 --regenerate
   ```

   Deploy magnetite. Until then the nightly run fails.
2. Start a new repository. This has not been tried. A new password for the old one would not help: every password of a restic repository opens the same key, which encrypts the data and stays the same. In one commit, give the job's `repository` in `modules/nixos/postgresql-backup.nix` another last part, `magnetite-2` for example, give `scripts/postgresql-restore-drill/drill.sh` the same one, and make a new password:

   ```bash
   clan vars generate magnetite --generator postgresql-backup-restic --regenerate
   ```

   This is the one case in which that generator runs again. The old repository can then be read only with the password from this repository's Git history.
3. Deploy, run `systemctl start restic-backups-postgresql`, and check `restic-postgresql snapshots`. Delete the old prefix in the bucket once the new repository holds seven nights.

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
5. For each app, which `rauthy-main` has none of today, make a new secret, deploy the host of Rauthy and the app, and restart the app, which may remember the former signing keys:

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

2. Apply the bucket: `just terraform plan -target=cloudflare_r2_bucket.sciexp-postgresql-backup`, check it adds exactly one resource, `just terraform apply`, and commit the encrypted state.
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
   - for each Rauthy server `rauthy-<name>-backup-check`.
4. The generated vars under `vars/per-machine/<host>/postgresql-backup-r2/` and `vars/per-machine/<host>/postgresql-backup-restic/`.

Generate the vars in a private clone of the enable change, not in a working copy that agents or deploys share:

```bash
clan vars generate <host> --generator postgresql-backup-r2
clan vars generate <host> --generator postgresql-backup-restic
clan vars get <host> postgresql-backup-restic/password | wc -c
```

The first command asks for two hidden values, `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`, the token's access key ID and secret access key. Enter them only at those prompts. The second asks nothing. The last prints `44` without printing the password.

**What the deploy begins.** From the first night on, every database and every Rauthy account is copied off the host, and an account deleted later stays in the weekly and monthly copies for up to about six months. Nothing removes one person from a copy already made. Tell the people whose accounts they are.

After the enable change deploys:
- start `restic-backups-postgresql.service` once by hand and watch its journal;
- check that `restic-postgresql snapshots` lists the dumps and `globals.sql`;
- check that the series for the host appears in the `fleet` database.

## Changing the module

Rerun the restore tests and the mutant after every change to `modules/nixos/postgresql-backup.nix`, and `rauthy-backup-restore` also after a new Rauthy version.
All are systemd-nspawn container tests, which need a builder with `uid-range`; on Pyrite, against a source already there (a checkout, or the store path `nix flake archive --to ssh-ng://pyrite.vanixiets.internal` prints), keep the build on Pyrite with `--builders ''`:

```bash
ssh pyrite.vanixiets.internal nix-build-locked nix build --builders "''" --no-link '<source>#vmTests.x86_64-linux.postgresql-backup-restore'
ssh pyrite.vanixiets.internal nix-build-locked nix build --builders "''" --no-link '<source>#vmTests.x86_64-linux.postgresql-backup-restore-prepare-starts-no-dumps'
ssh pyrite.vanixiets.internal nix-build-locked nix build --builders "''" --no-link '<source>#vmTests.x86_64-linux.rauthy-backup-restore'
```

A further service that writes its own copy is one entry in `ownCopiesOf` in that module, its check in the host's `notifiedUnits`, and a restore test.

`vmTests.x86_64-linux.postgresql-backup-restore` drops two databases and a role and restores them from the job's own snapshot.
`vmTests.x86_64-linux.postgresql-backup-restore-prepare-starts-no-dumps` runs the same script on a job whose prepare step starts no dumps.
It passes only when the first failure is the sentinel check in the subtest comparing the restored data with the recorded data: the sentinel row was written after the older dump, so the restored database lacks it.
Its log prints the exception it accepted.

`vmTests.x86_64-linux.rauthy-backup-restore` backs up two Rauthy servers on one host and restores one from the job's own snapshot onto an emptied directory. A name from its accounts must be nowhere in the snapshot's files, and must be found once the copy is decrypted with the test's own key. With a planted fault in one server's copy or list, everything else is uploaded, and the run fails and names that server.
