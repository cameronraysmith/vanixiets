# Renders ./instance.nix for a NixOS host, `vanixiets.ironstar.<name>`: unit,
# user, directory, the client's secret, nginx where this host answers browsers,
# the nightly copy and the command `ironstar-<name>`.
{ config, ... }:
let
  inherit (config.flake) modules;
  inherit (config.flake.lib) stages;
  inherit (stages) hardening;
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
              description = "Symbolic link to the ironstar build to run instead of `package`. A new target of the link is started within five minutes, which suits a test instance of the newest version. Such builds are not part of a signed release, so the instance requires `madeUpData` and `reachesOnly`, and it has neither the nightly copy nor the command `ironstar-<name>`. A timer starts it, not the activation of a system configuration.";
            };
            port = mkOption {
              type = types.port;
              default = 8170;
              description = "Loopback port of the program.";
            };
            announceTo = mkOption {
              type = types.nullOr types.str;
              default = null;
              example = "fleet-releases";
              description = "The ntfy topic that receives one low-priority notice when a new build has opened the database and passes its health check. If the build does not pass it within five minutes, `observability-notify` reports the failure as for any service; both use its ntfy token. Only for an instance with `package`.";
            };
            announcement = mkOption {
              type = types.str;
              default = "${unitOf name} runs another version now, and it answers.";
              defaultText = lib.literalMD "a sentence with the unit's name";
              example = "ironstar 1a2b3c4: a page for each run. https://git.example.org/ironstar/pulls/12";
              description = "What that notice says about this `package`: its version, what is new in one line, and a link to the change.";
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
              description = "The directory of the copies and the subdirectory that every copy requires, for a backup job that uploads a single copy and needs to know which files belong to it.";
            };
            reachesOnly = mkOption {
              type = types.nullOr types.str;
              default = null;
              example = "192.0.2.1";
              description = "IP address of the sign-in server. If set, a firewall rule limits the program's outgoing connections to port 443 of this address and to its `collector`; the rule also applies on loopback. Other services at the same address and port remain reachable. The name of the sign-in server must be in /etc/hosts, because the program cannot reach a DNS server.";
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
                      description = "Whether this host's nginx serves `domain` over HTTPS. The host then requires an entry `flake.fleet.webServices.<domain>`, whose `reach` controls access. With false, another reverse proxy must terminate TLS and forward requests to `port` with the original `Host` header, without buffering responses, and without exposing `/health`, which requires no authentication.";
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
      announced = lib.filterAttrs (_: instance: instance.announceTo != null) cfg;
      withNginx = lib.filterAttrs (_: instance: instance.signIn.nginx) withSignIn;

      renderFor =
        name: instance:
        instance.render {
          name = unitOf name;
          address = "127.0.0.1";
          inherit (instance) port;
          stateDirectory = toString instance.stateDirectory;
          tablesDirectory = "${toString instance.stateDirectory}/tables";
          programsDirectory = toString (
            pkgs.linkFarm "${unitOf name}-programs" (lib.mapAttrs (_: lib.getExe) instance.programs)
          );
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
          startUpSystem = "${config.vanixiets.startUpSystem.directory}/path";
        };
      helper = lib.getExe pkgs.ironstar-instance;

      # `serve` writes the build down right before that build opens the data.
      announce =
        name: instance:
        let
          versions = "${toString instance.stateDirectory}/versions";
        in
        pkgs.writeShellApplication {
          name = "${unitOf name}-announce";
          runtimeInputs = [
            pkgs.coreutils
            pkgs.curl
            pkgs.ntfy-send
          ];
          text = ''
            # The unit begins at any change in that folder. Without `build`, or
            # while the server waits, the file is still to be written, and then the
            # unit begins again.
            pending() { [ -e ${versions}/build ] && [ ! -e ${versions}/waiting ]; }
            known() { [ -e ${versions}/announced ] && [ "$(cat ${versions}/build)" = "$(cat ${versions}/announced)" ]; }
            if ! pending || known; then exit 0; fi
            until curl -sf -o /dev/null -m 5 http://127.0.0.1:${toString instance.port}${instance.health}; do
              pending || exit 0
              if [ "$SECONDS" -gt 300 ]; then
                echo "the new ironstar build has opened the database but did not pass its health check within 5 min"
                exit 1
              fi
              sleep 1
            done
            build=$(cat ${versions}/build)
            if known; then exit 0; fi
            # The switch that brings a build can restart the host's name service
            # too. The notice's loss is no failure of ironstar.
            until ntfy-send ${lib.escapeShellArg instance.announcement} ${lib.escapeShellArg instance.announceTo} \
              -H "Title: ironstar has another version" -H "Priority: low"; do
              if [ "$SECONDS" -gt 310 ]; then
                echo "ntfy did not take the notice"
                exit 0
              fi
              sleep 5
            done
            printf %s "$build" >${versions}/announced
          '';
        };

      # ironstar has no version of its own between releases, so the hash of its
      # store path stands for the build. Behind a link it is known at the start.
      startWithBuild = stages.startWithBuild {
        inherit pkgs;
        build = ''
          build=''${program#/nix/store/}
          build=''${build%%-*}
        '';
      };

      # The port of `collector`, or null where that is not on 127.0.0.1.
      collectorPort =
        instance:
        let
          found = builtins.match "http://127\\.0\\.0\\.1:([0-9]+)" instance.collector;
        in
        if found == null then null else lib.head found;

      # They let the question of `ExecStartPost` through too.
      connectionRules =
        name: instance:
        pkgs.writeText "${unitOf name}.nft" (
          stages.connectionRules {
            unit = unitOf name;
            address = instance.reachesOnly;
            loopbackPorts = [
              instance.port
            ]
            ++ lib.optional (instance.collector != null) (collectorPort instance);
          }
        );
      followOf =
        name: instance:
        stages.follow {
          unit = unitOf name;
          link = instance.followsLink;
          program = programOf name instance;
        };

      perInstance = f: lib.mkMerge (lib.mapAttrsToList f cfg);
      perSignIn = f: lib.mkMerge (lib.mapAttrsToList f withSignIn);
      instances = lib.attrValues cfg;
    in
    {
      # Declares vanixiets.secrets on a host without the NixOS base.
      imports = [
        modules.nixos.observability-notify
        modules.nixos.secrets
        modules.nixos.start-up-system
      ];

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
            message = "vanixiets.ironstar: an instance's name must be a lower-case letter followed by at most 14 lower-case letters and digits: ${toString (lib.attrNames cfg)}.";
          }
          {
            # A reload of such a firewall deletes every table that it did not make.
            assertion =
              lib.all (instance: instance.reachesOnly == null) instances
              || !(config.networking.nftables.enable && config.networking.nftables.flushRuleset);
            message = "vanixiets.ironstar: `reachesOnly` has no effect together with `networking.nftables.flushRuleset`, which deletes its firewall rule at each reload of the firewall.";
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
            assertion = lib.all (instance: instance.package != null) (lib.attrValues announced);
            message = "vanixiets.ironstar: `announceTo` needs `package`: a build selected by `followsLink` changes without a release.";
          }
          {
            assertion = lib.all (instance: instance.reachesOnly != null) (lib.attrValues announced);
            message = "vanixiets.ironstar: `announceTo` needs `reachesOnly`, which hides the token for the notices from the server.";
          }
          {
            assertion = lib.all (
              name: lib.elem "${unitOf name}-announce" config.services.observability-notify.units
            ) (lib.attrNames announced);
            message = "vanixiets.ironstar: `announceTo` needs `ironstar-<name>-announce` in services.observability-notify.units, or nobody hears of a build that does not answer.";
          }
          {
            assertion = lib.all (
              instance: instance.followsLink == null || (instance.madeUpData && instance.reachesOnly != null)
            ) instances;
            message = "vanixiets.ironstar: an instance with `followsLink` runs builds without a signed release, so it requires `madeUpData` and `reachesOnly`.";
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

        # A new build may change the data only once a restart of the host brings it.
        vanixiets.startUpSystem.enable = lib.mkIf (withCommands != { }) true;

        # In front of the server, which writes the file while it starts.
        systemd.paths = lib.mapAttrs' (
          name: instance:
          lib.nameValuePair "${unitOf name}-announce" {
            wantedBy = [ "multi-user.target" ];
            before = [ "${unitOf name}.service" ];
            pathConfig.PathChanged = "${toString instance.stateDirectory}/versions/build";
          }
        ) announced;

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
              after = [
                "network.target"
              ]
              ++ lib.optional (instance.followsLink == null) "start-up-system.service";
              wants = lib.optional (instance.followsLink == null) "start-up-system.service";
              inherit environment;
              serviceConfig =
                hardening
                // {
                  ExecStart = lib.concatStringsSep " " (
                    lib.optional (instance.followsLink == null) "${helper} serve ${descriptionOf name instance}"
                    ++ lib.optional (instance.collector != null) startWithBuild
                    ++ [ (programOf name instance) ]
                    ++ arguments
                  );
                  # The program does not tell systemd when it is ready.
                  ExecStartPost = "${helper} started ${descriptionOf name instance}";
                  User = unit;
                  Group = unit;
                  WorkingDirectory = instance.stateDirectory;
                  ReadWritePaths = [ instance.stateDirectory ];
                  # A program may compile code while it runs.
                  MemoryDenyWriteExecute = instance.programs == { };
                  RestrictAddressFamilies = [
                    "AF_INET"
                    "AF_INET6"
                    "AF_UNIX"
                  ];
                  SocketBindDeny = "any";
                  SocketBindAllow = "ipv4:tcp:${toString instance.port}";
                  Restart = "always";
                  RestartSec = 5;
                  # A new build is tried on a copy of the data first.
                  TimeoutStartSec = 300;
                  TimeoutStopSec = instance.stopSeconds;
                  MemoryMax = "${toString instance.memoryMiB}M";
                }
                // lib.optionalAttrs (instance.reachesOnly != null) {
                  ExecStartPre = "+${lib.getExe pkgs.nftables} -f ${connectionRules name instance}";
                  # The rules do not hold for sockets that are files.
                  TemporaryFileSystem = "/run";
                  BindReadOnlyPaths = lib.optional (
                    instance.followsLink == null
                  ) config.vanixiets.startUpSystem.directory;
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
            "${unit}-follow" = (followOf name instance).service;
          }
          // lib.optionalAttrs (instance.announceTo != null) {
            "${unit}-announce" =
              let
                token = config.services.observability-notify.tokenFile;
              in
              {
                description = "Tell that another build of ${unit} answers";
                environment = lib.optionalAttrs (token != null) { NTFY_TOKEN_FILE = "%d/token"; };
                serviceConfig =
                  hardening
                  // {
                    Type = "oneshot";
                    ExecStart = lib.getExe (announce name instance);
                    User = unit;
                    Group = unit;
                    ReadWritePaths = [ instance.stateDirectory ];
                    TimeoutStartSec = 330;
                  }
                  // lib.optionalAttrs (token != null) { LoadCredential = [ "token:${token}" ]; };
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
            "${unitOf name}-follow" = (followOf name instance).timer;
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
              # A lower level would log the whole address, with what a reader
              # typed, whenever ironstar does not answer.
              extraConfig = "error_log stderr crit;";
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
                  proxy_set_header X-Forwarded-Proto $scheme;
                  proxy_set_header X-Forwarded-For $remote_addr;
                  # Nothing else that the client says about its way arrives.
                  proxy_set_header X-Real-IP $remote_addr;
                  proxy_set_header X-Forwarded-Host "";
                  proxy_set_header X-Forwarded-Server "";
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
