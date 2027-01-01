# What agent.nix, ingress.nix and service.nix share: the NixOS module
# flake.modules.nixos.otel-collector-core, which both fragments import, and the
# paths, names and queue sizes in flake.lib.otelCollector.
{ config, ... }:
let
  flakeLib = config.flake.lib;

  stateDir = "/var/lib/opentelemetry-collector";
  credentialsDir = "/run/credentials/opentelemetry-collector.service";

  # The agent-session collector, a unit of its own on agent-telemetry hosts
  # (agent-session-telemetry design D14): its state, its credentials, its
  # own telemetry port, and on the ingress host the loopback receiver it
  # hands its output to over mTLS.
  agentSessionUnit = "otel-agent-session";
  agentSessionStateDir = "/var/lib/${agentSessionUnit}";
  agentSessionCredentials = "/run/credentials/${agentSessionUnit}.service";
  agentSessionTelemetryPort = 8890;
  loopbackHandoff = flakeLib.agentSessionHandoff.address;

  mib = n: n * 1024 * 1024;

  # Persistent queue per exporter: at least 24 h of fleet and, for the
  # ingress collector process alone, under 640 MiB in total (ADR-003
  # envelope as amended 2026-11-23; darwin-agent-session-telemetry design
  # D35), asserted by checks.x86_64-linux.otel-collector-config. fleet's 480
  # MiB holds 29.4 h at the measured fleetBytesPerMinute. devloop's 53 MiB is
  # split between its metrics and its six tables, ci_attribute holding about
  # a day of store outage on the busiest day (S2 design D4); eval_run's 4 MiB
  # holds months of nixbot's roughly 100 evaluation lines a day, and
  # runtime_test_result's 1 MiB years of pyrite's weekly run, one line of
  # about 400 B per runtime test (declare-test-size-classes design D11). agent's 62
  # MiB is split between its metrics and its session events, each holding
  # about 2 h of three agent-telemetry hosts' assumed output while the store
  # is down (agent-session-telemetry design D10; darwin-agent-session-
  # telemetry design D7).
  queueBytes = {
    fleet = mib 480;
    devloop = mib 4;
    agent = mib 16;
    agent_session_event = mib 46;
    # Agent spans (design D13, D15): flake.lib.agentSessionHandoff's
    # 12,582,912 B holds about 17 min of three agent-telemetry hosts at
    # agentSpanBytesPerMinute while the store is down; a full queue refuses
    # the hand-off as retryable, so each host's agent-session collector then
    # holds the rest in its own queue.
    agent_span = flakeLib.agentSessionHandoff.spanQueueBytes;
    # Of one app without visitors these hold hours.
    app = mib 2;
    app_span = mib 2;
    devloop_ci_attribute = mib 32;
    devloop_ci_build = mib 4;
    devloop_batch_event = mib 4;
    devloop_deploy_record = mib 4;
    devloop_eval_run = mib 4;
    devloop_runtime_test_result = mib 1;
    # Fifteen devloop tables beyond those 53 MiB, 1 MiB each where no other
    # number stands. That holds months of main's few dozen pushes and their
    # exports, the scheduled runs and the merge queue's few dozen lines a day. It
    # also holds the alert evaluator's few transitions, the deployer's few
    # requests, and the 96 heads of `deploy`, the releases and main's 192 heads a
    # day.
    # What fleet-records makes of them is about 40 rows an hour. Of the
    # fleet's accepted logins it holds days, and of the titles of main's
    # commits, about 300 a day at 300 B, a week.
    devloop_mq_event = mib 1;
    devloop_main_event = mib 1;
    devloop_scheduled_run = mib 1;
    devloop_alert_event = mib 1;
    devloop_login_event = mib 1;
    devloop_deploy_request = mib 1;
    # Their first run writes 90 days at once.
    devloop_episode = mib 2;
    devloop_deploy = mib 2;
    devloop_rule_change = mib 1;
    devloop_look = mib 1;
    devloop_release = mib 1;
    devloop_deploy_head = mib 1;
    devloop_main_head = mib 1;
    devloop_commit_title = mib 1;
    devloop_export = mib 1;
  };

