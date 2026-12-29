# Renders ./instance.nix for a NixOS host, `vanixiets.ironstar.<name>`: unit,
# user, directory, the client's secret, nginx where this host answers browsers,
# the nightly copy and the command `ironstar-<name>`.
{ config, ... }:
let
  inherit (config.flake) modules;
  unitOf = name: "ironstar-${name}";

  module =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (lib) mkOption types;
      cfg = config.vanixiets.ironstar;
      json = pkgs.formats.json { };

      hostOptions =
        { name, config, ... }:
        {
          options = {
            followsLink = mkOption {
              type = types.nullOr types.str;
              default = null;
              description = "In place of `package`: run the build of ironstar that this link leads to, and go on with a new one within five minutes, for a trial copy that is always the newest version. Nobody has signed for that code, so such an instance needs `madeUpData` and `reachesOnly`, and has neither the nightly copy nor the command. A timer starts it, not a switch of the system.";
            };
            port = mkOption {
              type = types.port;
              default = 8170;
              description = "Loopback port of the program.";
            };
            stateDirectory = mkOption {
              type = types.path;
              default = "/var/lib/${unitOf name}";
              defaultText = lib.literalExpression ''"/var/lib/ironstar-<name>"'';
              description = "The one directory with its state: the database, which no other program may open while it runs, `sqlite3` included, and the folder `tables`, in which nothing may be changed by hand.";
            };
            backupDirectory = mkOption {
              type = types.str;
              readOnly = true;
              default = "${toString config.stateDirectory}/backups";
              defaultText = lib.literalMD "a directory in `stateDirectory`";
              description = "Where the nightly copies are, for the host's backup to take in a job that begins when `ironstar-<name>-copy` has ended: `ironstar_<unix time>.db`, for three days, and the folder `tables`, which belongs to each of them. A copy has its name only once it is whole. They hold everything people wrote, unencrypted.";
            };
            backupPaths = mkOption {
              type = types.listOf types.str;
              readOnly = true;
              default = [
                config.backupDirectory
                "${config.backupDirectory}/tables"
              ];
              defaultText = lib.literalMD "`backupDirectory` and the folder `tables` in it";
              description = "The directory of the copies, and the folder in it that belongs to each copy, for a job that takes one copy and has to be told what goes along.";
            };
            reachesOnly = mkOption {
              type = types.nullOr types.str;
              default = null;
              example = "192.0.2.1";
              description = "The address of the sign-in server, when the program shall be able to open a connection to nothing else than port 443 there and its `collector`, not even on loopback. Whatever else that address serves at this port stays open to it. The name of the sign-in server has to be in /etc/hosts, because the program then reaches no name server.";
            };
            signIn = mkOption {
              type = types.nullOr (
                types.submodule {
                  options = {
                    clientSecret = mkOption {
                      type = types.nullOr types.str;
                      default = null;
                      example = "rauthy-example-client-ironstar";
                      description = "The `vanixiets.secrets` entry with the client's secret in its file `secret`, where this host has one already because the sign-in server runs on it. Null declares `ironstar-<name>-client`, which a person enters.";
                    };
                    nginx = mkOption {
                      type = types.bool;
                      default = true;
                      description = "Whether this host's nginx answers browsers at `domain`, with a certificate. The host then needs an entry `flake.fleet.webServices.<domain>`, whose `reach` says who may reach it. With false something else has to end TLS and pass requests on to `port`, with the browser's `Host`, without holding answers back, and without `/health`, which answers everybody.";
                    };
                  };
                }
              );
            };
          };
        };

      secretOf =
        name: instance:
        if instance.signIn.clientSecret != null then
          instance.signIn.clientSecret
        else
          "${unitOf name}-client";
      withSignIn = lib.filterAttrs (_: instance: instance.signIn != null) cfg;
      # What follows a link would run outside of its unit there.
      withCommands = lib.filterAttrs (_: instance: instance.followsLink == null) cfg;
      withNginx = lib.filterAttrs (_: instance: instance.signIn.nginx) withSignIn;

      renderFor =
        name: instance:
        instance.render {
          name = unitOf name;
          address = "127.0.0.1";
          inherit (instance) port;
          stateDirectory = toString instance.stateDirectory;
          tablesDirectory = "${toString instance.stateDirectory}/tables";
          # The unit's credentials.
          secretsDirectory = "%d";
        };
      # The program's commands take the server's settings.
      commandEnvironment =
        name: instance:
        lib.filterAttrs (
          setting: _:
          lib.elem setting [
            "IRONSTAR_DATABASE"
            "IRONSTAR_DATA_DIR"
            "RUST_LOG"
          ]
        ) (renderFor name instance).environment;
      programOf =
        name: instance:
        if instance.followsLink == null then
          lib.getExe instance.package
        else
          "${instance.followsLink}/bin/ironstar";
      descriptionOf =
        name: instance:
        json.generate "${unitOf name}.json" {
          unit = unitOf name;
          program = programOf name instance;
          environment = commandEnvironment name instance;
          stateDirectory = toString instance.stateDirectory;
          inherit (instance) backupDirectory;
          health = "http://127.0.0.1:${toString instance.port}${instance.health}";
        };
      helper = lib.getExe pkgs.ironstar-instance;

      # ironstar has no version of its own between releases, so the hash of its
      # store path stands for the build. Behind a link it is known at the start.
      startWithBuild = pkgs.writeShellScript "ironstar-with-build" ''
        program=$(${lib.getExe' pkgs.coreutils "realpath"} "$1") && shift
        build=''${program#/nix/store/}
        export OTEL_RESOURCE_ATTRIBUTES="$OTEL_RESOURCE_ATTRIBUTES,vanixiets.build=''${build%%-*}"
        exec "$program" "$@"
      '';

      # The port of `collector`, or null where that is not on 127.0.0.1.
      collectorPort =
        instance:
        let
          found = builtins.match "http://127\\.0\\.0\\.1:([0-9]+)" instance.collector;
        in
        if found == null then null else lib.head found;

      # By the user, because the unit shares the host's network: a sign-in server
      # may judge by the address who may come in. Answers to whoever opened the
      # connection are let through, and so is the question of `ExecStartPost`.
      connectionRules =
        name: instance:
        let
          unit = unitOf name;
          family = if lib.hasInfix ":" instance.reachesOnly then "ip6" else "ip";
        in
        pkgs.writeText "${unit}.nft" ''
          table inet ${unit}
          delete table inet ${unit}
          table inet ${unit} {
            chain output {
              type filter hook output priority filter;
              meta skuid "${unit}" jump limited
            }
            chain limited {
              ct state established,related accept
              ${family} daddr ${instance.reachesOnly} tcp dport 443 accept
              ip daddr 127.0.0.1 tcp dport ${toString instance.port} accept
              ${lib.optionalString (
                instance.collector != null
              ) "ip daddr 127.0.0.1 tcp dport ${collectorPort instance} accept"}
              reject
            }
          }
        '';

      hardening = {
        CapabilityBoundingSet = "";
        LockPersonality = true;
        MemoryDenyWriteExecute = true;
        NoNewPrivileges = true;
        InaccessiblePaths = "-/nix/var/nix/daemon-socket";
        PrivateDevices = true;
        PrivateTmp = true;
        ProcSubset = "pid";
        ProtectClock = true;
        ProtectControlGroups = true;
        ProtectHome = true;
        ProtectHostname = true;
        ProtectKernelLogs = true;
        ProtectKernelModules = true;
        ProtectKernelTunables = true;
        ProtectProc = "invisible";
        ProtectSystem = "strict";
        RemoveIPC = true;
        RestrictNamespaces = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
        SystemCallArchitectures = "native";
        SystemCallFilter = [
          "@system-service"
          "~@privileged @resources"
        ];
        SystemCallErrorNumber = "EPERM";
        UMask = "0077";
      };

      perInstance = f: lib.mkMerge (lib.mapAttrsToList f cfg);
      perSignIn = f: lib.mkMerge (lib.mapAttrsToList f withSignIn);
      instances = lib.attrValues cfg;
    in
    {
      # Declares vanixiets.secrets on a host without the NixOS base.
      imports = [ modules.nixos.secrets ];

      options.vanixiets.ironstar = mkOption {
        type = types.attrsOf (
          types.submoduleWith {
            class = "service";
            modules = [
              modules.service.ironstar
              hostOptions
            ];
          }
        );
        default = { };
        description = "ironstar servers, each with its own user, state directory, port and people. The command `ironstar-<name> restore <file>`, for root, puts a copy in the place of the database and its tables.";
      };

      config = lib.mkIf (cfg != { }) {
        assertions = [
          {
            assertion = lib.all (name: builtins.match "[a-z][a-z0-9]{0,14}" name != null) (lib.attrNames cfg);
            message = "vanixiets.ironstar: an instance's name is at most 15 lower-case letters and digits: ${toString (lib.attrNames cfg)}.";
          }
          {
            # A reload of such a firewall deletes every table that it did not make.
            assertion =
              lib.all (instance: instance.reachesOnly == null) instances
              || !(config.networking.nftables.enable && config.networking.nftables.flushRuleset);
            message = "vanixiets.ironstar: `reachesOnly` does not hold with `networking.nftables.flushRuleset`, which deletes the rule at each reload of the firewall.";
          }
          {
            assertion = lib.all (
              instance:
              instance.reachesOnly == null || instance.collector == null || collectorPort instance != null
            ) instances;
            message = "vanixiets.ironstar: with `reachesOnly` a `collector` has to be written as http://127.0.0.1:<port>, so that the program can reach it.";
          }
          {
            assertion = lib.allUnique (map (instance: instance.port) instances);
            message = "vanixiets.ironstar: two instances share a `port`.";
          }
          {
            assertion = lib.allUnique (map (instance: toString instance.stateDirectory) instances);
            message = "vanixiets.ironstar: two instances share a `stateDirectory`.";
          }
          {
            assertion = lib.allUnique (map (instance: instance.signIn.domain) (lib.attrValues withSignIn));
            message = "vanixiets.ironstar: two instances share a `signIn.domain`.";
          }
          {
            assertion = lib.allUnique (map (instance: instance.signIn.client) (lib.attrValues withSignIn));
            message = "vanixiets.ironstar: two instances share a `signIn.client`.";
          }
          {
            assertion = lib.all (
              instance: (instance.package == null) != (instance.followsLink == null)
            ) instances;
            message = "vanixiets.ironstar: an instance needs either `package` or `followsLink`, and not both.";
          }
          {
            assertion = lib.all (
              instance: instance.followsLink == null || (instance.madeUpData && instance.reachesOnly != null)
            ) instances;
            message = "vanixiets.ironstar: an instance with `followsLink` runs code that nobody has signed for, so it needs `madeUpData` and `reachesOnly`.";
          }
        ]
        ++ lib.mapAttrsToList (
          name: instance:
          let
            entry = config.vanixiets.secrets.${secretOf name instance};
          in
          {
            # This module adds only a restart to an entry it is given, and that
            # alone would make an entry without a value.
            assertion = entry.provided || entry.script != null || entry.prompts != { };
            message = "vanixiets.ironstar.${name}: `signIn.clientSecret` names ${secretOf name instance}, which nothing on this host declares.";
          }
        ) withSignIn;

        vanixiets.secrets = perSignIn (
          name: instance: {
            ${secretOf name instance} = {
              # A restart by the switch would start one that follows a link.
              files.secret.restartUnits = lib.optional (instance.followsLink == null) "${unitOf name}.service";
            }
            // lib.optionalAttrs (instance.signIn.clientSecret == null) {
              prompts.secret = {
                description = instance.secrets.client.purpose;
                type = "hidden";
                persist = true;
              };
            };
          }
        );

        users.users = perInstance (
          name: _: {
            ${unitOf name} = {
              isSystemUser = true;
              group = unitOf name;
            };
          }
        );
        users.groups = perInstance (name: _: { ${unitOf name} = { }; });

        systemd.tmpfiles.settings = perInstance (
          name: instance: {
            ${unitOf name} =
              lib.genAttrs
                [
                  (toString instance.stateDirectory)
                  "${toString instance.stateDirectory}/tables"
                  instance.backupDirectory
                ]
                (_: {
                  d = {
                    user = unitOf name;
                    group = unitOf name;
                    mode = "0700";
                  };
                });
          }
        );

        systemd.services = perInstance (
          name: instance:
          let
            unit = unitOf name;
            inherit (renderFor name instance) arguments environment;
          in
          {
            ${unit} = {
              description = "ironstar ${if instance.signIn == null then name else instance.signIn.domain}";
              # A switch that starts a unit which then fails takes the whole system
              # back, and nobody has tried the code behind a link.
              wantedBy = lib.optional (instance.followsLink == null) "multi-user.target";
              restartIfChanged = instance.followsLink == null;
              startLimitIntervalSec = lib.mkIf (instance.followsLink != null) 0;
              after = [ "network.target" ];
              inherit environment;
              serviceConfig =
                hardening
                // {
                  ExecStart = lib.concatStringsSep " " (
                    lib.optional (instance.collector != null) startWithBuild
                    ++ [ (programOf name instance) ]
                    ++ arguments
                  );
                  # The program does not tell systemd when it is ready.
                  ExecStartPost = "${helper} started ${descriptionOf name instance}";
                  User = unit;
                  Group = unit;
                  WorkingDirectory = instance.stateDirectory;
                  ReadWritePaths = [ instance.stateDirectory ];
                  # A worker may compile code while it runs.
                  MemoryDenyWriteExecute = instance.worker == null;
                  RestrictAddressFamilies = [
                    "AF_INET"
                    "AF_INET6"
                    "AF_UNIX"
                  ];
                  SocketBindDeny = "any";
                  SocketBindAllow = "ipv4:tcp:${toString instance.port}";
                  Restart = "always";
                  RestartSec = 5;
                  TimeoutStopSec = instance.stopSeconds;
                  MemoryMax = "${toString instance.memoryMiB}M";
                }
                // lib.optionalAttrs (instance.reachesOnly != null) {
                  ExecStartPre = "+${lib.getExe pkgs.nftables} -f ${connectionRules name instance}";
                  # The rules do not hold for sockets that are files.
                  TemporaryFileSystem = "/run";
                }
                // (
                  if instance.signIn == null then
                    {
                      IPAddressDeny = "any";
                      IPAddressAllow = "localhost";
                    }
                  else
                    {
                      LoadCredential = [
                        "client:${config.vanixiets.secrets.${secretOf name instance}.files.secret.path}"
                      ];
                    }
                );
            };
          }
          // lib.optionalAttrs (instance.followsLink != null) {
            "${unit}-follow" = {
              description = "Start ${unit} on the build that ${instance.followsLink} leads to";
              restartIfChanged = false;
              serviceConfig.Type = "oneshot";
              script = ''
                wanted=$(realpath -e ${programOf name instance}) || exit 0
                runs=$(realpath "/proc/$(systemctl show -P MainPID ${unit})/exe") || true
                [ "$wanted" = "$runs" ] && exit 0
                echo "${unit} goes to $wanted"
                systemctl restart --no-block ${unit}
              '';
            };
          }
          // lib.optionalAttrs (instance.followsLink == null) {
            "${unit}-copy" = {
              description = "Copy the database and the tables of ${unit} for the host's backup";
              startAt = "*-*-* 02:00:00 UTC";
              restartIfChanged = false;
              # The server makes the copy. Without it the program would open the
              # database itself, and keep a server that starts from doing so.
              requisite = [ "${unit}.service" ];
              after = [ "${unit}.service" ];
              environment = commandEnvironment name instance;
              serviceConfig = hardening // {
                Type = "oneshot";
                ExecStart = "${helper} copy ${descriptionOf name instance}";
                User = unit;
                Group = unit;
                ReadWritePaths = [ instance.stateDirectory ];
                # The socket beside the database, on which the server is asked.
                RestrictAddressFamilies = "AF_UNIX";
                PrivateNetwork = true;
              };
            };
          }
        );

        systemd.timers = perInstance (
          name: instance:
          lib.optionalAttrs (instance.followsLink != null) {
            "${unitOf name}-follow" = {
              wantedBy = [ "timers.target" ];
              timerConfig = {
                OnActiveSec = "3min";
                OnUnitActiveSec = "5min";
              };
            };
          }
        );

        environment.systemPackages = lib.mapAttrsToList (
          name: instance:
          pkgs.writeShellApplication {
            name = unitOf name;
            runtimeInputs = [
              config.systemd.package
              pkgs.gnutar
            ];
            text = ''
              if [ "$#-''${1-}" = 2-restore ]; then
                exec ${helper} restore ${descriptionOf name instance} "$2"
              fi
              echo "usage: ${unitOf name} restore <file>" >&2
              exit 2
            '';
          }
        ) withCommands;

        services.nginx = lib.mkIf (withNginx != { }) {
          enable = true;
          virtualHosts = lib.mapAttrs' (
            _: instance:
            lib.nameValuePair instance.signIn.domain {
              enableACME = lib.mkDefault true;
              forceSSL = lib.mkDefault true;
              # It answers everybody, and says which version runs.
              locations."/health".return = "404";
              locations."/" = {
                proxyPass = "http://127.0.0.1:${toString instance.port}";
                recommendedProxySettings = false;
                extraConfig = ''
                  # nginx hands a name it does not know to its first host, and
                  # ironstar itself would accept `localhost`.
                  if ($host != ${instance.signIn.domain}) {
                    return 421;
                  }
                  proxy_http_version 1.1;
                  proxy_set_header Host $host;
                  proxy_set_header X-Forwarded-For $remote_addr;
                  proxy_set_header Forwarded "";
                  # An open page is one long answer, of which each part counts
                  # at once. ironstar sends something every 15 seconds.
                  proxy_buffering off;
                  proxy_read_timeout 60s;
                  gzip off;
                '';
              };
            }
          ) withNginx;
        };
      };
    };
in
{
  flake.modules.nixos.ironstar = module;
}
