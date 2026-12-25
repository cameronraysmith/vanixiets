# fleet-alerting-interface Specification

## Purpose

This capability (stratum: `interface`) states the properties at the machine's interface that discharge the `fleet-alerting` requirements: the query path, account and timeouts; the rule table rendered from one Nix source to the evaluator and to `promtool`; the state files; topic names, titles and priorities; the heartbeat, the dead-man's poll and its external ping; the ntfy access entries, provisioning variables and proxy settings; token transport by file and `LoadCredential`; the notifier's FAILED log; and the R9.1 to R9.6 checks with their mutants.
Trust boundary: ntfy enforces the access entries and rate limits, and delivers to subscribed devices, and this machine only configures it; any root process on magnetite or cinnabar can read the `alerter` token; cinnabar is the single delivery path for alerts, and healthchecks.io emails the operator when the dead-man's pings stop; nothing here guarantees that an alert reaches a person, only that each stage's configuration, the fixture check and the recorded acceptance observations behave as stated.

## Requirements

### Requirement: The evaluator queries each rule's database as the regulators' store account

The machine SHALL run on magnetite `fleet-alert.service`, a oneshot with `DynamicUser = true` and `StateDirectory = "fleet-alert"` that `fleet-alert.timer` starts every 60 s, issuing each rule's query on its database as `regulator` (password through `LoadCredential`), one at a time with a 10 s timeout each, as a scenario below states.
A failed or timed-out query SHALL end that run's querying of its rule's database, and queries on other databases SHALL continue inside the run's query deadline.

**Discharged by**: magnetite's credential-holder assertion (R8.2), which admits `fleet-alert`, `devloop-reconcile` and `otel-envelope` as `regulator-password` holders; `checks.x86_64-linux.fleet-alert`, whose fixture server refuses any other path, any database other than the rule's, or any other credential, records each request's path and database, and fails a leg if two queries are ever open at once, with its two-database leg and its mutant that sends every rule to `fleet`; and the operator's recorded first run on magnetite, and the query count and time recorded at the deploy that adds the darwin rules.

#### Scenario: A rule's query is sent by its language

- **WHEN** the evaluator issues a rule's query
- **THEN** a rule whose `language` is `promql` is sent as an instant query to `http://127.0.0.1:4000/v1/prometheus/api/v1/query` with `x-greptime-db-name: <database>`, and a rule whose `language` is `sql` as `POST http://127.0.0.1:4000/v1/sql?db=<database>`, accepting a 200 whose body holds exactly one `records` result, each of whose rows is one result with its `value` column as the value and its other columns as labels

#### Scenario: A second unit loads the regulators' password

- **WHEN** magnetite's configuration loads `regulator-password` into a unit other than `greptimedb-envelope`, `fleet-alert`, `devloop-reconcile` and `otel-envelope`
- **THEN** magnetite's evaluation fails on the credential-holder assertion (R8.2)

#### Scenario: The evaluator's queries are checked at the fixture server

- **WHEN** the evaluator runs against the check's fixture server
- **THEN** the server answers 404 to any path other than `/v1/prometheus/api/v1/query` and `/v1/sql`, 400 to a PromQL query whose `x-greptime-db-name` or a SQL query whose `db` is not the database the leg's rule declares, and 401 to any account but `regulator` with the fixture password, and the leg fails if two queries are ever open at once

#### Scenario: Two databases are queried in one run

- **WHEN** the two-database leg runs a PromQL rule declared on `fleet` and `PullRequestQueueWaitBurn` declared on `devloop`
- **THEN** the server records one PromQL request with `x-greptime-db-name: fleet` and one `/v1/sql` request with `db=devloop`, and the mutant evaluator that sends every rule to `fleet` fails the leg

#### Scenario: The evaluator's queries fit the store's query limit

- **WHEN** the evaluator runs its rule set's queries against magnetite's store, which accepts at most 8 concurrent queries, 31 in a run with no memory rule firing and outside `WeeklyPipelineTest`'s window `[INFERENCE: 23 plus four selectors and four expressions]` (one per unique presence selector and one per expression not gated by a window: 30 PromQL on `fleet` and one SQL on `devloop`), plus the attribution queries of a firing memory rule
- **THEN** it holds one of those 8 at a time; the 19 PromQL queries of S3's rule set, run one after another on magnetite on 2026-10-18, took 0.62 to 0.68 s in total, and the operator records the number and the time of a run's queries at the deploy that adds the file-system and disk-health rules and again at the deploy that adds the darwin rules

#### Scenario: The evaluator first runs on magnetite

- **WHEN** `fleet-alert.service` first runs on magnetite
- **THEN** it exits successfully having queried `fleet` and `devloop` as `regulator`, and the operator records the run

### Requirement: Alert rules are rendered from one Nix source to the evaluator and to promtool

The machine SHALL declare the alert rules once in `modules/nixos/fleet-alert/rules.nix`, each with `alert`, a `database` defaulting to `fleet`, a `language` of `promql` or `sql` defaulting to `promql`, an `expr` that carries its threshold, `for`, `labels.severity`, any presence selector with its expected hosts, and any annotation query, and SHALL render all of them to the evaluator's JSON and only the `promql` rules to a YAML rules file that only `promtool` reads.

**Discharged by**: `checks.x86_64-linux.fleet-alert`'s `promtool check rules` pass over the PromQL rules with its malformed-expression mutant, `vmTests.x86_64-linux.devloop-ingest`'s burn-rule case for the SQL rule, its fixture legs, which run the evaluator on the rendered rules, its `promtool test rules` cases of the notified-unit exclusions of `SystemdUnitFailed` and `LaunchdJobFailed`, its attribution legs and its darwin legs, whose series names and values are taken from stibnite's stored series; task 7.6's forced condition for each S3 rule on magnetite's store, the replay of the file-system and disk-health rules over stored history before they ship, the replay of the darwin rules over stibnite's stored history before they ship, the replay of `LaunchdJobFailed`'s two arms over stibnite's stored history before they ship, with the store's answer to `increase(launchd_job_runs_total[30m])` across a launch and a reset measured on magnetite, and the operator's recorded stop of `org.nixos.nix-grpc-daemon` on stibnite at acceptance.

#### Scenario: The rule set is rendered

- **WHEN** the rule table is rendered
- **THEN** it holds `HostMemoryPressure`, `HostOOMKill`, `FilesystemFillingWarn`, `FilesystemFull`, `ZfsPoolUnhealthy`, `NvmeCriticalWarning`, `NvmeWearHigh`, `SystemdUnitRestartLoop`, `SystemdUnitFailed`, `LocalExporterDown`, `LaunchdJobNotRunning`, `LaunchdJobFailed`, `LaunchdJobRestartLoop`, `HostProbeStale` and `WeeklyPipelineTest` on `fleet` in PromQL and `PullRequestQueueWaitBurn` on `devloop` in SQL, the YAML for `promtool` holds every rule but `PullRequestQueueWaitBurn`, and the evaluator adds `StoreQueryFailing` and `RuleSignalMissing` of its own

