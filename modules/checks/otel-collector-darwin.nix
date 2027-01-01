# checks.x86_64-linux.otel-collector-darwin: the darwin agent's and
# otelcol-process's configurations, rendered by flake.lib.otelCollectorDarwin
# from flake.lib data only. They are judged by R3.1's darwin clauses
# (ADR-003:240) and validated by the root pin's otelcol-contrib, the package
# stibnite runs: validation reads component configuration, not the platform.
#
# Later cases run:
#   - the probe's parser over launchctl, smartctl, sysctl and vm_stat output
#     recorded on stibnite at macOS 26.7.1 and over composed ps listings;
#   - the NixOS nix-daemon probe over the same ps parser with a stubbed
#     systemctl;
#   - the notifier wrapper over a recording ntfy-send;
#   - otelcol-process's processors over process points.
#
# Each
# clause names its two value sources; each mutant changes
# one input and runs only its own clause or case, printed as
# `mutant <name> rejected: <case>`. Relations within one host are the darwin
# fragment's assertions, not clauses here. Stubbed packages enter as
# `pkgs // { … }`, never pkgs.extend, which re-evaluates nixpkgs (design D13).
{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      pki = self.lib.otelTestPki pkgs;
      # The keep-list a host whose daemons all match SC's globs renders with.
      renderArgs = {
        hostName = "stibnite";
        certFile = "${pki}/agent.crt";
        keyFile = "${pki}/agent.key";
        caFile = "${pki}/ca.crt";
        fleetExecutables = lib.unique (
          builtins.attrValues self.lib.otelCollectorSchema.process.darwinFleetExecutables
        );
        comin = false;
        nixGrpcDaemonMetrics = null;
      };
      render = args: self.lib.otelCollectorDarwin (renderArgs // args);

      # A library file with the line after `# mutant: <name>` changed from
      # `from` to `to`, imported as the flake-parts module it is (as
      # modules/checks/otel-envelope.nix does for the envelope).
      mutatedLib =
        file: name: from: to:
        let
          source = builtins.readFile file;
          marker = "# mutant: ${name}\n";
          parts = builtins.split marker source;
          line = builtins.head (lib.splitString "\n" (builtins.elemAt parts 2));
          marked = builtins.length parts == 3 && lib.hasInfix from line;
          mutated =
            builtins.replaceStrings
              [ (marker + line) ]
              [
                (marker + builtins.replaceStrings [ from ] [ to ] line)
              ]
              source;
        in
        assert lib.assertMsg marked "mutant ${name}: the line after its marker does not hold ${from}";
        (import (builtins.toFile "${name}.nix" mutated) {
          inherit lib;
          config.flake.lib = self.lib;
        }).flake.lib;

      input = {
        r = render { };
        # Source A of the exporter clause: magnetite's mesh address computed
        # outside Nix, not from the registry the renderer reads:
        #   printf %s magnetite | sha256sum | cut -c1-16   # 9f1b28b8f5893944
        ingressAddress = "fd09:836d:82f8:3d7d:9f1b:28b8:f589:3944";
        # Compared with their store-path context discarded: lib.hasInfix
        # matches by regular expression, which rejects a string with context.
        credentialPaths = map builtins.unsafeDiscardStringContext [
          "${pki}/agent.crt"
          "${pki}/agent.key"
          "${pki}/ca.crt"
          "/run/secrets"
        ];
        # stibnite's evaluated daemon labels on 2026-11-05 (tasks.md 1.2), the
        # fragment's five, and a decoy that matches only if a dot is unescaped.
        daemonLabels = [
          "org.nixos.activate-system"
          "org.nixos.dnscrypt-pin-dns"
          "org.nixos.dnscrypt-proxy"
          "org.nixos.harmonia-gc"
          "org.nixos.nix-cleanup-gcroots"
          "org.nixos.nix-daemon"
          "org.nixos.nix-grpc-client-identity"
          "org.nixos.nix-grpc-daemon"
          "org.nixos.omnigent-host-cameron"
          "org.nixos.sops-install-secrets"
          "org.nixos.otelcol"
          "org.nixos.otelcol-process"
          "org.nixos.otel-host-probe"
          "org.nixos.otel-envelope"
          "org.nixos.prometheus-node-exporter"
          "orgXnixosXnix-daemon"
        ];
        probeLabels = self.lib.otelHostProbeLabels;
        inherit (self.lib.otelCollectorSchema) launchdLabels;
        # Source of commitTitleJobReported: stibnite's evaluated job.
        titleJob =
          self.darwinConfigurations.stibnite.config.launchd.daemons.commit-title-record.serviceConfig;
        # Source A of the envelope clauses: stibnite's evaluated fragment,
        # whose limiter and C5 values are literals there, not in flake.lib.
        fragment = {
          inherit (self.darwinConfigurations.stibnite.config.vanixiets.otelCollector.darwin)
            agentSettings
            processSettings
            envelopeMemoryLimits
            agentSessionEnvelopeMemoryLimits
            ;
          # nix-darwin leaves EnvironmentVariables null without `environment`.
          processEnvironment =
            lib.defaultTo { }
              self.darwinConfigurations.stibnite.config.launchd.daemons.otelcol-process.serviceConfig.EnvironmentVariables;
        };
        # Source of agentSessionEqualsPyrite and the queue and scrape clauses:
        # stibnite's evaluated agent-session daemon settings.
        stibniteAgentSession =
          self.darwinConfigurations.stibnite.config.vanixiets.otelCollector.agentSessionSettings;
        stibniteLangfuse = self.lib.observabilityHosts.stibnite.langfuse;
        # Source of nixGrpcDaemonScrape: stibnite's evaluated nix-grpc-daemon
        # metrics listener.
        stibniteGrpcMetrics =
          self.darwinConfigurations.stibnite.config.services.nix-grpc-daemon.metricsListen;
      };
      # The same with flake.lib.sendToLangfuse on, whatever its value, so that
      # the clauses on Langfuse and the mutants judge that path while nothing
      # is sent. `input` is judged as the switch stands.
      sendingInput =
        let
          inherit (self.lib.observabilityHostsSendingToLangfuse.stibnite) langfuse;
          otelCollector =
            (self.darwinConfigurations.stibnite.extendModules {
              modules = [ { vanixiets.otelCollector.langfuse = lib.mkForce langfuse; } ];
            }).config.vanixiets.otelCollector;
        in
        input
        // {
          r = render { inherit langfuse; };
          fragment = input.fragment // {
            inherit (otelCollector.darwin) agentSettings;
          };
          stibniteAgentSession = otelCollector.agentSessionSettings;
          stibniteLangfuse = langfuse;
        };

      # An agent-session collector's settings with what may differ by host
      # replaced by placeholders: the host name, TLS and Langfuse key file
      # paths, the queue directory, queue sizes and the telemetry port
      # (darwin-agent-session-telemetry design D12). Everything else, every
      # processor, statement, pipeline and exporter, must be equal.
      normaliseAgentSession =
        hostName: s:
        let
          exporter =
            e:
            lib.recursiveUpdate e (
              # Only the TLS keys the exporter has, so one missing on either
              # side (no CA, no client certificate) still differs.
              lib.optionalAttrs (e ? tls) {
                tls = lib.intersectAttrs e.tls {
                  ca_file = "@CA@";
                  cert_file = "@CERT@";
                  key_file = "@KEY@";
                };
              }
              // lib.optionalAttrs (e ? sending_queue.queue_size) { sending_queue.queue_size = 0; }
            );
          normalised = s // {
            extensions = lib.recursiveUpdate s.extensions (
              {
                file_storage.directory = "@QUEUE@";
              }
              // lib.optionalAttrs (s.extensions ? "basicauth/langfuse") {
                "basicauth/langfuse".client_auth = {
                  username_file = "@LANGFUSE_PUBLIC@";
                  password_file = "@LANGFUSE_SECRET@";
                };
              }
            );
            exporters = lib.mapAttrs (_: exporter) s.exporters;
            service = s.service // {
              telemetry = s.service.telemetry // {
                metrics = s.service.telemetry.metrics // {
                  readers = map (
                    r: lib.recursiveUpdate r { pull.exporter.prometheus.port = 0; }
                  ) s.service.telemetry.metrics.readers;
                };
              };
            };
          };
        in
        builtins.replaceStrings [ (builtins.toJSON hostName) ] [ ''"@HOST@"'' ] (
          builtins.unsafeDiscardStringContext (builtins.toJSON normalised)
        );

      isLoopback =
        s:
        builtins.match "(https?://)?(127\\.[0-9]+\\.[0-9]+\\.[0-9]+|\\[::1]|localhost)(:[0-9]+)?(/.*)?" s
        != null;

      # Every `endpoint` string anywhere under a component section.
      collectEndpoints =
        value:
        if builtins.isAttrs value then
          lib.concatLists (
            lib.mapAttrsToList (
              name: inner:
              if name == "endpoint" && builtins.isString inner then [ inner ] else collectEndpoints inner
            ) value
          )
        else if builtins.isList value then
          lib.concatMap collectEndpoints value
        else
          [ ];

      # ADR-004:89's six identity attributes, typed here from the decision
      # record, not read from the renderer.
      identity = [
        "process.pid"
        "process.parent_pid"
        "process.command"
        "process.command_line"
        "process.executable.path"
        "process.owner"
      ];

      # Whether the fragment reads the file, keeps exactly the table's columns
      # and sends the lines to that table through a pipeline of their own.
      recordFileShipped =
        i: name: table: file:
        let
          a = i.fragment.agentSettings;
          receiver = a.receivers."file_log/${name}" or { };
          columns = map (c: c.name) self.lib.otelCollectorSchema.devloop.tables.${table}.columns;
        in
        (receiver.include or null) == [ file ]
        && builtins.elem (self.lib.devloopCollection.keepAttributes columns) (receiver.operators or [ ])
        && (a.service.pipelines."logs/devloop-${table}".receivers or null) == [ "file_log/${name}" ]
        && builtins.elem {
          key = "vanixiets.table";
          value = table;
          action = "upsert";
        } (a.processors."resource/devloop-${table}".attributes or [ ]);

      # Value sources, per clause:
      #   - nodeTextfileOnLoopback: the renderer's `node` against ADR-003 item
      #     23's flags typed here;
      #   - processIdentityOff: the rendered scraper against ADR-004:89's list;
      #   - processNoListenerNoCredential: the rendered otelcol-process
      #     configuration against the telemetry level read from the collector's
      #     service module v0.155.0 (otelconftelemetry/metrics.go:28-30) and
      #     the credential paths this check passes in;
      #   - strictIncludes: the rendered scrapers against ADR-003 item 21 and
      #     ADR-004:100;
      #   - loopbackButIngress: the rendered endpoints against the loopback
      #     pattern and against the address in vars/, where the renderer reads
      #     flake.lib.hosts;
      #   - probeLabelsSelected: flake.lib.otelHostProbeLabels over
      #     schema.nix's launchdLabels and the fixture labels, against
      #     ADR-004:121's selection;
      #   - limitersAsDeclared and c5LimitsAsDeclared: stibnite's evaluated
      #     fragment against ADR-003 item 8 and its darwin envelope (:227-228),
      #     typed here;
      #   - otlpFeedsHostOnly: the fragment's agent pipelines against ADR-003
      #     item 22's routing of otelcol-process's points.
      clauses = i: {
        nodeTextfileOnLoopback =
          i.r.node.listenAddress == "127.0.0.1"
          && i.r.node.port == 9100
          &&
            i.r.node.extraFlags == [
              "--collector.disable-defaults"
              "--collector.textfile"
              "--collector.textfile.directory=/var/lib/prometheus-node-exporter/textfile"
            ];
        processIdentityOff =
          let
            a = i.r.process.receivers."host_metrics/process".scrapers.process.resource_attributes;
          in
          lib.all (n: (a.${n}.enabled or true) == false) identity
          && lib.all (n: builtins.elem n identity || (a.${n}.enabled or false) == false) (
            builtins.attrNames a
          );
        processNoListenerNoCredential =
          collectEndpoints i.r.process.receivers == [ ]
          && (i.r.process.service.telemetry.metrics.level or null) == "none"
          && !(i.r.process.service.telemetry.metrics ? readers)
          && lib.all (
            p: !(lib.hasInfix p (builtins.unsafeDiscardStringContext (builtins.toJSON i.r.process)))
          ) i.credentialPaths
          && i.r.process.exporters."otlp_http/agent".endpoint == "http://127.0.0.1:4319";
        strictIncludes =
          let
            s = i.r.agent.receivers."host_metrics/memory".scrapers;
          in
          s.disk.include == {
            devices = [ "disk0" ];
            match_type = "strict";
          }
          && s.disk.metrics."system.disk.io_time".enabled == false
          && s.disk.metrics."system.disk.pending_operations".enabled == false
          &&
            s.filesystem.include_mount_points == {
              mount_points = [ "/System/Volumes/Data" ];
              match_type = "strict";
            }
          && !(s ? paging)
          && !(i.r.agent.receivers ? systemd);
        loopbackButIngress =
          lib.all isLoopback (
            collectEndpoints i.r.agent.receivers
            ++ lib.concatMap (
              j: lib.concatMap (c: c.targets) j.static_configs
            ) i.r.agent.receivers.prometheus.config.scrape_configs
            ++ map (r: "${r.pull.exporter.prometheus.host}") i.r.agent.service.telemetry.metrics.readers
          )
          && lib.all (n: i.r.agent.exporters.${n}.endpoint == "https://[${i.ingressAddress}]:4318") [
            "otlp_http/ingress"
            "otlp_http/ingress-logs"
          ]
          &&
            builtins.attrNames i.r.agent.exporters == [
              "otlp_http/ingress"
              "otlp_http/ingress-logs"
            ];
        probeLabelsSelected =
          lib.sort lib.lessThan (
            i.probeLabels {
              inherit (self.lib.otelCollectorSchema) launchdLabels;
              inherit (i) daemonLabels;
            }
          ) == lib.sort lib.lessThan [
            "org.nixos.dnscrypt-proxy"
            "org.nixos.harmonia-gc"
            "org.nixos.nix-cleanup-gcroots"
            "org.nixos.nix-daemon"
            "org.nixos.nix-grpc-daemon"
            "org.nixos.omnigent-host-cameron"
            "org.nixos.otelcol"
            "org.nixos.otelcol-process"
            "org.nixos.otel-envelope"
            "org.nixos.prometheus-node-exporter"
            "org.nixos.sops-install-secrets"
          ];
        # The probe's four memory series, typed here from the interface
        # spec, against the keep rule of the rendered `node` job.
        darwinMemoryKept =
          let
            node = lib.findFirst (
              j: j.job_name == "node"
            ) null i.r.agent.receivers.prometheus.config.scrape_configs;
            kept =
              name:
              lib.any (c: c.action == "keep" && builtins.match c.regex name != null) node.metric_relabel_configs;
          in
          lib.all kept [
            "vanixiets_memory_pressure_level"
            "vanixiets_swapouts_total"
            "vanixiets_compressor_bytes"
            "vanixiets_swap_used_bytes"
          ];
        # The probe's nix-daemon series, typed here from the stale-worker
        # report's proposal, against the same keep rule.
        darwinNixDaemonKept =
          let
            node = lib.findFirst (
              j: j.job_name == "node"
            ) null i.r.agent.receivers.prometheus.config.scrape_configs;
          in
          lib.any (
            c: c.action == "keep" && builtins.match c.regex "nix_daemon_busy_worker_age_seconds" != null
          ) node.metric_relabel_configs;
        darwinActivationKept =
          let
            node = lib.findFirst (
              j: j.job_name == "node"
            ) null i.r.agent.receivers.prometheus.config.scrape_configs;
          in
          lib.any (
            c: c.action == "keep" && builtins.match c.regex "vanixiets_activation_timestamp_seconds" != null
          ) node.metric_relabel_configs;
        limitersAsDeclared =
          let
            limiter = mibs: {
              check_interval = "1s";
              limit_mib = builtins.elemAt mibs 0;
              spike_limit_mib = builtins.elemAt mibs 1;
            };
            leads =
              s:
              lib.all (p: builtins.head p.processors == "memory_limiter") (
                builtins.attrValues s.service.pipelines
              );
          in
          i.fragment.agentSettings.processors.memory_limiter == limiter [
            150
            30
          ]
          &&
            i.fragment.processSettings.processors.memory_limiter == limiter [
              64
              16
            ]
          && leads i.fragment.agentSettings
          && leads i.fragment.processSettings;
        c5LimitsAsDeclared =
          i.fragment.envelopeMemoryLimits == {
            "org.nixos.otelcol" = 256 * 1024 * 1024;
            "org.nixos.otelcol-process" = 128 * 1024 * 1024;
          };
        # F67: otelcol-process's Go runtime bounded below C5's limit less
        # the footprint GOMEMLIMIT cannot reduce, 44 MiB typed here from
        # stibnite's `footprint` on 2026-11-19 (41 MB dirty __DATA_CONST,
        # 2.3 MB __DATA, 0.9 MB page table; the fragment's comment).
        processGoMemLimit =
          let
            m = builtins.match "([0-9]+)MiB" (i.fragment.processEnvironment.GOMEMLIMIT or "");
          in
          m != null
          &&
            lib.toInt (builtins.head m) * 1024 * 1024
            <= i.fragment.envelopeMemoryLimits."org.nixos.otelcol-process" - 44 * 1024 * 1024;
        otlpFeedsHostOnly =
          let
            p = i.fragment.agentSettings.service.pipelines;
          in
          builtins.elem "otlp" p."metrics/host".receivers
          && lib.all (n: !(builtins.elem "otlp" p.${n}.receivers)) (
            builtins.filter (lib.hasPrefix "logs/") (builtins.attrNames p)
          );
        # darwin-agent-session-telemetry design D2: the fleet collector's
        # receiver on 4319, typed here, and none of its pipelines, receivers
        # or exporters the agent-session collector's, so 127.0.0.1:4318 is
        # the daemon's alone and agent data never enters the fleet heap.
        fleetOffAgentPort =
          let
            a = i.fragment.agentSettings;
          in
          i.r.agent.receivers.otlp.protocols.http.endpoint == "127.0.0.1:4319"
          && a.receivers.otlp.protocols.http.endpoint == "127.0.0.1:4319"
          && !(a.receivers ? "otlp/local")
          && lib.all (n: !(lib.hasInfix "agent-session" n)) (builtins.attrNames a.service.pipelines)
          && lib.all (n: !(builtins.hasAttr n a.exporters)) (
            builtins.attrNames i.stibniteAgentSession.exporters
          );
        # design D12: stibnite's daemon runs pyrite's pipelines. Each NixOS
        # agent-telemetry host's settings are flake.lib.agentSessionCollector
        # over its host facts alone (the otel-collector agent role's assertion,
        # evaluated by checks.x86_64-linux.nixos-pyrite). The same call over
        # placeholder facts, with stibnite's Langfuse flag, must therefore equal
        # stibnite's settings after normaliseAgentSession replaces every fact.
        agentSessionEqualsPyrite =
          let
            host = "agent-session-placeholder";
            call =
              (self.lib.agentSessionCollector {
                hostName = host;
                caFile = "/${host}/ca.crt";
                certFile = "/${host}/otel-cert";
                keyFile = "/${host}/otel-key";
                queueDirectory = "/${host}/queue";
                langfuse =
                  if i.stibniteLangfuse then
                    {
                      publicKeyFile = "/${host}/langfuse-public-key";
                      secretKeyFile = "/${host}/langfuse-secret-key";
                    }
                  else
                    null;
              }).settings;
          in
          normaliseAgentSession "stibnite" i.stibniteAgentSession == normaliseAgentSession host call;
        # design D7: stibnite's queues, typed here, 404 MiB with Langfuse's.
        agentSessionQueues =
          let
            mib = n: n * 1024 * 1024;
            sizes = lib.mapAttrs (_: e: e.sending_queue.queue_size) i.stibniteAgentSession.exporters;
          in
          sizes == {
            "otlp_http/ingress-metrics" = mib 52;
            "otlp_http/ingress-agent" = mib 64;
            "otlp_http/ingress-traces" = mib 256;
          }
          // lib.optionalAttrs i.stibniteLangfuse { "otlp_http/langfuse" = mib 32; }
          && lib.foldl' (s: v: s + v) 0 (builtins.attrValues sizes) < mib 512;
        # design D4 and the orchestrator's D32: C5 for the daemon at 640 MiB,
        # its own envelope's only target.
        agentSessionC5 =
          i.fragment.agentSessionEnvelopeMemoryLimits == {
            "org.nixos.otel-agent-session" = 640 * 1024 * 1024;
          };
        # design D9: where stibnite's row sets langfuse, its fleet collector
        # scrapes the daemon's own telemetry listener, typed here as
        # 127.0.0.1:8890. The scrape keeps Langfuse's sent and failed span
        # counters alone without the instance id, as otel-collector-config's
        # langfuseScrape holds on NixOS. Where the row does not set langfuse
        # there is no such job.
        agentSessionScrape =
          let
            jobs = builtins.filter (
              j: j.job_name == "otelcol-agent-session"
            ) i.fragment.agentSettings.receivers.prometheus.config.scrape_configs;
            listener =
              (builtins.head i.stibniteAgentSession.service.telemetry.metrics.readers).pull.exporter.prometheus;
          in
          if !i.stibniteLangfuse then
            jobs == [ ]
          else
            builtins.length jobs == 1
            && "${listener.host}:${toString listener.port}" == "127.0.0.1:8890"
            && (builtins.head jobs).static_configs == [ { targets = [ "127.0.0.1:8890" ]; } ]
            &&
              (builtins.head jobs).metric_relabel_configs == [
                {
                  source_labels = [ "__name__" ];
                  regex = "otelcol_exporter_sent_spans|otelcol_exporter_send_failed_spans";
                  action = "keep";
                }
                {
                  source_labels = [ "exporter" ];
                  regex = "otlp_http/langfuse";
                  action = "keep";
                }
                {
                  regex = "service_instance_id";
                  action = "labeldrop";
                }
              ];
        # stibnite's fleet collector scrapes its nix-grpc-daemon's metrics
        # listener, typed here as 127.0.0.1:9464, keeping the build-stage
        # series and no others. The names are typed from nix-grpc-store
        # src/daemon/metrics.hh, not read from schema.nix.
        nixGrpcDaemonScrape =
          let
            jobs = builtins.filter (
              j: j.job_name == "nix-grpc-daemon"
            ) i.fragment.agentSettings.receivers.prometheus.config.scrape_configs;
            job = builtins.head jobs;
            kept =
              name:
              lib.any (c: c.action == "keep" && builtins.match c.regex name != null) job.metric_relabel_configs;
          in
          builtins.length jobs == 1
          && i.stibniteGrpcMetrics == "127.0.0.1:9464"
          && job.static_configs == [ { targets = [ i.stibniteGrpcMetrics ]; } ]
          && lib.all kept [
            "nix_grpc_inflight"
            "nix_grpc_phase_seconds_bucket"
            "nix_grpc_phase_seconds_sum"
            "nix_grpc_phase_seconds_count"
            "nix_grpc_nar_bytes_total"
          ]
          && !lib.any kept [
            "nix_grpc_rpcs_total"
            "nix_grpc_sched"
            "nix_grpc_lookup_seconds_bucket"
            "nix_grpc_build_info"
          ];
        # stibnite's evaluated fragment against devloopCollection's row files
        # and the schema's columns: the darwin clone tests' rows and the scores
        # of the commit titles.
        runtimeTestResultShipped =
          recordFileShipped i "runtime-test-result" "runtime_test_result"
            self.lib.devloopCollection.darwinRuntimeTestResultFile;
        commitTitleShipped =
          recordFileShipped i "commit-title" "commit_title"
            self.lib.devloopCollection.commitTitleFile;
        # The job that writes them runs as the user whose omp credentials it
        # needs, once a day, and the probe reads its label, so LaunchdJobFailed
        # reports a run that failed.
        commitTitleJobReported =
          i.titleJob.UserName == "crs58"
          && builtins.length i.titleJob.StartCalendarInterval == 1
          &&
            i.probeLabels {
              inherit (i) launchdLabels;
              daemonLabels = [ i.titleJob.Label ];
            } == [ "org.nixos.commit-title-record" ];
      };

      mutants = {
        swapUsedNotKept = {
          clause = "darwinMemoryKept";
          apply =
            i:
            lib.recursiveUpdate i {
              r.agent.receivers.prometheus.config.scrape_configs = map (
                j:
                if j.job_name == "node" then
                  j
                  // {
                    metric_relabel_configs = map (
                      c:
                      c
                      // {
                        regex = lib.concatStringsSep "|" (
                          lib.remove "vanixiets_swap_used_bytes" (lib.splitString "|" c.regex)
                        );
                      }
                    ) j.metric_relabel_configs;
                  }
                else
                  j
              ) i.r.agent.receivers.prometheus.config.scrape_configs;
            };
        };
        nodeListenEmpty = {
          clause = "nodeTextfileOnLoopback";
          apply = i: i // { r = lib.recursiveUpdate i.r { node.listenAddress = ""; }; };
        };
        seventhIdentityAttribute = {
          clause = "processIdentityOff";
          apply =
            i:
            i
            // {
              r = lib.recursiveUpdate i.r {
                process.receivers."host_metrics/process".scrapers.process.resource_attributes."process.cgroup".enabled =
                  true;
              };
            };
        };
        processEndpoint = {
          clause = "processNoListenerNoCredential";
          apply =
            i:
            i
            // {
              r = lib.recursiveUpdate i.r { process.receivers.otlp.protocols.http.endpoint = "127.0.0.1:4319"; };
            };
        };
        diskIncludeAll = {
          clause = "strictIncludes";
          apply =
            i:
            i
            // {
              r = lib.recursiveUpdate i.r {
                agent.receivers."host_metrics/memory".scrapers.disk.include = {
                  devices = [ ".*" ];
                  match_type = "regexp";
                };
              };
            };
        };
        exporterAddressOther = {
          clause = "loopbackButIngress";
          apply = i: i // { ingressAddress = "fd09:836d:82f8:3d7d:9f1b:28b8:f589:3945"; };
        };
        labelDotUnescaped = {
          clause = "probeLabelsSelected";
          apply =
            i:
            i
            // {
              probeLabels =
                (mutatedLib ../lib/otel-collector-darwin.nix "labelDotUnescaped" ''"[.]"'' ''"."'')
                .otelHostProbeLabels;
            };
        };
        agentLimiterRaised = {
          clause = "limitersAsDeclared";
          apply =
            i:
            lib.recursiveUpdate i {
              fragment.agentSettings.processors.memory_limiter.limit_mib = 151;
            };
        };
        processSpikeRaised = {
          clause = "limitersAsDeclared";
          apply =
            i:
            lib.recursiveUpdate i {
              fragment.processSettings.processors.memory_limiter.spike_limit_mib = 17;
            };
        };
        c5LimitsSwapped = {
          clause = "c5LimitsAsDeclared";
          apply =
            i:
            lib.recursiveUpdate i {
              fragment.envelopeMemoryLimits = {
                "org.nixos.otelcol" = i.fragment.envelopeMemoryLimits."org.nixos.otelcol-process";
                "org.nixos.otelcol-process" = i.fragment.envelopeMemoryLimits."org.nixos.otelcol";
              };
            };
        };
        c5AgentLimitChanged = {
          clause = "c5LimitsAsDeclared";
          apply =
            i:
            lib.recursiveUpdate i {
              fragment.envelopeMemoryLimits."org.nixos.otelcol" = 268435457;
            };
        };
        goMemLimitDropped = {
          clause = "processGoMemLimit";
          apply =
            i:
            i
            // {
              fragment = i.fragment // {
                processEnvironment = builtins.removeAttrs i.fragment.processEnvironment [ "GOMEMLIMIT" ];
              };
            };
        };
        goMemLimitAtC5 = {
          clause = "processGoMemLimit";
          apply = i: lib.recursiveUpdate i { fragment.processEnvironment.GOMEMLIMIT = "128MiB"; };
        };
        otlpFeedsLogs = {
          clause = "otlpFeedsHostOnly";
          apply =
            i:
            lib.recursiveUpdate i {
              fragment.agentSettings.service.pipelines."logs/devloop-deploy_record".receivers = [
                "file_log/deploy-record"
                "otlp"
              ];
            };
        };
        fleetReceiverOn4318 = {
          clause = "fleetOffAgentPort";
          apply =
            i:
            lib.recursiveUpdate i {
              fragment.agentSettings.receivers.otlp.protocols.http.endpoint = "127.0.0.1:4318";
            };
        };
        agentPipelineInFleet = {
          clause = "fleetOffAgentPort";
          apply =
            i:
            lib.recursiveUpdate i {
              fragment.agentSettings.service.pipelines."traces/agent-session" =
                i.stibniteAgentSession.service.pipelines."traces/agent-session";
            };
        };
        stibniteProcessorDropped = {
          clause = "agentSessionEqualsPyrite";
          apply =
            i:
            let
              s = i.stibniteAgentSession;
              dropped = "filter/agent-session-service";
            in
            i
            // {
              stibniteAgentSession = s // {
                processors = builtins.removeAttrs s.processors [ dropped ];
                service = s.service // {
                  pipelines = lib.mapAttrs (
                    _: p: p // { processors = lib.remove dropped p.processors; }
                  ) s.service.pipelines;
                };
              };
            };
        };
        # Review F3: stibnite's metrics exporter without its CA, which the
        # normaliser once filled in, must differ from pyrite's.
        stibniteCaFileDropped = {
          clause = "agentSessionEqualsPyrite";
          apply =
            i:
            let
              s = i.stibniteAgentSession;
              e = s.exporters."otlp_http/ingress-metrics";
            in
            i
            // {
              stibniteAgentSession = s // {
                exporters = s.exporters // {
                  "otlp_http/ingress-metrics" = e // {
                    tls = builtins.removeAttrs e.tls [ "ca_file" ];
                  };
                };
              };
            };
        };
        stibniteCertFileDropped = {
          clause = "agentSessionEqualsPyrite";
          apply =
            i:
            let
              s = i.stibniteAgentSession;
              e = s.exporters."otlp_http/ingress-traces";
            in
            i
            // {
              stibniteAgentSession = s // {
                exporters = s.exporters // {
                  "otlp_http/ingress-traces" = e // {
                    tls = builtins.removeAttrs e.tls [ "cert_file" ];
                  };
                };
              };
            };
        };
        stibniteSpanQueueDefault = {
          clause = "agentSessionQueues";
          apply =
            i:
            lib.recursiveUpdate i {
              stibniteAgentSession.exporters."otlp_http/ingress-traces".sending_queue.queue_size =
                44 * 1024 * 1024;
            };
        };
        agentSessionC5Raised = {
          clause = "agentSessionC5";
          apply =
            i:
            lib.recursiveUpdate i {
              fragment.agentSessionEnvelopeMemoryLimits."org.nixos.otel-agent-session" = 704 * 1024 * 1024;
            };
        };
        agentSessionScrapeWidened = {
          clause = "agentSessionScrape";
          apply =
            i:
            lib.recursiveUpdate i {
              fragment.agentSettings.receivers.prometheus.config.scrape_configs = map (
                j:
                if j.job_name == "otelcol-agent-session" then
                  j // { metric_relabel_configs = lib.drop 1 j.metric_relabel_configs; }
                else
                  j
              ) i.fragment.agentSettings.receivers.prometheus.config.scrape_configs;
            };
        };
        agentSessionScrapeMissing = {
          clause = "agentSessionScrape";
          apply =
            i:
            lib.recursiveUpdate i {
              fragment.agentSettings.receivers.prometheus.config.scrape_configs = builtins.filter (
                j: j.job_name != "otelcol-agent-session"
              ) i.fragment.agentSettings.receivers.prometheus.config.scrape_configs;
            };
        };
        nixGrpcDaemonScrapeWidened = {
          clause = "nixGrpcDaemonScrape";
          apply =
            i:
            lib.recursiveUpdate i {
              fragment.agentSettings.receivers.prometheus.config.scrape_configs = map (
                j:
                if j.job_name == "nix-grpc-daemon" then
                  j
                  // {
                    metric_relabel_configs = map (c: c // { regex = "nix_grpc_.*"; }) j.metric_relabel_configs;
                  }
                else
                  j
              ) i.fragment.agentSettings.receivers.prometheus.config.scrape_configs;
            };
        };
        nixGrpcDaemonScrapeMissing = {
          clause = "nixGrpcDaemonScrape";
          apply =
            i:
            lib.recursiveUpdate i {
              fragment.agentSettings.receivers.prometheus.config.scrape_configs = builtins.filter (
                j: j.job_name != "nix-grpc-daemon"
              ) i.fragment.agentSettings.receivers.prometheus.config.scrape_configs;
            };
        };
        commitTitleReceiverMissing = {
          clause = "commitTitleShipped";
          apply =
            i:
            lib.recursiveUpdate i {
              fragment.agentSettings.receivers."file_log/commit-title".include = [ ];
            };
        };
        commitTitleJobUnlisted = {
          clause = "commitTitleJobReported";
          apply = i: i // { launchdLabels = lib.remove "org.nixos.commit-title-record" i.launchdLabels; };
        };
        runtimeTestResultColumnDropped = {
          clause = "runtimeTestResultShipped";
          apply =
            i:
            lib.recursiveUpdate i {
              fragment.agentSettings.receivers."file_log/runtime-test-result".operators = map (
                o:
                if (o.id or null) == "keep-list" then
                  o // { fields = lib.remove "attributes.build_ms" o.fields; }
                else
                  o
              ) i.fragment.agentSettings.receivers."file_log/runtime-test-result".operators;
            };
        };
      };

      held = clauses input;
      failingOf = i: builtins.attrNames (lib.filterAttrs (_: v: !v) (clauses i));
      failing = failingOf input ++ map (c: "${c}, sending to Langfuse") (failingOf sendingInput);
      unrejected = builtins.attrNames (
        lib.filterAttrs (_: m: (clauses (m.apply sendingInput)).${m.clause}) mutants
      );
      clauseReport =
        assert lib.assertMsg (
          failing == [ ]
        ) "otel-collector-darwin: clauses fail: ${builtins.toJSON failing}";
        assert lib.assertMsg (
          unrejected == [ ]
        ) "otel-collector-darwin: mutants not rejected: ${builtins.toJSON unrejected}";
        lib.concatStrings (map (c: "ok: ${c}\n") (builtins.attrNames held))
        + lib.concatStrings (lib.mapAttrsToList (n: m: "mutant ${n} rejected: ${m.clause}\n") mutants);

      yaml = pkgs.formats.yaml { };
      agentYaml = yaml.generate "otelcol-agent.yaml" input.r.agent;
      processYaml = yaml.generate "otelcol-process.yaml" input.r.process;
      # stibnite's agent-session daemon's configuration (design D12), the
      # file the daemon runs, validated as the fleet files are; its CA is a
      # darwin store path, so its context is discarded and nothing darwin is
      # built here.
      agentSessionYaml =
        i:
        yaml.generate "otel-agent-session.yaml" (
          builtins.fromJSON (builtins.unsafeDiscardStringContext (builtins.toJSON i.stibniteAgentSession))
        );
      # The validation's negative control: an unknown key must be refused.
      badYaml = yaml.generate "otelcol-agent-bad.yaml" (
        lib.recursiveUpdate input.r.agent { exporters."otlp_http/ingress".sending_queue.queue_sizee = 1; }
      );

      # The probe over launchctl, smartctl, sysctl and vm_stat replies
      # recorded on stibnite at macOS 26.7.1, launchctl's without their
      # environment blocks. Value sources: the expected files, written by
      # hand from ADR-004:92-95, the interface spec's four memory series and
      # the recordings, against the probe's output from the same recordings.
      fixtures = ./otel-collector-darwin;
      launchctlStub = pkgs.writeShellScript "launchctl-stub" ''
        if [ "$#" != 2 ] || [ "$1" != print ]; then echo "launchctl stub: unexpected argv $*" >&2; exit 64; fi
        l=''${2#system/}
        sed '1{/^#/d}' "${fixtures}/launchctl/$l.txt"
        exit "$(cat "${fixtures}/launchctl/$l.rc")"
      '';
      smartctlStub = pkgs.writeShellScriptBin "smartctl" ''
        if [ "$*" = "-j -H -A disk0" ]; then cat ${fixtures}/smartctl-disk0.json; exit 0; fi
        echo "smartctl stub: unexpected argv $*" >&2
        exit 2
      '';
      sysctlStub =
        level:
        pkgs.writeShellScript "sysctl-stub-${level}" ''
          case "$*" in
            "-n kern.memorystatus_vm_pressure_level") sed '1{/^#/d}' "${fixtures}/memory/pressure-level-${level}.txt" ;;
            "-n vm.swapusage") cat "${fixtures}/memory/swapusage.txt" ;;
            *) echo "sysctl stub: unexpected argv $*" >&2; exit 64 ;;
          esac
        '';
      vmStatStub = pkgs.writeShellScript "vm_stat-stub" ''
        if [ "$#" != 0 ]; then echo "vm_stat stub: unexpected argv $*" >&2; exit 64; fi
        cat "${fixtures}/memory/vm_stat.txt"
      '';
      # The one ps call both nix-daemon probes make, answered from
      # ps/<listing>.txt, and systemctl's MainPID answer for the NixOS probe.
      psStub =
        listing:
        pkgs.writeShellScript "ps-stub-${listing}" ''
          if [ "$*" != ${lib.escapeShellArg self.lib.nixDaemonWorkers.psArgs} ]; then echo "ps stub: unexpected argv $*" >&2; exit 64; fi
          sed '1{/^#/d}' "${fixtures}/ps/${listing}.txt"
        '';
      systemctlStub =
        mainPid:
        pkgs.writeShellScript "systemctl-stub-${mainPid}" ''
          if [ "$*" != "show --property=MainPID --value nix-daemon.service" ]; then echo "systemctl stub: unexpected argv $*" >&2; exit 64; fi
          echo ${mainPid}
        '';
      probe =
        c:
        if c.platform or "darwin" == "nixos" then
          self.lib.nixDaemonProbe.probe pkgs {
            out = "@TEXTFILE@/nix-daemon.prom";
            systemctl = "${systemctlStub c.mainPid}";
            ps = "${psStub c.ps}";
          }
        else
          self.lib.otelHostProbe (pkgs // { smartmontools = smartctlStub; }) {
            inherit (c) labels devices;
            inherit (self.lib.otelCollectorSchema) ownerAliases;
            textfileDir = "@TEXTFILE@";
            launchctl = "${launchctlStub}";
            sysctl = "${sysctlStub (c.memory or "normal")}";
            vmStat = "${vmStatStub}";
            ps = "${psStub (c.ps or "darwin-idle")}";
            currentSystem = "@TEXTFILE@.system";
          };
      memoryCase = level: {
        labels = [ ];
        devices = [ ];
        memory = level;
        file = "memory.prom";
        expected = "memory-${level}.prom";
      };
      launchdCase = label: {
        labels = [ label ];
        devices = [ ];
        file = "launchd.prom";
        expected = "launchd-${label}.prom";
      };
      # The darwin probe reads the master's pid, 98733, from the
      # org.nixos.nix-daemon recording; the NixOS probe from systemctl.
      workersCase = listing: expected: {
        labels = [ ];
        devices = [ ];
        ps = listing;
        file = "nix-daemon.prom";
        expected = "nix-daemon-${expected}.prom";
      };
      nixosWorkersCase = mainPid: expected: {
        platform = "nixos";
        inherit mainPid;
        ps = "linux-busy";
        file = "nix-daemon.prom";
        expected = "nix-daemon-${expected}.prom";
      };
      probeCases = {
        runningJob = launchdCase "org.nixos.nix-daemon";
        exitCode78 = launchdCase "org.nixos.exit-78";
        omnigentAlias = launchdCase "org.nixos.omnigent-host-cameron" // {
          noOwnerName = true;
        };
        notLoaded = launchdCase "org.nixos.otelcol";
        idleExit = launchdCase "org.nixos.jetsam-idle";
        nonIdleNoExitCode = launchdCase "org.nixos.signal-killed";
        smartctl = {
          labels = [ ];
          devices = [ "disk0" ];
          file = "smartctl.prom";
          expected = "smartctl.prom";
        };
        activation = {
          labels = [ ];
          devices = [ ];
          file = "activation.prom";
          expected = "activation.prom";
        };
        memoryNormal = memoryCase "normal";
        memoryWarning = memoryCase "warning";
        memoryCritical = memoryCase "critical";
        workersBusy = workersCase "darwin-busy" "busy-darwin";
        workersIdle = workersCase "darwin-idle" "zero";
        workersNone = workersCase "darwin-none" "zero";
        workersUnparsed = workersCase "darwin-header" "unparsed";
        nixosWorkersBusy = nixosWorkersCase "1821" "busy-nixos";
        nixosDaemonStopped = nixosWorkersCase "0" "zero";
        renamedIntoPlace = {
          labels = [
            "org.nixos.nix-daemon"
            "org.nixos.exit-78"
            "org.nixos.omnigent-host-cameron"
            "org.nixos.otelcol"
            "org.nixos.jetsam-idle"
            "org.nixos.signal-killed"
          ];
          devices = [ "disk0" ];
          file = null;
        };
      };
      # Each replaces the line after its `# mutant: <name>` marker in the
      # built probe and runs only its case.
      probeMutants = {
        aliasDropped = {
          case = "omnigentAlias";
          to = "shown=$label";
        };
        pidWritten = {
          case = "runningJob";
          to = ''[[ $runs =~ ^[0-9]+$ ]] && echo "launchd_job_runs_total{launchd_label=\"$shown\"} $runs" >> "$tmp/runs"; echo "launchd_job_pid{launchd_label=\"$shown\"} $(field pid)" >> "$tmp/runs"'';
        };
        missingExitCodeAsZero = {
          case = "nonIdleNoExitCode";
          to = ''case $code in "(never exited)" | "") code=0 ;; *[!0-9-]* | -) code=-1 ;; esac'';
        };
        idleExitAsFailure = {
          case = "idleExit";
          to = ":";
        };
        storedInCompressor = {
          case = "memoryNormal";
          to = ''pages=$(counter "Pages stored in compressor")'';
        };
        compressorPages = {
          case = "memoryNormal";
          to = "[[ $pages =~ ^[0-9]+$ ]] && compressor=$pages";
        };
        activationOfTarget = {
          case = "activation";
          to = ''activated=$(stat -L -c %Y "$dir.system" 2>&1 || true)'';
        };
        swapInMiB = {
          case = "memoryNormal";
          to = ''swap=$(awk -v v="$used" 'BEGIN { if (v ~ /^[0-9]+([.][0-9]+)?M$/) printf "%.0f", substr(v, 1, length(v) - 1) }')'';
        };
        pressureLevelConstant = {
          case = "memoryCritical";
          to = ''emit vanixiets_memory_pressure_level gauge "The kernel's memory pressure level: 1 normal, 2 warning, 4 critical." 1'';
        };
        daysDropped = {
          case = "workersBusy";
          to = ''if (t ~ /-/) t = substr(t, index(t, "-") + 1)'';
        };
        idleWorkerCounted = {
          case = "workersIdle";
          to = "if (ppid[p] == daemon && seconds(etime[p]) > oldest) oldest = seconds(etime[p])";
        };
        stoppedDaemonMatched = {
          case = "nixosDaemonStopped";
          to = "if (daemon ~ /^[0-9]*$/)";
        };
      };
      probeBin =
        c:
        if c.platform or "darwin" == "nixos" then
          "${probe c}/bin/nix-daemon-probe"
        else
          "${probe c}/bin/otel-host-probe";
      mutateProbe =
        name: m:
        pkgs.runCommand "otel-host-probe-mutant-${name}"
          {
            nativeBuildInputs = [ pkgs.gawk ];
            # From the environment, which awk reads without escape processing.
            to = m.to;
          }
          ''
            awk -v marker='# mutant: ${name}' '
              replace { print ENVIRON["to"]; replace = 0; done = 1; next }
              index($0, marker) { replace = 1 }
              { print }
              END { exit !done }' ${probeBin probeCases.${m.case}} > $out
          '';
      # A shell function body: runs SCRIPT with @TEXTFILE@ replaced by a
      # fresh directory and judges its output; 2 when the probe itself
      # failed, so a mutant counts as rejected only by its output.
      probeCaseScript = name: c: script: ''
        d=$(mktemp -d)
        sed "s|@TEXTFILE@|$d|g" ${script} > "$d.sh"
        ln -s "$d.sh" "$d.system"
        touch -h -d @1797099960 "$d.system"
        if ! bash "$d.sh" > "$d.out" 2>&1; then cat "$d.out" >&2; echo "probe case ${name}: the probe exited non-zero" >&2; return 2; fi
        ${
          if c.file == null then
            ''[ "$(ls -A "$d" | sort | tr '\n' ' ')" = "activation.prom launchd.prom memory.prom nix-daemon.prom smartctl.prom " ] || { ls -la "$d" >&2; return 1; }''
          else
            ''
              diff -u ${fixtures}/expected/${c.expected} "$d/${c.file}" >&2 || return 1
              ${lib.optionalString (c.noOwnerName or false
              ) ''[ "$(grep -c cameron "$d/${c.file}" || true)" = 0 ] || return 1''}
            ''
        }
      '';
      probeRuns =
        lib.concatStrings (
          lib.mapAttrsToList (n: c: ''
            pc_${n}() { ${probeCaseScript n c (probeBin c)} }
            if pc_${n}; then echo "ok: ${n}"; else echo "FAIL: ${n}"; exit 1; fi
          '') probeCases
        )
        + lib.concatStrings (
          lib.mapAttrsToList (n: m: ''
            pm_${n}() { ${probeCaseScript m.case probeCases.${m.case} (mutateProbe n m)} }
            rc=0; pm_${n} 2> "$TMPDIR/mutant.err" || rc=$?
            if [ "$rc" = 1 ]; then echo "mutant ${n} rejected: ${m.case}"; grep -E '^[-+][^-+]' "$TMPDIR/mutant.err" | head -n 4 | sed 's/^/  /' || true; else cat "$TMPDIR/mutant.err"; echo "FAIL: mutant ${n} on ${m.case} returned $rc"; exit 1; fi
          '') probeMutants
        );

      # The notifier wrapper over a recording ntfy-send. Value sources: the
      # stub's log of ntfy-send calls against the notice texts typed here
      # from the failure-notice requirement (`FAILED <label> on <host>`,
      # `RESOLVED <label> on <host>`, topic fleet-alerts), and the token's
      # path this check passes against the stub's NTFY_TOKEN_FILE and argv.
      ntfyStub = pkgs.writeShellScriptBin "ntfy-send" ''
        # One line per post: the title, the topic, NTFY_TOKEN_FILE, and the argv.
        printf '%s|%s|%s|%s\n' "$1" "$2" "''${NTFY_TOKEN_FILE:-}" "$*" >> "$NTFY_STUB_LOG"
      '';
      notifyPkgs = pkgs // {
        ntfy-send = ntfyStub;
      };
      tokenFile = pkgs.writeText "alerter-token" "tk_fixture00000000000000000000000";
      wrapperArgs = {
        label = "otel-envelope";
        host = "stibnite";
        inherit tokenFile;
        # Expanded when the wrapper runs, so each case has its own directory.
        stateDir = "$NOTIFY_STATE";
        logFile = "$NOTIFY_STATE/notify.log";
      };
      wrapper = self.lib.observabilityNotifyRun notifyPkgs wrapperArgs;
      # postEveryFailure: the wait of an episode already posted removed, built with
      # minIntervalSec = 0 so the suppression interval cannot hide it.
      wrapperMutant =
        let
          source = builtins.readFile ../lib/observability-notify-run.nix;
          from = ''if [ "$state" = posted ]; then'';
          mutated =
            assert lib.assertMsg (
              builtins.length (builtins.split (lib.escapeRegex from) source) == 3
            ) "postEveryFailure: the replaced text must occur exactly once";
            import
              (builtins.toFile "observability-notify-run-postEveryFailure.nix" (
                builtins.replaceStrings [ from ] [ "if false; then" ] source
              ))
              {
                inherit lib;
                config.flake.lib = self.lib;
              };
        in
        mutated.flake.lib.observabilityNotifyRun notifyPkgs (wrapperArgs // { minIntervalSec = 0; });
      titles = ''cut -d'|' -f1 "$NTFY_STUB_LOG" | tr '\n' ';' '';
      wrapperCases = {
        passFailFailPass = {
          runs = [
            "true"
            "false"
            "false"
            "true"
          ];
          judge = ''
            [ "$(${titles})" = "FAILED otel-envelope on stibnite;RESOLVED otel-envelope on stibnite;" ] || return 1
            [ "$(cut -d'|' -f2 "$NTFY_STUB_LOG" | sort -u)" = fleet-alerts ] || return 1
            [ "$(wc -l < "$NOTIFY_STATE/notify.log")" = 1 ] && grep -qE '^[0-9]+ otel-envelope stibnite$' "$NOTIFY_STATE/notify.log" || return 1
          '';
        };
        secondEpisodeInsideInterval = {
          runs = [
            "false"
            "true"
            "false"
            "true"
          ];
          judge = ''[ "$(${titles})" = "FAILED otel-envelope on stibnite;RESOLVED otel-envelope on stibnite;" ] || return 1'';
        };
        firstRunFails = {
          runs = [ "false" ];
          judge = ''[ "$(${titles})" = "FAILED otel-envelope on stibnite;" ] || return 1'';
        };
        tokenAsFile = {
          runs = [ "false" ];
          judge = ''
            [ "$(cut -d'|' -f3 "$NTFY_STUB_LOG" | sort -u)" = ${tokenFile} ] || return 1
            ! cut -d'|' -f4 "$NTFY_STUB_LOG" | grep -q tk_fixture || return 1
          '';
        };
        exitCodeKept = {
          runs = [ ];
          judge = ''
            rc=0; "$WRAPPER" -- sh -c 'exit 3' || rc=$?
            [ "$rc" = 3 ] || return 1
            "$WRAPPER" -- true || return 1
          '';
        };
      };
      wrapperCaseScript = c: ''
        NOTIFY_STATE=$(mktemp -d); NTFY_STUB_LOG=$(mktemp); export NOTIFY_STATE NTFY_STUB_LOG
        ${lib.concatMapStrings (r: "\"$WRAPPER\" -- ${r} || true\n") c.runs}
        ${c.judge}
      '';
      wrapperRuns = ''
        WRAPPER=${lib.getExe wrapper}
        ${lib.concatStrings (
          lib.mapAttrsToList (n: c: ''
            wc_${n}() { ${wrapperCaseScript c} }
            if wc_${n}; then echo "ok: ${n}"; else echo "FAIL: ${n}"; cat "$NTFY_STUB_LOG"; exit 1; fi
          '') wrapperCases
        )}
        WRAPPER=${lib.getExe wrapperMutant}
        wm() { ${wrapperCaseScript wrapperCases.passFailFailPass} }
        if wm; then echo "FAIL: mutant postEveryFailure survived passFailFailPass"; exit 1; fi
        echo "mutant postEveryFailure rejected: passFailFailPass"
        echo "  posts: $(${titles})"
      '';

      # otelcol-process's processors run by the root pin's collector over
      # recorded-shape points, between an otlpjsonfile receiver and a file
      # exporter. Value sources: the fixture's three executables, typed with
      # their outcome from the keep-list's purpose (a fleet executable below
      # the floor kept, any other below it dropped, one above it kept),
      # against the names the collector writes. keepListIgnored renders the
      # filter without the keep-list and runs only this case.
      filterYaml =
        r:
        yaml.generate "otelcol-process-filter.yaml" (
          r.process
          // {
            receivers.otlpjsonfile = {
              include = [ "@DIR@/in/*.json" ];
              start_at = "beginning";
            };
            exporters.file.path = "@DIR@/out.json";
            service = r.process.service // {
              pipelines."metrics/process" = r.process.service.pipelines."metrics/process" // {
                receivers = [ "otlpjsonfile" ];
                exporters = [ "file" ];
              };
            };
          }
        );
      keepListMutant =
        (mutatedLib ../lib/otel-collector-darwin.nix "keepListIgnored" "spared fleetExecutables"
          "spared [ ]"
        ).otelCollectorDarwin
          renderArgs;
      # A shell function body: 0 when exactly the expected names pass, 1 when
      # others do, 2 when the collector wrote nothing.
      filterCaseScript = config: ''
        d=$(mktemp -d); mkdir "$d/in"
        cp ${fixtures}/process-memory.json "$d/in/"
        sed "s|@DIR@|$d|g" ${config} > "$d/c.yaml"
        otelcol-contrib --config "$d/c.yaml" > "$d/log" 2>&1 &
        pid=$!
        for _ in $(seq 60); do [ -s "$d/out.json" ] && break; sleep 0.5; done
        kill "$pid"; wait "$pid" || true
        if [ ! -s "$d/out.json" ]; then cat "$d/log" >&2; echo "filter case: the collector wrote nothing" >&2; return 2; fi
        got=$(jq -r '.resourceMetrics[] | select([.scopeMetrics[]?.metrics[]?.sum.dataPoints[]?] | length > 0) | .resource.attributes[] | select(.key == "process.executable.name") | .value.stringValue' "$d/out.json" | sort -u | tr '\n' ' ')
        echo "  stored: $got" >&2
        [ "$got" = "otelcol-contrib zen " ]
      '';
      filterRuns = ''
        fc() { ${filterCaseScript (filterYaml input.r)} }
        if fc 2> "$TMPDIR/fc.err"; then echo "ok: fleetKeptBelowFloor"; cat "$TMPDIR/fc.err"; else cat "$TMPDIR/fc.err"; echo "FAIL: fleetKeptBelowFloor"; exit 1; fi
        fm() { ${filterCaseScript (filterYaml keepListMutant)} }
        rc=0; fm 2> "$TMPDIR/fm.err" || rc=$?
        if [ "$rc" = 1 ]; then echo "mutant keepListIgnored rejected: fleetKeptBelowFloor"; cat "$TMPDIR/fm.err"; else cat "$TMPDIR/fm.err"; echo "FAIL: mutant keepListIgnored on fleetKeptBelowFloor returned $rc"; exit 1; fi
      '';
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        otel-collector-darwin.class = "small";
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        otel-collector-darwin =
          pkgs.runCommand "otel-collector-darwin"
            {
              nativeBuildInputs = [
                pkgs.opentelemetry-collector-contrib
                pkgs.diffutils
                pkgs.gawk
                pkgs.jq
              ];
            }
            ''
              set -uo pipefail
              printf '%s' ${lib.escapeShellArg clauseReport}
              for c in agent:${agentYaml} process:${processYaml} agent-session:${agentSessionYaml input} agent-session-sending:${agentSessionYaml sendingInput}; do
                if otelcol-contrib validate --config "''${c#*:}" > "$TMPDIR/v.out" 2>&1; then
                  echo "ok: validate ''${c%%:*}"
                else
                  cat "$TMPDIR/v.out"; echo "FAIL: validate ''${c%%:*}"; exit 1
                fi
              done
              if otelcol-contrib validate --config ${badYaml} > "$TMPDIR/v.out" 2>&1; then
                echo "FAIL: control validateRejectsUnknownKey accepted"; exit 1
              else
                echo "control validateRejectsUnknownKey rejected"
              fi
              ${probeRuns}
              ${wrapperRuns}
              ${filterRuns}
              touch $out
            '';
      };
    };
}
