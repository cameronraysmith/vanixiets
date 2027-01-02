# The fleet alert rule table (ADR-009 Decision items 2, 5, 7, 14; design
# D10, D14, D16; tasks.md 4.1).
#
# One Nix source for the evaluator and for promtool. fleetAlertRules returns
# `rules`, the whole table, withdrawn rules included; `json`, the
# evaluator's rule list with `for` in seconds and without the withdrawn
# rules; and
# `yaml`, a Prometheus rules file of the `promql` rules, also without the
# withdrawn rules, written as JSON (which YAML accepts) and read only by
# checks.x86_64-linux.fleet-alert's promtool pass. The expressions are
# ADR-009's rule table as amended (ADR-009-alerting.md:102-119), measured
# on magnetite on 2026-10-18
# (logs/s3/series-labels.md): each carries its threshold, because an instant
# query returns every input series otherwise, and SystemdUnitFailed writes
# its literal dot as `[.]`, because GreptimeDB rejects `\.` in
# double-quoted and backtick strings, so no expression may contain a
# backslash. SystemdUnitFailed leaves out, on each collecting NixOS host,
# the notifiedUnits of that host's own row in `hosts`,
# flake.lib.observabilityHosts by default, so a failure its host reports
# itself is not reported twice, and the same unit failing on a host that
# does not report it is.
#
# StoreQueryFailing and RuleSignalMissing have no expression: transition.jq
# raises them, and they are listed so their `for` lives in this one table.
# Every rule's expected hosts and RuleSignalMissing's `alwaysOn` come from
# `hosts`, flake.lib.observabilityHosts by default (S4 design D9), among the
# hosts that collect, by each host's `platform`: HostMemoryPressure,
# HostOOMKill, ZfsPoolUnhealthy, ZfsPoolErrors, ZfsPoolCapacityWarn,
# ZfsPoolCapacityCritical, RestartChangesSystem, SystemdUnitRestartLoop and
# SystemdUnitFailed expect the NixOS hosts, whose selectors darwin never writes, and each of
# which has a ZFS pool (modules/nixos/zpool-probe.nix asserts it); the
# file-system rules, LocalExporterDown, WeeklyPipelineTest and
# NixDaemonWorkerStuck expect every collecting host (the darwin probe and
# modules/nixos/nix-daemon-probe.nix write its series); the NVMe rules expect the hosts with SMART
# devices; the three launchd rules expect the darwin hosts (S5 design D9),
# and HostProbeStale the hosts with a textfile writer, every collecting
# darwin host and each NixOS host whose row's `textfile` is set (F76);
# GarbageCollectionOverrun expects its launchd arm's selector
# on the darwin hosts and its systemd arm's on the NixOS hosts
# (bound-fleet-garbage-collection D7). LaunchdJobNotRunning expects running the kept-alive labels of
# every darwin row, the union of flake.lib.launchdKeptAlive over them,
# which selects nothing on a Mac that does not define a label (its probe
# writes only its own daemons'), and reports any other
# allow-listed label unloaded; its two arms select disjoint labels, because
# the probe writes all four states for every label, so a kept-alive label
# unloaded, running 0 and unloaded 1, is one instance, not two (tasks.md
# 8.3a). LaunchdJobFailed leaves out, on each collecting darwin host, the
# notifiedUnits of that host's own row, as org.nixos.<unit>, which post
# their own notices, so one failure is reported once and the same job
# failing on a host that does not notify it is reported; a kept-alive job's
# abnormal last exit stays
# launchd's last exit while the relaunched job runs, so its arm counts it
# only while the job's run count rose in the last 30 min, and the instance
# resolves once the job has run that long (CAM-92). `alwaysOn` lists the
# collecting hosts marked always-on, whose own silence it reports: one absent from
# system_memory_usage_bytes for 10 min while the store answers raises it
# with that host_name and no `for` (ADR-009 item 16, charter v20).
# OmnigraphNotServing and OmnigraphBackupStale expect the collecting hosts
# whose row notifies omnigraph-server and restic-backups-omnigraph.
#
# Every rule but StoreQueryFailing carries `database` (default "fleet") and
# `language` ("promql", the default, or "sql"); the evaluator sends a promql
# rule to the PromQL API with x-greptime-db-name and an sql rule as POST
# /v1/sql?db=<database> (stand-up-devloop-collection design D2).
# StoreQueryFailing has no database of its own: transition.jq raises one
# instance per failing database (review F7). RuleSignalMissing's `database`
# is the one the evaluator reads system_memory_usage_bytes from, the
# selector `reporting` comes from. PullRequestQueueWaitBurn (design D1),
# IetsEvaluationUnhealthy, CheckOutgrewItsClass, ChecksReadyToClassify,
# RuntimeTestCostDrift, EnormousTestStale, ConvergenceBehind,
# ConvergenceHeldOrWaiting, HandDeployUnfinished,
# ConvergenceWaitingForKey, ReleaseAwaited,
# DeployHeadUnverified, SshLoginWithUndeclaredKey,
# TernAttachWithUndeclaredKey, SshLoginRecordSilent, MergeQueueDeaf,
# CommitTitlesUnidiomatic and CommitTitleRecordSilent read
# devloop's ci_build, eval_run, ci_attribute, runtime_test_result,
# deploy_record, release, deploy_head, login_event, commit_title and
# main_event in SQL, which promtool
# cannot parse;
# vmTests.x86_64-linux.devloop-ingest's burnRule, ietsHealthRule,
# runtimeRules, convergenceRule and releaseRecord cases and
# vmTests.x86_64-linux.alert-rule-sql run them on the packaged GreptimeDB.
# IronstarSilent, IronstarFailing, IronstarStagingSilent and the three of the same
# kind for totum read app's http_server_request_duration_seconds_count, which
# exists from the first report of an app. They say so with `tableMayBeAbsent`: the evaluator then takes
# the store's "Table not found" for an answer without a row, where it would
# otherwise count the database as failed.
# A rule with `storedEvents` true is not frozen while its host reports no
# host memory; a rule without it, or with it false, is.
{ config, ... }:
let
  # SshLoginWithUndeclaredKey's SQL holds this where the declared login set's
  # VALUES rows go. The set is a derivation's output
  # (pkgs.login-envelope-fingerprints.rowsOf flake.lib.loginEnvelope), which
  # evaluation cannot read, so the rule renders the placeholder and
  # flake.lib.fleetAlertDeclaredLogins replaces it in the evaluator's
  # configuration at build time.
  declaredLoginsPlaceholder = "@declaredLogins@";
  # The same for TernAttachWithUndeclaredKey and flake.lib.tern.attachEnvelope.
  declaredAttachesPlaceholder = "@declaredAttaches@";
  # login_event's methods for Tern's attaches (flake.lib.ternAttachRecord),
  # which TernAttachWithUndeclaredKey judges and the sshd rules leave out. A
  # row with no method stays with the sshd rules.
  ternMethods = "('tern', 'tern-unparsed')";
  inherit (config.flake.lib.nixbotBuilds) attributeScan projectIn repositoriesOf;
  # The runs both size rules judge, one row per run with its seconds as `d`:
  # the successful builds of the checks in `attrs` in the 30 whole UTC days
  # before today. `built` leaves out the runs that fetched the output from the
  # cache, and rows without it.
  checkRuns =
    convergence: extra: attrs:
    attributeScan convergence {
      inherit attrs;
      columns =
        name: "${name} AS attr, CAST(finished_at - started_at AS BIGINT) / 1000000.0 AS d${extra}";
      where =
        project:
        "${project} AND status = 'succeeded' AND NOT cached AND built AND finished_at >= date_trunc('day', now()) - INTERVAL '30 days' AND finished_at < date_trunc('day', now())";
    };