#### Scenario: The file-system and disk-health rules are rendered

- **WHEN** the rule table is rendered
- **THEN** `FilesystemFillingWarn` is `sum by (host_name, mountpoint) (system_filesystem_usage_bytes{state="used"}) / sum by (host_name, mountpoint) (system_filesystem_usage_bytes) > 0.85` for 15 min at `warning`, `FilesystemFull` the same above 0.95 for 5 min at `critical`, `NvmeCriticalWarning` `smartctl_device_critical_warning_total != 0` with no `for` at `critical`, and `NvmeWearHigh` `smartctl_device_percentage_used_total > 90` for 1 h at `warning`, under the `_total` names the store gives the exporter's counter-typed fields

#### Scenario: The darwin rules are rendered

- **WHEN** the rule table is rendered
- **THEN** `LaunchdJobNotRunning` is `launchd_job_state{launchd_state="running", launchd_label=~"<kept-alive labels>"} == 0 or launchd_job_state{launchd_state="unloaded", launchd_label!~"<kept-alive labels>"} == 1` for 10 min, `LaunchdJobFailed` `<exits not kept alive> or ((<exits kept alive>) and on (host_name, launchd_label) increase(launchd_job_runs_total[30m]) > 0)` for 5 min, where `<exits not kept alive>` joins by `or`, for each group of collecting darwin hosts with the same `notifiedUnits`, `launchd_job_last_exit_code{host_name=~"<hosts>", launchd_label!~"<labels in notifiedUnits>|<kept-alive labels>"} != 0` and `<exits kept alive>` `launchd_job_last_exit_code{host_name=~"<hosts>", launchd_label=~"<kept-alive labels>", launchd_label!~"<labels in notifiedUnits>"} != 0`, each with one more arm for every other host, `host_name!~` those hosts, that excludes no notified label, `LaunchdJobRestartLoop` `increase(launchd_job_runs_total[15m]) > 5` with no `for`, and `HostProbeStale` `time() - node_textfile_mtime_seconds > 300 or node_textfile_scrape_error == 1` for 10 min, each at `warning`
- **AND** `<kept-alive labels>` is rendered from `schema.nix`'s kept-alive list `launchdKeptAlive`, held equal by the darwin fragment's assertion to the labels of `schema.nix`'s launchd allow-list, which holds `org.nixos.otel-envelope`, whose evaluated `KeepAlive` is true on the darwin row, and `<labels in notifiedUnits>` from the `org.nixos.<unit>` label of each unit in the `notifiedUnits` of those hosts' own rows, each with its literal dots written `[.]`

#### Scenario: An expression does not parse

- **WHEN** the check's mutant gives one rule a malformed expression
- **THEN** `promtool check rules` rejects the rendered YAML and the check fails

#### Scenario: A unit fails on a host that notifies it and on one that does not

- **WHEN** `promtool test rules` replays, over a host table of the check's own, one unit failed on hosts whose rows notify it, on hosts whose rows notify other units, on a host that does not collect and on a host with no row
- **THEN** `SystemdUnitFailed` fires after 5 min for every host but the ones whose own row notifies the unit, because its exclusion pairs each collecting NixOS host with the `notifiedUnits` of that host's row in `flake.lib.observabilityHosts`, in one query, with its literal dot written `[.]`, as GreptimeDB 1.2.1 rejects `\.` in both double-quoted and backtick strings; and the mutant `notifiedAnywhere`, which excludes a unit on every host once one host notifies it, fails

#### Scenario: A launchd job the notifier wrapper reports fails

- **WHEN** the fixture server replays `launchd_job_last_exit_code` of 1 on stibnite for 5 min, for `org.nixos.otel-envelope` in leg `envelopeFailedNotReported` and for `org.nixos.harmonia-gc` in leg `harmoniaFailedReported`
- **THEN** the evaluator posts no `LaunchdJobFailed` in the first leg and one `[FIRING] LaunchdJobFailed stibnite` in the second, because the envelope posts its own `FAILED` notice

#### Scenario: A launchd job fails on a Mac that notifies it and on one that does not

- **WHEN** `promtool test rules` replays, over a host table of the check's own, one job's last exit of 1 on Macs whose rows notify it, on one whose row notifies another job, on one that does not collect and on a host with no row, and a kept-alive job relaunched after an abnormal exit on a Mac that notifies it and on one that does not
- **THEN** `LaunchdJobFailed` fires for each job on every host but the ones whose own row notifies it, and the mutants `jobNotifiedAnywhere`, which excludes a job on every host once one host notifies it, and `unlistedMacIgnored`, which has no arm for a host that notifies nothing, fail

#### Scenario: A kept-alive job's abnormal exit is counted only after its relaunch

- **WHEN** the fixture server answers, on stibnite once a minute, `LaunchdJobFailed`'s rendered expression as its two arms select one job whose launch count last rose at minute 0: `org.nixos.nix-daemon` with last exit -1 for 40 min in leg `keptAliveRestarted`, `org.nixos.otelcol-process` with last exit -1 for 10 min in leg `keptAliveCrashed`, and `org.nixos.harmonia-gc`, which is not kept alive, with last exit 1 for 40 min in leg `notKeptAliveHeld`
- **THEN** the evaluator posts `[FIRING] LaunchdJobFailed stibnite` at minute 5 in each leg and `[RESOLVED] LaunchdJobFailed stibnite` at minute 34 in `keptAliveRestarted` only, and the mutant `failedIgnoresLaunch`, the single-arm expression with the rendered notified exclusion, fails `keptAliveRestarted`

#### Scenario: A kept-alive job stops or an allow-listed job is unloaded

- **WHEN** the fixture server answers, for 15 min on stibnite, `LaunchdJobNotRunning`'s rendered expression over the probe's four `launchd_job_state` series for one label, as the expression's two arms select them: `org.nixos.nix-grpc-daemon` `not_running` in leg `keptAliveStopped`, `org.nixos.nix-grpc-daemon` `unloaded`, written `running` 0 and `unloaded` 1, in leg `keptAliveUnloaded`, and `org.nixos.otel-envelope` `unloaded` in leg `envelopeUnloaded`
- **THEN** the evaluator posts exactly one `[FIRING] LaunchdJobNotRunning stibnite` and one `[RESOLVED]` in each leg, and the mutant `notRunningBothArms`, the unloaded arm without its kept-alive exclusion, fails `keptAliveUnloaded`

#### Scenario: The probe's textfile goes stale

- **WHEN** the fixture server replays, in leg `probeStale`, `node_textfile_mtime_seconds` for stibnite's `launchd.prom` more than 300 s behind the run's time on every run for 10 min while stibnite reports `system_memory_usage_bytes`
- **THEN** the evaluator posts one `[FIRING] HostProbeStale stibnite`

