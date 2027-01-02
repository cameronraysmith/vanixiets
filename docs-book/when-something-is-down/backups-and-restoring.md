# Backups and restoring

Every night the data of our services is copied from magnetite into a bucket at Cloudflare, encrypted.
This page says what is copied, what to do when a copy is late, how to restore each part, and what to renew if a copy gets into the wrong hands.

**Before you restore anything**, [secure the good copy](first-steps.md#first-secure-the-good-copy), and read there whether [a part is enough](first-steps.md#only-a-part-is-missing).
A restore puts the copy in the place of what is there, and what was written since is lost.

| You want to restore | Go to |
|---|---|
| one PostgreSQL database | [Restoring one database in place](#restoring-one-database-in-place) |
| some rows of it | [Restoring under a scratch name](#restoring-under-a-scratch-name) |
| files of Gitea, Matrix or Omnigent | [Restoring the services' files](#restoring-the-services-files) |
| accounts | [Restoring Kanidm](#restoring-kanidm), [Restoring Rauthy](#restoring-rauthy) |
| ironstar or totum | [Restoring ironstar](#restoring-ironstar), [Restoring totum](#restoring-totum) |
| all of it | [Restoring everything onto a rebuilt host](#restoring-everything-onto-a-rebuilt-host) |
| data, while magnetite is gone | [Restoring without magnetite](#restoring-without-magnetite) |

## What is backed up

| What | When (UTC) | Snapshots to read it from |
|---|---|---|
| the PostgreSQL databases of Gitea, the merge queue, Matrix, the binary cache, nixbot and Omnigent, and the database roles | 02:30 | `restic-postgresql` |
| Kanidm: people, groups, apps and their credentials | copied at 02:00, uploaded at 02:30 | `restic-postgresql` |
| Rauthy: people with their passkeys, apps, settings, signing keys, and the list of deleted accounts | the same | `restic-postgresql` |
| the production instances of ironstar and totum, with the tables and files beside their databases | uploaded at 02:30 | `restic-postgresql` |
| the files of Gitea (repositories, LFS, attachments), Matrix (media) and Omnigent, and two keys that Gitea and Matrix need | 05:00 | `restic-service-files` |

The bucket holds the last copy of each of 7 days, 4 weeks and 6 months.
So up to about a day of work is missing after a restore.
The files are copied some hours after the databases, so after a restore of both a repository or a picture from the time in between can be there and not be listed, or the other way round.

### Who can read the copies

- **The databases and files** open with the password of the backup, which the two root keys, the recovery key and magnetite can open.
- **Kanidm, Rauthy, ironstar, totum and the two keys** are encrypted once more, and that layer opens only with a root key or the recovery key. Without one of these three keys nobody can restore them from the bucket.

After a root key is replaced, keep the former one for about six months, until the last copy made for it is gone.
A deleted account also stays in the older copies for up to about six months.

## When PostgresqlBackupStale fires

For more than 36 hours no complete copy of the part that the post names as `part=` has reached the bucket.

| `part=` | What is late |
|---|---|
| `postgresql`, alone or with others | the whole job `restic-backups-postgresql` |
| `kanidm`, `rauthy-main`, or an instance of ironstar or totum | only that service; its copy was refused |
| `service-files` | the job `restic-backups-service-files` |

On magnetite, as root, see what failed:

```bash
systemctl status restic-backups-postgresql restic-backups-service-files 'postgresqlBackup-*' postgresql-dump-globals '*-backup-check'
journalctl -u restic-backups-postgresql -u restic-backups-service-files -u '*-backup-check' --since -2d
```

| Cause in the journal | Do |
|---|---|
| a database could not be written out | read the journal of `postgresqlBackup-<db>` |
| Kanidm's copy was refused | `journalctl -u kanidm --since -2d \| grep -i backup`. Kanidm writes the next copy at 02:00 UTC, and only then can a run succeed. |
| Rauthy's list of deleted accounts is old or missing | `systemctl start rauthy-main-deletions` |
| Rauthy's copy was refused | An administrator makes a new one on Rauthy's page `/auth/v1/admin/config/backups`. |
| a file of a service is missing | If the service keeps it elsewhere now, correct `filesOf` in `modules/nixos/service-files-backup.nix`. |
| `dataset is busy` | `zfs holds zroot/root/nixos@service-files` shows what still uses the former snapshot. |
| Cloudflare refused the key | The key was revoked or changed there: [make a new one](#the-bucket-key-and-the-repository). |
| the backup is locked | `restic-postgresql --no-lock list locks`. Once the program that holds the lock has stopped: `restic-postgresql unlock`. |
| no space left | `zfs list zroot/root/postgresql-dumps` |

Then start the job that failed, and the alert ends some minutes after it has succeeded:

```bash
systemctl start restic-backups-postgresql
systemctl start restic-backups-service-files
```

## Listing snapshots

On magnetite, as root. The two commands already know the bucket and the password:

```bash
restic-postgresql snapshots
restic-service-files snapshots
restic-postgresql snapshots --path /var/lib/kanidm-backup/version        # only those that hold Kanidm
restic-postgresql snapshots --path /var/lib/rauthy-main-backup/version   # only those that hold Rauthy
```

The newest snapshot may lack a service whose copy was refused that night, so for Kanidm, Rauthy, ironstar and totum take the last line of such a list.

Yesterday's databases are also on magnetite's own disk, as `/var/backup/postgresql-nightly/<db>.prev.sql`, next to last night's `<db>.sql`.

## Restoring one database in place

On magnetite, as root, for the database `<db>`:

1. Fetch the copy. For an older night, put an ID from `restic-postgresql snapshots` in the place of `latest`:

   ```bash
   restic-postgresql restore latest --include /var/backup/postgresql-nightly/<db>.sql --target /tmp/r
   ```

2. Stop the service that owns the database, such as `systemctl stop gitea`.
3. Replace the database:

   ```bash
   sudo -u postgres dropdb '<db>'
   cat /tmp/r/var/backup/postgresql-nightly/<db>.sql | sudo -u postgres psql -X -v ON_ERROR_STOP=1 -d postgres
   ```

4. If the alert `PostgresqlCollationDrift` names the database, build its indexes anew:

   ```bash
   sudo -u postgres psql -d '<db>' -c 'REINDEX DATABASE "<db>"' -c 'ALTER DATABASE "<db>" REFRESH COLLATION VERSION'
   ```

5. Start the service, look whether the data is there, and run `rm -rf /tmp/r`.

### Restoring under a scratch name

This loads an old copy beside the live database, so that you can copy single rows.
Fetch it as in step 1 above. The first command shows the lines that hold the name, which is in quotation marks if it has a hyphen; adapt the second one then:

```bash
grep -n -E '^(CREATE|ALTER) DATABASE|^\\connect' /tmp/r/var/backup/postgresql-nightly/<db>.sql
sed -e 's/^CREATE DATABASE <db> /CREATE DATABASE <db>_restore /' \
    -e 's/^ALTER DATABASE <db> /ALTER DATABASE <db>_restore /' \
    -e 's/^\\connect <db>$/\\connect <db>_restore/' \
    /tmp/r/var/backup/postgresql-nightly/<db>.sql | sudo -u postgres psql -X -v ON_ERROR_STOP=1 -d postgres
```

Drop `<db>_restore` when you are done.

## Restoring everything onto a rebuilt host

On a server that was installed anew, as root:

1. **Stop both backups first**, or the empty services become the newest copy:

   ```bash
   systemctl stop restic-backups-postgresql.timer restic-backups-service-files.timer
   ```

2. Stop every service that uses PostgreSQL, and leave `postgresql` running.
3. Fetch all databases: `restic-postgresql restore latest --target /tmp/r`.
4. Load the roles. Expect one error `already exists` for each role:

   ```bash
   cat /tmp/r/var/backup/postgresql-nightly/globals.sql | sudo -u postgres psql -X -d postgres
   ```

5. Load each database by steps 3 and 4 of [Restoring one database in place](#restoring-one-database-in-place).
6. [Restore the services' files](#restoring-the-services-files), before you start Gitea, Matrix and Omnigent.
7. Restore [Kanidm](#restoring-kanidm), [Rauthy](#restoring-rauthy), [ironstar](#restoring-ironstar) and [totum](#restoring-totum).
8. Start the services, run `rm -rf /tmp/r`, and start the backups again:

   ```bash
   systemctl start restic-backups-postgresql.timer restic-backups-service-files.timer
   ```

**Posts on phones after a reinstall of cinnabar.**
Its configuration brings back the root certificate that the phones trust.
Check it there with `systemctl start caddy-root-check; journalctl -u caddy-root-check -n 3 --no-pager -o cat`, which prints `served chain verifies`.

## Restoring the services' files

These are the files of Gitea, Matrix (the service `matrix-synapse`) and Omnigent.
If their databases are lost too, restore those first.
What the services wrote since the copy is moved aside, not deleted.
A test in the repository follows these steps with invented accounts; nobody has followed them yet with a copy from the bucket.

For a single service, leave the others out of steps 1, 4 and 5.

1. On the server, as root: `systemctl stop gitea matrix-synapse omnigent`.
2. Fetch the files. For an older night, or when a new server has already uploaded its empty folders, take an ID from `restic-service-files snapshots` in the place of `latest`:

   ```bash
   snapshot=latest
   mkdir -m 700 /root/f /root/f-before
   restic-service-files restore $snapshot --target /root/f
   ls /root/f/var/lib /root/f/var/lib/service-files-backup
   ```

   There must be `gitea`, `matrix-synapse`, `omnigent` and `service-files-backup`, and in the last one `copy.tar.age`. If one is missing, take an older snapshot.
3. Fetch the two keys, unless `/var/lib/matrix-synapse/homeserver.signing.key` and `/var/lib/gitea/custom/conf/secret_key` survived. Those that a new server has made itself are of no use. On your Mac with a root key plugged in, in the development shell and in bash, with the same snapshot:

   ```bash
   snapshot=latest
   ssh cameron@magnetite.sciexp.internal sudo restic-service-files dump \
       $snapshot /var/lib/service-files-backup/copy.tar.age \
     | with-root-key --alone sh -c 'age -d -i "$SOPS_AGE_KEY_FILE"' \
     | ssh cameron@magnetite.sciexp.internal sudo tar -x -C /root/f
   ```

   Type the PIN when asked, and touch the key when it blinks. Go on only if no command printed an error.
4. On the server, put everything in its place. What was not fetched stays as it is:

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

   The last line removes what a push left that was running during the copy.
5. Start them: `systemctl start gitea matrix-synapse omnigent`.
6. Clone a repository, and open an old picture in a Matrix room. These two commands must name the same key after `ed25519`:

   ```bash
   curl -s http://127.0.0.1:8008/_matrix/key/v2/server | grep -o 'ed25519:[A-Za-z0-9_]*' | sort -u
   cut -d ' ' -f 1,2 /var/lib/matrix-synapse/homeserver.signing.key
   ```

7. Run `rm -rf /root/f`, because it holds the keys. Remove `/root/f-before` once nobody misses anything.

## Decrypting a service's copy from the bucket

You need this for Kanidm, Rauthy, ironstar and totum when no copy on magnetite's own disk will do.
magnetite fetches the encrypted file, your Mac decrypts it, and magnetite receives the result; nothing readable is written on the Mac.

On magnetite, as root, make the folder that the service's section names:

```bash
mkdir -m 700 /root/k
```

On your Mac with a root key plugged in, in the development shell and in bash:

```bash
service=kanidm into=/root/k
ssh cameron@magnetite.sciexp.internal sudo restic-postgresql dump \
    --path /var/lib/$service-backup/version latest /var/lib/$service-backup/copy.tar.age \
  | with-root-key --alone sh -c 'age -d -i "$SOPS_AGE_KEY_FILE"' \
  | ssh cameron@magnetite.sciexp.internal sudo tar -x -C $into
```

Type the PIN when asked, and touch the key when it blinks.
Go on only if no command printed an error.
For an older night, put an ID from [the list](#listing-snapshots) in the place of `--path /var/lib/$service-backup/version latest`.

| Service | `service=` | `into=` |
|---|---|---|
| Kanidm | `kanidm` | `/root/k` |
| Rauthy | `rauthy-main` | `/root/r` |
| ironstar | `ironstar-<name>` | `/root/i` |
| totum | `totum-main` | `/root/t` |

This prints the version of the service that wrote the copy:

```bash
restic-postgresql dump --path /var/lib/<service>-backup/version latest /var/lib/<service>-backup/version
```

## Restoring Kanidm

A restore replaces every account, membership and app with those of the copy.
Kanidm takes only a copy of its own release series, such as 1.12.
On magnetite, as root:

1. Take one of the last seven copies on its disk, or [one from the bucket](#decrypting-a-services-copy-from-the-bucket):

   ```bash
   ls -l /var/lib/kanidm/backups
   mkdir -m 700 /root/k
   cp /var/lib/kanidm/backups/backup-<time>.json.gz /root/k/
   ```

2. Compare the version of the copy with that of the program:

   ```bash
   gzip -dc /root/k/backup-*.json.gz | jq -r .version
   read -r kanidmd config < <(systemctl cat kanidm | sed -n 's/^ExecStart=\([^ ]*\) server -c \(.*\)$/\1 \2/p')
   "$kanidmd" version
   ```

   If the first two numbers differ, go to [another Kanidm version](#restoring-a-backup-from-another-kanidm-version).
3. Stop Kanidm and set its database aside:

   ```bash
   systemctl stop kanidm
   mkdir -m 700 /root/kanidm-before
   mv /var/lib/kanidm/kanidm.db* /root/kanidm-before/
   ```

4. Restore:

   ```bash
   install -o kanidm -g kanidm -m 0600 /root/k/backup-*.json.gz /var/lib/kanidm/restore.json.gz
   runuser -u kanidm -- "$kanidmd" database restore -c "$config" /var/lib/kanidm/restore.json.gz 2>&1 | grep -F 'Restore Success!'
   ```

   It has worked only if a line with `Restore Success!` appears. Without it, run the second command again without `grep`, read the error, and put the files of `/root/kanidm-before` back before you start Kanidm.
5. Start it: `systemctl start kanidm && systemctl start kanidm-site-branding`.
6. Kanidm keeps no list of deleted accounts. Compare `kanidm person list` with who should be there, and remove the others again.
7. Sign in to one app.
8. Remove the readable copies: `rm -rf /root/k /root/kanidm-before /var/lib/kanidm/restore.json.gz`.

### Restoring a backup from another Kanidm version

1. In a clone, find the commits that changed the series: `git log --oneline -G 'kanidmWithSecretProvisioning_' -- modules/nixos/kanidm.nix`.
2. Put the commit that names the copy's series on the server, and restore as above.
3. Put each later series on it in turn, and `main` last, because Kanidm upgrades one series at a time.

## Restoring Rauthy

A restore replaces every account, passkey and app with those of the copy.
It has been tried only in a test with invented accounts.
Never generate a new `rauthy-main-encryption-1` for a new server: the copy can be read only with the key that is in the repository.
On magnetite, as root:

1. Take a copy of the last three days from its disk, or [one from the bucket](#decrypting-a-services-copy-from-the-bucket). Do not rename the files:

   ```bash
   ls -l /var/lib/rauthy-main/state_machine/backups
   mkdir -m 700 /root/r
   cp /var/lib/rauthy-main/state_machine/backups/{backup_node_1_<time>.sqlite,deletions.txt} /root/r/
   ```

2. Restore it:

   ```bash
   rauthy-main restore /root/r/backup_node_1_<time>.sqlite
   ```

   If the server does not answer with the copy, the command brings the former database back and fails.
   It also refuses when `deletions.txt` is missing or older than the copy, because deleted accounts could then come back unnoticed. Look for a newer list in another snapshot, or go on without one with `--without-deletions` after `restore`.
3. Do what it prints: sign in, press "Invalidate All Sessions", and delete the accounts again that it lists as `IS BACK`.
4. Remove the readable copy: `rm -rf /root/r`.

A copy of a newer Rauthy needs that version: put the commit on the server whose `pkgs/by-name/rauthy/pin.json` names it.

## Restoring ironstar

Copies of the last three days are in `/var/lib/ironstar-<name>/backups` on the server.
Otherwise make `/root/i` and [decrypt the copy from the bucket](#decrypting-a-services-copy-from-the-bucket).
One command restores the database and the tables beside it:

```bash
ironstar-<name> restore /root/i/ironstar_<time>.db
rm -rf /root/i
```

[ironstar](../computers/ironstar.md) says what remains to be done.

## Restoring totum

Copies of the last three days are in `/var/lib/totum-main/copies`, and the files that belong to questions in the folder `scores` there.
Otherwise make `/root/t`, [decrypt the copy from the bucket](#decrypting-a-services-copy-from-the-bucket), and put it there with `install -o totum-main -g totum-main -m 600`.

`<program>` is the second path after `ExecStart` in `systemctl cat totum-main`, the one that ends in `/bin/totum`.
It must not be older than the build that wrote the copy.
As root:

```bash
unit=totum-main
before=/root/$unit-before-$(date +%Y%m%dT%H%M%S)
systemctl stop $unit
mkdir -m 700 $before && mv /var/lib/$unit/totum.db* $before/
runuser -u $unit -- <program> put-back /var/lib/$unit/copies/totum_<time>.db /var/lib/$unit/totum.db
systemctl start $unit
```

Afterwards everybody signs in again, and every access key has to be made anew.
Remove the folder in `$before` once the restored data is right.

The files of questions stay in `/var/lib/totum-main/scores`, and a restore does not touch them.
If that folder is lost, copy `scores` there from the copy before `put-back`, and give it to the account with `chown -R totum-main:totum-main`.

## Restoring without magnetite

A clone, a root key and the bucket are enough to read the backups on your Mac.
In the development shell, in bash, in the folder of the flake; each `with-root-key` takes the PIN or a touch, and nothing but the blinking key asks for the touch:

```bash
vars=vars/per-machine/magnetite
export RESTIC_PASSWORD="$(with-root-key --alone sops decrypt $vars/postgresql-backup-restic/password/secret)"
set -a; source <(with-root-key --alone sops decrypt $vars/postgresql-backup-r2/env/secret); set +a
export RESTIC_REPOSITORY=s3:https://1ece4a9a8f092f8cbdd679d22b9ecb1f.r2.cloudflarestorage.com/sciexp-postgresql-backup/magnetite
restic() { nix run nixpkgs#restic -- -o s3.bucket-lookup=path -o s3.region=auto "$@"; }
restic restore latest --target /tmp/r                                               # the databases
restic restore latest --path /var/lib/kanidm-backup/version --target /tmp/k         # Kanidm
restic restore latest --path /var/lib/rauthy-main-backup/version --target /tmp/y    # Rauthy
restic --repo "$RESTIC_REPOSITORY-service-files" restore latest --target /tmp/f     # the services' files
unset RESTIC_PASSWORD AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
```

`/tmp/r` and `/tmp/f` are readable now, so remove them when you are done.
Kanidm, Rauthy and the two keys of the files are still encrypted.
Make `/root/k`, `/root/r` and `/root/f` on the new server, each with `mkdir -m 700`, and decrypt straight onto it:

```bash
with-root-key --alone sh -c 'age -d -i "$SOPS_AGE_KEY_FILE" /tmp/k/var/lib/kanidm-backup/copy.tar.age' \
  | ssh <hostname> sudo tar -x -C /root/k
with-root-key --alone sh -c 'age -d -i "$SOPS_AGE_KEY_FILE" /tmp/y/var/lib/rauthy-main-backup/copy.tar.age' \
  | ssh <hostname> sudo tar -x -C /root/r
with-root-key --alone sh -c 'age -d -i "$SOPS_AGE_KEY_FILE" /tmp/f/var/lib/service-files-backup/copy.tar.age' \
  | ssh <hostname> sudo tar -x -C /root/f
```

Copy the rest of `/tmp/f` into `/root/f` too, and go on with the sections above.
Passkeys work only at the address for which they were made, so a new server has to serve the same names.

## Testing a restore

`scripts/postgresql-restore-drill/drill.sh` fetches the newest copies, loads the databases, Kanidm and Rauthy on a Mac, compares them with magnetite, and deletes everything again.
Run it twice a year, and after a change of a root key, of PostgreSQL's major version or of the backup itself.
It needs a root key, 15 GB of free disk and SSH to magnetite.
Run it from a fresh copy of `main`, and read first what changed in `scripts/postgresql-restore-drill` since the last time, because it runs with the root key at hand:

```bash
git fetch origin main && git worktree add --detach /tmp/restore-drill FETCH_HEAD
/tmp/restore-drill/scripts/postgresql-restore-drill/drill.sh
git worktree remove /tmp/restore-drill
```

The last line of its output is the result.
`FAILED` means that a copy is incomplete or different: do not delete magnetite's own copies until the cause is known.
`NOT COMPLETED` names the step that stopped it, which would also stop a real restore.

## If a backup leaks

What is personal in a readable copy cannot be called back, so tell the people whose accounts are in it.
The steps below end what the finder could still do with it.

| What they have | What to renew |
|---|---|
| the bucket key alone | the bucket key. They cannot read the copies, but they can delete them. |
| the bucket key or its files, and the password of the backup | [the bucket key and the repository](#the-bucket-key-and-the-repository). They can read the databases and files, and the secrets in them, but not Kanidm and Rauthy. |
| a root key or the recovery key too, or a readable copy | the same, and the part of the service: [Kanidm](#if-a-plain-copy-of-kanidm-leaked), [Rauthy](#rauthy-after-a-plain-copy-leaked) |

### The bucket key and the repository

1. In Cloudflare's dashboard, under R2, Manage R2 API Tokens, revoke the token and create a new one for the same bucket. Then, in a private clone, enter it at the prompt of this command, and [release](../configuration/release-to-the-servers.md#release):

   ```bash
   clan vars generate magnetite --generator postgresql-backup-r2 --regenerate
   ```

2. If they have the password too, begin a new backup beside the old one, because a new password does not lock the old one. Nobody has tried this. In one commit, give `repository` in `modules/nixos/postgresql-backup.nix` another last part, such as `magnetite-2`, give `scripts/postgresql-restore-drill/drill.sh` the same one, and make a new password:

   ```bash
   clan vars generate magnetite --generator postgresql-backup-restic --regenerate
   ```

3. Release, start both jobs, and check both lists of snapshots. Delete the two old folders in the bucket once the new ones hold seven nights.

### If a plain copy of Kanidm leaked

With the keys in the copy, the finder can sign in as anybody, so this is urgent however old the copy is.
The commands were tried on a throwaway server with Kanidm 1.12.4.
Log in as `admin` and as `idm_admin` first, as [Accounts and sign-in](../people/accounts-and-sign-in.md#prerequisites) describes.

1. Revoke each valid key of the domain, which signs everybody out. After the one called `jws_es256`, log in again as both:

   ```bash
   kanidm system domain show --name admin | grep key_internal_data
   kanidm system domain revoke-key <id> --name admin
   ```

2. Revoke the keys of each app that `kanidm system oauth2 list --name idm_admin` shows:

   ```bash
   kanidm system oauth2 get <client> --name idm_admin | grep key_internal_data
   kanidm system oauth2 revoke-cryptographic-key <client> <id> --name idm_admin
   ```

3. Make new secrets for the apps and the two administrators, and release:

   ```bash
   for name in synapse omnigent perses gitea sso; do
     clan vars generate magnetite --generator kanidm-oauth2-$name --regenerate
   done
   clan vars generate magnetite --generator kanidm-admin-password --regenerate
   clan vars generate magnetite --generator kanidm-idm-admin-password --regenerate
   ```

4. End the sessions in Matrix, Omnigent, the dashboards and Gitea, because they outlast those of Kanidm.
5. Look for what the finder may have done: unknown people in `kanidm person list`, unknown members of groups, and unknown passkeys in `kanidm person credential status <person>`.
6. Whoever has a password or one-time codes in Kanidm makes them anew.

Passkeys need no renewal, because the copy has only their public halves.

### Rauthy, after a plain copy leaked

Steps 1 and 4 were tried on a throwaway server with Rauthy 0.38.5; the others are read from its source.

1. If the copy is less than three days old, end the sign-in links that nobody has used yet. As root on magnetite:

   ```bash
   sqlite=$(nix build --no-link --print-out-paths nixpkgs#sqlite.bin)/bin/sqlite3
   state=/var/lib/rauthy-main
   systemctl stop rauthy-main
   runuser -u rauthy-main -- "$sqlite" $state/state_machine/db/hiqlite.db 'DELETE FROM magic_links WHERE used = 0'
   rm -rf $state/logs_cache $state/state_machine_cache
   systemctl start rauthy-main
   ```

   Then look in the accounts under Users for passkeys that nobody knows.

Without Rauthy's encryption key the finder can do no more, and you are done.
If they may have it, go on in this order:

2. In `modules/machines/nixos/magnetite/rauthy.nix`, set `encryptionKey = "2"` and `olderEncryptionKeys = [ "1" ]`, and `encryptionKeys = [ "2" "1" ]` for the entries in the rotation registry there. Generate the key and release:

   ```bash
   clan vars generate magnetite --generator rauthy-main-encryption-2
   ```

3. As an administrator, on Rauthy's page `/auth/v1/admin/config/encryption`, move the stored secrets to the key `k2`.
4. Replace the signing keys: run the commands of step 1 again with `'DELETE FROM jwks'`. The button on Rauthy's page is not enough, because the former keys stay valid for 90 days.
5. Make a new secret for each app under `confidentialClients` in the same file, release, and restart the app:

   ```bash
   clan vars generate magnetite --generator rauthy-main-client-<id> --regenerate
   ```

6. Last, press "Invalidate All Sessions" under Sessions.

A later restore of a copy from before these steps brings the former keys back. Do the steps again after it.

## Never regenerate postgresql-backup-restic

The password in `postgresql-backup-restic` opens every copy in the bucket.
A new one cannot read them, so never run `clan vars generate --regenerate` on it, except for a new backup after a leak, as above.

If the password is lost, begin a new backup under another name in the same bucket, and keep the old one until the new one holds seven nights.
