## Context

The design behind this change was written and reviewed on 2026-12-21; its working notes, with the reads on cinnabar, magnetite and pyrite that ground it, are `logs/track-secret-rotation/accepted-login-record-design-20261221.md` and `logs/track-secret-rotation/accepted-login-record-amendments-20261221.md` (ignored by git).
What those reads found and this design rests on:
- The three servers run sshd with `LogLevel INFO`, password and keyboard-interactive login off, no `AuthorizedKeysCommand` and no certificate authority.
- An accepted login is one line from `sshd-session`, under `_SYSTEMD_UNIT=sshd.service`: `Accepted publickey for <account> from <address> port <n> ssh2: <TYPE> SHA256:<43 characters>`.
- `publickey` is the only method in the retained journals, 88 to 329 accepted logins a day per server.
- magnetite and pyrite also read `%h/.ssh/authorized_keys`, the file a hand-added key would go in.
- The `gitea` account on magnetite accepts logins with keys Gitea writes from its own database.
- Every fingerprint seen in seven days matches a key that is or recently was in the tree; two are no longer declared.

## Goals / Non-Goals

Goals: a durable, off-host record of every accepted login on the collecting NixOS hosts, and a person told when a host accepts a login the repository does not declare.
Non-goals: the Macs, refused attempts, a per-host completeness comparison of journal and store, and changing which `authorized_keys` files sshd reads.

## Decisions

### D1: One row per accepted login in `devloop.login_event`