#### Scenario: A launchd job relaunches in a loop

- **WHEN** the fixture server replays, in leg `restartLoop`, a `launchd_job_runs_total` on stibnite that increases by more than 5 within 15 min
- **THEN** the evaluator posts one `[FIRING] LaunchdJobRestartLoop stibnite` on that run

#### Scenario: A memory alert carries its attribution

- **WHEN** the fixture server replays a firing `HostMemoryPressure` or `HostOOMKill` instance on a host
- **THEN** the posted body carries that host's `topk(3, process_memory_usage_bytes)`, `node_zfs_arc_size` and summed `system_paging_usage_bytes{state="used"}`, and states that resident memory omits swapped-out pages

### Requirement: Alert instance state is kept in one state file and posted once per transition

The evaluator SHALL keep each instance, one rule and its result label set, in `/var/lib/fleet-alert/state.json` through a pure jq transition function, SHALL post one `FIRING` once its condition has held on every pass for `for` and one `RESOLVED` once it has been absent 5 min, and SHALL re-post a `critical` instance every 24 h, never re-post a `warning` one, and post no `RESOLVED` for an `info` one.

**Discharged by**: `checks.x86_64-linux.fleet-alert`'s fixture sequence, its no-state-write and zero-`for` mutants, and its property test comparing the jq transition function with the Python reference model.

#### Scenario: The evaluator runs twice on a held condition

- **WHEN** the check's mutant removes the state-file write and the fixture server replays a held condition on two runs
- **THEN** the second run re-posts, and the check fails

#### Scenario: A rule's holding time is dropped

- **WHEN** the check's mutant sets a rule's `for` to 0
- **THEN** the instance fires on the first run, and the check fails

#### Scenario: Generated timelines are compared with the reference model

- **WHEN** Hypothesis generates query timelines of held, absent and failing conditions across severities
- **THEN** the jq transition function's posts and state equal the reference model's at every step, including the 24 h re-post of a `critical` instance

### Requirement: Store errors and silent hosts freeze instance state

When a query fails or times out, the evaluator SHALL stop querying that database for the run, leave unchanged every instance whose rule reads it, keep evaluating rules on databases that answered, and raise `StoreQueryFailing`.
A database whose queries the run's query deadline did not reach SHALL count as failed for that run.
While a host returns no `system_memory_usage_bytes`, the evaluator SHALL leave every instance labelled with that host unchanged, as the scenarios below state.

**Discharged by**: `checks.x86_64-linux.fleet-alert`'s store-error, `devloop`-failure, silent-host, `pendingAcrossFreeze` and `pendingAfterWake` fixture legs, its store-freeze, host-freeze and `allDatabasesFreeze` mutants, and its property test against the reference model's per-database store freeze, host freeze and pending restart, whose two-database property was shown failing against the all-freeze transition before the change and whose `pendingAcrossFreeze` leg was shown failing against the transition that kept pending time across a freeze; the operator's recorded suspend of stibnite at acceptance.

#### Scenario: A pending instance's `for` restarts after a freeze

- **WHEN** a `pending` instance was frozen on the previous run and is not frozen on this one
- **THEN** A `pending` instance that was frozen on the previous run and is not frozen on this one SHALL have its `activeSince` set to this run, so its `for` counts only runs on which its database answers and its host reports.

#### Scenario: A database's queries fail

- **WHEN** the queries on one database fail or time out
- **THEN** the evaluator raises `StoreQueryFailing`, `critical`, with a `for` of 3 min, one instance per failing database, labelled with that `database` and naming it in its message

#### Scenario: A host falls silent

- **WHEN** a host returns no `system_memory_usage_bytes`
- **THEN** every instance labelled with that host is left unchanged, posting neither a `RESOLVED` nor a re-post, until the host reports again, except the `RuleSignalMissing` instance that reports that host's own absence

#### Scenario: The store freeze is dropped

- **WHEN** the check's mutant drops the store freeze and the fixture server answers a run with an error while an instance is firing
- **THEN** the mutant posts a `RESOLVED`, and the check fails

#### Scenario: The host freeze is dropped

- **WHEN** the check's mutant drops the host freeze and the fixture server stops returning `system_memory_usage_bytes` for a host with a firing instance
- **THEN** the mutant posts a `RESOLVED`, and the check fails

#### Scenario: One failed query bounds the run

- **WHEN** a query on one database times out after 10 s
- **THEN** the run issues no further query on that database, queries the other databases within its 30 s query deadline, and so ends well inside `TimeoutStartSec = 50s`

#### Scenario: Only the failing database is frozen

- **WHEN** the burn rule's SQL on `devloop` fails on every run for 4 min while `HostOOMKill` on `fleet` fires and its condition then goes
- **THEN** one `[FIRING] StoreQueryFailing devloop` is posted after 3 min, and `HostOOMKill` resolves 5 min after its condition goes, while `devloop` is still failing

#### Scenario: Every database is frozen by one failure

- **WHEN** the check's mutant `allDatabasesFreeze` freezes every instance whenever any database fails
- **THEN** the `devloop`-failure leg fails, and the check fails

#### Scenario: A pending instance crosses a host's silence

- **WHEN** in leg `pendingAcrossFreeze` stibnite returns `system_memory_usage_bytes`, `HostProbeStale`'s condition is first returned true at stibnite's last sample, stibnite returns no `system_memory_usage_bytes` for 2 h, and then it reports with the condition true on two runs and false after
- **THEN** the evaluator posts nothing, where the transition that kept pending time across the freeze posted `[FIRING] HostProbeStale stibnite` on the first run after the silence

#### Scenario: A pending instance holds after the silence

- **WHEN** in leg `pendingAfterWake` the same silence ends and the condition stays true for 11 min while stibnite reports
- **THEN** the evaluator posts exactly one `[FIRING] HostProbeStale stibnite`, 10 min after the first run that finds stibnite reporting

#### Scenario: The pending restart is compared with the reference model

- **WHEN** Hypothesis generates timelines in which a host or a database freezes while an instance is `pending` and then thaws with the condition held or absent
- **THEN** the jq transition function's posts and state equal the reference model's at every step, and both restart the instance's `activeSince` at the first unfrozen run

#### Scenario: stibnite is suspended at acceptance

- **WHEN** at acceptance, after at least an hour of collection, the operator closes stibnite's lid for at least 30 min and opens it again
- **THEN** the evaluator's journal holds no post naming stibnite from the lid's closing until 30 min after wake, and the operator records it with the sleep and wake times from `pmset -g log`

### Requirement: Each rule's presence selector is watched

Each rule's presence selector SHALL be the bare metric name of its expression, except `up{job="node"}` for `LocalExporterDown`, and the evaluator SHALL raise `RuleSignalMissing`, `warning`, for a rule whose selector has returned no series for 30 min while an expected host reports `system_memory_usage_bytes`.

