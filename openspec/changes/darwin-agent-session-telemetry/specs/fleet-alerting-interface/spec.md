## MODIFIED Requirements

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
- **AND** `<kept-alive labels>` is rendered from the union over darwin rows of `flake.lib.launchdKeptAlive <host>`, which is `schema.nix`'s base list `launchdKeptAlive` plus `org.nixos.otel-agent-session` on a row that sets `agentTelemetry`, each Mac's darwin fragment asserting its own list equal to the allow-listed labels whose evaluated `KeepAlive` is true there; and `<labels in notifiedUnits>` from the `org.nixos.<unit>` label of each unit in the `notifiedUnits` of those hosts' own rows, each with its literal dots written `[.]`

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

#### Scenario: The agent-session daemon stops on stibnite

- **WHEN** the fixture server answers, for 15 min, `org.nixos.otel-agent-session` `not_running` on stibnite in leg `agentSessionKeptAlive`
- **THEN** the evaluator posts one `[FIRING] LaunchdJobNotRunning stibnite`, and rosegold, whose row does not set `agentTelemetry`, evaluates with its own kept-alive list, which lacks that label

#### Scenario: The probe's textfile goes stale

- **WHEN** the fixture server replays, in leg `probeStale`, `node_textfile_mtime_seconds` for stibnite's `launchd.prom` more than 300 s behind the run's time on every run for 10 min while stibnite reports `system_memory_usage_bytes`
- **THEN** the evaluator posts one `[FIRING] HostProbeStale stibnite`

#### Scenario: A launchd job relaunches in a loop

- **WHEN** the fixture server replays, in leg `restartLoop`, a `launchd_job_runs_total` on stibnite that increases by more than 5 within 15 min
- **THEN** the evaluator posts one `[FIRING] LaunchdJobRestartLoop stibnite` on that run

#### Scenario: A memory alert carries its attribution

- **WHEN** the fixture server replays a firing `HostMemoryPressure` or `HostOOMKill` instance on a host
- **THEN** the posted body carries that host's `topk(3, process_memory_usage_bytes)`, `node_zfs_arc_size` and summed `system_paging_usage_bytes{state="used"}`, and states that resident memory omits swapped-out pages

## ADDED Requirements

### Requirement: Langfuse's send failures are alerted at low priority

The rule table SHALL hold `LangfuseSendFailing` on `fleet`, severity `info`, `for` 1 h, no presence selector: per host, `increase(otelcol_exporter_send_failed_spans_total{exporter="otlp_http/langfuse"}[1d]) > increase(otelcol_exporter_sent_spans_total{exporter="otlp_http/langfuse"}[1d])`, so a Langfuse block is posted at priority `low` and a host that sent nothing raises nothing.

**Discharged by**: `checks.x86_64-linux.fleet-alert`'s `promtool check rules` and its legs `langfuseBlocked` and `langfuseHealthy`, with a mutant at severity `warning` that fails the priority assertion; `agent-session-telemetry-interface` requirement `The host collector keeps Langfuse's send counters`; resting on world assumption `A205 — Langfuse Cloud ingests OTLP traces as read on 2026-11-22`.

#### Scenario: Langfuse refuses every span for a day

- **WHEN** the fixture server replays, in leg `langfuseBlocked`, pyrite's failed-span counter rising by 500 and its sent-span counter flat over 25 h
- **THEN** the evaluator posts one `[FIRING] LangfuseSendFailing pyrite` at priority `low`

#### Scenario: Langfuse accepts with occasional failures

- **WHEN** the fixture server replays, in leg `langfuseHealthy`, 500 sent and 3 failed spans a day
- **THEN** the evaluator posts nothing for `LangfuseSendFailing`