The table lives in `devloop`, at its 365 days, rather than in a database of its own: a new database needs its own exporter, route, budget clause and the ingress's database assertion, for no gain until someone needs a longer retention or a reader who must not see `devloop`.
Every field the line names is in the primary key (`host`, `account`, `method`, `key_type`, `fingerprint`, `source_address`, `source_port`, `pid`), because the store keeps one row per key and time: a writer holding any `otel-ca` certificate can then add rows but not overwrite a stored login's account or fingerprint, and two logins in one millisecond stay two rows.
`detail` (a certificate's ID, serial and authority) and `boot_id` are outside the key.
`ts` is the journal's `_SOURCE_REALTIME_TIMESTAMP`, the record's time, falling back to the journal's own receive time.

### D2: Parse on the host, store no line

The receiver selects `units = [ "sshd.service" ]` with `grep = "^Accepted "`, a field journald sets itself, so an unprivileged process cannot add a matching line with `logger -t sshd-session`.
A regular expression names the fields on the host and the body is dropped, as every other dev-loop source does; a raw line in the store would carry whatever sshd adds later.
A line that begins `Accepted ` and that the expression cannot take apart is sent with `method = "unparsed"`, so a change of wording raises the alert instead of losing rows.
The receiver keeps its cursor in the collector's storage, reads every boot through the all-boots `journalctl` wrapper, and retries a refused line without limit, as `journald/gitea-mq` does; the wrapper moves to the collector's shared module (`vanixiets.otelCollector.journalctlAllBoots`).
An evaluation-time assertion refuses `services.openssh.startWhenNeeded` on a collecting host, because socket-activated sshd runs each connection in an `sshd@` instance unit the receiver does not select.

### D3: The store stamps the receive time

The alert's window is the time the store received a row, not the login's time: a host that is off the mesh, or whose collector is down, for longer than the window exports its backlog with the journal's times, and those rows would never fire.
The reviewer proposed stamping at the ingress with OTTL's `Now()` in a transform processor.
The stamp is instead set by the store's ingest pipeline, `.received_at = now()` in its VRL, which GreptimeDB's pipeline engine provides (`src/pipeline/src/etl/processor/vrl_processor.rs` at v1.3.1 keeps VRL's `now`).
This stamps when the row is written, after any queue at the ingress, so a store outage longer than the window cannot age the stamp either, and it ignores any value a sender sets.
`flake.lib.greptimedbLogTable` gains `writeTime = true` for such a column.

### D4: The declared set is computed from the registries and bound to the hosts

`flake.lib.loginEnvelope` lists, for every collecting NixOS host, each account and authorized key line the registries declare, without evaluating any host.
A fleet obligation in each machine check requires the host's evaluated `users.users.*.openssh.authorizedKeys.keys` to equal it per account, and `loginSources`' list of key sources it cannot judge to be empty.
A derivation turns the lines into fingerprints with `ssh-keygen -lf`, because Nix has no base64 decoder, and a second (`flake.lib.fleetAlertDeclaredLogins`) writes them into the evaluator's configuration when magnetite's system is built, in place of the placeholder the rule renders, so every other rule is rendered as before and passes through unchanged; nothing evaluated reads either output back.

### D5: The alert and the silence warning

`SshLoginWithUndeclaredKey`, critical, `for = "0s"`: one instance per host, account, key type, fingerprint and method among rows received in the last 12 hours whose method is not `publickey` or whose host, account, key type and fingerprint match no declared row, by a `LEFT JOIN` to the set and `IS NULL`, so a row with a null account, key type or fingerprint fires; GreptimeDB plans no anti-join with a `VALUES` table on its left, and `NOT IN` would drop a null.
Public-key logins of Gitea's account on the host that runs Gitea are exempt, the account and host taken from that host's `services.gitea`; their logins are still recorded.
An optional start time, `loginJudgedFrom`, absent by default, leaves logins before it unjudged, for the owner to set if the backfill's posts are not wanted.
The rule sets `storedEvents`, which the evaluator reads to skip its freeze of a host whose memory metric stopped: the rule's evidence is a row the store has already stamped, so a host whose metrics path breaks while its login path works still has its logins judged.
`SshLoginRecordSilent`, warning, `for = "1h"`, names a collecting NixOS host that sent host memory but no `login_event` row in the last 24 hours, which catches a receiver that stops, a renamed unit or a reworded line; it reads `fleet.system_memory_usage_bytes` from the `devloop` query, as `ConvergenceBehind` does, and keeps the freeze, since a host that stops reporting, as a sleeping one does, gives it no fresh evidence.

### D6: Tests

`checks.x86_64-linux.login-record-parser` runs the receiver's operators in a sandboxed collector over recorded journal entries (RSA, Ed25519, an Ed25519 security key, IPv6, a certificate, a password login, a garbled line), with the mutant that drops the fingerprint capture.
`fleet-ingress`'s `loginRecord` case runs a real sshd in the test container: logins with an Ed25519, an RSA and an ECDSA key made in the test reach `login_event` once through each collector, with the key type and fingerprint `ssh-keygen -l` prints, the client's address and port, the monitor's process and `received_at` not before `ts`; `fleet-ingress-login-fingerprint-uncaptured` is its mutant.
The alert's SQL runs in `alert-rule-sql` over fixture rows, one mutant per condition, including a row whose `ts` is three days old and whose `received_at` is now, and against a real sshd's logins in `fleet-ingress`'s `loginRecord`; `checks.x86_64-linux.fleet-alert` replays both rules' posts and runs the build-time substitution.

## Risks / Trade-offs

What the record does not protect against is stated in the operations runbook ("Accepted SSH logins"): root on a host can stop the receiver or forge lines from then on; any `otel-ca` holder can add false rows; the store's `admin`, root on magnetite and the R2 credentials can delete rows; initrd logins and the Macs are not recorded; and Gitea's users, whose accounts only the forge's administrator creates, add their own SSH keys, whose logins are recorded but not judged.

## Migration Plan

Deploy magnetite first, then cinnabar, then pyrite, each watched for `otel-envelope` failures.
The acceptance measurement is the backfill: per server, the rows of one whole hour after the first start settles equal `journalctl -u sshd.service -g '^Accepted '` over the same hour, and the backfill's total equals the journal's.
With the alert deployed, the backfill is judged: each (host, account, fingerprint) the retained journals hold for a key no longer declared posts one critical alert.
Their number is counted from the three journals before magnetite's deploy and told to the owner, who chooses between taking them once and setting the rule's start time; a missing post is the finding.
Rollback is the previous generation; the table and its rows stay and harm nothing.

## Open Questions

None for the record; the owner's choice on `%h/.ssh/authorized_keys` is outside this change.
