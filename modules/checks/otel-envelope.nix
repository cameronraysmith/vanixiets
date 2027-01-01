# checks.x86_64-linux.otel-envelope: the clauses of flake.lib.otelEnvelope
# (ADR-003 R3.2; S4 design D7) over recorded collector telemetry.
#
# otel-envelope/stub.py serves one fixture from otel-envelope/fixtures/ as
# the collector's telemetry endpoint, and /ok and /slow as a scrape target;
# a stopped stub stands for a stopped collector or exporter. The metric and
# label names are the collector's at 0.155.0, read live on magnetite on
# 2026-10-29: otelcol_exporter_queue_size and _capacity each carry
# `exporter` and `data_type`, the counters have no `_total` suffix, and the
# memory receiver is host_metrics/memory. A case is a sequence of runs
# against one fresh state directory, each with the exit code it must have;
# the check prints `ok: <case>` for each. Each mutant is the script, or
# modules/lib/otel-envelope.nix for a `source` mutant, with one line marked
# `# mutant: <name>` replaced, built for every variant; it runs its named
# case alone, which must fail, printed as `mutant <name> rejected: <case>`.
#
# budgetOnlyHourly holds the hourly clauses to the minute and to `budget`. Its
# store does not answer. A run at minute 05 is judged by C1 to C4 alone, as is
# one at minute 00 without `budget`, and one at minute 00 with it fails B1. The
# cases budgetBreachCarried, budgetBreachCleared,
# budgetRunStale and budgetFreshState run the `budgetStore` variant against
# the stub's store on OTEL_ENVELOPE_NOW's clock (review F1).
#
# budgetBuildHour, budgetDesktopHour, budgetStanding* and budgetNames* run the
# `budgetStore` variant over stored process names. The directory
# fixtures/store/ holds two hours, each name with
# the minutes it was stored in: build-hour.json, recorded on magnetite while
# it built, passes; desktop-hour.json, whose names each stay for most of the
# hour, fails. The second is not a recorded hour. It is made from a saved
# listing of stibnite's points per name, from before darwin's memory floor was
# raised. Each name's points are spread evenly over 681 scrapes, the count that
# most often recurs in the listing, and the names are replaced by numbers. One
# name over either limit of B3 fails.
#
# vmTests.x86_64-linux.fleet-ingress runs the unit itself on a real store,
# and the budget's clauses there.
{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      telemetryPort = 18888;
      targetPort = 19100;
      # Nothing listens here, so a target there is down.
      secondTargetPort = 19101;
      # Nothing listens here, so every budget query fails.
      closedStorePort = 14000;
      # The stub's store, started for a run only when the case names an
      # answer for it.
      storePort = 14001;
      target = path: [
        {
          job = "node";
          url = "http://127.0.0.1:${toString targetPort}${path}";
        }
      ];
      envelope =
        args:
        self.lib.otelEnvelope pkgs (
          {
            hostName = "electrum";
            telemetryUrl = "http://127.0.0.1:${toString telemetryPort}/metrics";
            targets = [ ];
            # The agent fixtures' exporters.
            exporters = [
              "otlp_http/ingress"
              "otlp_http/ingress-logs"
            ];
          }
          // args
        );
      # Receivers with one job of two targets, the second down.
      twoTargets.prometheus.config.scrape_configs = [
        {
          job_name = "node";
          metrics_path = "/ok";
          static_configs = [
            {
              targets = [
                "127.0.0.1:${toString targetPort}"
                "127.0.0.1:${toString secondTargetPort}"
              ];
            }
          ];
        }
      ];
      # A Langfuse host's receivers: the node target up, and the
      # agent-session collector's telemetry down, which C2 leaves to that
      # collector's own envelope (darwin-agent-session-telemetry design D18).
      agentSessionJob.prometheus.config.scrape_configs = [
        {
          job_name = "node";
          metrics_path = "/ok";
          static_configs = [ { targets = [ "127.0.0.1:${toString targetPort}" ]; } ];
        }
        {
          job_name = "otelcol-agent-session";
          static_configs = [ { targets = [ "127.0.0.1:${toString secondTargetPort}" ]; } ];
        }
      ];
      # A NixOS builder's receivers: the node target up, and nix-grpc-daemon's
      # metrics down, as between builds once the socket-activated daemon
      # has exited; C2 leaves that job alone on NixOS.
      nixGrpcDaemonJob.prometheus.config.scrape_configs = [
        {
          job_name = "node";
          metrics_path = "/ok";
          static_configs = [ { targets = [ "127.0.0.1:${toString targetPort}" ]; } ];
        }
        {
          job_name = "nix-grpc-daemon";
          static_configs = [ { targets = [ "127.0.0.1:${toString secondTargetPort}" ]; } ];
        }
      ];
      # The same with comin's exporter down too, which C2 still judges.
      nixGrpcDaemonAndCominJobs.prometheus.config.scrape_configs =
        nixGrpcDaemonJob.prometheus.config.scrape_configs
        ++ [
          {
            job_name = "comin";
            static_configs = [ { targets = [ "127.0.0.1:${toString secondTargetPort}" ]; } ];
          }
        ];
      # stibnite's envelope: the darwin renderer's job names on the target
      # stub's port, its exporters, and C5 over stubbed launchctl and top.
      # C5 compares two value sources. The first is the physical footprints in
      # the recorded top
      # text (fixtures/top/, stibnite's own on 2026-11-06 with the pids
      # rewritten to the launchctl stub's and the MEM values the cases name).
      # The top stub prints that text for the pids the launchctl stub prints.
      # The second is the limits typed here, 268,435,456 B and 134,217,728 B, and
      # 671,088,640 B for the agent-session collector in the cases that judge it,
      # which the fragment passes too. The ps stub's resident sizes are what
      # a C5 reading RSS, the c5ReadsRss mutant, would see instead.
      # The darwin targets are rendered by otelCollectorDarwin, the library's
      # or a mutant's, with the agent-session daemon's, if it is judged, and
      # nix-grpc-daemon's, if NIXGRPCDAEMONMETRICS is set, pointed at the
      # down port as their outage.
      darwinTargetsOf =
        otelCollectorDarwin: nixGrpcDaemonMetrics:
        map
          (
            t:
            t
            // {
              url =
                if
                  builtins.elem t.job [
                    "otelcol-agent-session"
                    "nix-grpc-daemon"
                  ]
                then
                  "http://127.0.0.1:${toString secondTargetPort}/metrics"
                else
                  "http://127.0.0.1:${toString targetPort}/ok";
            }
          )
          (otelCollectorDarwin {
            hostName = "stibnite";
            certFile = "c";
            keyFile = "k";
            caFile = "a";
            fleetExecutables = [ ];
            comin = false;
            # As on a host that sends to Langfuse Cloud, whose collector
            # scrapes the agent-session daemon.
            langfuse = true;
            inherit nixGrpcDaemonMetrics;
          }).targets;
      darwinEnvelope =
        l: nixGrpcDaemonMetrics:
        envelope {
          hostName = "stibnite";
          targets = darwinTargetsOf l.otelCollectorDarwin nixGrpcDaemonMetrics;
          darwinMemory = {
            launchctl = "${launchctlStub}";
            top = "${topStub}";
            limits = {
              "org.nixos.otelcol" = 268435456;
              "org.nixos.otelcol-process" = 134217728;
            };
          };
        };
      # C5's logged reading of LABEL: the footprint in bytes the top stub's
      # fixture names and the limit typed in the variant, the two numbers
      # the verdict compares.
      mib = n: n * 1048576;
      c5Read =
        label: bytes: limit:
        "${label} footprint_bytes=${toString bytes} limit_bytes=${toString limit}";
      agentRead = bytes: c5Read "org.nixos.otelcol" bytes 268435456;
      processRead = bytes: c5Read "org.nixos.otelcol-process" bytes 134217728;
      agentSessionRead = bytes: c5Read "org.nixos.otel-agent-session" bytes 671088640;
      darwinReads = agent: process: "${agentRead agent}; ${processRead process}";
      # C5's whole line at the cases' OTEL_ENVELOPE_NOW, c5Now: the verdict,
      # the failures of a FAIL, the run's time, then the readings.
      c5Now = 1795507200;
      c5Ok = reads: "otel-envelope: C5 memory: ok at=2026-11-24T08:00:00Z; ${reads}";
      c5Fail =
        problems: reads: "otel-envelope: C5 memory: FAIL ${problems}; at=2026-11-24T08:00:00Z; ${reads}";
      launchctlStub = pkgs.writeShellScript "launchctl-stub" ''
        # `print system/<label>`: pid 101 for the agent and 202 for the process
        # collector, unless C5_UNLOADED names the label.
        label=''${2#system/}
        if [ "$label" = "''${C5_UNLOADED:-}" ]; then echo "Could not find service \"$label\" in domain for system"; exit 113; fi
        case $label in org.nixos.otelcol) pid=101 ;; org.nixos.otelcol-process) pid=202 ;; org.nixos.otel-agent-session) pid=303 ;; *) exit 113 ;; esac
        printf '%s = {\n\tstate = running\n\tpid = %s\n}\n' "system/$label" "$pid"
      '';
      psStub = pkgs.writeShellScript "ps-stub" ''
        # `-o rss= -p <pid>`: C5_RSS_<pid> KiB.
        v=C5_RSS_$4
        echo "  ''${!v:-0}"
      '';
      topStub = pkgs.writeShellScript "top-stub" ''
        # `-l 1 -pid <pid> -stats pid,mem`: fixtures/top/<C5_TOP_<pid>>.txt,
        # nothing if that is unset, and no answer if it is `hang`.
        v=C5_TOP_$4
        case ''${!v:-} in
          "") ;;
          hang) exec sleep 60 ;;
          *) cat "${./otel-envelope/fixtures/top}/''${!v}.txt" ;;
        esac
      '';
      # The script as each case runs it, with receivers' targets rendered by
      # l.otelEnvelopeTargets and stibnite's by l.otelCollectorDarwin, the
      # library's or a source mutant's.
      variantsWith = l: {
        agent = envelope { };
        agentOk = envelope { targets = target "/ok"; };
        agentSlow = envelope { targets = target "/slow"; };
        agentTwoTargets = envelope { targets = l.otelEnvelopeTargets twoTargets; };
        agentWithAgentSessionJob = envelope { targets = l.otelEnvelopeTargets agentSessionJob; };
        agentWithNixGrpcDaemonJob = envelope { targets = l.otelEnvelopeTargets nixGrpcDaemonJob; };
        agentWithNixGrpcDaemonAndComin = envelope {
          targets = l.otelEnvelopeTargets nixGrpcDaemonAndCominJobs;
        };
        ingress = envelope {
          hostName = "magnetite";
          ingress = true;
          exporters = [ "otlp_http/fleet" ];
        };
        # The agent-session collector's envelope (agent-session-telemetry
        # design D14): its three exporters, on its own telemetry endpoint,
        # off the ingress, so a refusal at otlp/local is loss.
        agentSession = envelope {
          hostName = "pyrite";
          exporters = [
            "otlp_http/ingress-agent"
            "otlp_http/ingress-metrics"
            "otlp_http/ingress-traces"
          ];
        };
        # With Langfuse (agent-session-telemetry design D16): its exporter's
        # failed sends are not loss; its enqueue failures, and every other
        # exporter's failed sends, still are.
        agentSessionLangfuse = envelope {
          hostName = "pyrite";
          exporters = [
            "otlp_http/ingress-agent"
            "otlp_http/ingress-metrics"
            "otlp_http/ingress-traces"
            "otlp_http/langfuse"
          ];
          sendFailedExempt = [ "otlp_http/langfuse" ];
        };
        budget = envelope {
          budget = {
            storeUrl = "http://127.0.0.1:${toString closedStorePort}";
            notifiedUnits = { };
            databases.fleet = "30d";
          };
        };
        budgetStore = envelope {
          budget = {
            storeUrl = "http://127.0.0.1:${toString storePort}";
            notifiedUnits.electrum = [ "otel-envelope" ];
            databases.fleet = "30d";
          };
        };
        # The ingress's budget with `agent` beside `fleet`
        # (agent-session-telemetry): B1 and B2 judge both.
        budgetAgent = envelope {
          budget = {
            storeUrl = "http://127.0.0.1:${toString storePort}";
            notifiedUnits.electrum = [ "otel-envelope" ];
            databases = {
              fleet = "30d";
              agent = "30d";
            };
          };
        };
        darwin = darwinEnvelope l null;
        # stibnite's builder role sets the daemon's metrics listener.
        darwinWithNixGrpcDaemon = darwinEnvelope l "127.0.0.1:9464";
        # stibnite's agent-session daemon's own envelope
        # (darwin-agent-session-telemetry design D4, D9): its four exporters
        # with Langfuse's failed sends exempt, and C5 at the 640 MiB
        # (671,088,640 B) the fragment passes.
        darwinAgentSession = envelope {
          hostName = "stibnite";
          exporters = [
            "otlp_http/ingress-agent"
            "otlp_http/ingress-metrics"
            "otlp_http/ingress-traces"
            "otlp_http/langfuse"
          ];
          sendFailedExempt = [ "otlp_http/langfuse" ];
          darwinMemory = {
            launchctl = "${launchctlStub}";
            top = "${topStub}";
            limits."org.nixos.otel-agent-session" = 671088640;
          };
        };
      };
      variants = variantsWith self.lib;
      variantsDir =
        name: scripts:
        pkgs.runCommand name { } ''
          mkdir "$out"
          ${lib.concatStrings (lib.mapAttrsToList (v: drv: "ln -s ${drv} \"$out/${v}\"\n") scripts)}
        '';
      budgetVariants = [
        "budget"
        "budgetStore"
      ];

      # Each mutant replaces the line after its marker; `from` is that line.
      # A `source` mutant marks a line of modules/lib/otel-envelope.nix
      # itself rather than of the script. A mutant of a budget line, which
      # only the variants with `budget` carry, lists those in `variants`.
      mutants = {
        meshRefusalIsLoss = {
          case = "ingressMeshRefused";
          from = ''if [ "$ingress" = 1 ] && [[ $series == otelcol_receiver_refused_*'receiver="otlp/mesh"'* ]]; then continue; fi'';
          to = ":";
        };
        # The agent-session collector's hand-off on the ingress host is
        # back-pressure, as otlp/mesh's refusals are; the line is rendered
        # only into the ingress's script (design D14).
        loopbackRefusalIsLoss = {
          case = "ingressLoopbackRefused";
          variants = [ "ingress" ];
          from = ''if [[ $series == otelcol_receiver_refused_*'receiver="otlp/loopback"'* ]]; then continue; fi'';
          to = ":";
        };
        missingCounterFails = {
          case = "missingSendFailed";
          from = ''{ grep -E "$loss_re" "$tmp/now" || true; } | while read -r series value; do'';
          to = ''grep -E "$loss_re" "$tmp/now" | while read -r series value; do'';
        };
        resetNegative = {
          case = "resetThenFailure";
          from = ''inc=$(awk -v n="$value" -v p="$was" 'BEGIN { print (n < p) ? n : n - p }')'';
          to = ''inc=$(awk -v n="$value" -v p="$was" 'BEGIN { print n - p }')'';
        };
        targetDownOneRun = {
          case = "targetDownOnce";
          from = ''if [ "$(prev "down:$job")" = 1 ]; then down="$down $job"; fi'';
          to = ''down="$down $job"'';
        };
        noCarryForward = {
          case = "missThenSame";
          from = ''{ grep -E '^otelcol_' "$state" 2> /dev/null || true; } >> "$next"'';
          to = ":";
        };
        queueSeriesOptional = {
          case = "queueSizeAbsent";
          from = ''n = NR ? split(exporters, configured, " ") : 0'';
          to = "n = 0";
        };
        firstTargetOnly = {
          case = "secondTargetDown";
          source = true;
          from = "hostPorts = lib.concatMap (c: c.targets) job.static_configs;";
          to = "hostPorts = [ (builtins.head (builtins.head job.static_configs).targets) ];";
        };
        # C2 judges the agent-session collector's telemetry again
        # (darwin-agent-session-telemetry design D18): in the shared filter,
        # and in the filter the darwin renderer applies.
        agentSessionTargetJudged = {
          case = "agentSessionTargetExempt";
          source = true;
          from = ''!(builtins.elem (builtins.head (lib.splitString "@" target.job)) c2Exempt)'';
          to = "true";
        };
        darwinAgentSessionTargetJudged = {
          case = "darwinAgentSessionTargetExempt";
          source = true;
          from = "flake.lib.otelEnvelopeJudgedTargets = judged;";
          to = "flake.lib.otelEnvelopeJudgedTargets = lib.id;";
        };
        # The NixOS-only exemption is for nix-grpc-daemon alone, applies on
        # NixOS, and leaves stibnite's always-on daemon judged.
        nixGrpcDaemonTargetJudged = {
          case = "nixGrpcDaemonTargetExempt";
          source = true;
          from = ''!(builtins.elem (builtins.head (lib.splitString "@" target.job)) nixosC2Exempt)'';
          to = "true";
        };
        nixosExemptionWidened = {
          case = "nixGrpcDaemonExemptionOnlyItsJob";
          source = true;
          from = ''nixosC2Exempt = [ "nix-grpc-daemon" ];'';
          to = ''nixosC2Exempt = [ "nix-grpc-daemon" "comin" ];'';
        };
        nixGrpcDaemonExemptEverywhere = {
          case = "darwinNixGrpcDaemonTargetJudged";
          source = true;
          from = ''c2Exempt = [ "otelcol-agent-session" ];'';
          to = ''c2Exempt = [ "otelcol-agent-session" "nix-grpc-daemon" ];'';
        };
        budgetVerdictNotCarried = {
          case = "budgetBreachCarried";
          variants = budgetVariants;
          from = ''if [ "$verdict" = FAIL ]; then'';
          to = "if false; then";
        };
        staleBudgetIgnored = {
          case = "budgetRunStale";
          variants = budgetVariants;
          from = "if [ $((now - since)) -gt 3900 ]; then";
          to = "if false; then";
        };
        c5WrongPid = {
          case = "c5ProcessAt129";
          variants = [ "darwin" ];
          from = ''pid=$(awk -F' = ' -v k="$pidKey" '$1 == k { print $2; exit }' <<< "$out")'';
          to = ''pid=$(awk -F' = ' -v k="$pidKey" '$1 == k { print $2; exit }' <<< "$(${launchctlStub} print system/org.nixos.otelcol 2> /dev/null)")'';
        };
        c5ReadsRss = {
          case = "c5ProcessResidentOver";
          variants = [ "darwin" ];
          from = ''mem=$(awk -v p="$pid" '$1 == "PID" { h = 1; next } h && $1 == p { print $2; exit }' "$tmp/top")'';
          to = ''mem=$(${psStub} -o rss= -p "$pid" | tr -d ' ')K'';
        };
        c5SilenceNeverFails = {
          case = "c5TopHangsSixth";
          variants = [ "darwin" ];
          from = ''missed=$(prev "top_missed:$label")'';
          to = "missed=0";
        };
        c5UnreadablePasses = {
          case = "c5MemUnparsable";
          variants = [ "darwin" ];
          from = ''if [ -z "$bytes" ]; then'';
          to = ''if [ -z "$bytes" ]; then continue; fi; if false; then'';
        };
        # C5's line carries the footprint and limit it compared, which the
        # first-day and week-after reads of stibnite's agent-session daemon
        # count (darwin-agent-session-telemetry tasks 12.5, 14.1).
        c5FootprintUnlogged = {
          case = "c5AgentSessionAt639";
          variants = [
            "darwin"
            "darwinAgentSession"
          ];
          from = ''readings+="$label footprint_bytes=$bytes limit_bytes=$limit; "'';
          to = ":";
        };
        # The agent series cap (agent-session-telemetry) is judged.
        agentSeriesIgnored = {
          case = "budgetAgentAt2001";
          variants = [ "budgetAgent" ];
          from = ''if [ "$series" -gt ${toString self.lib.otelCollectorSchema.budget.agentActiveSeries} ]; then'';
          to = "if false; then";
        };
        # B3 counting every name of the hour, a build's programs included.
        everyNameStanding = {
          case = "budgetBuildHour";
          variants = budgetVariants;
          from = "minutes >= ${toString self.lib.otelCollectorSchema.budget.processStandingMinutes} ";
          to = "minutes >= 1 ";
        };
        dailyNamesIgnored = {
          case = "budgetNamesAt201";
          variants = budgetVariants;
          from = ''{ printf "%s process_executable_name %s in 24 h; ", $1, $2 }'';
          to = "{ }";
        };
        # The exemption is for Langfuse's exporter alone, and for its failed
        # sends alone (design D16).
        sendFailedExemptAnyExporter = {
          case = "langfuseStoreSendFailed";
          variants = [ "agentSessionLangfuse" ];
          from = ''if [[ $series == *'exporter="otlp_http/langfuse"'* ]] &&'';
          to = "if true &&";
        };
        sendFailedExemptAnySignal = {
          case = "langfuseEnqueueFailed";
          variants = [ "agentSessionLangfuse" ];
          from = "[[ $series == otelcol_exporter_send_failed_* ]]; then continue; fi";
          to = "true; then continue; fi";
        };
      };
      mutate = name: m: if m.source or false then mutateSource name m else mutateScript name m;
      mutateScript =
        name: m:
        lib.mapAttrs (
          v: drv:
          if !(builtins.elem v (m.variants or (builtins.attrNames variants))) then
            drv
          else
            pkgs.runCommand "otel-envelope-${name}-${v}" { } ''
              script=${lib.getExe drv}
              # The marked line is the one replaced.
              awk -v marker=${lib.escapeShellArg "# mutant: ${name}"} -v line=${lib.escapeShellArg m.from} '
                found { if (index($0, line)) ok = 1; exit }
                index($0, marker) { found = 1 }
                END { exit !ok }' "$script" || { echo "mutant ${name}: the line after its marker is not the one replaced" >&2; exit 1; }
              mkdir -p "$out/bin"
              cp "$script" "$out/bin/otel-envelope"
              chmod +w "$out/bin/otel-envelope"
              substituteInPlace "$out/bin/otel-envelope" --replace-fail ${lib.escapeShellArg m.from} ${lib.escapeShellArg m.to}
            ''
        ) variants;
      # The library file with the marked line replaced, imported as the
      # flake-parts module it is, renders every variant's targets, the darwin
      # renderer's included, which reads the mutated library.
      mutateSource =
        name: m:
        let
          source = builtins.readFile ../lib/otel-envelope.nix;
          parts = builtins.split "# mutant: ${name}\n" source;
          marked =
            builtins.length parts == 3
            && lib.hasInfix m.from (builtins.head (lib.splitString "\n" (builtins.elemAt parts 2)));
          mutated =
            import
              (builtins.toFile "otel-envelope-${name}.nix" (builtins.replaceStrings [ m.from ] [ m.to ] source))
              {
                inherit lib;
                config.flake.lib = self.lib;
              };
          mutatedLib = self.lib // mutated.flake.lib;
          darwin = import ../lib/otel-collector-darwin.nix {
            inherit lib;
            config.flake.lib = mutatedLib;
          };
        in
        assert lib.assertMsg marked "mutant ${name}: the line after its marker is not the one replaced";
        variantsWith (mutatedLib // { inherit (darwin.flake.lib) otelCollectorDarwin; });

      # cases VARIANTS CASE...: runs each case with the scripts under
      # VARIANTS, printing `$RESULT_PREFIX<ok|FAIL>: <case>` and appending
      # each failed case to $FAILED_CASES.
      cases = pkgs.writeShellScript "otel-envelope-cases" ''
        set -euo pipefail
        variants=$1
        shift
        fixtures=${./otel-envelope/fixtures}
        work=$(mktemp -d)
        export STUB_FIXTURE="$work/current.prom"
        pids=()
        current=
        elapsed=0

        start_stub() {
          STUB_PORT=$1 python3 ${./otel-envelope/stub.py} &
          pids+=("$!")
          for _ in $(seq 100); do
            curl -s -o /dev/null "http://127.0.0.1:$1/ok" && return 0
            sleep 0.1
          done
          echo "stub on $1 did not start" >&2
          return 1
        }
        stop_stubs() {
          for pid in "''${pids[@]}"; do
            kill "$pid" 2> /dev/null || true
            wait "$pid" 2> /dev/null || true
          done
          pids=()
        }
        trap stop_stubs EXIT
        export STUB_HOURS="$fixtures/store"

        # run VARIANT STATE FIXTURE|down up|down EXIT: one run; the
        # telemetry stub serves FIXTURE (none if `down`), the target stub
        # runs if `up`, and the store stub if the caller's $store names its
        # answers.
        run() {
          local variant=$1 state=$2 fixture=$3 tgt=$4 want=$5 got=0 start
          if [ "$fixture" != down ]; then
            install -m 0644 "$fixtures/$fixture.prom" "$STUB_FIXTURE" || return 1
            start_stub ${toString telemetryPort} || return 1
          fi
          if [ "$tgt" = up ]; then start_stub ${toString targetPort} || return 1; fi
          if [ -n "''${store:-}" ]; then STUB_STORE=$store start_stub ${toString storePort} || return 1; fi
          start=$(date +%s)
          STATE_DIRECTORY=$state "$variants/$variant/bin/otel-envelope" > "$work/out" 2>&1 || got=$?
          elapsed=$(($(date +%s) - start))
          stop_stubs
          sed "s/^/    $current: /" "$work/out"
          if [ "$got" != "$want" ]; then
            echo "    $current: $fixture, target $tgt: exit $got, expected $want"
            return 1
          fi
        }

        case_healthy() {
          local s
          s=$(mktemp -d)
          run agentOk "$s" agent-healthy up 0 && run agentOk "$s" agent-healthy up 0
        }
        case_missingSendFailed() {
          local s
          s=$(mktemp -d)
          run agent "$s" agent-healthy down 0 && run agent "$s" agent-healthy down 0
        }
        case_noTelemetry() {
          local s
          s=$(mktemp -d)
          run agent "$s" down down 0 && run agent "$s" down down 1 && grep -q '^otel-envelope: C1 telemetry: FAIL' "$work/out"
        }
        case_queueFull() {
          local s
          s=$(mktemp -d)
          run agent "$s" agent-healthy down 0 && run agent "$s" agent-full down 1 && grep -q '^otel-envelope: C3 queue: FAIL' "$work/out"
        }
        # A configured exporter whose queue size series is absent, as after
        # a release renaming it.
        case_queueSizeAbsent() {
          run agent "$(mktemp -d)" agent-no-logs-queue-size down 1 \
            && grep -q '^otel-envelope: C3 queue: FAIL otlp_http/ingress-logs otelcol_exporter_queue_size absent' "$work/out"
        }
        case_agentEnqueueFailed() {
          local s
          s=$(mktemp -d)
          run agent "$s" agent-enqueue-1 down 0 && run agent "$s" agent-enqueue-2 down 1 \
            && grep -q '^otel-envelope: C4 loss: FAIL .*enqueue_failed' "$work/out"
        }
        case_ingressEnqueueFailed() {
          local s
          s=$(mktemp -d)
          run ingress "$s" ingress-enqueue-1 down 0 && run ingress "$s" ingress-enqueue-2 down 0
        }
        case_ingressMeshRefused() {
          local s
          s=$(mktemp -d)
          run ingress "$s" ingress-mesh-refused-1 down 0 && run ingress "$s" ingress-mesh-refused-2 down 0
        }
        case_ingressOwnRefused() {
          local s
          s=$(mktemp -d)
          run ingress "$s" ingress-memory-refused-1 down 0 && run ingress "$s" ingress-memory-refused-2 down 1 \
            && grep -q '^otel-envelope: C4 loss: FAIL .*host_metrics/memory' "$work/out"
        }
        # The ingress host's own agent-session collector hands off to
        # otlp/loopback; its refusals are that collector's back-pressure
        # (agent-session-telemetry design D14).
        case_ingressLoopbackRefused() {
          local s
          s=$(mktemp -d)
          run ingress "$s" ingress-loopback-refused-1 down 0 && run ingress "$s" ingress-loopback-refused-2 down 0
        }
        # The agent-session collector's envelope: its three exporters' queue
        # series pass C3, and spans refused at otlp/local are loss.
        case_agentSessionHealthy() {
          local s
          s=$(mktemp -d)
          run agentSession "$s" agent-session-healthy down 0 && run agentSession "$s" agent-session-healthy down 0 \
            && ! grep -q ': FAIL' "$work/out"
        }
        case_agentSessionLocalRefused() {
          local s
          s=$(mktemp -d)
          run agentSession "$s" agent-session-healthy down 0 && run agentSession "$s" agent-session-local-refused down 1 \
            && grep -q '^otel-envelope: C4 loss: FAIL .*receiver="otlp/local".* +40' "$work/out"
        }
        # Langfuse down or its quota reached: its failed sends page no one.
        case_langfuseSendFailed() {
          local s
          s=$(mktemp -d)
          run agentSessionLangfuse "$s" agent-session-langfuse-healthy down 0 \
            && run agentSessionLangfuse "$s" agent-session-langfuse-send-failed down 0 \
            && ! grep -q ': FAIL' "$work/out"
        }
        # Its queue refusing would mean the fan-out refused: loss.
        case_langfuseEnqueueFailed() {
          local s
          s=$(mktemp -d)
          run agentSessionLangfuse "$s" agent-session-langfuse-healthy down 0 \
            && run agentSessionLangfuse "$s" agent-session-langfuse-enqueue-failed down 1 \
            && grep -q '^otel-envelope: C4 loss: FAIL .*enqueue_failed_spans{exporter="otlp_http/langfuse"}.* +5' "$work/out"
        }
        # The store's failed sends stay loss beside the exemption.
        case_langfuseStoreSendFailed() {
          local s
          s=$(mktemp -d)
          run agentSessionLangfuse "$s" agent-session-langfuse-healthy down 0 \
            && run agentSessionLangfuse "$s" agent-session-langfuse-store-send-failed down 1 \
            && grep -q '^otel-envelope: C4 loss: FAIL .*send_failed_spans{exporter="otlp_http/ingress-traces"}.* +3' "$work/out"
        }
        case_resetAfterRecorded() {
          local s
          s=$(mktemp -d)
          run agent "$s" agent-sendfail-0 down 0 && run agent "$s" agent-sendfail-reset down 0
        }
        # A restart between two runs with new failures, fewer than recorded.
        case_resetThenFailure() {
          local s
          s=$(mktemp -d)
          run agent "$s" agent-sendfail-0 down 0 && run agent "$s" agent-sendfail-reset-fail down 1 \
            && grep -q '^otel-envelope: C4 loss: FAIL .*send_failed.* +3' "$work/out"
        }
        case_targetDownOnce() {
          local s
          s=$(mktemp -d)
          run agentOk "$s" agent-healthy up 0 && run agentOk "$s" agent-healthy down 0
        }
        case_targetDownTwice() {
          local s
          s=$(mktemp -d)
          run agentOk "$s" agent-healthy down 0 && run agentOk "$s" agent-healthy down 1 \
            && grep -q '^otel-envelope: C2 targets: FAIL node' "$work/out"
        }
        case_secondTargetDown() {
          local s
          s=$(mktemp -d)
          run agentTwoTargets "$s" agent-healthy up 0 && run agentTwoTargets "$s" agent-healthy up 1 \
            && grep -q '^otel-envelope: C2 targets: FAIL node@127.0.0.1:${toString secondTargetPort} down' "$work/out"
        }
        case_missThenSame() {
          local s
          s=$(mktemp -d)
          run agent "$s" agent-sendfail-0 down 0 && run agent "$s" down down 0 && run agent "$s" agent-sendfail-0 down 0
        }
        # A target answering after 15 s: each run ends within the unit's
        # 4 min, fails on C2 only, and the state does not grow.
        case_longRun() {
          local s n want lines first=
          s=$(mktemp -d)
          for n in 1 2 3; do
            want=1
            [ "$n" != 1 ] || want=0
            run agentSlow "$s" agent-sendfail-0 up "$want" || return 1
            if [ "$elapsed" -ge 240 ]; then
              echo "    $current: run $n took ''${elapsed}s"
              return 1
            fi
            [ "$n" != 1 ] || continue
            if [ "$(grep -c ': FAIL' "$work/out")" != 1 ] || ! grep -q '^otel-envelope: C2 targets: FAIL' "$work/out"; then
              echo "    $current: run $n failed on more than C2"
              return 1
            fi
            lines=$(wc -l < "$s/state")
            if [ -n "$first" ] && [ "$lines" != "$first" ]; then
              echo "    $current: the state grew from $first to $lines lines"
              return 1
            fi
            first=$lines
          done
          return 0
        }
        case_budgetOnlyHourly() {
          local s
          s=$(mktemp -d)
          local -x CREDENTIALS_DIRECTORY
          CREDENTIALS_DIRECTORY=$(mktemp -d)
          printf placeholder > "$CREDENTIALS_DIRECTORY/regulator-password"
          local -x OTEL_ENVELOPE_FORCE_HOURLY=0 OTEL_ENVELOPE_MINUTE=05
          run budget "$s" agent-healthy down 0 || return 1
          if grep -q '^otel-envelope: B[1-6]' "$work/out"; then
            echo "    $current: minute 05 ran the budget clauses"
            return 1
          fi
          OTEL_ENVELOPE_MINUTE=00
          run agent "$(mktemp -d)" agent-healthy down 0 || return 1
          if grep -q '^otel-envelope: B[1-6]' "$work/out"; then
            echo "    $current: minute 00 without budget ran the budget clauses"
            return 1
          fi
          run budget "$s" agent-healthy down 1 && grep -q '^otel-envelope: B1 active-series: FAIL' "$work/out"
        }

        # The budget cases' clock: t0 is 2027-01-15T08:00:00Z, minute 00.
        t0=1800000000
        # at OFFSET STORE STATE EXIT: one budgetStore run OFFSET seconds after
        # t0, the store stub answering as STORE, or not running for `-`.
        at() {
          local -x OTEL_ENVELOPE_NOW=$((t0 + $1)) CREDENTIALS_DIRECTORY
          local store=$2
          [ "$store" != - ] || store=
          CREDENTIALS_DIRECTORY=$(mktemp -d)
          printf placeholder > "$CREDENTIALS_DIRECTORY/regulator-password"
          run budgetStore "$3" agent-healthy down "$4"
        }
        # A breach at minute 00 still fails the run at 05, with its message,
        # and nothing else.
        case_budgetBreachCarried() {
          local s
          s=$(mktemp -d)
          at 0 breach "$s" 1 && grep -q '^otel-envelope: B1 active-series: FAIL 100000 series' "$work/out" \
            && at 300 - "$s" 1 \
            && grep -q '^otel-envelope: B1 active-series: FAIL 100000 series .* (carried from the budget run at 2027-01-15T08:00:00Z)$' "$work/out" \
            && [ "$(grep -c ': FAIL' "$work/out")" = 1 ]
        }
        # The next budget run's pass clears the breach for the runs after it.
        case_budgetBreachCleared() {
          local s
          s=$(mktemp -d)
          at 0 breach "$s" 1 && at 3600 pass "$s" 0 && at 3900 - "$s" 0
        }
        # 65 min after the last budget run passes and 66 min fails, as does a
        # state that has had no budget run for 66 min.
        case_budgetRunStale() {
          local s
          s=$(mktemp -d)
          at 0 pass "$s" 0 && at 3900 - "$s" 0 && at 3960 - "$s" 1 \
            && grep -q '^otel-envelope: B0 budget-run: FAIL the last budget run was at 2027-01-15T08:00:00Z, 66 min ago, over 65 min$' "$work/out" \
            || return 1
          s=$(mktemp -d)
          at 300 - "$s" 0 && at 4260 - "$s" 1 \
            && grep -q "^otel-envelope: B0 budget-run: FAIL no budget run since this state's first run at 2027-01-15T08:05:00Z, 66 min ago" "$work/out"
        }
        # A fresh state, and one written before the budget's record existed,
        # pass for 65 min without a budget run.
        case_budgetFreshState() {
          local s
          s=$(mktemp -d)
          at 300 - "$s" 0 && grep -q '^otel-envelope: B0 budget-run: ok' "$work/out" && at 4200 - "$s" 0 || return 1
          s=$(mktemp -d)
          run agent "$s" agent-healthy down 0 && at 300 - "$s" 0 && at 4200 - "$s" 0
        }
        # agent at its 2,000-series cap passes B1 and B2; at 2,001 fails B1
        # alone, naming agent (agent-session-telemetry).
        agentBudget() {
          local -x OTEL_ENVELOPE_NOW=$t0 CREDENTIALS_DIRECTORY
          local store=$1
          CREDENTIALS_DIRECTORY=$(mktemp -d)
          printf placeholder > "$CREDENTIALS_DIRECTORY/regulator-password"
          run budgetAgent "$(mktemp -d)" agent-healthy down "$2"
        }
        case_budgetAgentAt2000() {
          agentBudget agent2000 0 \
            && grep -q '^otel-envelope: B1 active-series: ok$' "$work/out" \
            && grep -q '^otel-envelope: B2 label-values: ok$' "$work/out" \
            && grep -q '^otel-envelope: B6 ttl: ok$' "$work/out"
        }
        case_budgetAgentAt2001() {
          agentBudget agent2001 1 \
            && grep -q '^otel-envelope: B1 active-series: FAIL 2001 series in agent over the last hour, above 2000$' "$work/out" \
            && [ "$(grep -c ': FAIL' "$work/out")" = 1 ]
        }
        # processNames STORE EXIT: a budget run over STORE's process names.
        processNames() {
          at 0 "$1" "$(mktemp -d)" "$2"
        }
        case_budgetBuildHour() {
          processNames build-hour 0 && grep -q '^otel-envelope: B3 per-host: ok$' "$work/out"
        }
        case_budgetDesktopHour() {
          processNames desktop-hour 1 \
            && grep -q '^otel-envelope: B3 per-host: FAIL electrum process_executable_name 50 standing$' "$work/out" \
            && [ "$(grep -c ': FAIL' "$work/out")" = 1 ]
        }
        case_budgetStandingAt30() {
          processNames standing30 0
        }
        case_budgetStandingAt31() {
          processNames standing31 1 \
            && grep -q '^otel-envelope: B3 per-host: FAIL electrum process_executable_name 31 standing$' "$work/out" \
            && [ "$(grep -c ': FAIL' "$work/out")" = 1 ]
        }
        case_budgetNamesAt200() {
          processNames names200 0
        }
        case_budgetNamesAt201() {
          processNames names201 1 \
            && grep -q '^otel-envelope: B3 per-host: FAIL electrum process_executable_name 201 in 24 h$' "$work/out" \
            && [ "$(grep -c ': FAIL' "$work/out")" = 1 ]
        }

        # stibnite's envelope (darwin): its two targets, its exporters and C5.
        case_darwinHealthy() {
          local s
          s=$(mktemp -d)
          local -x C5_TOP_101=agent-134M C5_TOP_202=process-102M OTEL_ENVELOPE_NOW=${toString c5Now}
          run darwin "$s" darwin-healthy up 0 && run darwin "$s" darwin-healthy up 0 \
            && ! grep -q ': FAIL' "$work/out" \
            && grep -qxF ${lib.escapeShellArg (c5Ok (darwinReads (mib 134) (mib 102)))} "$work/out"
        }
        case_darwinOtlpRefused() {
          local s
          s=$(mktemp -d)
          local -x C5_TOP_101=agent-134M C5_TOP_202=process-102M
          run darwin "$s" darwin-healthy up 0 && run darwin "$s" darwin-otlp-refused up 1 \
            && grep -q '^otel-envelope: C4 loss: FAIL .*receiver="otlp"' "$work/out"
        }
        # stibnite on 2026-11-06: otelcol-process resident at 179 MiB, most
        # of it the mapped binary's file-backed pages, with a physical
        # footprint of 102 MiB, within its 128 MiB.
        case_c5ProcessResidentOver() {
          local -x C5_TOP_101=agent-134M C5_TOP_202=process-102M C5_RSS_101=223664 C5_RSS_202=183792 OTEL_ENVELOPE_NOW=${toString c5Now}
          run darwin "$(mktemp -d)" darwin-healthy up 0 \
            && grep -qxF ${lib.escapeShellArg (c5Ok (darwinReads (mib 134) (mib 102)))} "$work/out"
        }
        case_c5AgentAt255() {
          local -x C5_TOP_101=agent-255M C5_TOP_202=process-102M OTEL_ENVELOPE_NOW=${toString c5Now}
          run darwin "$(mktemp -d)" darwin-healthy up 0 \
            && grep -qxF ${lib.escapeShellArg (c5Ok (darwinReads (mib 255) (mib 102)))} "$work/out"
        }
        case_c5AgentAt257() {
          local -x C5_TOP_101=agent-257M C5_TOP_202=process-102M OTEL_ENVELOPE_NOW=${toString c5Now}
          run darwin "$(mktemp -d)" darwin-healthy up 1 \
            && grep -qxF ${lib.escapeShellArg (c5Fail "org.nixos.otelcol 257 MiB above its limit" (darwinReads (mib 257) (mib 102)))} "$work/out"
        }
        # top's G suffix, and the `+` it appends to a grown value.
        case_c5AgentGigabyte() {
          local -x C5_TOP_101=agent-1G+ C5_TOP_202=process-102M OTEL_ENVELOPE_NOW=${toString c5Now}
          run darwin "$(mktemp -d)" darwin-healthy up 1 \
            && grep -qxF ${lib.escapeShellArg (c5Fail "org.nixos.otelcol 1024 MiB above its limit" (darwinReads (mib 1024) (mib 102)))} "$work/out"
        }
        case_c5ProcessKibibytes() {
          local -x C5_TOP_101=agent-134M C5_TOP_202=process-2144K OTEL_ENVELOPE_NOW=${toString c5Now}
          run darwin "$(mktemp -d)" darwin-healthy up 0 \
            && grep -qxF ${lib.escapeShellArg (c5Ok (darwinReads (mib 134) (2144 * 1024)))} "$work/out"
        }
        case_c5ProcessAt129() {
          local -x C5_TOP_101=agent-134M C5_TOP_202=process-129M OTEL_ENVELOPE_NOW=${toString c5Now}
          run darwin "$(mktemp -d)" darwin-healthy up 1 \
            && grep -qxF ${lib.escapeShellArg (c5Fail "org.nixos.otelcol-process 129 MiB above its limit" (darwinReads (mib 134) (mib 129)))} "$work/out"
        }
        # A MEM field C5 cannot read, or none, fails rather than passes.
        case_c5MemUnparsable() {
          local -x C5_TOP_101=agent-134M C5_TOP_202=process-unparsable OTEL_ENVELOPE_NOW=${toString c5Now}
          run darwin "$(mktemp -d)" darwin-healthy up 1 \
            && grep -qxF ${lib.escapeShellArg (c5Fail "org.nixos.otelcol-process: no MEM for pid 202 in top's output (102)" (agentRead (mib 134)))} "$work/out"
        }
        # top's text for a pid that exited after launchctl printed it.
        case_c5ProcessGone() {
          local -x C5_TOP_101=agent-134M C5_TOP_202=gone OTEL_ENVELOPE_NOW=${toString c5Now}
          run darwin "$(mktemp -d)" darwin-healthy up 1 \
            && grep -qxF ${lib.escapeShellArg (c5Fail "org.nixos.otelcol-process: no MEM for pid 202 in top's output (absent)" (agentRead (mib 134)))} "$work/out"
        }
        case_c5TopHangs() {
          local -x C5_TOP_101=agent-134M C5_TOP_202=hang OTEL_ENVELOPE_NOW=${toString c5Now}
          run darwin "$(mktemp -d)" darwin-healthy up 0 \
            && grep -qxF ${lib.escapeShellArg (c5Ok "${agentRead (mib 134)}; org.nixos.otelcol-process not read, top did not answer (1 of 6)")} "$work/out"
        }
        # Five silent runs lie behind this one.
        case_c5TopHangsSixth() {
          local -x C5_TOP_101=agent-134M C5_TOP_202=hang OTEL_ENVELOPE_NOW=${toString c5Now}
          local dir
          dir=$(mktemp -d)
          echo "top_missed:org.nixos.otelcol-process 5" > "$dir/state"
          run darwin "$dir" darwin-healthy up 1 \
            && grep -qxF ${lib.escapeShellArg (c5Fail "org.nixos.otelcol-process: top failed or did not answer within 10 s, 6 runs in a row" (agentRead (mib 134)))} "$work/out"
        }
        case_c5TopAnswersAgain() {
          local -x C5_TOP_101=agent-134M C5_TOP_202=process-102M OTEL_ENVELOPE_NOW=${toString c5Now}
          local dir
          dir=$(mktemp -d)
          echo "top_missed:org.nixos.otelcol-process 5" > "$dir/state"
          run darwin "$dir" darwin-healthy up 0 && ! grep -q top_missed "$dir/state"
        }
        # A job with no pid is LaunchdJobNotRunning's, and the agent's absence
        # C1's, so C5 does not judge it, whatever its size would be.
        case_c5NotLoaded() {
          local -x C5_UNLOADED=org.nixos.otelcol-process C5_TOP_101=agent-134M C5_TOP_202=process-129M OTEL_ENVELOPE_NOW=${toString c5Now}
          run darwin "$(mktemp -d)" darwin-healthy up 0 \
            && grep -qxF ${lib.escapeShellArg (c5Ok (agentRead (mib 134)))} "$work/out"
        }
        # stibnite's agent-session daemon (darwin-agent-session-telemetry
        # design D4): C5 passes 1 MiB under its 640 MiB limit and fails 1 MiB
        # over, logging the footprint and limit it compared either way;
        # Langfuse's failed sends are not loss there either.
        case_c5AgentSessionAt639() {
          local -x C5_TOP_303=agent-session-639M OTEL_ENVELOPE_NOW=${toString c5Now}
          run darwinAgentSession "$(mktemp -d)" agent-session-langfuse-healthy down 0 \
            && grep -qxF ${lib.escapeShellArg (c5Ok (agentSessionRead (mib 639)))} "$work/out"
        }
        case_c5AgentSessionAt641() {
          local -x C5_TOP_303=agent-session-641M OTEL_ENVELOPE_NOW=${toString c5Now}
          run darwinAgentSession "$(mktemp -d)" agent-session-langfuse-healthy down 1 \
            && grep -qxF ${lib.escapeShellArg (c5Fail "org.nixos.otel-agent-session 641 MiB above its limit" (agentSessionRead (mib 641)))} "$work/out" \
            && [ "$(grep -c ': FAIL' "$work/out")" = 1 ]
        }
        # The agent-session collector's telemetry down on two runs fails
        # neither the host's fleet envelope on NixOS nor stibnite's: C2
        # leaves it to that collector's own envelope (design D18).
        case_agentSessionTargetExempt() {
          local s
          s=$(mktemp -d)
          run agentWithAgentSessionJob "$s" agent-healthy up 0 && run agentWithAgentSessionJob "$s" agent-healthy up 0 \
            && grep -q '^otel-envelope: C2 targets: ok$' "$work/out"
        }
        case_darwinAgentSessionTargetExempt() {
          local s
          s=$(mktemp -d)
          local -x C5_TOP_101=agent-134M C5_TOP_202=process-102M
          run darwin "$s" darwin-healthy up 0 && run darwin "$s" darwin-healthy up 0 \
            && grep -q '^otel-envelope: C2 targets: ok$' "$work/out"
        }
        # nix-grpc-daemon's metrics down on two runs, as between builds on a
        # NixOS builder, fail no envelope there; another job down beside it
        # still does, and stibnite's always-on daemon down fails C2.
        case_nixGrpcDaemonTargetExempt() {
          local s
          s=$(mktemp -d)
          run agentWithNixGrpcDaemonJob "$s" agent-healthy up 0 && run agentWithNixGrpcDaemonJob "$s" agent-healthy up 0 \
            && grep -q '^otel-envelope: C2 targets: ok$' "$work/out"
        }
        case_nixGrpcDaemonExemptionOnlyItsJob() {
          local s
          s=$(mktemp -d)
          run agentWithNixGrpcDaemonAndComin "$s" agent-healthy up 0 \
            && run agentWithNixGrpcDaemonAndComin "$s" agent-healthy up 1 \
            && grep -qx 'otel-envelope: C2 targets: FAIL comin down on this run and the previous one' "$work/out"
        }
        case_darwinNixGrpcDaemonTargetJudged() {
          local s
          s=$(mktemp -d)
          local -x C5_TOP_101=agent-134M C5_TOP_202=process-102M
          run darwinWithNixGrpcDaemon "$s" darwin-healthy up 0 && run darwinWithNixGrpcDaemon "$s" darwin-healthy up 1 \
            && grep -qx 'otel-envelope: C2 targets: FAIL nix-grpc-daemon down on this run and the previous one' "$work/out" \
            && [ "$(grep -c ': FAIL' "$work/out")" = 1 ]
        }
        # That collector's own envelope still fails when it is down, on
        # NixOS and on stibnite.
        case_agentSessionCollectorDown() {
          local s d
          s=$(mktemp -d)
          d=$(mktemp -d)
          local -x C5_TOP_303=agent-session-639M
          run agentSession "$s" down down 0 && run agentSession "$s" down down 1 \
            && grep -q '^otel-envelope: C1 telemetry: FAIL' "$work/out" \
            && run darwinAgentSession "$d" down down 0 && run darwinAgentSession "$d" down down 1 \
            && grep -q '^otel-envelope: C1 telemetry: FAIL' "$work/out"
        }
        case_darwinLangfuseSendFailed() {
          local s
          s=$(mktemp -d)
          local -x C5_TOP_303=agent-session-639M
          run darwinAgentSession "$s" agent-session-langfuse-healthy down 0 \
            && run darwinAgentSession "$s" agent-session-langfuse-send-failed down 0
        }

        for c in "$@"; do
          current=$c
          if "case_$c"; then
            echo "''${RESULT_PREFIX:-}ok: $c"
          else
            echo "''${RESULT_PREFIX:-}FAIL: $c"
            echo "$c" >> "$FAILED_CASES"
          fi
        done
      '';

      caseNames = [
        "healthy"
        "missingSendFailed"
        "noTelemetry"
        "queueFull"
        "queueSizeAbsent"
        "agentEnqueueFailed"
        "ingressEnqueueFailed"
        "ingressMeshRefused"
        "ingressOwnRefused"
        "ingressLoopbackRefused"
        "agentSessionHealthy"
        "agentSessionLocalRefused"
        "langfuseSendFailed"
        "langfuseEnqueueFailed"
        "langfuseStoreSendFailed"
        "resetAfterRecorded"
        "resetThenFailure"
        "targetDownOnce"
        "targetDownTwice"
        "secondTargetDown"
        "missThenSame"
        "longRun"
        "budgetOnlyHourly"
        "budgetBreachCarried"
        "budgetBreachCleared"
        "budgetRunStale"
        "budgetFreshState"
        "budgetAgentAt2000"
        "budgetAgentAt2001"
        "budgetBuildHour"
        "budgetDesktopHour"
        "budgetStandingAt30"
        "budgetStandingAt31"
        "budgetNamesAt200"
        "budgetNamesAt201"
        "darwinHealthy"
        "darwinOtlpRefused"
        "c5ProcessResidentOver"
        "c5AgentAt255"
        "c5AgentAt257"
        "c5AgentGigabyte"
        "c5ProcessKibibytes"
        "c5ProcessAt129"
        "c5MemUnparsable"
        "c5ProcessGone"
        "c5TopHangs"
        "c5TopHangsSixth"
        "c5TopAnswersAgain"
        "c5NotLoaded"
        "c5AgentSessionAt639"
        "c5AgentSessionAt641"
        "darwinLangfuseSendFailed"
        "agentSessionTargetExempt"
        "darwinAgentSessionTargetExempt"
        "nixGrpcDaemonTargetExempt"
        "nixGrpcDaemonExemptionOnlyItsJob"
        "darwinNixGrpcDaemonTargetJudged"
        "agentSessionCollectorDown"
      ];
      allCases = lib.concatStringsSep " " caseNames;
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        otel-envelope.class = "medium";
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        otel-envelope =
          pkgs.runCommand "otel-envelope"
            {
              nativeBuildInputs = [
                pkgs.curl
                pkgs.python3
              ];
              passthru = { inherit variants; };
            }
            ''
              set -euo pipefail
              export FAILED_CASES=$PWD/failed
              : > "$FAILED_CASES"
              ${cases} ${variantsDir "otel-envelope-variants" variants} ${allCases}
              if [ -s "$FAILED_CASES" ]; then
                echo "FAIL: cases failed: $(tr '\n' ' ' < "$FAILED_CASES")" >&2
                exit 1
              fi
              ${lib.concatStrings (
                lib.mapAttrsToList (name: m: ''
                  : > "$FAILED_CASES"
                  RESULT_PREFIX="  under ${name}: " ${cases} ${variantsDir "otel-envelope-${name}" (mutate name m)} ${m.case} > ${name}.log
                  if grep -qx ${m.case} "$FAILED_CASES"; then
                    echo "mutant ${name} rejected: ${m.case}"
                  else
                    cat ${name}.log
                    echo "FAIL: mutant ${name} passed ${m.case}" >&2
                    exit 1
                  fi
                '') mutants
              )}
              touch "$out"
            '';
      };
    };
}
