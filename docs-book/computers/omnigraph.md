# OmniGraph

OmniGraph is a graph database in which our agents keep and look up knowledge.
It runs on magnetite, as the service `omnigraph-server`, and its data is in `/var/lib/omnigraph`, a file system of its own.

Run the commands here on magnetite, unless the text names another place.

## When OmnigraphNotServing fires

For 5 minutes the server was not ready, or one of its graphs was blocked.

```bash
systemctl status omnigraph-server omnigraph-probe.timer
sudo journalctl -u omnigraph-server -n 100 --no-pager
curl -sS http://127.0.0.1:8090/readyz | jq
```

| What you see | Do |
|---|---|
| the unit is `activating` | Wait: it is opening its graphs. |
| it failed, with lines `omnigraph-lock-recovery` | The server was not stopped cleanly, and a lock is left. The notice and the journal name the step to do by hand. |
| it failed with `state_lock_held`, without such lines | `sudo systemctl stop omnigraph-server`, then `sudo systemctl restart omnigraph-cluster-apply`, then start the server. |
| it failed because it may not read or write | With the server stopped, `sudo chown -R omnigraph:omnigraph /var/lib/omnigraph`, then start it. |
| it runs, and a graph is blocked | [See which graph, and why](#a-blocked-graph). |
| it runs, and `/readyz` says ready | Only the probe fails: `sudo journalctl -u omnigraph-probe -n 20`, then `sudo systemctl start omnigraph-probe`. |

The alert ends 5 minutes after all is well.

### A blocked graph

A graph that cannot be opened stays blocked until the server starts again.
This prints which one it is, the cause and what to do:

```bash
sudo jq -r '"header = \"Authorization: Bearer \(.admin)\""' \
    /run/secrets/vars/per-machine/magnetite/omnigraph-bearer-tokens/tokens.json \
  | curl -sS --config - -H 'Omnigraph-Http-Api: 0.14' http://127.0.0.1:8090/graphs \
  | jq '.graphs[] | select(.state != "ready")'
```

`0.14` is the `http_contract` that `omnigraph version --json` prints.
Correct the cause, and restart `omnigraph-server`.

## When OmnigraphBackupStale fires

For more than 36 hours no backup has succeeded.
It runs every night at 03:30 UTC.

```bash
systemctl status restic-backups-omnigraph.timer restic-backups-omnigraph.service
sudo journalctl -u restic-backups-omnigraph -n 100 --no-pager
```

| What you see | Do |
|---|---|
| an error of `zfs` | Read it. A left snapshot `@restic` is no fault: the next run replaces it. |
| `repository is already locked` | `sudo restic-omnigraph --no-lock list locks`. Once the program that holds the lock has stopped, `sudo restic-omnigraph unlock`. |
| Cloudflare answers 403 | The key was revoked or changed there. Make a new one for the bucket `sciexp-omnigraph-backup`, enter it with the generator `omnigraph-backup-r2` as in [Secrets of a service](../people/secrets-and-keys.md#secrets-of-a-service), and release. |
| a wrong password | `omnigraph-backup-restic` was made anew. Take the former value back from git. |
| it has not run | magnetite was off at that time. It runs by itself after the start. |
| it succeeded, and the alert stays | `sudo journalctl -u omnigraph-backup-metric -n 20` |

Start it by hand with `sudo systemctl start restic-backups-omnigraph`, and the alert ends.

## Restoring the graph data

What was written since the backup is lost.
To look at the old state first, or to fetch a single entry, [open the copy elsewhere](#restoring-without-the-host).

These steps were tried on magnetite on November 27, 2026, except for the way back in step 3, and a test repeats them.

1. Stop the backup and the server, so that no backup is made of a half restored state:

   ```bash
   sudo systemctl stop restic-backups-omnigraph.timer omnigraph-server.service
   systemctl is-active restic-backups-omnigraph.service
   ```

   If the last command prints `activating`, a backup is running: wait until it prints `inactive`.
2. Choose a backup with `sudo restic-omnigraph snapshots`. Its number, or `latest`, stands for `<SNAPSHOT>` below.
3. Keep the present state:

   ```bash
   sudo zfs snapshot zroot/root/omnigraph@pre-restore
   ```

   The way back, with the server stopped, is `sudo zfs rollback -r zroot/root/omnigraph@pre-restore`.
4. Empty the folder, and restore:

   ```bash
   sudo find /var/lib/omnigraph -mindepth 1 -xdev -delete
   sudo restic-omnigraph restore <SNAPSHOT>:/var/lib/omnigraph/.zfs/snapshot/restic --target /var/lib/omnigraph
   sudo chown -R omnigraph:omnigraph /var/lib/omnigraph
   ```

5. Remove the lock that every backup has, because the server was running when it was made:

   ```bash
   sudo jq -r .lock_id /var/lib/omnigraph/clusters/cookbooks-f20/__cluster/lock.json
   sudo omnigraph-cluster force-unlock <LOCK_ID>
   ```

6. Start the server, and compare the numbers of entries with those you expect:

   ```bash
   sudo systemctl start omnigraph-server.service
   sudo systemctl start omnigraph-probe.service
   grep vanixiets_omnigraph_graph_entities /run/node-exporter-textfile/omnigraph.prom
   ```

7. If they are right, remove the kept state and start the backup again. If not, go back as in step 3 first.

   ```bash
   sudo zfs destroy zroot/root/omnigraph@pre-restore
   sudo systemctl start restic-backups-omnigraph.timer
   ```

On a server that was installed anew, first create the file system:

```bash
sudo zfs create -o mountpoint=/var/lib/omnigraph -o quota=20G zroot/root/omnigraph
```

For a state of the last days you do not need the backup: `zfs list -t snapshot zroot/root/omnigraph` lists the snapshots on magnetite's own disk.
A copy from one of them needs the `chown` and step 5 too.

### Restoring without the host

With a root key you can read a backup on any computer, without magnetite, and without changing anything in the bucket.
In bash, in the folder of the flake:

```bash
nix shell --inputs-from . nixpkgs#restic .#omnigraph
umask 077
S=$(mktemp -d)
with-root-key --alone clan vars get magnetite omnigraph-backup-r2/env --flake "path:$PWD" > "$S/r2.env"
with-root-key --alone clan vars get magnetite omnigraph-backup-restic/password --flake "path:$PWD" > "$S/restic.pw"
r() { ( set -a; . "$S/r2.env"; set +a
  restic -r s3:https://1ece4a9a8f092f8cbdd679d22b9ecb1f.r2.cloudflarestorage.com/sciexp-omnigraph-backup/magnetite \
    -o s3.bucket-lookup=path -o s3.region=auto \
    --password-file "$S/restic.pw" --cache-dir "$S/cache" --no-lock "$@" ); }
r snapshots
r restore <SNAPSHOT> --target "$S/restore"
```

Then open it on your own computer only:

```bash
export OMNIGRAPH_HOME="$S/home"; mkdir -p "$OMNIGRAPH_HOME"
ROOT="$S/restore/var/lib/omnigraph/.zfs/snapshot/restic/clusters/cookbooks-f20"
omnigraph --target "$ROOT" cluster force-unlock "$(jq -r .lock_id "$ROOT/__cluster/lock.json")"
printf '{"admin":"%s"}' "$(openssl rand -hex 32)" > "$S/tokens.json"
OMNIGRAPH_SERVER_BEARER_TOKENS_FILE="$S/tokens.json" \
  omnigraph-server --cluster "$ROOT" --bind 127.0.0.1:18090 --require-all-graphs
```

Delete the folder `$S` afterwards, because it holds the keys.

## Access for people

Each person has a token of their own.
It is made by the generator `<account>-omnigraph-token`, and `modules/clan/inventory/services/omnigraph-access.nix` says on which computers the person has it.
There the program `omnigraph` finds it by itself.

What people may do stands in the group `people` of two policies, `server.policy.yaml` and `examples.policy.yaml`.
A change of them counts after this:

```bash
sudo systemctl stop omnigraph-server
sudo systemctl restart omnigraph-cluster-apply
sudo systemctl start omnigraph-server
```

**To replace a token**, make it anew as in [Secrets of a service](../people/secrets-and-keys.md#secrets-of-a-service), for magnetite, and release.
Then restart `omnigraph-server`, because it reads the tokens only at its start.

**To take the access away**, delete the person's part in `omnigraph-access.nix` and in the two policies, release, and run the three commands above.
