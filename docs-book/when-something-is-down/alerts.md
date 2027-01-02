# Alerts

You have a post from the topic `fleet-alerts`, or a mail from healthchecks.io, and want to know what it means and what to do first.
magnetite judges the alerts every minute, and cinnabar sends them to phones through the service ntfy.
The posts that speak of a release are explained in [Release to the servers](../configuration/release-to-the-servers.md#what-each-alert-means).

| The post begins with | Go to |
|---|---|
| `[FIRING]` or `[RESOLVED]` | [Reading alerts](#reading-alerts) |
| `FAILED`, `STILL FAILING` or `RESOLVED`, without brackets | [Reading failure notices](#reading-failure-notices) |
| a mail from healthchecks.io | [Mail from outside](#mail-from-outside) |
| nothing comes at all | [The alerts are silent](first-steps.md#the-alerts-are-silent) |

## Reading alerts

`[FIRING] <alert> <hostname>` says that a condition holds, and `[RESOLVED]` that it has been gone for 5 minutes.
If more than three computers or units have the same alert at once, they share one post, whose title ends with their number.
While a computer sends no data, its alerts stand still, so a sleeping laptop neither ends nor repeats one.

| Severity | Sound on the phone | Repeated |
|---|---|---|
| critical | high | every 24 hours while it holds |
| warning | normal | never |
| info | low | never |

Each alert below has its severity, its meaning and what to do first.
A command runs on the computer that the post names, unless another is given.

### Somebody may have broken in

- **`SshLoginWithUndeclaredKey`** (critical): SSH accepted a login with a key that the configuration does not know.\
  *First:* [When SshLoginWithUndeclaredKey fires](#when-sshloginwithundeclaredkey-fires)
- **`TernAttachWithUndeclaredKey`** (critical): The same for a session of the terminal program Tern.\
  *First:* [When TernAttachWithUndeclaredKey fires](#when-ternattachwithundeclaredkey-fires)
- **`MeshServiceOpen`** (critical): A site that only the private network may reach answered a stranger.\
  *First:* Compare its entry in `modules/lib/web-services.nix` with nginx on magnetite and with its public DNS record.
- **`MeshServiceUnproven`** (warning): It could not be shown whom such a site answers.\
  *First:* On cinnabar, see the lines with `none` and the value 1 in `/run/node-exporter-textfile/web-reach.prom`.
- **`TagPushed`** (warning): A tag was pushed to the repository that nixbot builds for us, and nixbot runs what the tagged commit asks for.\
  *First:* Nothing if it was yours. Otherwise see at GitHub, under Activity, who pushed it.
- **`TagJournalUnread`** (warning): Such a tag could be missed.\
  *First:* On magnetite: `sudo journalctl -u tag-push-probe --since -2h`
- **`SshLoginRecordSilent`** (warning): For a day no login of this computer was recorded, so it is not judged.\
  *First:* `sudo journalctl -u sshd -g '^Accepted ' --since -1d`. If there were logins, the collector does not pass them on.

### A site or an app is away

- **`WebSiteUnreachable`** (critical): For 5 minutes a visitor does not get the site's page. With `auth` or `accounts` nobody can sign in.\
  *First:* For several sites, `systemctl status nginx` on magnetite; for one, the service behind it. `sudo journalctl -u web-reach-probe -n 30` on cinnabar says what came instead.
- **`SignInRefusesEverybody`** (warning): Within an hour a sign-in server refused at least 3 sign-ins and let nobody in. `auth` is Rauthy, and `accounts` is Kanidm.\
  *First:* Sign in there yourself. If that works, somebody has a wrong passkey or password. If not, its journal says why, as in [Nobody can sign in](first-steps.md#nobody-can-sign-in); suspect the last release first.
- **`WebCertificateEnding`** (warning): The site's certificate ends within 14 days, so its renewal has failed.\
  *First:* On magnetite: `sudo systemctl start acme-order-renew-<site>`, and read its journal.
- **`IronstarSilent`, `TotumSilent`** (critical): The app in production has sent no report for 10 minutes.\
  *First:* On magnetite: `systemctl status ironstar-main` or `totum-main`, and its journal, which says why it does not run.
- **`IronstarFailing`, `TotumFailing`** (warning): More than 2% of its answers in 10 minutes were errors.\
  *First:* If it began with a new version, take that version back.
- **`OmnigraphNotServing`** (warning): The graph database is not ready.\
  *First:* [OmniGraph](../computers/omnigraph.md#when-omnigraphnotserving-fires)

### Memory, disks and hardware

- **`HostOOMKill`** (critical): The memory was full, and the kernel ended a program.\
  *First:* `sudo journalctl -k -g 'Killed process' --since -15min`, then look at that program's unit.
- **`HostMemoryPressure`** (warning): The memory is nearly full.\
  *First:* The post names the largest programs. On magnetite it is usually the build service.
- **`HostStreamsSilent`** (critical): The computer stopped sending data without having been shut down.\
  *First:* See whether it still answers, and [reach it](first-steps.md#reach-a-server) another way.
- **`FilesystemFull`** (critical): A file system is over 95% full.\
  *First:* `zfs list -o name,used,avail,quota`, and free space at once.
- **`FilesystemFillingWarn`, `ZfsDatasetQuotaFilling`** (warning): A file system, or its quota with all snapshots, is over 85% full.\
  *First:* `zfs list -o space -r <dataset>` shows what holds the space. Delete snapshots or data, or raise the quota in the configuration.
- **`ZfsPoolCapacityCritical`** (critical): The whole disk is over 85% full. At 100% nothing can be written.\
  *First:* `zfs list -o space`, and free space at once.
- **`ZfsPoolCapacityWarn`** (warning): The same above 75%.\
  *First:* The same, before it reaches 85%.
- **`NixStoreStillFull`** (critical): On magnetite, cleaning the disk of `/nix` did not free enough.\
  *First:* The post says which limit is near and what the cleaning did. Free space, or enlarge the limit.
- **`ZfsPoolUnhealthy`** (critical): A disk pool is not in order.\
  *First:* `zpool status -x`, before anything else.
- **`ZfsPoolErrors`** (warning): A disk pool has counted errors.\
  *First:* `zpool status -v` names the files. Restore them, then `zpool scrub <pool>`. The alert ends after two checks without an error.
- **`NvmeCriticalWarning`** (critical): A disk reports that it is failing.\
  *First:* Copy its data away, then `sudo smartctl -H -A /dev/nvme0`.
- **`NvmeWearHigh`** (warning): A disk has used over 90% of its expected life.\
  *First:* Plan its replacement.

### Programs on a computer

- **`SystemdUnitFailed`** (warning): A unit has been failed for 5 minutes.\
  *First:* `systemctl status <unit>` and its journal. For `observability-notify@<unit>`, a notice about that unit was never posted: look at the unit, then `sudo systemctl reset-failed` this one.
- **`SystemdUnitRestartLoop`** (warning): A unit started more than 5 times in 15 minutes.\
  *First:* `sudo journalctl -u <unit> -n 100`
- **`LaunchdJobNotRunning`** (warning): On a Mac, a background program that should always run does not.\
  *First:* `sudo launchctl print system/<label>` and its log. If it is not loaded, activate the Mac.
- **`LaunchdJobFailed`, `LaunchdJobRestartLoop`** (warning): On a Mac, a background program ended with an error, or again and again.\
  *First:* [Clearing a crashed job](#clearing-a-crashed-job-on-a-mac)
- **`RestartChangesSystem`** (warning): A restart would change what this computer runs.\
  *First:* Do not restart it. Read the end of `/var/log/deploy-record.jsonl`. If what runs is right, the next release puts this in order.
- **`NixDaemonWorkerStuck`** (warning): A build has held Nix for over 4 hours.\
  *First:* [Clearing a stuck nix-daemon worker](#clearing-a-stuck-nix-daemon-worker)
- **`GarbageCollectionOverrun`** (warning): Cleaning the Nix store takes over an hour.\
  *First:* Nothing: it is ended after 2 hours. If it recurs, see what holds the store.
- **`PostgresqlCollationDrift`** (warning): After an update, a database's indexes may be out of date.\
  *First:* Build them anew: step 4 of [Restoring one database in place](backups-and-restoring.md#restoring-one-database-in-place).

### Data, backups and storage

- **`PostgresqlBackupStale`** (warning): The last complete backup is over 36 hours old.\
  *First:* [When PostgresqlBackupStale fires](backups-and-restoring.md#when-postgresqlbackupstale-fires)
- **`OmnigraphBackupStale`** (warning): The same for the graph database.\
  *First:* [OmniGraph](../computers/omnigraph.md#when-omnigraphbackupstale-fires)
- **`SecretValueEndsSoon`, `SecretValueEnded`** (warning): A password or token from outside ends within 14 days, or has ended.\
  *First:* `nix run .#secret-rotation-report` prints the steps. The alert ends once magnetite runs the release with the new date.
- **`R2CostProjected`** (info): The storage at Cloudflare will cost more than planned.\
  *First:* See the page "Object storage" of the dashboards.
- **`R2BucketGrowthAnomalous`** (warning): A bucket grew much faster than usual.\
  *First:* The same page.
- **`R2BucketUndeclared`** (warning): There is a bucket that the configuration does not know.\
  *First:* Declare it, or find out who made it.
- **`R2MultipartUploadPending`** (warning): An upload was never finished and takes up space.\
  *First:* `aws s3api list-multipart-uploads`, and end the old ones.
- **`R2UsageStale`** (warning): For 2 hours the use of the storage could not be read.\
  *First:* `sudo journalctl -u r2-usage`. The token may lack the right Account Analytics Read.

### Checking and merging

- **`MainRed`** (warning): The newest state of `main` does not build.\
  *First:* Only a pull request that repairs it can be merged now.
- **`MainStepFailed`** (warning): A step after the merge failed, such as publishing.\
  *First:* Read the log on the build's page, and run the step again there.
- **`MainNotJudged`** (warning): nixbot has given no result for `main` for over 2 hours.\
  *First:* Look at its page. If nothing runs, `sudo systemctl restart nixbot` on magnetite.
- **`IetsEvaluationUnhealthy`** (critical): An evaluation in the build service was ended or crashed.\
  *First:* Start the build again in nixbot. If it fails again, the post says what to look at.
- **`ScheduledStepFailed`, `ScheduledStepSilent`** (warning): A step that runs by the clock failed, or has not run.\
  *First:* Read its run on nixbot's page.
- **`MergeQueueDeaf`** (warning): The merge queue hears nothing from GitHub and is up to 15 minutes late.\
  *First:* On magnetite, `sudo journalctl -u nginx --since -1d | grep /webhook/github`: 403 is refused by nginx, 401 has a wrong signature, 502 means that the queue does not run.
- **`PullRequestQueueWaitBurn`** (warning): More than one in ten pull requests waited over an hour for their build.\
  *First:* [When PullRequestQueueWaitBurn fires](#when-pullrequestqueuewaitburn-fires)
- **`CheckHoldsUpTheRound`, `CheckOutgrewItsClass`, `ChecksReadyToClassify`, `RuntimeTestCostDrift`** (warning for the first, info for the others): Checks are slower than declared, or not measured yet.\
  *First:* Nothing at once. The post has the durations and what to change.
- **`EnormousTestStale`** (warning): A long test has not passed in its weekly run.\
  *First:* Read the journal of `enormous-tests` on pyrite.
- **`MainTextFindings`, `CommitTitlesUnidiomatic`, `CommitTitleRecordSilent`** (info for the first, warning for the others): The wording of texts or commit titles was found lacking, or could not be judged.\
  *First:* Nothing waits for it.

### The alerts themselves

- **`AlertEvaluatorSilent`** (critical): magnetite, or its way to cinnabar, is down. Nothing judges alerts.\
  *First:* [The alerts are silent](first-steps.md#the-alerts-are-silent)
- **`StoreQueryFailing`** (critical): The store of the measurements does not answer.\
  *First:* On magnetite: `systemctl status greptimedb greptimedb-schema`
- **`RuleSignalMissing`** (warning): A computer, or one measurement, sends no data, so its alerts cannot fire.\
  *First:* With a hostname: `systemctl status opentelemetry-collector` there. Without one, find what produces the measurement that the post names.
- **`HostProbeStale`, `LocalExporterDown`** (warning): A program that measures on this computer has stopped.\
  *First:* The post names it: `systemctl status zpool-probe` or `prometheus-node-exporter`, for example.
- **`FleetRecordsStale`** (warning): The pages that show alerts and releases stand still.\
  *First:* On magnetite: `sudo journalctl -u fleet-records -n 40`
- **`LangfuseSendFailing`** (info): Records of agent sessions do not reach the service Langfuse.\
  *First:* Look at the quota there. Our own store has them.
- **`AlertBudgetExceeded`** (normal sound): More than 10 alerts in 24 hours, or more than 3 from one laptop.\
  *First:* Find the one that comes most often, and repair its cause or its rule.
- **`WeeklyPipelineTest`** (info): The weekly test, on Monday at 9 AM New York time.\
  *First:* Nothing. If it does not come, the way to your phone is broken.

Two sorts of alerts go to agents first and to a person only after 24 hours: `NixStoreReliefOften`, and those about our staging copies of ironstar and totum.
`just obs agent-alerts` lists them.

### When SshLoginWithUndeclaredKey fires

If somebody changed login keys today and the post shows the old or the new key, release the change; the alert ends 12 hours after the last such login.

**Otherwise act as if a stranger is on that computer.**
Find the key there, as root:

```bash
ssh-keygen -lf /etc/ssh/authorized_keys.d/<account>
ssh-keygen -lf ~<account>/.ssh/authorized_keys
```

Remove a line that somebody added by hand.
Then list every login with that key on all our computers, in the folder of the flake:

```bash
just obs sql devloop --table "$(cat <<'SQL'
SELECT "ts", "host", "account", "source_address", "received_at"
FROM "login_event"
WHERE "fingerprint" = 'SHA256:<fingerprint>'
ORDER BY "ts"
SQL
)"
```

Replace every secret that the account could read: [Secrets and keys](../people/secrets-and-keys.md).

### When TernAttachWithUndeclaredKey fires

If no key changed today, end the sessions on that computer:

```bash
sudo systemctl stop tern-remote
sudo systemctl kill tern-remote
```

Then compare the file after `--authorized-keys` in `systemctl cat tern-remote` with the keys in the configuration, and go on as for a login.

### When PullRequestQueueWaitBurn fires

`nixbot-logs queue` shows whether many builds still wait, and `nixbot-logs builds --pr <number>` shows those of one pull request.
If it stays so, take checks out of what every pull request has to wait for.
More evaluators at once do not help, because the memory limits them.

### Clearing a crashed job on a Mac

macOS starts such a program again after about 10 seconds.
The alert comes 5 minutes after the crash and ends about 35 minutes after it by itself.

`sudo launchctl print system/org.nixos.<label>` shows the `last exit code` and the reason.
To end the alert sooner, start the program again:

```bash
sudo launchctl kickstart -k system/org.nixos.<label>
```

### Clearing a stuck nix-daemon worker

A worker of Nix whose client no longer reads can hold its locks for days, and every later build of the same paths waits for it.
If its builders still use the processor, or the logs in `/nix/var/log/nix/drvs/` still grow, it is a long build: leave it.

1. Find the worker. `ps -A -o pid,ppid,etime,command` lists the children of the daemon; it is the old one with children of its own. The daemon's number is `pid` in `sudo launchctl print system/org.nixos.nix-daemon` on a Mac, and `systemctl show -P MainPID nix-daemon` on NixOS.
2. Find its client, the program at the other end of its socket. On a Mac, `sudo lsof -n -P -p <worker>` gives the socket's address, and `sudo lsof -n -P -U` shows the program whose socket points to it. On NixOS, `sudo ss -xp` shows both ends.
3. See whether the client has stopped reading: its socket has unread bytes under Recv-Q, in `netstat -f unix -an` on a Mac and `ss -x` on NixOS.
4. End the client first: `kill <client>`, and `kill -9 <client>` if it stays. The worker then ends by itself and lets go of its locks.
5. Only if the worker is still there after 30 seconds, `sudo kill -9 <worker>`, and then `sudo pkill -u _nixbldN` for each account that its builders ran as.

Do not begin with a plain `kill` of the worker, because it may never see it while it is blocked.

## Reading failure notices

| Notice | It means |
|---|---|
| `FAILED <unit> on <hostname>` | This unit has failed. |
| `STILL FAILING <unit> on <hostname>` | It failed again, 23 hours or more after the last notice. The second line says since when. |
| `RESOLVED <unit> on <hostname>` | It has run again without an error. |

Read the journal of the unit first:

```bash
systemctl status <unit>
sudo journalctl -u <unit> -n 100 --no-pager
```

A unit gets at most one `FAILED` in 15 minutes, so the notices can say less than happens.
A service that is not started again sends nothing more after its `FAILED`, so only `RESOLVED` shows that it is well.

| Unit | Do |
|---|---|
| `fleet-alert` | magnetite could not send alerts, or ntfy refused one. The journal names it. |
| `fleet-deadman` | cinnabar could not check the alerts or not report outside. The journal says which. |
| `caddy-root-check` | [See below](#when-caddy-root-check-fails) |
| `otel-envelope` | [See below](#when-otel-envelope-fails) |
| `greptimedb-envelope` | [See below](#when-greptimedb-envelope-fails) |
| `devloop-reconcile`, `devloop-pg-grants` | [See below](#when-devloop-reconcile-fails) |
| `perses` | The dashboards stopped. They start again after 10 seconds; if not, see whether Kanidm answers. |
| `restic-backups-…`, `postgresqlBackup-…`, `…-backup-check` | [The backup failed](backups-and-restoring.md#when-postgresqlbackupstale-fires) |

This prints which units of a server send notices:

```bash
nix eval --json .#nixosConfigurations.<hostname>.config.services.observability-notify.units
```

### When caddy-root-check fails

caddy serves ntfy with a certificate from a root of our own, which phones and computers trust.
Never generate `caddy-root-ca` anew without need: every phone would then have to install the new one.

`sudo journalctl -u caddy-root-check -n 20` on cinnabar shows one of two messages:

- `does not verify against`: no computer can send posts now. Read `sudo journalctl -u caddy --since -1h`, and [deploy cinnabar](../configuration/release-to-the-servers.md#deploy-by-hand), which brings the right root back.
- `expires … within`: the root ends in less than 180 days and has to be replaced. Until then the notice comes every week.

### When otel-envelope fails

The program checks every 5 minutes whether the measurements of a computer arrive.
Read what it found:

```bash
sudo journalctl -u otel-envelope -o cat -n 50 | grep '^otel-envelope: '    # NixOS
grep '^otel-envelope: ' /var/log/otelcol/otel-envelope.log | tail -n 5     # a Mac
```

| Line with `FAIL` | It means | Look at |
|---|---|---|
| `C1 telemetry` | The collector does not answer. | `opentelemetry-collector`, on a Mac `org.nixos.otelcol` |
| `C2 targets` | A program that it reads does not answer. | the program that the line names |
| `C3 queue` | Data waits to be sent. | the way to magnetite; on magnetite, `greptimedb` |
| `C4 loss` | Data was lost. | the collector's journal of the last 15 minutes |
| `C5 memory` (Macs) | The collector uses too much memory. | its log, then start it again with `launchctl kickstart -k` |
| `B0` to `B6` (magnetite, once an hour) | More data is stored than planned, or a check of that did not run. | The line names the measurement, the computer or the database that grew. |

After a repair, `sudo systemctl start otel-envelope` checks again at once, and on a Mac `sudo launchctl kickstart system/org.nixos.otel-envelope`.

### When greptimedb-envelope fails

greptimedb, the store of the measurements, is checked every hour.
On magnetite, `sudo journalctl -u greptimedb-envelope -n 50` has a line `FAIL` for each fault:

| Line | It means | Do first |
|---|---|---|
| `R6.4` | The store does not answer. | `systemctl status greptimedb` and its journal |
| `R6.2` | It holds too much data, or none. | See which database grew, or whether `opentelemetry-collector` runs. |
| `R6.3` | A table is missing or has an old format. | `systemctl status greptimedb-schema` |
| `TTL` | A table keeps its data for another time than declared. | Compare `services.greptimedb.tableTtls`. |
| `R7.2` | It used too much memory, or was ended and started again. | The journal around that time. One such event gives one notice. |
| `R7.3` | Its file system is 80% full, or has another limit than declared. | `zfs list -o name,used,quota zroot/root/greptimedb` |
| `R7.4` | It runs with an old list of users. | `sudo systemctl restart greptimedb` |

`sudo systemctl start greptimedb-envelope` checks again at once.

### When devloop-reconcile fails

Each night this program compares the stored records of builds, merges and releases with their sources.
Nobody is cut off by this fault; the pages that show these records have gaps.

```bash
sudo journalctl -u devloop-reconcile -o cat -n 200 --no-pager | grep '^devloop-reconcile: C'
```

| Line with `FAIL` | What differs |
|---|---|
| `C1`, `C2` | nixbot's builds |
| `C3`, `C4`, `C5`, `C9` | the merge queue's records |
| `C6`, `C7` | magnetite's releases |
| `C10` | the alerts |

For `C1` and `C2`, and when the program could not read a source at all, `sudo systemctl restart devloop-pg-grants` often helps, because an update of nixbot can take the right to read away.
Then check the day that failed again:

```bash
printf "[Service]\nEnvironment=DEVLOOP_RECONCILE_DAY=<YYYY-MM-DD>\n" | sudo systemctl edit --runtime --stdin --drop-in=rerun-day devloop-reconcile
sudo systemctl start devloop-reconcile
sudo systemctl revert devloop-reconcile
```

The last command is needed, or the next night checks the same day again.

## Which watch sees that a site is away

Four watches look at our sites: a program on cinnabar that visits each of them every minute, the reports of the apps themselves on magnetite, a count of the refused sign-ins there, and healthchecks.io outside our network.

| Fault | What you get |
|---|---|
| a site, its certificate, its address or the web server is broken | `WebSiteUnreachable` after 5 to 7 minutes |
| a sign-in server refuses everybody | `SignInRefusesEverybody` after 3 refused sign-ins within an hour |
| ironstar or totum hangs | `WebSiteUnreachable`, and `IronstarSilent` or `TotumSilent` after 10 minutes |
| magnetite is down | `AlertEvaluatorSilent` within 15 minutes, and a mail about 10 minutes later |
| cinnabar or ntfy is down | no post, and a mail after about 15 minutes |
| the program that visits the sites has stopped | `HostProbeStale` after about 15 minutes |

The count knows only of sign-ins that somebody tried and that reached the server.
It misses a Rauthy that answers every try with “unavailable”, and a fault that comes after the passkey or password was accepted, such as on the way back into Matrix or totum.

## Mail from outside

cinnabar reports to healthchecks.io every 5 minutes, as long as ntfy works and magnetite judges alerts.
If no report comes for 15 minutes, healthchecks.io writes a mail, and another one when the reports are back.

| On `fleet-alerts` beside the mail | It means |
|---|---|
| nothing | cinnabar, caddy or ntfy is down |
| `[FIRING] AlertEvaluatorSilent magnetite` | magnetite is down, or its way to cinnabar |
| `FAILED fleet-deadman.service on cinnabar` | the alerts work, and only the report to healthchecks.io failed |

Before work on cinnabar or magnetite that takes longer than 10 minutes, pause the check at healthchecks.io.
Stop the service first and pause within 15 minutes of the last report, because each report ends a pause.
This shows the last one, on cinnabar:

```bash
sudo journalctl -u fleet-deadman -o short-iso | grep -F 'external ping accepted' | tail -n 1
```

The first report after the work ends the pause by itself.

## The dashboards

`https://obs.scientistexperience.net` shows the measurements, the alerts and which computer runs which release.
You sign in with your Kanidm account, which has to be in the group for the dashboards.

### When the dashboards do not open

The store has a simple page of its own, which needs neither the web server nor Kanidm.
On your Mac:

```bash
ssh -L 4000:127.0.0.1:4000 magnetite.sciexp.internal
```

Open `http://127.0.0.1:4000/dashboard/`, and sign in as `perses`, who can only read.
This prints the password, with a root key; run it in a terminal of your own, never in the window of an agent:

```bash
clan vars get magnetite greptimedb-users/perses-password
```

In the connection settings, behind the gear, set the database to `fleet`.
The query `up` then shows whether data arrives.

## Subscribing to fleet-alerts

Your phone or Mac has to be in the [private network](../set-up/private-network-and-tailnet.md), and has to trust our root certificate, the file `vars/per-machine/cinnabar/caddy-root-ca/root.crt/value`.

**On an Android phone:**

1. Copy the file to the phone as `caddy-root-ca.crt`, and install it in Settings, under Encryption & credentials, Install a certificate, CA certificate.
2. Install the app ntfy from F-Droid or Google Play.
3. Add a subscription to the topic `fleet-alerts`, with "Use another server" and `https://ntfy.sciexp.internal`.

If the app offers to trust the server's certificate, refuse, and check step 1: the app would remember a certificate that changes every 12 hours.

**On a Mac**, open `https://ntfy.sciexp.internal/fleet-alerts` in a browser and allow notifications.
They come only while the page is open.
If the browser warns of the certificate, install the file first, in the folder of the flake:

```bash
sudo security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain vars/per-machine/cinnabar/caddy-root-ca/root.crt/value
```

iPhones get no posts at once, because our server does not use Apple's service for that.

To test it, as an administrator on magnetite or cinnabar:

```bash
sudo NTFY_TOKEN_FILE=/run/secrets/vars/shared/ntfy-alerter/token \
  "$(command -v ntfy-send)" "phone delivery check" fleet-alerts -H "Title: [TEST] phone delivery check"
```

The post should be on the phone within seconds.
ntfy holds the posts of the last week, which appear when a phone connects again.
