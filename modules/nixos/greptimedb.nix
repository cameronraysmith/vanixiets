# GreptimeDB telemetry store (design D3 to D7).
#
# Site-neutral and free of clan vars, so the runtime tests import it with
# their own credentials. The host supplies LoadCredential (`users` for the
# store, `admin-password` for the schema job), the R2 EnvironmentFile, the
# [storage] object-store stanza, `databases`, any `tableTtls` and any
# `tables` and `pipelines`; without a stanza the store uses GreptimeDB's
# local `File` storage under data_home.
# The memory envelope, listeners, worker pools and usage reporting are fixed
# here. The listeners, protocols, user provider, usage reporting and the object
# storage SQL may reach are assertions below. They apply to every host and test
# that imports the module. R7.1 (modules/checks/greptimedb-envelope.nix)
# checks magnetite's memory and kill-order relations.
{ config, ... }:
let
  flakeLib = config.flake.lib;
in
{
  # Set, not left to the store's default, so that fleet-alert's CheckOutgrewItsClass
  # can assert that yesterday's rows are flushed when its window opens.
  flake.lib.greptimedbAutoFlushInterval = "30m";
  flake.modules.nixos.greptimedb =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.services.greptimedb;
      settingsFormat = pkgs.formats.toml { };
      configFile = settingsFormat.generate "greptimedb.toml" cfg.settings;

      isLoopback = addr: lib.hasPrefix "127." addr;
      # GreptimeDB enables a protocol whose `enable` key is absent.
      enabledProtocols = builtins.filter (protocol: (cfg.settings.${protocol}.enable or true) != false) [
        "mysql"
        "postgres"
        "opentsdb"
        "influxdb"
        "jaeger"
      ];

      # MemoryHigh as systemd parses it: a G suffix is a power of 1024.
      memoryHigh = config.systemd.services.greptimedb.serviceConfig.MemoryHigh;
      memoryHighGiB = builtins.match "([0-9]+)G" memoryHigh;

      # The only object storage host allowed in SQL statements: the store's own
      # endpoint. An empty list would allow every host, so without an endpoint
      # this is a name that never resolves (RFC 2606).
      endpointHost =
        let
          parts = builtins.match "https?://([^/]+)(/.*)?" (cfg.settings.storage.endpoint or "");
        in
        if parts == null then "none.invalid" else builtins.head parts;

      envelope = flakeLib.greptimedbEnvelope pkgs {
        url = "http://${cfg.settings.http.addr}";
        databases = lib.attrNames cfg.databases;
        unit = "greptimedb.service";
        loadedUsersHashFile = "/run/greptimedb/loaded-users.sha256";
        zfsPackage = config.boot.zfs.package;
        systemdPackage = config.systemd.package;
      };

      httpUrl = "http://${cfg.settings.http.addr}";

      storeCopy = pkgs.writeShellApplication {
        name = "greptimedb-store-copy";
        runtimeInputs = [
          config.boot.zfs.package
          config.systemd.package
          pkgs.coreutils
          pkgs.jq
          pkgs.rclone
        ];
        text = ''
          ${lib.toShellVars {
            inherit (cfg) dataset;
            inherit (cfg.settings.storage) bucket endpoint region;
            root = lib.removeSuffix "/" cfg.settings.storage.root;
            credentials = config.systemd.services.greptimedb.serviceConfig.EnvironmentFile;
          }}
          ${builtins.readFile ./greptimedb/store-copy.sh}'';
      };

      # Static-user hardening following modules/nixos/omnigent.nix:147-161.
      hardening = {
        UMask = "0077";
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectKernelLogs = true;
        ProtectControlGroups = true;
        RestrictSUIDSGID = true;
        RestrictAddressFamilies = [
          "AF_UNIX"
          "AF_INET"
          "AF_INET6"
        ];
      };

      # Records which users file the running store loaded, for R7.4: the
      # envelope compares it with the generator's public users-sha256. A
      # sha256 of 256-bit hex passwords is not reversible, so neither hash
      # leaks anything usable. Written via rename so a restart with a
      # preserved runtime directory never writes into a 0444 file.
      recordLoadedUsers = pkgs.writeShellApplication {
        name = "greptimedb-record-loaded-users";
        runtimeInputs = [ pkgs.coreutils ];
        text = ''
          sha256sum < "$CREDENTIALS_DIRECTORY/users" | cut -d ' ' -f 1 > /run/greptimedb/loaded-users.sha256.tmp
          chmod 0444 /run/greptimedb/loaded-users.sha256.tmp
          mv -f /run/greptimedb/loaded-users.sha256.tmp /run/greptimedb/loaded-users.sha256
        '';
      };

      # CREATE ... IF NOT EXISTS is a no-op on an existing database, so the
      # ALTER is what applies a changed TTL (design F1).
      schemaStatements = lib.concatMap (database: [
        "CREATE DATABASE IF NOT EXISTS ${database}"
        "ALTER DATABASE ${database} SET 'ttl'='${cfg.databases.${database}}'"
      ]) (lib.attrNames cfg.databases);

      # Tables and ingest pipelines (design D5), applied after the databases
      # as admin. With both options empty the script gains nothing, so a host
      # that sets neither runs the script it ran before.
      tableStatements = lib.concatLists (
        lib.mapAttrsToList (
          database: statements: map (statement: { inherit database statement; }) statements
        ) cfg.tables
      );
      pipelineUploads = lib.concatLists (
        lib.mapAttrsToList (
          database: pipelines:
          lib.mapAttrsToList (name: yaml: {
            inherit database name;
            file = pkgs.writeText "greptimedb-pipeline-${database}-${name}.yaml" yaml;
          }) pipelines
        ) cfg.pipelines
      );
      # /v1/sql answers 200 only on success
      # (GreptimeTeam/greptimedb@v1.2.1:src/servers/src/error.rs:933-935), and
      # the pipeline API takes the first multipart field as the pipeline's
      # YAML (src/servers/src/http/event.rs:137-175, :293-325). The answer
      # goes to a file under PrivateTmp, so its status is judged on its own.
      objectsScript = lib.optionalString (tableStatements != [ ] || pipelineUploads != [ ]) (
        "\n"
        + ''
          answer="$(mktemp)"
          expect_200() {
            cat "$answer"
            echo
            if [ "$1" != 200 ]; then
              echo "greptimedb-schema: $2 answered HTTP $1" >&2
              exit 1
            fi
          }
          database_sql() {
            local status
            status="$(printf 'user = "admin:%s"\n' "$password" |
              curl --silent --show-error --max-time 90 --config - --output "$answer" --write-out '%{http_code}' \
                --data-urlencode "sql=$2" "${httpUrl}/v1/sql?db=$1")"
            expect_200 "$status" "the statement on $1"
          }
          upload_pipeline() {
            local status
            status="$(printf 'user = "admin:%s"\n' "$password" |
              curl --silent --show-error --max-time 90 --config - --output "$answer" --write-out '%{http_code}' \
                --form "file=@$3" "${httpUrl}/v1/pipelines/$2?db=$1")"
            expect_200 "$status" "pipeline $2 on $1"
          }

          ${lib.concatMapStringsSep "\n" (
            table: "database_sql ${lib.escapeShellArg table.database} ${lib.escapeShellArg table.statement}"
          ) tableStatements}
          ${lib.concatMapStringsSep "\n" (
            pipeline:
            "upload_pipeline ${lib.escapeShellArg pipeline.database} ${lib.escapeShellArg pipeline.name} ${pipeline.file}"
          ) pipelineUploads}
        ''
      );

      # The store has no readiness notification, so the job polls /health
      # (design F7): 60 tries 2 s apart, each cut at 5 s, so a store that
      # accepts the connection and never answers fails the job within
      # 7 minutes. The password reaches curl on stdin through the printf
      # builtin, never on a command line. Each statement gets 90 s, past
      # the store's own 60 s DDL timeout, so a hung connection fails the
      # job rather than holding it, and the units ordered after it,
      # forever.
      schema = pkgs.writeShellApplication {
        name = "greptimedb-schema";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.curl
        ];
        text = ''
          password="$(cat "$CREDENTIALS_DIRECTORY/admin-password")"

          attempt=0
          until curl --silent --fail --max-time 5 --output /dev/null ${httpUrl}/health; do
            attempt=$((attempt + 1))
            if [ "$attempt" -ge 60 ]; then
              echo "greptimedb-schema: ${httpUrl}/health did not answer in 60 tries" >&2
              exit 1
            fi
            sleep 2
          done

          sql() {
            printf 'user = "admin:%s"\n' "$password" |
              curl --silent --show-error --fail-with-body --max-time 90 --config - \
                --data-urlencode "sql=$1" ${httpUrl}/v1/sql || {
                echo
                echo "greptimedb-schema: a statement on the databases failed" >&2
                exit 1
              }
            echo
          }

          ${
            lib.concatMapStringsSep "\n" (statement: "sql ${lib.escapeShellArg statement}") schemaStatements
          }${objectsScript}
        '';
      };
    in
    {
      options.services.greptimedb = {
        package = lib.mkPackageOption pkgs "greptimedb-bin" { };
        settings = lib.mkOption {
          inherit (settingsFormat) type;
          default = { };
          description = "GreptimeDB standalone configuration, rendered to TOML (upstream config/standalone.example.toml).";
        };
        dataset = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          example = "zroot/root/greptimedb";
          description = "ZFS dataset mounted at storage.data_home. If set, greptimedb-store-copy is installed, which backs up and restores the dataset together with the storage.root prefix of the S3 bucket, for upgrades and rollbacks.";
        };
        databases = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          default = { };
          example = {
            fleet = "30d";
          };
          description = "Databases the schema job creates, each mapped to the TTL it sets with ALTER DATABASE.";
        };
        tableTtls = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          default = { };
          example = {
            "fleet.logs" = "14d";
          };
          description = "Tables, as `<database>.<table>`, allowed a TTL of their own instead of their database's, each mapped to that TTL; greptimedb-envelope fails on any other table TTL.";
        };
        tables = lib.mkOption {
          type = lib.types.attrsOf (lib.types.listOf lib.types.str);
          default = { };
          description = "Statements, per database, that the schema job issues through /v1/sql?db=<database> as admin after the databases, in order; any answer but 200 fails the job.";
        };
        pipelines = lib.mkOption {
          type = lib.types.attrsOf (lib.types.attrsOf lib.types.str);
          default = { };
          description = "Ingest pipelines, as `<database>.<name>` mapped to the pipeline's YAML, that the schema job uploads to /v1/pipelines/<name>?db=<database> as admin after the tables; any answer but 200 fails the job, and each upload stores a new version.";
        };
      };

      config = {
        assertions = [
          {
            assertion =
              isLoopback cfg.settings.http.addr
              && (
                !(cfg.settings.http.enable_api_server or false)
                || isLoopback (cfg.settings.http.api_server_addr or "")
              );
            message = "services.greptimedb.settings.http.addr (and api_server_addr when enable_api_server) must be in 127.0.0.0/8 (ADR-007 E7.1).";
          }
          {
            assertion = isLoopback cfg.settings.grpc.bind_addr;
            message = "services.greptimedb.settings.grpc.bind_addr must be in 127.0.0.0/8: GreptimeDB has no switch to disable gRPC (design D4).";
          }
          {
            assertion = enabledProtocols == [ ];
            message = "services.greptimedb: ${lib.concatStringsSep ", " enabledProtocols} must be disabled (`enable = false`); no ADR consumes them and each adds a listener (ADR-007 E7.1).";
          }
          {
            assertion = lib.hasPrefix "static_user_provider:" (cfg.settings.user_provider or "");
            message = "services.greptimedb.settings.user_provider must name a static user provider; without one every /v1/ path answers unauthenticated (ADR-007 E7.1).";
          }
          {
            assertion = (cfg.settings.enable_telemetry or true) == false;
            message = "services.greptimedb.settings.enable_telemetry must be false; GreptimeDB reports usage to its vendor when the key is absent (ADR-001 R1.4).";
          }
          {
            assertion =
              (cfg.settings.query.remote_allowed_hosts or [ ]) == [ endpointHost ]
              && (cfg.settings.query.allow_server_credentials or true) == false;
            message = "services.greptimedb.settings.query: remote_allowed_hosts must be [ \"${endpointHost}\" ] and allow_server_credentials false, so that COPY and external tables reach only the store's endpoint and only with credentials of their own.";
          }
          {
            assertion =
              cfg.dataset == null
              ||
                (cfg.settings.storage.type or "File") == "S3"
                && builtins.match "[^/].*[^/]/?" (cfg.settings.storage.root or "") != null;
            message = "services.greptimedb.dataset requires settings.storage.type = \"S3\" and a non-empty settings.storage.root: greptimedb-store-copy restore deletes every object under that prefix that is not in the backup.";
          }
          {
            assertion = memoryHighGiB != null;
            message = "services.greptimedb: greptimedb.service MemoryHigh must be whole gibibytes (\"<n>G\"); greptimedb-envelope derives its anonymous-memory threshold from it";
          }
        ];

        environment.systemPackages = lib.optional (cfg.dataset != null) storeCopy;

        users.users.greptimedb = {
          isSystemUser = true;
          group = "greptimedb";
        };
        users.groups.greptimedb = { };

        services.greptimedb.settings = {
          enable_telemetry = false;
          user_provider = "static_user_provider:file:/run/credentials/greptimedb.service/users";
          max_in_flight_write_bytes = "128MB";
          write_bytes_exhausted_policy = "wait";
          # 0 means unlimited. The limit applies to region reads, and a query
          # fails if a read waits longer than
          # concurrent_query_limiter_timeout, so dashboard load could make alert
          # rule queries fail. Queries that exhaust query.memory_pool_size fail
          # immediately; StoreQueryFailing fires when alert rule queries fail
          # for 3 min.
          max_concurrent_queries = 0;
          runtime = {
            global_rt_size = 4;
            compact_rt_size = 2;
          };
          http = {
            addr = "127.0.0.1:4000";
            enable_api_server = false;
            # Terminates hanging queries (see query.parallelism). Must exceed
            # the longest timeout of the automated clients, 90 s.
            timeout = "120s";
          };
          grpc.bind_addr = "127.0.0.1:4001";
          mysql.enable = false;
          postgres.enable = false;
          opentsdb.enable = false;
          influxdb.enable = false;
          # The PromQL query API is registered only with prom_store (v1.2.1 src/frontend/src/server.rs:130-158).
          prom_store.enable = true;
          jaeger.enable = false;
          query = {
            memory_pool_size = "512MB";
            # In 1.3.3 some queries with nested joins, such as PromQL's
            # `a unless (b and c)`, hang with two or more partitions
            # (apache/datafusion#28034). The default is one partition per CPU,
            # and each partition of a sort or join reserves its own share of
            # memory_pool_size.
            parallelism = 1;
            remote_allowed_hosts = [ endpointHost ];
            allow_server_credentials = false;
          };
          storage.data_home = "/var/lib/greptimedb";
          region_engine = [
            {
              mito = {
                auto_flush_interval = flakeLib.greptimedbAutoFlushInterval;
                global_write_buffer_size = "256MB";
                scan_memory_limit = "512MB";
                scan_memory_on_exhausted = "fail";
                experimental_compaction_memory_limit = "256MB";
                max_background_compactions = 2;
                max_background_flushes = 2;
                page_cache_size = "256MB";
                sst_meta_cache_size = "64MB";
                vector_cache_size = "32MB";
                selector_result_cache_size = "32MB";
                range_result_cache_size = "32MB";
                prefilter_result_cache_size = "32MB";
                # ADR-007: the write cache is capped at 4 GiB on the 16G dataset.
                write_cache_size = "4GiB";
              };
            }
          ];
          # Journal only.
          logging.dir = "";
          # ADR-007: no event recorder, so no unrequested 90-day table.
          event_recorder.event_types = [ ];
        };

        systemd.services.greptimedb = {
          description = "GreptimeDB telemetry store";
          wantedBy = [ "multi-user.target" ];
          after = [ "network.target" ];
          startLimitIntervalSec = 0;
          # A missing dataset fails the unit instead of filling the root dataset.
          unitConfig.RequiresMountsFor = [ "/var/lib/greptimedb" ];
          serviceConfig = hardening // {
            ExecStartPre = lib.getExe recordLoadedUsers;
            ExecStart = "${lib.getExe cfg.package} standalone start --config-file ${configFile}";
            User = "greptimedb";
            Group = "greptimedb";
            StateDirectory = "greptimedb";
            StateDirectoryMode = "0700";
            RuntimeDirectory = "greptimedb";
            RuntimeDirectoryMode = "0755";
            WorkingDirectory = "/var/lib/greptimedb";
            Restart = "on-failure";
            RestartSec = 30;
            # Kill order under host OOM: evaluator 900, store 500, collector 300.
            MemoryHigh = "3G";
            MemoryMax = "4G";
            MemorySwapMax = "0";
            OOMScoreAdjust = 500;
            CPUWeight = 20;
          };
        };

        systemd.services.greptimedb-schema = {
          description = "GreptimeDB databases and retention";
          # Starting the store, not only restarting it, starts the schema job
          # again (S3 review F9).
          wantedBy = [
            "multi-user.target"
            "greptimedb.service"
          ];
          requires = [ "greptimedb.service" ];
          after = [ "greptimedb.service" ];
          partOf = [ "greptimedb.service" ];
          serviceConfig = hardening // {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = lib.getExe schema;
            User = "greptimedb";
            Group = "greptimedb";
          };
        };

        # Runtime envelope (design D12), run hourly as the regulator account.
        # The host supplies LoadCredential=regulator-password and the
        # GREPTIMEDB_ENVELOPE_{DATASET,QUOTA_BYTES,RESERVATION_BYTES,USERS_SHA256_FILE}
        # environment, so this module stays free of clan vars. /dev/zfs stays
        # visible (no PrivateDevices) for `zfs get`, and systemd-journal lets
        # the run read the unit's OOM records.
        systemd.services.greptimedb-envelope = {
          restartIfChanged = false;
          description = "GreptimeDB runtime envelope";
          after = [ "greptimedb.service" ];
          environment = {
            GREPTIMEDB_ENVELOPE_ANON_MAX_BYTES = toString (
              lib.toInt (builtins.head memoryHighGiB) * 1024 * 1024 * 1024
            );
            GREPTIMEDB_ENVELOPE_DISK_USED_MAX_PERCENT = "80";
            GREPTIMEDB_ENVELOPE_SST_MAX_BYTES = toString (50 * 1024 * 1024 * 1024);
            GREPTIMEDB_ENVELOPE_TABLE_TTLS_FILE = "${flakeLib.greptimedbTableTtlsFile pkgs cfg.tableTtls}";
          };
          serviceConfig = {
            Type = "oneshot";
            ExecStart = lib.getExe envelope;
            DynamicUser = true;
            SupplementaryGroups = [ "systemd-journal" ];
            StateDirectory = "greptimedb-envelope";
            UMask = "0077";
            NoNewPrivileges = true;
            PrivateTmp = true;
            ProtectSystem = "strict";
            ProtectHome = true;
            ProtectKernelTunables = true;
            ProtectKernelModules = true;
            ProtectKernelLogs = true;
            ProtectControlGroups = true;
            RestrictSUIDSGID = true;
            RestrictAddressFamilies = [
              "AF_UNIX"
              "AF_INET"
              "AF_INET6"
            ];
          };
        };

        systemd.timers.greptimedb-envelope = {
          description = "Hourly GreptimeDB runtime envelope";
          wantedBy = [ "timers.target" ];
          timerConfig = {
            # UTC, so a daylight-saving host zone cannot skip an hour.
            OnCalendar = "hourly UTC";
            Persistent = true;
            RandomizedDelaySec = "5m";
          };
        };
      };
    };
}
