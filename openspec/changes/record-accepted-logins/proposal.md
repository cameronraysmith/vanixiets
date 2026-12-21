## Why

The only record of who logged in where is each host's own journal.
Root on that host can alter it, on magnetite it reaches back nine days, and it is copied nowhere.
A key added by hand to an `authorized_keys` file would be accepted and nothing would say so.

## What Changes

The reasoning, the alternatives weighed and the decisions are in `design.md`.

- Every collecting NixOS host sends each login its SSH server accepts to the telemetry store, as one row of the new table `devloop.login_event`, kept 365 days. The host's collector reads `sshd.service`'s `Accepted ` lines from the journal, takes each apart on the host into the account, method, key type, fingerprint, source address and port, the process and the time, and stores no line. A line it cannot take apart is still stored, its method `unparsed`. The store stamps each row with its own clock as `received_at`.
- The repository's declared login keys are computed, from the registries the hosts' accounts are built from, as one list of host, account and key line, and each machine check requires the host's evaluated authorized keys to equal it.
- A critical alert, `SshLoginWithUndeclaredKey`, names any login whose method is not a public key or whose key the repository does not declare for that account on that host, judged on rows received in the last 12 hours, with magnetite's `gitea` account exempt. A warning names a collecting NixOS host that sent metrics but no login row in the last 24 hours.

The work lands as three commits, each shippable alone: the record, the declared set, the alert.

Out of scope: the Macs, whose sshd keeps no accepted-login line and whose unified log needs root to read; refused attempts; a per-host comparison of journal lines with stored rows; and whether magnetite and pyrite stop reading `~/.ssh/authorized_keys`, which is the owner's separate decision.

## Capabilities

### New Capabilities
- None.

### Modified Capabilities
- `devloop-collection` (behavioral): accepted logins join the dev-loop history.
- `devloop-collection-interface` (interface): the `journald/sshd-login` receiver, the `login_event` table and its `received_at`, and the checks over both.
- `fleet-alerting` (behavioral): an alert on a login with an undeclared key or method, a warning on a host whose login rows stop, and the declared set the alert reads.
- `fleet-alerting-interface` (interface): the two rules, the declared set and the obligation that binds it to the hosts.
- `world-assumptions`: designations for accepted login and declared login key, and the assumptions on sshd's log line, journald's unit field and Gitea's keys.

## Impact

- New: the table `devloop.login_event` and its ingest pipeline; the receiver `journald/sshd-login` in the agent role of every collecting NixOS host; `checks.x86_64-linux.login-record-parser`; the `loginRecord` case of `vmTests.x86_64-linux.fleet-ingress` and its mutant test; `flake.lib.loginEnvelope`, its fleet obligation and `checks.x86_64-linux.login-envelope`; the rules `SshLoginWithUndeclaredKey` and its silence warning.
- Changed: `flake.lib.greptimedbLogTable` gains columns the store stamps as it writes; the all-boots `journalctl` wrapper moves from the dev-loop collection to the collector's shared module.
- Deploy order: magnetite first, then cinnabar, then pyrite. The first start replays each host's retained journal, about 13,000 rows across the three servers, and with the alert deployed the replay is judged too: each (host, account, fingerprint) of a key no longer declared that the journals hold posts one critical alert; their number is counted from the three journals and told to the owner beforehand, who chooses between taking them once and setting the rule's start time.