in
{
  # Imported by both roles. `package` accepts a single definition, and the
  # shared key makes the module system load this module once on a machine
  # holding both roles. The agent pipelines and `metrics/ingress` start with
  # this limiter; the per-database pipelines behind the routing connector only
  # strip the routing attribute (ADR-003 item 8; envelope 384 MiB under
  # MemoryMax 512M).
  flake.modules.nixos.otel-collector-core = {
    key = "vanixiets/otel-collector-core";
    imports = [
      (
        {
          config,
          lib,
          pkgs,
          ...
        }:
        {
          options.vanixiets.otelCollector = {
            ingress = lib.mkOption {
              type = lib.types.bool;
              default = false;
              description = ''
                Whether this host runs the ingress, set by
                flake.modules.nixos.otel-collector-ingress: the agent's
                pipelines then end in the in-process `forward` connector
                instead of the mTLS exporters to magnetite's otlp/mesh receiver.
              '';
            };
            caFile = lib.mkOption {
              type = lib.types.nullOr lib.types.path;
              default = null;
              description = ''
                The otel-ca certificate as a store path, which the agent's
                exporters and the ingress receiver trust; a new CA changes the
                configuration and so restarts the collector.
              '';
            };
            smartDevices = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ ];
              description = ''
                NVMe devices read by a loopback smartctl exporter that the
                agent scrapes; none when empty.
              '';
            };
            agentTelemetry = lib.mkOption {
              type = lib.types.bool;
              default = false;
              description = ''
                Whether this host runs the agent-session collector,
                otel-agent-session.service: the loopback receiver `otlp/local`
                on 127.0.0.1:4318 and the pipelines `metrics/agent-session`,
                `logs/agent-session` and `traces/agent-session`, in a unit of
                their own beside the host's collector (agent-session-telemetry
                design D3, D8, D14). Set by the clan agent role from the
                host's flake.lib.observabilityHosts row; the agent-telemetry
                home module configures the emitters only where it is true.
              '';
            };
            langfuse = lib.mkOption {
              type = lib.types.bool;
              default = false;
              description = ''
                Whether the agent-session collector also sends its agent
                spans to Langfuse Cloud (agent-session-telemetry design D16):
                the connector forward/langfuse fans traces/agent-session's
                output, after every allow-list, cut and mask, out to
                traces/langfuse, which exports to Langfuse over OTLP/HTTP with
                a short finite retry. Set by the clan agent role from the
                host's flake.lib.observabilityHosts row; requires
                agentTelemetry.
              '';
            };
            apps = lib.mkOption {
              type = lib.types.attrsOf (
                lib.types.submodule {
                  options = {
                    port = lib.mkOption {
                      type = lib.types.port;
                      description = "Loopback port on which the collector takes this app's spans and measurements, over HTTP.";
                    };
                    environment = lib.mkOption {
                      type = lib.types.enum [
                        "staging"
                        "production"
                      ];
                      description = "What the collector writes into `deployment.environment.name`, whatever the app says of itself.";
                    };
                  };
                }
              );
              default = { };
              description = ''
                Web apps on the ingress host whose telemetry goes into the
                store's database `app`, each through a receiver of its own.
                Everything on the host may send there.
              '';
            };
            agentSessionSettings = lib.mkOption {
              type = (pkgs.formats.yaml { }).type;
              default = { };
              description = ''
                The agent-session collector's configuration, rendered by the
                agent fragment where agentTelemetry is true and empty
                elsewhere; otel-agent-session.service runs it, and the checks
                and the fleet-ingress test read it (design D14).
              '';
            };
            envelopeBudget = lib.mkOption {
              type = lib.types.nullOr (
                lib.types.submodule {
                  options = {
                    storeUrl = lib.mkOption { type = lib.types.str; };
                    notifiedUnits = lib.mkOption { type = lib.types.attrsOf (lib.types.listOf lib.types.str); };
                    databases = lib.mkOption { type = lib.types.attrsOf lib.types.str; };
                  };
                }
              );
              default = null;
              description = ''
                flake.lib.otelEnvelope's `budget`, set by the clan ingress
                role: otel-envelope then also judges the store's series and
                row budget hourly as the store's `regulator`, whose password
                it loads as the regulator-password credential (design D8).
              '';
            };
            devloopRecordFiles = lib.mkOption {
              type = lib.types.attrsOf (
                lib.types.submodule {
                  options = {
                    file = lib.mkOption {
                      type = lib.types.str;
                      description = "The JSON-lines file the host appends one record per line to.";
                    };
                    table = lib.mkOption {
                      type = lib.types.str;
                      description = "The devloop table, a key of otelCollectorSchema.devloop.tables, whose allow-listed columns each line carries.";
                    };
                    group = lib.mkOption {
                      type = lib.types.nullOr lib.types.str;
                      default = null;
                      description = "The group that may read the file, which the collector then joins; null where every user may.";
                    };
                    rotated = lib.mkOption {
                      type = lib.types.bool;
                      default = false;
                      description = "Whether the host moves a full file to `<file>.1` and begins a new one; the receiver then reads both.";
                    };
                  };
                }
              );
              default = { };
              description = ''
                The host's JSON-lines record files the agent role ships into
                devloop, each through file_log/<name> (S4 design D5;
                declare-test-size-classes design D11). The agent role lists
                the deploy record as `deploy-record`, the receiver id magnetite
                has used since S2; a host adds its own files beside it.
              '';
            };
            journalctlAllBoots = lib.mkOption {
              type = lib.types.package;
              readOnly = true;
              default = pkgs.writeShellScript "journalctl-all-boots" ''
                exec ${config.systemd.package}/bin/journalctl --boot=all "$@"
              '';
              defaultText = lib.literalMD "a script that runs the host's `journalctl --boot=all` with its arguments";
              description = ''
                The journalctl_path of every journald receiver. The receiver
                always runs `journalctl --follow` with no boot option, and
                systemd's journalctl then reads only the current boot, so a
                first start or a replay would skip every line written before
                the last reboot, including those after the stored cursor.
              '';
            };
          };

          config = {
            services.opentelemetry-collector = {
              enable = true;
              package = pkgs.opentelemetry-collector-contrib;
              settings.processors.memory_limiter = {
                check_interval = "1s";
                limit_mib = 384;
              };
              # Every exporter's persistent queue, and the file and journal
              # receivers' offsets.
              settings.extensions.file_storage = {
                directory = "${stateDir}/queue";
                create_directory = true;
              };
              settings.service.extensions = [ "file_storage" ];
            };
            # nixpkgs restarts the collector after 100 ms, so five quick start
            # failures would hit systemd's default start limit and leave it
            # failed for good.
            systemd.services.opentelemetry-collector = {
              startLimitIntervalSec = 0;
              serviceConfig.RestartSec = "5s";
            };
          };
        }
      )
    ];
  };

  flake.lib.otelCollector = {
    inherit
      credentialsDir
      agentSessionUnit
      agentSessionStateDir
      agentSessionCredentials
      agentSessionTelemetryPort
      loopbackHandoff
      mib
      queueBytes
      ;
  };
}