**Discharged by**: `checks.x86_64-linux.fleet-alert`'s signal-gap fixture legs, with its legs `linuxSelectorDarwinOnly`, `stibniteNotCollecting`, `darwinSignalMissing` and `nvmeExpectsStibnite`; `fleet-ingress-interface` requirement `One host table declares the agent hosts and what each reports`, whose assertion compares each row's `platform` with the inventory's `machineClass`; the operator's recorded observation that no `RuleSignalMissing` fires within 30 min of the evaluator's first run with the fleet's expected hosts, with its negative control, and within 30 min of the deploy that adds the darwin rules.

#### Scenario: A rule's expected hosts are drawn from the host table

- **WHEN** a rule's expected hosts are computed
- **THEN** A rule's expected hosts SHALL be the hosts of `flake.lib.observabilityHosts` whose `collect` is true and that write its selector, as the scenarios below state: those whose `platform` is `nixos`, those with `smartDevices`, those whose `platform` is `darwin`, or all of them.

#### Scenario: Expected hosts follow each host's platform

- **WHEN** the rule table is rendered
- **THEN** `HostMemoryPressure`, `HostOOMKill`, `ZfsPoolUnhealthy`, `SystemdUnitRestartLoop` and `SystemdUnitFailed` expect the collecting hosts whose `platform` is `nixos`; `FilesystemFillingWarn`, `FilesystemFull`, `LocalExporterDown` and `WeeklyPipelineTest` every collecting host; `NvmeCriticalWarning` and `NvmeWearHigh` the collecting hosts with `smartDevices`, pyrite and stibnite; and `LaunchdJobNotRunning`, `LaunchdJobFailed`, `LaunchdJobRestartLoop` and `HostProbeStale` the collecting hosts whose `platform` is `darwin`, stibnite

#### Scenario: A selector is empty while an expected host reports

- **WHEN** the fixture server returns no series for a rule's selector for 30 min while an expected host returns `system_memory_usage_bytes`
- **THEN** the evaluator posts one `[FIRING] RuleSignalMissing` naming that rule

#### Scenario: A selector is empty while every expected host is silent

- **WHEN** the fixture server returns no series for a rule's selector and no `system_memory_usage_bytes` for any of its expected hosts for 30 min
- **THEN** the evaluator posts nothing for that rule

#### Scenario: The NVMe selectors expect pyrite alone

- **WHEN** pyrite is the only collecting host with `smartDevices`, as before stibnite collects, and the fixture server returns `system_memory_usage_bytes` for magnetite and cinnabar only, and no `smartctl_device_critical_warning_total`, for 30 min
- **THEN** the NVMe selectors expect pyrite alone: the evaluator posts nothing for `NvmeCriticalWarning`, and once pyrite also reports memory for 30 min without that series it posts one `[FIRING] RuleSignalMissing` naming the rule

#### Scenario: The NVMe selectors also expect stibnite

- **WHEN** in leg `nvmeExpectsStibnite` stibnite collects with `smartDevices` and the fixture server returns `system_memory_usage_bytes` for magnetite, cinnabar and stibnite, and no `smartctl_device_critical_warning_total`, for 30 min
- **THEN** the evaluator posts one `[FIRING] RuleSignalMissing` naming `NvmeCriticalWarning`, because stibnite is then an expected host of the NVMe rules beside pyrite

#### Scenario: A Linux-only selector is empty while only stibnite reports

- **WHEN** in leg `linuxSelectorDarwinOnly` the fixture server returns `system_memory_usage_bytes` and stibnite's other series for stibnite alone, and no series for the selectors of `HostMemoryPressure`, `HostOOMKill`, `ZfsPoolUnhealthy`, `SystemdUnitRestartLoop` or `SystemdUnitFailed`, for 30 min
- **THEN** the evaluator posts nothing for those rules, which the expected hosts of every collecting host failed before the platform split

#### Scenario: A launchd selector is empty while stibnite reports

- **WHEN** in leg `darwinSignalMissing` the fixture server returns `system_memory_usage_bytes` for stibnite and no `launchd_job_state` for 30 min
- **THEN** the evaluator posts one `[FIRING] RuleSignalMissing` naming `LaunchdJobNotRunning`

#### Scenario: A host that does not collect is expected nowhere

- **WHEN** in leg `stibniteNotCollecting` stibnite's row has `collect = false` and the fixture server returns no launchd or textfile series while magnetite reports for 30 min
- **THEN** stibnite is no rule's expected host and the evaluator posts nothing for the darwin rules

#### Scenario: The deployed selectors are checked at acceptance

- **WHEN** at acceptance the operator runs the deployed evaluator by hand with one presence selector misspelt, its `for` at 0, scratch state and topic `fleet-acceptance`, and then waits 30 min after the evaluator's first scheduled run
- **THEN** the hand run posts `RuleSignalMissing` for the misspelt selector, the scheduled runs post none, and the operator records both

#### Scenario: The darwin selectors are deployed

- **WHEN** 30 min have passed since magnetite's deploy that adds the darwin rules, with stibnite reporting
- **THEN** no `RuleSignalMissing` names a darwin rule, and the operator records every post since the deploy with its cause

### Requirement: An always-on host's silence is reported

For each host whose `alwaysOn` and `collect` are true in `flake.lib.observabilityHosts`, magnetite and cinnabar, the evaluator SHALL raise `RuleSignalMissing` with `selector="system_memory_usage_bytes"` and that `host_name` once the store has answered but the host has been absent for 10 min since it last reported, or since the evaluator's first run, and SHALL resolve it when the host reports again; this SHALL be the only host-absence path.

**Discharged by**: `checks.x86_64-linux.fleet-alert`'s always-on-host and laptop-silence fixture legs, with the mutant that stops recording when each host last reported; `fleet-ingress-interface` requirement `otel-envelope regulates each agent from its own collector`, which carries no last-seen clause.

#### Scenario: An always-on host stops reporting while the store answers

- **WHEN** the fixture server answers every query but returns no series for magnetite for 40 min after it last reported, with `node_vmstat_oom_kill` empty, and then magnetite reports again
- **THEN** the evaluator posts one `[FIRING] RuleSignalMissing magnetite` 10 min after magnetite last reported, none for `node_vmstat_oom_kill`, and one `[RESOLVED] RuleSignalMissing magnetite` once magnetite reports again 5 min after the last run that found it silent

#### Scenario: cinnabar stops reporting while magnetite reports

- **WHEN** the fixture server returns no `system_memory_usage_bytes` for cinnabar for 40 min while magnetite reports, and then cinnabar reports again
- **THEN** the evaluator posts one `[FIRING] RuleSignalMissing cinnabar` 10 min after cinnabar last reported and one `[RESOLVED] RuleSignalMissing cinnabar` once it reports again

#### Scenario: A laptop or an on-demand host stops reporting