in
{
  # The runs ChecksReadyToClassify judges, with their time, for
  # `just nix classify-ready`.
  flake.lib.unmeasuredCheckRuns =
    let
      sizes = config.flake.lib.checkSizes;
    in
    checkRuns config.flake.lib.fleetConvergence ", finished_at" (
      builtins.filter (name: !sizes.${name}.measured) (builtins.attrNames sizes)
    );

  flake.lib.fleetAlertRules =
    {
      lib,
      hosts ? config.flake.lib.observabilityHosts,
      # A parameter so checks.x86_64-linux.fleet-alert can render the rule
      # with a fixture bucket listed (track-r2-usage design D8).
      r2ExternalBuckets ? config.flake.lib.r2Usage.externalBuckets,
      # A parameter so alert-rule-sql can render CheckOutgrewItsClass and
      # ChecksReadyToClassify over fixture checks.
      checkSizes ? config.flake.lib.checkSizes,
      # A parameter so devloop-ingest's runtimeRules case can render
      # EnormousTestStale over fixture tests (declare-test-size-classes
      # design D11).
      enormousTests ? config.flake.lib.enormousTests,
      # Parameters so devloop-ingest's convergenceRule case can render
      # ConvergenceBehind over fixture hosts: `hosts`, `enrolled`,
      # `observeOnly` and `laptops` of flake.lib.fleetConvergence, and each
      # host's system.
      convergence ? config.flake.lib.fleetConvergence,
      machineSystems ? config.flake.lib.machineSystems,
      # Rules kept in `rules`, so their rendering and fixtures stay tested,
      # and left out of `json` and `yaml`, so no evaluator runs them:
      # LangfuseSendFailing while nothing is sent to Langfuse Cloud. A
      # parameter so checks.x86_64-linux.fleet-alert can render a rule
      # withdrawn, and the table with it re-enabled.
      withdrawn ? lib.optional (!config.flake.lib.sendToLangfuse) "LangfuseSendFailing",
      # Parameters so checks.x86_64-linux.fleet-alert can render
      # CheckOutgrewItsClass with another store flush interval or window.
      autoFlushInterval ? config.flake.lib.greptimedbAutoFlushInterval,
      sizeWindow ? {
        zone = "America/New_York";
        daily = true;
        start = "08:30";
        end = "08:35";
      },
      # SshLoginWithUndeclaredKey's declared set, as VALUES rows of host,
      # account, key type, fingerprint, forced command and source
      # restriction; a test passes rows of its own.
      declaredLogins ? declaredLoginsPlaceholder,
      # TernAttachWithUndeclaredKey's, in the same columns.
      declaredAttaches ? declaredAttachesPlaceholder,
      # The one account SshLoginWithUndeclaredKey does not judge, as
      # { host; account; }: Gitea's, whose keys Gitea writes from its own
      # database, not the repository. modules/nixos/fleet-alert.nix passes
      # the evaluator host's services.gitea.user where that host runs Gitea.
      giteaLogin ? null,
      # SshLoginWithUndeclaredKey judges only logins whose `ts`, the login's
      # own journal time, is at or after this UTC time
      # ("YYYY-MM-DDTHH:MM:SSZ"), or every login in its window when null.
      # Logins before it are recorded and not judged. It is a fixed start,
      # not a moving window, and is never raised to silence a post.
      loginJudgedFrom ? null,
      # The registered end dates (YYYY-MM-DD) SecretValueEndsSoon and
      # SecretValueEnded judge, by secret id. A parameter so tests can plant
      # dates.
      secretEnds ? config.flake.lib.secretEnds,
      # The steps ScheduledStepSilent waits for; with none there is no such
      # rule. A parameter so alert-rule-sql can list fixture steps.
      scheduledSteps ? config.flake.lib.scheduledSteps,
      # The repositories the merge queue serves. A parameter so alert-rule-sql
      # can judge two.
      queueRepositories ? config.flake.lib.queueDeliveryProbe.repositories,
      # The mesh-only web services; with none there is no rule about
      # strangers. A parameter so checks.x86_64-linux.web-reach-rules
      # can render the rules with a fixture service.
      meshWebServices ? config.flake.lib.meshWebServices,
    }:
    let
      # Unix time at which a date (YYYY-MM-DD) begins in UTC: Howard Hinnant's
      # days_from_civil, https://howardhinnant.github.io/date_algorithms.html
      dateEpoch =
        date:
        let
          part = map lib.toIntBase10 (lib.splitString "-" date);
          month = builtins.elemAt part 1;
          y = builtins.head part - (if month <= 2 then 1 else 0);
          m = if month > 2 then month - 3 else month + 9;
        in
        86400 * (365 * y + y / 4 - y / 100 + y / 400 + (153 * m + 2) / 5 + builtins.elemAt part 2 - 719469);
      # One constant series per dated secret, its value the date's Unix time.
      # Ids go unescaped into a PromQL string that label_replace also expands
      # `$` in. An expression the store refuses freezes the whole fleet
      # database, so with no date this is one that selects nothing.
      secretEndSeries =
        let
          ids = builtins.attrNames secretEnds;
          series =
            id:
            ''label_replace(label_replace(vector(${
              toString (dateEpoch secretEnds.${id})
            }), "secret", "${id}", "", ""), "ends", "${secretEnds.${id}}", "", "")'';
        in
        assert lib.assertMsg (lib.all (id: builtins.match "[A-Za-z0-9:#/._@+-]+" id != null) ids)
          "fleetAlertRules: the ids of secrets with an end date must match [A-Za-z0-9:#/._@+-]+, so the expression needs no escape; got ${builtins.toJSON ids}";
        if ids == [ ] then "(vector(0) > 0)" else "(${lib.concatMapStringsSep " or " series ids})";

      # A host is expected, or always-on, only once it collects (S4 design
      # D6, D9), and only for the selectors its platform writes (design D9):
      # darwin writes no available memory, paging, ZFS, OOM or systemd series.
      collecting = lib.filterAttrs (_: h: h.collect) hosts;
      onPlatform = p: builtins.attrNames (lib.filterAttrs (_: h: h.platform == p) collecting);
      agentHosts = builtins.attrNames collecting;
      nixosHosts = onPlatform "nixos";
      darwinHosts = onPlatform "darwin";
      smartHosts = builtins.attrNames (lib.filterAttrs (_: h: h.smartDevices != [ ]) collecting);
      # Every collecting darwin host's probe writes a textfile; a NixOS host
      # does where its row's `textfile` says so, which
      # modules/nixos/node-exporter-textfile.nix asserts against the host's
      # registered textfile writers (F76).
      textfileHosts = builtins.attrNames (
        lib.filterAttrs (_: h: h.platform == "darwin" || h.textfile) collecting
      );
      # The collecting hosts whose row notifies `unit`: a row lists only
      # units its host runs, which then post their own failure notices.
      notifying =
        unit: builtins.attrNames (lib.filterAttrs (_: h: lib.elem unit h.notifiedUnits) collecting);
      presence = expectedHosts: selector: { inherit selector expectedHosts; };
      r2Hosts = notifying r2.unit;
      # The series a PromQL rule reads that may rightly be stored for no host,
      # each with the reason. checks.x86_64-linux.fleet-alert holds every other
      # series of a rule to that rule's `presence`, so RuleSignalMissing reports
      # one that is renamed or no longer sent.
      mayBeAbsent = {
        vanixiets_zfs_dataset_used_bytes = "zpool-probe writes it only for a dataset with a quota of its own, and the host table does not say which hosts set one";
        vanixiets_zfs_dataset_quota_bytes = "as vanixiets_zfs_dataset_used_bytes";
        vanixiets_activation_timestamp_seconds = "without it LaunchdJobFailed also tells of the restarts an activation makes, and misses nothing";
        vanixiets_postgresql_collation_drift = "the host table does not say which hosts run PostgreSQL";
        vanixiets_postgresql_backup_last_success_timestamp_seconds = "the host table does not say which hosts back up PostgreSQL";
        vanixiets_omnigraph_graphs = "omnigraph-probe leaves it out while omnigraph-server does not answer, which vanixiets_omnigraph_ready reports as 0";
        otelcol_exporter_sent_spans_total = "the agent-session collector writes it from the first span it tries to send after its start, and a host may run no agent for days";
        otelcol_exporter_send_failed_spans_total = "the agent-session collector writes it from the first span that fails after its start";
        ${tagPushProbe.seriesName} =
          "tag-push-probe writes one sample for each tag of the last two days, and there is mostly none; its ${tagPushProbe.unreadSeriesName} is always written";
      };
      fsRatioOf =
        matchers:
        "sum by (host_name, mountpoint) (system_filesystem_usage_bytes{${
          lib.concatStringsSep ", " ([ ''state="used"'' ] ++ matchers)
        }}) / sum by (host_name, mountpoint) (system_filesystem_usage_bytes${
          lib.optionalString (matchers != [ ]) "{${lib.concatStringsSep ", " matchers}}"
        })";
      fsRatio = fsRatioOf [ ];
      # The Nix store's disk where a clean-up starts by itself
      # (flake.modules.nixos.nix-store-relief). NixStoreStillFull has it to
      # itself below FilesystemFull's 95 %, so one full disk is one message.
      storeDisk = {
        host = "magnetite";
        mountpoint = "/nix";
        dataset = "zroot/root/nix";
      };
      storeRatio = fsRatioOf [
        ''host_name="${storeDisk.host}"''
        ''mountpoint="${storeDisk.mountpoint}"''
      ];
      onStoreHost = series: "max by (host_name) (${series})";
      relief =
        name: matchers: ''vanixiets_nix_store_relief_${name}{host_name="${storeDisk.host}"${matchers}}'';
      # A series of the clean-up, or 0 where it has never sent one: GreptimeDB
      # refuses a join with a series it has never held.
      reliefOrZero =
        name: matchers: "(${onStoreHost (relief name matchers)} or ${onStoreHost storeRatio} * 0)";
      poolRatio = "max by (host_name, zpool) (vanixiets_zpool_capacity_ratio)";
      poolAdvice = "zfs list -o space on the host shows which datasets hold the pool, with their snapshots, reservations and children, and the panel \"ZFS pool usage\" of the dashboard \"Host health\" shows its history";
      # Each dot written [.], which needs no escape in a PromQL string.
      launchdRegex =
        labels: lib.concatMapStringsSep "|" (builtins.replaceStrings [ "." ] [ "[.]" ]) labels;
      keptAlive = launchdRegex (
        lib.unique (
          lib.concatMap config.flake.lib.launchdKeptAlive (
            builtins.attrNames (lib.filterAttrs (_: h: h.platform == "darwin") hosts)
          )
        )
      );
      r2 = config.flake.lib.r2Usage;
      inherit (config.flake.lib) fleetRecords;
      # Billing-period projection (track-r2-usage design D4): the operations
      # so far times the period's length over the time elapsed, the elapsed
      # time at least a day, so the first hours of a period do not multiply
      # a handful of operations into a warning.
      r2Projection = "scalar(max(vanixiets_r2_billing_period_end_timestamp_seconds) - max(vanixiets_r2_billing_period_start_timestamp_seconds)) / scalar(clamp_min(time() - max(vanixiets_r2_billing_period_start_timestamp_seconds), 86400))";
      r2ClassProjected =
        class: limit:
        ''sum by (class) (vanixiets_r2_operations{class="${class}"}) * ${r2Projection} > ${toString limit}'';

      # declare-test-size-classes design D10: every gated check's declared
      # class, its limit and whether a run measured it, as the VALUES list
      # CheckOutgrewItsClass and ChecksReadyToClassify join on; the names
      # CheckOutgrewItsClass's scan filters on, and the unmeasured ones, as
      # ChecksReadyToClassify's. Names are quoted without escaping.
      checkLimits =
        let
          names = builtins.attrNames checkSizes;
          unmeasured = builtins.filter (n: !checkSizes.${n}.measured) names;
        in
        assert lib.assertMsg (lib.all (n: builtins.match "[A-Za-z0-9._+-]+" n != null) names)
          "fleetAlertRules: check names must match [A-Za-z0-9._+-]+, so the VALUES list needs no escape; got ${builtins.toJSON names}";
        {
          values = lib.concatMapStringsSep ", " (
            n:
            let
              e = checkSizes.${n};
            in
            "('${n}', '${e.class}', ${
              toString config.flake.lib.testSizeLimits.${e.class}
            }, ${lib.boolToString e.measured})"
          ) names;
          inherit names unmeasured;
        };
      sizeRuns = checkRuns convergence "";
      # The weekly list holds at most this many checks, one line each, and
      # then says how many more there are, so one post stays under ntfy's
      # 4,096-byte message limit, past which it arrives as an attachment.
      readyListCap = 25;
      # The size rules read only flushed rows when the store has flushed
      # every region since midnight UTC before their windows open.
      # Nix has no tz database, so each zone a size window may name carries
      # its largest offset from UTC in minutes, the offset under which the
      # window opens earliest in UTC (EDT in New York).
      zoneMaxOffset = {
        "America/New_York" = -240;
        UTC = 0;
      };
      flushFits =
        alert: window:
        let
          hm = map lib.toIntBase10 (lib.splitString ":" window.start);
          earliest = lib.mod (
            builtins.head hm * 60 + builtins.elemAt hm 1 - zoneMaxOffset.${window.zone} + 1440
          ) 1440;
          gap = earliest * 60;
          pad = n: lib.fixedWidthNumber 2 n;
        in
        assert lib.assertMsg (zoneMaxOffset ? ${window.zone})
          "fleetAlertRules: ${alert}'s window zone ${window.zone} has no largest UTC offset in zoneMaxOffset";
        lib.assertMsg (seconds autoFlushInterval < gap)
          "fleetAlertRules: ${alert}'s window opens at ${pad (earliest / 60)}:${pad (lib.mod earliest 60)}Z at the earliest, ${toString gap} s after midnight UTC, and the store's auto-flush interval ${autoFlushInterval} (${toString (seconds autoFlushInterval)} s) must be shorter, so the rows it reads are flushed";
      # The class a median falls in, by flake.lib.testSizeLimits.
      classOf =
        column:
        let
          l = config.flake.lib.testSizeLimits;
        in
        "CASE WHEN ${column} <= ${toString l.small} THEN 'small' WHEN ${column} <= ${toString l.medium} THEN 'medium' WHEN ${column} <= ${toString l.large} THEN 'large' WHEN ${column} <= ${toString l.enormous} THEN 'enormous' ELSE 'over enormous' END";

      # ConvergenceBehind's host table: one VALUES tuple per host of the
      # plan with its machine check, its holding time in seconds (4 h, or for
      # a laptop 24 h of reporting) and whether it converges, enrolled and not
      # observe-only. A host that
      # does not converge stays listed, so the holding times are rendered
      # and checked before any host is enrolled. The converging hosts, their
      # machine checks and laptops are also rendered as IN lists, `false`
      # when empty, because the store pushes no join key into a table scan.
      # Names are quoted without escaping.
      convergenceHosts =
        let
          inherit (convergence)
            hosts
            enrolled
            observeOnly
            laptops
            ;
          row =
            name:
            let
              system = machineSystems.${name};
              class = if lib.hasSuffix "-darwin" system then "darwin" else "nixos";
              laptop = lib.elem name laptops;
            in
            {
              inherit name laptop;
              attr = "checks.${system}.${class}-${name}";
              holding = if laptop then 86400 else 14400;
              converging = lib.elem name enrolled && !lib.elem name observeOnly;
            };
          rows = map row hosts;
          converging = lib.filter (r: r.converging) rows;
          inList =
            column: values:
            if values == [ ] then
              "false"
            else
              "${column} IN (${lib.concatMapStringsSep ", " (v: "'${v}'") values})";
        in
        assert lib.assertMsg (hosts != [ ] && lib.all (n: builtins.match "[a-z0-9-]+" n != null) hosts)
          "fleetAlertRules: the converging hosts' names must match [a-z0-9-]+, so the VALUES list needs no escape; got ${builtins.toJSON hosts}";
        {
          values = lib.concatMapStringsSep ", " (
            r:
            "('${r.name}', '${r.attr}', ${toString r.holding}, ${lib.boolToString r.laptop}, ${lib.boolToString r.converging})"
          ) rows;
          # The systems nixbot built for the converging hosts.
          outputs = attributeScan convergence {
            attrs = map (r: r.attr) converging;
            columns =
              name: "build_id, ${name} AS attr, commit_sha, outputs_out, to_unixtime(finished_at) AS built";
            where =
              project:
              lib.optionalString (lib.length (repositoriesOf convergence) > 1) "${project} AND "
              + "outputs_out IS NOT NULL AND finished_at >= now() - INTERVAL '30 days'";
          };
          laptops = inList "host_name" (map (r: r.name) (lib.filter (r: r.laptop) converging));
          hosts = inList "host" (map (r: r.name) converging);
        };
      # The holds `o` of a rule's `record` that are neither released nor
      # expired, as fleet-converge-gate counts them.
      activeHolds = ''FROM record AS o LEFT JOIN (SELECT DISTINCT host, "release" FROM record WHERE kind = 'release') AS r ON r.host = o.host AND r."release" = o."hold" WHERE o.kind = 'hold' AND o."until" > now() AND r.host IS NULL'';
      ourHosts =
        let
          names = builtins.attrNames machineSystems;
        in
        assert lib.assertMsg (lib.all (n: builtins.match "[a-z0-9-]+" n != null) names)
          "fleetAlertRules: host names must match [a-z0-9-]+, so no query or command needs an escape; got ${builtins.toJSON names}";
        lib.concatMapStringsSep ", " (n: "'${n}'") names;
      # The daily window of ConvergenceHeldOrWaiting and ReleaseAwaited.
      convergenceMorning = {
        zone = "America/New_York";
        daily = true;
        start = "09:00";
        end = "09:05";
      };
      # A stored time as a person reads it in a post.
      newYork =
        column:
        "to_char(arrow_cast(${column}, 'Timestamp(Microsecond, Some(\"UTC\"))') AT TIME ZONE 'America/New_York', '%b %-d, %-I:%M %p ET')";
      inherit (config.flake.lib) queueDeliveryProbe tagPushProbe webServices;
      nixbotBuildUrl = "https://nixbot.scientistexperience.net/repos/github/";
      # Each verdict on main (main_event in devloop-collection.nix), and its
      # place among its repository's: 1 is the newest push's last verdict.
      judgedMain = "SELECT CAST(project AS STRING) AS project, CAST(commit_sha AS STRING) AS commit_sha, subject, actor, pushed_at, status, build_number, checks, failed, failing, ts, row_number() OVER (PARTITION BY CAST(project AS STRING) ORDER BY pushed_at DESC, ts DESC) AS place FROM main_event WHERE kind = 'judged'";
      # The effects of a repository that check its texts on main, which
      # MainTextFindings reports and MainStepFailed therefore leaves out.
      isTextCheck = "(CAST(step AS STRING) LIKE 'check-texts-of-%' OR CAST(step AS STRING) LIKE '%.check-texts-of-%')";
      # The steps after main that fail, as `failing`, and those of them that
      # stay `quiet`. A step is judged by its result for the newest push it
      # ran for. A push it did not run for changes nothing, so a step that is
      # removed while it fails never ends. A step that began to fail while
      # main was red waits until main is green: MainRed has told of that push.
      failingSteps =
        {
          which,
          columns ? [ ],
        }:
        let
          also = prefix: lib.concatMapStrings (column: ", ${prefix}${column}") columns;
        in
        lib.concatStringsSep " " [
          "WITH judged AS (${judgedMain}), stepped AS ("
          "SELECT CAST(project AS STRING) AS project, CAST(step AS STRING) AS step, CAST(commit_sha AS STRING) AS commit_sha, subject, status, build_number, pushed_at, ts${also ""},"
          "row_number() OVER (PARTITION BY CAST(project AS STRING), CAST(step AS STRING) ORDER BY pushed_at DESC, ts DESC) AS place FROM main_event WHERE kind = 'stepped' AND ${which}),"
          "good AS (SELECT project, step, max(pushed_at) AS pushed_at FROM stepped WHERE status = 'succeeded' GROUP BY project, step),"
          "since AS (SELECT s.project, s.step, min(s.ts) AS at FROM stepped AS s LEFT JOIN good AS g ON g.project = s.project AND g.step = s.step"
          "WHERE s.status = 'failed' AND (g.pushed_at IS NULL OR s.pushed_at > g.pushed_at) GROUP BY s.project, s.step),"
          "failing AS (SELECT n.project, n.step, n.commit_sha, n.subject, n.build_number, coalesce(f.at, n.ts) AS at${also "n."}"
          "FROM stepped AS n LEFT JOIN since AS f ON f.project = n.project AND f.step = n.step WHERE n.place = 1 AND n.status = 'failed'),"
          "known AS (SELECT f.project, f.step, j.status, row_number() OVER (PARTITION BY f.project, f.step ORDER BY j.pushed_at DESC, j.ts DESC) AS place"
          "FROM failing AS f JOIN judged AS j ON j.project = f.project WHERE j.ts <= f.at),"
          "quiet AS (SELECT k.project, k.step FROM known AS k JOIN judged AS j ON j.project = k.project WHERE k.place = 1 AND k.status = 'failed' AND j.place = 1 AND j.status = 'failed')"
        ];
      # The repositories whose main the merge queue reads from the forge.
      mainRead = queueRepositories;
      mainReadings = "SELECT CAST(project AS STRING) AS project, CAST(commit_sha AS STRING) AS commit_sha, coalesce(skip_ci, false) AS skip_ci, ts FROM main_head WHERE ts >= now() - INTERVAL '7 days' AND project IN (${
        lib.concatMapStringsSep ", " (slug: "'${slug}'") mainRead
      })";
      repositoryUrl = lib.removeSuffix ".git" config.flake.lib.fleetConvergence.source.address;
      # Appended to HostMemoryPressure and HostOOMKill messages (ADR-009 item
      # 5); the evaluator substitutes the firing host for <host>.
      memoryAttribution = [
        {
          name = "top 3 executables by resident memory, which omits swapped-out pages";
          query = ''topk(3, process_memory_usage_bytes{host_name="<host>"})'';
          label = "process_executable_name";
        }
        {
          name = "ZFS ARC size";
          query = ''node_zfs_arc_size{host_name="<host>"}'';
          label = null;
        }
        {
          name = "swap used";
          query = ''sum(system_paging_usage_bytes{host_name="<host>", state="used"})'';
          label = null;
        }
      ];

      # A rule's per-host exclusion: `arm` rendered for each distinct list of
      # notified units among hostNames, the hosts whose agent installs the
      # notifier, and for every other host with no units, each given its
      # matcher on host_name. The arms' hosts are disjoint, so a failure is
      # one instance, and joined they stay one query of the store.
      perNotifier =
        hostNames: arm:
        let
          unitsOf = name: lib.unique (lib.naturalSort collecting.${name}.notifiedUnits);
          units = lib.concatMap unitsOf hostNames;
          anyOf = lib.concatStringsSep "|";
          groups = builtins.attrValues (builtins.groupBy (name: anyOf (unitsOf name)) hostNames);
        in
        assert lib.assertMsg (lib.all (unit: builtins.match "[A-Za-z0-9_-]+" unit != null) units)
          "fleetAlertRules: notified unit names must match [A-Za-z0-9_-]+, so the exclusion needs no escape; got ${builtins.toJSON units}";
        lib.concatStringsSep " or " (
          map (names: arm ''host_name=~"${anyOf names}"'' (unitsOf (builtins.head names))) groups
          ++ [ (arm ''host_name!~"${anyOf hostNames}"'' [ ]) ]
        );
      unitFailedExpr = perNotifier nixosHosts (
        host: units:
        ''systemd_unit_state{systemd_unit_active_state="failed", ${host}${
          lib.optionalString (
            units != [ ]
          ) '', systemd_unit_name!~"(${lib.concatStringsSep "|" units})[.]service"''
        }} == 1''
      );
      # The first arms judge a job by its last exit alone; the second, over
      # the kept-alive jobs, only while the job's launch count rose. An
      # activation restarts such jobs, some of which leave a bad exit, so for
      # 35 min after it a job that was launched once and runs is left out.
      # That is 5 min longer than a launch counts, so a restart up to 10 min
      # after the activation has no 5 min left in which to fire; a crash later
      # than that does, once the 35 min are over. The `or` gives a Mac that
      # has not reported an activation the time 0: GreptimeDB refuses to join
      # on a series no host has ever sent, and one refused query freezes
      # every rule on the database.
      jobFailedExpr =
        let
          labelsOf = map (unit: "org.nixos.${unit}");
          exits =
            matchersOf:
            perNotifier darwinHosts (
              host: units: "launchd_job_last_exit_code{${host}, ${matchersOf units}} != 0"
            );
          byExit = exits (
            units:
            ''launchd_label!~"${
              lib.concatStringsSep "|" (
                lib.optional (units != [ ]) (launchdRegex (labelsOf units)) ++ [ keptAlive ]
              )
            }"''
          );
          restartedOnce = ''launchd_job_state{launchd_state="running"} == 1 and on (host_name, launchd_label) (launchd_job_runs_total - min_over_time(launchd_job_runs_total[30m]) < 2) and on (host_name) (time() - (max by (host_name) (vanixiets_activation_timestamp_seconds) or max by (host_name) (launchd_job_state) * 0) < 2100)'';
          relaunched = exits (
            units:
            ''launchd_label=~"${keptAlive}"${
              lib.optionalString (units != [ ]) '', launchd_label!~"${launchdRegex (labelsOf units)}"''
            }''
          );
        in
        "${byExit} or ((${relaunched}) and on (host_name, launchd_label) increase(launchd_job_runs_total[30m]) > 0 unless on (host_name, launchd_label) (${restartedOnce}))";

      # A window opens on one ISO weekday, or on every day with `daily`.
      windowSpan =
        window:
        let
          minutes =
            time:
            let
              part = map lib.toIntBase10 (lib.splitString ":" time);
            in
            builtins.head part * 60 + builtins.elemAt part 1;
        in
        "${toString (minutes window.end - minutes window.start)}m";
      # What a web app reports of itself (the page of its name reads the same): a
      # row a minute for each total, also when nobody visits.
      appReports = "http_server_request_duration_seconds_count";
      appFrom =
        app: environment: "service_name = '${app}' AND deployment_environment_name = '${environment}'";
      # The host that runs both copies of each app.
      appHost = "magnetite";
      # A row once the newest report is older than `limit`. Without a report in
      # 30 days, the retention of the database, there is none.
      appSilent =
        app: environment: limit:
        "SELECT '${appHost}' AS host_name, concat('no report since ', ${newYork "max(greptime_timestamp)"}) AS value FROM ${appReports} WHERE ${appFrom app environment} AND greptime_timestamp >= now() - INTERVAL '30 days' HAVING max(greptime_timestamp) < now() - INTERVAL '${limit}'";
      # What each total grew by in the last `span`, counted as the page does:
      # against the report before, however old that is; from 0 for a total
      # without one; and from 0 after a start under the same id, which shows in
      # a total that fell or was missing in a report between.
      appGrown =
        app: environment: span:
        let
          series = "service_instance_id, service_version, http_request_method, http_route, http_response_status_code";
          own = "FROM ${appReports} WHERE ${appFrom app environment} AND greptime_timestamp";
        in
        lib.concatStringsSep " " [
          "(SELECT http_route, http_response_status_code AS status, CASE WHEN before IS NULL OR report - report_before > 1 OR fell = 1 THEN total ELSE total - before END AS requests"
          "FROM (SELECT *, max(CASE WHEN total < before THEN 1 ELSE 0 END) OVER (PARTITION BY service_instance_id, report) AS fell"
          "FROM (SELECT *, lag(total) OVER (PARTITION BY ${series} ORDER BY report) AS before, lag(report) OVER (PARTITION BY ${series} ORDER BY report) AS report_before"
          "FROM (SELECT *, dense_rank() OVER (PARTITION BY service_instance_id ORDER BY at) AS report"
          "FROM (SELECT ${series}, greptime_timestamp AS at, greptime_value AS total ${own} > now() - INTERVAL '${span}'"
          "UNION ALL SELECT ${series}, max(greptime_timestamp) AS at, last_value(greptime_value ORDER BY greptime_timestamp) AS total ${own} <= now() - INTERVAL '${span}' GROUP BY ${series}"
          ") AS stored) AS numbered) AS paired) AS started WHERE at > now() - INTERVAL '${span}') AS grown"
        ];
      # "12h" as an SQL interval holds it.
      sqlSpan = span: "${toString (seconds span / 3600)} hours";

      # `goesOn` gives a rule hysteresis: once `expr` has made an alert pending
      # or firing, it lasts until `goesOn` returns nothing. `fireNow` makes a
      # pending alert fire before its `for` is over, and `once` turns the daily
      # re-post off. fleet-alert/transition.jq applies these three. `say`,
      # a jq program over the answers of the queries in `facts`, writes the
      # alert's text.
      #
      # Every rule states two facts for whoever shows its alerts elsewhere.
      # `subjectPrivate`: its labels name a person, a login or a key.
      # `endsByClock`: the span it looks back over, or its window's length,
      # where its alert ends because that time has passed. It is null where an
      # end means that the condition is gone, in one arm of the expression at
      # least. The expression takes its span from this field.
      #
      # `tableMayBeAbsent`: the one table an SQL rule reads may not exist yet,
      # and then nothing is wrong. A table renamed later is passed over too.
      #
      # `audience` says who gets a rule's alerts: a person, by a post, or the
      # agents that work on the fleet, for whom an alert is only a row in
      # devloop.alert_event. Such an alert is posted to a person once it has
      # been open for `tellPersonAfter`, or as soon as `tellNow` returns a
      # result, a query with the labels, language and database of `expr`.
      rule =
        r:
        let
          audience = r.audience or "person";
        in
        assert lib.assertMsg (
          !(r ? window) || (r.window ? weekday) != (r.window.daily or false)
        ) "fleetAlertRules: ${r.alert}'s window must name one weekday or set daily, not both or neither";
        assert lib.assertMsg (builtins.isBool (r.subjectPrivate or null))
          "fleetAlertRules: ${r.alert} must say with subjectPrivate whether its labels name a person, a login or a key";
        assert lib.assertMsg
          (
            r ? endsByClock
            && (r.endsByClock == null || builtins.match "[1-9][0-9]*[smhd]" r.endsByClock != null)
          )
          "fleetAlertRules: ${r.alert} must say with endsByClock after what time its alert ends by itself, or null";
        assert lib.assertMsg (!(r ? window) || r.endsByClock == windowSpan r.window)
          "fleetAlertRules: ${r.alert} ends when its window closes, so its endsByClock must be that window's length";
        assert lib.assertMsg (builtins.elem audience [
          "agents"
          "person"
        ]) "fleetAlertRules: ${r.alert}'s audience must be agents or person";
        assert lib.assertMsg (audience == "agents" || !(r ? tellPersonAfter || r ? tellNow))
          "fleetAlertRules: ${r.alert} has the audience person, so it must not set tellPersonAfter or tellNow";
        assert lib.assertMsg (
          audience == "person" || r.severity != "critical"
        ) "fleetAlertRules: ${r.alert} is critical, so it must be for a person";
        assert lib.assertMsg (!(r.tableMayBeAbsent or false) || r.language or "promql" == "sql")
          "fleetAlertRules: ${r.alert} is not an SQL rule, so it must not set tableMayBeAbsent: a PromQL query of a missing series returns an empty result without it";
        # Outside its window a rule has no answer, so its episodes end there.
        assert lib.assertMsg
          (
            audience == "person"
            || (
              !(r ? window) && (r.tellPersonAfter or "24h") != null && seconds (r.tellPersonAfter or "24h") > 0
            )
          )
          "fleetAlertRules: ${r.alert} has the audience agents, so its tellPersonAfter must be a positive duration and it must not set a window";
        {
          inherit audience;
          presence = [ ];
          attribution = [ ];
        }
        // lib.optionalAttrs (audience == "agents") { tellPersonAfter = "24h"; }
        // lib.optionalAttrs (r.alert != "StoreQueryFailing") {
          database = "fleet";
          language = "promql";
        }
        // r;

      rules = map rule [
        {
          alert = "HostMemoryPressure";
          subjectPrivate = false;
          endsByClock = null;
          expr = ''((sum by (host_name) (system_linux_memory_available_bytes) + sum by (host_name) (node_zfs_arc_size - node_zfs_arc_c_min)) / (sum by (host_name) (system_memory_usage_bytes{state="used"}) + sum by (host_name) (system_linux_memory_available_bytes)) < 0.10) or (sum by (host_name) (system_paging_usage_bytes{state="used"}) / sum by (host_name) (system_paging_usage_bytes) > 0.85)'';
          for = "5m";
          severity = "warning";
          annotations.summary = "Available memory, counting the ZFS ARC above its minimum, is below 10 % of total, or swap use is above 85 %";
          presence = map (presence nixosHosts) [
            "system_linux_memory_available_bytes"
            "node_zfs_arc_size"
            "node_zfs_arc_c_min"
            "system_memory_usage_bytes"
            "system_paging_usage_bytes"
          ];
          attribution = memoryAttribution;
        }
        (
          let
            lookback = "10m";
          in
          {
            alert = "HostOOMKill";
            subjectPrivate = false;
            endsByClock = lookback;
            expr = "increase(node_vmstat_oom_kill[${lookback}]) > 0";
            for = "0s";
            severity = "critical";
            annotations.summary = "The kernel killed a process for memory in the last 10 min";
            presence = [ (presence nixosHosts "node_vmstat_oom_kill") ];
            attribution = memoryAttribution;
          }
        )
        {
          alert = "ZfsPoolUnhealthy";
          subjectPrivate = false;
          endsByClock = null;
          expr = ''node_zfs_zpool_state{state!="online"} == 1'';
          for = "1m";
          severity = "critical";
          annotations.summary = "A ZFS pool is not online";
          presence = [ (presence nixosHosts "node_zfs_zpool_state") ];
        }
        # zpool-probe writes each pool's data error count and the sum of its
        # vdevs' read, write and checksum error counters every minute from
        # `zpool status -j`. A pool can list a data error while its state
        # stays ONLINE and its device counters stay zero, which
        # ZfsPoolUnhealthy does not see. A warning: it needs a person to
        # read `zpool status -v` or run a scrub, not a page.
        {
          alert = "ZfsPoolErrors";
          subjectPrivate = false;
          endsByClock = null;
          expr = "max by (host_name, zpool) (vanixiets_zpool_data_errors) > 0 or max by (host_name, zpool) (vanixiets_zpool_device_errors) > 0";
          for = "10m";
          severity = "warning";
          annotations.summary = "A ZFS pool reports data errors, or read, write or checksum errors on its devices; the label zpool names the pool. Run zpool status -v <pool> on the host, which lists the files a data error affects. An entry with no file list is cleared by two clean scrubs (zpool scrub <pool>), and the panel \"Time since last ZFS scrub\" of the dashboard \"Host health\" shows when the last one ended";
          presence = map (presence nixosHosts) [
            "vanixiets_zpool_data_errors"
            "vanixiets_zpool_device_errors"
          ];
        }
        # zpool-probe (flake.modules.nixos.zpool-probe) writes each pool's
        # allocated bytes over its size every minute, the CAP of `zpool
        # list`. The file-system rules judge each ZFS mount against its own
        # size, which for a dataset without a quota is its use plus the
        # pool's free space, so they say little about the pool all datasets
        # share; these judge the pool.
        {
          alert = "ZfsPoolCapacityWarn";
          subjectPrivate = false;
          endsByClock = null;
          expr = poolRatio + " > 0.75";
          for = "30m";
          severity = "warning";
          annotations.summary = "A ZFS pool, named by the label zpool, is more than 75 % allocated; ${poolAdvice}";
          presence = [ (presence nixosHosts "vanixiets_zpool_capacity_ratio") ];
        }
        {
          alert = "ZfsPoolCapacityCritical";
          subjectPrivate = false;
          endsByClock = null;
          expr = poolRatio + " > 0.85";
          for = "10m";
          severity = "critical";
          annotations.summary = "A ZFS pool, named by the label zpool, is more than 85 % allocated, and every dataset without a reservation on it fails writes once it is full; ${poolAdvice}";
          presence = [ (presence nixosHosts "vanixiets_zpool_capacity_ratio") ];
        }
        # zpool-probe writes each dataset's USED and quota where the quota
        # is set locally. USED counts the dataset's children and snapshots,
        # as its quota does; statfs on its mount counts neither, so a
        # container engine's layers in child datasets, or snapshots, fill
        # the quota while FilesystemFillingWarn reads the mount as nearly
        # empty. No presence selector: the host table does not say which
        # hosts set a quota, and a host without one writes no sample.
        {
          alert = "ZfsDatasetQuotaFilling";
          subjectPrivate = false;
          endsByClock = null;
          expr = "max by (host_name, dataset) (vanixiets_zfs_dataset_used_bytes) / max by (host_name, dataset) (vanixiets_zfs_dataset_quota_bytes) > 0.85 unless on (host_name, dataset) vanixiets_zfs_dataset_quota_bytes{host_name=\"${storeDisk.host}\", dataset=\"${storeDisk.dataset}\"}";
          for = "15m";
          severity = "warning";
          annotations.summary = "The USED value of a ZFS dataset, named by the label dataset, is above 85 % of its quota. It includes child datasets and snapshots, which statfs on the mount does not count, so the file-system alerts fire later. zfs list -o space -r <dataset> on the host shows what holds it, and the panel \"ZFS dataset quota usage\" of the dashboard \"Host health\" shows its history";
        }
        {
          alert = "FilesystemFillingWarn";
          subjectPrivate = false;
          endsByClock = null;
          expr = ''${fsRatio} > 0.85 unless on (host_name, mountpoint) system_filesystem_usage_bytes{host_name="${storeDisk.host}", mountpoint="${storeDisk.mountpoint}"}'';
          for = "15m";
          severity = "warning";
          annotations.summary = "A file system is more than 85 % full";
          presence = [ (presence agentHosts "system_filesystem_usage_bytes") ];
        }
        {
          alert = "FilesystemFull";
          subjectPrivate = false;
          endsByClock = null;
          expr = fsRatio + " > 0.95";
          for = "5m";
          severity = "critical";
          annotations.summary = "A file system is more than 95 % full";
          presence = [ (presence agentHosts "system_filesystem_usage_bytes") ];
        }
        # Judged by the disk's own series, so that it works without the
        # clean-up's metrics: above 85 % once, and not back at 80 % within
        # 20 min. A clean-up that ended meanwhile and did not help fires it at
        # once. One that fails is tried again every ten minutes; that changes
        # the text, not the alert, which lasts until 80 % or less.
        {
          alert = "NixStoreStillFull";
          subjectPrivate = false;
          endsByClock = null;
          expr = "${storeRatio} > 0.85";
          goesOn = "${storeRatio} > 0.80";
          fireNow = "${reliefOrZero "last_end_timestamp_seconds" ""} * on (host_name) ${reliefOrZero "result" '', result=~"not-enough|failed"''}";
          facts = {
            free = relief "free_bytes" '', at="now"'';
            result = "${relief "result" ""} == 1";
            ended = relief "last_end_timestamp_seconds" "";
            held_until = relief "hold_until_timestamp_seconds" "";
            full_in = relief "full_in_seconds" "";
            written = ''node_textfile_mtime_seconds{host_name="${storeDisk.host}", file=~".*/nix-store-relief[.]prom"}'';
            disk_free = ''sum by (host_name) (system_filesystem_usage_bytes{host_name="${storeDisk.host}", mountpoint="${storeDisk.mountpoint}", state="free"})'';
          };
          say = builtins.readFile ./nix-store-full.jq;
          once = true;
          for = "20m";
          severity = "critical";
          annotations = {
            summary = "The Nix store's disk filled and is not back at 80 %. When it is full, every build on this server stops. Look with: sudo systemctl status nix-store-relief";
            resolved = "The Nix store's disk is back at 80 % or less";
          };
          presence = [ (presence [ storeDisk.host ] "system_filesystem_usage_bytes") ];
        }
        {
          alert = "NixStoreReliefOften";
          subjectPrivate = false;
          endsByClock = null;
          audience = "agents";
          expr = "vanixiets_nix_store_relief_helped_runs_last_day > 3";
          for = "0s";
          severity = "warning";
          annotations.summary = "Extra garbage collections had to free space on the Nix store's disk more than three times in a day. Each of them freed enough, so builds are not blocked, but the disk fills faster than the hourly garbage collection frees it: check what the builds leave behind, or enlarge the store's disk";
          presence = [ (presence [ storeDisk.host ] "vanixiets_nix_store_relief_helped_runs_last_day") ];
        }
        # smartctl_exporter declares these fields counters, and the store
        # names an OTLP Sum with `_total`.
        {
          alert = "NvmeCriticalWarning";
          subjectPrivate = false;
          endsByClock = null;
          expr = "smartctl_device_critical_warning_total != 0";
          for = "0s";
          severity = "critical";
          annotations.summary = "A laptop's NVMe controller reports a critical warning";
          presence = [ (presence smartHosts "smartctl_device_critical_warning_total") ];
        }
        {
          alert = "NvmeWearHigh";
          subjectPrivate = false;
          endsByClock = null;
          expr = "smartctl_device_percentage_used_total > 90";
          for = "1h";
          severity = "warning";
          annotations.summary = "A laptop's SSD has used more than 90 % of its rated endurance";
          presence = [ (presence smartHosts "smartctl_device_percentage_used_total") ];
        }
        {
          alert = "LaunchdJobNotRunning";
          subjectPrivate = false;
          endsByClock = null;
          expr = ''launchd_job_state{launchd_state="running", launchd_label=~"${keptAlive}"} == 0 or launchd_job_state{launchd_state="unloaded", launchd_label!~"${keptAlive}"} == 1'';
          for = "10m";
          severity = "warning";
          annotations.summary = "A kept-alive launchd job is not running, or an allow-listed job is not loaded";
          presence = [ (presence darwinHosts "launchd_job_state") ];
        }
        {
          alert = "LaunchdJobFailed";
          subjectPrivate = false;
          endsByClock = null;
          expr = jobFailedExpr;
          for = "5m";
          severity = "warning";
          annotations.summary = "A launchd job whose failures its host does not report itself did not exit cleanly";
          presence = map (presence darwinHosts) [
            "launchd_job_last_exit_code"
            "launchd_job_runs_total"
            "launchd_job_state"
          ];
        }
        (
          let
            lookback = "15m";
          in
          {
            alert = "LaunchdJobRestartLoop";
            subjectPrivate = false;
            endsByClock = lookback;
            expr = "increase(launchd_job_runs_total[${lookback}]) > 5";
            for = "0s";
            severity = "warning";
            annotations.summary = "A launchd job relaunched more than five times in 15 minutes";
            presence = [ (presence darwinHosts "launchd_job_runs_total") ];
          }
        )
        # bound-fleet-garbage-collection D7: harmonia-gc still running an
        # hour after it started, which a wait on gc.lock causes; its 2 h
        # bound then ends it and LaunchdJobFailed or SystemdUnitFailed reports
        # that. A oneshot unit is `activating` while it runs. A run on an
        # hourly timer, as magnetite's, that fires this has also caused the
        # next run to be skipped, since systemd does not start an active unit.
        {
          alert = "GarbageCollectionOverrun";
          subjectPrivate = false;
          endsByClock = null;
          expr = ''launchd_job_state{launchd_label="org.nixos.harmonia-gc", launchd_state="running"} == 1 or systemd_unit_state{systemd_unit_name="harmonia-gc.service", systemd_unit_active_state="activating"} == 1'';
          for = "60m";
          severity = "warning";
          annotations.summary = "harmonia-gc has been running for over an hour, likely waiting for the store lock; its 2 h bound will end it";
          presence = [
            (presence darwinHosts "launchd_job_state")
            (presence nixosHosts "systemd_unit_state")
          ];
        }
        # Every collecting host's probe writes the age of its oldest
        # nix-daemon worker with a builder or build hook, which Nix never
        # times out: a worker whose client stops reading its stderr blocks
        # for good. 4 h flags one within half a day and rarely a real local
        # build. The value is a duration, so no `for`.
        # Runbook: "Clearing a stuck nix-daemon worker" in
        # packages/docs/src/content/docs/development/operations/fleet-observability.md.
        {
          alert = "NixDaemonWorkerStuck";
          subjectPrivate = false;
          endsByClock = null;
          expr = "nix_daemon_busy_worker_age_seconds > 14400";
          for = "0s";
          severity = "warning";
          annotations.summary = "A nix-daemon worker has run a builder or build hook for over 4 h, likely behind a client that stopped reading; find the worker and its client and kill the stalled client first (runbook: \"Clearing a stuck nix-daemon worker\" in packages/docs/src/content/docs/development/operations/fleet-observability.md)";
          presence = [ (presence agentHosts "nix_daemon_busy_worker_age_seconds") ];
        }
        # The series is 0 while a hold or a running deploy explains the
        # difference. 20 min leave a hand deploy without a hold time to end.
        {
          alert = "RestartChangesSystem";
          subjectPrivate = false;
          endsByClock = null;
          expr = "vanixiets_restart_changes_system == 1";
          for = "20m";
          severity = "warning";
          annotations.summary = "This server runs one version of its system and would start another one after a restart. That has been so for over 20 minutes, and no deploy that is still running explains it. A restart or a power cut would change what it runs. Do not restart it before you know which version is right. If the one it runs is right, the next release puts this in order, or run `just host update-ask <server>` from your Mac";
          presence = [ (presence nixosHosts "vanixiets_restart_changes_system") ];
        }
        # F76: every host with a textfile writer, the darwin probe's and the
        # NixOS probes' named in vanixiets.nodeExporter.textfileWriters.
        {
          alert = "HostProbeStale";
          subjectPrivate = false;
          endsByClock = null;
          expr = "time() - node_textfile_mtime_seconds > 300 or node_textfile_scrape_error == 1";
          for = "10m";
          severity = "warning";
          annotations.summary = "A host's textfile probe has stopped writing its textfile, or node_exporter cannot read it";
          presence = map (presence textfileHosts) [
            "node_textfile_mtime_seconds"
            "node_textfile_scrape_error"
          ];
        }
        # F77: systemd's restart counter (NRestarts) holds its value while
        # the unit stays failed and resets when it is next started by hand,
        # so the second arm keeps a looping unit that systemd gave up on
        # firing until it is started again. On 2026-11-18 node_exporter
        # restarted from 22:05 to 22:15 and stayed failed until 22:38, and
        # the first arm alone sent RESOLVED at 22:28, when its 15 min window
        # emptied. Both arms keep only host_name and systemd_unit_name, so
        # the instance is the same while either holds.
        {
          alert = "SystemdUnitRestartLoop";
          subjectPrivate = false;
          endsByClock = null;
          expr = ''max by (host_name, systemd_unit_name) (increase(systemd_service_restarts_total[15m])) > 5 or on (host_name, systemd_unit_name) max by (host_name, systemd_unit_name) (systemd_unit_state{systemd_unit_active_state="failed"} == 1 and on (host_name, systemd_unit_name) systemd_service_restarts_total > 5)'';
          for = "0s";
          severity = "warning";
          annotations.summary = "A unit restarted more than 5 times in 15 min, or did so and is still failed";
          presence = map (presence nixosHosts) [
            "systemd_service_restarts_total"
            "systemd_unit_state"
          ];
        }
        {
          alert = "SystemdUnitFailed";
          subjectPrivate = false;
          endsByClock = null;
          expr = unitFailedExpr;
          for = "5m";
          severity = "warning";
          annotations.summary = "A unit whose failures this host's notifier does not report has failed";
          presence = [ (presence nixosHosts "systemd_unit_state") ];
        }
        {
          alert = "LocalExporterDown";
          subjectPrivate = false;
          endsByClock = null;
          expr = ''up{job=~"node|smartctl"} == 0'';
          for = "10m";
          severity = "warning";
          annotations.summary = "A loopback exporter the collector scrapes is down";
          presence = [ (presence agentHosts ''up{job="node"}'') ];
        }
        # F61: on 2026-11-19 every database on magnetite recorded glibc
        # collation version 2.42 under glibc 2.44, its text indexes stale, and
        # nothing noticed until pg_dump warned. The collector's
        # sqlquery/postgresql-collation receiver (flake.lib.postgresqlCollation,
        # Q68a) emits 1 for a database whose recorded datcollversion is not null
        # and IS DISTINCT FROM pg_database_collation_actual_version(oid),
        # PostgreSQL's own connection-time check, which skips a database
        # with no recorded version, since a null is never comparable
        # (template0 has none); a deploy that bumps glibc restarts
        # PostgreSQL on the new library, so the drift shows from the deploy
        # that causes it. A parked service's database is left out by the
        # receiver (vanixiets.postgresqlCollation.parkedDatabases). One
        # instance per database; the message names it as datname, with
        # both versions. No presence selector: the host table does not say
        # which hosts run PostgreSQL; a receiver that cannot query logs its
        # error in the collector's journal and writes no series.
        #
        # Runbook: on the host, for each named database <db>, as postgres:
        #   sudo -u postgres psql -d <db> -c 'REINDEX DATABASE "<db>"' \
        #     -c 'ALTER DATABASE "<db>" REFRESH COLLATION VERSION'
        # The refresh alone hides the drift without repairing the indexes,
        # so reindex first. The instance resolves 5 min after the receiver
        # reports 0.
        {
          alert = "PostgresqlCollationDrift";
          subjectPrivate = false;
          endsByClock = null;
          expr = "vanixiets_postgresql_collation_drift == 1";
          for = "10m";
          severity = "warning";
          annotations.summary = "A PostgreSQL database's recorded collation version differs from the system library's, so its text indexes may be stale; on the host run, as postgres, psql -d <datname> -c 'REINDEX DATABASE \"<datname>\"' -c 'ALTER DATABASE \"<datname>\" REFRESH COLLATION VERSION' (runbook in modules/nixos/fleet-alert/rules.nix)";
        }
        # back-up-postgresql-off-host design D11: restic-backups-postgresql
        # (flake.modules.nixos.postgresql-backup) records, for PostgreSQL and
        # for each service that writes its own copy, the time of the last run
        # that uploaded a complete copy of it and whose prune and check
        # succeeded, under the label `part`, and postgresql-backup-metric
        # publishes the times, with that of restic-backups-service-files under
        # `service-files`, to the textfile collector every minute, seeding
        # each with its first run's time, so a part that is never copied ages
        # too. So the alert names the part, and the others are current. 36 h is
        # one missed night plus margin for the 15 min randomized delay and a
        # slow run. A failed run is reported by its unit's notice; this rule
        # reports runs that do not happen. No presence selector: the host
        # table does not say which hosts back up PostgreSQL.
        #
        # Runbook: packages/docs/src/content/docs/development/operations/postgresql-backup.md.
        {
          alert = "PostgresqlBackupStale";
          subjectPrivate = false;
          endsByClock = null;
          expr = "time() - vanixiets_postgresql_backup_last_success_timestamp_seconds > 129600";
          for = "10m";
          severity = "warning";
          annotations.summary = "The last complete off-host backup of the part named below is over 36 h old. Parts of this host that have no such alert have a newer one. For part postgresql, check the journal and timer of restic-backups-postgresql; for part service-files, those of restic-backups-service-files; for any other part, first the journal of <part>-backup-check (runbook in packages/docs/src/content/docs/development/operations/postgresql-backup.md)";
        }
        # omnigraph-probe (flake.modules.nixos.omnigraph-probe) writes
        # omnigraph-server's readiness every minute: 0 while /readyz answers
        # not ready or nothing answers, and the count of blocked graphs while
        # it answers. Graphs open only at a server start, so a blocked graph
        # stays blocked until a restart. 5 min lets a start that serves
        # within it pass unreported; a failed start is also reported by
        # omnigraph-server's own failure notice. A probe that stops writing
        # is HostProbeStale's. The expression selects nothing where no
        # readiness series is stored, so the presence selector expects it on
        # the hosts whose row notifies omnigraph-server, the hosts serving
        # omnigraph.
        #
        # Runbook: packages/docs/src/content/docs/development/operations/omnigraph.md.
        {
          alert = "OmnigraphNotServing";
          subjectPrivate = false;
          endsByClock = null;
          expr = ''vanixiets_omnigraph_ready == 0 or vanixiets_omnigraph_graphs{state="blocked"} > 0'';
          for = "5m";
          severity = "warning";
          annotations.summary = "omnigraph-server has not been ready, or has served a blocked graph, for 5 min; check omnigraph-server's status and journal (runbook in packages/docs/src/content/docs/development/operations/omnigraph.md)";
          presence = [ (presence (notifying "omnigraph-server") "vanixiets_omnigraph_ready") ];
        }
        # restic-backups-omnigraph (flake.modules.nixos.omnigraph-backup)
        # records the time of each run whose backup, prune and check all
        # succeeded, and omnigraph-backup-metric publishes it every minute,
        # seeding it with its first run's time when no record exists, so a
        # host that never completes a backup ages too. 36 h is one missed
        # night plus margin, as PostgresqlBackupStale's. A failed run is
        # reported by its unit's notice; this rule reports runs that do not
        # happen. The presence selector expects the stamp on the hosts whose
        # row notifies restic-backups-omnigraph, which the backup module
        # requires of every host it backs up.
        #
        # Runbook: packages/docs/src/content/docs/development/operations/omnigraph.md.
        {
          alert = "OmnigraphBackupStale";
          subjectPrivate = false;
          endsByClock = null;
          expr = "time() - vanixiets_omnigraph_backup_last_success_timestamp_seconds > 129600";
          for = "10m";
          severity = "warning";
          annotations.summary = "No omnigraph backup has succeeded on this host for over 36 h; check restic-backups-omnigraph's journal and timer (runbook in packages/docs/src/content/docs/development/operations/omnigraph.md)";
          presence = [
            (presence (notifying "restic-backups-omnigraph") "vanixiets_omnigraph_backup_last_success_timestamp_seconds")
          ];
        }
        # track-r2-usage (F74, design D7): R2 keeps a multipart upload that is
        # never completed or aborted, and bills its parts as storage, until
        # a lifecycle rule aborts it; sciexp's aborts at 7 days. A day of
        # pending uploads in any bucket is a client that died mid-upload.
        # The poller writes the latest storage sample's uploadCount hourly.
        {
          alert = "R2MultipartUploadPending";
          subjectPrivate = false;
          endsByClock = null;
          expr = "vanixiets_r2_bucket_pending_uploads > 0";
          for = "24h";
          severity = "warning";
          annotations.summary = "An R2 bucket has held a pending multipart upload for over 24 h; list them with `aws s3api list-multipart-uploads` against the R2 endpoint and abort the stale ones, or add an abort rule to the bucket's lifecycle";
          presence = [ (presence r2Hosts "vanixiets_r2_bucket_pending_uploads") ];
        }
        # darwin-agent-session-telemetry design D9: Langfuse answers a quota
        # block with 403, which its exporter drops at once and the
        # agent-session envelope exempts, so a block would stop Langfuse
        # data for every host unseen. Per host, failed sends above sent ones
        # over a day; no presence selector (mayBeAbsent). The collector's own
        # page has both counters without the `_total` the store adds. Info: it
        # pages no one.
        (
          let
            lookback = "1d";
          in
          {
            alert = "LangfuseSendFailing";
            subjectPrivate = false;
            endsByClock = lookback;
            expr = ''sum by (host_name) (increase(otelcol_exporter_send_failed_spans_total{exporter="otlp_http/langfuse"}[${lookback}])) > sum by (host_name) (increase(otelcol_exporter_sent_spans_total{exporter="otlp_http/langfuse"}[${lookback}]))'';
            for = "1h";
            severity = "info";
            annotations.summary = "More agent spans failed to reach Langfuse Cloud than reached it over the last day: Langfuse may be refusing the fleet's spans (a quota block answers 403); the store still has them. Check the Langfuse project's usage";
          }
        )
        # track-r2-usage design D4: Class A and Class B projected past their
        # free tier by the end of the billing period, each a whole-million
        # step in the bill ($4.50 and $0.36) because Cloudflare rounds up,
        # and storage past flake.lib.r2Usage.storageBudgetGBMonth, holding
        # today's level for the period. One instance per class.
        {
          alert = "R2CostProjected";
          subjectPrivate = false;
          endsByClock = null;
          expr = "${r2ClassProjected "A" r2.freeTier.classA} or ${r2ClassProjected "B" r2.freeTier.classB} or label_replace(sum(vanixiets_r2_bucket_payload_bytes + vanixiets_r2_bucket_metadata_bytes), \"class\", \"storage\", \"\", \"\") > ${
            toString (r2.storageBudgetGBMonth * 1000000000)
          }";
          for = "1h";
          severity = "info";
          annotations.summary = "R2 usage is projected to exceed a cost threshold this billing period: class A or B operations past the free tier (${toString r2.freeTier.classA} and ${toString r2.freeTier.classB}; each further million costs \$${builtins.toJSON r2.pricing.classAPerMillion} or \$${builtins.toJSON r2.pricing.classBPerMillion}), or storage past the ${toString r2.storageBudgetGBMonth} GB-month budget; see the dashboard \"Object storage\"";
          presence = map (presence r2Hosts) [
            "vanixiets_r2_operations"
            "vanixiets_r2_billing_period_start_timestamp_seconds"
            "vanixiets_r2_billing_period_end_timestamp_seconds"
            "vanixiets_r2_bucket_payload_bytes"
            "vanixiets_r2_bucket_metadata_bytes"
          ];
        }
        # track-r2-usage design D7: a bucket's least-squares growth over the
        # last 7 days, as bytes a week, above 1 GB and above three times its
        # least-squares growth over the last 30 days. deriv() fits whatever
        # samples each window holds, so the rule is defined from the second
        # sample on and one odd sample moves it little; with under 7 days of
        # history both windows hold the same samples and compare equal, so
        # it stays silent rather than guessing, and it discriminates fully
        # from 30 days on. Payload only: metadata is under 0.1 % of it.
        (
          let
            lookback = "7d";
          in
          {
            alert = "R2BucketGrowthAnomalous";
            subjectPrivate = false;
            endsByClock = lookback;
            expr = "deriv(vanixiets_r2_bucket_payload_bytes[${lookback}]) * 604800 > 1000000000 and deriv(vanixiets_r2_bucket_payload_bytes[${lookback}]) > 3 * deriv(vanixiets_r2_bucket_payload_bytes[30d])";
            for = "2h";
            severity = "warning";
            annotations.summary = "An R2 bucket grew by more than 1 GB in the last week, over three times its 30-day rate; see the bucket's panels on the dashboard \"Object storage\"";
            presence = [ (presence r2Hosts "vanixiets_r2_bucket_payload_bytes") ];
          }
        )
        # F87: a bucket in the account that terranix does not declare
        # (flake.lib.r2Usage.declaredBuckets, read from
        # modules/terranix) and that is not listed as managed
        # elsewhere (flake.lib.r2Usage.externalBuckets), or a listed external
        # bucket that holds an object or a byte, whose entry says it is empty.
        # Storage series only: a deleted bucket's operations stay, labelled
        # gone, and are not read. A deleted bucket's storage series vanish
        # within storageFreshSeconds of its last sample plus one hourly poll,
        # so `for` is that plus an hour: a bucket first seen after its
        # deletion never fires (omicsberg, deleted 15:55Z 2026-11-20, last
        # sampled 16:00Z, first polled 16:28Z), and one deleted while firing
        # resolves within that time.
        {
          alert = "R2BucketUndeclared";
          subjectPrivate = false;
          endsByClock = null;
          expr =
            let
              names = r2.declaredBuckets ++ lib.attrNames r2ExternalBuckets;
              known =
                assert lib.assertMsg (lib.all (n: builtins.match "[a-z0-9][a-z0-9-]*" n != null) names)
                  "fleetAlertRules: R2 bucket names must match [a-z0-9][a-z0-9-]*, so the exclusion needs no escape; got ${builtins.toJSON names}";
                lib.concatStringsSep "|" names;
              external = lib.concatStringsSep "|" (lib.attrNames r2ExternalBuckets);
            in
            ''count by (bucket) (vanixiets_r2_bucket_payload_bytes{bucket!~"${known}"}) > 0 or count by (bucket) (vanixiets_r2_bucket_payload_bytes{bucket=~"${external}"} > 0 or vanixiets_r2_bucket_objects{bucket=~"${external}"} > 0) > 0'';
          for = "${toString ((r2.storageFreshSeconds + 7200) / 3600)}h";
          severity = "warning";
          annotations.summary = "The R2 account holds a bucket that modules/terranix does not declare, or a bucket listed in flake.lib.r2Usage.externalBuckets as empty now holds data; declare it in terranix (an import block, prevent_destroy), or record or correct its entry in externalBuckets";
          presence = map (presence r2Hosts) [
            "vanixiets_r2_bucket_payload_bytes"
            "vanixiets_r2_bucket_objects"
          ];
        }
        # track-r2-usage design D7: r2-usage-publish republishes the record
        # every minute, so HostProbeStale sees the file fresh; this rule
        # reads the poll's own time, which ages from the publisher's first
        # run when no poll has succeeded. Two hourly polls missed.
        {
          alert = "R2UsageStale";
          subjectPrivate = false;
          endsByClock = null;
          expr = "time() - vanixiets_r2_last_success_timestamp_seconds > 7200";
          for = "10m";
          severity = "warning";
          annotations.summary = "No R2 usage poll has succeeded for over 2 h; check r2-usage.service's journal on the host, and that its cloudflare-analytics token still has Account Analytics Read";
          presence = [ (presence r2Hosts "vanixiets_r2_last_success_timestamp_seconds") ];
        }
        # Twelve runs missed. A run fails while the store restarts, so one says
        # nothing.
        {
          alert = "FleetRecordsStale";
          subjectPrivate = false;
          endsByClock = null;
          expr = "time() - ${fleetRecords.seriesName} > 3600";
          for = "10m";
          severity = "warning";
          annotations.summary = "The pages that show alerts and deploys have not been brought up to date for over 1 h. The journal of fleet-records.service on the host names what could not be read; if it has no lines, look at fleet-records.timer";
          presence = [ (presence (notifying fleetRecords.unit) fleetRecords.seriesName) ];
        }
        # Holds past the end, so that no RESOLVED reads as a replacement when
        # the date comes; a later date in the registry resolves both.
        {
          alert = "SecretValueEndsSoon";
          subjectPrivate = false;
          endsByClock = null;
          expr = "ceil((${secretEndSeries} - time()) / 86400) <= 14";
          for = "0s";
          severity = "warning";
          annotations.summary = "This secret expires at its issuer on the date in the label ends; the alert's value is the number of days left. Issue a new secret before then and record its expiry date as `ends` in the secret's entry in flake.secretRotation, whose field `place` names where it is issued; `nix run .#secret-rotation-report` prints the steps once rotation is due. This alert resolves when magnetite is deployed with the later date";
        }
        {
          alert = "SecretValueEnded";
          subjectPrivate = false;
          endsByClock = null;
          expr = "floor((time() - ${secretEndSeries}) / 86400) >= 0";
          for = "0s";
          severity = "warning";
          annotations.summary = "This secret expired at its issuer on the date in the label ends, or expires today, so requests that authenticate with it are rejected; the alert's value is the number of days since that date. If the secret was already replaced, record the new expiry date as `ends` in its entry in flake.secretRotation; otherwise replace it now with the steps that `nix run .#secret-rotation-report` prints. This alert resolves when magnetite is deployed with the later date";
        }
        (
          let
            window = {
              zone = "America/New_York";
              weekday = 1;
              start = "09:00";
              end = "09:05";
            };
          in
          {
            alert = "WeeklyPipelineTest";
            subjectPrivate = false;
            endsByClock = windowSpan window;
            expr = "count(count by (host_name) (system_memory_usage_bytes))";
            for = "0s";
            severity = "info";
            annotations.summary = "Weekly test of the alert path: the value is the number of hosts reporting host memory";
            presence = [ (presence agentHosts "system_memory_usage_bytes") ];
            inherit window;
          }
        )
        (
          let
            lookback = "24h";
          in
          {
            alert = "PullRequestQueueWaitBurn";
            subjectPrivate = false;
            endsByClock = lookback;
            database = "devloop";
            language = "sql";
            expr = "SELECT CAST(sum(CASE WHEN c.started_at > c.created_at + INTERVAL '1 hour' THEN 1 ELSE 0 END) AS DOUBLE) / count(*) AS value FROM ci_build c JOIN (SELECT build_id, min(finished_at) AS first_finished FROM ci_build GROUP BY build_id) f ON c.build_id = f.build_id AND c.finished_at = f.first_finished WHERE c.pr_number IS NOT NULL AND c.started_at IS NOT NULL AND c.finished_at >= now() - INTERVAL '${sqlSpan lookback}' HAVING count(*) >= 10 AND sum(CASE WHEN c.started_at > c.created_at + INTERVAL '1 hour' THEN 1 ELSE 0 END) * 10 > count(*)";
            for = "1h";
            severity = "warning";
            annotations.summary = "More than one in ten of the at least 10 pull-request builds whose first attempt finished in the last 24 h waited over an hour to start; the value is that share";
          }
        )
        # CAM-111 6.1: the safety valve's detector. Each production nixbot
        # evaluation writes one `evaluation finished` record
        # (nixbot-evaluation-record.patch), which the collector's
        # journald/nixbot-eval receiver copies into devloop.eval_run
        # (modules/nixos/devloop-collection.nix), so the rule is SQL. One
        # instance per iets record of the last 12 h with a kill or a
        # non-zero exit_status, the asyncio returncode of the process nixbot
        # spawns, bwrap (Mic92/nixbot@171a8c77 nixbot/nixbot/nix_eval.py:
        # 94-101, 659-670, with the patch's `outcome.exit_status`):
        # - 0: a clean run, attribute errors included; nix-eval-jobs and iets
        #   report those per attribute and exit 0 unless one is fatal, which
        #   only a stack overflow is (numtide/iets@bd3dea00
        #   src/cli/jobs.rs:371, src/jobs/mod.rs:224). The record carries no
        #   attribute-error count, so such a run is a healthy record.
        # - 1: the evaluator failed: a worker iets lost (killed, crashed or
        #   exited), which aborts the whole run (src/jobs/collector.rs:
        #   215-239, 408-435; worker_kills stays 0, since iets does not print
        #   the message the patch counts), or an error iets reports, which
        #   the classic name always exits 1 for (src/log.rs:751-761); a
        #   flake whose root does not evaluate also exits 1.
        # - 128+n: the evaluator died of signal n inside bwrap, which exits
        #   bash-style (bubblewrap 0.13.1 bubblewrap.c:426-438): 137 for
        #   SIGKILL, the kernel's OOM kill included (nixbot's
        #   OOM_RETURN_CODES, nix_eval.py:46), and 134 for an iets panic,
        #   since its release profile aborts (Cargo.toml:73).
        # - -9: nixbot SIGKILLed bwrap's process group itself (nix_eval.py:
        #   551-558, 665-673): the evaluation's wall-clock timeout, also
        #   when the host evaluation lock's wrapper was still waiting, since
        #   the wrapper waits without a limit (modules/lib/nix-eval-lock.sh),
        #   or a cancellation.
        # A cancellation is not unhealthy, and the record cannot tell it
        # from a timeout: nixbot kills an evaluation whose build is
        # superseded or cancelled through its API, then settles the build
        # as `cancelled` (Mic92/nixbot@b0472661 nixbot/nixbot/build_run.py:
        # 422-447, 228-238), and settles a failed or timed-out evaluation's
        # build as `failed`. So the rule judges a record by the first
        # ci_build row of its build that finished at or after the record's
        # ts, and only when that row is not `cancelled`. Every other
        # non-zero status is unhealthy. nixbot reruns a cancelled build
        # under the same build_id (nixbot/nixbot/orchestrator.py:386), so
        # a build can have several rows; taking the first row after each
        # record pairs every evaluation with its own settlement, so a
        # cancelled rerun cannot hide an earlier crash and a later failure
        # cannot make a cancelled run fire. A record waits for its
        # settlement row, which nixbot writes right after the evaluation
        # ends and the collector reads every 60 s
        # (modules/nixos/devloop-collection.nix), so an evaluator death is
        # posted about two minutes later than its record: one collection
        # interval plus the minutely evaluation. A record whose build never
        # settles, because nixbot exited between writing the record and
        # settling the build, is not judged. A record falls out of the
        # window 12 h after its evaluation, which resolves its instance
        # whether or not the cause is fixed; a critical instance is
        # re-posted only after 24 h, so it posts once.
        #
        # Runbook, an escalation ladder (tasks.md 6.1; operator Q88,
        # 2026-11-21), from the build named by build_id:
        # 1. Rebuild the build in nixbot. If it passes, record it in
        #    verify.md as transient and stop.
        # 2. If the same commit fails again, classify it from the labels.
        #    Memory (worker_kills, oom_kill or budget_kills above 0) is a
        #    capacity problem: take design D9's ladder, tuning
        #    evalWorkerCount or evalMaxMemorySize first, not a revert.
        #    Evaluator (a crash exit, a derivation difference, or errors
        #    stock nix-eval-jobs does not produce on that commit): fix
        #    forward, most cheaply by pinning the iets input in flake.nix to
        #    its last good revision. To ask whether stock succeeds, on
        #    magnetite with the build's commit SHA, using that commit's own
        #    nixpkgs (so it stays right across bumps; 2 workers to keep the
        #    load low):
        #      for s in x86_64-linux aarch64-darwin; do
        #        sudo -u nixbot nix run --inputs-from \
        #          github:sciexp/vanixiets/SHA nixpkgs#nix-eval-jobs -- \
        #          --flake github:sciexp/vanixiets/SHA#checks.$s \
        #          --force-recurse --workers 2 --max-memory-size 3072 \
        #          > /tmp/stock-SHA-$s.jsonl; echo "$s exit $?"
        #        jq -r 'select(.error) | .attr' /tmp/stock-SHA-$s.jsonl
        #      done
        #    Stock exiting 0 with no errors that iets reported means the
        #    fault is iets'.
        # 3. Revert to stock nix-eval-jobs (task 7.3's change) only if the
        #    failure blocks merges and no fix or pin is quick, as a
        #    deliberate decision recorded in verify.md.
        (
          let
            lookback = "12h";
          in
          {
            alert = "IetsEvaluationUnhealthy";
            subjectPrivate = false;
            endsByClock = lookback;
            database = "devloop";
            language = "sql";
            expr = "SELECT build_id, ts, evaluator_version, worker_kills, oom_kill, budget_kills, exit_status AS value FROM (SELECT e.build_id, e.ts, e.evaluator_version, e.worker_kills, e.oom_kill, e.budget_kills, e.exit_status, c.status, row_number() OVER (PARTITION BY e.build_id, e.ts ORDER BY c.finished_at) AS settlement FROM eval_run AS e JOIN ci_build AS c ON c.build_id = e.build_id AND c.finished_at >= e.ts WHERE e.evaluator = 'iets' AND e.ts >= now() - INTERVAL '${sqlSpan lookback}' AND (e.worker_kills > 0 OR e.oom_kill > 0 OR e.budget_kills > 0 OR e.exit_status <> 0)) AS judged WHERE settlement = 1 AND status <> 'cancelled'";
            for = "0s";
            severity = "critical";
            annotations.summary = "A production nixbot evaluation by iets lost a worker, was killed or crashed; the value is its exit status. 1. Rebuild build_id in nixbot; if it passes, record it in verify.md as transient. 2. If it fails again: kills above 0 are capacity, so tune evalWorkerCount or evalMaxMemorySize (D9); a crash, or errors stock nix-eval-jobs does not produce (the stock check command in the runbook), is fixed forward, e.g. by pinning iets to its last good revision. 3. Revert to stock (task 7.3) only if merges are blocked and no quick fix exists, recorded in verify.md (runbook in modules/nixos/fleet-alert/rules.nix). Resolves 12 h after the evaluation, not when fixed";
          }
        )
        # A check's cost judged on nixbot's recorded runs (sizeRuns). One row
        # per declared check with a run over 3,600 s, or with three runs and
        # a median over its class limit; `condition` names which. It reads
        # once a day and scans only flushed rows, because the store applies
        # the field filters only to those. The IN list keeps
        # the scan to declared checks. Info: it pages no one.
        {
          alert = "CheckOutgrewItsClass";
          subjectPrivate = false;
          endsByClock = windowSpan sizeWindow;
          database = "devloop";
          language = "sql";
          expr = lib.concatStringsSep " " [
            "SELECT r.attr, l.class, l.limit_s,"
            "concat_ws(', ', CASE WHEN r.slowest_s > 3600 THEN 'a run over an hour' END, CASE WHEN r.runs >= 3 AND r.median_s > l.limit_s THEN 'median over its limit' END) AS condition,"
            "concat('median ', CAST(round(r.median_s, 1) AS STRING), ' s, slowest ', CAST(round(r.slowest_s, 1) AS STRING), ' s, ', CAST(r.runs AS STRING), ' runs in the 30 days before today, which give ', ${classOf "r.median_s"}) AS value"
            "FROM (SELECT attr, count(*) AS runs, median(d) AS median_s, max(d) AS slowest_s FROM (${sizeRuns checkLimits.names}) AS runs GROUP BY attr) AS r"
            "JOIN (VALUES ${checkLimits.values}) AS l (attr, class, limit_s, measured) ON r.attr = l.attr"
            "WHERE r.slowest_s > 3600 OR (r.runs >= 3 AND r.median_s > l.limit_s)"
          ];
          for = "0s";
          severity = "info";
          window =
            assert flushFits "CheckOutgrewItsClass" sizeWindow;
            sizeWindow;
          annotations.summary = "A check's builds on nixbot no longer fit its declared size class: condition names whether its median is over its class limit or a run took over an hour, and the value gives the median, slowest run and run count of its builds, without the runs that fetched it from the cache, in the 30 whole UTC days before today, and the class that median gives. Reclassify it in its testSizes entry with the measurement, split it, or remove time its purpose does not need (the preferences-nix-checks-architecture skill's references/test-sizes.md); a median above 900 s takes it off the gate";
        }
        # What a gated round waits for, in one post a day. A check of the
        # repository that nixbot builds is named on the day after its median
        # went over 5 minutes, and once more over 15; CheckOutgrewItsClass
        # judges the checks of this flake there. And every build of 45 minutes
        # and more of the day before is named, since nixbot ends one after
        # `services.nixbot.buildTimeout`, 55 minutes. One that failed so late
        # counts with the time it had, or a check that is always cut off would
        # show no run. It reads flushed rows only, as CheckOutgrewItsClass does.
        (
          let
            inherit (convergence) built;
            days = n: "date_trunc('day', now()) - INTERVAL '${toString n} days'";
            spans = {
              now = "finished_at >= ${days 30}";
              before = "finished_at < ${days 1}";
              yesterday = "finished_at >= ${days 1}";
            };
            over =
              median: runs: limit:
              "coalesce(${runs} >= 3 AND ${median} > ${toString limit}, false)";
            crossed =
              limit: "${over "median_now" "runs_now" limit} AND NOT ${over "median_before" "runs_before" limit}";
            minutes = column: "CAST(round(${column}, 1) AS STRING)";
          in
          {
            alert = "CheckHoldsUpTheRound";
            subjectPrivate = false;
            endsByClock = windowSpan sizeWindow;
            database = "devloop";
            language = "sql";
            expr = lib.concatStringsSep " " [
              "WITH run AS (SELECT CAST(attr AS STRING) AS attr, CAST(project AS STRING) AS project, finished_at, CAST(finished_at - started_at AS BIGINT) / 60000000.0 AS m FROM ci_attribute"
              "WHERE ${projectIn convergence "project"} AND NOT cached AND ((status = 'succeeded' AND built) OR (status = 'failed' AND finished_at - started_at >= INTERVAL '45 minutes'))"
              "AND finished_at >= ${days 31} AND finished_at < ${days 0}),"
              "checks AS (SELECT project, attr,"
              "median(CASE WHEN ${spans.now} THEN m END) AS median_now, count(CASE WHEN ${spans.now} THEN 1 END) AS runs_now, max(CASE WHEN ${spans.now} THEN m END) AS slowest,"
              "median(CASE WHEN ${spans.before} THEN m END) AS median_before, count(CASE WHEN ${spans.before} THEN 1 END) AS runs_before,"
              "max(CASE WHEN ${spans.yesterday} THEN m END) AS yesterday FROM run GROUP BY project, attr),"
              "judged AS (SELECT *, project = '${built.slug}'${
                lib.optionalString (built.attrPrefix != "") " AND attr NOT LIKE 'checks.%.${built.attrPrefix}%'"
              } AS theirs FROM checks),"
              "named AS (SELECT attr, slowest, concat(attr, ': ', CASE WHEN theirs AND ${crossed 15} THEN 'its median is now over 15 minutes, ' WHEN theirs AND ${crossed 5} THEN 'its median is now over 5 minutes, ' ELSE '' END,"
              "CASE WHEN yesterday >= 45 THEN concat('ran ', ${minutes "yesterday"}, ' min yesterday, ') ELSE '' END,"
              "'median ', ${minutes "median_now"}, ' min and slowest ', ${minutes "slowest"}, ' min in 30 days') AS line"
              "FROM judged WHERE yesterday >= 45 OR (theirs AND (${crossed 5} OR ${crossed 15}))),"
              "lines AS (SELECT line, row_number() OVER (ORDER BY slowest DESC, attr) AS rn, count(*) OVER () AS total FROM named)"
              "SELECT concat(string_agg(line, chr(10) ORDER BY rn), CASE WHEN max(total) > ${toString readyListCap} THEN concat(chr(10), 'and ', CAST(max(total) - ${toString readyListCap} AS STRING), ' more') ELSE '' END) AS value"
              "FROM lines WHERE rn <= ${toString readyListCap} HAVING count(*) > 0"
            ];
            for = "0s";
            severity = "warning";
            window =
              assert flushFits "CheckHoldsUpTheRound" sizeWindow;
              sizeWindow;
            annotations.summary = "Slow checks that every pull request waits for, one line each. A check over 5 minutes needs a reason; one over 15 minutes must be split, shortened or removed from the required checks; at 55 minutes nixbot's build timeout ends it, and nothing can be merged. Runs served from the cache are not counted, and a run ended by the timeout counts with its duration until then. If many checks are slow at once, look for a common cause. A median is reported once, on the day after it exceeded the limit";
          }
        )
        # The checks declared `measured = false` that sizeRuns gives three
        # runs, listed once a week in one post: a reminder to classify, not
        # a fault. The value is the whole list, ordered by attribute and cut
        # at readyListCap lines, so the instance has no label, a list that
        # changes inside the window posts no second time, and an empty list
        # returns no row. The evaluator deletes the instance outside its
        # window, so a list that stays non-empty posts again the next week.
        # The IN list holds only the unmeasured checks. Info: it pages no one.
        (
          let
            monday = {
              zone = "America/New_York";
              weekday = 1;
              start = "08:30";
              end = "08:35";
            };
          in
          {
            alert = "ChecksReadyToClassify";
            subjectPrivate = false;
            endsByClock = windowSpan monday;
            database = "devloop";
            language = "sql";
            expr = lib.concatStringsSep " " [
              "WITH r AS (SELECT attr, count(*) AS runs, median(d) AS median_s FROM (${sizeRuns checkLimits.unmeasured}) AS runs GROUP BY attr),"
              "ready AS (SELECT concat(r.attr, ' (', l.class, '): median ', CAST(round(r.median_s, 1) AS STRING), ' s of ', CAST(r.runs AS STRING), ' runs, gives ', ${classOf "r.median_s"}) AS line, row_number() OVER (ORDER BY r.attr) AS rn, count(*) OVER () AS total"
              "FROM r JOIN (VALUES ${checkLimits.values}) AS l (attr, class, limit_s, measured) ON r.attr = l.attr WHERE r.runs >= 3)"
              "SELECT concat(string_agg(line, chr(10) ORDER BY rn), CASE WHEN max(total) > ${toString readyListCap} THEN concat(chr(10), 'and ', CAST(max(total) - ${toString readyListCap} AS STRING), ' more') ELSE '' END) AS value"
              "FROM ready WHERE rn <= ${toString readyListCap} HAVING count(*) > 0"
            ];
            for = "0s";
            severity = "info";
            window =
              assert flushFits "ChecksReadyToClassify" monday;
              monday;
            annotations.summary = "Checks declared without a measurement (measured = false) that now have three builds, without the runs that fetched them from the cache, in the 30 whole UTC days before today: one line each with its declared class, median, run count and the class that median gives. Run `just nix classify-ready` for the table with each entry's file and line, set each entry to the class its median gives and remove measured = false, with the measurement in the commit message (modules/checks/README.md, Size classes)";
          }
        )
        # declare-test-size-classes design D10, D11, D13: a runtime test's
        # cost over time, judged on the weekly run's records in
        # devloop.runtime_test_result, never on one run. Its runs are its
        # `passed` and `timed_out` records, a timed-out one carrying its class
        # limit as its script time; a `present` record (nothing ran) and a
        # `failed` one are not runs. Per test, the newest 8 runs within 180
        # days, judged by the class and limit of the newest, which the
        # revision that ran declared: growth, with at least 6 runs, the
        # median of the newest 3 above the median of the older ones by more
        # than a tenth of the limit; spread, with at least 2 runs, the margin
        # under the limit (limit minus median) below the range. Nearness to
        # the limit alone is not drift. Info: it pages no one.
        {
          alert = "RuntimeTestCostDrift";
          subjectPrivate = false;
          endsByClock = null;
          database = "devloop";
          language = "sql";
          expr = "SELECT r.test, r.class, concat('median ', CAST(round(r.median_s, 1) AS STRING), ' s of ', CAST(r.runs AS STRING), ' runs, spread ', CAST(round(r.spread_s, 1) AS STRING), ' s, newest three ', coalesce(CAST(round(r.newest_s, 1) AS STRING), '-'), ' s against ', coalesce(CAST(round(r.older_s, 1) AS STRING), '-'), ' s, limit ', CAST(r.limit_s AS STRING), ' s') AS value FROM (SELECT test, count(*) AS runs, max(CASE WHEN rn = 1 THEN class END) AS class, max(CASE WHEN rn = 1 THEN limit_s END) AS limit_s, median(s) AS median_s, max(s) - min(s) AS spread_s, median(CASE WHEN rn <= 3 THEN s END) AS newest_s, median(CASE WHEN rn > 3 THEN s END) AS older_s FROM (SELECT test, class, limit_s, CAST(script_ms AS DOUBLE) / 1000.0 AS s, row_number() OVER (PARTITION BY test ORDER BY finished_at DESC) AS rn FROM runtime_test_result WHERE outcome IN ('passed', 'timed_out') AND script_ms IS NOT NULL AND finished_at >= now() - INTERVAL '180 days') AS w WHERE rn <= 8 GROUP BY test) AS r WHERE (r.runs >= 6 AND r.newest_s - r.older_s > r.limit_s / 10.0) OR (r.runs >= 2 AND r.limit_s - r.median_s < r.spread_s)";
          for = "0s";
          severity = "info";
          annotations.summary = "A runtime test's script time, over its newest recorded runs, has grown against its own baseline or spreads wider than its margin under its class limit: the value gives the median, run count, spread, the newest three runs' median against the older ones' and the limit. Remove the variation inside the test or the time its purpose does not need, split it, or reclassify it with the measurement (the preferences-nix-checks-architecture skill's references/test-sizes.md); never loosen its timeout to fit";
        }
        # declare-test-size-classes design D11: an enormous test that has not
        # passed for 8 days, from the weekly run's records. A `present`
        # record says the test still passes at its current derivation, so
        # stable inputs never look stale; an enormous test with no passing or
        # present record at all fires too, so a run or a transport that
        # delivers nothing is not silent. The second arm names any other test
        # the run has recorded within 8 days, so the run did take place, whose
        # last good record is over 15 days old: one that fails or is not run
        # (too little memory) week after week. A first record at least 7 days
        # old keeps a new test out until its second Sunday. The names are
        # rendered from
        # lib.enormousTests of this revision; `for = "2h"` outlasts a cold
        # run's enormous phase, about 70 minutes, so a deploy just before a
        # first run does not post.
        {
          alert = "EnormousTestStale";
          subjectPrivate = false;
          endsByClock = null;
          database = "devloop";
          language = "sql";
          expr =
            assert lib.assertMsg
              (enormousTests != [ ] && lib.all (n: builtins.match "[A-Za-z0-9._-]+" n != null) enormousTests)
              "fleetAlertRules: enormousTests must be non-empty names matching [A-Za-z0-9._-]+, so the VALUES list needs no escape; got ${builtins.toJSON enormousTests}";
            "SELECT e.test, CASE WHEN g.last_good IS NULL THEN 'no passing or present record' ELSE concat('last passed or found present ', CAST(g.last_good AS STRING)) END AS value FROM (VALUES ${
              lib.concatMapStringsSep ", " (n: "('${n}')") enormousTests
            }) AS e (test) LEFT JOIN (SELECT test, max(finished_at) AS last_good FROM runtime_test_result WHERE outcome IN ('passed', 'present') GROUP BY test) AS g ON g.test = e.test WHERE g.last_good IS NULL OR g.last_good < now() - INTERVAL '8 days' UNION ALL SELECT r.test, CASE WHEN r.last_good IS NULL THEN 'recorded, never passed or found present' ELSE concat('last passed or found present ', CAST(r.last_good AS STRING)) END AS value FROM (SELECT test, min(finished_at) AS first_seen, max(finished_at) AS last_seen, max(CASE WHEN outcome IN ('passed', 'present') THEN finished_at END) AS last_good FROM runtime_test_result GROUP BY test) AS r WHERE r.test NOT IN (${
              lib.concatMapStringsSep ", " (n: "'${n}'") enormousTests
            }) AND r.last_seen >= now() - INTERVAL '8 days' AND r.first_seen < now() - INTERVAL '7 days' AND (r.last_good IS NULL OR r.last_good < now() - INTERVAL '15 days')";
          for = "2h";
          severity = "warning";
          annotations.summary = "A runtime test has no passing or present record from pyrite's weekly run (enormous-tests.service): an enormous one in the last 8 days, any other in the last 15 although the run recorded it. Its runs failed, it was not run for lack of memory (outcome not_run, with its reason), or, for an enormous one, none ran or arrived. Read enormous-tests.service's journal on pyrite and devloop.runtime_test_result; run it on demand after the run notice once fixed";
        }
        # The STRING casts on stored key columns, the LEFT JOIN ... IS NULL
        # exclusions (no outer or anti join with the VALUES table on its
        # left) and the rendered IN lists are what GreptimeDB's planner and
        # its query memory limit require: without them the query fails to
        # plan or exceeds the limit. Whether a host reports is the
        # evaluator's job, not the query's: rows are labelled host_name, and
        # the evaluator holds the instance of a host that is not reporting.
        # What the host runs comes from the deploy record and what it should
        # run from the releases on `deploy`, never from its comin, which shows
        # no error when the branch it follows is not moved or is gone.
        # magnetite is judged by the evaluator it runs itself, so a magnetite
        # that stays behind is judged by the rule of the system it runs. A host
        # that is behind and silent is not named here: RuleSignalMissing names
        # an always-on one, AlertEvaluatorSilent, from cinnabar, a silent
        # magnetite, and nothing a laptop.
        # Every server is due after 4 h. Only a wait for a push deploy or for a
        # machine key writes a `waiting` line, which excludes the host here and
        # puts it on the daily list. A host whose gate waits for running builds
        # or for a laptop's user writes none, so it is named here once due,
        # and never on the daily list, whose silence does not mean that
        # nothing waits.
        # A release counts as older than the holding time by its commit time,
        # which the signer's machine set: a clock that is ahead delays the
        # alert by as much, one that is behind brings it forward, and
        # `position`, not that time, decides which release is the newest.
        # `release` gains one row per release and is read whole; with no row
        # no host has a target.
        # The target is the newest release whatever builds are stored. A host
        # is current when it runs an output of a build of main no older than
        # the target's, or a system that its own record gives for the target or
        # a later commit of main; when the store has no build of the target only
        # the second can hold, and the value says so. The record gives it in a
        # converged line, or in the hold that vanixiets-activate writes on a Mac
        # activated by hand, whose commit is always one of main: a release, or
        # one pushed no earlier than the target.
        # Which builds are main's is read from ci_build: a push to main
        # reuses the build of its merge-queue batch, whose branch stays
        # gitea-mq/batch/<n>, or of the pull request, whose number the push
        # clears in ci_build and not in the ci_attribute rows stored before.
        # A build that did not succeed may be a batch that never landed. So,
        # rarely, may one that did, whose system no release leads a host to.
        # GreptimeDB evaluates a CTE again for every reference. `target` scans
        # 30 days of laptop memory metrics, so only the final SELECT references
        # it. `ran`, `given` and `waiting` compute, per host, the newest version
        # according to the running system, the host's deploy record and its
        # `waiting` records; the final SELECT compares each with the target. The
        # 30-day window is required because a laptop can take weeks to
        # accumulate 24 hours of samples.
        {
          alert = "ConvergenceBehind";
          subjectPrivate = false;
          endsByClock = null;
          database = "devloop";
          language = "sql";
          expr = lib.concatStringsSep " " [
            "WITH h AS (SELECT host, attr, holding_s, laptop FROM (VALUES ${convergenceHosts.values}) AS v (host, attr, holding_s, laptop, converging) WHERE converging),"
            "landed AS (SELECT build_id FROM ci_build WHERE ${projectIn convergence "project"} AND (branch = 'main' OR branch LIKE 'gitea-mq/batch/%') AND pr_number IS NULL AND status = 'succeeded' AND finished_at >= now() - INTERVAL '30 days'),"
            "builds AS (SELECT c.attr, c.commit_sha, c.outputs_out, c.built FROM (${convergenceHosts.outputs}) AS c JOIN landed AS l ON l.build_id = c.build_id JOIN h ON h.attr = c.attr),"
            "reported AS (SELECT host, attr, m FROM (SELECT host, attr, m, holding_s, row_number() OVER (PARTITION BY host ORDER BY m DESC) AS rn FROM (SELECT DISTINCT r.host, h.attr, h.holding_s, r.m FROM (SELECT CAST(host_name AS STRING) AS host, to_unixtime(date_trunc('minute', greptime_timestamp)) AS m FROM fleet.system_memory_usage_bytes WHERE ${convergenceHosts.laptops} AND greptime_timestamp >= now() - INTERVAL '30 days') AS r JOIN h ON h.host = r.host WHERE h.laptop) AS minutes) AS ranked WHERE rn * 60 = holding_s),"
            "cutoff AS (SELECT host, attr, to_unixtime(now()) - holding_s AS cut FROM h WHERE NOT laptop UNION ALL SELECT host, attr, m AS cut FROM reported),"
            ''releases AS (SELECT "commit", position, to_unixtime(ts) AS released FROM release),''
            ''target AS (SELECT host, attr, "commit", position, released FROM (SELECT k.host, k.attr, r."commit", r.position, r.released, row_number() OVER (PARTITION BY k.host ORDER BY r.position DESC) AS rn FROM cutoff AS k JOIN releases AS r ON r.released <= k.cut) AS ordered WHERE rn = 1),''
            ''record AS (SELECT CAST(host AS STRING) AS host, coalesce(kind, 'activation') AS kind, closure, "hold", "until", "release", "commit", "session", waiting, ts FROM deploy_record),''
            "running AS (SELECT host, closure FROM (SELECT d.host, d.closure, row_number() OVER (PARTITION BY d.host ORDER BY d.ts DESC) AS rn FROM record AS d JOIN h ON h.host = d.host WHERE d.closure IS NOT NULL AND d.kind IN ('activation', 'converged')) AS newest WHERE rn = 1),"
            "held AS (SELECT DISTINCT o.host ${activeHolds}),"
            ''waiting AS (SELECT w.host, max(r.position) AS position FROM record AS w JOIN releases AS r ON r."commit" = w."commit" WHERE w.kind = 'waiting' GROUP BY w.host),''
            ''own AS (SELECT DISTINCT c.host, c."commit" FROM running AS n JOIN record AS c ON c.host = n.host AND c.closure = n.closure WHERE c.kind = 'converged' OR (c.kind = 'hold' AND c."session" = 'activate')),''
            ''pushed AS (SELECT CAST(commit_sha AS STRING) AS "commit", min(pushed_at) AS at FROM main_event WHERE ${projectIn convergence "project"} AND kind = 'judged' GROUP BY commit_sha),''
            "built AS (SELECT attr, commit_sha, min(built) AS built FROM builds GROUP BY attr, commit_sha),"
            "ran AS (SELECT n.host, max(b.built) AS built FROM running AS n JOIN h ON h.host = n.host JOIN builds AS b ON b.attr = h.attr AND b.outputs_out = n.closure GROUP BY n.host),"
            ''given AS (SELECT c.host, max(r.position) AS position, max(p.at) AS at FROM own AS c LEFT JOIN releases AS r ON r."commit" = c."commit" LEFT JOIN pushed AS p ON p."commit" = c."commit" GROUP BY c.host)''
            ''SELECT t.host AS host_name, concat('it runs ', coalesce(n.closure, 'a system it never recorded'), '; it should run main ', substr(t."commit", 1, 12), ' or newer, released ', CAST(round((to_unixtime(now()) - t.released) / 3600.0, 1) AS STRING), ' h ago', CASE WHEN tb.built IS NULL THEN '; no build of that version for this server is on record, so it may run it already' ELSE NULL END) AS value''
            ''FROM target AS t LEFT JOIN built AS tb ON tb.attr = t.attr AND tb.commit_sha = t."commit" LEFT JOIN running AS n ON n.host = t.host LEFT JOIN ran AS rn ON rn.host = t.host LEFT JOIN given AS g ON g.host = t.host LEFT JOIN pushed AS a ON a."commit" = t."commit" LEFT JOIN held AS hd ON hd.host = t.host LEFT JOIN waiting AS wt ON wt.host = t.host''
            "WHERE NOT coalesce(rn.built >= tb.built, false) AND NOT coalesce(g.position >= t.position, false) AND NOT coalesce(g.at >= a.at, false) AND hd.host IS NULL AND NOT coalesce(wt.position >= t.position, false)"
          ];
          # release-record writes a new release into the table `release` within
          # a minute or two, or later when the forge does not answer. Until then
          # a server that has just taken the newest release looks behind.
          for = "20m";
          severity = "warning";
          annotations.summary = "This server should have deployed a newer release by now, but still runs an older system. No hold, missing push deploy or missing machine key explains the delay. First check the end of /var/log/fleet-converge-gate.log on the server: it may still be waiting for its own conditions (magnetite: no nixbot step such as a publication, and for some releases no running builds; pyrite: a locked or idle screen and mains power; a Mac: mains power; stibnite: also crs58's login). Otherwise that log and `sudo comin status` show whether fetching, building or accepting the release failed, or whether comin is stopped. If the line below says that no build is on record, first compare the commit in `sudo comin status` with the newest one on ${repositoryUrl}/commits/deploy: if they are the same, the server is up to date. Otherwise run `just host update-ask <server>` with a root key to update it now";
        }
        # The daily list of converging hosts a hold or a wait keeps from
        # converging, one fleet-wide post each morning. The value is the
        # whole list, so the instance has no label and a list that changes
        # inside the window posts no second time; an
        # empty list returns no row. A held host is listed with its newest
        # hold that is neither released nor expired, which can be older than a
        # released one, as fleet-converge-gate reads it; one that fleet-repair set
        # names the commit the server was repaired from. A host waits from its newest waiting line
        # until a later converged line. A wait for a push deploy also ends at
        # a later hold followed by an activation of that hold's closure, as
        # fleet-converge-gate judges it; a wait for a machine key does not,
        # and a plain activation ends no wait. The scan has no time bound, so
        # a wait stays listed until someone acts; deploy_record is small.
        {
          alert = "ConvergenceHeldOrWaiting";
          subjectPrivate = false;
          endsByClock = windowSpan convergenceMorning;
          database = "devloop";
          language = "sql";
          expr = lib.concatStringsSep " " [
            ''WITH record AS (SELECT CAST(host AS STRING) AS host, coalesce(kind, 'activation') AS kind, closure, "hold", "by", "session", "release", "commit", "until", waiting, ts FROM deploy_record WHERE ${convergenceHosts.hosts}),''
            ''held AS (SELECT host, "by", "session", "commit", "until" FROM (SELECT o.host, o."by", o."session", o."commit", o."until", row_number() OVER (PARTITION BY o.host ORDER BY o.ts DESC) AS rn ${activeHolds}) AS active WHERE rn = 1),''
            ''waits AS (SELECT host, "commit", waiting, ts FROM (SELECT host, "commit", waiting, ts, row_number() OVER (PARTITION BY host ORDER BY ts DESC) AS rn FROM record WHERE kind = 'waiting') AS newest WHERE rn = 1),''
            "ended AS (SELECT w.host FROM waits AS w JOIN record AS c ON c.host = w.host AND c.kind = 'converged' AND c.ts > w.ts UNION SELECT w.host FROM waits AS w JOIN record AS h ON h.host = w.host AND h.kind = 'hold' AND h.ts > w.ts JOIN record AS a ON a.host = h.host AND a.kind = 'activation' AND a.ts > h.ts AND a.closure = h.closure WHERE w.waiting = 'needs-push'),"
            ''waiting AS (SELECT w.host, w."commit", w.waiting FROM waits AS w LEFT JOIN ended AS e ON e.host = w.host WHERE e.host IS NULL),''
            ''lines AS (SELECT concat(host, ' is held by ', "by", CASE WHEN "session" LIKE 'repair %' THEN concat(' on a repair by hand of ', substr("session", 8), ',') ELSE NULL END, ' at ', substr("commit", 1, 12), ' until ', ${newYork ''"until"''}) AS line FROM held UNION ALL SELECT concat(host, CASE WHEN waiting = 'machine-key' THEN ' waits for its machine key, named by main ' ELSE ' waits for a push deploy of main ' END, substr("commit", 1, 12)) AS line FROM waiting)''
            "SELECT string_agg(line, chr(10) ORDER BY line) AS value FROM lines HAVING count(*) > 0"
          ];
          for = "0s";
          severity = "info";
          window = convergenceMorning;
          annotations.summary = "These servers are not deploying new releases, one line each. Held: a deploy or a person set a hold on the server, which expires at the time shown; to release it earlier, follow \"End a hold\" in the runbook releasing.md. Held on a repair by hand: release the hold only once a release contains the repair. Waiting for a push deploy: run `just host update-ask <server>` once, and the server follows releases again. Waiting for its machine key: a deploy without the key does not help; see the alert ConvergenceWaitingForKey";
        }
        # A hand deploy's hold that outlasts every run of clan-update-ask, which
        # releases it when it ends. Both ways to change the host stay shut while
        # it stands, so every host counts, also one that follows no releases.
        # The value holds the release command clan-update-ask prints, and says
        # whether the server already runs what that deploy brought.
        # A line's text reaches the post only in the form those programs write:
        # a fleet host, 12 hex digits, an account name. The condition stays out
        # of the WHERE, so an odd line posts too, and its time keeps two odd
        # holds two instances. storedEvents keeps an odd host from freezing it.
        {
          alert = "HandDeployUnfinished";
          subjectPrivate = true;
          endsByClock = null;
          database = "devloop";
          language = "sql";
          storedEvents = true;
          expr = lib.concatStringsSep " " [
            ''WITH record AS (SELECT CAST(host AS STRING) AS host, coalesce(kind, 'activation') AS kind, closure, "hold", "by", "session", "release", "until", ts FROM deploy_record),''
            ''held AS (SELECT o.host, o."hold", o."by", o.closure, o."until", o.ts ${activeHolds} AND o."session" = 'hand' AND o.ts <= now() - INTERVAL '3 hours'),''
            ''activated AS (SELECT DISTINCT h.host, h."hold" FROM held AS h JOIN record AS a ON a.host = h.host AND a.kind = 'activation' AND a.ts > h.ts AND a.closure = h.closure),''
            ''judged AS (SELECT h.host, h."hold", h."by", h."until", h.ts, coalesce(h.host IN (${ourHosts}), false) AS known, coalesce(h."hold" ~ '^[0-9a-f]{12}$', false) AS plain, coalesce(h."by" ~ '^[a-z_][a-z0-9_-]{0,31}$', false) AS named, a.host IS NOT NULL AS switched FROM held AS h LEFT JOIN activated AS a ON a.host = h.host AND a."hold" = h."hold"),''
            ''shown AS (SELECT CASE WHEN known THEN host ELSE 'unknown-server' END AS host, CASE WHEN plain THEN "hold" ELSE concat('an unusual id, set ', to_char(ts, '%Y-%m-%d %H:%M:%S%.6f UTC')) END AS "hold", CASE WHEN named THEN "by" ELSE 'an unusual name' END AS "by", "until", ts, known, plain, switched FROM judged)''
            ''SELECT host AS host_name, "hold", "by", concat(host, ' takes no release and no other deploy since ', ${newYork "ts"}, ': a deploy by hand, started then by ', "by", ', has not ended. By itself this ends at ', ${newYork ''"until"''}, '. ', CASE WHEN NOT plain THEN 'The record holds a hold with an unusual id, which none of our programs writes. So this message gives no command, and nothing from it is to be pasted anywhere: first find out who wrote that line' WHEN NOT known THEN 'The record names a server that is not one of ours. So this message gives no command, and nothing from it is to be pasted anywhere: first find out who wrote that line' ELSE concat(CASE WHEN switched THEN 'That deploy has switched the server. ' ELSE 'That deploy has not switched the server. ' END, 'The command, as root on ', host, ': /run/current-system/sw/bin/deploy-record-append ', chr(39), '{"host":"', host, '","kind":"release","release":"', "hold", '","by":"root on ', host, '"}', chr(39)) END) AS value FROM shown''
          ];
          for = "0s";
          severity = "warning";
          annotations.summary = "A manual deploy to this server (`just host update-ask`) started more than 3 hours ago and has not reported its end. Until it does, the server accepts no release and no other deploy. First ask the person named below whether it is still running in the terminal it was started from. If it is, leave it alone: without its hold, the next deploy could switch the server at the same time. Only once you know that it has ended, for example because that computer was switched off, release the hold: run the command below, if there is one, as root on the server";
        }
        # A wait for a machine key, from a converging host's newest waiting
        # line until a later converged line; no hold, activation or push
        # deploy ends it. The commit is in the value, not a label, so a
        # newer release that names the same missing key posts no second time.
        # The scan has no time bound, as the daily list's.
        {
          alert = "ConvergenceWaitingForKey";
          subjectPrivate = false;
          endsByClock = null;
          database = "devloop";
          language = "sql";
          expr = lib.concatStringsSep " " [
            ''WITH record AS (SELECT CAST(host AS STRING) AS host, kind, "commit", waiting, ts FROM deploy_record WHERE ${convergenceHosts.hosts}),''
            ''waits AS (SELECT host, "commit", waiting, ts FROM (SELECT host, "commit", waiting, ts, row_number() OVER (PARTITION BY host ORDER BY ts DESC) AS rn FROM record WHERE kind = 'waiting') AS newest WHERE rn = 1),''
            "converged AS (SELECT host, max(ts) AS ts FROM record WHERE kind = 'converged' GROUP BY host)"
            ''SELECT w.host AS host_name, concat('the release of main ', substr(w."commit", 1, 12), ' names the key, refused since ', ${newYork "w.ts"}) AS value FROM waits AS w LEFT JOIN converged AS c ON c.host = w.host AND c.ts > w.ts WHERE w.waiting = 'machine-key' AND c.host IS NULL''
          ];
          for = "0s";
          severity = "warning";
          annotations.summary = "This server refuses the current release, because the release expects a machine key that the server does not have. The machine key is what a server decrypts its secrets with. The server keeps running its current system. If you replaced its key on purpose, run `just host update-ask <server>` from your Mac with a root key plugged in, which installs the key the release expects. If nobody replaced it, first find out who changed sops/machines/<server>/key.json in the repository. The alert ends once the server has deployed a release";
        }
        # The merges to main that no release contains, one post each morning,
        # from release-record's newest reading of the forge within a day. At severity info and
        # without a `resolved` text it posts no RESOLVED and leaves the alert
        # budget alone. That program leaves the count null before
        # the first release, so the rule returns no row then. A day of
        # deploy_head is about 96 rows and one more for each push.
        {
          alert = "ReleaseAwaited";
          subjectPrivate = false;
          endsByClock = windowSpan convergenceMorning;
          database = "devloop";
          language = "sql";
          expr = lib.concatStringsSep " " [
            "SELECT concat(CAST(unreleased AS STRING), CASE WHEN unreleased = 1 THEN ' merge is' ELSE ' merges are' END, ' not released, the oldest from ', ${newYork "unreleased_since"}) AS value"
            "FROM (SELECT unreleased, unreleased_since, row_number() OVER (ORDER BY ts DESC) AS rn FROM deploy_head WHERE ts >= now() - INTERVAL '1 day') AS readings WHERE rn = 1 AND unreleased > 0"
          ];
          for = "0s";
          severity = "info";
          window = convergenceMorning;
          annotations.summary = "Merged changes wait for `just release`. If you wait on purpose, do nothing.";
        }
        # The head of `deploy` at the newest reading, while it is no release.
        # Its release row can arrive a little after it, since the two travel
        # through queues of their own, which `for` outlasts. deploy_head gains
        # about 96 rows a day and one more for each push, and is read for 30
        # days, so an outage of the readings shorter than that does not resolve
        # the instance.
        {
          alert = "DeployHeadUnverified";
          subjectPrivate = false;
          endsByClock = null;
          database = "devloop";
          language = "sql";
          expr = lib.concatStringsSep " " [
            "SELECT h.head, concat('there since ', ${newYork "h.since"}) AS value"
            "FROM (SELECT head, ts, min(ts) OVER (PARTITION BY head) AS since, row_number() OVER (ORDER BY ts DESC) AS rn FROM (SELECT CAST(head AS STRING) AS head, ts FROM deploy_head WHERE ts >= now() - INTERVAL '30 days') AS seen) AS h"
            ''LEFT JOIN (SELECT CAST("release" AS STRING) AS sha FROM release) AS r ON r.sha = h.head WHERE h.rn = 1 AND r.sha IS NULL''
          ];
          for = "10m";
          severity = "warning";
          annotations.summary = "The newest commit on the branch deploy, from which servers fetch releases, is not a release you signed. Nothing to do now: the servers refuse this commit and keep their current system. Your next `just release` lists it and adds a release on top of it, which ends this alert. Do not force-push the branch back. If the alert stays or returns after that release, something keeps pushing to the branch. Only your GitHub credential and nixbot's App can, so check ${repositoryUrl}/commits/deploy and your GitHub security log. If you just started signing with a new security key, deploy magnetite, which also ends the alert";
        }
        # A login a collecting NixOS host's sshd accepted by a method other
        # than a public key, or with a key the declared set
        # (flake.lib.loginEnvelope) does not hold for that host and account.
        # One instance per host, account, key type, fingerprint and method
        # over the rows received in the last 12 h (received_at, the store's
        # stamp), so a late backlog is judged when it arrives. The LEFT JOIN
        # ... IS NULL makes a row with a null account, key type or
        # fingerprint, as an `unparsed` row's are, fire with "null" labels.
        # One login is the whole event, so `for` is 0; the instance resolves
        # 12 h after the last such row arrived.
        (
          let
            lookback = "12h";
          in
          {
            alert = "SshLoginWithUndeclaredKey";
            subjectPrivate = true;
            endsByClock = lookback;
            database = "devloop";
            language = "sql";
            # Its rows are already stored, so a host that stops reporting host
            # memory does not freeze it (transition.jq's `frozen`).
            storedEvents = true;
            expr =
              let
                # Gitea's users log in to Gitea's account under its forced
                # command with keys Gitea, not the repository, decides; their
                # logins stay recorded.
                exempt =
                  if giteaLogin == null then
                    ""
                  else
                    assert lib.assertMsg
                      (lib.all (n: builtins.match "[a-z_][a-z0-9_-]*" n != null) [
                        giteaLogin.host
                        giteaLogin.account
                      ])
                      "fleetAlertRules: giteaLogin's host and account must match [a-z_][a-z0-9_-]*, so the exemption needs no escape; got ${builtins.toJSON giteaLogin}";
                    " AND NOT coalesce(l.host = '${giteaLogin.host}' AND l.account = '${giteaLogin.account}' AND l.method = 'publickey', false)";
                judgedFrom =
                  if loginJudgedFrom == null then
                    ""
                  else
                    assert lib.assertMsg (
                      builtins.match "[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z" loginJudgedFrom != null
                    ) "fleetAlertRules: loginJudgedFrom must be YYYY-MM-DDTHH:MM:SSZ; got ${loginJudgedFrom}";
                    " AND ts >= CAST('${loginJudgedFrom}' AS TIMESTAMP)";
              in
              lib.concatStringsSep " " [
                "SELECT l.host AS host_name, l.account, l.key_type, l.fingerprint, l.method,"
                "concat(CAST(count(*) AS STRING), CASE WHEN count(*) = 1 THEN ' login' ELSE ' logins' END, ', first ', CAST(min(l.ts) AS STRING), ', last ', CAST(max(l.ts) AS STRING), ', from ', coalesce(string_agg(DISTINCT l.source_address, ' '), 'no address')) AS value"
                "FROM (SELECT CAST(host AS STRING) AS host, CAST(account AS STRING) AS account, CAST(method AS STRING) AS method, CAST(key_type AS STRING) AS key_type, CAST(fingerprint AS STRING) AS fingerprint, CAST(source_address AS STRING) AS source_address, ts FROM login_event WHERE received_at >= now() - INTERVAL '${sqlSpan lookback}'${judgedFrom}) AS l"
                "LEFT JOIN (VALUES ${declaredLogins}) AS d (host, account, key_type, fingerprint, forced_command, source_restricted)"
                "ON d.host = l.host AND d.account = l.account AND d.key_type = l.key_type AND d.fingerprint = l.fingerprint"
                "WHERE (coalesce(l.method, '') <> 'publickey' OR d.host IS NULL)${exempt} AND coalesce(l.method, '') NOT IN ${ternMethods}"
                "GROUP BY l.host, l.account, l.key_type, l.fingerprint, l.method"
              ];
            for = "0s";
            severity = "critical";
            annotations.summary = "sshd on this host accepted a login with a key the repository does not declare for this account here, or by a method other than a public key; the labels name the account, key type, fingerprint and method, and the value the logins, the first and last time and the source addresses. If login keys changed today, deploy magnetite and then this host; it resolves 12 h after the last such login arrived. Otherwise treat the host as compromised: on it run ssh-keygen -lf over /etc/ssh/authorized_keys.d/<account> and ~<account>/.ssh/authorized_keys to find the line and remove a hand-added one, list every login by this fingerprint with just obs sql devloop, and replace what the account could read";
          }
        )
        # A viewer Tern let in on a collecting NixOS session host with a key
        # flake.lib.tern.attachEnvelope does not hold for that host and
        # account, or a login line the parser could not take apart. Tern's
        # line has no key type; the fingerprint is over the whole key, type
        # included. Window, instance and `for` as for the sshd rule.
        (
          let
            lookback = "12h";
          in
          {
            alert = "TernAttachWithUndeclaredKey";
            subjectPrivate = true;
            endsByClock = lookback;
            database = "devloop";
            language = "sql";
            storedEvents = true;
            expr = lib.concatStringsSep " " [
              "SELECT l.host AS host_name, l.account, l.fingerprint, l.method,"
              "concat(CAST(count(*) AS STRING), CASE WHEN count(*) = 1 THEN ' attach' ELSE ' attaches' END, ', first ', CAST(min(l.ts) AS STRING), ', last ', CAST(max(l.ts) AS STRING), ', from ', coalesce(string_agg(DISTINCT l.source_address, ' '), 'no address')) AS value"
              "FROM (SELECT CAST(host AS STRING) AS host, CAST(account AS STRING) AS account, CAST(method AS STRING) AS method, CAST(fingerprint AS STRING) AS fingerprint, CAST(source_address AS STRING) AS source_address, ts FROM login_event WHERE received_at >= now() - INTERVAL '${sqlSpan lookback}') AS l"
              "LEFT JOIN (VALUES ${declaredAttaches}) AS d (host, account, key_type, fingerprint, forced_command, source_restricted)"
              "ON d.host = l.host AND d.account = l.account AND d.fingerprint = l.fingerprint"
              "WHERE l.method IN ${ternMethods} AND (l.method <> 'tern' OR d.host IS NULL)"
              "GROUP BY l.host, l.account, l.fingerprint, l.method"
            ];
            for = "0s";
            severity = "critical";
            annotations.summary = "Tern on this host opened a session for a key the repository does not declare to attach there, or wrote a login line the collector could not take apart; the labels name the account, fingerprint and method, and the value the attaches, the first and last time and the source addresses. If attach keys changed today, deploy magnetite and then this host; if Tern was updated, compare its line (journalctl -u tern-remote -g 'logged in$') with flake.lib.ternAttachRecord's expression; it resolves 12 h after the last such attach arrived. Otherwise treat the host as compromised: systemctl stop tern-remote, systemctl kill tern-remote, and find how the key came to be accepted in the unit's --authorized-keys file";
          }
        )
        # A collecting NixOS host that sent host memory in the last 24 h and
        # no login_event row the store received in that time: its sshd-login
        # receiver stopped, sshd logs under another unit, or sshd words the
        # line so it no longer begins `Accepted `, any of which would leave
        # SshLoginWithUndeclaredKey silent for that host. The hosts are
        # those that collect, from `hosts`, and their memory is read from the
        # fleet database in the same query, as ConvergenceBehind reads it; a
        # host switched off sends no memory and is not listed. It keeps the
        # host freeze: a host that stops reporting, as a sleeping one does,
        # has left no fresh evidence of a stopped receiver.
        {
          alert = "SshLoginRecordSilent";
          subjectPrivate = false;
          endsByClock = null;
          database = "devloop";
          language = "sql";
          expr =
            assert lib.assertMsg
              (nixosHosts != [ ] && lib.all (n: builtins.match "[a-z0-9-]+" n != null) nixosHosts)
              "fleetAlertRules: the collecting NixOS hosts must be non-empty names matching [a-z0-9-]+, so the IN list needs no escape; got ${builtins.toJSON nixosHosts}";
            lib.concatStringsSep " " [
              "SELECT m.host AS host_name, concat('host memory last reported ', CAST(m.last_seen AS STRING), ', and no login row received in 24 h') AS value"
              "FROM (SELECT host, max(greptime_timestamp) AS last_seen FROM (SELECT CAST(host_name AS STRING) AS host, greptime_timestamp FROM fleet.system_memory_usage_bytes WHERE host_name IN (${
                lib.concatMapStringsSep ", " (n: "'${n}'") nixosHosts
              }) AND greptime_timestamp >= now() - INTERVAL '24 hours') AS s GROUP BY host) AS m"
              "LEFT JOIN (SELECT DISTINCT CAST(host AS STRING) AS host FROM login_event WHERE received_at >= now() - INTERVAL '24 hours' AND coalesce(CAST(method AS STRING), '') NOT IN ${ternMethods}) AS r ON r.host = m.host"
              "WHERE r.host IS NULL"
            ];
          for = "1h";
          severity = "warning";
          annotations.summary = "This host sent host memory in the last 24 h and the store received no accepted-login row from it in that time, so SshLoginWithUndeclaredKey cannot see its logins. On the host, journalctl -u sshd.service -g '^Accepted ' --since -1d counts its logins; if there are some, read the collector's journal for journald/sshd-login (sudo journalctl -u opentelemetry-collector --since -1d | grep sshd-login) and compare sshd's line with flake.lib.sshLoginRecord's expression";
        }
        # Both judge main by its newest push that has a verdict, not by the
        # newest verdict: an older push's build can finish last. While a build
        # runs again its earlier verdict stands.
        {
          alert = "MainRed";
          subjectPrivate = false;
          endsByClock = null;
          database = "devloop";
          language = "sql";
          expr = lib.concatStringsSep " " [
            "WITH judged AS (${judgedMain}), newest AS (SELECT * FROM judged WHERE place = 1),"
            "green AS (SELECT project, max(pushed_at) AS pushed_at FROM judged WHERE status = 'succeeded' GROUP BY project),"
            "since AS (SELECT j.project, min(j.ts) AS at FROM judged AS j LEFT JOIN green AS g ON g.project = j.project WHERE j.status = 'failed' AND (g.pushed_at IS NULL OR j.pushed_at > g.pushed_at) GROUP BY j.project)"
            "SELECT n.project AS repository, concat("
            "'main does not build since ', ${newYork "coalesce(s.at, n.ts)"}, '. Commit ', substr(n.commit_sha, 1, 12),"
            "CASE WHEN n.subject IS NULL THEN '' ELSE concat(' \"', n.subject, '\"') END,"
            "CASE WHEN n.actor IS NULL THEN '' ELSE concat(', pushed by ', n.actor) END, '. ',"
            "CASE WHEN n.failed > 0 THEN concat(CAST(n.failed AS STRING), ' of ', CAST(n.checks AS STRING), ' checks fail: ', n.failing,"
            "CASE WHEN n.failed > 5 THEN ' and more' ELSE '' END) ELSE 'nixbot could not work out its checks' END,"
            "'. Details: ${nixbotBuildUrl}', n.project, '/builds/', CAST(n.build_number AS STRING)) AS value"
            "FROM newest AS n LEFT JOIN since AS s ON s.project = n.project WHERE n.status = 'failed'"
          ];
          for = "0s";
          severity = "warning";
          annotations = {
            summary = "The build of branch main of the repository below fails. Until it succeeds, only a pull request that fixes the build can pass the merge queue; a direct push can fix it as well. No further message follows while the build fails; one is sent when it succeeds again";
            resolved = "The branch main of the repository below is green again";
          };
        }
        {
          alert = "MainStepFailed";
          subjectPrivate = false;
          endsByClock = null;
          database = "devloop";
          language = "sql";
          expr = lib.concatStringsSep " " [
            (failingSteps { which = "NOT ${isTextCheck}"; })
            "SELECT f.project AS repository, f.step, concat("
            "'main was built, but the step ', f.step, ' after it fails since ', ${newYork "f.at"}, '. Commit ', substr(f.commit_sha, 1, 12),"
            "CASE WHEN f.subject IS NULL THEN '' ELSE concat(' \"', f.subject, '\"') END,"
            "'. Details: ${nixbotBuildUrl}', f.project, '/builds/', CAST(f.build_number AS STRING)) AS value"
            "FROM failing AS f LEFT JOIN quiet AS q ON q.project = f.project AND q.step = f.step WHERE q.project IS NULL"
          ];
          for = "0s";
          severity = "warning";
          annotations = {
            summary = "A step that nixbot runs after a green build of main, publishing for example, failed, so what it should have done has not happened. The build's page has its log and can run it again. There is no second message while the step keeps failing, and one when it runs green again";
            resolved = "The step below runs green again after main of the repository below";
          };
        }
        # A run is stored only once it has ended, so a failure after the last
        # success makes the newest run red. A step that is removed while it
        # fails never ends.
        {
          alert = "ScheduledStepFailed";
          subjectPrivate = false;
          endsByClock = null;
          database = "devloop";
          language = "sql";
          expr = lib.concatStringsSep " " [
            "WITH run AS (SELECT CAST(project AS STRING) AS project, CAST(schedule AS STRING) AS schedule, CAST(step AS STRING) AS step, status, ts FROM scheduled_run),"
            "good AS (SELECT project, schedule, step, max(ts) AS ts FROM run WHERE status = 'succeeded' GROUP BY project, schedule, step),"
            "since AS (SELECT r.project, r.schedule, r.step, min(r.ts) AS at FROM run AS r LEFT JOIN good AS g ON g.project = r.project AND g.schedule = r.schedule AND g.step = r.step"
            "WHERE r.status = 'failed' AND (g.ts IS NULL OR r.ts > g.ts) GROUP BY r.project, r.schedule, r.step)"
            "SELECT project AS repository, schedule, step, concat('the scheduled step ', step, ' fails since ', ${newYork "at"}, '. Its runs: ${nixbotBuildUrl}', project, '/effects?trigger=schedule') AS value FROM since"
          ];
          for = "0s";
          severity = "warning";
          annotations = {
            summary = "A step that nixbot starts by the clock for the repository below failed on its newest run. Either it found what it looks for, or it could not do its work; the run's log says which. A run that a restart of nixbot cut off counts as failed too, and the next run then ends this. There is no second message while the step keeps failing, and one when it runs green again";
            resolved = "The scheduled step below runs green again";
          };
        }
        # Quieter than the other rules about main, since a finding stops
        # nothing, but with a post at its end. A check that left no report,
        # or one of another form, failed in itself.
        {
          alert = "MainTextFindings";
          subjectPrivate = false;
          endsByClock = null;
          database = "devloop";
          language = "sql";
          expr = lib.concatStringsSep " " [
            (failingSteps {
              which = isTextCheck;
              columns = [
                "texts"
                "findings"
                "brought_by"
              ];
            })
            "SELECT project AS repository, step, concat(CASE"
            "WHEN texts = 'findings' THEN concat(name, ': ', CAST(findings AS STRING), ' prose finding', CASE WHEN findings = 1 THEN '' ELSE 's' END, ' on main, brought by ', substr(brought_by, 1, 12))"
            "WHEN texts = 'not-judged' THEN concat(name, ': the texts on main could not be checked')"
            "ELSE concat('the check of ', name, '''s texts failed') END,"
            "'. Details: ${nixbotBuildUrl}', project, '/builds/', CAST(build_number AS STRING)) AS value"
            "FROM (SELECT f.*, regexp_replace(f.step, '^(.*[.])?check-texts-of-', '') AS name"
            "FROM failing AS f LEFT JOIN quiet AS q ON q.project = f.project AND q.step = f.step WHERE q.project IS NULL) AS t"
          ];
          for = "0s";
          severity = "info";
          annotations = {
            summary = "After a successful build of main, nixbot's prose check of the repository below reported findings or could not run. This blocks nothing. The build's page has the step's log with the findings or the error. No further message follows while this persists; one is sent when the check passes";
            resolved = "There is no prose finding on main any more: the check below is green";
          };
        }
        # Silence must not read as green, so main is also taken from the forge
        # (main_head), past nixbot: a push that nixbot never heard of has no
        # row in main_event. The wait begins at the first head since the last
        # one with a verdict, so a main that moves on does not start it anew.
        # The `for` lets the first reading after a deploy arrive. At its start
        # nixbot builds the head of main it has no build of (reconcile_repo).
        {
          alert = "MainNotJudged";
          subjectPrivate = false;
          endsByClock = null;
          database = "devloop";
          language = "sql";
          expr = lib.concatStringsSep " " [
            "WITH judged AS (${judgedMain}), waiting AS ("
            "SELECT CAST(m.project AS STRING) AS project, CAST(m.commit_sha AS STRING) AS commit_sha, m.pushed_at AS since"
            "FROM main_event AS m LEFT JOIN (SELECT project, pushed_at FROM judged WHERE place = 1) AS j ON j.project = CAST(m.project AS STRING)"
            "WHERE m.kind = 'moved' AND (j.pushed_at IS NULL OR m.pushed_at > j.pushed_at)"
            "UNION ALL SELECT r.project, r.commit_sha, r.ts FROM (${mainReadings}) AS r"
            "LEFT JOIN (SELECT k.project, max(k.ts) AS ts FROM (${mainReadings}) AS k"
            "JOIN (SELECT DISTINCT project, commit_sha FROM judged) AS j ON j.project = k.project AND j.commit_sha = k.commit_sha GROUP BY k.project) AS l ON l.project = r.project"
            "WHERE NOT r.skip_ci AND (l.ts IS NULL OR r.ts > l.ts)"
            "), said AS (SELECT project, 1 AS rank, since, concat('no result since ', ${newYork "since"}, ', when main was at ', substr(commit_sha, 1, 12), '. Its builds: ${nixbotBuildUrl}', project) AS value"
            "FROM waiting WHERE since < now() - INTERVAL '2 hours'"
            "UNION ALL SELECT w.project, 2, r.ts, concat('main was not read from GitHub', CASE WHEN r.ts IS NULL THEN ' in the last 7 days' ELSE concat(' since ', ${newYork "r.ts"}) END, '. The merge queue reads it, and until it does again nobody asks whether the newest commit was judged')"
            "FROM (${
              lib.concatMapStringsSep " UNION ALL " (slug: "SELECT '${slug}' AS project") mainRead
            }) AS w"
            "LEFT JOIN (SELECT project, max(ts) AS ts FROM (${mainReadings}) AS a GROUP BY project) AS r ON r.project = w.project"
            "WHERE r.ts IS NULL OR r.ts < now() - INTERVAL '2 hours'"
            ") SELECT project AS repository, value FROM (SELECT project, value, row_number() OVER (PARTITION BY project ORDER BY rank, since) AS place FROM said) AS s WHERE place = 1"
          ];
          for = "20m";
          severity = "warning";
          annotations.resolved = "No build result is overdue on main of the repository below: its newest commit has a result again, or has waited for one for less than 2 h";
          annotations.summary = "The build status of branch main of the repository below is unknown: its newest commits have had no build result for more than 2 h. nixbot may be stopped, GitHub's webhooks may not reach it, it may still be building, or its results may not reach the alert evaluator. Check the builds page first. If no build is running there, run on magnetite: sudo systemctl restart nixbot; it then builds the newest commit of main if it missed that commit. It skips a commit that it has built before, which includes commits merged by the merge queue; in that case the next push to main resolves this alert. If the message says that main was not read from GitHub, check the merge queue instead: on magnetite, sudo systemctl status gitea-mq";
        }
        # A day in UTC counts by the committer dates. The bound, 1.8, is the one
        # below which commits-title refuses a title. A model that writes titles
        # with the wording rule had 6 of 48 below it and one without the rule 20
        # of 48, so 20 % lies between the two. At a true rate of 12 %, 50 commits
        # exceed 20 % by chance in about one case of thirty, and fewer commits
        # do so more often. A day is judged when rows of it arrive
        # and for 48 h after the last one, not by its age, so that a Mac that was
        # offline for days still has them judged; days over two weeks old are
        # taken for a backfill. A commit scored with two questions counts once, by
        # the row stored last.
        (
          let
            lookback = "48h";
          in
          {
            alert = "CommitTitlesUnidiomatic";
            subjectPrivate = false;
            endsByClock = lookback;
            database = "devloop";
            language = "sql";
            expr = lib.concatStringsSep " " [
              "WITH scored AS (SELECT to_char(ts, '%Y-%m-%d') AS day, score, received_at, row_number() OVER (PARTITION BY CAST(\"commit\" AS STRING) ORDER BY received_at DESC) AS place"
              "FROM commit_title WHERE landed AND ts >= date_trunc('day', now() - INTERVAL '14 days')),"
              "days AS (SELECT day, count(*) AS titles, sum(CASE WHEN score < 1.8 THEN 1 ELSE 0 END) AS low, max(received_at) AS arrived FROM scored WHERE place = 1 GROUP BY day)"
              "SELECT day, concat(CAST(low AS STRING), ' of ', CAST(titles AS STRING), ' commit titles score below 1.8') AS value"
              "FROM days WHERE titles >= 50 AND low * 5 > titles AND arrived >= now() - INTERVAL '${sqlSpan lookback}'"
            ];
            for = "0s";
            severity = "warning";
            annotations.summary = "On the day below, more than 20 % of the commits that landed on main have a subject that a model scores below 1.8 of 3 for how idiomatic it reads. The usual cause is an agent that writes commit messages without the rule commit-wording.md of the skill preferences-git-version-control, or a change of that file. The commits are listed by just obs sql devloop --table 'SELECT project, \"commit\", score FROM commit_title WHERE score < 1.8 ORDER BY ts DESC LIMIT 50', and git show has their subjects";
          }
        )
        # A quiet main has no new row either, so the rule waits for a push that
        # is not recorded: one that is over 2 days old and later than the last
        # row the store received. The recording runs once a day. Without any row
        # there is no alert, since the table exists before stibnite has the job;
        # a job that never succeeds is reported by LaunchdJobFailed.
        {
          alert = "CommitTitleRecordSilent";
          subjectPrivate = false;
          endsByClock = null;
          database = "devloop";
          language = "sql";
          expr = lib.concatStringsSep " " [
            "SELECT '${config.flake.lib.fleetConvergence.built.slug}' AS repository, concat('no commit title was recorded since the push to main on ', ${newYork "min(pushed_at)"}) AS value"
            "FROM main_event WHERE CAST(project AS STRING) = '${config.flake.lib.fleetConvergence.built.slug}' AND kind = 'moved'"
            "AND pushed_at >= now() - INTERVAL '30 days' AND pushed_at < now() - INTERVAL '2 days'"
            "AND pushed_at > (SELECT max(received_at) FROM commit_title)"
            "HAVING count(*) > 0"
          ];
          for = "2h";
          severity = "warning";
          annotations = {
            summary = "No score of a commit title has arrived for over 2 days although main moved, so CommitTitlesUnidiomatic is blind. The job org.nixos.commit-title-record on stibnite writes them once a day; stibnite may have been off, or nobody fetched in the checkout there from which the job reads main. On stibnite, ~/Library/Logs/commit-title-record.log has the last runs, and sudo launchctl kickstart system/org.nixos.commit-title-record starts one";
            resolved = "Scores of commit titles arrive again";
          };
        }
        # nixbot runs the effects a tagged commit declares, whether or not the
        # commit was ever on main, and gives them a token that can write check
        # results and comments. Such a run could mark any commit as passed, the
        # checks the merge queue waits for included.
        (
          let
            lookback = "24h";
          in
          {
            alert = "TagPushed";
            subjectPrivate = false;
            endsByClock = lookback;
            expr = "time() - ${tagPushProbe.seriesName} < ${toString (seconds lookback)}";
            for = "0s";
            severity = "warning";
            annotations.summary = "The tag below was pushed to the repository below in the last 24 h, and nixbot runs the effects its commit declares, even if that commit never passed the merge queue. If it was you, nothing needs doing; otherwise see who pushed it under https://github.com/<repository>/activity, and read what the commit's effects did in nixbot's build of it";
          }
        )
        # A changed log format of nixbot must not read as quiet.
        (
          let
            lookback = "1h";
          in
          {
            alert = "TagJournalUnread";
            subjectPrivate = false;
            endsByClock = lookback;
            expr = "max_over_time(${tagPushProbe.unreadSeriesName}[${lookback}]) > 0";
            for = "0s";
            severity = "warning";
            annotations.summary = "tag-push-probe could not read some lines of nixbot's journal in the last hour, so TagPushed may miss a tag. On magnetite, sudo journalctl -u tag-push-probe --since -2h shows the lines; most likely an update changed nixbot's log format, and pkgs/by-name/tag-push-probe must be adapted to it";
            presence = [ (presence (notifying "tag-push-probe") tagPushProbe.unreadSeriesName) ];
          }
        )
        # nixbot posts a status for every build, and GitHub then delivers it to
        # the queue: in 11 days of nginx's log each of 904 finished builds of
        # this repository had an accepted delivery within 8 s, while the
        # longest quiet time between deliveries was 7.5 h. So builds without a
        # delivery after them show a deaf queue, and a night without builds
        # shows nothing. Two builds 10 min apart are asked for, so a delivery
        # lost while nginx or the queue restarts is not enough. The builds of
        # every repository the queue serves count.
        {
          alert = "MergeQueueDeaf";
          subjectPrivate = false;
          endsByClock = null;
          database = "devloop";
          language = "sql";
          expr = lib.concatStringsSep " " [
            "SELECT '${
              webServices."mq.scientistexperience.net".host
            }' AS host_name, concat(CAST(count(*) AS STRING), ' builds finished since the last accepted delivery') AS value"
            "FROM ci_build"
            "WHERE project IN (${
              lib.concatMapStringsSep ", " (r: "'${r}'") queueRepositories
            }) AND finished_at >= now() - INTERVAL '7 days'"
            "AND date_part('epoch', finished_at) > (SELECT max(greptime_value) FROM fleet.${queueDeliveryProbe.seriesName} WHERE greptime_timestamp >= now() - INTERVAL '15 minutes')"
            "HAVING date_part('epoch', max(finished_at)) - date_part('epoch', min(finished_at)) >= 600"
          ];
          for = "10m";
          severity = "warning";
          annotations.summary = "nixbot finished builds of a repository the merge queue serves, but the queue has accepted no webhook delivery from GitHub since, so it detects enqueued pull requests and finished checks only by its own polling, up to 15 min late. On magnetite, sudo journalctl -u nginx --since -1d | grep /webhook/github shows how the deliveries are answered: 403 is nginx's refusal (publicRequests in modules/lib/web-services.nix), 401 a wrong signature, 502 a stopped gitea-mq, and no line means that GitHub sends none; the App's settings on GitHub list its recent deliveries and can send one again";
        }
        {
          alert = "StoreQueryFailing";
          subjectPrivate = false;
          endsByClock = null;
          for = "3m";
          severity = "critical";
          annotations.summary = "The telemetry store has not answered the evaluator's queries on the database named below for 3 min; the alert instances on that database are frozen, and those on other databases are evaluated as usual";
        }
        {
          alert = "RuleSignalMissing";
          subjectPrivate = false;
          endsByClock = null;
          for = "30m";
          severity = "warning";
          annotations.summary = "A rule's presence selector returned no series while an expected host reported host memory, so the rule cannot fire; with host_name, that always-on host has reported no host memory for 10 min while the store answers";
          alwaysOn = builtins.attrNames (lib.filterAttrs (_: h: h.alwaysOn) collecting);
        }
      ];

      # A step that never ran has no row, so it is silent as well.
      scheduledStepRules = map rule (
        lib.optionals (scheduledSteps != [ ]) [
          {
            alert = "ScheduledStepSilent";
            subjectPrivate = false;
            endsByClock = null;
            database = "devloop";
            language = "sql";
            expr =
              assert lib.assertMsg
                (lib.all (
                  s:
                  lib.all (n: builtins.match "[A-Za-z0-9._/-]+" n != null) [
                    s.repository
                    s.schedule
                    s.step
                  ]
                  && builtins.isInt s.longestSilenceHours
                  && s.longestSilenceHours > 0
                ) scheduledSteps)
                "fleetAlertRules: each of scheduledSteps must have names matching [A-Za-z0-9._/-]+, so the VALUES list needs no escape, and a positive number of hours; got ${builtins.toJSON scheduledSteps}";
              lib.concatStringsSep " " [
                "SELECT d.repository, d.schedule, d.step, concat('the scheduled step ', d.step, CASE WHEN n.at IS NULL THEN ' has never ended a run'"
                "ELSE concat(' last ended a run at ', ${newYork "n.at"}) END, '; more than ', CAST(d.hours AS STRING), ' h without one is too long. Its runs: ${nixbotBuildUrl}', d.repository, '/effects?trigger=schedule') AS value"
                "FROM (VALUES ${
                  lib.concatMapStringsSep ", " (
                    s: "('${s.repository}', '${s.schedule}', '${s.step}', ${toString s.longestSilenceHours})"
                  ) scheduledSteps
                }) AS d (repository, schedule, step, hours)"
                "LEFT JOIN (SELECT CAST(project AS STRING) AS project, CAST(schedule AS STRING) AS schedule, CAST(step AS STRING) AS step, max(ts) AS at FROM scheduled_run GROUP BY 1, 2, 3) AS n"
                "ON n.project = d.repository AND n.schedule = d.schedule AND n.step = d.step"
                "WHERE n.at IS NULL OR date_part('epoch', now()) - date_part('epoch', n.at) > d.hours * 3600"
              ];
            for = "10m";
            severity = "warning";
            annotations = {
              summary = "The scheduled nixbot step below, of the repository below, has not finished a run within its maximum interval, so its work or monitoring is not being done. nixbot may be stopped, or the repository disabled in nixbot; the step may have been renamed or removed; or its results may not reach the alert evaluator. Check its runs first. If new runs are listed there, check on magnetite: sudo systemctl status opentelemetry-collector. If the step was renamed or removed on purpose, update its entry in modules/lib/scheduled-steps.nix and deploy magnetite";
              resolved = "The scheduled step below has finished a run again";
            };
          }
        ]
      );

      # What web-reach-probe on cinnabar gets from each web service as a
      # visitor, and as a stranger from each mesh-only one
      # (flake.modules.nixos.web-reach-probe). A stranger's way that got no
      # answer is MeshServiceUnproven's, never a refusal.
      webReachRules = map rule (
        [
          # A release keeps a site away for less than two minutes and nginx for
          # less than four.
          {
            alert = "WebSiteUnreachable";
            subjectPrivate = false;
            endsByClock = null;
            expr = "max by (host_name, site) (vanixiets_web_visit_success) == 0";
            for = "5m";
            severity = "critical";
            annotations = {
              summary = "Visitors have not been able to load the site below for 5 min; if its name begins with auth or accounts, people cannot sign in to the apps either. cinnabar requests one of its pages every minute as a visitor would, and got no response, an invalid certificate, a status other than 200 or a page without the expected text. To see which, run on cinnabar: sudo journalctl -u web-reach-probe -n 30 --no-pager. If several sites are named, check nginx on magnetite first: systemctl status nginx. If only one is, check the service behind it. sciexp.internal and scientistexperience.net go through Caddy on cinnabar first: systemctl status caddy";
              resolved = "Visitors can load the site below again";
            };
            presence = [ (presence [ "cinnabar" ] "vanixiets_web_visit_success") ];
          }
          # The numbers are those of a moving hour, so the alert ends when
          # somebody gets in or when nobody has tried for an hour. Three, because
          # one person's wrong key is no fault of the server.
          {
            alert = "SignInRefusesEverybody";
            subjectPrivate = false;
            endsByClock = null;
            expr = "max by (host_name, server) (vanixiets_sign_in_last_hour{outcome=\"refused\"}) >= 3 unless on (host_name, server) max by (host_name, server) (vanixiets_sign_in_last_hour{outcome=\"worked\"}) > 0";
            for = "0s";
            severity = "warning";
            annotations = {
              summary = "The sign-in server below has refused at least 3 sign-ins within the last hour and let nobody in; the value is the refusals in its journal. Try to sign in there yourself: if that works, somebody has a wrong passkey or password. If not, its journal on magnetite says why";
              resolved = "The sign-in server below has let somebody in, or nobody has been refused there within the last hour";
            };
            presence = [ (presence [ "magnetite" ] "vanixiets_sign_in_last_hour") ];
          }
          # A certificate is renewed when a third of its time is left, 30 days
          # of 90, so one with 14 days left has missed its renewal.
          {
            alert = "WebCertificateEnding";
            subjectPrivate = false;
            endsByClock = null;
            expr = "ceil((max by (host_name, site) (vanixiets_web_certificate_expiry_timestamp_seconds) - time()) / 86400) <= 14";
            for = "10m";
            severity = "warning";
            annotations = {
              summary = "The certificate of the site below ends within 14 days and has not been renewed; the value is the days left. After that, browsers refuse the site. On magnetite, sudo journalctl -u acme-order-renew-<site> -n 50 --no-pager says why; often the site's public DNS record or port 80 is at fault. sudo systemctl start acme-order-renew-<site> tries again";
              resolved = "The site below has a new certificate";
            };
            presence = [ (presence [ "cinnabar" ] "vanixiets_web_certificate_expiry_timestamp_seconds") ];
          }
        ]
        ++ lib.optionals (meshWebServices != { }) [
          {
            alert = "MeshServiceOpen";
            subjectPrivate = false;
            endsByClock = null;
            expr = ''max by (host_name, site) (vanixiets_web_reach{way=~"ipv4|ipv6",answer="served"}) == 1 or max by (host_name, site) (vanixiets_web_reach_record{record="other"}) == 1'';
            for = "2m";
            severity = "critical";
            annotations.summary = "A web service that is meant only for our private network responded to a client outside it, or its public DNS record names an address other than its server's, for example a Cloudflare proxy, which hides the client's address from the server. Compare flake.fleet.webServices with the server's nginx configuration and with the site's DNS record";
            presence = map (presence [ "cinnabar" ]) [
              "vanixiets_web_reach"
              "vanixiets_web_reach_record"
            ];
          }
          {
            alert = "MeshServiceUnproven";
            subjectPrivate = false;
            endsByClock = null;
            # A site that visitors do not get is WebSiteUnreachable's.
            expr =
              let
                visited = "unless on (host_name, site) vanixiets_web_visit_success == 0";
              in
              ''max by (host_name, site) (vanixiets_web_reach{answer="none"}) == 1 ${visited} or max by (host_name, site) (vanixiets_web_reach_record{record="none"}) == 1 ${visited}'';
            for = "15m";
            severity = "warning";
            annotations.summary = "For 15 min the probe could not check whether a web service for our private network blocks clients outside it: a public address of its server gave no HTTP response, or its public DNS record could not be read. An outage of the public DNS resolvers looks the same. To see which, read /run/node-exporter-textfile/web-reach.prom on cinnabar. In the lines for the site, vanixiets_web_reach with the answer none and the value 1 means no HTTP response over that IP version; vanixiets_web_reach_record with the record none and the value 1 means the DNS record";
            presence = map (presence [ "cinnabar" ]) [
              "vanixiets_web_visit_success"
              "vanixiets_web_reach"
              "vanixiets_web_reach_record"
            ];
          }
        ]
      );
      # What each web app says of itself in the database `app`.
      appRules = map rule (
        lib.concatMap
          (
            {
              app,
              name,
              whyNot ? "Its journal says why not",
            }:
            [
              # A start takes seconds and a deploy less than a minute, so 10 min
              # without a report is no restart. An alert lasts while the last report
              # is stored, 30 days.
              {
                alert = "${name}Silent";
                subjectPrivate = false;
                endsByClock = null;
                database = "app";
                language = "sql";
                tableMayBeAbsent = true;
                expr = appSilent app "production" "10 minutes";
                for = "0s";
                severity = "critical";
                annotations = {
                  summary = "The production instance of ${app} has sent no metrics for more than 10 min. It sends them every minute, even without visitors, so either it has stopped or its metrics do not arrive. On magnetite, systemctl status ${app}-main shows whether it runs. ${whyNot}: sudo journalctl -u ${app}-main -n 100 --no-pager. If it runs, check the collector: systemctl status opentelemetry-collector";
                  resolved = "The production instance of ${app} sends metrics again";
                };
              }
              # The share alone would fire on one failed request at night, so five
              # are asked for.
              (
                let
                  lookback = "10m";
                in
                {
                  alert = "${name}Failing";
                  subjectPrivate = false;
                  endsByClock = lookback;
                  database = "app";
                  language = "sql";
                  tableMayBeAbsent = true;
                  expr = lib.concatStringsSep " " [
                    "SELECT '${appHost}' AS host_name, concat(CAST(CAST(errors AS BIGINT) AS STRING), ' of ', CAST(CAST(requests AS BIGINT) AS STRING), ' requests failed in the last 10 min, ', CAST(round(100.0 * errors / requests, 1) AS STRING), '%') AS value"
                    "FROM (SELECT sum(requests) AS requests, sum(CASE WHEN status LIKE '5%' THEN requests ELSE 0.0 END) AS errors FROM ${
                      appGrown app "production" "10 minutes"
                    } WHERE http_route NOT LIKE '/health%') AS counted"
                    "WHERE errors >= 5 AND errors > 0.02 * requests"
                  ];
                  for = "0s";
                  severity = "warning";
                  annotations = {
                    summary = "Requests to the production instance of ${app} fail: in the last 10 min at least 5 requests, and more than 2 % of all, got a server error from ${app} itself (HTTP status 500 or higher). Health checks are not counted. The dashboard \"${app}\" shows the error rate by build: https://obs.scientistexperience.net/projects/fleet/dashboards/${app}?var-environment=production. If the errors began with the newest build, revert the newest commit on orbifold's main that puts a build of ${app} into production (git log --grep='${app} .*production'); its message says whether the data has to be put back too";
                    resolved = "In the last 10 min fewer than 5 requests to the production instance of ${app} failed, or no more than 2 % of them. This is also the case without any visitors, so check the dashboard \"${app}\" before you consider the problem fixed";
                  };
                }
              )
              {
                alert = "${name}StagingSilent";
                subjectPrivate = false;
                endsByClock = null;
                audience = "agents";
                database = "app";
                language = "sql";
                tableMayBeAbsent = true;
                expr = appSilent app "staging" "30 minutes";
                for = "0s";
                severity = "warning";
                annotations = {
                  summary = "The staging instance of ${app} has sent no metrics for more than 30 min. It sends them every minute, even without visitors, so either it has stopped or its metrics do not arrive. It holds only test data, so no user data is at risk. On magnetite, systemctl status ${app}-stage shows whether it runs, and if not, sudo journalctl -u ${app}-stage -n 100 --no-pager shows why. If it runs, check the collector: systemctl status opentelemetry-collector";
                  resolved = "The staging instance of ${app} sends metrics again";
                };
              }
            ]
          )
          [
            {
              app = "ironstar";
              name = "Ironstar";
              whyNot = "If a new version is waiting or rejects the database, its journal names the command to run";
            }
            {
              app = "totum";
              name = "Totum";
            }
          ]
      );

      table = rules ++ scheduledStepRules ++ webReachRules ++ appRules;

      seconds =
        duration:
        let
          m = builtins.match "([0-9]+)([smh])" duration;
        in
        assert lib.assertMsg (
          m != null
        ) "fleetAlertRules: `for` must be <n>s, <n>m or <n>h, got ${duration}";
        lib.toInt (builtins.head m)
        * {
          s = 1;
          m = 60;
          h = 3600;
        }
        .${builtins.elemAt m 1};

      promRule = r: {
        inherit (r)
          alert
          expr
          for
          annotations
          ;
        labels.severity = r.severity;
      };
      deployed =
        assert lib.assertMsg (lib.all (n: lib.any (r: r.alert == n) table)
          withdrawn
        ) "fleetAlertRules: every withdrawn name must name a rule; got ${builtins.toJSON withdrawn}";
        builtins.filter (r: !builtins.elem r.alert withdrawn) table;
    in
    {
      rules = table;
      inherit mayBeAbsent declaredLoginsPlaceholder declaredAttachesPlaceholder;
      inherit rule;
      # The alerts whose beginning has a row in alert_event. The evaluator
      # looks for its open alerts for agents among them.
      recordedQuery = ''SELECT "rule", coalesce("instance", ''') AS "instance", CAST("ts" AS BIGINT) / 1000000 AS "value" FROM "alert_event" WHERE "state" = 'fired' AND now() - INTERVAL '1 day' <= "ts"'';
      json = builtins.toJSON (
        map (
          r:
          r
          // {
            for = seconds r.for;
          }
          // lib.optionalAttrs (r ? tellPersonAfter) { tellPersonAfter = seconds r.tellPersonAfter; }
        ) deployed
      );
      yaml = builtins.toJSON {
        groups = [
          {
            name = "fleet-alert";
            rules = map promRule (builtins.filter (r: r ? expr && r.language == "promql") deployed);
          }
        ];
      };
    };
}
