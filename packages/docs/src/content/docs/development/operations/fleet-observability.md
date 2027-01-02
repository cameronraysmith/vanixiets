---
title: Fleet observability
description: "Operating the fleet's telemetry store, metrics collectors, dev-loop record and alerting: dashboard access, querying agent sessions and devloop, alerts and failure notices on fleet-alerts, the dead-man on cinnabar, agent hosts and their certificates, the ingress, the hourly and five-minute envelopes, the daily reconcile, credential rotation and retention."
---

This runbook is for the operator of the fleet's telemetry store, its collectors, its dev-loop record, alerting and the dashboard, as deployed by slices S1 to S6.
It assumes SSH access to `magnetite.sciexp.internal` and `cinnabar.sciexp.internal` over the tincr mesh, and to cinnabar as `root@49.13.68.78` over its public address, `sudo` on both, a vanixiets checkout with the `clan` CLI on the workstation, and, for the darwin agent, a shell with `sudo` on stibnite.
The maintainer contract for the collector lives in `modules/clan/services/otel-collector/README.md`; the failure notifier lives in `modules/nixos/observability-notify.nix`, the alert evaluator and the dead-man in `modules/nixos/fleet-alert.nix`, and the rules in `modules/nixos/fleet-alert/rules.nix`.

## What runs where

S1's store and collector, S2's dev-loop collection and S3's alert evaluator run on magnetite; ntfy and S3's dead-man run on cinnabar; S4's collector agent runs on every NixOS host whose `collect` is true in `flake.lib.observabilityHosts` and exports to magnetite's ingress, and S5's darwin agent does the same on stibnite (see "The darwin agent on stibnite").

- `greptimedb.service` runs GreptimeDB standalone, listening only on loopback: HTTP on `127.0.0.1:4000` and gRPC on `127.0.0.1:4001`.
- Its WAL and caches live on the ZFS dataset `zroot/root/greptimedb` at `/var/lib/greptimedb`, with a 16G quota and a 12G reservation.
- Its table data goes to Cloudflare R2, bucket `sciexp`, under the prefix `projects/vanixiets/observability/store/`.
- `greptimedb-schema.service` creates the databases and sets their retention each time the store starts.
- `opentelemetry-collector.service` on magnetite collects magnetite's host, unit, process-memory, ZFS, filesystem, OOM-kill and service metrics, receives the other agents' exports on its tincr address, and writes both to the store; it also copies nixbot's builds and attributes, gitea-mq's batch transitions and queue entries, fleet-alert's alert transitions and every collecting host's deploy records into `devloop`.
- `opentelemetry-collector.service` on every other collecting host collects that host's own metrics and deploy records and exports them over mutual TLS to magnetite (see "Agent hosts and their certificates").
- On every collecting NixOS host that runs sshd, magnetite included, the collector's `journald/sshd-login` receiver reads each line of `sshd.service`'s journal that begins `Accepted `, takes it apart on the host and sends one row per accepted login to `devloop.login_event`, without the line itself (see "Accepted SSH logins").
- On a collecting NixOS host that serves Tern sessions, `journald/tern-attach` does the same for each viewer Tern lets in, from the lines of `tern-remote.service` that end `logged in`, into the same table (see "Tern attaches").
- `otel-envelope.timer` runs `otel-envelope.service` every 5 min on every collecting host to check that host's collector, and on magnetite also the store's series and row budget once an hour (see "When otel-envelope fails").
- `devloop-pg-grants.service` grants the collector's and the reconcile's PostgreSQL roles their columns of nixbot's database once per boot, and at an activation only when the unit changes, after waiting up to 300 s for the columns to exist.
- `devloop-reconcile.timer` runs `devloop-reconcile.service` at 02:15 UTC to compare the previous UTC day of `devloop` with its sources.
- `greptimedb-envelope.timer` runs `greptimedb-envelope.service` hourly to check the store's runtime envelope.
- `observability-notify@.service` posts unit failures to ntfy with the `alerter` token, on every collecting host.
- `fleet-alert.timer` runs `fleet-alert.service` on magnetite every 60 s: it evaluates each alert rule against its own database, `fleet` or, for `PullRequestQueueWaitBurn`, `devloop`, posts a heartbeat to `fleet-heartbeat`, and posts alerts to `fleet-alerts`.
- `fleet-deadman.timer` runs `fleet-deadman.service` on cinnabar every 5 min: it checks that anonymous publishing to `fleet-heartbeat` is refused, then raises `AlertEvaluatorSilent` when no heartbeat arrived in the last 10 min.
- `ntfy-sh.service` on cinnabar serves `https://ntfy.sciexp.internal` through caddy; only the `alerter` user may publish to `fleet-*` topics, every other topic stays open to anonymous publishing, and anyone on the mesh may subscribe.
- `perses.service` on magnetite runs Perses from `pkgs.perses-bin` on `127.0.0.1:8095`, behind the nginx vhost `obs.scientistexperience.net`; it logs people in through its own Kanidm client `perses`, reads the store as `perses` and serves the views committed under `modules/nixos/perses/resources/` (see "Reaching the dashboard").
- Every NixOS and darwin machine activated since S2 appends one line to `/var/log/deploy-record.jsonl` at each activation, which on NixOS includes the activation at boot; each collecting host's collector copies its own file.

The store holds three databases.

| Database | Retention | Written by |
|---|---|---|
| `fleet` | 30 days | the collector, from S1 |
| `devloop` | 365 days | the collector, from S2: nixbot's builds and attributes, gitea-mq's batch transitions and queue entries, fleet-alert's alert transitions, every collecting host's deploy records and every collecting NixOS host's accepted SSH logins |
| `agent` | 90 days | nothing until S7 |

The store has four users: `admin` (read and write), `collector` (write only), `perses` (read only) and `regulator` (read only).

## Reaching the dashboard

Open `https://obs.scientistexperience.net/` and log in through Kanidm.
Perses itself has no password login; it sends every visitor to `accounts.scientistexperience.net`, and Kanidm admits only members of the group `perses_users`.
A person outside the group gets Kanidm's "Access Denied" page with an Operation ID, as the operator's account did on 2026-11-05 before it joined.
A member who has joined also sees an `Observability` tile under `https://accounts.scientistexperience.net/ui/apps`.

The views are in the project `fleet`:

- `host-health` ("Host health"), selected by `host_name`: memory, disks and services of each host, with the limits at which an alert is raised.
  - Its first row covers all hosts, whatever the selection.
    It counts the hosts low on memory, the hosts with a full disk, the failed services and the hosts that reported within a day and do not now, and names the three fullest disks.
    A count says `unknown` when its series are absent.
  - Panels on memory, disks, ZFS, NVMe drives, services and remote builds follow.
  - "Memory by service on the CI host" shows the host nixbot evaluates on, whatever the selection.
    It gives each listed unit's memory, the ZFS cache and its limit, the RAM that zram uses and the available memory.

  The list of hosts is every host that stores `system_memory_usage_bytes`.
  stibnite has no ZFS, OOM-kill or unit series, and no panel shows its launchd jobs.
  The panels on services read the units the collector stores, which do not include `perses` itself.
- `delivery` ("Delivery"): how long a change takes from its first CI build to the servers, and what slows it down.
  Unless a panel says otherwise, it counts the builds of every repository in which nixbot builds this configuration or has built it: `sciexp/orbifold`, `sciexp/vanixiets` and `cameronraysmith/vanixiets`.
  - Three tiles give the median time from the first CI build to the merge, the median time from the merge until a server runs the change, and the share of builds that failed.
  - "Recently merged pull requests" gives one row per pull request, the newest first.
    It shows when the change was first built, queued and merged, and with which commit.
    It also shows when a host first deployed a commit containing the change, when the last host did, and how many hosts have it.
    A deployment counts only through its attribution entry ("Attributing a deploy to its commits").
  - The charts of times give the median and the 90th percentile, in hours or minutes as the title says.
    "Time from merge to all servers updated" runs to the last converging host that took the change.
    The wait for CI has a line at its goal of 1 hour.
  - "Pull requests removed from the merge queue" counts the reasons `conflict`, `check_failed`, `cancelled`, `pushed` and `blocked`.
  - "Recently failed checks" names the 50 checks that failed last, and whether each passes in the newest build of a merged pull request.
    That is `unknown` when no such build in the range ran the check.
  - "CI evaluation memory and time" shows the iets evaluator, with a line at nixbot's 20 GiB throttle level.

  The page keeps the pull requests and the checks of two repositories apart, also where they share a number or a name.
  The repository of a merge is that of the commits built for its batch, or else that of the head queued last under its number.
  A batch holds pull requests of one repository.

  The deployment records name commits of the repository that the servers follow.
  That can be the public copy of a repository where the pull requests are merged.
  The store does not hold which merge a commit of the copy came from, so the deployment of those merges reads `not recorded`.
  The panels on the time from merge to deployment leave them out.

  A day without an event has the value 0 in a chart that counts, and no bar in the others.
  A table or tile with nothing to show says so, and says `unknown` when its source holds no row in the range.

  A build's lane is merge queue when its branch starts with `gitea-mq/batch/`, even when it builds one pull request's head.
  Otherwise it is pull request when one of the build's rows carries a pull-request number, or its commit is a head the merge queue recorded at enqueue.
  All others are in the lane main, also a pull request's build without a number whose commit was never queued.
  The lanes read `ci_build` and `mq_event`, never `ci_attribute`.

  Each SQL chart bins its rows per 24 h from the start of the dashboard's range, not per calendar day.
  It draws bars, because a chart of one row per event draws nothing over a range of days.
  `checks.x86_64-linux.perses-lint` rejects an SQL chart that does not bin with `date_bin` from `$__from`, or that draws neither bars nor every point.
- `object-storage` ("Object storage"), selected by `bucket`: what R2 costs in this billing period and by its end, how much the buckets hold, and how many requests they had.
  - A poll that Cloudflare did not answer stores 0 for that hour.
    The tiles then take the bucket's largest value of the last three hours, and the chart "Bucket size (GiB)" shows a gap.
  - Prices and free amounts are written in the view's queries and descriptions.
    `checks.x86_64-linux.r2-usage` fails when they differ from `flake.lib.r2Usage` (`modules/nixos/r2-usage.nix`).
- `ironstar` ("ironstar"), selected by `environment`: whether the web app ironstar works right now, and whether its newest build does worse than the ones before.
  It reads the database `app`, where the collector stores what web apps report about themselves.
  - ironstar reports every minute, also when nobody visits.
    "Time since last sign of life" turns red after 3 minutes without a report.
    The other two tiles then say `no reports`; `no visitors` means that ironstar reports and nobody asked anything.
  - Only an answer with a 5xx status is an error.
    A 4xx answer, `refused` in the chart, means that the page does not exist or that the visitor may not see it.
    Health checks are not counted.
  - "Error rate by build" shows the five newest builds of the last 28 days, by when each first reported, because a build's hash has no order.
    The database keeps 30 days; a window as long as that would count an older start's whole total as new.
  - A request that never reaches ironstar is not counted, for example one that nginx answers itself.

  Before ironstar's first report the table does not exist, and each panel shows the store's error.
- `totum` ("totum"), selected by `environment`: the same for the web app totum.
  Its file is that of `ironstar` with the name replaced, which `checks.x86_64-linux.perses-config` holds, so change both.
- `requests` ("Requests"), selected by `app` and `environment`: which single requests to a web app were slow, failed or were refused.
  It reads the table `app.span` and lists the span of each request itself, without its steps and without health checks.
  - The duration of a request ends when its answer begins, so an open event stream does not count as slow.
  - Requests appear only for a build of the app that records the outcome of a request (`app.outcome`).
    For an older build the view is empty.
    A request that the visitor gave up before the answer began has no outcome either, so it is not listed.
  - `failed` and `refused` are what the app reports, and it can report them in an answer with status 200.
  - "Duration of requests" and "Slowest requests" leave out the outcome `nothing`: an agent asked totum for news and waited in vain, up to 25 seconds.
  - A click on a request opens `request-steps`.
- `request-steps` ("Request steps"), selected by the trace ID in its address: the steps of one request and how long each took.
  A click on a step shows every field stored about it.
  The field `request_id` also stands on each line about the request in the app's log on the server, which holds the whole error message; the store holds none.
  It is a view of its own because the panel `TracingGanttChart` keeps the time axis of the request before when only the trace ID changes.
  Its query selects all columns, since the store adds a column when an app first sends a field, and a query that names a missing column fails.
- `host-deployments` ("Host deployments"): which release each server runs, whether it is late, and how the latest deployments ended.
  - "Servers" gives one row per server that takes releases: whether it runs the newest release, whether it is overdue, which release it runs, since when and by which way, and why it does not take a newer one yet.
    "Waits for" shows the gate's series `vanixiets_converge_waiting_since_timestamp_seconds`; the words for its codes stand in the view, and [releasing](/development/operations/releasing/#a-server-that-does-not-take-a-release) says what to do about each.
    An always-on server is overdue when it runs an older release than one signed more than 4 hours ago, which is also the rule of the alert `ConvergenceBehind`.
    For a laptop that is behind, "Overdue" is `unknown`, since the view does not know how long it was switched on.
  - "Latest release" also gives the commits on `main` that are in no release, and whether the head of the branch `deploy` is a signed release.
  - "Failed or blocked deployments" gives the reason where a server recorded one.
    The view does not show who holds a server; the daily message of `ConvergenceHeldOrWaiting` says so.
  - "Alerts within 2 hours of a deployment" counts a deployment under "No alerts" only when alert rules were evaluated for at least 105 of those 120 minutes.
    It reads that from the rows of `devloop.look` with the source `alerts` and the subject `evaluator`.
    Where such rows are missing, a deployment without an alert counts under "No data".
  - "comin status" shows the last steps of comin, the program that takes releases on each server.
    A fetch reads as succeeded even when the branch comin follows no longer exists; only `ConvergenceBehind` shows that.

  A release can leave a server's system unchanged.
  The server then activates nothing and records only that it converged on the release.
  It counts as running that release, and "Since" is earlier than the release.

  Before anything was recorded, the numbers and tables say `unknown`, or "No data" where they list deployments.
  The view is static, so the servers are written in its queries, and the description of "Servers" names the hosts of the plan that take no releases yet.
  `checks.x86_64-linux.perses-config` fails when either differs from `flake.lib.fleetConvergence` and prints the text to put there.
  So a change to `hosts`, `enrolled` or `observeOnly` edits `dashboard-host-deployments.json` too.

The address of a view that was renamed redirects to its new one; `flake.lib.persesMovedViews` (`modules/nixos/perses.nix`) lists them.

Every reader holds read permission only, and the server runs read-only: saving, editing or deleting a view or datasource is refused.
The views reach the store only through Perses' proxy, which adds the `perses` read-only credential itself, so no store password reaches a browser.

### Granting and revoking access

