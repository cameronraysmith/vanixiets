# What the stages on magnetite share: programs that run whatever a root link of
# the build server leads to, without anybody having signed for that code. The
# unit is therefore confined and reaches only the sign-in server, and its site
# admits only cinnabar, whose Caddy ends TLS.
{ config, lib, ... }:
let
  inherit (config.flake.lib) books hosts stages;
in
{
  flake.lib.stages = {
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

    # nftables rules for a unit whose user has its name: it opens connections
    # only to port 443 of `address` and to `loopbackPorts`, its own among them.
    #
    # By the user, because the unit shares the host's network: a sign-in server
    # may judge by the address who may come in. Answers to whoever opened the
    # connection are let through.
    connectionRules =
      {
        unit,
        address,
        loopbackPorts,
      }:
      let
        family = if lib.hasInfix ":" address then "ip6" else "ip";
      in
      ''
        table inet ${unit}
        delete table inet ${unit}
        table inet ${unit} {
          chain output {
            type filter hook output priority filter;
            meta skuid "${unit}" jump limited
          }
          chain limited {
            ct state established,related accept
            ${family} daddr ${address} tcp dport 443 accept
            ${lib.concatMapStringsSep "\n    " (
              port: "ip daddr 127.0.0.1 tcp dport ${toString port} accept"
            ) loopbackPorts}
            reject
          }
        }
      '';

    # What a unit needs so that its app reports to the collector's receiver on the
    # loopback port `collector`: the environment, a script that starts the program
    # it is given, and a question after the start, without which an app that nobody
    # visits would have nothing to report. The app answers `/health` on `port`.
    reporting =
      {
        pkgs,
        port,
        collector,
        build,
      }:
      {
        environment.OTEL_EXPORTER_OTLP_ENDPOINT = "http://127.0.0.1:${toString collector}";
        start = stages.startWithBuild { inherit pkgs build; };
        # Its failure is none of the app's.
        ask = "-${lib.getExe pkgs.curl} -s -o /dev/null -m 60 --retry 50 --retry-delay 1 --retry-connrefused http://127.0.0.1:${toString port}/health";
      };

    # Starts the program that its first argument leads to, so that its telemetry
    # says which build it is. `build` is shell text that sets `build` from
    # `$program`.
    startWithBuild =
      { pkgs, build }:
      pkgs.writeShellScript "start-with-build" ''
        program=$(${lib.getExe' pkgs.coreutils "realpath"} "$1") && shift
        ${build}
        # Totals begin at zero with each start, so each start is an instance.
        export OTEL_RESOURCE_ATTRIBUTES="service.instance.id=$INVOCATION_ID,vanixiets.build=$build"
        exec "$program" "$@"
      '';

    # totum's code is not public, so what it reports is the name that a release
    # gives its build, and never a store path.
    totumBuild = pkgs: "build=$(${lib.getExe pkgs.chosen-build} name \"$program\")";

    # Two nginx servers for one totum. The pages take the largest file that an
    # agent may send with a question. The other name has those files, such as
    # slides, which run in the browser and so must not have the pages' name.
    # Whoever has an address there can read the file, so no log gets one.
    totumPages.locations."/".extraConfig = "client_max_body_size 64m;";
    totumFiles = {
      extraConfig = "access_log off;";
      locations."/".extraConfig = "limit_except GET { deny all; }";
    };

    # The service that starts `unit` on what `program` leads to, and its timer.
    # Without a build there it ends quietly; before each start on another build it
    # writes the path into the journal. A switch does not restart `unit`, so
    # this also restarts it when its unit file has changed, and once after a
    # reboot, which clears /run. It exits early during a switch, because systemd
    # may not have reloaded the unit file yet.
    follow =
      {
        unit,
        link,
        program,
      }:
      {
        service = {
          description = "Start ${unit} on the build that ${link} leads to";
          restartIfChanged = false;
          serviceConfig = {
            Type = "oneshot";
            RuntimeDirectory = "${unit}-follow";
            RuntimeDirectoryPreserve = true;
          };
          script = builtins.readFile ../../pkgs/by-name/fleet-deploy-watch/switching.sh + ''
            root=
            if switching; then exit 0; fi
            wanted=$(realpath -e ${program}) || exit 0
            runs=$(realpath "/proc/$(systemctl show -P MainPID ${unit})/exe") || true
            now=$(realpath /etc/systemd/system/${unit}.service)
            started=$RUNTIME_DIRECTORY/started
            [ "$wanted" = "$runs" ] && [ "$now" = "$(cat "$started" 2>/dev/null)" ] && exit 0
            echo "${unit} goes to $wanted"
            systemctl restart --no-block ${unit}
            echo "$now" >"$started"
          '';
        };
        timer = {
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnActiveSec = "3min";
            OnUnitActiveSec = "5min";
          };
        };
      };

    # An nginx virtual host on the port of modules/nixos/books.nix, which only
    # the mesh reaches. An open page of `app` has to get something from it every
    # `everySeconds`, less than the 60 after which nginx ends the answer.
    #
    # The app gets Caddy's X-Forwarded-For and X-Forwarded-Proto as they came.
    # Caddy writes both itself and drops what the browser claimed. nginx must not
    # take the client's address from them: `allow` would then judge that address.
    #
    # An address of `app` can hold private words, which a lower level of errors
    # would log whole whenever the app does not answer.
    virtualHost =
      {
        app,
        port,
        everySeconds,
      }:
      {
        listen = [
          {
            addr = "[::]";
            inherit (books) port;
          }
        ];
        extraConfig = ''
          allow ${hosts.cinnabar.address};
          deny all;
          error_log stderr crit;
        '';
        locations."/" = {
          proxyPass = "http://127.0.0.1:${toString port}";
          recommendedProxySettings = false;
          extraConfig = ''
            proxy_http_version 1.1;
            proxy_set_header Host $host;
            proxy_set_header X-Forwarded-For $http_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto $http_x_forwarded_proto;
            # Not needed, and Caddy lets the first and the last through as the
            # browser wrote them.
            proxy_set_header X-Real-IP "";
            proxy_set_header X-Forwarded-Host "";
            proxy_set_header X-Forwarded-Server "";
            proxy_set_header Forwarded "";
            # An open page is one long answer, of which each part counts at
            # once. ${app} sends something every ${toString everySeconds} seconds.
            proxy_buffering off;
            proxy_read_timeout 60s;
            gzip off;
          '';
        };
      };
  };
}