- **WHEN** the fixture server returns no `system_memory_usage_bytes` for pyrite, with one of its instances firing, or for electrum, for 40 min
- **THEN** the evaluator posts nothing about either host, and pyrite's firing instance neither resolves nor repeats

### Requirement: Alerts are posted to fleet-alerts with a title and a severity priority

The evaluator SHALL post each alert through `ntfy-send` to `fleet-alerts` at `https://ntfy.zt`, with `NTFY_TOKEN_FILE` naming its `alerter` credential, titled `[FIRING] <alert> <host>` or `[RESOLVED] <alert> <host>`, at priority `high` for `critical`, `default` for `warning` and `low` for `info`.
A host-less instance SHALL be titled without a host, `StoreQueryFailing` naming its failing database instead, as a scenario below states.

**Discharged by**: `checks.x86_64-linux.fleet-alert`'s fixture server, which records every post; the `alerter`-authenticated heartbeat requests recorded during the cutover; and regulator R9.3 at runtime, since once `*:fleet-*:ro` is in force a run posting without the `alerter` token has its heartbeat refused.

#### Scenario: Host-less titles

- **WHEN** a host-less instance is posted
- **THEN** `RuleSignalMissing` for a whole selector, `AlertBudgetExceeded`, `WeeklyPipelineTest` and `PullRequestQueueWaitBurn` are titled with no host, and `StoreQueryFailing` is titled `[FIRING] StoreQueryFailing <database>` or `[RESOLVED] StoreQueryFailing <database>`

#### Scenario: A post is recorded

- **WHEN** the fixture server replays a firing `critical` instance on magnetite
- **THEN** it records one post to `fleet-alerts` titled `[FIRING] <alert> magnetite` with priority `high`

#### Scenario: A host-less post is recorded

- **WHEN** the fixture server answers a run with an error for 3 min
- **THEN** it records one post to `fleet-alerts` per database whose queries failed, titled `[FIRING] StoreQueryFailing <database>`, such as `[FIRING] StoreQueryFailing fleet`, with no host, at priority `high`

### Requirement: Each completed evaluator run posts a heartbeat

Each completed run of the evaluator, including one that raised `StoreQueryFailing`, SHALL publish one message at priority `min` to `fleet-heartbeat` through `ntfy-send` with the `alerter` token. A run whose heartbeat is not accepted SHALL post nothing else, and SHALL fail once none was accepted for 180 s, counted from the last accepted one, or from the first failure where none was.

**Discharged by**: `checks.x86_64-linux.fleet-alert`'s fixture legs, which record the heartbeat on a normal run and on a store-error run; regulator R9.3's dead-man at runtime.

#### Scenario: A run meets a store error

- **WHEN** the fixture server answers every query of a run with an error
- **THEN** the run still records one post to `fleet-heartbeat` with priority `min`

#### Scenario: Heartbeats are not accepted

- **WHEN** ntfy refuses the heartbeat of consecutive runs one minute apart, while a rule fires
- **THEN** the runs less than 180 s after the last accepted heartbeat pass, the later ones fail, and the next run whose heartbeat is accepted posts the alert once

### Requirement: The dead-man on cinnabar polls the heartbeat topic after an anonymous-publish probe

On cinnabar, `fleet-deadman.timer` SHALL start `fleet-deadman.service` every 5 min, with `DynamicUser = true`, `StateDirectory = "fleet-deadman"` and `OnFailure=observability-notify@%n.service`, which SHALL first publish anonymously to `http://[::1]:2586/fleet-heartbeat` and fail if accepted, then poll `/fleet-heartbeat/json?poll=1&since=10m` there and, in its `state.json`, raise `AlertEvaluatorSilent`, `critical`, on an empty result and resolve it when a heartbeat returns.

**Discharged by**: regulator R9.3, shown able to fail at acceptance by stopping `fleet-alert.timer`, resting on world assumption `A42 — ntfy keeps a topic's messages for the cache duration it is given and returns a recent window to a poll`, whose `AlertEvaluatorSilent` reaches `fleet-alerts` only with the `alerter` credential once `*:fleet-*:ro` is in force; regulator R9.4, shown able to fail at acceptance by removing `*:fleet-*:ro`; and the assertions that hold R9.4's premise on cinnabar, `fleet-alert.nix`'s on ntfy's listener and access entries and cinnabar's on the dead-man's ordering, each shown able to fail by an `extendModules` override.

#### Scenario: The evaluator's timer is stopped

- **WHEN** at acceptance the operator stops `fleet-alert.timer` on magnetite, then starts it again
- **THEN** `AlertEvaluatorSilent` is posted to `fleet-alerts` within 15 min of the stop, and its `RESOLVED` after the start, and the operator records both

#### Scenario: The anonymous read-only entry is removed

- **WHEN** at acceptance the operator removes `*:fleet-*:ro` from cinnabar's `auth-access`
- **THEN** the probe's anonymous publish is accepted, `fleet-deadman.service` fails, a `FAILED` naming it and cinnabar appears on `fleet-alerts`, and the operator records both

#### Scenario: The probe is refused

- **WHEN** the access entries are in force and the dead-man runs
- **THEN** the probe's anonymous publish is refused with 403 and the unit goes on to poll

### Requirement: ntfy grants the fleet topics to alerter through declarative provisioning

cinnabar's ntfy SHALL set `auth-access` to `alerter:fleet-*:rw` and `*:fleet-*:ro`, SHALL leave `auth-default-access` at `read-write`, and SHALL read `NTFY_AUTH_USERS=alerter:<bcrypt hash>:user` and `NTFY_AUTH_TOKENS=alerter:<token>` from `services.ntfy-sh.environmentFile`, the `ntfy-env` file of the per-machine `ntfy-alerter-env` generator, whose replacement restarts `ntfy-sh.service`.

**Discharged by**: `checks.x86_64-linux.ntfy-provisioning` with its mutants; regulator R9.4; the operator's recorded anonymous publish to a host-named topic at acceptance.

#### Scenario: The rendered provisioning strings are checked

- **WHEN** `checks.x86_64-linux.ntfy-provisioning` reads the rendered `NTFY_AUTH_*` strings and `auth-access`, within its evaluation budget of 0.5 GiB
- **THEN** it passes only if the token matches `^tk_[-_A-Za-z0-9]{29}$`, the hash has bcrypt's shape, and every access entry names a provisioned user, and it fails on a mutant for each of the three

#### Scenario: The access entries arrive last

- **WHEN** the cutover is deployed
- **THEN** cinnabar first provisions `alerter` and its token with no access entries, magnetite then deploys the token-bearing notifier and evaluator, and cinnabar last adds `auth-access`, after which R9.4's probe confirms the refusal, so no publish is refused at any step

#### Scenario: A host-named topic stays anonymous

- **WHEN** after the access entries are in force a client without a token publishes to a topic named after a host
- **THEN** ntfy accepts it, and the operator records the accepted publish