Membership of `perses_users` lives in the running Kanidm, not in the repository; `modules/nixos/kanidm.nix` declares the group with no members and `overwriteMembers = false`, so a deploy keeps the members added by hand.
Change it as `idm_admin` on your own computer, in the flake's folder of a checkout, whose development shell has the client.
The [Kanidm runbook](/development/operations/identity/kanidm/#prerequisites) says how to get the password for the login prompt.

```sh
export KANIDM_URL=https://accounts.scientistexperience.net
nix develop -c kanidm login --name idm_admin
nix develop -c kanidm group add-members perses_users <account> --name idm_admin
nix develop -c kanidm group list-members perses_users --name idm_admin
```

Kanidm checks the group when a person logs in, so the person then logs in to `obs.` again; a refusal shown before the change stays until that new login.
To revoke access, remove the member and check the list:

```sh
nix develop -c kanidm group remove-members perses_users <account> --name idm_admin
nix develop -c kanidm group list-members perses_users --name idm_admin
```

Kanidm refuses the person's next login at once, but a session already open keeps working for up to 8 hours.
Perses renews a session without asking Kanidm: its refresh token lives 7 h 45 min from sign-in and the last access token issued from it 15 min more, so a removed member loses access within 8 h of the removal.
The same bound is every session's length, however active: 8 hours after signing in, Perses sends the browser through Kanidm again, which signs it back in at once while the person's Kanidm session lasts.
Restarting `perses.service` signs no one out, since its start keeps the records of who has signed in (see "Changing the views").

### The operator's fallback: the embedded dashboard

The store still serves its own embedded dashboard on the loopback listener, for the operator only; it is not on any public vhost.
Use it when `obs.` or Kanidm is down, or for a query no committed view runs.
Reach it through an SSH tunnel from the workstation:

```sh
ssh -L 4000:127.0.0.1:4000 magnetite.sciexp.internal
```

Open `http://127.0.0.1:4000/dashboard/` in a browser.
Sign in as `perses`, the read-only user, with the password from:

```sh
clan vars get magnetite greptimedb-users/perses-password
```

Type the password only here, in the tunnelled embedded dashboard; the views at `obs.` never ask for it.
Open the connection settings from the gear and set the connection database to `fleet`; the status bar then shows `fleet`.
The database selector in the Tables panel does not change where queries run.
A query run while the connection database is `public` returns no rows.

Two queries confirm data is arriving:

- PromQL, in Metrics Query: `up`
- SQL, in Table Query: `SELECT count(*) FROM fleet.up`

### Changing the views

The committed files under `modules/nixos/perses/resources/` are the only source of the views, the two datasources, the store credential's reference and the project.
Each start of `perses.service` removes everything under `/var/lib/perses/db` except `users/` and provisions exactly those files, and a deploy that changes a file restarts the service, so a view created by any other route is gone at the next start, and deleting a file deletes its view.
`users/` holds one record per person who has signed in, written by Perses at sign-in with the name and Kanidm identity only; a session whose record is missing is answered as signed out, and a record grants nothing beyond the read-only guest permissions, since the role bindings that could grant more are removed with the rest.
To change a view, edit its `dashboard-*.json` in a pull request; no program generates these files.
Edit it by hand, or in the editor of a Perses that is not read-only, such as one run locally from `pkgs.perses-bin`, and export the view as JSON into the file.
Keep only `name` and `project` under `metadata`, as in the other files.
A view reads the store only through the datasources `greptimedb-promql` and `greptimedb-sql`, both on the database `fleet`; an SQL query names each table with its database, as `"devloop"."ci_build"`, uses no `SELECT *` and no `WITH`, and a PromQL query for another database adds `{__database__="<db>"}`.
Before merging, build the lint check, which runs `percli lint` at the shipped plugins with these rules:

```sh
nix build .#checks.x86_64-linux.perses-lint -L
```

### Upgrading Perses

`pkgs/by-name/perses-bin/pin.json` holds the Perses version and the release tarballs' hashes, checked against the release's `perses_<version>_checksums.txt`.
Renovate proposes each new release and lists it on the dependency dashboard, where it waits for approval because Perses runs as a stateful service on magnetite; once approved, its post-upgrade task rewrites the pin for that version, which can also be run by hand:

```sh
nix run .#realize-pin -- perses-bin <version>
```

The plugin archives come with the release tarball, and the curated set the server loads is selected from them by name when it builds, so a release that drops a curated plugin or ships two archives of one fails that build.
Before merging an upgrade, build the package and the two checks:

```sh
nix build .#packages.x86_64-linux.perses-bin -L
nix build .#checks.x86_64-linux.perses-lint -L
nix build .#checks.x86_64-linux.perses-config -L
```

Then run the container test on magnetite, which has no `/dev/kvm` and runs it as an nspawn container, from a checkout of the upgrade's commit there:

```sh
nix build .#vmTests.x86_64-linux.perses-greptimedb -L
```

A lint behaviour or a configuration key that changed with the release fails `perses-lint` or `perses-config` first; the container test exercises login, the read-only refusals and every committed query against a real store.

## Subscribing to fleet-alerts

Alerts and failure notices go to the ntfy topic `fleet-alerts` at `https://ntfy.sciexp.internal/fleet-alerts`.
`ntfy.sciexp.internal` resolves through either mesh name service, cinnabar's and magnetite's dnsmasq, and from the hosts file of every NixOS and darwin member, and listens on cinnabar's mesh address, so a subscriber there must be a tincr member.
caddy serves it with a certificate from its internal CA, so a subscriber must also trust caddy's root certificate.
The root certificate is the public value of cinnabar's clan vars `caddy-root-ca`, committed at `vars/per-machine/cinnabar/caddy-root-ca/root.crt/value` (`CN=Caddy Local Authority - 2026 ECC Root`, SHA-256 fingerprint `7E:78:F6:7C:83:BD:DC:81:51:FF:EB:8F:82:1A:68:5D:02:89:9F:93:27:33:7F:9B:F2:41:9B:F9:3B:AA:2E:82`); caddy loads it from the deployed vars (see "Caddy's root certificate"), and the copy caddy stored before it did so is `/var/lib/caddy/.local/share/caddy/pki/authorities/local/root.crt`.
Before installing it anywhere, check that the committed file is still the one caddy holds:

```sh
openssl x509 -in vars/per-machine/cinnabar/caddy-root-ca/root.crt/value -noout -fingerprint -sha256
ssh cinnabar.sciexp.internal 'sudo cat /var/lib/caddy/.local/share/caddy/pki/authorities/local/root.crt' | openssl x509 -noout -fingerprint -sha256
```

The two fingerprints must match.

On macOS, a darwin host that enables `services.fleet-services-trust` installs the certificate into the System keychain at activation.
On a Mac without it, install it by hand:

```sh
sudo security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain vars/per-machine/cinnabar/caddy-root-ca/root.crt/value
```

Then open `https://ntfy.sciexp.internal/fleet-alerts` in a browser, allow notifications, and keep the tab open.
The server configures no web push, so a browser shows notifications only while the page is open.

On Android, the phone reaches ntfy once it is a tincr member through tincapp, at the server `https://ntfy.sciexp.internal`; tincapp hands the phone both mesh name servers from its rendered `network.conf`.
Copy `vars/per-machine/cinnabar/caddy-root-ca/root.crt/value` to the phone as `caddy-root-ca.crt`, and install it as a CA certificate under Settings, in Encryption & credentials → Install a certificate → CA certificate; the menus above that entry differ between Android versions.

Firefox for Android ignores CA certificates that a person installed until its own setting allows them.
In Firefox, open Settings → About Firefox and tap the logo five times.
Then go back to Settings and turn on Secret Settings → Use third party CA certificates.

Install the ntfy app from F-Droid or Google Play, and in it add a subscription to topic `fleet-alerts` on the phone's server (use another server, not `ntfy.sh`).
Do not accept the app's offer to trust the server's certificate ("Your connection is not private"): the app then pins that exact leaf certificate and trusts nothing else for the server, and caddy replaces the leaf every 12 hours, so the subscription fails with "Certificate fingerprint mismatch" at the next renewal.
With caddy's root installed as a CA certificate, the app needs no pin; if one exists, delete the server's entry under the app's Settings → Advanced → Trusted certificates.
Nothing reaches the phone until the app holds this subscription.
The server sets no `upstream-base-url`, so iOS clients receive no instant push; this runbook supports Android and browser subscribers.

To check a new subscription, post one test message to `fleet-alerts` as root on magnetite or cinnabar; its `[TEST]` title is not a `FIRING`, and the alert budget counts only the evaluator's state and `failed.log`, so it costs nothing:

```sh
sudo NTFY_TOKEN_FILE=/run/secrets/vars/shared/ntfy-alerter/token "$(command -v ntfy-send)" "phone delivery check" fleet-alerts -H "Title: [TEST] phone delivery check"
```

The phone should show it within seconds.

From the repository root on any mesh host, poll recent messages:

```sh
curl -s --cacert vars/per-machine/cinnabar/caddy-root-ca/root.crt/value 'https://ntfy.sciexp.internal/fleet-alerts/json?poll=1&since=1h' | jq -c '{time, title, priority, message}'
```

`--cacert` makes curl accept only a chain to caddy's root, whatever the host's own trust store holds; outside the repository, pass a copy of that file.
Do not replace it with `-k`, which accepts any server answering for `ntfy.sciexp.internal`; `ntfy-send` verifies against the same root, which its closure carries.
ntfy keeps each topic's messages on disk for a week, so they survive ntfy restarts and a poll or a reconnecting phone sees at most the last week.

## Caddy's root certificate

caddy's local authority on cinnabar signs `ntfy.sciexp.internal`'s certificate under a root that is cinnabar's clan vars `caddy-root-ca`.
Its `root.crt` is public, committed at `vars/per-machine/cinnabar/caddy-root-ca/root.crt/value`, and its `root.key` is secret, deployed to `/run/secrets/vars/per-machine/cinnabar/caddy-root-ca/root.key` with owner `caddy` and mode `0400`.
caddy loads both through its `pki` global option, set by `modules/nixos/caddy-local-root.nix`, and cinnabar's build-time check `caddy-root-from-vars` fails if caddy's adapted configuration names other files or if the root's fingerprint differs from the one recorded in `modules/machines/nixos/cinnabar/caddy-root-ca.nix`.
Every client reads the same file: `ntfy-send` carries it in its closure as a store path, and `services.fleet-services-trust` installs it into a darwin host's System keychain.

### How the root certificate was imported

The root and key are the ones caddy generated on 2026-01-27.
The operator (crs58) imported them on 2026-11-08 at 15:43:24Z, piping each file from caddy's storage on cinnabar into `CLAN_NO_COMMIT=1 clan vars set cinnabar caddy-root-ca/<file>`, with `TMPDIR` on a RAM disk that was detached afterwards, so the key's clear text reached no disk.
The imported root is `CN=Caddy Local Authority - 2026 ECC Root`, SHA-256 fingerprint `7E:78:F6:7C:83:BD:DC:81:51:FF:EB:8F:82:1A:68:5D:02:89:9F:93:27:33:7F:9B:F2:41:9B:F9:3B:AA:2E:82`, valid until 2035-12-06 14:29:17 GMT.
The key's readers are cinnabar and the sops group `custodians`, which holds the root keys and the recovery key.
`clan vars generate` cannot mint them: the generator's script only fails, and a generator whose files exist counts as current.
Never run `clan vars generate` with `--regenerate` on `caddy-root-ca`; replace its files only with `clan vars set`, as the rotation below does.

The key in the repository is a security trade-off.
It is sops-encrypted to cinnabar's age key and to the keys of `custodians`, so every clone and the forge have an encrypted copy.
Whoever holds one of those private keys, or root on cinnabar, can sign a certificate that every `ntfy.sciexp.internal` client trusts.
The alternative was worse: a reinstall of cinnabar without the key would mint a root no client trusts, the operator's phone included.
The holder of the root and recovery keys already holds root on cinnabar, and nobody else is a recipient.
A reader added to the var gets the same power.

### After a reinstall of cinnabar

Deploy cinnabar; the vars restore the root:

```sh
clan machines update cinnabar --target-host root@49.13.68.78
```

The deploy writes `root.key` from the vars and caddy loads the root from them, so caddy serves the same root; with empty storage it issues a new intermediate under it.
Then check the served chain from a mesh host at the repository root, and run the weekly check once by hand on cinnabar:

```sh
openssl s_client -connect ntfy.sciexp.internal:443 -servername ntfy.sciexp.internal -CAfile vars/per-machine/cinnabar/caddy-root-ca/root.crt/value -verify_return_error </dev/null
ssh root@cinnabar.sciexp.internal 'systemctl start caddy-root-check; journalctl -u caddy-root-check -n 3 --no-pager -o cat'
```

`Verify return code: 0 (ok)` and the line `caddy-root-check: served chain verifies against root 7E:78:…:2E:82, expires Dec  6 14:29:17 2035 GMT` mean every client trusts cinnabar again.

### When caddy-root-check fails

`caddy-root-check.timer` runs `caddy-root-check.service` on cinnabar every Monday at 14:00 UTC.
The service reads the chain caddy serves for `ntfy.sciexp.internal` on `ntfy.sciexp.internal:443`, verifies it against the store copy of `root.crt`, and requires the root to stay valid for at least 180 more days; on success it logs `caddy-root-check: served chain verifies against root <fingerprint>, expires <notAfter>`.
A failure posts `FAILED caddy-root-check.service on cinnabar`; `sudo journalctl -u caddy-root-check -n 20 --no-pager` on cinnabar shows one of two messages.

- `caddy-root-check: the chain served for ntfy.sciexp.internal does not verify against <bundle>`: whatever answers on `ntfy.sciexp.internal:443` serves a chain that does not end at the repository's root, such as a caddy that has minted its own root, a stale intermediate, or another server.
  Every `ntfy-send` refuses the same chain, so every post on every host stops, this `FAILED` notice included, and the report is the external watch's down email about 15 minutes after the dead-man's last accepted ping, with nothing new on `fleet-alerts`.
  On cinnabar, compare `curl -s localhost:2019/config/apps/pki` with the vars' paths and read `sudo journalctl -u caddy --since -1h --no-pager` for the PKI app's errors; deploying cinnabar from `origin/main` restores the configured root.
- `caddy-root-check: caddy's root expires <notAfter>, within <days> days`: the root expires within 180 days; rotate it as below.
  The unit stays failed until the rotation, with a notice at every weekly run.

caddy stops its local authority once the root has less than the 7-day intermediate lifetime left, from 2035-11-29 14:29:17Z, so after that date no certificate is issued for ntfy and every post stops; the check fails from its first run after 2035-06-09 14:29:17Z, 180 days before the root's expiry.

### Rotating Caddy's root certificate

Rotate before 2035-06-09, or as soon as `caddy-root-check` reports the root's expiry.
Every step is the operator's, and each merge lands through a pull request; run every `clan vars set` with `CLAN_NO_COMMIT=1` from the repository root, and the one that sets the key with `TMPDIR` on a RAM disk, as the import did.

1. On cinnabar, in a directory only root reads, generate a P-256 key and a self-signed root with RV's extensions, valid 3600 days and named as caddy's own template names a root:

   ```sh
   ssh root@cinnabar.sciexp.internal 'bash -s' <<'EOS'
   umask 077
   d=/root/caddy-root-rotation; mkdir -m 700 "$d"; cd "$d"
   nix shell nixpkgs#openssl -c bash -c '
     openssl ecparam -name prime256v1 -genkey -noout -out root.key
     openssl req -x509 -new -key root.key -sha256 -days 3600 \
       -subj "/CN=Caddy Local Authority - $(date -u +%Y) ECC Root" \
       -addext "basicConstraints=critical,CA:TRUE,pathlen:1" \
       -addext "keyUsage=critical,keyCertSign,cRLSign" -out root.crt
     openssl x509 -in root.crt -noout -subject -enddate -fingerprint -sha256'
   EOS
   ```

2. Set RV to the old root followed by the new one; caddy keeps using the first certificate and the unchanged key:

   ```sh
   { cat vars/per-machine/cinnabar/caddy-root-ca/root.crt/value; ssh root@cinnabar.sciexp.internal 'cat /root/caddy-root-rotation/root.crt'; } \
     | CLAN_NO_COMMIT=1 clan vars set cinnabar caddy-root-ca/root.crt
   ```

   Merge, then deploy every running host, magnetite, cinnabar, pyrite and stibnite, as "Deploying cinnabar and pyrite" describes, reading every post since each deploy's start; install the new root on the phone by hand beside the old one.

3. Set `root.key` to the new key and RV to the new root followed by the old one, and set `vanixiets.caddyLocalRoot.fingerprint` in `modules/machines/nixos/cinnabar/caddy-root-ca.nix` to the new root's fingerprint from step 1:

   ```sh
   ssh root@cinnabar.sciexp.internal 'cat /root/caddy-root-rotation/root.key' | CLAN_NO_COMMIT=1 clan vars set cinnabar caddy-root-ca/root.key
   { ssh root@cinnabar.sciexp.internal 'cat /root/caddy-root-rotation/root.crt'; openssl x509 -in vars/per-machine/cinnabar/caddy-root-ca/root.crt/value; } \
     | CLAN_NO_COMMIT=1 clan vars set cinnabar caddy-root-ca/root.crt
   ```

   `openssl x509` prints only the file's first certificate, the old root.
   Merge, and before deploying cinnabar move caddy's stored intermediate aside, so caddy issues one under the new root instead of loading the old one; then deploy cinnabar:

   ```sh
   ssh root@cinnabar.sciexp.internal 'mkdir -m 700 /root/caddy-intermediate-old && mv /var/lib/caddy/.local/share/caddy/pki/authorities/local/intermediate.{crt,key} /root/caddy-intermediate-old/'
   clan machines update cinnabar --target-host root@49.13.68.78
   ```

   caddy refuses a key that does not match RV's first certificate, so a step 3 with the two certificates out of order fails caddy's reload and leaves the old root serving.

4. Run `caddy-root-check` by hand, verify the served chain against the new root alone from the repository root, and post one message from each host, running the last line on each:

   ```sh
   ssh root@cinnabar.sciexp.internal 'systemctl start caddy-root-check; journalctl -u caddy-root-check -n 3 --no-pager -o cat'
   openssl x509 -in vars/per-machine/cinnabar/caddy-root-ca/root.crt/value -out "$TMPDIR/new-root.crt"
   openssl s_client -connect ntfy.sciexp.internal:443 -servername ntfy.sciexp.internal -CAfile "$TMPDIR/new-root.crt" -verify_return_error </dev/null
   sudo NTFY_TOKEN_FILE=/run/secrets/vars/shared/ntfy-alerter/token "$(command -v ntfy-send)" "rotation check $(hostname -s)" fleet-acceptance
   ```

   caddy's leaf for `ntfy.sciexp.internal` lives 12 hours and is stored with the intermediate that signed it, so caddy can still serve a chain to the old root after step 3, which `caddy-root-check` against the two-root RV does not tell apart; only the read against the new root alone shows the switch.
   If it does not verify, wait for the leaf's renewal and read again.

5. Only after step 4's read verifies, set RV to the new root alone, merge, and deploy every running host again:

   ```sh
   openssl x509 -in vars/per-machine/cinnabar/caddy-root-ca/root.crt/value | CLAN_NO_COMMIT=1 clan vars set cinnabar caddy-root-ca/root.crt
   ```

   Stored leaves are not moved.
   After this deploy, remove `/root/caddy-root-rotation` and `/root/caddy-intermediate-old` on cinnabar.

`services.fleet-services-trust` imports the root into a darwin host's System keychain by its common name; whether it imports both certificates of the overlap is checked at the first rotation, and it affects only browsers on darwin, not any `ntfy.sciexp.internal` client.

## Logs of web requests

Two web servers log the requests for our sites: Caddy on cinnabar, for the sites inside the mesh, and nginx on magnetite, which also answers Caddy for the sites that run there.
The part of an address after its `?` can hold private words, such as what a reader typed or the code of a sign-in.
So in the lines for requests, both servers log an address only up to the first `?` or `#`.
The time, the client's address, the method, the path and the status are kept.
nginx's lines also have the `Referer`, cut in the same way, and the name of the browser; Caddy's have no headers at all, because programs also send keys and the text of messages in them.
`modules/nixos/caddy-logs.nix` and `modules/nixos/nginx-logs.nix` set this.

| Log | Where | Kept for |
|---|---|---|
| Caddy, each request for a site | cinnabar, `/var/log/caddy/access-<name of the site>.log`; the earlier days beside it, compressed | 30 days |
| Caddy, each request that it could not answer, for example because nginx was down | cinnabar, `journalctl -u caddy` | as long as the journal |
| nginx, each request | magnetite, `journalctl -u nginx` | as long as the journal |
| nginx, errors | magnetite, `journalctl -u nginx` | as long as the journal |

Some sites are not logged, such as the front page and the files beside totum's questions, because nobody needs a record of who visits the front page, and whoever knows the address of a file can open it.

Caddy begins a new file for a site each midnight (UTC), and `systemd-tmpfiles-clean.timer` removes each file that was last written more than 30 days ago, also those of a site that no longer exists.
A line can stay longer, up to 60 days, on a site that is rarely visited: if Caddy restarts on the day of a visit and nobody asks for the site again that day, its file stays in use until the next visit.
cinnabar also makes snapshots of its disk, and they keep a removed file for up to another month.

nginx's error lines have no format that could be set, and each of them contains the whole request and `Referer`, with what follows the `?`.
nginx writes one whenever the program behind a site does not answer in time.
The servers of ironstar, totum, the books and the sign-in server Rauthy leave these lines out with `error_log stderr crit`.
For ironstar, totum and the books, the status 502 or 504 in the line of the request still shows such a failure; nginx logs no requests for Rauthy.
For magnetite's other sites, such as nixbot, Gitea and Kanidm, they are still written.

## Reading alerts

An alert's title is `[FIRING] <alert> <host>` or `[RESOLVED] <alert> <host>`; an alert that carries no host, such as `RuleSignalMissing` for a whole selector, `AlertBudgetExceeded`, `WeeklyPipelineTest` or `PullRequestQueueWaitBurn`, has no host in its title, and `StoreQueryFailing` names the database that stopped answering in the host's place, as in `[FIRING] StoreQueryFailing devloop`.
Its priority follows the rule's severity: `high` for `critical`, `default` for `warning`, `low` for `info`.

Some alerts are for the agents that work on the fleet and do not go to a person's phone: those of a rule with `audience = "agents"` in `modules/nixos/fleet-alert/rules.nix`.
When such a rule fires, nothing is posted; the alert is a row in the table `devloop.alert_event`.
`just obs agent-alerts` lists these alerts (`modules/nixos/README.md`, "Alerts for agents").
It is posted to a person once, when it has been open for the rule's `tellPersonAfter`, 24 hours unless the rule sets another time, or as soon as the rule's second query, `tellNow`, returns a result.
It is also posted when it has ended and begun again so often that it began more than six times within `tellPersonAfter`.
The same holds when its row is still missing from the table 15 minutes after it began, because then no agent can see it.
All alerts whose rows are missing share one post, which says from when to when the telemetry store did not answer.
The end of such an alert is posted only if the alert itself was, and 30 minutes late, so that no end is posted for a condition that comes back within that time.

`NixStoreStillFull` is the one message about the disk of `/nix` on magnetite below 95 %.
Above 85 % that server cleans its store by itself (`modules/nixos/README.md`, "When the store's disk fills").
The alert fires when that has not brought the disk to 80 % within 20 minutes, or at once when the clean-up ends and did not help.
It says which limit is closer, the dataset's own quota or the size of the pool, how much is left and what the clean-up did.
It is sent once and stays open until the disk is at 80 % or less.
When more than three clean-ups helped within a day, `NixStoreReliefOften` fires, which is an alert for agents.

`RestartChangesSystem` fires when, for 20 minutes, a NixOS host has run another system than its system profile names.
A restart would then change what the host runs, so do not restart it.
`start-up-probe` writes `vanixiets_restart_changes_system` every minute, and writes 0 while a hold is active or a rollback watcher runs.
It does not read the boot loader's entry.
Compare `readlink -f /run/current-system` with `readlink -f /nix/var/nix/profiles/system`.
Then read `/var/log/deploy-record.jsonl` and the log of the last watcher, `journalctl -u 'fleet-deploy-watch-*'`.
If the running system is right, the next release puts this in order, or run `just host update-ask <host>`.

When more than 3 instances of one rule fire or end at once, they share one post.
Its title ends with their number, as in `[FIRING] SystemdUnitFailed magnetite (7)`, and its text has the first 5, or for a `critical` rule all names that fit.
When ntfy refuses the text of an alert 3 times, a post that names only the rule takes its place.

An alert fires after its condition has held on every evaluation for the rule's `for`, and resolves after the condition has been absent for 5 minutes of unfrozen evaluations.
Time spent frozen does not count as absence: after the store stopped answering on an alert's database, or after a host's silence, an alert resolves only 5 minutes after the first unfrozen evaluation that no longer sees its condition.
A `critical` alert that stays firing is posted again once every 24 hours; a `warning` alert is never posted again while it fires; an `info` alert posts a `RESOLVED` only where its rule has a text for it, as `MainTextFindings` does.
`HostMemoryPressure` and `HostOOMKill` messages end with the host's three largest executables by resident memory, its ZFS ARC size and its swap used; resident memory omits swapped-out pages, so the ranking cannot see what sits in swap.

| Alert | Severity | What it means | What to do |
|---|---|---|---|
| `HostMemoryPressure` | warning | for 5 min, available memory plus reclaimable ARC was below 10% of memory, or swap was over 85% used | read the attribution in the message, then `systemctl status` the top executable's unit; on magnetite the nixbot evaluator is usually the cause |
| `HostOOMKill` | critical | the kernel OOM killer killed a process in the last 10 min | `sudo journalctl -k -g 'Killed process' --since -15min` on the host, then the owning unit's status |
| `ZfsPoolUnhealthy` | critical | a ZFS pool has been in a state other than `online` for 1 min | `zpool status -x` on the host; replace or reattach the failed device before anything else |
| `ZfsPoolErrors` | warning | for 10 min, a ZFS pool listed data errors (`vanixiets_zpool_data_errors`, the pool's `error_count` in `zpool status -j`) or its vdevs counted read, write or checksum errors (`vanixiets_zpool_device_errors`, their sum). `zpool-probe` writes both every minute, per `host_name` and `zpool`. The pool's state can stay `online` meanwhile, so `ZfsPoolUnhealthy` does not see it. Every collecting NixOS host is expected to report it | on the host `zpool status -v <zpool>`, which lists the files a data error affects and the device that counted an error. Restore or delete the listed files, then run `zpool scrub <zpool>`. The "ZFS pool errors" and "Time since last ZFS scrub" panels of `host-health` show when the errors appeared and when the last scrub ended |
| `ZfsPoolCapacityWarn` | warning | for 30 min, a ZFS pool's allocated bytes were over 75% of its size (`vanixiets_zpool_capacity_ratio`, which `zpool-probe` writes every minute from `zpool list -Hp`, per `host_name` and `zpool`); every collecting NixOS host is expected to report it | on the host `zpool list` and `zfs list -o space -r <zpool>` for the datasets, snapshots and reservations that hold the pool, and the "ZFS pool usage" panel of `host-health` for its history. Delete snapshots or data, or lower a quota or reservation through a pull request, before it reaches 85% |
| `ZfsPoolCapacityCritical` | critical | for 10 min, a ZFS pool was over 85% allocated by the same ratio | the same, then free space at once: once the pool is full, every dataset without unwritten reservation left fails writes, the nix store among them |
| `ZfsDatasetQuotaFilling` | warning | for 15 min, the USED of a dataset whose `quota` is set locally, its children and snapshots included, was over 85% of that quota. That is `vanixiets_zfs_dataset_used_bytes` over `vanixiets_zfs_dataset_quota_bytes`, written by `zpool-probe`, per `host_name` and `dataset`. No host is expected to report it, since a host without a quota writes none | on the host `zfs list -o space -r <dataset>` for the children and snapshots that hold it, and the "ZFS dataset quota usage" panel of `host-health`; delete snapshots, prune the container engine's images, or raise the quota through a pull request |
| `FilesystemFillingWarn` | warning | for 15 min, a ZFS mountpoint's used bytes were over 85% of its size (`system_filesystem_usage_bytes{state="used"}` over the sum of its states, per `host_name` and `mountpoint`) | `zfs list -o name,used,avail,quota,reservation` on the host for the dataset behind the message's `mountpoint`; free space or raise the quota through a pull request before it reaches 95% |
| `FilesystemFull` | critical | for 5 min, a ZFS mountpoint was over 95% full by the same ratio | the same `zfs list` on the host, then free space at once: a full dataset fails writes, and on magnetite `/var/lib/greptimedb` holds the store's WAL |
| `NvmeCriticalWarning` | critical | an NVMe controller reports a non-zero `smartctl_device_critical_warning_total`, posted at its first evaluation (`for` 0s); only hosts with `smartDevices`, pyrite, are expected to report it | on the host, `sudo smartctl -H -A /dev/nvme0` to read which warning bit is set; back up the host's data before anything else |
| `NvmeWearHigh` | warning | for 1 h, an NVMe disk's `smartctl_device_percentage_used_total` was over 90% of its rated endurance | `sudo smartctl -A /dev/nvme0` on the host for `Percentage Used` and media errors; plan the disk's replacement |
| `SystemdUnitRestartLoop` | warning | a unit restarted more than 5 times in 15 min | `systemctl status <unit>` and `sudo journalctl -u <unit> -n 100 --no-pager`; the notifier caps its own messages, so this alert is the one that shows the loop |
| `SystemdUnitFailed` | warning | a unit the collector watches (`systemdUnits` in `modules/clan/services/otel-collector/schema.nix`), other than one that host itself notifies, has been failed for 5 min | `systemctl status <unit>`; a unit in the host's own `notifiedUnits` reports through a `FAILED` notice instead, and the same unit on a host that does not notify it reports through this alert; a failed `observability-notify@<unit>.service.service` means the notice about `<unit>` was never posted, so read that instance's journal, check `<unit>` itself, then `sudo systemctl reset-failed` the instance to resolve the alert; a switch also runs `reset-failed`, so an instance that failed during a deploy is cleared before the 5 min pass and its notice is never posted |
| `LocalExporterDown` | warning | a loopback exporter the collector scrapes, job `node` or `smartctl`, has been down for 10 min, so the rules that read it are blind; at acceptance it fired about 10 min after the node exporter stopped | the message's `job` label names it; for `node`, `sudo systemctl restart prometheus-node-exporter`, then check `up{job="node"}` in the dashboard |
| `WeeklyPipelineTest` | info | the weekly test: it fires once each Monday between 09:00 and 09:05 New York time | nothing; its absence on a Monday morning means the path from the store to the phone is broken |
| `PullRequestQueueWaitBurn` | warning | for 1 h, at least 10 pull-request builds that started finished their first attempt in the trailing 24 h and more than 10% of those first attempts waited over 1 h from creation to start | list the slow builds and follow "When PullRequestQueueWaitBurn fires" under "Querying devloop" |
| `StoreQueryFailing` | critical | the store has not answered the evaluator's queries on one database for 3 min; the message names the database, there is one instance per failing database, and only that database's alerts are frozen meanwhile, so a `devloop` failure leaves the `fleet` alerts working | `systemctl status greptimedb greptimedb-schema` and `sudo journalctl -u greptimedb -n 100 --no-pager` on magnetite, and `sudo journalctl -u fleet-alert -n 20 --no-pager`, which names the failed database; for `devloop` alone, also `just obs sql devloop 'SHOW TABLES'` under "Querying devloop"; starting the store also starts `greptimedb-schema` again; that database's alerts resume when the store answers it |
| `RuleSignalMissing` | warning | a rule's input series has been absent for 30 min while its expected host reports memory, so the rule can no longer fire; the message's `rule` and `selector` labels name both | find the metric's producer: the collector config, the node exporter, or a renamed metric in a dependency update |
| `RuleSignalMissing <host>` | warning | an always-on host (`alwaysOn` in `flake.lib.observabilityHosts`: magnetite and cinnabar) has sent no memory signal for about 15 min while the store answers, with selector `system_memory_usage_bytes`: a query still returns the last sample for the store's 5-min lookback, and the evaluator then counts 10 min (14 min 33 s after the last sample at acceptance); that host's alerts are frozen meanwhile | first that host's collector, `systemctl status opentelemetry-collector` and `sudo journalctl -u opentelemetry-collector -n 100 --no-pager`, then its export path to magnetite's ingress and the store; that host's `FAILED otel-envelope.service` notice, if one arrived, names the cause |
| `AlertEvaluatorSilent` | critical | cinnabar's dead-man saw no heartbeat on `fleet-heartbeat` for 10 min; it runs every 5 min, so it fires up to 15 min after the evaluator stops (14 min 28 s at acceptance) and resolves within about 5 min of its return (4 min 12 s) | on magnetite `systemctl status fleet-alert.timer fleet-alert.service` and `sudo journalctl -u fleet-alert -n 50 --no-pager`; also check magnetite is up and on the mesh |
| `AlertBudgetExceeded` | none, posted at `default` | more than 10 `FIRING` messages, or more than 3 for stibnite or for pyrite, were posted in 24 hours | the alerts have become noise; read the 24 hours of `fleet-alerts` and tune the rule that dominates, through a pull request |
| `LaunchdJobNotRunning` | warning | for 10 min, a kept-alive launchd job (`launchdKeptAlive` in `schema.nix`: `dnscrypt-proxy`, `nix-daemon`, `nix-grpc-daemon`, `otelcol`, `otelcol-process`, `prometheus-node-exporter`, each under `org.nixos.`) was not running, or an allow-listed job was not loaded; only darwin hosts, stibnite, are expected to report it | on stibnite `sudo launchctl print system/<label>` and the job's log, then "Clearing a crashed kept-alive job" under "The darwin agent on stibnite"; a job that is not loaded needs an activation |
| `LaunchdJobFailed` | warning | for 5 min, an allow-listed launchd job's last exit code was not 0, and for a kept-alive job also its launch count rose in the last 30 min; -1 means the job ended without an exit code for a reason other than launchd's idle reclaim, as a signal kill does; a job in the host's own `notifiedUnits`, such as `org.nixos.otel-envelope`, is excluded there, because it posts its own `FAILED` notice, and the same job on a host that does not notify it is reported | on stibnite `sudo launchctl print system/<label>` for `last exit code` and `last exit reason`, and the job's log; a calendar job such as `harmonia-gc` keeps it firing until its next clean run; a kept-alive job's instance resolves about 35 min after launchd relaunched it, see "Clearing a crashed kept-alive job" |
| `LaunchdJobRestartLoop` | warning | a launchd job launched more than 5 times in 15 min | the job's log on stibnite; launchd relaunches a kept-alive job about 10 s after each exit |
| `NixDaemonWorkerStuck` | warning | a nix-daemon worker that has a child process, a builder or a `__build-remote` hook, has been running for over 4 h (`nix_daemon_busy_worker_age_seconds`, which the darwin host probe and `nix-daemon-probe` on NixOS write every minute, per `host_name`); Nix bounds no worker's life, so a worker whose client stopped reading its stderr blocks forever, holding its store-path locks; idle connections, such as nixd's or nix-grpc-daemon's, have no child and do not count; every collecting host is expected to report it | find the worker and its client and kill the stalled client first, see "Clearing a stuck nix-daemon worker" |
| `HostProbeStale` | warning | for 10 min, a textfile of a host's probe was over 300 s old, or node_exporter could not read it, so the values it writes are stale and the rules reading them are blind: on stibnite the launchd and SMART values of the darwin rules, on every NixOS host the pool capacity of `zpool-probe` | on stibnite `sudo launchctl print system/org.nixos.otel-host-probe` and `/var/lib/prometheus-node-exporter/otel-host-probe.log`; its time while stibnite sleeps does not count, because a pending alert restarts its clock when the host reports again; on a NixOS host the message's `file` names the textfile in `/run/node-exporter-textfile`, so for `zpool.prom` read `systemctl status zpool-probe.timer zpool-probe.service` and `sudo journalctl -u zpool-probe -n 20 --no-pager`; a NixOS host's activation removes every `.prom` file there that no writer in `vanixiets.nodeExporter.textfileWriters` writes, so a file a deploy retired does not fire it |
| `PostgresqlCollationDrift` | warning | for 10 min, a PostgreSQL database's recorded collation version (`datcollversion`, where one is recorded) differed from the one the host's glibc provides, so its text indexes may be stale; the message's `datname` names the database and `collversion_recorded` and `collversion_actual` the versions, one instance per database; a parked service's database (`vanixiets.postgresqlCollation.parkedDatabases`) is not reported | on the host, for each named database, `sudo -u postgres psql -d <db> -c 'REINDEX DATABASE "<db>"' -c 'ALTER DATABASE "<db>" REFRESH COLLATION VERSION'`; reindex first, because the refresh alone only silences the drift |
| `OmnigraphNotServing` | warning | for 5 min, `omnigraph-probe` found `omnigraph-server` not ready (`vanixiets_omnigraph_ready` 0, whether `/readyz` answered not ready or nothing answered) or serving a blocked graph (`vanixiets_omnigraph_graphs{state="blocked"}` above 0); a start that serves within 5 min is not reported, and a start of magnetite's server over its R2 root takes about 4 min 50 s, so a slow one can fire it | on the host `systemctl status omnigraph-server` and `sudo journalctl -u omnigraph-server -n 100 --no-pager`, then "When OmnigraphNotServing fires" in [the OmniGraph runbook](/development/operations/omnigraph/) |
| `FleetRecordsStale` | warning | for 10 min, the last successful run of `fleet-records` was more than 1 h old, so the pages that show alerts and deploys stand still. It is also seen when the timer does not run | on magnetite `sudo journalctl -u fleet-records -n 40 --no-pager` names the source or the rule that it could not read; without lines, `systemctl status fleet-records.timer` |
| `OmnigraphBackupStale` | warning | for 10 min, the last successful nightly backup of a local omnigraph root (`vanixiets_omnigraph_backup_last_success_timestamp_seconds`, stamped by `restic-backups-omnigraph` and republished every minute by `omnigraph-backup-metric`) was more than 36 h old, so one missed night fires it about 12 h later; a host that never completed a backup ages from the publisher's first run; only hosts whose row notifies `restic-backups-omnigraph`, which `vanixiets.omnigraphBackup.enable` requires, are expected to report the stamp, and no host has the backup on yet | on the host `systemctl status restic-backups-omnigraph.timer restic-backups-omnigraph.service` and `sudo journalctl -u restic-backups-omnigraph -n 100 --no-pager`, then "When OmnigraphBackupStale fires" in [the OmniGraph runbook](/development/operations/omnigraph/) |
| `ConvergenceBehind` | warning | for 10 min, a host that follows releases ran a system older than the newest release it should have by now, with no hold and no wait to explain it; a release counts once it is older than the host's holding time, 4 h, or 24 h of reporting for a laptop, by the release's commit time, so a signing clock that is ahead delays the alert by as much and one that is behind brings it forward; a release whose build is not stored within 30 days stays the target, and the value says that the host may run it already | on the host `sudo comin status` and `/var/log/fleet-converge-gate.log` |
| `ConvergenceHeldOrWaiting` | info | daily at 09:00 New York time: the hosts that take no release, each held, waiting for a push deploy or waiting for its machine key | a hold ends at the time shown, or [earlier](/development/operations/releasing/#end-a-hold); a push deploy is `just host update-ask <host>`; [Releasing to the servers](/development/operations/releasing/) covers each wait |
| `HandDeployUnfinished` | warning | the hold of a deploy by hand (`just host update-ask`) stands for over 3 h, neither released nor expired, so the host takes no release and no other deploy. One instance per host and hold, on every host with a deploy record, posted at its first evaluation after the 3 h (`for` 0s). Its labels name host, hold and person, and its value gives the release command and whether that deploy has switched the server. A line whose hold id, host or person has not the form our programs write is posted without a command and without that text. A silent host does not freeze it (`storedEvents`). It resolves when the hold is released or expires, 24 h after it was set | ask that person whether the run still goes on; only once it is known to have ended, [release the hold](/development/operations/releasing/#a-deploy-by-hand-that-never-ended) |
| `ConvergenceWaitingForKey` | warning | a host refuses a release that names a machine key it does not hold, posted at its first evaluation (`for` 0s). It resolves about 5 min after the host's next convergence line; no hold or deploy ends it | if the key was replaced on purpose, run `just host update-ask <host>` with a root key. That installs the key the release names. Otherwise find who changed `sops/machines/<host>/key.json` |
| `ReleaseAwaited` | info | daily at 09:00 New York time: how many merges to `main` no release contains, and the commit time of the oldest, from the newest `deploy_head` row of the last day; nothing before the first release, and nothing when every merge is released | `just release`, or nothing when the wait is intended |
| `DeployHeadUnverified` | warning | for 10 min, the newest head of the branch `deploy` that magnetite read was no release signed by a steering key; hosts refuse such a commit themselves | nothing at once: the next `just release` goes on top of the commit and ends this; if it is still there or back after that release, the branch's commits on GitHub and your GitHub security log; never move the branch back; after adding a steering key, deploy magnetite |
| `SshLoginWithUndeclaredKey` | critical | a collecting NixOS host's sshd accepted a login, received by the store in the last 12 h, by a method other than a public key or with a key the declared set does not hold for that host and account; one instance per host, account, key type, fingerprint and method, posted at its first evaluation (`for` 0s), whose labels name them and whose value gives the number of logins, the first and last time and the source addresses; a row whose account or key is null, as an `unparsed` row's are, fires with `null` labels; Gitea's account on magnetite is not judged by a public key; it resolves 12 h after the last such row arrived; it judges rows already stored (`storedEvents`), so unlike other host alerts it is not frozen while the host reports no host memory | see "When SshLoginWithUndeclaredKey fires" under "Accepted SSH logins" |
| `TernAttachWithUndeclaredKey` | critical | Tern on a collecting NixOS session host opened a session, received by the store in the last 12 h, for a key `flake.lib.tern.attachEnvelope` does not hold for that host and account, or wrote a login line the collector could not take apart; one instance per host, account, fingerprint and method, posted at its first evaluation |
| `SshLoginRecordSilent` | warning | for 1 h, a collecting NixOS host sent host memory in the last 24 h and the store received no `login_event` row from it in that time, so its logins are not being judged: the receiver stopped, its unit was renamed, or sshd no longer begins the line with `Accepted `; a host that is switched off sends no memory and does not fire. Read the post as: no login was seen from that host in 24 hours, or none was recorded; it does not say an intrusion happened, and in a week when nobody logs in it posts once for each quiet server | on the host `journalctl -u sshd.service -g '^Accepted ' --since -1d \| wc -l`; if it counts none, nobody logged in and nothing needs doing; if it counts logins, read `sudo journalctl -u opentelemetry-collector --since -1d \| grep sshd-login` and compare sshd's line with `flake.lib.sshLoginRecord`'s expression |
| `MainRed` | warning | nixbot's result for the newest judged push to `main` of a repository it builds is a failure, however `main` moved. One instance per repository, posted at its first evaluation (`for` 0s), so a stretch of red is one post however many commits it has, and one more says when `main` is green again. The value names the commit, since when, how many checks fail, the first five, and nixbot's build. A red pull request or batch never fires it. `main_event` below says how a push finds its build | mend `main` with an ordinary push or pull request; until then only a request that mends it passes the merge queue |
| `MainStepFailed` | warning | an effect that nixbot runs after a green build of `main` failed on the newest push it ran for, publishing for example. One instance per repository and step, posted at its first evaluation (`for` 0s), and resolved when that step runs green for a later push or on a rerun. A push that did not run the step changes nothing, so a step that is removed while it fails stays. A step skipped, cancelled or left out because another failed does not count, nor does the check of an effect on a pull request. A step that begins to fail while `main` is red is reported only once `main` is green. Effects started by an event or a tag are not read. The checks of texts have their own alert, `MainTextFindings` | read the step's log on nixbot's page of the build, then run it again there or mend it on `main` |
| `ScheduledStepFailed` | warning | the newest ended run of a step that nixbot starts by a repository's own schedule is red, for any repository. One instance per repository, schedule and step, posted at its first evaluation (`for` 0s), and resolved by the next green run. A run that a restart of nixbot cut off is red too. A step removed while it fails stays | read the run's log: the value links the repository's scheduled runs |
| `ScheduledStepSilent` | warning | for 10 min, a step of `flake.lib.scheduledSteps` (`modules/lib/scheduled-steps.nix`) has ended no run, green or red, for longer than its entry allows, or never. It also fires when the repository is switched off in nixbot, and when the step was renamed or removed. With an empty list the rule does not exist | look at the step's runs, then at the collector on magnetite; after a rename or removal, mend the entry |
| `CommitTitlesUnidiomatic` | warning | of the commits that landed on `main` on one day in UTC, at least 50, more than 20 % have a subject scoring below 1.8 of 3. One instance per day, posted at its first evaluation (`for` 0s). A day is judged when its scores arrive, also when that is days later, and the alert ends 48 h after the last of them, whatever was done; days over 14 days old are not judged | list the commits with the query in the message, and find what wrote them: usually an agent without `commit-wording.md` of the skill `preferences-git-version-control`, or a change of that file. Landed titles stay as they are |
| `CommitTitleRecordSilent` | warning | for 2 h, a push to `main` over 2 days old is later than the last `commit_title` row the store received, so `CommitTitlesUnidiomatic` is blind. It is quiet while nobody pushes, and until the first row has arrived. stibnite may have been off, or nobody fetched in the checkout there from which the job reads `main` | on stibnite `~/Library/Logs/commit-title-record.log`, then `sudo launchctl kickstart system/org.nixos.commit-title-record` |
| `MainTextFindings` | info | after a green build of `main`, a step named `check-texts-of-<name>` found prose findings, could not judge the texts, or failed in itself. One instance per repository and step under the same terms as `MainStepFailed`, one post without a sound and one when the step is green again. The value has the number of findings and the commit that brought them, or says that the texts could not be checked or that the check failed, and nixbot's build | read the step's log on the build's page; nothing waits for it |
| `MainNotJudged` | warning | for 20 min, nixbot has given no result for main's newest commits for over 2 h. One instance per repository, one post however often main moves on without a result, and one more when nothing is overdue any more. Main is taken from the pushes nixbot heard of and, through the merge queue, from GitHub itself (`main_head`). So a nixbot that is off, that GitHub does not reach, or whose results do not reach the store is seen too. The same alert says when the queue has not read main for over 2 h. Unseen stay a push marked `[skip ci]`, which is not awaited, and a step after main that was cancelled or never started | look at the repository's builds in nixbot; if none is running, `sudo systemctl restart nixbot` on magnetite. At its start it builds the head of `main` unless it has built that commit before, as it has every batch the queue lands. In that case the next push to `main` ends the alert and runs the steps after it. If it recurs, look at nixbot's webhook deliveries on GitHub. When the post says that main was not read, `sudo systemctl status gitea-mq` |
| `TagPushed` | warning | in the last 24 h a tag was pushed to `sciexp/orbifold`, and nixbot runs the effects the tagged commit declares, whether or not that commit passed the merge queue. One instance per tag and commit, posted at its first evaluation (`for` 0s). `tag-push-probe` on magnetite reads the tags from nixbot's journal, so a tag pushed while nixbot is down is not seen | if it was your own tag, nothing; otherwise see who pushed it under `https://github.com/<repository>/activity` and read in nixbot's build of the commit what its effects did |
| `TagJournalUnread` | warning | in the last hour `tag-push-probe` could not read some lines of nixbot's journal, so `TagPushed` may miss a tag | on magnetite `sudo journalctl -u tag-push-probe --since -2h` shows the lines; most likely an update changed nixbot's log format, and `pkgs/by-name/tag-push-probe` must follow |
| `MergeQueueDeaf` | warning | for 10 min, at least two builds of the repositories the merge queue serves, finished 10 min or more apart, had no delivery from GitHub accepted by gitea-mq after them; nixbot posts a status for each build and GitHub delivers that to the queue within seconds, so builds without a delivery mean that the queue hears nothing, and a night without builds fires nothing; meanwhile the queue works only by its own polling, up to 15 min late; the time of the last delivery is `vanixiets_queue_delivery_last_timestamp_seconds`, which `queue-delivery-probe` reads from nginx's journal every minute | on magnetite `sudo journalctl -u nginx --since -1d \| grep /webhook/github`: 403 is nginx's refusal (`publicRequests` in `modules/lib/web-services.nix`), 401 a wrong signature, 502 a stopped gitea-mq, and no line means that GitHub sends none; the App's settings on GitHub list its recent deliveries and can send one again |
| `IronstarSilent` | critical | the newest report of ironstar's production instance is over 10 min old. It reports every minute, also when nobody visits, into `app.http_server_request_duration_seconds_count`. The alert lasts until it reports again or its last report is 30 days old. Before its first report ever there is none, and the store does not know the table; the evaluator takes that for no row, only for the rules with `tableMayBeAbsent` | on magnetite `systemctl status ironstar-main`. If a version is waiting or refuses the data, `sudo journalctl -u ironstar-main -n 100 --no-pager` names the command. If it runs, `systemctl status opentelemetry-collector` |
| `IronstarFailing` | warning | in the last 10 min at least 5 requests to ironstar's production instance, and more than 2% of all, were answered with a status of 500 or higher. Health checks are not counted, and starts are counted as on the page `ironstar`. It also ends when nobody visits | "Error rate by build" on the page `ironstar`, with the environment `production`; if the errors began with the newest build, revert the newest commit on `main` that puts a build of ironstar into production (`git log --grep='ironstar .*production'`); its message says whether the data has to be put back too |
| `IronstarStagingSilent` | warning, for agents | the newest report of ironstar's staging instance is over 30 min old | on magnetite `systemctl status ironstar-stage` and `sudo journalctl -u ironstar-stage -n 100 --no-pager`. If it runs, `systemctl status opentelemetry-collector` |
| `TotumSilent`, `TotumFailing`, `TotumStagingSilent` | critical, warning, and warning for agents | the same for the web app totum: `appRules` in `modules/nixos/fleet-alert/rules.nix` makes the three rules for both apps | as for ironstar, with the units `totum-main` and `totum-stage` and the page `totum`; the journal says why totum does not run |
| `WebSiteUnreachable` | critical | for 5 min, cinnabar's `web-reach-probe` has not got the page that a web service's entry in `flake.fleet.webServices` names in `visit`. The probe asks every minute the way a visitor does: the name's address from a resolver, the certificate checked, status 200 and the entry's text on the page. One instance per site; more than three at once share one post. `auth` and `accounts` are the sign-in: while one of them is away, people cannot sign in to the apps that use it | on cinnabar `sudo journalctl -u web-reach-probe -n 30 --no-pager` says what came instead. With several sites, `systemctl status nginx` on magnetite; with one, the service behind it. After an app changed the text on purpose, change `visit` in `modules/lib/web-services.nix` and deploy cinnabar |
| `SignInRefusesEverybody` | warning | within the last hour, a sign-in server refused at least 3 sign-ins and let nobody in on its page; the value is the refusals in its journal, where Rauthy can write two for one try. One instance per server: `auth` is Rauthy, `accounts` is Kanidm. magnetite's `sign-in-refusals` counts them every minute in the journals of both. Programs that sign in to Kanidm, such as the one that provisions its accounts, count when they are refused but not when they get in. It knows only what the server itself writes down. So it raises nothing while nobody tries to sign in, when the page fails in the browser, when Rauthy answers that it is unavailable, or when the passkey is accepted and the way back into the app fails. It ends when somebody gets in, or an hour after the last refusals | sign in there yourself. If that works, somebody has a wrong passkey or password. If not, on magnetite `sudo journalctl -u rauthy-main -n 100 --no-pager` or `sudo journalctl -u kanidm -n 100 --no-pager` says why; the last release is the first suspect |
| `WebCertificateEnding` | warning | for 10 min, the certificate that a visitor of the site gets had 14 days left or fewer; the value is the days left. nginx's certificates are renewed when a third of their time is left, so the renewal has failed | on magnetite `sudo journalctl -u acme-order-renew-<site> -n 50 --no-pager`; the challenge needs the site's public DNS record and port 80. `sudo systemctl start acme-order-renew-<site>` tries again |
| `MeshServiceOpen` | critical | for 2 min, a web service declared for the mesh only answered a stranger, or its public record named an address other than its server's | compare the service's entry in `modules/lib/web-services.nix` with nginx's configuration on magnetite and with the DNS record |
| `MeshServiceUnproven` | warning | for 15 min, nothing showed whom a mesh-only web service answers: a public address gave no answer, or the public record could not be read. It is silent while `WebSiteUnreachable`'s condition holds for the site | read `/run/node-exporter-textfile/web-reach.prom` on cinnabar: the lines with `answer="none"` or `record="none"` and the value 1 show which of the two failed |
| `SecretValueEndsSoon` | warning | a secret whose entry in `flake.secretRotation` has a date in `ends` reaches it within 14 days or has reached it; one instance per secret, posted once, whose labels `secret` and `ends` name the entry and the date and whose value is the days left; an entry whose `ends` is `unknown` raises nothing, and `nix run .#secret-rotation-report` lists those | issue a new value at the entry's `place`, store it and deploy the hosts that use it, record its end date as `ends` of the entry, and last deploy magnetite: a date counts only once magnetite is deployed with it, so this alert goes on after the replacement until then |
| `SecretValueEnded` | warning | the date in `ends` of a secret's entry has come, so the issuer has ended its value or does so that day; the value is the days since | if the value was replaced, record the new date in `ends` and deploy magnetite, until which this alert goes on; otherwise replace it with the steps `nix run .#secret-rotation-report` prints, which end with that deploy |

The file-system rules and the pool rules measure different things.
`FilesystemFillingWarn` and `FilesystemFull` judge each ZFS mount against the size `statfs` reports for it, which for a dataset with a quota is close to that quota and for a dataset without one is its own use plus the pool's free space, so the ratio of a dataset without a quota rises only as the pool's free space runs out.
`ZfsPoolCapacityWarn` and `ZfsPoolCapacityCritical` judge that shared pool, by `zpool list`'s allocated bytes over the pool's size.
In `zfs list`, a dataset's USED counts its data, its snapshots, its children and the part of every reservation on it or its children that is not yet written, and its AVAIL is what it may still write: the pool's free space less the 1/32 of the pool that ZFS holds back as slop and less the unwritten reservations of other datasets, capped by its own quota.
`zpool list` counts only the blocks allocated.
On magnetite on 2026-11-26 the pool was 304G with 167G allocated, 54%, while `zroot` showed USED 179G and AVAIL 117G: USED was higher by the 11G of `greptimedb`'s 12G reservation it had not written, and AVAIL was lower than the pool's 137G free by those 11G and the 9.5G of slop.
A quota caps a dataset and reserves nothing, so datasets each under their quota can still fill the pool together, which only the pool rules see.
Statfs on a mount also counts only the mounted dataset's own data, not its children or its snapshots, while its quota counts both.
A container engine's ZFS driver puts every image layer and container in a child dataset, so on magnetite `zroot/root/podman` can reach its quota while its mount reads nearly empty, and a dataset's snapshots count against its quota the same way.
`ZfsDatasetQuotaFilling` therefore judges USED, which counts both, against the quota of each dataset whose quota is set locally, a handful per host: on magnetite on 2026-11-26 `nix`, `greptimedb`, `omnigraph` and `postgresql-dumps`, 12 series, and 18 once `docker` and `podman` have theirs.
The OmniGraph view keeps reading `omnigraph-probe`'s `vanixiets_omnigraph_dataset_used_bytes` and `_quota_bytes`, which describe the dataset holding an omnigraph root whether or not it has a quota; on magnetite that dataset has one, so its USED and quota also appear in the quota panel under `dataset="zroot/root/omnigraph"`.

A data error is a block ZFS could not read back intact from any copy, recorded in the pool's error log, which `zpool status -v` lists under `errors:` by file.
An entry with no file listed is one whose block `zpool status -v` cannot name a file for: on 2026-11-27 magnetite was reset without a shutdown, and afterwards `zpool status zroot` reported `errors: 1 data errors` with no file listed, while the pool stayed `ONLINE` and its device counters stayed at zero.
ZFS keeps two error logs, the current one and the one of the last completed scrub, and lists an entry while either holds it, so an entry stays listed until two scrubs in a row complete without finding it: a first scrub, which found 0 errors on magnetite, leaves it in place, and a second clears it.
`ZfsPoolErrors` keeps firing until then; the "Time since last ZFS scrub" panel tells an entry left from before the last scrub from one recorded after it.

While a host reports no `system_memory_usage_bytes`, its alerts are frozen: they neither resolve nor post again, so a sleeping laptop does not churn, and their 5 minutes of absence start only when the host reports again.
A rule that judges rows the store already holds sets `storedEvents` and is not frozen this way; `SshLoginWithUndeclaredKey` is the one that does.

An outage of ntfy or cinnabar themselves is reported by email from healthchecks.io, outside the fleet.
cinnabar's `fleet-deadman` pings the check `fleet-deadman cinnabar` at the end of each 5-minute run that found ntfy refusing anonymous heartbeats, a heartbeat from magnetite in the last 10 minutes, and every alert it raised posted.
When no ping arrives for the check's 5-minute period plus its 10-minute grace, healthchecks.io emails the operator, and it emails again when pings resume.
An email together with `FAILED fleet-deadman.service on cinnabar` on `fleet-alerts` means the alert path works and only the ping to `hc-ping.com` failed; an email with nothing on `fleet-alerts` means the alert path is down.
The email does not watch the phone's `fleet-alerts` subscription, so a Monday without `WeeklyPipelineTest` and without an email still calls for a test post.
"External monitoring" below says how to read, pause and rotate the check.

### Which watch sees that a site is away

The web services run on magnetite, behind its nginx, and so do the store and the evaluator.
`web-reach-probe`, ntfy, caddy and the dead-man run on cinnabar.
The probe asks from there because magnetite would reach its own sites without its public address, the network or DNS.
Caddy serves none of the sites in `flake.fleet.webServices`; it serves ntfy, the staging copies and the pages for the mesh, so no staging copy can raise `WebSiteUnreachable`.

| Fault | The probe on cinnabar | The apps' reports on magnetite | The dead-man on cinnabar | The email from outside |
|---|---|---|---|---|
| magnetite's nginx is dead | every site, after 5 to 7 min | nothing: the apps still report | nothing | nothing |
| a certificate has ended, or is another name's | the site after 5 to 7 min; a missed renewal 14 days before | nothing | nothing | nothing |
| DNS gives no address or a wrong one | the site after 5 to 7 min | nothing | nothing | nothing |
| an app or the sign-in hangs, or its page is another one | the site after 5 to 7 min | `IronstarSilent` or `TotumSilent` after 10 min if the app stops reporting; the sign-in has no such report | nothing | nothing |
| magnetite is dead | sees it, but nobody judges what it wrote | nobody judges them | `AlertEvaluatorSilent` within 15 min | about 10 min after that |
| cinnabar, its caddy or ntfy is dead | nothing | judged, but the post does not arrive | nothing arrives | about 15 min after the last ping |
| the probe itself stops | `HostProbeStale` after about 15 min | nothing | nothing | nothing |

Some faults stay unseen.
The probe asks the mesh resolvers as a phone does and takes the first that answers, while the NixOS hosts and Macs read the names from their hosts files; a wrong hosts file shows on that machine alone.
A sign-in that serves its page but refuses everybody looks healthy too, because the probe has no account.
For `ironstar` and `totum` the probe looks for the form of the sign-in page, which both have and which needs no database: it does not see that only the database is away, nor that one app answers under the other's name.

A release does not raise the alert.
In the week in which the 5 minutes were chosen, activating a release on magnetite took at most about 90 s, and Rauthy, Kanidm and nginx restart within that time.
nginx left at most three probes in a row without an answer, which is less than four minutes, and the reports of `totum` and `ironstar` had gaps of less than two minutes at an ordinary release.
To measure it again, count the minutes without an answer: `just obs promql --table 'sum_over_time((1 - vanixiets_web_visit_success)[7d:1m])'`.

### Clearing a stuck nix-daemon worker

`NixDaemonWorkerStuck` names a host on which a nix-daemon worker has had a builder or build hook for over 4 h.
Nix 2.35.6 gives a daemon worker no idle or per-connection timeout and waits on a store-path lock without bound, so a worker whose client stops reading can hold its path locks for days, and every later build of those paths waits on them.
A worker whose builders still use CPU, or whose build logs under `/nix/var/log/nix/drvs/` still grow, is running a long build: leave it.

1. Find the worker. `ps -A -o pid,ppid,etime,command` lists the daemon's children, and the stuck worker is the old one with children of its own. The daemon's pid is `pid` in `sudo launchctl print system/org.nixos.nix-daemon` on darwin and `systemctl show -P MainPID nix-daemon` on NixOS.
2. Find its client, the process at the other end of the worker's daemon socket. On darwin `sudo lsof -n -P -p <worker>` gives the socket's address, and `sudo lsof -n -P -U` shows the process whose socket points `-><address>` at it; on NixOS `sudo ss -xp` pairs the two ends.
3. Check whether the client has stopped reading: its socket holds unread bytes in Recv-Q (`netstat -f unix -an` on darwin, `ss -x` on NixOS), and on darwin `sudo sample <client> 1` shows it blocked in `write`.
4. Kill the stalled client first: `kill <client>`, then `kill -9 <client>` if it stays blocked in a write. The worker's own blocked write then fails, and the worker unwinds, killing its builders and releasing its locks.
5. Only if the worker is still there 30 s later, kill it: `sudo kill -9 <worker>`, then `sudo pkill -u _nixbldN` for each build user its builders ran as, because a killed worker does not stop them.

Either way the worker's path locks are released: they are `flock`s, which the kernel drops when the holder exits, so the next build of those paths takes the lock, finds the output still missing, and builds it.
The lock files left on disk do no harm, and a leftover `/nix/var/nix/builds/nix-<worker>-*` directory can be removed.
Do not start with `SIGTERM` on the worker: Nix acts on it only at an interruption check, which a thread blocked in a write may never reach.

## Reading failure notices

Unit failures go to the same topic as plain messages without a title.
The notified units of each host are its `notifiedUnits` in `modules/lib/observability-hosts.nix`.
On every collecting NixOS host they are `opentelemetry-collector` and `otel-envelope`; magnetite adds `greptimedb`, `greptimedb-schema`, `greptimedb-envelope`, `fleet-alert`, `devloop-pg-grants`, `devloop-reconcile`, `perses`, `omnigraph-server` and its `zfs-set-*` and `zfs-assert-*` oneshots, and cinnabar adds `fleet-deadman`.
cinnabar and pyrite also notify `zfs-assert-root-nix-noautosnap`.
A host that turns on `vanixiets.omnigraphBackup.enable` must also notify `restic-backups-omnigraph`, `omnigraph-backup-metric` and `zfs-set-root-omnigraph-quota`, which the backup module asserts; the first two exist only with the backup on and the third only on a host that serves a local omnigraph root, and no host does either yet.
On stibnite only `otel-envelope` posts its own notices, as `FAILED otel-envelope on stibnite` without `.service` (see "Reading FAILED otel-envelope on stibnite"); its other jobs report through the launchd alerts.
Print the current list for a host:

```sh
nix eval --json .#nixosConfigurations.<host>.config.services.observability-notify.units
```

- `FAILED <unit> on <host>` means the unit entered the failed state and a new failure episode began.
- `STILL FAILING <unit> on <host>` means a run of a unit already reported failed again, 23 hours or more after the last message. Its second line gives the time of the first failure and the number of failed runs. That number is too low if a shutdown ended a run or ntfy refused a message.
- `RESOLVED <unit> on <host>` means the same unit has since started again, or exited successfully, and the episode is over.

For the few units in `modules/lib/observability-notify-lines.nix`, the last line of the failed run follows as the last line of the notice.
The list gives a reason for each unit, because the notice goes to phones. For any other unit, or a last line of another form, read the journal.

A `FAILED fleet-alert.service on magnetite` means that ntfy refused the text of an alert, or that for 3 min it accepted no heartbeat or none of the waiting alerts. `sudo journalctl -u fleet-alert -n 50 --no-pager` on magnetite names the rule of the post that failed.
A deploy does not fail a run: its switch lets a run in progress end, and what a restart of ntfy or the mesh holds back goes out with a later run.
After a deploy, look for notices that were never posted with `sudo journalctl -u 'observability-notify@*' --since '<deploy start>' --no-pager`; a `Failed with result` line marks one.
A `FAILED fleet-deadman.service on cinnabar` means ntfy did not refuse the anonymous probe with 403, the heartbeat poll failed, a post failed, or the ping to `hc-ping.com` was not answered `OK`; `sudo journalctl -u fleet-deadman -n 20 --no-pager` on cinnabar shows which.
A `FAILED devloop-reconcile.service on magnetite` means a day of `devloop` differs from its sources, or a source could not be read; "When devloop-reconcile fails" under "Querying devloop" says what each clause means.
A `FAILED devloop-pg-grants.service on magnetite` means a column the dev-loop readers are granted did not appear in nixbot's database within 300 s of the unit's start, which a nixbot migration renaming or dropping it causes; the collector's nixbot queries fail until the grants apply, and `sudo journalctl -u devloop-pg-grants -n 20 --no-pager` names the column.
The grants are not applied again when nixbot restarts, so a grant lost to a later migration posts no `FAILED` of this unit; it shows as the collector's query errors and as a `FAILED devloop-reconcile.service on magnetite` the next morning.
A `FAILED perses.service on magnetite` means Perses exited: it was killed, crashed, hit its 256 MiB `MemoryMax`, or stopped at start because Kanidm's OIDC discovery did not answer.
systemd restarts it 10 s later with no start limit, and its next successful start posts `RESOLVED perses.service on magnetite`; on 2026-11-05 a `SIGKILL` posted the `FAILED` the same second and Perses was active again 11 s later.
`SystemdUnitFailed` does not watch `perses`, so this notice is its only failure report; read `sudo journalctl -u perses -n 100 --no-pager` and `systemctl show perses -p NRestarts -p MemoryCurrent -p MemoryPeak` on magnetite.

Within one episode the notifier posts `FAILED` once, and `STILL FAILING` at most every 23 hours, however many times the unit fails.
Only a failed run brings a repeat: a job that runs weekly repeats weekly, and a service that systemd no longer restarts stays silent after its `FAILED`, so `RESOLVED` is the only sign that it is well again.
It also posts at most one `FAILED` per unit per 15 minutes: a failure within 15 minutes of the last posted `FAILED` opens a suppressed episode, which ends without a message if the unit succeeds soon.
If the unit fails again after those 15 minutes without a success in between, the `FAILED` is posted then.
If it does not fail again but stays down, a timer on the host posts the `FAILED` when the 15 minutes are over, provided that `systemctl is-failed <unit>` still says `failed`.
A reboot, a switch or `systemctl reset-failed` within the 15 minutes clears that state, and then only the unit's next failed run is reported; after one of these, check a unit that had just failed with `systemctl status <unit>`.
On the Macs no timer is needed, because both jobs that post such notices run every 5 minutes.
A unit in a crash loop shows one `FAILED`/`RESOLVED` pair, then at most one new pair every 15 minutes, so the messages understate how often it is failing; `SystemdUnitRestartLoop` reports the loop itself.
Check the real restart count on magnetite:

```sh
systemctl show opentelemetry-collector -p NRestarts
```

Each failure runs one notifier instance, named after the failed unit with a second `.service` suffix:

```sh
sudo journalctl -u 'observability-notify@greptimedb-envelope.service.service' --no-pager
```

The notifier keeps one stamp per open episode in `/var/lib/observability-notify/<unit>`, holding `posted` or `suppressed`, the time of the first failure in seconds since 1970, and the number of failed runs.
A stamp left behind by a failed `RESOLVED` post joins the unit's next failure to the old episode, unless the unit starts or exits successfully before.
Each posted `FAILED` and `STILL FAILING` also appends one line `<epoch> <unit> <host>` to `/var/lib/observability-notify/failed.log`; a suppressed episode appends nothing.

Lines of the deployer's record have not the expected form when `FAILED deploy-request-record.service on cinnabar` is posted, and they are missing from `deploy_request`. The unit's journal gives their number, and the next request starts behind them.

## External monitoring

The check `fleet-deadman cinnabar` lives in a healthchecks.io account, not in the repository.
Its period, grace and email integration are set in healthchecks.io's web interface; the values in force are period 5 minutes, grace 10 minutes and one email integration to a mailbox not hosted on the fleet.
The check's page shows its state and a log of its last 100 pings, about 8 hours at one ping per 5 minutes.
cinnabar's journal keeps the longer record, one `fleet-deadman: external ping accepted` line per ping and one `no external ping` line per run that saw no heartbeat:

```sh
sudo journalctl -u fleet-deadman --since -24h -o cat | grep -cF 'external ping accepted'
sudo journalctl -u fleet-deadman --since -24h -o cat | grep -cF 'no external ping'
```

The down email arrives about 15 minutes after the last accepted ping, and the up email arrives with the first ping after it; at acceptance on 2026-11-04 each down email came 15 minutes after the last ping.
Read a down email by what `fleet-alerts` shows beside it:

- Nothing: the alert path is down, which is ntfy, caddy, cinnabar's tincr, cinnabar itself or the dead-man.
- `[FIRING] AlertEvaluatorSilent magnetite`: magnetite's evaluator or its path to cinnabar is down; the dead-man stops pinging when its 10-minute window holds no heartbeat, so the email follows the alert by about 10 minutes.
- `FAILED fleet-deadman.service on cinnabar`: the alert path works and only the ping to `hc-ping.com` failed.

A dead-man failure during an ntfy outage posts no `FAILED fleet-deadman.service on cinnabar`, because the notifier posts to the stopped ntfy and does not retry.
The notifier unit then stays failed, so about a minute after ntfy returns magnetite's evaluator posts `[FIRING] SystemdUnitFailed cinnabar` for `observability-notify@fleet-deadman.service.service`, as it did on 2026-11-04 at 15:51Z after the external watch's acceptance stopped ntfy.
That alert stays open until the unit's failed state is cleared, which a deploy of cinnabar does or `sudo systemctl reset-failed observability-notify@fleet-deadman.service.service` does by hand; until then a second failure of the same notifier raises no new alert.

For maintenance that stops ntfy, caddy or `tincr-vanixiets` on cinnabar, or magnetite's evaluator, for longer than 10 minutes, pause the check in healthchecks.io after the dead-man's last `external ping accepted` and within 15 minutes of it.
A ping to a paused check resumes it, so a pause made before that last ping is undone by it, and the first ping after the maintenance resumes the check by itself.
For maintenance of magnetite's evaluator, that last ping comes up to 10 minutes after the evaluator stops, because the dead-man pings while a heartbeat is still in its window.
Find the last ping on cinnabar:

```sh
sudo journalctl -u fleet-deadman -o short-iso | grep -F 'external ping accepted' | tail -n 1
```

To take the watch out, deploy cinnabar first with `services.fleet-alert.deadman.pingConfigFile` unset, then pause the check within 15 minutes of the last `external ping accepted`.
In the other order the next ping resumes the paused check, and the check emails 15 minutes after the last ping before the deploy.
The `fleet-deadman-ping` vars stay committed and unused, and the check is deleted once the rollback is final.

The ping URL is a credential: anyone holding it can keep the check up.
It lives only in cinnabar's clan vars generator `fleet-deadman-ping`, and curl reads it from stdin.
To rotate it, create a new check with the same settings and copy its ping URL, the one with the UUID, not the slug.
Regenerate the var and enter the new URL at its hidden prompt; the generator refuses any URL that is not `https://hc-ping.com/` followed by a UUID:

```sh
clan vars generate cinnabar --regenerate --generator fleet-deadman-ping
```

Land the vars change through a pull request, deploy cinnabar from a fresh worktree of `origin/main`, confirm pings on the new check, then delete or pause the old one within 15 minutes of its last ping, or it emails.

## The alert budget and the evaluator's state

The evaluator keeps its state in `/var/lib/fleet-alert/state.json`, readable by root.
The alert budget counts `FIRING` messages over 24 hours: every posted `FIRING` and `critical` re-post recorded in `state.json`'s `.firings`, plus every line of `failed.log` from the same 24 hours; `info` alerts and `AlertBudgetExceeded` are not counted, and neither are cinnabar's dead-man and notifier posts.
Count it on magnetite the way the evaluator does:

```sh
now=$(date +%s)
sudo jq --argjson now "$now" '[.firings[] | select(.at > $now - 86400)] | length' /var/lib/fleet-alert/state.json
awk -v now="$now" '$1 > now - 86400' /var/lib/observability-notify/failed.log | wc -l
sudo jq '.budgetPostedAt' /var/lib/fleet-alert/state.json
```

A sum of the first two numbers above 10, or more than 3 of them on stibnite or on pyrite, raises one `AlertBudgetExceeded` per 24 hours; the third prints when it was last posted.
List the instances firing now:

```sh
sudo jq -c '.instances[] | select(.phase == "firing") | {alert, labels, activeSince, firingPostedAt}' /var/lib/fleet-alert/state.json
```

After each run in which the store answered every query, the evaluator writes `/var/lib/fleet-alert/evaluated`, a JSON object with times in Unix seconds.
`since` and `until` are the first and last such run of the current span, and `before` is the last one of the span before it, or null.
A pause of more than 180 s begins a new span.

The dead-man keeps its own state in `/var/lib/fleet-deadman/state.json` on cinnabar.
A post that fails leaves its transition recorded as unposted, and the next run posts it, so a short ntfy outage delays alerts rather than losing them.

## Publishing to fleet topics

Only the `alerter` user may publish to topics matching `fleet-*`; an anonymous publish there is answered 403.
Every other topic, including each host's own topic used by agent notifications, still accepts anonymous publishing.
To publish to a `fleet-*` topic by hand as root on magnetite or cinnabar, give `ntfy-send` the token file:

```sh
sudo NTFY_TOKEN_FILE=/run/secrets/vars/shared/ntfy-alerter/token "$(command -v ntfy-send)" "manual test" fleet-acceptance
```

`ntfy-send` reads the token from that file and passes it to curl on standard input, so it never appears on a command line.
Use `fleet-acceptance` for tests; it is a `fleet-*` topic that nobody subscribes to by default.

## Updating the store

A new version of GreptimeDB can write files that the previous version cannot read, and magnetite deploys every signed release automatically.
Therefore set a deployment hold on magnetite, stop the store, back it up, and only then let magnetite deploy the release.
Between steps 4 and 5 the dashboards are empty and alerts that query the store do not work. The collectors queue incoming data and send it afterwards.

`vmTests.x86_64-linux.greptimedb-rollback` runs the upgrade, a rollback on the existing files and a rollback from the backup, with the versions it names and every kind of table in the store.
It must pass on the commit to be released.
When packaging another version, first set `former` in `modules/vm-tests/greptimedb-rollback.nix` to the version being replaced.

In this section, *magnetite* is a root shell on magnetite, and *checkout* is a shell in a checkout of the repository on a workstation.
Start `bash` in both, because the commands use its syntax, and keep both open.
If the shell on magnetite is lost, `. /root/store-update` restores its variables in a new `bash`; if a variable was saved twice, the later value applies.
"The test" is the VM test above.

### 1. Hold magnetite

Before the release is signed, on magnetite:

```bash
running=$(jq -rs 'map(select(.kind == "converged")) | last | .commit' /var/log/deploy-record.jsonl)
hold=$(od -An -N6 -tx1 /dev/urandom | tr -d ' \n')
deploy-record-append "$(jq -cn --arg id "$hold" --arg commit "$running" '{host: "magnetite", kind: "hold", hold: $id, by: "root on magnetite", session: "store-update", commit: $commit, until: (now + 72 * 3600 | todate)}')"
declare -p hold >> /root/store-update
tail -n 1 /var/log/deploy-record.jsonl
```

The last line shows the hold. It expires after 72 hours. magnetite then deploys the release without a backup, so finish before that.

Tested: the commands on a separate deploy record, for which `fleet-converge-gate` then refused the release with `hold`. Not tested on magnetite.

### 2. Sign the release

The holder of a release key runs `just release <commit>` ([Releasing to the servers](/development/operations/releasing/#release)).
The other servers deploy the release immediately. magnetite builds it and refuses to deploy it.

Not tested on magnetite with a hold set.

### 3. Prepare

The store is still running. On magnetite:

```bash
tail -n 1 /var/log/fleet-converge-gate.log
old=$(readlink -f /run/current-system)
new=$(comin status --json | jq -er '.builder.generation | select(.build_status == "built") | .out_path')
busy() {
  curl -sSf http://127.0.0.1:9180/metrics | awk '
    /^nixbot_builds[{]/ && /status="(evaluating|building)"/ && $NF > 0 { print }
    /^nixbot_effects[{]/ && /status="(pending|running)"/ && $NF > 0 { print }
    /^nixbot_work_queue[{]/ && /kind="(effects?|event-restart|scheduled)"/ && /status="(pending|running)"/ && $NF > 0 { print }
    /^# TYPE nixbot_(builds|effects|work_queue) / { known++ }
    END { print (known == 3 ? "end of the list" : "nixbot state unknown") }'
}
PATH=${new:?magnetite has not built the release}/sw/bin:$PATH
{ declare -p hold old new PATH; declare -f busy; } > /root/store-update
greptimedb-store-copy status
zfs list -o name,used,available zroot/root/greptimedb
busy
```

Continue when the last log line names the signed commit of `main` and says `refused: hold` with no other reason, and `busy` prints only `end of the list`.
While a hold is active, the gate does not query nixbot, so the log does not show whether nixbot is busy. `busy` lists nixbot's running builds and its pending or running effects, such as a publication after a merge.
If it lists any, wait and run it again: after the hold, magnetite waits for effects to finish, and up to ten minutes for builds, which is the maximum downtime in step 4.
Do not add pull requests to the merge queue from here until step 5 is complete.
`status` shows the store's objects and size, no objects in the backup, and no snapshot.
The dataset needs 4 GiB available, because the snapshot retains the files that the store deletes until step 7.

In the checkout, record the row counts per host and hour for the ten days up to one hour ago. The CI tables have no host, so their rows are counted per repository:

```bash
to=$(($(date +%s) - 3600))
held() {
  local table column host
  while read -r table column host; do
    just obs sql fleet --table "SELECT '$table' AS item, coalesce(CAST(\"$host\" AS STRING), '-') AS host, to_char(date_trunc('hour', \"$column\"), '%Y-%m-%dT%H') AS hour, count(*) AS n FROM $table WHERE \"$column\" BETWEEN to_timestamp($((to - 864000))) AND to_timestamp($to) GROUP BY 1, 2, 3" </dev/null ||
      echo "$table failed"
  done <<'TABLES'
fleet.system_memory_usage_bytes greptime_timestamp host_name
fleet.systemd_unit_state greptime_timestamp host_name
app.span timestamp service_name
agent.agent_span timestamp resource_attributes.host.name
agent.session_event ts host_name
devloop.ci_build finished_at project
devloop.ci_attribute finished_at project
devloop.deploy_record ts host
TABLES
}
before=$(mktemp)
held > "$before"
awk '$2 == "failed" { print } $4 ~ /^[0-9]+$/ { n[$1] += $4 } END { for (table in n) print table, n[table] }' "$before"
```

The output has eight rows, one per table, each with a count greater than 0. If a table failed, run the last two commands again.

Tested: `status` in the test, `held` against magnetite's store, and `busy` with synthetic metrics. The other commands were not tested on magnetite.

### 4. Stop the store and back it up

The downtime starts here and must not exceed ten minutes: if magnetite has not accepted the release in step 5 by then, abort as described below.
The alert `StoreQueryFailing` fires after three minutes, which is expected.

The limit is a third of the time after which the first telemetry would be lost.
The smallest collector queue holds the spans of agent sessions: 12 MiB on magnetite, and another 44 MiB on each sending host once that is full.
At the highest rate observed, 17 MB in ten minutes, both are full after about half an hour; usually the rate is below 1 MB in ten minutes.
Host metrics amount to about 0.8 MB per minute, so their 480 MiB queue lasts ten hours.

On magnetite:

```bash
date
systemctl stop greptimedb.service
greptimedb-store-copy make
```

The last line is `copied <n> objects in <s> s`.
`make` creates the snapshot `zroot/root/greptimedb@store-copy` and copies the store's prefix in the bucket, `projects/vanixiets/observability/store/`, to `store-copy/` beside it.
These are server-side copies in R2, one request per object, so no data passes through magnetite.
The tool uses the store's own S3 credentials, from the EnvironmentFile of `greptimedb.service`. They need list, read, write and delete permission for the bucket `sciexp`.

If it fails, run it again; it resumes the copy.
If it reports that the store ran in the meantime, stop the store and run it again.
Until step 5, do not start `greptimedb.service`, `greptimedb-schema.service` or `perses.service`: the last two also start the store.

**To abort**, check that the hold is active and that `readlink -f /run/current-system` still prints `$old`. Interrupt the backup if it is running, then run `systemctl start greptimedb.service` and `greptimedb-store-copy forget`.
This restores the initial state. To retry later, start at step 3; if the hold expires before that, set a new one first.

Tested: in the test, with RustFS as the S3 server. In R2, a copy of 300 objects with the store's key, deleted afterwards, ran at 24 objects per second, so a backup of 2,160 objects takes about two minutes.

### 5. Release the hold

On magnetite, release the hold and start the gate immediately instead of waiting up to a minute for its timer:

```bash
deploy-record-append "{\"host\":\"magnetite\",\"kind\":\"release\",\"release\":\"$hold\",\"by\":\"root on magnetite\"}"
systemctl start fleet-converge-gate.service
tail -n 1 /var/log/fleet-converge-gate.log
```

The line ends with `accepted`. switch-to-configuration starts the stopped store.
If it shows `nixbot-step`, `nixbot-busy` or another refusal, repeat the last two commands until the ten minutes are over. Then set the hold again as in step 1 and abort as in step 4.
If magnetite accepted the release before the new hold took effect, `/run/current-system` changes within two minutes: in that case continue here and keep the backup.

About a minute after the switch, the last line of `/var/log/deploy-record.jsonl` has the kind `converged`.
The kind `rejected` means that magnetite rolled back to the previous system automatically; it does not deploy that commit again. The previous version then runs on the files of the new one, without data loss: verify it as in step 6, and keep a hold until there is a release that reverts or fixes the new version.

Tested: releasing the hold as in step 1, and in the test that switch-to-configuration starts the stopped store. Not tested on magnetite.

### 6. Verify

On magnetite, first check that the new version can write to the bucket:

```bash
systemctl is-active greptimedb.service greptimedb-schema.service
printf 'user = "admin:%s"\n' "$(cat /run/secrets/vars/per-machine/magnetite/greptimedb-users/admin-password)" |
  curl -sS --fail-with-body --config - --data-urlencode "sql=ADMIN flush_table('greptime_physical_table')" 'http://127.0.0.1:4000/v1/sql?db=fleet'
greptimedb-store-copy status
curl -s http://127.0.0.1:8888/metrics | grep '^otelcol_exporter_queue_size'
systemctl start greptimedb-envelope.service && echo ok
```

Both units are active, the flush returns no error, and the newest object of the store is less than a minute old.
The queues drain to 0 within minutes.

In the checkout, in the shell from step 3:

```bash
just obs sql public --table 'SELECT version()'
held | awk '
  $2 == "failed" { print $1, "failed"; failed[$1]; bad = 1 }
  $4 !~ /^[0-9]+$/ { next }
  FILENAME == ARGV[1] { before[$1 " " $2 " " $3] = $4; next }
  { now[$1 " " $2 " " $3] = $4 }
  END {
    for (row in before) {
      split(row, part, " ")
      if (!(part[1] in failed) && now[row] + 0 < before[row]) { print row, "UTC:", before[row], "rows before,", now[row] + 0, "now"; bad = 1 }
    }
    if (!bad) print "no rows lost"
  }' "$before" - | sort
```

The output shows the new version, and the last line is `no rows lost`.
The comparison prints only hours with fewer rows than before the upgrade. More rows are not a fault: a laptop that was offline sends its old measurements later, and nixbot's records can arrive late.

Then open the dashboards `delivery`, `host-health`, `object-storage` and `host-deployments`: every panel shows data and none shows an error.

If a table failed, or hours with fewer rows are listed, run the comparison again.
If it lists the same hours, rows are lost. Before any rollback, check in the list which tables, hosts and hours are affected: a rollback from the backup discards everything written since step 4, so use it only if the missing rows are worth more than that.
If a table still fails, roll back from the backup only if the previous version cannot read the table either.
Roll back to the previous version without the backup only if the store does not start, the flush fails, no new object appears, a panel fails twice, the alert `StoreQueryFailing` fires, or the queues are still growing after ten minutes.

Tested: the flush statement and `status` in the test, `held` against magnetite's store. The other checks were not tested during an upgrade.

### Rollback

| | From the backup | Previous version only |
|---|---|---|
| When to use | rows listed as missing in step 6, or wrong values, are worth more than the data written since step 4 | the new version misbehaves, but its data is correct |
| Time limit | one hour after step 4; after that the data loss usually outweighs the fault | none, for a pair of versions that passes the test |
| Data loss | everything written since step 4 | none |

On magnetite, wait until the last line of the deploy record has the kind `converged` or `rejected`, and set a hold as in step 1.
Then, only for a rollback from the backup:

```bash
systemctl stop greptimedb.service
greptimedb-store-copy restore
```

The last line starts with `restored <n> objects`. `restore` changes nothing if the backup is incomplete or the dataset has a snapshot newer than `store-copy`; it names that snapshot.
If it is interrupted, or reports that the store ran in the meantime, keep the store stopped and run it again.
Until it succeeds, the bucket and the dataset are inconsistent.
In both cases, switch to the previous system, whose path step 3 stored in `old`:

```bash
nix-env --profile /nix/var/nix/profiles/system --set "$old"
"$old/bin/switch-to-configuration" switch
```

Verify as in step 6.
Merge and release a revert before the hold expires; otherwise magnetite deploys the latest release and starts the new version again.
Release the hold once the last line of `/var/log/fleet-converge-gate.log` names the release of the revert. Then delete the backup as in step 7, with `$new/sw/bin/greptimedb-store-copy`.

Never restore only the snapshot or only the bucket prefix.
The bucket holds the manifest of each table and the dataset holds the table catalog, so the store would start and then return rows of one table under the name of another.

Tested: both kinds of rollback in the test. The previous version read every row written by the new one and wrote more, and the new one then read all of it. A restore was repeated after it had been killed and after the store had started during it. Switching to `$old` was not tested on magnetite.

### 7. Delete the backup

Fourteen days after the upgrade, which leaves time for late failures to appear, on magnetite:

```bash
greptimedb-store-copy forget
rm /root/store-update
```

The last line ends with `store-copy: no objects`. `forget` also deletes the snapshot, which counts against the dataset's quota until then.

Tested: in the test. Not tested against R2.

## When greptimedb-envelope fails

A `FAILED greptimedb-envelope.service on magnetite` notice means at least one envelope property failed.
Read the run's output on magnetite; journal reads need `sudo` there:

```sh
sudo journalctl -u greptimedb-envelope -n 50 --no-pager
```

Each failed property is one `FAIL <id>: ...` line.
After fixing the cause, rerun the envelope instead of waiting for the next hour; a passing run posts `RESOLVED`:

```sh
sudo systemctl start greptimedb-envelope
```

| Line | Meaning | Check first |
|---|---|---|
| `FAIL R6.4` | `http://127.0.0.1:4000/ready` did not answer 200 | `systemctl status greptimedb` and `sudo journalctl -u greptimedb -n 100 --no-pager`; the store may be down, restarting, or unable to reach R2 |
| `FAIL R6.2: no region ... reports sst_size` | no region has flushed table data | whether the collector is writing: `systemctl status opentelemetry-collector` |
| `FAIL R6.2: summed sst_size ...` | stored table data reached the 50 GiB bound | which database grew, and whether a retention setting changed |
| `FAIL R6.3: ... legacy sst_format=primary_key` | a table uses the legacy SST format | who created that table, and recreate it without `sst_format = 'primary_key'` |
| `FAIL R6.3: ... gave no base table` | no table exists in the store's databases | `systemctl status greptimedb-schema opentelemetry-collector` |
| `FAIL TTL` | a table's own TTL disagrees with `services.greptimedb.tableTtls` | whether the TTL was set on purpose; if so, declare it (see below), otherwise remove the table's own TTL |
| `FAIL R7.2: memory.stat anon ...` | the store's anonymous memory reached `MemoryHigh` (3 GiB) | `systemctl status greptimedb` for its current memory, and what load rose |
| `FAIL R7.2: memory.events high rose ...` | the kernel throttled the store at `MemoryHigh` since the last run | the same as above; throttling slows writes and queries |
| `FAIL R7.2: memory.events oom_kill` or `max rose ...` | the store hit `MemoryMax` (4 GiB) or lost a process to the OOM killer | `sudo journalctl -u greptimedb -n 100 --no-pager` |
| `FAIL R7.2: the kernel OOM killer killed processes ...` or `restarted automatically` | the store was killed or crashed and restarted since the last run | `systemctl show greptimedb -p NRestarts` and `sudo journalctl -u greptimedb --no-pager` around the restart |
| `FAIL R7.2: greptimedb.service has no current invocation` | the store is not running | `systemctl status greptimedb` |
| `FAIL R7.2: no journal entries ...` | the envelope could not read the journal | `systemctl show greptimedb-envelope -p SupplementaryGroups` lists `systemd-journal` |
| `FAIL R7.3: quota ...` or `reservation ...` | the dataset's quota or reservation differs from 16G or 12G | `systemctl status zfs-set-root-greptimedb-quota zfs-set-root-greptimedb-reservation` |
| `FAIL R7.3: used ... of quota` | the dataset is 80% full | `zfs list -o name,used,quota zroot/root/greptimedb` and the size of the WAL and caches under `/var/lib/greptimedb` |
| `FAIL R7.4` | the running store loaded a different users file from the one deployed | restart the store: `sudo systemctl restart greptimedb` |

The R7.2 lines about `high`, `oom_kill`, `max`, OOM kills and automatic restarts each fail one run only, because every run records a new baseline.
For those lines, a `FAILED` followed by `RESOLVED` an hour later records one past event, not a condition that cleared by itself.
The store's restart also restarts `greptimedb-schema`, which reapplies the databases and their retention.

## Testing failure notices

To confirm the envelope and the notifier still work end to end, lower the anonymous-memory threshold with a runtime drop-in and run the envelope:

```sh
printf "[Service]\nEnvironment=GREPTIMEDB_ENVELOPE_ANON_MAX_BYTES=1\n" | sudo systemctl edit --runtime --stdin --drop-in=force-fail greptimedb-envelope
sudo systemctl start greptimedb-envelope
```

The start fails with `FAIL R7.2: memory.stat anon ... >= GREPTIMEDB_ENVELOPE_ANON_MAX_BYTES 1`, and `fleet-alerts` receives `FAILED greptimedb-envelope.service on magnetite`.
Remove the drop-in and run the envelope again:

```sh
sudo systemctl revert greptimedb-envelope
sudo systemctl start greptimedb-envelope
```

The run passes and `fleet-alerts` receives `RESOLVED greptimedb-envelope.service on magnetite`.
If a `FAILED` for the envelope was posted in the previous 15 minutes, both messages are suppressed; wait and repeat.
A runtime drop-in disappears at reboot, but revert it explicitly so the next hourly run is not left failing.

## Rotating credentials

The store's accounts come from the `greptimedb-users` generator, which writes all four passwords, the users file and its public sha256 together.
Regenerate them and deploy:

```sh
clan vars generate magnetite --regenerate --generator greptimedb-users
clan machines update magnetite
```

The deployment restarts `greptimedb.service`, which loads the new users file and restarts `greptimedb-schema`, and `opentelemetry-collector.service`, which loads the new `collector-password`.
The envelope reads `regulator-password` afresh on each run.
R7.4 then compares the sha256 the running store recorded for the users file it loaded with the deployed file's sha256, so the next envelope run fails if the store is still running on the old file.
The deployment also restarts `perses.service`, which loads the new `perses-password`, so the views at `obs.` need nothing.
Fetch the new `perses` password with `clan vars get` only before signing in to the embedded dashboard through the tunnel again.

The R2 token comes from the `greptimedb-r2` generator, whose two hidden prompts take an Object Read & Write token on bucket `sciexp`, minted in the Cloudflare dashboard:

```sh
clan vars generate magnetite --regenerate --generator greptimedb-r2
clan machines update magnetite
```

The deployment restarts `greptimedb.service` with the new environment file.
R7.4 does not cover this credential; a store that cannot reach R2 shows up in R6.4, so run the envelope after the deployment.

### The alerter token

The `alerter` token comes from the shared generator `ntfy-alerter`, whose `token` file is deployed to every host the otel-collector `agent` role reaches, which is every row of `flake.lib.observabilityHosts` (`modules/clan/services/otel-collector/README.md`, "Agent hosts and the host table"), and not to magnetite and cinnabar alone.
cinnabar's per-machine generator `ntfy-alerter-env` derives ntfy's provisioning file `ntfy-env` from that token and a password it hashes and discards.
Regenerating the token also reruns `ntfy-alerter-env`, because it depends on `ntfy-alerter`:

```sh
clan vars generate cinnabar --regenerate --generator ntfy-alerter
clan vars check cinnabar
clan vars check magnetite
```

Land the vars change through a pull request, then deploy from a fresh worktree of `origin/main` as described below.
ntfy accepts only the token in its current `ntfy-env` and answers any other token with 401, so the deployments follow the cutover order, cinnabar then magnetite, back to back:

```sh
clan machines update cinnabar
clan machines update magnetite
```

Between the two deployments magnetite still posts with the old token and every post is refused with 401.
The evaluator records each refused transition as unposted and posts it on its first run after magnetite's deployment, so alerts are delayed, not lost.
A gap over 10 minutes also raises `AlertEvaluatorSilent` from cinnabar, whose dead-man already holds the new token.
A `FAILED` notice refused inside that window is lost: its notifier instance fails, but magnetite's switch runs `reset-failed` before `SystemdUnitFailed`'s 5 min pass; a refused `RESOLVED` is lost too.
After magnetite's deployment, look for refused posts with `sudo journalctl -u 'observability-notify@*' --since '<deploy start>' --no-pager`, and check `fleet-alerts` against `systemctl list-units --failed` on magnetite.

## Agent hosts and their certificates

Every host in `flake.lib.observabilityHosts` (`modules/lib/observability-hosts.nix`) is in the collector's `agent` role, and its `collect` flag decides whether the role runs anything there.
Print each host's flags:

```sh
nix eval --json .#lib.observabilityHosts --apply 'builtins.mapAttrs (_: h: { inherit (h) collect alwaysOn smartDevices; })'
```

A collecting host other than magnetite exports to magnetite's ingress with its own certificate from the per-machine generator `otel-cert`, signed by the shared generator `otel-ca`.
magnetite's `otel-cert` is also the ingress's server certificate, with magnetite's tincr address, `magnetite.vanixiets.internal` and `magnetite.sciexp.internal` as its names.
`otel-ca`'s `ca.key` is never deployed; it signs a certificate only when `clan vars` generates one on the workstation.
Every host trusts `otel-ca`'s `ca.crt`, which reaches the collector as a store path, so a deploy carrying a new CA restarts the collector.

### Adding an agent host

First add the host's row to `modules/lib/observability-hosts.nix` with `collect = false`, for example `<host> = agent [ ] // { collect = false; };`, with `smartDevices` if the host has an NVMe disk to watch and `alwaysOn = true` only for a permanently provisioned host; a darwin host's row also needs `platform = "darwin"` (see "Adding a darwin host").
Then, on the workstation, make the host a reader of the two shared vars and generate its certificate, comparing the hashes of the shared values before and after every command:

```sh
shared() { echo "token=$(clan vars get magnetite ntfy-alerter/token | sha256sum | cut -d' ' -f1) otel-ca=$(sha256sum < vars/shared/otel-ca/ca.crt/value | cut -d' ' -f1)"; }
shared
CLAN_NO_COMMIT=1 clan vars fix <host> --generator otel-ca
shared
CLAN_NO_COMMIT=1 clan vars fix <host> --generator ntfy-alerter
shared
CLAN_NO_COMMIT=1 clan vars generate <host> --generator otel-cert
shared
```

Every `shared` line must equal the first; on any difference stop, restore `vars/` from the last commit, and find the cause before going on.
The token is compared by its decrypted value, never printed, because `clan vars fix` re-encrypts its file for the new reader, so the file's own hash changes by design.
Never run `clan vars generate` on `otel-ca` or `ntfy-alerter`: both are shared, and generating either anew replaces the CA every collector trusts or the token ntfy accepts.
Check the new certificate:

```sh
openssl x509 -noout -subject -ext extendedKeyUsage -in vars/per-machine/<host>/otel-cert/cert.pem/value
openssl verify -CAfile vars/shared/otel-ca/ca.crt/value vars/per-machine/<host>/otel-cert/cert.pem/value
```

The subject is `CN=<host>`, the usage `TLS Web Client Authentication`, and `openssl verify` prints `OK`.
Land the row and the vars through a pull request; while `collect` is false, a deploy uploads the certificate and the token and runs nothing that reads them.
When the host is ready to collect, change its `collect` to `true` in a pull request of that one line, merged immediately before the host's watched deploy, and deploy it from a fresh worktree of `origin/main` once `nixbot-logs queue` prints `Queue is empty`.
After the deploy, `systemctl is-active opentelemetry-collector otel-envelope.timer prometheus-node-exporter` on the host prints `active` three times, its first `otel-envelope` run passes, and `count by (host_name) (system_memory_usage_bytes)` in the dashboard names it.
Then deploy magnetite from the same worktree: its evaluator takes the expected and always-on hosts from the same host table in its own configuration, so until magnetite deploys it neither watches the new host's signals nor reports its silence.
For 30 min after magnetite's deploy, `sudo journalctl -u fleet-alert` on magnetite should show no `[FIRING] RuleSignalMissing` for a rule the new host feeds; on 2026-11-01 one such post for each disk-health rule showed that pyrite's NVMe series were stored under names the rules did not read.

### Rotating otel-ca

Rotate `otel-ca` when its key or any host's `otel-cert` key may be compromised.
The certificates have no revocation: the ingress accepts any unexpired certificate signed by `otel-ca`, and each is issued for 3650 days, so a lost key stays valid until this rotation is done.
Regenerate the CA and then every host's certificate under it:

```sh
CLAN_NO_COMMIT=1 clan vars generate magnetite --regenerate --generator otel-ca
for host in magnetite cinnabar pyrite electrum galena scheelite stibnite; do
  CLAN_NO_COMMIT=1 clan vars generate "$host" --regenerate --generator otel-cert
  openssl verify -CAfile vars/shared/otel-ca/ca.crt/value "vars/per-machine/$host/otel-cert/cert.pem/value"
done
```

Every clan vars command carries `CLAN_NO_COMMIT=1`, because clan otherwise commits the vars itself outside the change; commit them with jj in the rotation's own change.

Every `openssl verify` must print `OK` against the new CA.
Land the vars change through a pull request, then deploy every collecting host and magnetite last, each from a fresh worktree of `origin/main`.
Each deployed agent restarts with the new certificate and CA, and until magnetite is deployed the old ingress and the new agent refuse each other, so the agent's persistent queue holds its exports; once magnetite trusts the new CA, the queues drain.
cinnabar deploys over its public address and pyrite only with someone at it (see "Deploying cinnabar and pyrite"); stibnite is activated at the machine with `just activate`, which reloads its agent because the certificate's hash is in the job's plist; a host whose `collect` is false reads neither file, and its next deploy uploads the new ones.
After magnetite's deploy, check on each agent that `curl -s http://127.0.0.1:8888/metrics | grep '^otelcol_exporter_queue_size'` falls to 0.

### What the certificates do not prove

- Any holder of a certificate from `otel-ca` can write series under any host name: the ingress checks that the certificate is signed by `otel-ca`, not that the `host.name` it sends matches the certificate's name.
  A lost or stolen laptop's key, pyrite's or stibnite's, therefore stays valid until `otel-ca` is rotated, and the rotation above covers stibnite.
- The mesh carries the packets and authenticates nothing here: any tincr member reaches port 4318 on magnetite, and only a certificate gets past the handshake.
- Nothing here proves that a series reached the store end to end: each host's `otel-envelope` judges its own collector's queues and loss counters, and `RuleSignalMissing <host>` reports an always-on host's silence, but no check compares what an agent sent with what the store holds.
- The `alerter` token is on every collecting host, stibnite included, so a compromised stibnite, like a compromised pyrite, can post to any `fleet-*` topic; an anonymous post to a `fleet-*` topic is refused with 403, as one from stibnite was on 2026-11-05.
- `ntfy-send` verifies `ntfy.sciexp.internal` against caddy's root with the store curl on Linux and darwin alike, and the permission hooks post through it, so a server answering for `ntfy.sciexp.internal` on the mesh without a chain to that root receives neither the token nor the message; whoever holds the root's key can still pass, which "Caddy's root certificate" states.

## Ingress and client certificates

magnetite's collector receives the other agents' exports on the receiver `otlp/mesh` at `https://[fd09:836d:82f8:3d7d:9f1b:28b8:f589:3944]:4318`, its tincr address, named `magnetite.sciexp.internal`.
TCP 4318 is open on the mesh interface only, `tinc-vanixiets`.
It speaks HTTP over TLS 1.3 only and requires a client certificate signed by `otel-ca`.
Confirm the listener on magnetite:

```sh
sudo ss -tlnH | grep ':4318'
```

The one line is `[fd09:836d:82f8:3d7d:9f1b:28b8:f589:3944]:4318`, owned by `otelcol-contrib`.
A client without a certificate is refused at the TLS handshake.
Reproduce the refusal from any mesh host, such as stibnite:

```sh
curl -sS --max-time 10 -o /dev/null -w '%{http_code}\n' -k -X POST -H 'Content-Type: application/x-protobuf' \
  'https://[fd09:836d:82f8:3d7d:9f1b:28b8:f589:3944]:4318/v1/metrics'; echo "rc=$?"
```

On 2026-10-29, when the receiver had another address, stibnite printed `curl: (56) OpenSSL SSL_read: OpenSSL/3.5.9: error:0A00045C:SSL routines::tlsv13 alert certificate required`, then `000` and `rc=56`.
TLS 1.3 sends the server's alert after the client's `Finished`, so curl meets it while sending (exit 55) or while reading (exit 56), as timing has it; a client that negotiates at most TLS 1.2 fails the handshake itself (exit 35).
Any of the three is the refusal working; an HTTP status instead of `000` means the ingress accepted a client without a certificate.

## When otel-envelope fails

A `FAILED otel-envelope.service on <host>` notice means at least one clause of that host's collector envelope failed.
Read the run's clause lines on that host:

```sh
sudo journalctl -u otel-envelope -o cat -n 50 | grep '^otel-envelope: '
```

Each run prints one `otel-envelope: <clause> <name>: ok` or `otel-envelope: <clause> <name>: FAIL <detail>` line per clause.
The envelope names the cause, while the evaluator's `[FIRING] RuleSignalMissing <host>` only names a silence: when both arrive for one host, read the envelope first.

| Line | Meaning | Check first |
|---|---|---|
| `C1 telemetry: FAIL` | the collector's telemetry endpoint `127.0.0.1:8888` did not answer on this run and the previous one, so the collector is down or restarting | `systemctl status opentelemetry-collector` and `sudo journalctl -u opentelemetry-collector -n 100 --no-pager` |
| `C2 targets: FAIL <job> down ...` | a target the collector scrapes did not answer 200 within 10 s on this run and the previous one | the job's service: `prometheus-node-exporter` for `node`, `prometheus-smartctl-exporter` for `smartctl`, the collector for `otelcol`, or the named service |
| `C3 queue: FAIL <exporter>/<data type> <size> of <capacity>` | an export queue reached 90% of its capacity | off magnetite, the path to the ingress: magnetite's collector, the listener above, and `ping -6 -c 3 fd09:836d:82f8:3d7d:9f1b:28b8:f589:3944`; on magnetite, the store: `systemctl status greptimedb` |
| `C4 loss: FAIL <series> +<n>` | since the previous run, an exporter gave up on data (`send_failed`), a receiver refused it (`refused`), or, off magnetite, a full queue turned it away (`enqueue_failed`) | `sudo journalctl -u opentelemetry-collector --since -15min --no-pager` for the exporter's or receiver's errors; data in a `C4` failure is lost, not delayed |

On magnetite, refusals by `otlp/mesh` and enqueue failures of the store exporters are back-pressure, not loss: the refused agents keep their data in their own queues and resend it, so they never fail magnetite's `C4`.
`C1` and `C2` fail only on a second missed run in a row, so one missed run during a deploy or a restart passes.
A run with no state file, the first after the unit is deployed, records the counters as its baseline and judges `C1` to `C3` only.
After fixing the cause, run the envelope again instead of waiting 5 minutes; a passing run posts `RESOLVED otel-envelope.service on <host>`:

```sh
sudo systemctl start otel-envelope
```

On magnetite the run at minute `00` of each UTC hour also prints the budget clauses `B1` to `B6`, each a query as `regulator`; a query that cannot reach the store, errors, names a missing table or returns no rows fails its clause.

| Line | Meaning | Check first |
|---|---|---|
| `B1 active-series: FAIL` | `fleet` held over 8,000 series in the last hour | which metric grew, and which recent change added a producer or a label |
| `B2 label-values: FAIL <metric> <label> <n>` | one label of one metric took over 200 values in the last hour | the producer of that metric, for an identifier that should be dropped or aliased |
| `B3 per-host: FAIL <host> <label> <n>` | a host stored over 30 executable names each in at least 30 minutes of the last hour (`<n> standing`), over 200 executable names in 24 hours (`<n> in 24 h`), over 40 unit names (notifier instances apart) or over 30 launchd labels in the last hour | that host's processes and units; for `in 24 h`, a program that takes a new name at each launch, a failure that stays until those names are a day old; a unit pattern in `systemdUnits` that matches more than intended |
| `B4 notifier-instances: FAIL <host> <unit>` | a notifier instance was stored for a unit that is not in that host's `notifiedUnits` | whether the unit should be notified, and if so add it to the host's row in `modules/lib/observability-hosts.nix` |
| `B5 devloop-rows: FAIL` | `devloop` received over 100,000 rows in 24 hours | a receiver replay or a changed nixbot query, which re-sends that query's whole history once (see "Replaying a gap") |
| `B6 ttl: FAIL <database> <ttl>, declared <ttl>` | a database's retention differs from `schema.nix`'s, or is absent | `systemctl status greptimedb-schema`, which sets the retention when the store starts |

`otel-envelope: B3 per-host: launchd_label table absent` is a note, not a failure, printed while no darwin host has stored launchd jobs; since stibnite reports them, the table exists and `B3` counts its labels.
Between budget runs, every run repeats each `B` clause the last budget run failed, its line ending `(carried from the budget run at <time>)`, so a breach stays one failure episode, posting `RESOLVED` only after a budget run passes; a fix therefore shows as resolved at the next minute `00`, or at once with the forced run below.

| Line | Meaning | Check first |
|---|---|---|
| `B0 budget-run: FAIL the last budget run was at <time>, <n> min ago` | no budget run has completed for over 65 minutes | `systemctl list-timers otel-envelope.timer` and the runs at minute `00` in `journalctl -u otel-envelope`, for one killed by `TimeoutStartSec` or a host that was down over the hour |
| `B0 budget-run: FAIL no budget run since this state's first run at <time>` | the state has recorded no budget run in over 65 minutes since it was created | the same; a fresh state waits for the first minute `00` |

To run the budget at once rather than on the hour, set `OTEL_ENVELOPE_FORCE_HOURLY=1` with a runtime drop-in, start the unit, and revert the drop-in, as "Testing failure notices" does for the store's envelope:

```sh
printf "[Service]\nEnvironment=OTEL_ENVELOPE_FORCE_HOURLY=1\n" | sudo systemctl edit --runtime --stdin --drop-in=force-hourly otel-envelope
sudo systemctl start otel-envelope
sudo journalctl -u otel-envelope -o cat -n 50 | grep '^otel-envelope: '
sudo systemctl revert otel-envelope
```

## The darwin agent on stibnite

stibnite, a nix-darwin laptop, runs five launchd jobs from `modules/darwin/otel-collector-agent.nix`, as `modules/clan/services/otel-collector/README.md` ("Darwin agents") describes:

- `org.nixos.otelcol`, the agent, as `_otelcol` (uid 536), kept alive, exporting to magnetite's ingress with stibnite's `otel-cert`;
- `org.nixos.otelcol-process`, a root collector of per-process memory with no listener and no credential, kept alive, feeding the agent on `127.0.0.1:4318`;
- `org.nixos.prometheus-node-exporter`, kept alive, serving only the probe's textfiles on `127.0.0.1:9100`;
- `org.nixos.otel-host-probe`, every 60 s as `_prometheus-node-exporter`, writing launchd job state and `disk0`'s SMART health;
- `org.nixos.otel-envelope`, every 300 s as `_otelcol`, judging the agent and posting its own notices.

Their logs are `/var/log/otelcol/otelcol.log`, `/var/log/otelcol/otelcol-process.log`, `/var/log/otelcol/otel-envelope.log` and `/var/lib/prometheus-node-exporter/otel-host-probe.log`.
Read any job's state, runs and last exit with `sudo launchctl print system/org.nixos.<label>`.
Nothing is collected while stibnite sleeps: interval jobs skip the sleep, and its alerts are frozen until it reports memory again.

A sixth job, `org.nixos.commit-title-record` (`modules/machines/darwin/stibnite/commit-title-record.nix`), runs daily at 07:30 local time as `crs58`, with omp's credentials from that home, and logs to `~/Library/Logs/commit-title-record.log`.
It scores the subjects of the commits that reached `main` since its last run and appends them to the file that the agent ships into `commit_title`.
It builds the program from one commit, `programCommit` in that file, and never from the newest `main`, because it runs unattended with those credentials. Set `programCommit` by hand to a landed commit when `commits-title-record` or the list of projects changes; the job fails while `main` does not contain it.
It reads `main` from `refs/remotes/origin/main` of `~/projects/sciexp/orbifold`, which it fetches into a clone of its own, so a run sees what was last fetched there.
To record older commits, run `nix run .#commits-title-record -- /Users/Shared/vanixiets/commit-title-record/commit-title.jsonl ~/.local/state/commit-title-record/commit-title --since <date>` in a checkout of the repository; scoring a commit again replaces its row.

The store-built collector reaches the ingress through tincr's tunnel interface, which macOS's Local Network setting does not cover, so it needs no allow rule and no signing.

### Adding a darwin host

A darwin host follows "Adding an agent host" with three differences.
Its row names its platform and the one notified label, for example stibnite's `agent [ ] // { platform = "darwin"; notifiedUnits = [ "otel-envelope" ]; smartDevices = [ "disk0" ]; collect = false; }`, and an inventory assertion fails evaluation if `platform` differs from the machine's `machineClass` in `modules/clan/inventory/machines.nix`.
uid and gid 536 must be free on the machine for `_otelcol`; check with `dscl . -list /Users UniqueID` before the first activation.
The row, the role's darwin declarations and the vars of the vars step land in one commit, because a darwin activation from a commit whose `ntfy-alerter` token is not yet encrypted for the host fails to install its secrets.
The vars step is the one above: `CLAN_NO_COMMIT=1 clan vars fix <host> --generator otel-ca` and `--generator ntfy-alerter`, `CLAN_NO_COMMIT=1 clan vars generate <host> --generator otel-cert`, with the `shared` hash check after each, never `clan vars generate` on `otel-ca` or `ntfy-alerter`, and `CLAN_NO_COMMIT=1` on every clan vars command so the vars are committed with jj in the change's own commit.

A darwin host is activated at the machine, not deployed from the workstation.
Before each activation read the last lines of `/var/log/deploy-record.jsonl` and `readlink /run/current-system`, and wait for the person who made any activation in the last hour, because another session may be activating the same machine.
Activate from a fresh worktree detached at `origin/main`, or from the primary checkout when `jj diff --from main@origin --to @ --name-only` lists nothing outside `openspec/` and `logs/`:

```sh
just activate 2>&1 | tee logs/stibnite-$(date +%Y%m%d-%H%M%S).log
```

With `collect` false, the activation installs only the account and the two secrets: `id _otelcol` prints uid 536, and `sudo ls -l` of `/run/secrets/vars/per-machine/<host>/otel-cert/key.pem` and the `ntfy-alerter` token shows `-r--------` owned by `_otelcol`.
Then merge the one-line change removing `collect = false`, activate the same way, and check that `sudo launchctl print system/org.nixos.<label>` shows `state = running` for `otelcol`, `otelcol-process` and `prometheus-node-exporter`, and that `otel-host-probe` and `otel-envelope` are loaded.
Then deploy magnetite, as for any agent host, so that its evaluator expects the new host's darwin signals.

### Reading FAILED otel-envelope on stibnite

`FAILED otel-envelope on stibnite` and `RESOLVED otel-envelope on stibnite`, without `.service`, are the darwin envelope's own notices, posted by its wrapper `observability-notify-run` with the same rules for repeats and the same 15-minute limit as the NixOS notifier.
The envelope's output goes to the file named by its plist's `StandardOutPath`:

```sh
f=$(/usr/bin/plutil -extract StandardOutPath raw /Library/LaunchDaemons/org.nixos.otel-envelope.plist)
grep '^otel-envelope: ' "$f" | tail -n 5
```

That file, `/var/log/otelcol/otel-envelope.log`, also logs the wrapper's posts and any failed post.
Each posted `FAILED` and `STILL FAILING` appends `<epoch> otel-envelope stibnite` to `/var/lib/otel-envelope/notify.log`, which records failures only; the episode stamps are beside it in `/var/lib/otel-envelope`.

| Line | Meaning | Check first |
|---|---|---|
| `C1 telemetry: FAIL` | the agent's `127.0.0.1:8888` did not answer on this run and the previous one | `sudo launchctl print system/org.nixos.otelcol` and `/var/log/otelcol/otelcol.log` |
| `C2 targets: FAIL node ...` or `otelcol ...` | node_exporter or the agent's telemetry did not answer twice | `sudo launchctl print system/org.nixos.prometheus-node-exporter`, or the agent as for `C1` |
| `C3 queue: FAIL otlp_http/ingress...` | an export queue reached 90% of its 400 MiB or 16 MiB | the path to magnetite: `ping6 -c 3 fd09:836d:82f8:3d7d:9f1b:28b8:f589:3944`, tincr, and magnetite's collector |
| `C4 loss: FAIL <series> +<n>` | the agent gave up on, refused or failed to enqueue data since the last run | `/var/log/otelcol/otelcol.log` for the exporter's errors; the data is lost, not delayed |
| `C5 memory: FAIL org.nixos.<label> <n> MiB above its limit` | the job's physical footprint, the MEM field of `/usr/bin/top -l 1 -pid <pid> -stats pid,mem`, exceeded 256 MiB for `otelcol` or 128 MiB for `otelcol-process`, the darwin counterpart of `MemoryMax` | `top -l 1 -pid <pid> -stats pid,mem` again; a footprint that keeps growing is a leak, so kickstart the job after reading its log |
| `C5 memory: FAIL org.nixos.<label>: top failed or did not answer within 10 s` | the clause could not read the footprint, which fails rather than passes | `/usr/bin/top -l 1 -stats pid,mem` by hand |

`C5` reads the footprint, the kernel's own accounting, and not the resident size that `ps -o rss=` shows, which also counts the collector binary's mapped pages: on 2026-11-06 `otelcol-process` read 178 MiB resident against a footprint of 101 MB.
To run the envelope at once rather than wait up to 5 minutes, `sudo launchctl kickstart system/org.nixos.otel-envelope`; a passing run after a posted `FAILED` posts `RESOLVED otel-envelope on stibnite`.
A stopped or unloaded envelope posts nothing itself; `LaunchdJobNotRunning` reports it unloaded, since `org.nixos.otel-envelope` is on the launchd allow-list.

### Clearing a crashed kept-alive job

launchd restarts a kept-alive job about 10 s after it exits and keeps the abnormal exit as the job's last one while it runs, so `LaunchdJobFailed` counts that exit only while the job's launch count rose in the last 30 minutes.
A crash therefore fires 5 minutes after the relaunch and resolves about 35 minutes after it, with no action needed; a job that stays down is reported by `LaunchdJobNotRunning`, and one that relaunches more than 5 times in 15 minutes by `LaunchdJobRestartLoop`.
Read the cause, `sudo launchctl print system/org.nixos.<label>` for `last exit code`, `last exit reason` and `last terminating signal`, and the job's log, and fix it if it will recur.
On stibnite on 2026-11-08 at 03:13:49Z, an activation that changed only `/etc/nix/nix.conf` sent `SIGHUP` to `org.nixos.nix-daemon`, and nix 2.35.3 aborted on its way out (NixOS/nix#16517), leaving `last terminating signal = Abort trap: 6`.
Until a nix release with that fix reaches nixpkgs, any activation that changes `nix.conf` can do this to the daemon.

A job that the activation of a new system restarted raises no alert: for 35 minutes after the activation, `LaunchdJobFailed` leaves out a kept-alive job that was launched once and runs.
A job that stays down or is launched again raises the alert without that delay, and one that crashes later than 10 minutes after the activation raises it when the 35 minutes are over.

To clear the alert sooner, restart the job so that its last exit is a clean one:

```sh
sudo launchctl kickstart -k system/org.nixos.<label>
```

`-k` stops the running instance with `SIGTERM` and starts it again; once the probe reads exit code 0, within a minute, `LaunchdJobFailed` resolves 5 minutes later.
On stibnite on 2026-11-07, `kickstart -k` of `otelcol-process` at 05:48Z, after a `SIGKILL`, left `last exit code = 0`, and `LaunchdJobFailed` resolved at 05:53Z; if `last exit code` stays non-zero after a kickstart, record it.

## Deploying cinnabar and pyrite

cinnabar's switch restarts `tincr-vanixiets` when a member's host file changed, which cuts a deploy that runs over the mesh, so deploy it over its public address:

```sh
clan machines update cinnabar --target-host root@49.13.68.78
```

pyrite is a laptop that recovers from a failed resume or a lost network only with someone at it, so deploy it, or restart its network, only while someone is physically at pyrite, on mains power and its LAN, over its LAN address: `clan machines update pyrite --target-host root@<pyrite's LAN address>`.
stibnite's `/etc/nix/machines` lists pyrite as an x86_64-linux builder, so a build started on stibnite can run on pyrite; while pyrite must not be touched, name magnetite as the only builder:

```sh
nix build --option builders "$(grep -F '9f1b:28b8:f589:3944' /etc/nix/machines)" <installable>
```

## Deploying the alerting changes

Alerting spans two hosts, and ntfy refuses a token it does not know even on an open topic, so changes that touch the token or ntfy's access entries deploy in a fixed order.
The S3 cutover took three deployments, each from a fresh worktree of `origin/main` and only when `nixbot-logs queue` prints `Queue is empty`:

1. cinnabar: ntfy provisions `alerter` and its token and separates mesh clients as visitors; there are no access entries yet, so every publisher still works.
2. magnetite: the evaluator and the notifier start posting with the token.
3. cinnabar: ntfy gains `auth-access` (`alerter:fleet-*:rw`, `*:fleet-*:ro`) and the dead-man starts.

Roll back in the reverse order: redeploy cinnabar without the access entries first, then revert magnetite to anonymous posting, and only then remove the provisioning.
Removing `alerter` from `ntfy-env` deletes the user and its token at ntfy's next start, and every token-bearing post is then refused with 401.

## Querying agent sessions

Agent sessions are stored in the `agent` database on magnetite, read with `obs-query`.
Magnetite, pyrite and stibnite can also send a copy to the Langfuse Cloud project (EU), read with `langfuse-query`.
They don't at present: `flake.lib.sendToLangfuse` in `modules/lib/observability-hosts.nix`, the one switch for the fleet, is `false`.
`langfuse-query` still reads what was sent before, for as long as Langfuse keeps it; a session that is missing there is in the `agent` database.
Set the switch to `true` and deploy the three hosts to send again: the keys, the configuration and the alert rule `LangfuseSendFailing` all follow it.

Both commands are read-only from the workstation, and both run from a vanixiets checkout.

Use `obs-query` for SQL over what the fleet stored: full-text search with `matches_term` over Claude Code's prompts and responses in `agent.session_event`, its commands, tool input and costs there, and omp's spans with tool arguments and results in `agent.agent_span`.
It is the only store with Claude Code's full content, and it keeps 30 days.
Use `langfuse-query` for a trace as a tree, the traces of a session, and tokens and cost per trace.
omp's traces render fully there, model calls with their input and output and tool calls with their arguments, while Claude Code's carry no assistant text.

```sh
just obs sql agent --table "SELECT ts, host_name, session_id, event_name FROM session_event WHERE matches_term(prompt, 'deploy') ORDER BY ts DESC LIMIT 20"
just obs sql agent --table "SELECT \"timestamp\", trace_id, span_name FROM agent_span WHERE \"span_attributes.gen_ai.tool.call.arguments\" LIKE '%nix build%' LIMIT 20"
just obs sql agent --table "SELECT session_id, sum(cost_usd_micros) / 1e6 AS usd FROM session_event WHERE ts > now() - '1d'::interval GROUP BY session_id ORDER BY usd DESC LIMIT 10"
```

```sh
just obs langfuse --table traces --user cameron --from 1d
just obs langfuse --table trace <trace-id> --chars 80
just obs langfuse --table session <session-id>
just obs langfuse --table search 'nix build' --from 7d
```

`traces` lists each trace's root observation, newest first, with its observation count, tokens and cost from Langfuse's metrics API; `trace` prints one trace's observations depth first with type, name, model, input and output cut to `--chars`, token usage and cost; `session` is `traces` for one session id; `search` finds observations whose input or output contains whole words of the text, case-insensitively.
Each prints JSON, or an aligned table with `--table`.
`langfuse-query api` runs the official Langfuse CLI (`pkgs/by-name/langfuse-cli`) for anything else on its read allow-list: `observations list` (every filter, including the structured `--filter` JSON), `metrics get`, `scores list`, `score-configs`, `comments`, `models` and `health`.
`langfuse-query api help observations list` and `langfuse-query api schema --json` describe them and need no key.

Langfuse Cloud's v4 API has no traces or sessions resource: a trace is the observations sharing a trace id and a session those sharing a session id, which is how the subcommands read them.
Its full-text search is the `matches` operator on `input` and `output`, which matches whole tokens, not substrings inside one, and one request can search only one of the two fields.

The app's key is a Viewer key, so Langfuse's server refuses writes too; the collectors' key is an Application key, which can't read or delete.
The Viewer key is the clan secrets `langfuse-viewer-public-key` and `langfuse-viewer-secret-key`, encrypted to the operator and no machine, and `clan secrets users add-secret <user> <secret>` for both adds another reader; the Application key is the shared clan var `langfuse/{public,secret}-key`, encrypted to magnetite, pyrite, stibnite and the operator, and deployed to the three hosts only while `flake.lib.sendToLangfuse` is on.
`langfuse-query` decrypts its key with the caller's own sops age identity at each run and hands it to the CLI in its environment, never an argument or a file, and exits 1 with one line when the identity cannot decrypt it.
The wrapper also refuses locally: any action off the allow-list, and any of the CLI's global options but `--json`, exits 2 before a request is made, and `checks.x86_64-linux.langfuse-query` refuses every non-GET operation of the packaged CLI's contract and fails if the app reads any key file but the Viewer key's.

## Querying devloop

S2 copies the dev loop into the `devloop` database on magnetite: every finished nixbot attribute and build, every gitea-mq batch transition and, since S4, every activation of each collecting host.
The store keeps one row per key and time for 365 days, and no error text, log line or message body is stored.
Every night `devloop-reconcile` compares the previous UTC day with the sources, so a gap reaches `fleet-alerts` within a day.

### Reaching the SQL API

The `delivery` view at `obs.` charts the way of a change to the servers and nixbot's evaluations.
For any other query, both read-only accounts can read `devloop`.
`perses` does so from the workstation through the tunnel of "The operator's fallback: the embedded dashboard", and `regulator` through `obs-query`.
In the embedded dashboard, set the connection database to `devloop` and use Table Query.
From a vanixiets checkout on the workstation, `just obs sql <database> '<sql>'` runs one SQL statement as `regulator`, and `just obs promql '<query>'` one PromQL query against `fleet`, a range query with `--start`, `--end` and `--step`; both wrap `nix run .#obs-query`, whose `tql <database> '<tql>'` runs TQL.
The query travels to magnetite over SSH on standard input, and there `sudo` reads the password and curl receives it through a file descriptor, so neither the query nor the password appears on a command line and the password never leaves magnetite.
Each prints the store's JSON answer, or an aligned table with `--table`, and exits 1 when the store reports an error, whether by HTTP status or in an answer's body.

```sh
just obs sql devloop --table 'SHOW TABLES'
just obs promql --table 'count(up) by (host_name)'
```

The first lists the tables, and the second counts each host's `up` series in `fleet`.
The database is `obs sql`'s first argument, or the embedded dashboard's connection database; a query run against `public` finds no table.

On magnetite itself, which needs no checkout, query with curl in bash; the statement goes on standard input and the password through a file descriptor, as `obs-query` sends them:

```sh
printf '%s' 'SHOW TABLES' |
  curl -sS --fail-with-body \
    --config <(printf 'user = "regulator:%s"\n' "$(sudo cat /run/secrets/vars/per-machine/magnetite/greptimedb-users/regulator-password)") \
    -H 'x-greptime-db-name: devloop' --data-urlencode 'sql@-' http://127.0.0.1:4000/v1/sql | jq .
```

For PromQL, send `--data-urlencode 'query@-'` to `http://127.0.0.1:4000/v1/prometheus/api/v1/query` with `x-greptime-db-name: fleet`.

The queries below quote identifiers in double quotes, as `SHOW CREATE TABLE` prints them.

### The tables

`flake.lib.otelCollectorSchema.devloop.tables` in `modules/clan/services/otel-collector/schema.nix` is the one list of tables and columns, and the store keeps nothing outside it.

| Table | One row per | Columns | Key | Time index |
|---|---|---|---|---|
| `ci_attribute` | finished attribute of a nixbot build | `build_id`, `attr`, `system`, `status`, `cached`, `abandoned`, `drv_path`, `outputs_out`, `started_at`, `finished_at`, `eval_wall_ms`, `eval_alloc_bytes`, `commit_sha`, `branch`, `pr_number`, `project`, `built` | `build_id`, `attr` | `finished_at` |
| `ci_build` | finished nixbot build | `build_id`, `created_at`, `started_at`, `finished_at`, `eval_duration_ms`, `status`, `pr_number`, `branch`, `project`, `commit_sha`, `merged_pr_number` | `build_id` | `finished_at` |
| `main_event` | push to a repository's default branch (`moved`), verdict on it (`judged`), and result of an effect that ran for it (`stepped`) | `project`, `kind`, `commit_sha`, `step`, `subject`, `actor`, `pushed_at`, `status`, `build_number`, `checks`, `failed`, `failing`, `texts`, `findings`, `brought_by`, `ts` | `project`, `kind`, `commit_sha`, `step` | `ts` |
| `scheduled_run` | ended run of a step that nixbot started by a repository's schedule | `project`, `schedule`, `step`, `status`, `ts` | `project`, `schedule`, `step` | `ts` |
| `batch_event` | gitea-mq batch transition | `batch`, `msg`, `build`, `sha`, `failed_check`, `members`, `landed`, `ejected`, `builds`, `flaky`, `ts` | `batch`, `msg` | `ts` |
| `mq_event` | gitea-mq queue entry, batching or exit | `pr`, `msg`, `position`, `head`, `batch`, `reason`, `ts` | `pr`, `msg` | `ts` |
| `alert_event` | alert instance's transition, from fleet-alert's transition file | `rule`, `instance`, `host`, `severity`, `state`, `fired_at`, `audience`, `told_person_at`, `ts` | `rule`, `instance` | `ts` |
| `deploy_record` | deploy record line of a host: an activation, or a hold, release, converged, rejected or waiting line, told apart by `kind` | `host`, `kind`, `closure`, `previous_closure`, `generation`, `commit`, `hold`, `release`, `by`, `session`, `until`, `converged`, `rejected`, `reason`, `waiting`, `ts` | `host` | `ts` |
| `deploy_request` | ended request to the fleet deployer for a deploy of a machine | `id`, `host`, `commit`, `closure`, `outcome`, `finished_at`, `ts` | `id` | `ts` |
| `release` | release: a commit on the branch `deploy` signed with a steering key | `release`, `commit`, `position`, `ts` | `release` | `ts` |
| `deploy_head` | reading of the head of `deploy`, every 15 min | `head`, `unreleased`, `unreleased_since`, `ts` | `head` | `ts` |
| `export` | push to the `main` of the repository nixbot builds, and the public commit it became | `project`, `source_commit`, `public_commit`, `changed`, `ts` | `project`, `source_commit` | `ts` |
| `episode` | episode of an alert, made by `fleet-records` | `episode`, `watcher`, `rule`, `rule_version`, `host`, `subject`, `severity`, `since`, `last_seen`, `told_at`, `audience`, `told_person_at`, `ended_at`, `ended_why`, `fired_at` | `episode` | `fired_at` |
| `deploy` | attempt to bring a host to a system, made by `fleet-records` | `deploy`, `host`, `way`, `request`, `commit`, `release`, `closure_before`, `closure`, `changed`, `activated_at`, `ended_at`, `ended`, `began` | `deploy` | `began` |
| `rule_change` | change of an alert rule, made by `fleet-records` | `rule`, `rule_version`, `change`, `link`, `changed_at` | `rule`, `rule_version` | `changed_at` |
| `look` | source and hour that `fleet-records` read; with the source `alerts`, an hour in which the alert rules were evaluated, or a gap between evaluations | `source`, `subject`, `covers_from`, `covers_to`, `ended`, `missing`, `ran_at` | `source`, `subject` | `ran_at` |
| `main_head` | the merge queue's reading of main's head at GitHub, about every 15 min for each repository it serves | `project`, `commit_sha`, `skip_ci`, `ts` | `project`, `commit_sha` | `ts` |
| `eval_run` | nixbot evaluation, from its `evaluation finished` journal line | `build_id`, `evaluator`, `evaluator_version`, `workers`, `max_memory_mib`, `memory_max_bytes`, `memory_peak_bytes`, `oom_kill`, `wall_ms`, `user_ms`, `system_ms`, `budget_kills`, `worker_kills`, `exit_status`, `ts` | `build_id` | `ts` |
| `runtime_test_result` | runtime test in a weekly run on pyrite | `host`, `test`, `revision`, `drv_path`, `class`, `limit_s`, `outcome`, `script_ms`, `build_ms`, `available_mib`, `zfs_cache_mib`, `needed_mib`, `reason`, `finished_at` | `host`, `test` | `finished_at` |
| `commit_title` | non-merge commit on `main` of the followed repository, per version of the scoring question | `project`, `commit`, `score`, `model`, `rule_version`, `landed`, `received_at`, `ts` | `project`, `commit`, `rule_version` | `ts` |
| `login_event` | login a collecting NixOS host's sshd accepted | `host`, `account`, `method`, `key_type`, `fingerprint`, `source_address`, `source_port`, `pid`, `detail`, `boot_id`, `received_at`, `ts` | `host`, `account`, `method`, `key_type`, `fingerprint`, `source_address`, `source_port`, `pid` | `ts` |

- `ci_attribute.status` is nixbot's attribute status: `succeeded`, `skipped_local` (already in the cache, not built), `failed`, `failed_eval`, `dependency_failed`, `ignored_failure`, `cancelled`, `building` or `pending`.
- `abandoned` is true only for an `ignored_failure` row whose error is nixbot's abandonment marker, an optional attribute that had not finished when the required attributes had settled; other `ignored_failure` rows are real failures of optional attributes.
  Both come only from vanixiets builds before the darwin checks became required (2026-11-25); the column stays so that a window reaching back over them reads them right.
- `built` is true when nixbot's log of the attribute is long enough to hold Nix's announcement of its build, and false when Nix only fetched the output from the cache, which nixbot also records as `succeeded` with `cached` false.
  It is a heuristic on the log's length: a fetch that Nix announces has as long a log, so a query for builds filters `NOT cached AND built`, and a build whose log nixbot lost has `log_size` 0 and reads false.
  `built` is null, and the row not judged, where a length to compare is missing and on a row stored before the column existed that no replay has filled.
- `outputs_out` is the attribute's `out` output path; `commit_sha`, `branch`, `pr_number` and `project` (`owner/name`) are its build's.
- `pr_number` is set for pull-request builds, and stays on the attribute rows of one whose build a push to `main` took over; `gitea-mq/batch/<n>` builds have none.
- `ci_build.created_at` is when nixbot queued the build and `started_at` when it started; a build cancelled before it started has no `started_at`.
- `ci_build.project` is the build's repository as `owner/name`; builds stored before the column existed carry the repository their attribute rows name, written once by `devloop-classify-builds`, or `unknown` when they have none.
- `ci_build.commit_sha` is the build's commit, and `merged_pr_number` the pull request whose build a push to `main` or a merge-queue batch took over: nixbot reuses a build for an identical tree, clears `pr_number` and keeps the number there.
  `devloop-classify-builds` writes, once after any deploy that changes the build export query, the commit a row's attribute rows name where `commit_sha` is null, and their pull-request number into `merged_pr_number` where the row has neither number; `pr_number` stays nixbot's own.
- `batch_event.msg` is one of `batch formed` (with `members`), `batch built` (with `build` and `sha`), `batch landed` (with `sha`), `batch bisecting` (with `build` and `failed_check`) and `batch done` (with `landed`, `ejected`, `builds` and `flaky`); `ts` is the journal's time of the line.
- A bisected batch repeats `batch built`, `batch landed` and `batch bisecting`, and each repetition is its own row, because its time differs.
- `mq_event.msg` is one of `enqueued PR` (with `position` and `head`, the pull request's head commit at enqueue), `pr batched` (with `batch`) and `pr dequeued` (with `reason`, and `batch` when the entry was in one); `reason` is `merged` for a landing and otherwise the exit gitea-mq names, such as `check_failed`, `conflict`, `pushed` or `blocked`.
  A pull request queued twice has two `enqueued PR` rows, told apart by `ts`.
- `deploy_record.closure` is the system the host activated and `previous_closure` the one it replaced; a record without `previous_closure` is a boot, not a deploy, and `ts` has whole seconds.
- `release` and `deploy_head` are written by `release-record.service` on magnetite, which reads the public repository without a credential; until the first release makes the branch `deploy`, both are empty and the unit succeeds.
- `main_head` is written from the merge queue's `main read` journal lines (`modules/nixos/gitea-mq-main-read.patch`); the queue reads with its own GitHub App, so nixbot has no part in it, and `skip_ci` is whether the commit's message holds one of the marks for which nixbot builds nothing.
  `release.commit` is the `main` commit released, `position` the number of `deploy`'s own commits it holds, a later release always having more, and `ts` its commit time, which the signing workstation's clock set; order releases by `position`, since that clock can be wrong.
  A commit that verifies against no steering key has a row in `deploy_head` when it was the head, and none in `release`.
  `deploy_head.unreleased` is the number of commits on `main`'s first-parent line beyond the newest release's, null while there is no release, and `unreleased_since` the commit time of the oldest of them, null when there is none.
- `ci_build.branch` is `main` for a pull request's build too, where it is the base branch; a build of a push to `main` has no `pr_number`.
- `scheduled_run.status` is `succeeded` or `failed`; a run has a row once it ends. The query reads the runs that started in the last 2 days, so an outage of the collector longer than that loses the runs before. A failed run's error text stays in nixbot, because it may hold anything.
- `commit_title.score` is how idiomatic a model finds the commit's subject, from 0 to 3 with two decimals: the median of three answers to the question that `just commits propose` in `sciexp/orbifold` asks before a pull request opens, which refuses a title below 1.8. The subject itself is not stored; `git show <commit>` has it.
  `project` is the member the commit changes first, such as `ironstar` or `vanixiets`, and `root` outside the members. `ts` is the committer date, `landed` whether the commit is on `main`, and `received_at` when the store wrote the row.
  `rule_version` is a hash of the question, the model and the number of answers. Scores of two versions do not compare, and a commit scored with both has two rows, so a query over a change of version takes one row per commit.
- `main_event` says what state `main` is in, which `ci_build` cannot. A push whose files nixbot has built already gets no build of its own. A second pull request with an older one's content takes over that one's build, which then reads as a build of a push to `main`.
  nixbot's work queue names each push GitHub reported and the commits each finished build stands for; the query reads the ten newest pushes of each repository that nixbot builds.
  The collector's role reads the queue only through the view `devloop.work_queue_event` in nixbot's database, which `devloop-pg-grants` makes; it holds no right on `work_queue`, whose `payload` nixbot may change.
  A step named `check-texts-of-<name>` that fails reports by its log's last line, `texts-of-main: <name> findings=<n> commit=<40 hex digits>` or `texts-of-main: <name> not-judged`.
  nixbot keeps the end of a failed step's log in `effect_runs.error`, which the collector's role may not read; the view `devloop.text_check` gives it that line's name, kind, number and commit only (`texts`, `findings`, `brought_by`).
  nixbot keeps the last eight different lines of the last 30. When one of the 30 begins with a word or nothing and then `> `, it keeps only lines of that form, and it puts a line that begins with `Reason:` last. So such a check must print neither near its end. nixbot also reads standard output and standard error side by side, so the check must write both to one of them. Otherwise the alert says that the check failed.
  The state of `main` is the last `judged` row of the newest `pushed_at` that has one; a build that is running, or running again, has none.
  A push to `main` reuses the build of its merge-queue batch, whose branch stays `gitea-mq/batch/<n>`, so the builds of commits on `main` are the succeeded ones without a `pr_number` on either; the commits inside a batch have a cancelled build or none.
  The push clears `pr_number` in `ci_build` only, so for an attribute's lane join `ci_attribute` to `ci_build` on `build_id`.
- An empty value is stored as `NULL`.

`alert_event.state` is `fired` when the alert began, `resolved` when it ended, or `told` when it was first posted to a person, each in a row of its own; `instance` is the instance's labels as sorted `k=v` pairs joined by `,` and `host` its `host_name` label.
An info instance whose rule has no text for its end, or an instance never posted, is resolved by its deletion from the evaluator's state, so it has a `resolved` row though no RESOLVED was posted.

In `alert_event`, `rule`, `instance` and `fired_at` identify an episode, which is one alert from its beginning to its end: `fired_at` is when it first began, and it is the same in every row of the episode.
A condition that returns within 30 minutes of its end continues the episode, so a further `fired` row has the old `fired_at`.
`audience` is `agents` or `person`, and `told_person_at` is when the alert was first posted to a person.
Rows written before these columns existed have neither, and a `fired` row among them has no `fired_at`; an empty field there means not known.

A row that arrives again with the same key and time replaces the stored one, because the tables are created with `append_mode = 'false'`; the collector re-reads every nixbot row about five times while it is younger than five minutes, and the store keeps it once.

`deploy_request` is a copy of the deployer's own record on cinnabar, which `deploy-request-record.service` makes after each request. The reason, the command, the requester and the session stay in `/var/lib/fleet-deployer/requests.jsonl` there. `ts` is when the request began and `finished_at` when it ended. A release of a hold and a request that names no machine have no row. A line without the expected form is counted, and the unit fails once for it.

`export` links the merge of a change to its deployment.
Changes are merged in the private repository `sciexp/orbifold`, and its directory `platform/vanixiets` is then published as this repository, which the servers follow.
So `batch_event.sha` names a commit of the private repository, and `deploy_record.commit` one of the public repository.
To go from a deployment to the merge, join `deploy_record.commit` to `export.public_commit`, and `export.source_commit` to `batch_event.sha`.

- `project` is the name of the published directory, here `vanixiets`.
- `changed` is true when a commit of the push touched that directory. Otherwise `public_commit` is the commit that was public before.
- `ts` is when the publishing step ended.
- Several rows can have the same `public_commit`. When the step of a push fails or holds the commit back, the row gets the commit and time of the next step that publishes.
- A host takes only released commits, so `deploy_record` does not name every `public_commit`. The deployment of a later public commit contains the earlier ones; `ts` orders them.

`export-record.service` on magnetite writes this table every 5 min.
It reads the pushes and the steps `publish-vanixiets` from nixbot's database, and the order of the commits from nixbot's clone.
The public commit comes from this line in the log of the step:

```text
PUBLISHED member=vanixiets here=<commit> there=<public commit> state=<state>
```

Each run appends the pushes that its file lacks.
The first run, and a run after an outage, therefore record everything that nixbot still holds, which is 90 days.
Two kinds of push are left out: the oldest one in nixbot's database, and one that was removed from `main` before it was published.

The unit runs under nixbot's account. Of nixbot's state directory it sees only the logs of the steps and that clone, and `InaccessiblePaths` hides nixbot's secrets and forge token from it.
Its file, `/var/log/export-record/exports.jsonl`, names commits of a private repository, so only the collector's group may read it.
If `FAILED export-record.service on magnetite` is posted, `journalctl -u export-record` on magnetite has the error. The next successful run records what is missing.

`episode`, `deploy`, `rule_change` and `look` are made from the other tables by `fleet-records.service` on magnetite, which every 5 min reads the last 90 days and writes the rows that are missing or have changed. A row that is written again keeps its key and time. A null means that something is not known.
In `look`, the rows with `source = 'alerts'` and `subject = 'evaluator'` come from the evaluator's file `/var/lib/fleet-alert/evaluated`: `complete` for an hour or part of an hour in which every rule was evaluated, `failed` for a gap.

### Accepted SSH logins

`login_event` holds one row per login that the SSH server of a collecting NixOS host accepted, kept for `devloop`'s 365 days.
The host's collector reads the lines of `sshd.service`'s journal that begin `Accepted `, selected by the unit, a field journald sets itself, so no other process on the host can add a line the receiver reads.
The collector takes each line apart on the host and sends only the columns; the line itself is never stored.

- `host` is the sending collector's host name, and `pid` the `sshd-session` process that logged the line.
- `method` is the method sshd names, `publickey` for every login the fleet's sshd configuration allows today, or `unparsed` for a line that begins `Accepted ` but that the collector could not take apart, whose account, key and source are then null.
- `key_type` and `fingerprint` are as sshd prints them, such as `ED25519` and `SHA256:` followed by 43 characters, and the same as `ssh-keygen -lf` prints for the public key; a login by another method has neither.
- `detail` is what follows the fingerprint, which for a certificate is its ID, serial and authority, and is otherwise null.
- `ts` is when `sshd-session` wrote the line, the journal's `_SOURCE_REALTIME_TIMESTAMP`, and `received_at` when the store wrote the row, by the store's own clock, whatever the sender stamped; a host that was off the mesh sends its backlog with old `ts` and new `received_at`.
- Every column the line names is part of the key, so a second write with the same key and time replaces only the row of the same login, and a row sent with another account or fingerprint is a row of its own.

The receiver's first start reads every boot the host's journal still holds, so a deploy that brings it adds that history at once, about 13,000 rows across the three servers in December 2026.
List one host's logins of the past day:

```sh
just obs sql devloop --table "$(cat <<'SQL'
SELECT "ts", "account", "method", "key_type", "fingerprint", "source_address", "received_at"
FROM "login_event"
WHERE "host" = 'pyrite' AND "ts" >= now() - INTERVAL '1 day'
ORDER BY "ts"
SQL
)"
```

`SshLoginWithUndeclaredKey` judges these rows every minute against the declared set, `pkgs.login-envelope-fingerprints.rowsOf flake.lib.loginEnvelope`, built with magnetite's system and written into the evaluator's configuration in place of the rule's `@declaredLogins@`: one row per host, account, key type and fingerprint, with whether the line carries a forced command or a source restriction.
It is the same set every NixOS host's machine check holds that host's authorized keys to, so a key declared in the repository is in it once the commit that declares it is deployed to magnetite.
Keys an account reads from its home `~/.ssh/authorized_keys` (magnetite's and pyrite's sshd read that file) and Gitea's keys on magnetite are never in it.
The rule selects rows by `received_at`, not `ts`, so a host's backlog is judged when it arrives; a key change therefore deploys magnetite first, and a withdrawn key that still logs in on a host not yet deployed fires, which is wanted.
The rule judges only logins whose `ts`, the login's own time from the journal in UTC, is at or after its start time, `loginJudgedFrom = "2026-12-20T00:00:00Z"` where `modules/nixos/fleet-alert.nix` renders the evaluator's rules (the parameter is described in `modules/nixos/fleet-alert/rules.nix`).
Logins before the start time are recorded in `login_event` and never judged, so the journal history a receiver's first start replays posts only for the logins after it.
The start time is not a moving window: it stays where it is, and it is never raised to silence a post; a post for a login after it is handled as below.

#### When SshLoginWithUndeclaredKey fires

If login keys changed today and the fingerprint is the new or the old key, deploy magnetite and then the host; the instance resolves 12 h after the last such login arrived.
Otherwise treat the host as entered.
On the host, `sudo ssh-keygen -lf /etc/ssh/authorized_keys.d/<account>` and `sudo ssh-keygen -lf ~<account>/.ssh/authorized_keys` find the line with the fingerprint; remove a hand-added one, then list every login by that fingerprint across the fleet:

```sh
just obs sql devloop --table "$(cat <<'SQL'
SELECT "ts", "host", "account", "source_address", "received_at"
FROM "login_event"
WHERE "fingerprint" = 'SHA256:<fingerprint>'
ORDER BY "ts"
SQL
)"
```

and replace what the account could read.
An instance with `method=unparsed` and `null` labels is a line the collector could not take apart: read the host's `journalctl -u sshd.service -g '^Accepted '` around the value's times and the parser in `flake.lib.sshLoginRecord`.

If `fleet-alert.service` itself is down for longer than the rule's 12-hour window while the store keeps writing, rows age out of the window unjudged; the dead-man on cinnabar announces that outage as `AlertEvaluatorSilent`.
After such an outage, run the rule's query once by hand on magnetite over the outage, its window widened to cover it (here 3 days):

```sh
config=$(systemctl show -P Environment fleet-alert | tr ' ' '\n' | sed -n 's/^FLEET_ALERT_CONFIG=//p')
jq -r '.rules[] | select(.alert == "SshLoginWithUndeclaredKey") | .expr' "$config" |
  sed "s/INTERVAL '12 hours'/INTERVAL '3 days'/" |
  curl -sS --fail-with-body \
    --config <(printf 'user = "regulator:%s"\n' "$(sudo cat /run/secrets/vars/per-machine/magnetite/greptimedb-users/regulator-password)") \
    -H 'x-greptime-db-name: devloop' --data-urlencode 'sql@-' http://127.0.0.1:4000/v1/sql | jq .
```

#### Tern attaches

A Tern session starts without sshd, so `login_event` also holds one row per viewer that Tern let in on a NixOS host whose `vanixiets.ternRemote` is enabled.
Its `method` is `tern`, `key_type` is null because Tern's line has none, `detail` is the comment the viewer sent with its key, and `pid` is the serving process.
A line that ends `logged in` and that `flake.lib.ternAttachRecord` cannot take apart is stored with method `tern-unparsed`.
`TernAttachWithUndeclaredKey` judges these rows against `flake.lib.tern.attachEnvelope`, the attach keys declared for each session host, which magnetite's build writes into the rule; so a key change deploys magnetite first, as for sshd.
The two sets are separate, though crs58's login key is in both on the hosts whose record in `flake.lib.tern.hosts` sets `acceptsLoginKey`: a key declared for logins alone does not make an attach declared, nor an attach key a login.
`SshLoginWithUndeclaredKey` and `SshLoginRecordSilent` leave these rows out, and judge a row with no method as sshd's.

When it fires and no attach key changed today, end the sessions on that host with `sudo systemctl stop tern-remote` and `sudo systemctl kill tern-remote`, then compare the unit's `--authorized-keys` file with the declared keys.
With every attach key withdrawn, the rule reports every attach.

What this record does not cover:

- A session's shell runs in Tern's unit and can write lines the receiver reads, so a row after the first of an attach may be false; the row of the attach itself is written before its shell starts.
- No alert says that a session host sent no attach, since a day without one is ordinary; a Tern version that words the line without `logged in` at its end stops the record silently, so `checks.x86_64-linux.tern-attach-line` lets a client attach to the packaged Tern and fails when the expression no longer takes its line apart.
- The Macs' attaches stay in `~/Library/Logs/tern-remote.log` on the Mac.

What the record and its alerts do not protect against:

- Root on a host can stop its collector or this receiver, or write forged lines from then on; rows the collector already exported are out of its reach.
- A stopped collector on magnetite or cinnabar raises `RuleSignalMissing <host>`; a receiver that stops while its collector runs, on any collecting NixOS host that sends host memory, raises `SshLoginRecordSilent` after a day without a login row; no comparison of a host's journal with its stored rows runs, so a receiver that loses some lines and keeps others raises nothing.
- Any holder of an `otel-ca` certificate can add false rows under any host name, but cannot change or remove a stored row; a false row can raise `SshLoginWithUndeclaredKey`.
- `admin` on the store, root on magnetite, whoever holds the R2 bucket's credentials or the Cloudflare account, and the 365-day retention can delete rows; root on magnetite can also change the rule, its declared set or the evaluator.
- Logins to the initrd's SSH server, which unlocks disks at boot, and any login while a host's journal is not persisted, are not recorded.
- The Macs are not covered: their sshd writes no accepted-login line that the unified log keeps, and reading that log needs root or the `admin` group.
- Gitea, not the repository, decides the SSH keys of its `gitea` account on magnetite, so `SshLoginWithUndeclaredKey` does not judge that account's public-key logins: the forge's administrator creates its accounts (`DISABLE_REGISTRATION = true` and `ENABLE_AUTO_REGISTRATION = false` in `modules/nixos/gitea.nix`), their holders add SSH keys on `git.scientistexperience.net`, and each login with such a key, under Gitea's forced command, is recorded with account `gitea`.

### Example queries

Each question covers the past 7 days.

Formation to land is, for each batch, the time from its `batch formed` row to its `batch done` row.
`batch done` occurs once per batch; the `batch landed` rows of a bisected batch are kept but are not the endpoint.

```sql
SELECT f."batch" AS "batch",
       CAST(CAST(d."ts" AS BIGINT) - CAST(f."ts" AS BIGINT) AS DOUBLE) / 1000000.0 AS "formation_to_land_s"
FROM "batch_event" AS f
JOIN "batch_event" AS d ON d."batch" = f."batch"
WHERE f."msg" = 'batch formed'
  AND d."msg" = 'batch done'
  AND d."ts" >= now() - INTERVAL '7 days'
ORDER BY f."batch"
```

Queue wait is the 50th, 90th and 99th percentile of `started_at - created_at` over the first attempt of each pull-request build that started.
A pull-request build is one the delivery view puts in its pull-request lane: not on a `gitea-mq/batch/` branch, with `pr_number` or `merged_pr_number` on any of its `ci_build` rows, or building a head the merge queue recorded at enqueue.
A restarted build keeps its `build_id` and `created_at` and gets new start and finish times, so the store holds a second `ci_build` row for it whose wait counts from the original creation; only the row with the smallest `finished_at` per `build_id`, the first attempt, is counted.
ADR-005 D5-R4's objective is a 90th percentile of at most one hour.

```sql
SELECT percentile_cont(CAST(CAST(c."started_at" AS BIGINT) - CAST(c."created_at" AS BIGINT) AS DOUBLE) / 1000000.0, 0.5) AS "p50_s",
       percentile_cont(CAST(CAST(c."started_at" AS BIGINT) - CAST(c."created_at" AS BIGINT) AS DOUBLE) / 1000000.0, 0.9) AS "p90_s",
       percentile_cont(CAST(CAST(c."started_at" AS BIGINT) - CAST(c."created_at" AS BIGINT) AS DOUBLE) / 1000000.0, 0.99) AS "p99_s",
       count(*) AS "builds"
FROM (SELECT b."created_at", b."started_at", b."finished_at", b."branch",
             row_number() OVER (PARTITION BY b."build_id" ORDER BY b."finished_at") AS "attempt",
             max(CASE WHEN b."pr_number" IS NOT NULL OR b."merged_pr_number" IS NOT NULL OR e."head" IS NOT NULL THEN 1 ELSE 0 END) OVER (PARTITION BY b."build_id") AS "numbered"
      FROM "ci_build" AS b
      LEFT JOIN (SELECT DISTINCT "head" FROM "mq_event" WHERE "msg" = 'enqueued PR') AS e ON e."head" = b."commit_sha") AS c
WHERE c."attempt" = 1
  AND coalesce(c."branch", '') NOT LIKE 'gitea-mq/batch/%'
  AND c."numbered" = 1
  AND c."started_at" IS NOT NULL
  AND c."created_at" IS NOT NULL
  AND c."finished_at" >= now() - INTERVAL '7 days'
```

Per-build outcome classifies each `ci_attribute` row of the window.
`succeeded` and `skipped_local` pass; `failed`, `failed_eval` and an `ignored_failure` that is not `abandoned` are the derivation's own failures; `dependency_failed` fails the build but is not the derivation's own outcome; `cancelled`, `building`, `pending` and abandoned rows are no outcome.
A `drv_path` is flaky in the window when it has both a pass row and an own-failure row there.
A build fails when any of its rows that is neither abandoned nor of a flaky `drv_path` is an own failure or `dependency_failed`, and passes otherwise.
A build with no outcome row in the window, only `cancelled`, `pending`, `building` or abandoned rows, is left out of the answer rather than counted as passed.

```sql
WITH "attempt" AS (
  SELECT "build_id", "drv_path", "status",
         "status" IN ('succeeded', 'skipped_local') AS "pass",
         ("status" IN ('failed', 'failed_eval') OR ("status" = 'ignored_failure' AND "abandoned" = false)) AS "own_fail"
  FROM "ci_attribute"
  WHERE "finished_at" >= now() - INTERVAL '7 days'
),
"flaky_drv" AS (
  SELECT "drv_path"
  FROM "attempt"
  WHERE "drv_path" IS NOT NULL
  GROUP BY "drv_path"
  HAVING max(CASE WHEN "pass" THEN 1 ELSE 0 END) = 1
     AND max(CASE WHEN "own_fail" THEN 1 ELSE 0 END) = 1
)
SELECT a."build_id" AS "build_id",
       CASE WHEN max(CASE WHEN (a."own_fail" OR a."status" = 'dependency_failed') AND f."drv_path" IS NULL THEN 1 ELSE 0 END) = 1
            THEN 'failed' ELSE 'passed' END AS "outcome"
FROM "attempt" AS a
LEFT JOIN "flaky_drv" AS f ON f."drv_path" = a."drv_path"
GROUP BY a."build_id"
HAVING max(CASE WHEN a."pass" OR a."own_fail" OR a."status" = 'dependency_failed' THEN 1 ELSE 0 END) = 1
ORDER BY a."build_id"
```

The store cannot attribute a `dependency_failed` row to the derivation that failed under it.
nixbot names that derivation only in its error text, which `devloop` never stores, and no dependency edge is collected.
So a build whose only failures are `dependency_failed` rows below a flaky derivation still counts as failed.
Flakiness and abandonment are computed when a query runs, so a change to their definitions reinterprets the whole year.

### Attributing a deploy to its commits

The commit a deploy ran is read only from an attribution entry in the host's deploy record, never from its closure:

- a `converged` line with a `commit` gives that `commit`, at its own `ts`;
- an activation of the closure of a `hold` line on the same host, after the hold, before its `until` and before a `release` line naming the hold, gives the hold's `commit`, at the activation's `ts`.

A closure-changing activation with neither is unattributed: the delivery view counts it among the deployments of its change failure rate and counts it for no change.
An activation is attributed through a convergence only by a `converged` line with a `commit` naming its closure at or after it and before the host's next activation; after a rollback to an earlier closure, the convergence attributes the rollback's activation, not the earlier one.
A deploy whose commit is a landed commit (a `batch landed` `sha`) runs every change whose landing is at or before that commit's, because `main` moves only forward.
A deploy of any other commit, such as the forge's commit of a stack merge or a direct push to `main`, counts for no change.
A boot record repeats the booted closure with no `previous_closure`, so a deploy is a record whose `closure` differs from its `previous_closure`.

How long each host took from a release's signature to its converged line, in minutes; `release.ts` is the time of the signed commit, and `position` its place on `deploy`:

```sql
SELECT r."position", r."commit", d."host",
       CAST(CAST(min(d."ts") AS BIGINT) - CAST(r."ts" AS BIGINT) AS DOUBLE) / 60000000.0 AS "minutes"
FROM "release" AS r
JOIN "deploy_record" AS d ON d."converged" = r."release"
WHERE d."kind" = 'converged'
GROUP BY r."position", r."commit", r."ts", d."host"
ORDER BY r."position" DESC, "minutes"
```

### When devloop-reconcile fails

`devloop-reconcile.service` runs at 02:15 UTC over the previous UTC day, from 00:00 to 24:00, as its own PostgreSQL role, the journal reader and the store's `regulator`.
It prints one line per clause, `devloop-reconcile: C<n> <name>: ok` or `devloop-reconcile: C<n> <name>: FAIL <detail>`, and exits 1 when any clause fails.
It exits 2 when it cannot read a source or the store at all, or when `DEVLOOP_RECONCILE_DAY` or `DEVLOOP_RECONCILE_DATABASE` is malformed.
Either failure posts `FAILED devloop-reconcile.service on magnetite` to `fleet-alerts`.
Read the run on magnetite, keeping only the clause lines, because a run also prints PostgreSQL's collation-version warnings and up to 12 `C7` wait lines:

```sh
sudo journalctl -u devloop-reconcile -o cat -n 200 --no-pager | grep '^devloop-reconcile: C'
systemctl show devloop-reconcile -p ExecMainStatus
```

| Clause | Fails when | Check first |
|---|---|---|
| `C1 attributes` | a nixbot attribute `(build_id, attr, finished_at)` of the day is missing from `ci_attribute`, or `ci_attribute` holds one nixbot cannot explain | `sudo journalctl -u opentelemetry-collector --since -1d --no-pager \| grep sqlquery`; then replay `sqlquery/ci_attribute` |
| `C2 builds` | the same for `ci_build` against nixbot's builds | the same, for `sqlquery/ci_build` |
| `C3 batch-lines` | the day's count of `gitea-mq.service` batch lines differs from `batch_event`'s for some `msg` | `sudo journalctl -u opentelemetry-collector --since -1d --no-pager \| grep journald`; then replay `journald/gitea-mq` |
| `C4 batch-liveness` | nixbot finished a `gitea-mq/batch/` build that day but `batch_event` has no `batch built` row | `sudo journalctl -u gitea-mq.service --since -1d --no-pager \| grep 'msg="batch'`; a renamed message stops the copy, and this clause is its only guard |
| `C5 batch-fields` | a `batch done` row lacks `landed`, `ejected`, `builds` or `flaky` | the `batch done` lines in the same journal; gitea-mq has changed that message's keys |
| `C6 deploys` | the day's lines of `/var/log/deploy-record.jsonl` and `deploy_record`'s rows for magnetite differ in number | `sudo journalctl -u opentelemetry-collector --since -1d --no-pager \| grep file_log`; then replay `file_log/deploy-record` |
| `C7 current-system` | the latest `deploy_record` row carrying a `closure` for magnetite does not name `readlink -f /run/current-system`, after the reconcile has retried the store read every 10 s for 120 s while the file's newest line carrying a `closure` already names it (hold, release and other lines without one may follow it) | the newest line of `/var/log/deploy-record.jsonl` with a `closure` and whether the last activation appended one |
| `C9 queue-events` | a `gitea-mq.service` queue line of the day (`enqueued PR`, `pr batched` or `pr dequeued`) differs from `mq_event`'s rows in any column, or a row has no line | `sudo journalctl -u opentelemetry-collector --since -1d --no-pager \| grep journald`; then replay `journald/gitea-mq-queue` |
| `C10 alert-transitions` | a line of the day in `/var/log/fleet-alert/transitions.jsonl` differs from `alert_event`'s rows in any column, or a row has no line | `sudo journalctl -u opentelemetry-collector --since -1d --no-pager \| grep file_log`; then replay `file_log/alert-transition` |

A stored attribute row that nixbot no longer has is accepted when nixbot's current `finished_at` for that `(build_id, attr)` is empty or later, because a restarted attribute keeps its key and finishes again.
It is also accepted when nixbot no longer has the attribute and its build's current `finished_at` is empty or later, because a restarted build deletes its attributes for systems it no longer builds, finished ones included (`Mic92/nixbot@d020013fa:nixbot/nixbot/rerun_exec.py:83-92`).
Any other extra row means a table keeps duplicates, so compare `SHOW CREATE TABLE "<table>"` with `append_mode = 'false'` before replaying anything.
For an exit 2, check `systemctl status devloop-pg-grants postgresql greptimedb` first.
`devloop-pg-grants` grants once per boot, and at an activation only when the unit changes, and does not run again when nixbot restarts, so a nixbot migration that drops and recreates a granted column removes the grant until the unit next runs (boot, or `systemctl restart devloop-pg-grants`).
That shows as permission errors in `sudo journalctl -u opentelemetry-collector --since -1d --no-pager | grep sqlquery` and as a failed `C1` or `C2`, or an exit 2; `sudo systemctl restart devloop-pg-grants` grants again, and a replay restores the missed rows.
`C4` can fail falsely across midnight on a day with a single batch, when its build finished before 00:00 UTC and its `batch built` line was written after, or the reverse; check the neighbouring day's `batch built` rows for that build before replaying.

After fixing the cause, run the failed day again instead of waiting for the night, with a runtime drop-in naming the day as `YYYY-MM-DD`:

```sh
printf "[Service]\nEnvironment=DEVLOOP_RECONCILE_DAY=2026-10-20\n" | sudo systemctl edit --runtime --stdin --drop-in=rerun-day devloop-reconcile
sudo systemctl start devloop-reconcile
sudo journalctl -u devloop-reconcile -o cat -n 200 --no-pager | grep '^devloop-reconcile: C'
sudo systemctl revert devloop-reconcile
```

After a failure, the next passing run posts `RESOLVED devloop-reconcile.service on magnetite`, whatever day it checked, so rerun the day that failed rather than another.
Revert the drop-in after the run, so the next night checks its own previous day.
`DEVLOOP_RECONCILE_DATABASE` names the store database the same way, and a drop-in setting it to a database that does not exist forces a failure end to end, as "Testing failure notices" does for the envelope.

The timer is `Persistent=true`, so after magnetite was down at 02:15 the reconcile runs once at boot, for the previous day only.
Days missed while magnetite was down are never reconciled by themselves: rerun each of them with `DEVLOOP_RECONCILE_DAY` as above, one day per start.

### Replaying a gap

Each receiver keeps its position in the collector's storage directory, `/var/lib/opentelemetry-collector/queue`, in its own file:

| Receiver | Position file | Feeds | Without its file it reads |
|---|---|---|---|
| `sqlquery/ci_attribute` | `receiver_sqlquery_ci_attribute` | `ci_attribute` | nixbot's whole retained history, 10,000 rows a minute |
| `sqlquery/ci_build` | `receiver_sqlquery_ci_build` | `ci_build` | nixbot's whole retained history, 10,000 rows a minute |
| `sqlquery/main_event` | `receiver_sqlquery_main_event` | `main_event` | the ten newest pushes to each default branch |
| `sqlquery/scheduled_run` | `receiver_sqlquery_scheduled_run` | `scheduled_run` | the scheduled runs that started in the last 2 days |
| `journald/gitea-mq` | `receiver_journald_gitea-mq` | `batch_event` | the whole retained journal of `gitea-mq.service`, across every boot, because the receiver runs `journalctl` through a wrapper that adds `--boot=all` |
| `journald/gitea-mq-queue` | `receiver_journald_gitea-mq-queue` | `mq_event` | the whole retained journal of `gitea-mq.service`, across every boot |
| `journald/gitea-mq-main` | `receiver_journald_gitea-mq-main` | `main_head` | the whole retained journal of `gitea-mq.service`, across every boot |
| `file_log/deploy-record` | `receiver_filelog_deploy-record` | `deploy_record` | the whole of `/var/log/deploy-record.jsonl` |
| `file_log/release` | `receiver_filelog_release` | `release` | the whole of `/var/log/release-record/releases.jsonl` |
| `file_log/deploy-head` | `receiver_filelog_deploy-head` | `deploy_head` | the whole of `/var/log/release-record/deploy-heads.jsonl` |
| `file_log/commit-title` | `receiver_filelog_commit-title`, on stibnite | `commit_title` | the whole of `/Users/Shared/vanixiets/commit-title-record/commit-title.jsonl` |
| `file_log/export` | `receiver_filelog_export` | `export` | the whole of `/var/log/export-record/exports.jsonl`; `export-record.service` writes a lost file again |
| `file_log/deploy-request` (on cinnabar) | `receiver_filelog_deploy-request` | `deploy_request` | the whole of `/var/log/deploy-request-record/requests.jsonl` |
| `file_log/fleet-records-<table>` | `receiver_filelog_fleet-records-<table>` | `episode`, `deploy`, `rule_change`, `look` | `<table>.jsonl` and the moved `<table>.jsonl.1` under `/var/log/fleet-records`; the program writes again what the store lacks |
| `file_log/alert-transition` | `receiver_filelog_alert-transition` | `alert_event` | the whole of `/var/log/fleet-alert/transitions.jsonl` |
| `journald/sshd-login` | `receiver_journald_sshd-login` | `login_event` | the whole retained journal of `sshd.service`, across every boot, on every collecting NixOS host |
| `journald/tern-attach` | `receiver_journald_tern-attach` | `login_event` | the whole retained journal of `tern-remote.service`, across every boot, on every collecting NixOS host that serves Tern sessions |

The `exporter_otlp_http_*` files in the same directory hold rows not yet written to the store; never remove one.
To replay a gap that a reconcile clause names, remove that receiver's position file while the collector is stopped:

```sh
sudo ls -1 /var/lib/opentelemetry-collector/queue
sudo systemctl stop opentelemetry-collector
sudo rm /var/lib/opentelemetry-collector/queue/receiver_sqlquery_ci_attribute
sudo systemctl start opentelemetry-collector
```

The receiver then starts from its beginning and sends every row again, and the store keeps one row per key and time, so only the missing rows are added.
nixbot keeps 90 days of builds, and the journal keeps `gitea-mq.service`'s lines only until journald rotates them out, about five weeks on magnetite in October 2026, so a replay restores only what the source still holds.
A replay of `sqlquery/ci_attribute` sends about 200,000 rows in about 20 minutes; wait until `just obs sql devloop 'SELECT count(*) FROM "ci_attribute"'` stops rising, then rerun the failed day as above.
Start a `sqlquery` replay only while the store answers: about 200,000 attribute rows at roughly 0.5 KiB each exceed the 32 MiB sending queue of `otlp_http/devloop_ci_attribute`, and the receiver has already advanced its position past the rows a full queue refuses, so a replay into a stopped store loses most of what it sends.
A record the store's pipeline cannot convert fails the whole OTLP request with HTTP 400, which the exporter drops as permanent, while `sqlquery` has already advanced its cursor past it; so one bad record can lose up to 10,000 nixbot rows, one page, or a batch of journal or deploy-record lines.
No alert reports that at once: `C1`, `C2`, `C3` or `C6` fails the next morning, and the replay above restores the rows once the cause is fixed.
The collector also stores each nixbot query's position under a key that contains the query's text, so a merged change to an export query replays that query's whole history at its first start, about 200,000 attribute rows, over the row budget that day.
Both nixbot queries advance their position before the rows are delivered, so nixbot rows the collector's `memory_limiter` refuses are lost once they are older than the five-minute overlap; the reconcile reports them and the replay above restores them.
`journald/gitea-mq` also advances its position first, but retries a refused line with no time limit, so a refusal holds its reader until the line is accepted rather than losing it.

### Daily row limit

ADR-004 bounds `devloop` at 100,000 rows a day.
The busiest day before S2, 2026-10-14, would send about 64,800 attribute rows, counting each row's five re-reads, and store 12,867.
S2's deploy of the collection (D3) sent nixbot's retained history, about 200,000 attribute rows in about 20 polls, and exceeded the budget on that day only, as the design accepted: on 2026-10-22 the collector sent 204,203 rows and the store held 204,163.
A replay of `sqlquery/ci_attribute` exceeds it the same way, once.
Count the stored rows per day:

```sh
just obs sql devloop --table "$(cat <<'SQL'
SELECT date_trunc('day', "finished_at") AS "day", count(*) AS "rows"
FROM "ci_attribute"
WHERE "finished_at" >= now() - INTERVAL '14 days'
GROUP BY 1
ORDER BY 1
SQL
)"
```

### When PullRequestQueueWaitBurn fires

`PullRequestQueueWaitBurn` is a `warning` that reads `devloop` through SQL: it holds when at least 10 pull-request builds that started finished their first attempt in the trailing 24 hours and more than one in ten of those first attempts waited over an hour from `created_at` to `started_at`, and it fires after holding for an hour.
A restarted build's later attempts are left out, because their wait counts from the build's original creation.
Its expression is in `modules/nixos/fleet-alert/rules.nix`.
It is posted once as `[FIRING] PullRequestQueueWaitBurn` with no host, is never posted again while it fires, and resolves after 5 minutes without the condition.
On a day with fewer than 10 pull-request builds it stays silent, so a single slow build cannot fire it.
The flake updater opens one pull request per changed input, and its runs of 10 to 26 at once caused every firing in S2's first weeks: a firing during an updater run is that run's queue contention, kept deliberately because one combined pull request would let any failing input hold back every other update.
A missing `devloop` or `ci_build` table fails the query, which freezes only the rules on `devloop` and raises one `StoreQueryFailing` whose message names `devloop`; the `fleet` rules keep being evaluated and posted.

When it fires, list the slow builds:

```sh
just obs sql devloop --table "$(cat <<'SQL'
SELECT c."build_id", c."pr_number", c."branch", c."created_at", c."started_at", c."finished_at"
FROM "ci_build" c
JOIN (SELECT "build_id", min("finished_at") AS "first_finished" FROM "ci_build" GROUP BY "build_id") f
  ON c."build_id" = f."build_id" AND c."finished_at" = f."first_finished"
WHERE c."pr_number" IS NOT NULL
  AND c."started_at" > c."created_at" + INTERVAL '1 hour'
  AND c."finished_at" >= now() - INTERVAL '24 hours'
ORDER BY c."created_at"
SQL
)"
```

Then see whether nixbot's queue is still deep with `nixbot-logs queue`, and read each slow pull request's builds with `nixbot-logs builds --pr <pr_number>`.
Run the queue-wait question above for the week: a 90th percentile over one hour breaks ADR-005 D5-R4's objective.
D5-R4's response is to move attributes out of the pull-request lane through D5-R1, by pull request, rather than to add evaluators, because nixbot's evaluator is memory-bound.

## Declaring a per-table TTL

Every table normally keeps its database's retention, and the envelope fails on any table with a TTL of its own.
A table allowed its own TTL is declared in magnetite's configuration as `<database>.<table>`:

```nix
services.greptimedb.tableTtls = {
  "fleet.logs" = "14d";
};
```

The envelope then requires that table to carry exactly that TTL; a declared table that does not exist yet is not judged.
The declaration does not set the TTL: the change that creates the table sets it, and S7 does so for the `fleet` logs table.

## Reading nixbot's logs

`nixbot-logs` (`modules/home/tools/commands/dev/nixbot-logs.nix`, in the `tools` home module) reads nixbot's builds and their attribute and effect logs over its HTTP API, anonymously for this public repository; `nixbot-logs failures` prints every failed attribute's and effect's log of the latest build.

## Not covered yet

- S2 left for later slices: `devloop-reconcile` checks magnetite's deploy records alone, although stibnite's are collected since S5; and attributing a `dependency_failed` attribute to the derivation that failed under it, which would need error text or dependency edges that S2 does not store; the dashboards over `devloop` landed with S6 as the `devloop` view.
- S3 left for later slices: the external watch of cinnabar and ntfy themselves landed with CAM-76 (#3716), under "External monitoring"; the launchd and `HostProbeStale` rules landed with S5.
- S5: landed with CAM-72 (#3736, #3739, #3740, #3743, #3744): stibnite's darwin agent, under "The darwin agent on stibnite".
- S6: landed with CAM-73 (#3720, #3721): the views at `obs.scientistexperience.net` behind Kanidm, under "Reaching the dashboard"; the SSH tunnel stays as the operator's fallback.
- S7: omp telemetry and journald logs into `agent` and `fleet`.
- S8: the Parquet export of the store and its reader.
