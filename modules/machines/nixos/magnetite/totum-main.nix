# The real totum, for the members of the mesh. Its entry in
# flake.fleet.webServices decides who may reach it.
#
# Its code is not public, so no input brings it and nothing here says where it
# lies: `released` is the SHA-256 of the store path of its package, which
# pkgs/by-name/chosen-build looks for among the builds that the stage has run.
# checks.x86_64-linux.totum-build-unnamed fails where a store path is written.
#
# Another totum comes only if it can read a copy of the data. Else the one before
# goes on, and totum-main-release says so.
#
# A newer totum brings the database to its own form at its start, and an older
# one refuses that form. So the way back takes the data too. First comes a
# release with the build before; the newer totum goes on, since that build cannot
# read its data. Then, as root, with the folder that was written before the newer
# build:
#   systemctl stop totum-main
#   rm -f /var/lib/totum-main/totum.db /var/lib/totum-main/totum.db-*
#   cp -a /var/lib/totum-main-copies/<time>-before-<newer build>/. /var/lib/totum-main/
#   systemctl start totum-main totum-main-release
# What people wrote since is lost. In the other order the newer totum would
# start on the old data and change it again.
{ config, lib, ... }:
let
  inherit (config.flake.lib)
    books
    hosts
    stages
    totumBuilds
    totumLinkedHosts
    ;
  inherit (config.flake.modules.nixos) start-up-system totum-copy;
  # What a release changes. Null until there is a first build: nothing starts
  # then, and there is no nightly copy.
  released = "f3cad5ead62f347ffb117bb68c813badec624e6c338b19aa1e2abf93334a3f82";

  name = "totum-main";
  domain = "totum.scientistexperience.net";
  address = "https://${domain}";
  port = 8174;
  stateDirectory = "/var/lib/${name}";
  link = "${totumBuilds}/production";
  release = "${name}-release";