### Requirement: ntfy counts each mesh client as its own visitor

cinnabar's ntfy SHALL set `behind-proxy: true`, `proxy-trusted-hosts` to `::1` and `visitor-prefix-bits-ipv6: 128`, and SHALL exempt no host through `visitor-request-limit-exempt-hosts`.

**Discharged by**: the operator's recorded observation, at the cutover's first cinnabar deploy, that ntfy counts requests from two mesh clients as two visitors; no evaluation-time check applies, because one would only restate cinnabar's own settings.

#### Scenario: Two mesh clients publish

- **WHEN** at the cutover's first cinnabar deploy each of two mesh hosts reads its anonymous `/v1/account` from `https://ntfy.zt` after publishing to its own host-named topic
- **THEN** each sees only its own requests counted, rather than one budget shared through `::1` or one `/64`, and the operator records both answers

### Requirement: The alerter token travels only as a file

The `ntfy-alerter` generator, shared by magnetite, cinnabar, pyrite, electrum, galena, scheelite and stibnite, SHALL hold only the `alerter` token, as `token` with mode `0400`, owned on stibnite by `_otelcol`, and SHALL gain a reader only through `clan vars fix`, never by being generated again; the per-machine `ntfy-alerter-env` generator, declared on cinnabar only, SHALL derive `ntfy-env` from that token.

**Discharged by**: `checks.<system>.package-ntfy-send-test-token-transport` with its argv mutant; the resolve-hook assertion in `observability-notify.nix`, shown able to fail by an `extendModules` override; `checks.x86_64-linux.otel-collector-darwin`'s notifier wrapper cases over a recording `ntfy-send`; the vars step's records of the decrypted token's sha256 before and after stibnite is added as a reader; the cutover order, resting on world assumption `A39 — ntfy refuses a request whose token it does not know, even where anonymous access is allowed`; the `alerter`-authenticated heartbeat requests recorded during the cutover; once `*:fleet-*:ro` is in force, the forced failure notice delivered with `alerter` and regulator R9.3's `AlertEvaluatorSilent`, both of which ntfy refuses without the token; and stibnite's refused anonymous post and accepted wrapper post at acceptance, resting on world assumption `A66 — ntfy refuses an anonymous post to a fleet topic from stibnite`.

#### Scenario: A `fleet-*` publisher passes the token to `ntfy-send`

- **WHEN** a `fleet-*` publisher posts through `ntfy-send`
- **THEN** `ntfy-send` SHALL, when `NTFY_TOKEN_FILE` is set, send `Authorization: Bearer` with that file's token without placing it on curl's argument list, and every `fleet-*` publisher, stibnite's notifier wrapper among them, SHALL pass the token to it through `NTFY_TOKEN_FILE`.

#### Scenario: The sender is run with a recording curl

- **WHEN** `checks.<system>.package-ntfy-send-test-token-transport` runs `ntfy-send` with `NTFY_TOKEN_FILE` set and a recording curl stub
- **THEN** the token never appears in the stub's argument list and arrives as an `Authorization: Bearer` header read from stdin, and a mutant script passing the header on the argument list fails the test

#### Scenario: Each notified unit's resolve hooks carry the token

- **WHEN** magnetite's and cinnabar's configurations are evaluated
- **THEN** `observability-notify.nix`'s assertion holds that every notified unit's resolve hooks run under `env NTFY_TOKEN_FILE=<tokenFile>`, and an `extendModules` override replacing one unit's hooks makes evaluation fail

#### Scenario: stibnite is added as a reader

- **WHEN** the vars step runs `CLAN_NO_COMMIT=1 clan vars fix stibnite --generator ntfy-alerter`
- **THEN** the sha256 of the decrypted token, never printed, is the same before and after, `vars/shared/ntfy-alerter/token/machines/` lists seven readers, and the step stops otherwise

#### Scenario: stibnite's wrapper posts with the token file

- **WHEN** `checks.x86_64-linux.otel-collector-darwin` runs `observability-notify-run` over a recording `ntfy-send`, and stibnite's activation installs its copy of the token
- **THEN** the token reaches `ntfy-send` only through `NTFY_TOKEN_FILE`, and on stibnite the token's file is owned by `_otelcol` with mode `0400`, which the operator records after the activation

#### Scenario: stibnite posts without the token

- **WHEN** at acceptance an anonymous post to `fleet-acceptance` is sent from stibnite
- **THEN** ntfy refuses it with 403, while the wrapper's `FAILED otel-envelope on stibnite`, posted with the token, was accepted, and the operator records both

### Requirement: The alert budget is counted over the evaluator's state and the notifier's FAILED log

The evaluator SHALL count the non-`info` `FIRING` posts of the last 24 h in its state file together with the lines of `/var/lib/observability-notify/failed.log`, and when they exceed 10 across the fleet or 3 for `stibnite` or for `pyrite`, SHALL post one `AlertBudgetExceeded` per 24 h naming the rule and host with the most firings, suppressing no alert.
A missing `failed.log` SHALL count as empty, and a `failed.log` that exists but cannot be read SHALL fail the run before any post.

**Discharged by**: regulator R9.1, shown able to fail by `checks.x86_64-linux.fleet-alert`'s two budget legs, and its unreadable-log leg.

#### Scenario: The fleet budget is exceeded

- **WHEN** the check fires 11 synthetic instances within 24 h
- **THEN** exactly one `AlertBudgetExceeded` is posted and all 11 `FIRING` posts are recorded

#### Scenario: A laptop's budget is exceeded

- **WHEN** the check fires 4 synthetic instances on `stibnite` within 24 h
- **THEN** exactly one `AlertBudgetExceeded` is posted

#### Scenario: The FAILED log cannot be read

- **WHEN** the check makes an existing `failed.log` unreadable
- **THEN** the run exits non-zero and posts nothing

### Requirement: The rule check runs promtool, fixture mutants and a property test

`checks.x86_64-linux.fleet-alert` SHALL run `promtool check rules` over the rendered YAML, run the evaluator in the build sandbox against a loopback fixture server that replays canned query responses and records every ntfy post, compare the jq transition function with a Python reference model over Hypothesis-generated timelines, run the dead-man with its ping step against the ntfy stand-in and a loopback ping stand-in that records each request (R9.6), and fail on each of its mutants.

**Discharged by**: the check's own mutants, each of which must produce a non-empty failure list, and the plan-time measurement of its evaluation cost with `NIX_SHOW_STATS`.

#### Scenario: The mutants are run

- **WHEN** the check runs its mutants: no state write, a `for` of 0, no store freeze, no absence freeze, a malformed expression, and a notifier template without `NTFY_TOKEN_FILE`
- **THEN** each produces a non-empty failure list, and the unmutated evaluator produces none

#### Scenario: The ping mutants are run

