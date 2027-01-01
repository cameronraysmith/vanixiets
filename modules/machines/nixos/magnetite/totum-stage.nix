# totum's stage at totum.<zone of the sites>: always the last version that the
# build server found good, with made-up data that may be deleted at any time.
# cinnabar's Caddy ends TLS for the name and asks magnetite here. What it shares
# with ironstar's stage is in modules/lib/stages.nix.
{ config, ... }:
let
  inherit (config.flake.lib)
    books
    hosts
    stages
    totumLinkedHosts
    ;
  name = "totum-stage";
  domain = "totum.${books.zone}";
  address = "https://${domain}";
  port = 8173;
  stateDirectory = "/var/lib/${name}";
  builds = "/nix/var/nix/gcroots/totum";
  totum-copy = config.flake.modules.nixos.totum-copy;
in
{
  # The builds that the stage has run last, each under its SHA-256.
  flake.lib.totumBuilds = builds;

  flake.modules.nixos.${name} =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      program = "${link}/bin/totum";
      # The root link that the build server keeps for the last good build of this
      # check on the main branch, never for one of a pull request.
      link = "${books.roots}/checks.x86_64-linux.stage-totum";
      follow = stages.follow {
        unit = name;
        inherit link program;
      };
      collector = config.vanixiets.otelCollector.apps.totum-staging.port;
      reporting = stages.reporting {
        inherit pkgs port collector;
        build = stages.totumBuild pkgs;
      };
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
    in
    {
      imports = [ totum-copy ];

      vanixiets.otelCollector.apps.totum-staging = {
        port = 4324;
        environment = "staging";
      };

      # Nobody needs its data. The copies are there to try a restore on.
      vanixiets.totumCopies.${name} = {
        inherit program;
        upload = false;
      };

      assertions = [
        {
          # A reload of such a firewall deletes every table that it did not make.
          assertion = !(config.networking.nftables.enable && config.networking.nftables.flushRuleset);
          message = "${name}: `networking.nftables.flushRuleset` deletes the rule that bounds what the program can reach.";
        }
      ];

      users.users.${name} = {
        isSystemUser = true;
        group = name;
      };
      users.groups.${name} = { };

      systemd = {
        # No `wantedBy` and no restart by a switch: one that starts a unit which
        # then fails takes the whole system back, and nobody has tried the code
        # behind the link. The timer starts it.
        services.${name} = {
          description = "totum ${domain}";
          restartIfChanged = false;
          startLimitIntervalSec = 0;
          after = [ "network.target" ];
          environment = {
            TOTUM_STAGE = "1";
            # Its pages show times by the clock of the machine, and this one runs in UTC.
            TZ = "America/New_York";
            TOTUM_DATABASE = "${stateDirectory}/totum.db";
            TOTUM_LISTEN = "127.0.0.1:${toString port}";
            TOTUM_ADDRESS = address;
            TOTUM_SCORES_ADDRESS = "https://files.${domain}";
            TOTUM_LINKED_HOSTS = totumLinkedHosts;
            TOTUM_SIGN_IN_SERVER = "https://${config.vanixiets.rauthy.main.domain}/auth/v1/";
            TOTUM_SIGN_IN_CLIENT = name;
            TOTUM_SIGN_IN_SECRET_FILE = "%d/client";
            TOTUM_SIGN_IN_ADMIN = config.vanixiets.rauthy.main.administratorId;
            TOTUM_SIGN_IN_ACCOUNT_PAGE = "https://${config.vanixiets.rauthy.main.domain}/auth/v1/account";
          }
          // reporting.environment;
          serviceConfig = stages.hardening // {
            ExecStartPre = [
              "+${lib.getExe pkgs.nftables} -f ${rules}"
              # A release can name any of these by its SHA-256.
              "+${lib.getExe pkgs.chosen-build} keep ${builds} ${program}"
            ];
            ExecStart = "${reporting.start} ${program} serve";
            ExecStartPost = reporting.ask;
            User = name;
            Group = name;
            StateDirectory = name;
            StateDirectoryMode = "0700";
            WorkingDirectory = stateDirectory;
            # The rules do not hold for sockets that are files.
            TemporaryFileSystem = "/run";
            RestrictAddressFamilies = [
              "AF_INET"
              "AF_INET6"
              "AF_UNIX"
            ];
            SocketBindDeny = "any";
            SocketBindAllow = "ipv4:tcp:${toString port}";
            LoadCredential = [
              "client:${config.vanixiets.secrets."rauthy-main-client-${name}".files.secret.path}"
            ];
            Restart = "always";
            RestartSec = 5;
            MemoryMax = "512M";
          };
        };
        services."${name}-follow" = follow.service;
        timers."${name}-follow" = follow.timer;
      };

      services.nginx.virtualHosts =
        let
          server = stages.virtualHost {
            app = "totum";
            inherit port;
            everySeconds = 15;
          };
        in
        {
          ${domain} = lib.mkMerge [
            server
            stages.totumPages
          ];
          "files.${domain}" = lib.mkMerge [
            server
            stages.totumFiles
          ];
        };

      # Rauthy tells it through cinnabar's Caddy that somebody signed out, and
      # trusts that Caddy by the root that ./ironstar-stage-address.nix gives it.
      vanixiets.rauthy.main.clients.${name} = {
        name = "totum (staging)";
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
