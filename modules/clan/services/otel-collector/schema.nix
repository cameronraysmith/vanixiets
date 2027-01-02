# Single source of the collector's allow-lists and bounds (ADR-004
# "Implementation surface"; design D8, D9). The otel-collector clan service
# builds its receivers, transforms and exporter headers from it, its agent
# assertions read the unit allow-list, owner aliases, rate assumption and
# unit cap, otel-envelope's hourly clauses read the budget, and
# checks.x86_64-linux.otel-collector-config reads its databases. import-tree loads every .nix file under
# modules/, so this is a flake-parts module exposing the data as
# flake.lib.otelCollectorSchema; nothing imports it by path. S1 carries the
# keys S1 deploys; later slices add theirs here.
{ config, lib, ... }:
{
  flake.lib.otelCollectorSchema = {
    # ADR-004's systemd unit allow-list, `.service` units only, as systemd
    # unit patterns. At most budget.units of them may match on one host
    # (ADR-004 Q12).
    systemdUnits = [
      "gitea.service"
      "gitea-mq.service"
      "nixbot*.service"
      "niks3*.service"
      "nix-daemon.service"
      "nix-grpc-daemon.service"
      "harmonia-gc.service"
      "postgresql.service"
      "nginx.service"
      "greptimedb.service"
      "opentelemetry-collector.service"
      "omnigent-host-*.service"
      "omnigraph-server.service"
      "otel-envelope.service"
      "devloop-reconcile.service"
      "greptimedb-envelope.service"
      "greptimedb-export.service"
      "greptimedb-schema.service"
      "prometheus-node-exporter.service"
      "prometheus-smartctl-exporter.service"
      "zfs-assert-*.service"
      "zfs-set-*.service"
      "unclean-boot*.service"
      # A failed notifier post becomes a SystemdUnitFailed instance, which
      # the evaluator retries until ntfy accepts it (S3 review F2).
      "observability-notify@*.service"
    ];

    # omnigent-host-<owner>.service is stored as omnigent-host-<alias>.service
    # (ADR-003 item 17), so no owner's name becomes a label value. Opaque and
    # stable: a new owner takes the next number and no alias is renumbered.
    ownerAliases = {
      cameron = "owner-1";
      janettesmith = "owner-2";
    };

    # Resource attributes the store promotes to labels (ADR-003 item 15).
    promotedResourceAttributes = [
      "host.name"
      "systemd.unit.name"
      "process.executable.name"
    ];

    # node_exporter series kept; every other is dropped (ADR-004).
    nodeExporterKeep = [
      "node_zfs_zpool_state"
      "node_zfs_arc_size"
      "node_zfs_arc_c"
      "node_zfs_arc_c_min"
      "node_zfs_arc_c_max"
      "node_zfs_arc_hits"
      "node_zfs_arc_misses"
      "node_zfs_arc_memory_throttle_count"
      "node_vmstat_oom_kill"
      # Whether a slow build had to wait, and for what: the time in which some
      # process waited for the processor, memory or a disk, and in which all did.
      "node_pressure_cpu_waiting_seconds_total"
      "node_pressure_io_waiting_seconds_total"
      "node_pressure_io_stalled_seconds_total"
      "node_pressure_memory_waiting_seconds_total"
      "node_pressure_memory_stalled_seconds_total"
      "node_procs_running"
      "node_procs_blocked"
      # What memory in pieces costs: huge pages that were found or not, the
      # search for them, and pages that came back from disk or swap.
      "node_vmstat_thp_fault_alloc"
      "node_vmstat_thp_fault_fallback"
      "node_vmstat_compact_stall"
      "node_vmstat_compact_fail"
      "node_vmstat_compact_success"
      "node_vmstat_pgmajfault"
      "node_vmstat_pswpin"
      "node_vmstat_pswpout"
      # The textfile collector's own series, on hosts with a registered
      # textfile writer (vanixiets.nodeExporter.textfileWriters), which
      # HostProbeStale reads (F76).
      "node_textfile_mtime_seconds"
      "node_textfile_scrape_error"
      # magnetite's memory budget (CAM-111 design D11): its probe's
      # textfile, written by flake.modules.nixos.magnetite-memory-budget.
      # No other host writes these names.
      "vanixiets_unit_memory_current_bytes"
      "vanixiets_unit_memory_peak_bytes"
      "vanixiets_zram_orig_data_bytes"
      "vanixiets_zram_compr_data_bytes"
      "vanixiets_zram_mem_used_bytes"
      "vanixiets_unit_memory_high_events"
      # The last successful PostgreSQL backup (back-up-postgresql-off-host
      # design D11): written to the textfile collector by
      # flake.modules.nixos.postgresql-backup where the backup is on.
      "vanixiets_postgresql_backup_last_success_timestamp_seconds"
      # The account's R2 usage (track-r2-usage design D2): written to the
      # textfile collector by flake.modules.nixos.r2-usage on the one host
      # where the poller is on (flake.lib.r2Usage.seriesNames).
      "vanixiets_r2_bucket_payload_bytes"
      "vanixiets_r2_bucket_metadata_bytes"
      "vanixiets_r2_bucket_objects"
      "vanixiets_r2_bucket_pending_uploads"
      "vanixiets_r2_operations"
      "vanixiets_r2_billing_period_start_timestamp_seconds"
      "vanixiets_r2_billing_period_end_timestamp_seconds"
      "vanixiets_r2_last_success_timestamp_seconds"
      # omnigraph-server's readiness, graphs and storage: written to the
      # textfile collector by flake.modules.nixos.omnigraph-probe on the
      # hosts serving omnigraph (flake.lib.omnigraphProbe.seriesNames).
      "vanixiets_omnigraph_ready"
      "vanixiets_omnigraph_graphs"
      "vanixiets_omnigraph_start_to_ready_seconds"
      "vanixiets_omnigraph_graph_reads_ok"
      "vanixiets_omnigraph_graph_entities"
      "vanixiets_omnigraph_graph_manifest_version"
      "vanixiets_omnigraph_graph_storage_format"
      "vanixiets_omnigraph_dataset_used_bytes"
      "vanixiets_omnigraph_dataset_quota_bytes"
      "vanixiets_omnigraph_dataset_snapshots"
      "vanixiets_omnigraph_lock_recoveries_total"
      # The last successful omnigraph backup: written to the textfile
      # collector by flake.modules.nixos.omnigraph-backup where the backup
      # is on.
      "vanixiets_omnigraph_backup_last_success_timestamp_seconds"
      # Each ZFS pool's capacity and fragmentation, and each dataset's USED,
      # quota and USEDSNAP where its quota is set locally, which
      # node_exporter's zfs collector does not report: written to the
      # textfile collector by flake.modules.nixos.zpool-probe on every host
      # with ZFS (flake.lib.zpoolProbe.seriesNames).
      "vanixiets_zpool_capacity_ratio"
      "vanixiets_zpool_fragmentation_ratio"
      "vanixiets_zfs_dataset_used_bytes"
      "vanixiets_zfs_dataset_quota_bytes"
      "vanixiets_zfs_dataset_snapshots_used_bytes"
      # Each ZFS pool's data errors and device error counters, and the end
      # and error count of its last completed scrub, from `zpool status -j`,
      # which the zfs collector does not report either: a pool can stay
      # ONLINE with its device counters at zero while it lists a data error.
      "vanixiets_zpool_data_errors"
      "vanixiets_zpool_device_errors"
      "vanixiets_zpool_scrub_end_timestamp_seconds"
      "vanixiets_zpool_scrub_errors"
      # The last success of fleet-records, which FleetRecordsStale reads.
      config.flake.lib.fleetRecords.seriesName
      # The age of the oldest nix-daemon worker with a child process, which
      # NixDaemonWorkerStuck reads: written to the textfile collector by
      # flake.modules.nixos.nix-daemon-probe on every host running the
      # daemon (flake.lib.nixDaemonWorkers).
      "nix_daemon_busy_worker_age_seconds"
      # Whether a restart would change the running system, which
      # RestartChangesSystem reads: written to the textfile collector by
      # flake.modules.nixos.start-up-probe on every NixOS host.
      config.flake.lib.startUpProbe.seriesName
      # Why a host waits to take a release, and since when: written to the
      # textfile collector by fleet-converge-gate on every host that takes
      # releases.
      config.flake.lib.fleetConvergence.waitingSeries
      # GitHub's last accepted delivery to the merge queue, which
      # MergeQueueDeaf reads: written to the textfile collector by
      # flake.modules.nixos.queue-delivery-probe on magnetite.
      config.flake.lib.queueDeliveryProbe.seriesName
      # The tags pushed to sciexp/orbifold, which TagPushed reads: written to
      # the textfile collector by flake.modules.nixos.tag-push-probe on
      # magnetite. The second counts the journal lines that probe could not
      # read, which TagJournalUnread reads.
      config.flake.lib.tagPushProbe.seriesName
      config.flake.lib.tagPushProbe.unreadSeriesName
    ]
    # What became of the collections a filling Nix store starts, which the
    # alert on that disk reads: written to the textfile collector by
    # flake.modules.nixos.nix-store-relief on magnetite.
    ++ config.flake.lib.nixStoreRelief.seriesNames
    ++ config.flake.lib.webReachProbe.seriesNames
    ++ config.flake.lib.signInRefusals.seriesNames;

    # The units magnetite's memory budget reports (CAM-111 design D11), as
    # systemctl patterns: those running there on 2026-11-18 that hold memory
    # or compete with nixbot's evaluations. A probe reads systemd's
    # MemoryCurrent and MemoryPeak; the collector's systemd receiver has unit
    # memory too since contrib 0.160.0, which agent.nix leaves off.
    # system.slice and user.slice are reported beside them as totals.
    memoryBudgetUnits = [
      "nixbot.service"
      "nix-daemon.service"
      "greptimedb.service"
      "postgresql.service"
      "gitea.service"
      "gitea-mq.service"
      "niks3*.service"
      "nginx.service"
      "matrix-synapse.service"
      "kanidm.service"
      "livekit.service"
      "perses.service"
      "opentelemetry-collector.service"
      "omnigent.service"
      "omnigent-host-*.service"
      "omnigraph-server.service"
      "tor.service"
      "tincr-*.service"
      "systemd-journald.service"
      # The nightly PostgreSQL backup (back-up-postgresql-off-host design
      # D10): the job and the dumps it starts.
      "restic-backups-*.service"
      "postgresqlBackup-*.service"
      "postgresql-dump-globals.service"
      "comin.service"
    ];

    # The collector's own telemetry kept from 127.0.0.1:8888 (design D4;
    # ADR-003 item 26): queue size and capacity, send and enqueue failures,
    # receiver refusals. The counters carry no `_total` suffix (contrib
    # 0.155.0 and 0.166.0).
    otelcolKeep = [
      "otelcol_exporter_queue_size"
      "otelcol_exporter_queue_capacity"
      "otelcol_exporter_send_failed_metric_points"
      "otelcol_exporter_send_failed_log_records"
      "otelcol_exporter_enqueue_failed_metric_points"
      "otelcol_exporter_enqueue_failed_log_records"
      "otelcol_receiver_refused_metric_points"
      "otelcol_receiver_refused_log_records"
    ];

    # The agent-session collector's own counters the host collector stores,
    # on hosts whose row sets langfuse, for the Langfuse exporter only: its
    # sent and failed spans, which LangfuseSendFailing compares
    # (darwin-agent-session-telemetry design D9). Separate from otelcolKeep,
    # so no other host's scrape changes.
    otelcolAgentSessionKeep = [
      "otelcol_exporter_sent_spans"
      "otelcol_exporter_send_failed_spans"
    ];

    cominKeep = [ "comin_.*" ];

    # nix-grpc-daemon's build-stage series (nix-grpc-store
    # src/daemon/metrics.hh): calls in flight by kind (BuildDerivation,
    # FetchNars, build_slot, ...), each BuildDerivation phase's wall time, and
    # NAR bytes in and out. Scheduler, lookup and RPC-count series are dropped.
    nixGrpcDaemonKeep = [
      "nix_grpc_inflight"
      "nix_grpc_phase_seconds_(bucket|sum|count)"
      "nix_grpc_nar_bytes_total"
    ];

    # smartctl_exporter series kept; `smartctl_device` and
    # `smartctl_version` are dropped (ADR-004).
    smartctlKeep = [
      "smartctl_device_smart_status"
      "smartctl_device_critical_warning"
      "smartctl_device_media_errors"
      "smartctl_device_percentage_used"
      "smartctl_device_available_spare"
      "smartctl_device_available_spare_threshold"
      "smartctl_device_num_err_log_entries"
      "smartctl_device_temperature"
    ];

    # What passes of a web app's spans. The apps mean to send no text that a
    # person wrote (the crate ironstar-telemetry of sciexp/ironstar), and this
    # holds where an app fails to: any other field, every event and the message
    # of a status are dropped, since an error's text can repeat what was sent.
    # An allowed field, or the span's name, that holds such a text still
    # passes. A statement that fails drops the spans with it.
    appSpans = {
      keep = [
        "aggregate_type"
        "app.answer.stream"
        "app.command"
        "app.command.kind"
        "app.events.written"
        "app.outcome"
        "app.query"
        "app.refused.by"
        "app.requests.open"
        "app.way"
        "busy_ns"
        "command_type"
        "error.type"
        "event_count"
        "http.request.method"
        "http.response.status_code"
        "http.route"
        "idle_ns"
        "request_id"
        "rows"
        "succeeded"
      ];
      processors = {
        "filter/app-span-events" = {
          error_mode = "propagate";
          traces.spanevent = [ "true" ];
        };
        "transform/app-span-fields" = {
          error_mode = "propagate";
          trace_statements = [
            "keep_keys(span.attributes, ${builtins.toJSON config.flake.lib.otelCollectorSchema.appSpans.keep})"
            "set(span.status.message, \"\")"
          ];
        };
      };
    };

    # Darwin node_exporter series kept besides smartctlKeep, which the
    # probe's textfile writes under the same names (ADR-004:93, :95-96),
    # the probe's memory series, which the darwin memory scraper lacks, and
    # its oldest busy nix-daemon worker's age (flake.lib.nixDaemonWorkers).
    darwinNodeExporterKeep = [
      "launchd_job_state"
      "launchd_job_last_exit_code"
      "launchd_job_runs_total"
      "node_textfile_mtime_seconds"
      "node_textfile_scrape_error"
      "vanixiets_memory_pressure_level"
      "vanixiets_swapouts_total"
      "vanixiets_compressor_bytes"
      "vanixiets_swap_used_bytes"
      "nix_daemon_busy_worker_age_seconds"
      "vanixiets_activation_timestamp_seconds"
      config.flake.lib.fleetConvergence.waitingSeries
    ];

    # ADR-004:121's launchd allow-list, by label, as glob patterns; each
    # darwin host's probe reads the labels on it that its evaluated
    # launchd.daemons defines. org.nixos.otel-envelope is listed so a
    # stopped or unloaded envelope is visible through the store (design D9).
    launchdLabels = [
      "org.nixos.nix-daemon"
      "org.nixos.nix-grpc-daemon"
      "org.nixos.harmonia-gc"
      "org.nixos.nix-cleanup-gcroots"
      "org.nixos.sops-install-secrets"
      "org.nixos.dnscrypt-proxy"
      "org.nixos.otelcol"
      "org.nixos.otelcol-process"
      "org.nixos.otel-envelope"
      "org.nixos.otel-agent-session"
      "org.nixos.otel-agent-session-envelope"
      "org.nixos.prometheus-node-exporter"
      "org.nixos.omnigent-host-*"
      "org.nixos.commit-title-record"
    ];

    # The allow-listed labels whose evaluated KeepAlive is true (ADR-004:123),
    # which LaunchdJobNotRunning expects running; the darwin fragment asserts
    # this list against its host's evaluated launchd.daemons. A job whose
    # KeepAlive is a condition set, as omnigent-host-<owner>'s
    # { SuccessfulExit = false; }, may exit 0 and stay down legitimately, so
    # it is outside the list (design D9).
    launchdKeptAlive = [
      "org.nixos.dnscrypt-proxy"
      "org.nixos.nix-daemon"
      "org.nixos.nix-grpc-daemon"
      "org.nixos.otelcol"
      "org.nixos.otelcol-process"
      "org.nixos.prometheus-node-exporter"
    ];

    # process.memory.usage is stored only for processes holding at least
    # minBytes.<platform>; each point is one process, so an executable is
    # stored when any one of its processes reaches the floor (ADR-003 item 16).
    # ADR-004's per-host bounds on distinct names have no collector stage
    # at contrib 0.155.0; otel-envelope regulates them (`budget` below).
    # The scraper reports RSS on both
    # platforms (process_scraper.go:321-326), and on darwin RSS counts each
    # process's mapped share of the dyld shared cache and frameworks, so
    # ordinary daemons hold 65-300 MiB; darwin's floor is the smallest of
    # 128, 192, 256, 384 and 512 MiB that kept stibnite's hourly distinct
    # names at or below 20 from 2026-11-06T05:17Z to 21:14Z (A77).
    process.minBytes = {
      linux = 67108864;
      darwin = 402653184;
    };

    # The darwin executables kept whatever their size, so that a leak in a
    # service the fleet runs shows as a trend: per launchd label glob (dots
    # literal, as launchdLabels), the name the scraper reports, the kernel's
    # p_comm, which follows symlinks and names an interpreter, not a script
    # (gopsutil@v4.26.5:process/process_darwin.go:65-87; `ps -o comm=` on
    # stibnite on 2026-11-06). The darwin fragment asserts that the globs
    # cover the host's long-running org.nixos.* daemons and that omnigent's
    # name is its package's interpreter. `nix` and `python3.x` also name the
    # operator's own processes; each is one series because the store's series
    # key is the name, and same-named points stored in the same millisecond
    # become one row (design D3).
    process.darwinFleetExecutables = {
      "org.nixos.dnscrypt-proxy" = "dnscrypt-proxy";
      "org.nixos.linux-builder" = "vzvm";
      "org.nixos.nix-daemon" = "nix";
      "org.nixos.nix-grpc-daemon" = "nix-grpc-daemon";
      "org.nixos.omnigent-host-*" = "python3.14";
      "org.nixos.otel-agent-session" = "otelcol-contrib";
      "org.nixos.otelcol" = "otelcol-contrib";
      "org.nixos.otelcol-process" = "otelcol-contrib";
      "org.nixos.prometheus-node-exporter" = "node_exporter";
    };

    # magnetite's `fleet` export rate, measured: 2,228 metric points a minute
    # into `otlp_http/fleet` on magnetite's 127.0.0.1:8888, the 237-minute
    # average of otelcol_exporter_sent_metric_points (528,244) after the
    # collector's restart at 2026-11-23 03:27:47Z, with at least one Mac
    # asleep; a fresh 4-minute sample gave 2,221. At 128 bytes per OTLP
    # number point with its resource and attribute overhead that is 285,184
    # B/min (darwin-agent-session-telemetry design D35). 128 B is kept: the
    # only byte measurement, October's (logs/s1-evidence/8.5-queue-rate.log),
    # gave about 112 B a point. Re-read the rate when a host is added. It is
    # every host's points together; the agents' assertions, that each
    # agent's otlp_http/ingress holds 24 h of it, apply it to one host,
    # which overstates that host's own rate. Those assertions and
    # checks.x86_64-linux.otel-collector-config read it.
    fleetBytesPerMinute = 285184;

    # Unmeasured estimates of one agent-telemetry host's agent output
    # (agent-session-telemetry design D10), replaced by the measurement of
    # its task 5.4. Metrics: 8 concurrent sessions x about 35 series each x
    # 128 bytes per point, one delta export a minute = 35,840. Events: 8
    # sessions x about 1.0 MB per session-hour (about 575 allow-listed events
    # x 0.6 KB plus about 0.5 MB of prompts, responses and tool details) / 60
    # = about 133,000. The agent role's queue assertion and
    # checks.x86_64-linux.otel-collector-config read them.
    agentMetricsBytesPerMinute = 35840;
    agentEventBytesPerMinute = 133000;
    # Agent spans after the host's span allow-list (design D13, D15): 8
    # sessions x about 1.8 MB per session-hour of omp (about 230 spans x 0.6
    # KB of fixed columns, the newest prompt, the assistant output and tool
    # arguments, 0.75 MB, plus about 1.05 MB of tool results, each cut to 64
    # KiB, measured from 1,185 session-hours of omp transcripts) / 60 =
    # 240,000. Claude Code's spans come to about 0.45 MB per session-hour
    # (about 415 spans), so omp bounds the rate.
    agentSpanBytesPerMinute = 240000;

    # observability-notify@ instances pass the unit allow-list, so that
    # SystemdUnitFailed reports a failed post, but are bounded by the host's
    # notified units, not by budget.units (ADR-004 as amended under charter
    # v23).
    systemdUnitsNotifierPattern = "observability-notify@*.service";

    # ADR-004's budget: otel-envelope's hourly clauses B1, B2, B3 and B5
    # judge the store against it on the ingress host, and the agent role
    # asserts `units` against each host's allow-listed services, so the two
    # cannot disagree on the cap.
    budget = {
      activeSeries = 8000;
      # The `agent` database's series (ADR-004's agent-harness row); B1 and
      # B2 judge it beside fleet, with labelValues per label.
      agentActiveSeries = 2000;
      labelValues = 200;
      # Per host: names stored in at least processStandingMinutes minutes of
      # one hour, and names stored at all in 24 h. The programs a build runs
      # count toward the second alone.
      processNames = 30;
      processStandingMinutes = 30;
      processNamesDaily = 200;
      units = 40;
      launchdLabels = 30;
      devloopRows = 250000;
    };

    # Store databases and their retention, one otlp_http exporter each
    # (design D8). magnetite's services.greptimedb.databases reads this map,
    # and the ingress role asserts the store creates exactly these names.
    databases = {
      fleet = "30d";
      devloop = "365d";
      agent = "30d";
      # Web apps, apart from the fleet's tables, so that no alert rule and no
      # budget of the fleet reads what an untried build sends.
      app = "30d";
    };

    # The devloop allow-list (design D3; ADR-004 as amended by charter v22):
    # the only declaration of the dev-loop tables' columns, in stored order,
    # their types, primary keys and time indexes. devloop-collection.nix
    # renders from it the table statements, the ingest pipelines and the
    # nixbot queries' output columns; S4's agents read it too. Every column
    # but the time index is nullable.
    devloop.tables =
      let
        column = name: type: {
          inherit name type;
          nullable = true;
        };
        timeIndex = name: {
          inherit name;
          type = "timestamp";
          nullable = false;
        };
      in
      {
        ci_attribute = {
          columns = [
            (column "build_id" "int64")
            (column "attr" "string")
            (column "system" "string")
            (column "status" "string")
            (column "cached" "boolean")
            (column "abandoned" "boolean")
            (column "drv_path" "string")
            (column "outputs_out" "string")
            (column "started_at" "timestamp")
            (timeIndex "finished_at")
            (column "eval_wall_ms" "int64")
            (column "eval_alloc_bytes" "int64")
            (column "commit_sha" "string")
            (column "branch" "string")
            (column "pr_number" "int64")
            (column "project" "string")
            # Whether nixbot's log is long enough to show a build rather than
            # a fetch from the cache, a heuristic. Null, so never judged, on a
            # row without the lengths it compares and on one stored before
            # the column existed that no replay has filled.
            (column "built" "boolean")
          ];
          primaryKey = [
            "build_id"
            "attr"
          ];
          timeIndex = "finished_at";
        };
        ci_build = {
          columns = [
            (column "build_id" "int64")
            (column "created_at" "timestamp")
            (column "started_at" "timestamp")
            (timeIndex "finished_at")
            (column "eval_duration_ms" "int64")
            (column "status" "string")
            (column "pr_number" "int64")
            (column "branch" "string")
            # The repository, owner/name; null on a row stored before the
            # column existed that no classification has named yet.
            (column "project" "string")
            # The build's commit, and the pull request whose merge push took
            # the build over (nixbot clears pr_number then); the delivery
            # view's lanes read them instead of ci_attribute. Null on a row
            # stored before the columns existed that no classification has
            # filled.
            (column "commit_sha" "string")
            (column "merged_pr_number" "int64")
          ];
          primaryKey = [ "build_id" ];
          timeIndex = "finished_at";
        };
        # What happened to a repository's default branch: `moved` when nixbot
        # heard of a push to it, and `judged` when the build that stands for
        # the pushed commit finished, which may be an older build of the same
        # files. A build run again adds a second `judged` row. `pushed_at`
        # orders the pushes; `ts` is when the row's event happened. `failing`
        # names the first few failed checks. A `stepped` row is the result of
        # one effect, `step`, that nixbot ran for the pushed commit. For a
        # failed check of texts `texts` is `findings` or `not-judged`,
        # `findings` their number and `brought_by` the commit that brought
        # them; all three are null when it left no report.
        main_event = {
          columns = [
            (column "project" "string")
            (column "kind" "string")
            (column "commit_sha" "string")
            (column "step" "string")
            (column "subject" "string")
            (column "actor" "string")
            (column "pushed_at" "timestamp")
            (column "status" "string")
            (column "build_number" "int64")
            (column "checks" "int64")
            (column "failed" "int64")
            (column "failing" "string")
            (column "texts" "string")
            (column "findings" "int64")
            (column "brought_by" "string")
            (timeIndex "ts")
          ];
          primaryKey = [
            "project"
            "kind"
            "commit_sha"
            "step"
          ];
          timeIndex = "ts";
        };
        # The end of each run that nixbot started by a repository's own
        # schedule, under the names the repository gave the schedule and the
        # step. Such a run belongs to no push and no build; `ts` is its end.
        scheduled_run = {
          columns = [
            (column "project" "string")
            (column "schedule" "string")
            (column "step" "string")
            (column "status" "string")
            (timeIndex "ts")
          ];
          primaryKey = [
            "project"
            "schedule"
            "step"
          ];
          timeIndex = "ts";
        };
        batch_event = {
          columns = [
            (column "batch" "int64")
            (column "msg" "string")
            (column "build" "int64")
            (column "sha" "string")
            (column "failed_check" "string")
            (column "members" "int64")
            (column "landed" "int64")
            (column "ejected" "int64")
            (column "builds" "int64")
            (column "flaky" "boolean")
            (timeIndex "ts")
          ];
          primaryKey = [
            "batch"
            "msg"
          ];
          timeIndex = "ts";
        };
        # One row per gitea-mq queue record: `enqueued PR` with the head
        # commit, `pr batched` and `pr dequeued` with the exit reason
        # (modules/nixos/gitea-mq-queue-records.patch). A pull request
        # enqueued twice keeps two rows of one key, told apart by ts.
        mq_event = {
          columns = [
            (column "pr" "int64")
            (column "msg" "string")
            (column "position" "int64")
            (column "head" "string")
            (column "batch" "int64")
            (column "reason" "string")
            (timeIndex "ts")
          ];
          primaryKey = [
            "pr"
            "msg"
          ];
          timeIndex = "ts";
        };
        # One row per alert-instance transition, from the file
        # fleet-alert.service appends to on the evaluating host. instance is
        # the instance's labels as sorted k=v pairs; fired_at is set on a
        # resolution, the time the instance started firing.
        alert_event = {
          columns = [
            (column "rule" "string")
            (column "instance" "string")
            (column "host" "string")
            (column "severity" "string")
            (column "state" "string")
            (column "fired_at" "timestamp")
            (column "audience" "string")
            (column "told_person_at" "timestamp")
            (timeIndex "ts")
          ];
          primaryKey = [
            "rule"
            "instance"
          ];
          timeIndex = "ts";
        };
        # One row per deploy record line. host stays the only primary key
        # column, as the store cannot change an existing table's key, and
        # deploy-record-append gives every line of a host a later ts, at
        # millisecond precision, than the line before, so no two rows
        # collapse. kind tells the lines apart; a line written before it
        # existed is an activation.
        deploy_record = {
          columns = [
            (column "host" "string")
            ((column "kind" "string") // { default = "activation"; })
            (column "closure" "string")
            (column "previous_closure" "string")
            (column "generation" "string")
            (column "commit" "string")
            (column "hold" "string")
            (column "release" "string")
            (column "by" "string")
            (column "session" "string")
            (column "until" "timestamp")
            (column "converged" "string")
            (column "rejected" "string")
            (column "reason" "string")
            (column "waiting" "string")
            (column "activated" "boolean")
            (timeIndex "ts")
          ];
          primaryKey = [ "host" ];
          timeIndex = "ts";
        };
        # One row per ended request for a deploy of a machine, from the fleet
        # deployer's record, as deploy-request-record.service copies it. The
        # record's reason, command, requester and session stay on the
        # deployer's host. commit and closure are null for a request that
        # ended before they were known; ts is when it began.
        deploy_request = {
          columns = [
            (column "id" "string")
            (column "host" "string")
            (column "commit" "string")
            (column "closure" "string")
            (column "outcome" "string")
            (column "finished_at" "timestamp")
            (timeIndex "ts")
          ];
          primaryKey = [ "id" ];
          timeIndex = "ts";
        };
        # One row per release: a commit on the branch `deploy` signed with a
        # steering key, from the line release-record.service appends on
        # magnetite. commit is the main commit it releases, position its place
        # on the branch counted from the first release, which orders releases,
        # and ts its commit time, which the signer's machine set.
        release = {
          columns = [
            (column "release" "string")
            (column "commit" "string")
            (column "position" "int64")
            (timeIndex "ts")
          ];
          primaryKey = [ "release" ];
          timeIndex = "ts";
        };
        # The head of `deploy` whenever it or main has moved, and otherwise
        # about every 15 min, as release-record.service reads it, by
        # magnetite's clock, with the number of merges to main beyond the
        # newest release and the oldest one's commit time.
        deploy_head = {
          columns = [
            (column "head" "string")
            (column "unreleased" "int64")
            (column "unreleased_since" "timestamp")
            (timeIndex "ts")
          ];
          primaryKey = [ "head" ];
          timeIndex = "ts";
        };
        # Which public commit each push to main became, from the lines that
        # export-record.service appends on magnetite. project is the published
        # directory's name. source_commit is main after the push, the same as
        # batch_event's sha. public_commit is the commit of the public
        # repository that contains the push, the same as deploy_record's
        # commit. changed is whether the push touched the directory, and ts the
        # end of the step that published it.
        export = {
          columns = [
            (column "project" "string")
            (column "source_commit" "string")
            (column "public_commit" "string")
            (column "changed" "boolean")
            (timeIndex "ts")
          ];
          primaryKey = [
            "project"
            "source_commit"
          ];
          timeIndex = "ts";
        };
        # The next four tables are made of the ones here by fleet-records
        # (pkgs/by-name/fleet-records). A null says that a thing is not known,
        # never no or yes. `rewritten`: a row is written again with the same key
        # and time when it changes, so the table's exporter sends one request
        # at a time, and the last row written is the one that stays.
        #
        # One row per episode of an alert. ended_at is null while it is open,
        # and again after one that ended returns within 30 minutes.
        episode = {
          columns = [
            (column "episode" "string")
            (column "watcher" "string")
            (column "rule" "string")
            (column "rule_version" "string")
            (column "host" "string")
            (column "subject" "string")
            (column "severity" "string")
            (column "since" "timestamp")
            (column "last_seen" "timestamp")
            (column "told_at" "timestamp")
            (column "audience" "string")
            (column "told_person_at" "timestamp")
            (column "ended_at" "timestamp")
            (column "ended_why" "string")
            (timeIndex "fired_at")
          ];
          primaryKey = [
            "episode"
          ];
          timeIndex = "fired_at";
          rewritten = true;
        };
        # One row per attempt to bring a host to a system, whichever way.
        deploy = {
          columns = [
            (column "deploy" "string")
            (column "host" "string")
            (column "way" "string")
            (column "request" "string")
            (column "commit" "string")
            (column "release" "string")
            (column "closure_before" "string")
            (column "closure" "string")
            (column "changed" "string")
            (column "activated_at" "timestamp")
            (column "ended_at" "timestamp")
            (column "ended" "string")
            (timeIndex "began")
          ];
          primaryKey = [
            "deploy"
          ];
          timeIndex = "began";
          rewritten = true;
        };
        # One row per change of an alert rule; rule_version is its hash without
        # its texts.
        rule_change = {
          columns = [
            (column "rule" "string")
            (column "rule_version" "string")
            (column "change" "string")
            (column "link" "string")
            (timeIndex "changed_at")
          ];
          primaryKey = [
            "rule"
            "rule_version"
          ];
          timeIndex = "changed_at";
          rewritten = true;
        };
        # One row per source and hour: the time for which fleet-records read
        # that source, and what was missing.
        look = {
          columns = [
            (column "source" "string")
            (column "subject" "string")
            (column "covers_from" "timestamp")
            (column "covers_to" "timestamp")
            (column "ended" "string")
            (column "missing" "string")
            (timeIndex "ran_at")
          ];
          primaryKey = [
            "source"
            "subject"
          ];
          timeIndex = "ran_at";
          rewritten = true;
        };
        # main's head at the forge, for each repository the merge queue
        # serves, from the queue's `main read` journal lines
        # (modules/nixos/gitea-mq-main-read.patch), so without nixbot;
        # `skip_ci` when its message asks nixbot not to build it.
        main_head = {
          columns = [
            (column "project" "string")
            (column "commit_sha" "string")
            (column "skip_ci" "boolean")
            (timeIndex "ts")
          ];
          primaryKey = [
            "project"
            "commit_sha"
          ];
          timeIndex = "ts";
        };
        # One row per nixbot evaluation, from its `evaluation finished`
        # journal line (modules/nixos/nixbot-evaluation-record.patch). A
        # build evaluated twice keeps two rows, told apart by ts.
        eval_run = {
          columns = [
            (column "build_id" "int64")
            (column "evaluator" "string")
            (column "evaluator_version" "string")
            (column "workers" "int64")
            (column "max_memory_mib" "int64")
            (column "memory_max_bytes" "int64")
            (column "memory_peak_bytes" "int64")
            (column "oom_kill" "int64")
            (column "wall_ms" "int64")
            (column "user_ms" "int64")
            (column "system_ms" "int64")
            (column "budget_kills" "int64")
            (column "worker_kills" "int64")
            (column "exit_status" "int64")
            (timeIndex "ts")
          ];
          primaryKey = [ "build_id" ];
          timeIndex = "ts";
        };
        # One row per runtime test per weekly run on pyrite, from the line
        # enormous-tests.service appends to /var/log/runtime-test-result.jsonl
        # (declare-test-size-classes design D11): the class and limit the
        # revision declares, the outcome (passed, failed, timed_out, present
        # when the output was already built and nothing ran, or not_run when
        # the host had too little memory), the driver's script time and the
        # whole build's, in milliseconds; what the host had just before a
        # build and what the test needed of it, in MiB, and why a test was
        # not run.
        runtime_test_result = {
          columns = [
            (column "host" "string")
            (column "test" "string")
            (column "revision" "string")
            (column "drv_path" "string")
            (column "class" "string")
            (column "limit_s" "int64")
            (column "outcome" "string")
            (column "script_ms" "int64")
            (column "build_ms" "int64")
            (column "available_mib" "int64")
            (column "zfs_cache_mib" "int64")
            (column "needed_mib" "int64")
            (column "reason" "string")
            (timeIndex "finished_at")
          ];
          primaryKey = [
            "host"
            "test"
          ];
          timeIndex = "finished_at";
        };
        # One row per non-merge commit on main of the followed repository,
        # from the line that commit-title-record on stibnite appends: how
        # idiomatic a model finds the commit's subject, from 0 to 3, the median
        # of three answers. The subject itself is not stored. ts is the
        # committer date, project the member the commit changes, or root,
        # model the model that answered, and rule_version a hash of the
        # question, so a commit scored with another question has a second row.
        # landed is false for a commit that is not on main; no program writes
        # such a row yet. received_at is the store's clock when it wrote the
        # row, which CommitTitleRecordSilent reads.
        commit_title = {
          columns = [
            (column "project" "string")
            (column "commit" "string")
            (column "score" "double")
            (column "model" "string")
            (column "rule_version" "string")
            (column "landed" "boolean")
            ((column "received_at" "timestamp") // { writeTime = true; })
            (timeIndex "ts")
          ];
          primaryKey = [
            "project"
            "commit"
            "rule_version"
          ];
          timeIndex = "ts";
        };
        # One row per login sshd accepts on a collecting NixOS host, from
        # the `Accepted ` line of sshd.service's journal, parsed on the host
        # by journald/sshd-login (flake.lib.sshLoginRecord). host is the
        # collector's host.name stamp. Every field the line names is in the
        # primary key, so a write of another login at the same time adds a
        # row and never replaces a stored login's account or fingerprint.
        # method is "unparsed" for a line the parser could not take apart.
        # Tern's attaches on a session host are rows here too, by
        # journald/tern-attach, with method "tern" or "tern-unparsed".
        # received_at is the store's clock when it wrote the row, whatever
        # the record carries.
        login_event = {
          columns = [
            ((column "host" "string") // { source.resource = "host.name"; })
            (column "account" "string")
            (column "method" "string")
            (column "key_type" "string")
            (column "fingerprint" "string")
            (column "source_address" "string")
            (column "source_port" "int64")
            (column "pid" "int64")
            (column "detail" "string")
            (column "boot_id" "string")
            ((column "received_at" "timestamp") // { writeTime = true; })
            (timeIndex "ts")
          ];
          primaryKey = [
            "host"
            "account"
            "method"
            "key_type"
            "fingerprint"
            "source_address"
            "source_port"
            "pid"
          ];
          timeIndex = "ts";
        };
      };

    # The agent-session allow-list (agent-session-telemetry design D3, D5):
    # the only declaration of what Claude Code and omp sessions may send from
    # an agent-telemetry host's loopback receiver, and of the columns of
    # agent.session_event. The agent role renders from it the collector's
    # service, name and key filters; flake.lib.agentSessionStore renders the
    # table's DDL and ingest pipeline; checks.x86_64-linux.otel-collector-config
    # compares the collector's key lists with it. Anything not listed is
    # dropped on the host, and again by the store's pipeline.
    agentSession =
      let
        # The resource keys both pipelines keep; `user.name` is the person
        # the emitter stamps (design D4), `vanixiets.harness_host` the
        # harness host a worker home stamps (darwin-agent-session-telemetry
        # design D15). The collector then stamps host.name.
        resourceKeys = [
          "service.name"
          "service.version"
          "host.arch"
          "os.type"
          "user.name"
          "vanixiets.harness_host"
        ];
        column = name: type: key: {
          inherit name type;
          nullable = true;
          source.log = key;
        };
        resource = name: key: {
          inherit name;
          type = "string";
          nullable = true;
          source.resource = key;
        };
        text = name: (column name "string" name) // { fulltext = true; };
      in
      {
        # Claude Code's events (claude-code-docs monitoring-usage.md:792-1470).
        # Every event keeps the correlation keys and its own keys below, each a
        # column's source; the record body is replaced by "". Dropped by not
        # being listed: api_request_body and api_response_body (raw bodies),
        # the hook, plugin, MCP-connection, auth and settings events, every
        # key a future release adds, `prompt_text` (a copy of `prompt`) and
        # `cost_usd` (a float; `cost_usd_micros` carries it).
        events = {
          services = [ "claude-code" ];
          inherit resourceKeys;
          correlationKeys = [
            "event.name"
            "event.sequence"
            "session.id"
            "prompt.id"
            "message.uuid"
            "request_id"
            "agent_id"
            "parent_agent_id"
          ];
          keys = {
            user_prompt = [
              "prompt"
              "prompt_length"
              "command_name"
              "command_source"
            ];
            assistant_response = [
              "response"
              "response_length"
              "model"
              "query_source"
            ];
            # tool_parameters and tool_input are the call's input (commands,
            # paths, arguments, about 4 K characters at most); Claude puts no
            # tool output on this event (its `tool_result_size_bytes` only):
            # the output is the trace span's tool.output (spans below).
            tool_result = [
              "tool_name"
              "tool_use_id"
              "success"
              "duration_ms"
              "error_type"
              "error"
              "decision_type"
              "decision_source"
              "tool_input_size_bytes"
              "tool_result_size_bytes"
              "tool_parameters"
              "tool_input"
            ];
            tool_decision = [
              "tool_name"
              "tool_use_id"
              "decision"
              "source"
              "tool_parameters"
            ];
            api_request = [
              "model"
              "cost_usd_micros"
              "duration_ms"
              "input_tokens"
              "output_tokens"
              "cache_read_tokens"
              "cache_creation_tokens"
              "query_source"
              "speed"
              "effort"
            ];
            api_error = [
              "model"
              "error"
              "status_code"
              "duration_ms"
              "attempt"
              "query_source"
              "speed"
              "effort"
            ];
            api_refusal = [
              "model"
              "query_source"
              "attempt"
              "speed"
              "effort"
            ];
            api_retries_exhausted = [
              "model"
              "error"
              "status_code"
              "speed"
            ];
            compaction = [
              "success"
              "duration_ms"
              "error"
            ];
            subagent_completed = [
              "model"
              "duration_ms"
            ];
            skill_activated = [ ];
          };
        };

        # Claude Code's eight metrics and omp's two (ADR-004:85), each point
        # keeping only these keys, so no session, prompt or account
        # identifier labels a series. `user.name` stays on the resource,
        # which the ingress promotes for `agent` only.
        metrics = {
          services = [
            "claude-code"
            "oh-my-pi"
          ];
          inherit resourceKeys;
          promotedResourceAttributes = [ "user.name" ];
          names = [
            "claude_code.session.count"
            "claude_code.lines_of_code.count"
            "claude_code.pull_request.count"
            "claude_code.commit.count"
            "claude_code.cost.usage"
            "claude_code.token.usage"
            "claude_code.code_edit_tool.decision"
            "claude_code.active_time.total"
            "omp.agent.tool.calls"
            "omp.agent.errors"
          ];
          pointKeys = [
            "model"
            "type"
            "query_source"
            "speed"
            "effort"
            "agent.name"
            "skill.name"
            "plugin.name"
            "marketplace.name"
            "mcp_server.name"
            "mcp_tool.name"
            "tool_name"
            "decision"
            "source"
            "language"
            "start_type"
            "gen_ai.operation.name"
            "gen_ai.provider.name"
            "gen_ai.request.model"
            "gen_ai.response.service_tier"
            "gen_ai.response.finish_reason"
            "gen_ai.tool.name"
            "omp.tool.status"
            "omp.gen_ai.agent.name"
            "error.type"
          ];
        };

        # Claude Code's and omp's spans (design D13, D15): the services, span
        # keys and resource keys traces/agent-session keeps, each span key
        # with the store type of its agent.agent_span column.
        # `last_user_message` is not sent by omp: on a step-0 chat span of a
        # top-level, non-oneshot run with native tools, the host copies it
        # from the newest user message of `gen_ai.input.messages`
        # (promptSource), which it then drops with every other unlisted key,
        # since that attribute holds the whole history on every request.
        # Tool output is kept (design D15): omp's `gen_ai.tool.call.result`
        # as sent, and Claude's, which exists only as the `tool.output` span
        # event (toolOutput), copied onto its span under the same key before
        # every span event is dropped. Claude's span keys follow
        # monitoring-usage.md's span tables; `success` is a boolean there.
        spans = {
          services = [
            "claude-code"
            "oh-my-pi"
          ];
          resourceKeys = [
            "service.name"
            "service.version"
            "user.name"
            "vanixiets.harness_host"
          ];
          promptSource = "gen_ai.input.messages";
          toolOutput = {
            event = "tool.output";
            # Read and Write's `content`, Edit's `diff`, Bash, MCP and web
            # tools' `output`: one per event; a later one wins.
            attributes = [
              "diff"
              "content"
              "output"
            ];
            key = "gen_ai.tool.call.result";
          };
          keys = {
            "gen_ai.operation.name" = "string";
            "gen_ai.provider.name" = "string";
            "gen_ai.request.model" = "string";
            "gen_ai.response.model" = "string";
            "gen_ai.conversation.id" = "string";
            "gen_ai.agent.name" = "string";
            "gen_ai.tool.name" = "string";
            "gen_ai.tool.call.id" = "string";
            "gen_ai.tool.call.arguments" = "string";
            "gen_ai.tool.call.result" = "string";
            "gen_ai.usage.input_tokens" = "int64";
            "gen_ai.usage.output_tokens" = "int64";
            "gen_ai.usage.cache_read.input_tokens" = "int64";
            "gen_ai.usage.cache_creation.input_tokens" = "int64";
            "omp.gen_ai.tool.status" = "string";
            # omp's oneshot requests (compaction, handoff, startup
            # summaries): which one a span is (darwin-agent-session-telemetry
            # design D8).
            "omp.gen_ai.oneshot.kind" = "string";
            "error.type" = "string";
            "gen_ai.output.messages" = "string";
            last_user_message = "string";
            # Claude Code's spans.
            "session.id" = "string";
            user_prompt = "string";
            tool_name = "string";
            tool_use_id = "string";
            full_command = "string";
            file_path = "string";
            duration_ms = "int64";
            success = "boolean";
            error = "string";
            input_tokens = "int64";
            output_tokens = "int64";
            cache_read_tokens = "int64";
            cache_creation_tokens = "int64";
          };
          # Claude's commands land in `full_command`, both harnesses' tool
          # arguments in `gen_ai.tool.call.arguments`.
          fulltext = [
            "last_user_message"
            "gen_ai.output.messages"
            "gen_ai.tool.call.result"
            "user_prompt"
            "full_command"
            "gen_ai.tool.call.arguments"
          ];
          # omp's `gen_ai.tool.call.result` is JSON.stringify of the whole
          # tool result: `content` (what the model saw), then `details`, a
          # re-render cache for its TUI the model never sees (bash's shell
          # trace with a base64 copy of the parsed command and the expanded
          # argv, env and stdout; edit's whole-file snapshots; eval's, MCP's
          # and the browser's image and raw-value copies), then `isError`
          # and `useless` when true (omp 19.1.0
          # packages/coding-agent/src/tools/tool-result.ts:104-108,
          # packages/agent/src/telemetry.ts:1132-1138; design D15, A208).
          # On its spans only (Claude Code's plain text lands in the same
          # key), before the cut, `strip` drops everything from the
          # `details` key that follows `content` to the end but a final
          # `isError`, without parsing: an unescaped `],"details":` cannot
          # occur inside a JSON string, so the first one is the key. A
          # result still holding a `details` key after that (`detailsKey`:
          # a key follows `{` or `,`, which no string can hold before an
          # unescaped quote) becomes `withheld` whole, so a changed key
          # order cannot reopen the hole.
          toolResult = {
            service = "oh-my-pi";
            strip = ''\],"details":[\s\S]*?(,"isError":true)?(,"useless":true)?\}$'';
            detailsKey = ''[{,]\s*"details"\s*:'';
            withheld = "[tool result withheld: its details could not be stripped]";
          };
          table = "agent_span";
        };

        # Langfuse Cloud, the second destination of the agent spans
        # (agent-session-telemetry design D16), fed after every allow-list,
        # cut and mask above. Its OTLP contract: traces only, HTTP only, at
        # <endpoint>/v1/traces, with HTTP Basic auth (public key, secret key)
        # and the ingestion-version header, each request under 5 MB (Langfuse
        # docs faq/all/api-limits.mdx:17-19; integrations/native/
        # opentelemetry/index.mdx:28-58). Its exporter retries for
        # retryMinutes and then drops: a consumer holds its batch for the
        # whole retry, so while Langfuse is down the queue drains at
        # consumers x batchBytes per retryMinutes, which the agent role
        # asserts is at least drainMultiple x agentSpanBytesPerMinute, and
        # holds at least twice the arrivals of one retry window. A full
        # queue would refuse at otlp/local and so duplicate the store's
        # spans when the emitters retry.
        langfuse = {
          endpoint = "https://cloud.langfuse.com/api/public/otel";
          # Each request's deadline, set rather than left to the exporter's
          # default, so a hanging server holds a consumer for at most this
          # per try (review follow-up 5).
          timeout = "30s";
          ingestionVersion = "4";
          requestLimitBytes = 5000000;
          retryMinutes = 5;
          consumers = 10;
          batchBytes = 3 * 1024 * 1024;
          queueBytes = 32 * 1024 * 1024;
          drainMultiple = 10;
          # Claude Code's span that, after the allow-list, carries only a
          # duration: one billable unit per tool call and nothing to read.
          droppedSpans = [ "claude_code.tool.blocked_on_user" ];
          # omp's helper requests on a small model, noise in Langfuse and
          # still stored: the two startup requests, which summarise the
          # session's skills and MCP namespaces, and the caption and widget
          # spec it writes for a background job (darwin-agent-session-
          # telemetry design D8). Each is a leaf span, so dropping it
          # orphans nothing. Every other oneshot kind is sent.
          droppedOneshotKinds = [
            "skill_description"
            "mcp_namespace_hint"
            "job_caption"
            "job_widget"
          ];
          # Claude Code's bare token counts, under the names Langfuse reads.
          usageKeys = {
            input_tokens = "gen_ai.usage.input_tokens";
            output_tokens = "gen_ai.usage.output_tokens";
            cache_read_tokens = "gen_ai.usage.cache_read.input_tokens";
            cache_creation_tokens = "gen_ai.usage.cache_creation.input_tokens";
          };
        };

        # Credential shapes masked to `****` in every kept string of spans
        # (their status message too) and events, after the allow-lists and
        # the 64 KiB cut (design D15): RE2, one alternative each, from
        # gitleaks 8.30.1's rules for these issuers, loosened to the token's
        # prefix and alphabet. They catch token-shaped strings only, never
        # every secret: a password, an AWS secret access key or any
        # credential without a fixed prefix passes. The `sk-`, `sk_` and
        # `rk_` shapes take no word boundary: in a JSON-encoded value a key
        # at the start of a line follows the letter of `\n` or `\t`, and
        # after a colour code the `m` of `[32m`, so a boundary would leave
        # it. They are precise in the body instead, each at its issuer's
        # length: Anthropic's `sk-ant-<version>-` and 93 characters and
        # `AA` (gitleaks anthropic-api-key, anthropic-admin-api-key), so 95
        # or more after `sk-ant-`; OpenAI's project, service-account and
        # admin keys 58 or 74 characters, `T3BlbkFJ`, then 58 or 74
        # (gitleaks openai-api-key), so 124 or more, and its legacy key 48
        # alphanumerics; Langfuse's `sk-lf-` and a UUID (langfuse
        # packages/shared/src/server/auth/apiKeys.ts:81, `randomUUID()`);
        # Stripe's secret and restricted keys 24 or more alphanumerics
        # (gitleaks stripe-access-token allows 10 to 99). So
        # `task_test_configuration` (13 after `sk_test_`) and
        # `risk-admin-dashboard-components` are stored as written; a word
        # holding `sk-` and 48 alphanumerics, or `sk_test_` and 24, is
        # masked. A private key whose END line
        # is missing (cut at 64 KiB, say) is masked up to the next
        # unescaped double quote or the end of the value: in a JSON-encoded
        # value that is the end of the string holding it, so the JSON stays
        # whole. A length bound cannot cover a key: Go's RE2 refuses any
        # repeat above 1,000, nested ones multiplied, and an RSA key's body
        # is longer.
        # `private-key-body` takes a body without a whole BEGIN line, and
        # with it what looks the same, wrapped certificates and public keys;
        # README.md §Agent-session path says what still passes.
        credentialPatterns =
          let
            s = toString;
            b = "[A-Za-z0-9+/]";
            # n characters, at least one of class c: RE2 has no lookahead
            # to test a length and a class at once.
            within =
              n: c: rest:
              builtins.foldl' (acc: k: "(?:${c}${b}{${s k}}|${rest}${acc})") c (
                builtins.genList (i: i + 1) (n - 1)
              );
            colour = "(?:\\x1b|\\\\+(?:u001[bB]|x1[bB]|033|e))\\[[0-9;]*[mK]";
            decoration = "[ \\t>|+:\"'`,*#-]|[^\\x00-\\x7F]|\\\\+(?:[nrt\"'\\n]|u[0-9A-Fa-f]{4})|${colour}|[0-9]{1,7}(?:[ \\t>|:-]|[^\\x00-\\x7F]|\\\\+(?:t|u[0-9A-Fa-f]{4}))";
            # Two lines' join, `by` a newline or also a blank, real or
            # JSON-escaped any number of times, with what a listing, a diff
            # or a quotation puts around it.
            joined =
              by:
              "(?:${decoration})*${by}(?:${decoration}|[\\r\\n])*(?:[A-Za-z0-9_.~@/-]+(?::|[:-][0-9]{1,7}[:-]))?";
            break = joined "(?:[\\r\\n]|\\\\+[nr])";
            gap = joined "(?:[ \\t\\r\\n]|\\\\+[nrt])";
            # A line, never a lower-case path or hex digest.
            run = "${within 24 "[A-Z]" "[a-z0-9+/]"}${b}*";
            # A line of 64 or more that is no identifier: a random one of
            # 64 fails this once in 180.
            dense = "${
              within 16 "[G-Z]" "[A-Fa-z0-9+/]"
            }${within 12 "[A-Z]" "[a-z0-9+/]"}${within 36 "[0-9+]" "[A-Za-z/]"}${b}*";
            # The base64 that `openssh-key-v1` and the DER of PKCS#1,
            # PKCS#8, SEC 1 and encrypted PKCS#8 private keys start with.
            start = "(?:b3BlbnNzaC1rZXktdjE|(?:MII..[AQgw]IB(?:AAK[BC]|ADA)|MI[GH].AgEAM|MC.CAQAwBQYDK2V|M[HG].CAQEE|MI[GH].AgEBB|MII..[DTjz][AB].BgkqhkiG9w0BBQ|MI[GH].M..GCSqGSIb3DQEF)${b}{16})${b}*";
            header = "(?:PRIVATE(?: |${colour})+KEY(?: BLOCK)?|Private-Lines: *[0-9]+)";
            footer = "-{2,}END[ A-Z0-9_-]{0,100}";
          in
          {
            private-key = "-----BEGIN[ A-Z0-9_-]{0,100}PRIVATE KEY(?: BLOCK)?-----(?:[\\s\\S]*?-----END[ A-Z0-9_-]{0,100}PRIVATE KEY(?: BLOCK)?-----|(?:[^\"\\\\]|\\\\[^\"])*)";
            private-key-body = "(?:(?:${start}|${header}${gap}${run})(?:${gap}${run})*|(?:(?:${run}${break})+${dense}|${dense}${break}${run})(?:${break}${run})*)(?:={1,2}|(?:${gap}${b}{1,23}={0,2})?${gap}${footer})?";
            # Classical and, with PQ, post-quantum: 58 Bech32 characters
            # of either case (age 1.4.0 x25519.go, pq.go), or a cut key.
            age-secret-key = "(?i:AGE-SECRET-KEY-(?:PQ-)?1[QPZRY9X8GF2TVDW0S3JN54KHCE6MUA7L]{8,}|T-KEY-(?:PQ-)?1[QPZRY9X8GF2TVDW0S3JN54KHCE6MUA7L]{40,})";
            anthropic = "sk-ant-[A-Za-z0-9_-]{95,}";
            openai = "sk-(?:proj|svcacct|admin)-[A-Za-z0-9_-]{124,}|sk-[A-Za-z0-9]{48}";
            langfuse = "sk-lf-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}";
            github = "(?:ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{22,}";
            gitlab = "glpat-[A-Za-z0-9_-]{20,}";
            npm = "npm_[A-Za-z0-9]{36}";
            pypi = "pypi-AgEIcHlwaS5vcmc[A-Za-z0-9_-]{50,}";
            linear = "lin_api_[A-Za-z0-9]{40}";
            aws-access-key-id = "(?:A3T[A-Z0-9]|AKIA|ASIA|ABIA|ACCA)[A-Z2-7]{16}";
            gcp-api-key = "AIza[A-Za-z0-9_-]{35}";
            digitalocean = "do[opr]_v1_[a-f0-9]{64}";
            slack = "xox[abeoprs]-[A-Za-z0-9-]{10,}|xapp-[0-9]-[A-Za-z0-9-]{10,}|hooks\\.slack\\.com/(?:services|workflows|triggers)/[A-Za-z0-9/_+-]{20,}";
            stripe = "(?:sk|rk)_(?:test|live|prod)_[A-Za-z0-9]{24,}";
            jwt = "eyJ[A-Za-z0-9_-]{8,}\\.eyJ[A-Za-z0-9_-]{8,}\\.[A-Za-z0-9_-]*";
            bearer = "(?i:bearer)\\s+[A-Za-z0-9._~+/=-]{16,}";
          };

        # Encoded blobs, masked to `****` in the same strings after the
        # credential shapes (design D15): a run of 129 or more characters of
        # base64's standard alphabet (`+` and `/`), with its padding, or of
        # its URL-safe alphabet (`-` and `_`). Two alternatives rather than
        # one merged class, so a path or URL (slashes and hyphens) is broken
        # at every hyphen for the first and at every slash for the second
        # and passes. 129 spares a sha512 in hex (128) and everything shorter
        # (git and Nix hashes, UUIDs, sha256), and hides images, encrypted
        # reasoning and any other encoded copy; a shorter blob, or a run the
        # 64 KiB cut ends after fewer than 129 characters, passes. A path
        # segment or dotless identifier of 129 characters in one alphabet is
        # masked too.
        encodedBlobPattern = "[A-Za-z0-9+/]{129,}={0,2}|[A-Za-z0-9_-]{129,}";

        # agent.session_event: one row per admitted event, the time index the
        # record's own Timestamp; non-append, so an exporter's replay of a
        # batch the store already took collapses on the primary key (design
        # D5). No ttl of its own: agent's applies.
        tables.session_event = {
          columns = [
            {
              name = "ts";
              type = "timestamp";
              nullable = false;
              source.record = "Timestamp";
            }
            (resource "host_name" "host.name")
            (resource "user_name" "user.name")
            (resource "service_name" "service.name")
            (resource "service_version" "service.version")
            (resource "harness_host" "vanixiets.harness_host")
            (column "session_id" "string" "session.id")
            (column "prompt_id" "string" "prompt.id")
            (column "event_name" "string" "event.name")
            (column "event_sequence" "int64" "event.sequence")
            (column "message_uuid" "string" "message.uuid")
            (column "request_id" "string" "request_id")
            (column "agent_id" "string" "agent_id")
            (column "parent_agent_id" "string" "parent_agent_id")
            (column "model" "string" "model")
            (column "query_source" "string" "query_source")
            (text "prompt")
            (column "prompt_length" "int64" "prompt_length")
            (column "command_name" "string" "command_name")
            (column "command_source" "string" "command_source")
            (text "response")
            (column "response_length" "int64" "response_length")
            (column "tool_name" "string" "tool_name")
            (column "tool_use_id" "string" "tool_use_id")
            (column "success" "boolean" "success")
            (column "duration_ms" "int64" "duration_ms")
            (column "error_type" "string" "error_type")
            (column "error" "string" "error")
            (column "decision" "string" "decision")
            (column "decision_type" "string" "decision_type")
            (column "decision_source" "string" "decision_source")
            (column "source" "string" "source")
            (column "tool_input_size_bytes" "int64" "tool_input_size_bytes")
            (column "tool_result_size_bytes" "int64" "tool_result_size_bytes")
            (column "tool_parameters" "string" "tool_parameters")
            (column "tool_input" "string" "tool_input")
            (column "cost_usd_micros" "int64" "cost_usd_micros")
            (column "input_tokens" "int64" "input_tokens")
            (column "output_tokens" "int64" "output_tokens")
            (column "cache_read_tokens" "int64" "cache_read_tokens")
            (column "cache_creation_tokens" "int64" "cache_creation_tokens")
            (column "status_code" "int64" "status_code")
            (column "attempt" "int64" "attempt")
            (column "speed" "string" "speed")
            (column "effort" "string" "effort")
          ];
          primaryKey = [
            "host_name"
            "session_id"
            "event_sequence"
          ];
          timeIndex = "ts";
        };
      };
  };
}