- **WHEN** the check runs a dead-man that pings before its probe, one that pings without a heartbeat, one that pings before its posts, a ping step that accepts any `200`, and a ping step that prints its configuration in its failure line
- **THEN** the dead-man legs reject each at a named leg: a probe answered 200 that still pinged, an empty window that pinged, a failed post that pinged, an `OK (not found)` answer that did not fail the run, and an `OK (not found)` answer whose message printed the URL; and the unmutated dead-man passes every leg

#### Scenario: The check's evaluation cost is measured

- **WHEN** the check's derivation is evaluated with `NIX_SHOW_STATS`
- **THEN** its evaluation stays within the 0.5 GiB budget

### Requirement: The evaluator's memory ceiling and start timeout are asserted

`fleet-alert.service` SHALL run with `MemoryMax = 64M`, and the `fleet-alert` module SHALL assert it and that a run's worst case, the later of the query deadline plus the heartbeat's post timeout and the post deadline, plus one post timeout and the notifier hook's post timeout, is below `TimeoutStartSec`, which is below the timer period, when magnetite's configuration is evaluated.

**Discharged by**: regulator R9.5, the module's assertions, with its mutant that drops `MemoryMax`, and the timing relation's failure at the earlier `postDeadlineSec = 40`.

#### Scenario: The memory ceiling is dropped

- **WHEN** a mutant of magnetite's configuration drops `MemoryMax` from `fleet-alert.service`
- **THEN** magnetite's evaluation fails on the `fleet-alert` module's assertion

### Requirement: The weekly test rule is evaluated in one window each Monday

`WeeklyPipelineTest` SHALL query `count(count by (host_name) (system_memory_usage_bytes))` at severity `info` with a `for` of 0, and the evaluator SHALL evaluate it only on Mondays from 09:00 to 09:05 in the `America/New_York` time zone that the rule table names, converting that zone for this rule alone while magnetite's `time.timeZone` stays unset.

**Discharged by**: `checks.x86_64-linux.fleet-alert`'s window legs inside and on either side of the window; regulator R9.3's weekly observation by the operator.

#### Scenario: Runs inside and outside the window

- **WHEN** the fixture legs run the evaluator at a Monday 09:02 and at a Monday 08:59 and 09:06 in `America/New_York`
- **THEN** only the 09:02 run posts `[FIRING] WeeklyPipelineTest` at priority `low`, and no `RESOLVED` follows it

### Requirement: This capability states its own trust boundary

This capability SHALL state what its properties guarantee and what they do not, and SHALL NOT be described, by itself or in any downstream report, as an end-to-end guarantee that an alert reaches a person.

**Discharged by**: the requirement's own statement in the scenarios below; no regulator applies.

#### Scenario: The properties above are read as a set

- **WHEN** the properties of this capability are read as a set
- **THEN** what they establish is that the evaluator queries each rule's database as `regulator` on the path its language names, that the rules render from one source to the evaluator and to `promtool`, that instance state, freezes, presence watching, titles, priorities, heartbeats, the dead-man and its ping behave as the fixture check, its mutants, its property test and the recorded acceptance observations show, and that ntfy is configured with the stated access entries, provisioning and proxy settings

#### Scenario: A guarantee about ntfy's enforcement is sought

- **WHEN** someone asks whether these properties guarantee that ntfy refuses an anonymous `fleet-*` publish, rate-limits each client separately, or delivers a message to a subscribed device
- **THEN** the answer is no: ntfy enforces the access entries and rate limits and delivers to subscribed devices, and this machine only configures it, which R9.4's probe and the acceptance observations monitor

#### Scenario: A guarantee about the token's secrecy is sought

- **WHEN** someone asks whether only the evaluator, the dead-man, the notifier and stibnite's notifier wrapper can read the `alerter` token
- **THEN** the answer is no: any root process on a host holding a copy, magnetite, cinnabar, pyrite, electrum, galena, scheelite or stibnite, can read it, and on stibnite so can any process running as `_otelcol`, which also runs the agent collector

#### Scenario: A guarantee that a compromised laptop posts only its own notices is sought

- **WHEN** someone asks whether a compromised stibnite can post only its own failure notices
- **THEN** the answer is no: whoever reads stibnite's copy of the token can post to any `fleet-*` topic, alerts and heartbeats included, as whoever reads pyrite's copy can today, because ntfy grants the one `alerter` token every `fleet-*` topic and cannot tell which host posted; stibnite's copy also travels on a laptop that leaves the operator's premises, and it stays valid until the shared token is replaced

#### Scenario: A guarantee about an ntfy outage is sought

- **WHEN** someone asks whether an outage of cinnabar or its ntfy is reported
- **THEN** the answer is that the dead-man stops pinging healthchecks.io, which emails the operator once the check's period and grace pass; healthchecks.io evaluates the period and grace and sends the email, the operator's mail provider delivers it, and this machine only pings, so nothing reports the outage if healthchecks.io fails at the same time

#### Scenario: A guarantee about the watch's configuration is sought

- **WHEN** someone asks whether the check's period, grace and email integration are as the runbook states
- **THEN** the answer is no: they are set in healthchecks.io's web interface, not by this machine, and only the acceptance stops and later outages observe them

#### Scenario: A guarantee about the ping URL's secrecy is sought

- **WHEN** someone asks whether only the dead-man can send a ping that keeps the check up
- **THEN** the answer is no: the URL is a bearer credential, any root process on cinnabar can read it, and anyone holding it can keep the check up while the alert path is down

#### Scenario: An end-to-end guarantee is sought

- **WHEN** someone asks whether these properties guarantee that an alert reaches a person
- **THEN** the answer is no: each stage's configuration, the fixture check and the recorded acceptance observations behave as stated, and nothing here observes an alert or an email reaching a person's device

### Requirement: The pull-request queue-wait rule reads devloop through SQL

The rule table SHALL hold `PullRequestQueueWaitBurn`, `database = "devloop"`, `language = "sql"`, `for = "1h"`, severity `warning`, with no presence selector, whose `expr` returns one row with a `value` column, the share of first-attempt pull-request `ci_build` rows that started and finished in the last 24 hours whose `started_at` is over an hour after `created_at`, only when there are at least 10 such rows and that share exceeds one in ten.

**Discharged by**: `checks.x86_64-linux.fleet-alert`'s burn-rule timeline leg, taken from the `fleet-alerting` scenario `More than one in ten pull-request builds waited over an hour`; `vmTests.x86_64-linux.devloop-ingest`'s burn-rule case, which runs this query on GreptimeDB 1.2.1; the operator's hand run over the week before deploy.

#### Scenario: The rule's expression is rendered