in
{
  flake.lib.totumReleased = released;
  flake.lib.totumAddress = address;
  # The hosts whose addresses in a question or an answer can be clicked; any other
  # address stays text. Agents write these texts, so two things decide about a
  # host: whoever runs it may read what an address carries there, and opening an
  # address there only shows a page. So no name stands for all names below it,
  # since those include services where somebody signed in can change something
  # with one click. The names below sciexp.localhost are previews on the
  # reader's own computer.
  flake.lib.totumLinkedHosts = lib.concatStringsSep "," [
    "sciexp.internal"
    "scientistexperience.net"
    "totum.sciexp.internal"
    "totum.scientistexperience.net"
    "ironstar.sciexp.internal"
    "ironstar.scientistexperience.net"
    "portal.sciexp.internal"
    "docs.sciexp.internal"
    "docs.ironstar.sciexp.internal"
    "docs.kinestar.sciexp.internal"
    "docs.totum.sciexp.internal"
    "github.com"
    "sciexp.localhost"
    "*.sciexp.localhost"
  ];

  flake.modules.nixos.${name} =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (config.vanixiets.totum) build;
      chosen-build = lib.getExe pkgs.chosen-build;
      choose = lib.escapeShellArgs [
        chosen-build
        "choose"
        link
        (toString build)
        "bin/totum"
        "${stateDirectory}/totum.db"
        "${stateDirectory}-copies"
        "${totumBuilds}/${toString build}"
        # What the stage runs now, should it have begun before it kept its builds.
        "${books.roots}/checks.x86_64-linux.stage-totum/bin/totum"
      ];
      rules = pkgs.writeText "${name}.nft" (
        stages.connectionRules {
          unit = name;
          # Rauthy's nginx. The other sites of this address answer it too.
          inherit (hosts.magnetite) address;
          loopbackPorts = [
            port
            collector
          ];
        }
      );
      collector = config.vanixiets.otelCollector.apps.totum-production.port;
      reporting = stages.reporting {
        inherit pkgs port collector;
        build = stages.totumBuild pkgs;
      };
      # `put-back` reads every entry, and every build of totum has it, also one that
      # comes back. It refuses a database without a record, which has nothing to read:
      # there are only entries about who may come in, or none. Of any other kind
      # `put-back` judges. What it says could quote what people wrote. The code is
      # new, so it runs as the service's user and without a network.
      reads = pkgs.writeShellScript "${name}-reads" ''
        cd "$2" || exit 1
        PATH=${
          lib.makeBinPath [
            pkgs.coreutils
            pkgs.sqlite
            pkgs.util-linux
          ]
        }
        as_user() {
          timeout 30 unshare --net setpriv --reuid=${name} --regid=${name} --clear-groups \
            --no-new-privs --inh-caps=-all --bounding-set=-all "$@" 2>/dev/null
        }
        as_user "$1/bin/totum" copy totum.db copy.db >/dev/null || exit 1
        entries=$(as_user sqlite3 -readonly 'file:copy.db?immutable=1' \
          "SELECT count(*) FROM events WHERE aggregate_type NOT IN ('Account', 'Key', 'Rights', 'Session')")
        [ "$entries" = 0 ] || as_user "$1/bin/totum" put-back copy.db read.db >/dev/null
      '';
      # A release that is taken back must not have changed the data.
      acceptance = {
        CHOSEN_BUILD_START_UP = "${config.vanixiets.startUpSystem.directory}/path";
        CHOSEN_BUILD_UNIT = "${name}.service";
      };
      # The build waited for its release at the switch, and comes here.
      bring = pkgs.writeShellApplication {
        name = "${release}-bring";
        runtimeInputs = [
          config.systemd.package
          pkgs.chosen-build
        ];
        text = ''
          wanted=${toString build}
          runs() { [ "$(chosen-build name ${link}/bin/totum)" = "$wanted" ]; }
          # systemd ignores a start request for a unit that is still activating, so
          # a superseded job has to exit before the timer of the newer release
          # fires. In ExecCondition, exit code 1 skips the unit and 255 fails it.
          # In ExecStartPre, systemd would continue with the ExecStart of the
          # reloaded unit, which belongs to the newer release.
          newest() { [ "$(cat ${named})" = "$wanted" ]; }
          until runs || chosen-build accepted "$wanted"; do
            newest || exit 1
            if [ "$SECONDS" -gt 1200 ]; then
              echo "after 20 min the host does not start from the release with the build ''${wanted:0:12}"
              exit 255
            fi
            sleep 5
          done
          runs || systemctl restart ${name}.service || exit 255
          newest || exit 1
        '';
      };
      # The build of the active release, so that a running job can detect that it
      # is superseded.
      named = "/etc/${release}";
      token = config.services.observability-notify.tokenFile;
    in
    {
      imports = [
        start-up-system
        totum-copy
      ];

      options.vanixiets.totum.build = lib.mkOption {
        type = lib.types.nullOr (lib.types.strMatching "[0-9a-f]{64}");
        default = released;
        description = "The build of totum that runs, by the SHA-256 of its store path, which `chosen-build name` says; null for none.";
      };

      config.vanixiets.startUpSystem.enable = true;

      config.vanixiets.otelCollector.apps.totum-production = {
        port = 4325;
        environment = "production";
      };

      config.vanixiets.totumCopies = lib.mkIf (build != null) {
        ${name}.program = "${link}/bin/totum";
      };

      config.assertions = [
        {
          # A reload of such a firewall deletes every table that it did not make.
          assertion = !(config.networking.nftables.enable && config.networking.nftables.flushRuleset);
          message = "${name}: `networking.nftables.flushRuleset` deletes the rule that bounds what the program can reach.";
        }
      ];

      config.users.users.${name} = {
        isSystemUser = true;
        group = name;
      };
      config.users.groups.${name} = { };

      config.systemd.services.${name} = {
        description = "totum ${domain}";
        wantedBy = lib.optional (build != null) "multi-user.target";
        # In one step, so that totum is away for its restart and not for the whole
        # activation. systemd runs `choose` and starts the next process only after
        # every process before it has ended, so the database is never open twice.
        # The stop already follows the new unit, which has no command for it.
        stopIfChanged = false;
        wants = [ "start-up-system.service" ];
        after = [
          "network.target"
          "start-up-system.service"
        ];
        environment = {
          # Its pages show times by the clock of the machine, and this one runs in UTC.
          TZ = "America/New_York";
          TOTUM_DATABASE = "${stateDirectory}/totum.db";
          TOTUM_LISTEN = "127.0.0.1:${toString port}";
          TOTUM_ADDRESS = address;
          TOTUM_SCORES_ADDRESS = "https://files.${domain}";
          TOTUM_LINKED_HOSTS = totumLinkedHosts;
          TOTUM_SIGN_IN_SERVER = "https://${config.vanixiets.rauthy.main.domain}/auth/v1/";
          TOTUM_SIGN_IN_CLIENT = "totum";
          TOTUM_SIGN_IN_SECRET_FILE = "%d/client";
          TOTUM_SIGN_IN_ADMIN = config.vanixiets.rauthy.main.administratorId;
          TOTUM_SIGN_IN_ACCOUNT_PAGE = "https://${config.vanixiets.rauthy.main.domain}/auth/v1/account";
        }
        // acceptance
        // reporting.environment
        // {
          CHOSEN_BUILD_READS = reads;
        };
        serviceConfig = stages.hardening // {
          # Without any build it skips the start; a failed one would take the
          # whole system back.
          ExecCondition = "+${choose}";
          # More than `reads` may take. Were it ended, no build would start.
          TimeoutStartSec = "3min";
          ExecStartPre = "+${lib.getExe pkgs.nftables} -f ${rules}";
          ExecStart = "${reporting.start} ${link}/bin/totum serve";
          ExecStartPost = reporting.ask;
          User = name;
          Group = name;
          StateDirectory = name;
          StateDirectoryMode = "0700";
          WorkingDirectory = stateDirectory;
          # The rules do not hold for sockets that are files.
          TemporaryFileSystem = "/run";
          # `choose` runs as root and sees that empty /run all the same.
          BindReadOnlyPaths = "-${config.vanixiets.startUpSystem.directory}";
          RestrictAddressFamilies = [
            "AF_INET"
            "AF_INET6"
            "AF_UNIX"
          ];
          SocketBindDeny = "any";
          SocketBindAllow = "ipv4:tcp:${toString port}";
          LoadCredential = [
            "client:${config.vanixiets.secrets.rauthy-main-client-totum.files.secret.path}"
          ];
          Restart = "always";
          RestartSec = 5;
          MemoryMax = "512M";
        };
      };

      # Copies of the data are for root alone, for totum could lead root astray
      # in a folder of its own.
      config.systemd.tmpfiles.settings.${name}."${stateDirectory}-copies".d = {
        user = "root";
        group = "root";
        mode = "0700";
      };

      config.vanixiets.secrets.rauthy-main-client-totum.files.secret.restartUnits = [ "${name}.service" ];

      config.environment.etc.${release}.text = toString build;

      # Two minutes after a switch with another build, and after each start of the
      # host, it brings that build and looks whether it answers. If not it fails, and
      # observability-notify tells it; else it tells of a new one once.
      config.systemd.services.${release} = {
        description = "Tell that another build of ${name} answers, or that it does not";
        restartIfChanged = false;
        path = [
          pkgs.chosen-build
          pkgs.curl
          pkgs.ntfy-send
        ];
        environment = acceptance // lib.optionalAttrs (token != null) { NTFY_TOKEN_FILE = "%d/token"; };
        serviceConfig =
          stages.hardening
          // {
            Type = "oneshot";
            ExecCondition = "+${lib.getExe bring}";
            TimeoutStartSec = "25min";
            DynamicUser = true;
            StateDirectory = release;
          }
          // lib.optionalAttrs (token != null) { LoadCredential = [ "token:${token}" ]; };
        script = ''
          wanted=${toString build}
          runs=$(chosen-build name ${link}/bin/totum) || runs="no build"
          if [ "$runs" != "$wanted" ]; then
            echo "the release names the build ''${wanted:0:12}, and ''${runs:0:12} runs"
            exit 1
          fi
          curl -sf -o /dev/null -m 5 --retry 12 --retry-delay 5 --retry-all-errors \
            -H 'Host: ${domain}' http://127.0.0.1:${toString port}/health ||
            { echo "the build ''${wanted:0:12} does not answer"; exit 1; }
          told=$STATE_DIRECTORY/told
          if [ -e "$told" ] && [ "$(cat "$told")" = "$wanted" ]; then exit 0; fi
          # The notice's loss is no failure of totum; the next start tells it.
          if ntfy-send "${address} runs another version now, the build ''${wanted:0:12}." fleet-releases \
            -H "Title: totum has another version" -H "Priority: low"; then
            printf %s "$wanted" >"$told"
          fi
        '';
      };
      config.systemd.timers.${release} = {
        wantedBy = lib.optional (build != null) "timers.target";
        timerConfig.OnActiveSec = "2min";
        restartTriggers = [ (toString build) ];
      };

      config.services.nginx =
        let
          # nginx hands a name it does not know to its first host.
          onlyFor = host: "if ($host != ${host}) { return 421; }";
          server = host: {
            enableACME = true;
            forceSSL = true;
            # A lower level would log the whole address, with what a reader
            # typed, whenever totum does not answer.
            extraConfig = "error_log stderr crit;";
            locations."/" = {
              proxyPass = "http://127.0.0.1:${toString port}";
              recommendedProxySettings = false;
              extraConfig = ''
                ${onlyFor host}
                proxy_http_version 1.1;
                proxy_set_header Host $host;
                proxy_set_header X-Forwarded-Proto $scheme;
                proxy_set_header X-Forwarded-For $remote_addr;
                # Nothing else that the client says about its way arrives.
                proxy_set_header X-Real-IP $remote_addr;
                proxy_set_header X-Forwarded-Host "";
                proxy_set_header X-Forwarded-Server "";
                proxy_set_header Forwarded "";
                # An open page is one long answer, of which each part counts at
                # once. totum sends something every 15 seconds.
                proxy_buffering off;
                proxy_read_timeout 60s;
                gzip off;
              '';
            };
          };
        in
        {
          enable = true;
          virtualHosts.${domain} = lib.mkMerge [
            (server domain)
            stages.totumPages
            # It answers everybody.
            { locations."/health".return = "404"; }
          ];
          virtualHosts."files.${domain}" = lib.mkMerge [
            (server "files.${domain}")
            stages.totumFiles
            {
              # For a person who tries the name, and for the probe.
              locations."= /".extraConfig = ''
                ${onlyFor "files.${domain}"}
                default_type text/plain;
                return 200 "totum-files: here are only the files that pages of totum show.";
              '';
            }
          ];
        };

      config.vanixiets.rauthy.main.clients.totum = {
        name = "totum";
        client_uri = address;
        confidential = true;
        redirect_uris = [ "${address}/callback" ];
        backchannel_logout_uri = "${address}/sign-out/server";
        flows_enabled = [ "authorization_code" ];
        challenges = [ "S256" ];
        # totum shows everybody their own name and email address.
        scopes = [
          "openid"
          "profile"
          "email"
        ];
        # totum takes `mfa` in a token for a passkey, which holds only while the
        # server admits no account without one.
        force_mfa = true;
      };
    };
}