- **WHEN** the rule table is rendered
- **THEN** `PullRequestQueueWaitBurn`'s `expr` is `SELECT CAST(sum(CASE WHEN c.started_at > c.created_at + INTERVAL '1 hour' THEN 1 ELSE 0 END) AS DOUBLE) / count(*) AS value FROM ci_build c JOIN (SELECT build_id, min(finished_at) AS first_finished FROM ci_build GROUP BY build_id) f ON c.build_id = f.build_id AND c.finished_at = f.first_finished WHERE c.pr_number IS NOT NULL AND c.started_at IS NOT NULL AND c.finished_at >= now() - INTERVAL '24 hours' HAVING count(*) >= 10 AND sum(CASE WHEN c.started_at > c.created_at + INTERVAL '1 hour' THEN 1 ELSE 0 END) * 10 > count(*)`

#### Scenario: The timeline is replayed

- **WHEN** the fixture server answers the rule's SQL with one row `value = 0.15` on 65 consecutive runs and then with no row for 5 min
- **THEN** the evaluator posts one `[FIRING] PullRequestQueueWaitBurn` at priority `default` on the 61st run, nothing on runs 62 to 65 while the row persists, and one `[RESOLVED] PullRequestQueueWaitBurn` 5 min after the row disappears

#### Scenario: A build is run again

- **WHEN** `ci_build` holds two rows for one `build_id`, the second a rerun with a later `finished_at`
- **THEN** only the row with the smallest `finished_at` for that `build_id`, its first attempt, counts toward the share

#### Scenario: The query runs on the real store

- **WHEN** `devloop-ingest` loads `ci_build` with 10 pull-request builds of which 2 waited over an hour, then 9 of which 2 did, then 10 of which 1 did with an eleventh row that reruns one of the fast builds after an hour
- **THEN** the query returns one row the first time and none the other two, because the rerun row is not its build's first attempt

### Requirement: The dead-man pings the watch service only after a passing run

When `services.fleet-alert.deadman.pingConfigFile` is set, as it SHALL be on cinnabar, `fleet-deadman.service` SHALL send one request with an empty body to the URL that file holds as the last step of a run whose R9.4 probe was refused with 403, whose poll of `fleet-heartbeat` held a message from the last 10 min and whose posts were all sent, SHALL fail the run unless the answer is exactly `OK`, and SHALL send nothing, not even `/fail`, on any other run.

**Discharged by**: regulator R9.6, the dead-man legs of `checks.x86_64-linux.fleet-alert` against the ntfy stand-in and the ping stand-in, with its mutants; the deployed dead-man's journal after the first cinnabar deploy; the operator's recorded stops of `ntfy-sh.service` on cinnabar and of `fleet-alert.timer` on magnetite; resting on world assumption `A53 — healthchecks.io counts a ping by its URL and emails when pings stop for longer than a check's period and grace`.

#### Scenario: A passing run pings once

- **WHEN** the ping stand-in answers `OK`, the probe is refused with 403, the poll returns one heartbeat and no post is pending
- **THEN** the run exits 0 and the request log the two stand-ins share records the probe, the poll and exactly one ping, to the configured path, in that order

#### Scenario: A failing run sends nothing

- **WHEN** the probe is answered 200, 500 or not at all, or the poll fails, or a post fails
- **THEN** the run exits non-zero and the ping stand-in records no request

#### Scenario: The heartbeat window is empty

- **WHEN** the probe is refused with 403 and the poll returns no heartbeat
- **THEN** one `[FIRING] AlertEvaluatorSilent` is posted, the run exits 0, and the ping stand-in records no request

#### Scenario: The watch service does not know the check

- **WHEN** the ping stand-in answers `200` with the body `OK (not found)`
- **THEN** the run exits non-zero with a message naming that body and not the URL, so the notifier posts `FAILED fleet-deadman on cinnabar`

#### Scenario: The watch service cannot be reached

- **WHEN** the ping URL names a closed port
- **THEN** the run exits non-zero with `fleet-deadman: external ping failed` and a message that does not contain the URL

#### Scenario: The deployed dead-man pings

- **WHEN** cinnabar has been deployed with the option set for 30 min
- **THEN** each run's journal records the ping accepted, the watch service lists one ping per run, and no `FAILED fleet-deadman` arrives

#### Scenario: The notification service is stopped at acceptance

- **WHEN** the operator stops `ntfy-sh.service` on cinnabar and starts it again after the email arrives
- **THEN** the runs during the stop fail their probe and send no request, the watch service's down email arrives at least 15 and at most 20 min after the last accepted ping, and a run after the start pings, at the latest the second, and the up email follows

#### Scenario: The evaluator's timer is stopped at acceptance

- **WHEN** the operator stops `fleet-alert.timer` on magnetite for 30 min, then starts it
- **THEN** the dead-man's runs post `AlertEvaluatorSilent` and send no request once no heartbeat is in their window, the last accepted ping falls up to 10 min after the stop, the down email arrives at least 15 and at most 20 min after that ping, and after the start the `RESOLVED`, a ping and the up email follow

### Requirement: The ping URL travels only as a credential read on stdin

The per-machine generator `fleet-deadman-ping` on cinnabar SHALL take the ping URL through a hidden, persisted, undeployed prompt, reject any value that is not an `https://hc-ping.com/<uuid>` URL, and write the secret `curl-config`; `fleet-deadman.service` SHALL load it with `LoadCredential=external-ping:<path>` and give it to curl on stdin with `-K -`, and the `fleet-alert` module SHALL assert that `pingConfigFile` is not under the Nix store.

**Discharged by**: the ping step's transport test with a recording curl and its argv mutant; the store-path assertion, shown able to fail by an `extendModules` override; the generator's validation at the gated `clan vars generate`; `systemctl cat fleet-deadman.service` and `systemctl show fleet-deadman -p Environment` after the first cinnabar deploy.

#### Scenario: A value that is not a ping URL is entered

- **WHEN** at `clan vars generate cinnabar --generator fleet-deadman-ping` the prompt receives a value that does not match `^https://hc-ping\.com/[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$`, such as a slug URL or one with trailing whitespace
- **THEN** the generator fails and writes no `curl-config`

#### Scenario: The ping step is run with a recording curl

- **WHEN** the transport test runs the ping step with a recording curl stub and a fixture configuration
- **THEN** the URL never appears in the stub's argument list and arrives on its stdin, and a mutant passing the URL as an argument fails the test

#### Scenario: The credential path points into the Nix store

- **WHEN** an `extendModules` override sets cinnabar's `pingConfigFile` to a file written with `pkgs.writeText`
- **THEN** cinnabar's evaluation fails on the `fleet-alert` module's assertion

#### Scenario: The deployed unit is inspected

- **WHEN** after the first cinnabar deploy the operator reads `systemctl cat fleet-deadman.service | grep -E '^(Environment=|LoadCredential=)'` and `systemctl show fleet-deadman -p Environment`
- **THEN** the unit file holds `Environment="FLEET_DEADMAN_PING_CONFIG=%d/external-ping"` and `LoadCredential=external-ping:/run/secrets/vars/per-machine/cinnabar/fleet-deadman-ping/curl-config`, and the shown environment holds no `hc-ping` string
