# flake.lib.deployingHost: a host as comin-idle-wait reads it, for
# checks.x86_64-linux.fleet-deploy-request
# and clan-update-ask: `status <state> <log> <command>` runs the status read as
# the host would, on the stand-ins below, whose state is files in <state>.
{ lib, ... }:
{
  flake.lib.deployingHost =
    pkgs:
    let
      # comin's `status --json` (nlewo/comin 21ad96a, protojson with proto
      # names): busy in one or more phases, and with nothing in progress.
      cominState =
        {
          evaluating ? false,
          building ? false,
          deploying ? false,
          status ? "done",
          pending ? false,
        }:
        builtins.toJSON {
          builder = {
            is_evaluating = evaluating;
            is_building = building;
          };
          deployer = {
            is_deploying = deploying;
            deployment.status = status;
            generation_to_deploy = if pending then { uuid = "g-1"; } else null;
          };
        };
      # One read of the rollback watcher: `watcher` is the number of reads that
      # find it running before it ends, or `unreadable`; exit 113 without it.
      # `watcher-state` is its systemd state. Ending, it puts the system in
      # `previous` back when `rolling-back` exists, and says so in <log>.
      watcher = pkgs.writeShellScript "read-watcher" ''
        left=$(cat "$STATE/watcher" 2>/dev/null || echo 0)
        case $left in
          unreadable) exit 1 ;;
          0) exit 113 ;;
        esac
        echo "fleet-deploy-watch-0123456789ab.service loaded $(cat "$STATE/watcher-state" 2>/dev/null || echo active) running fleet-deploy-watch"
        if [ "$left" = 1 ]; then
          rm "$STATE/watcher"
          [ ! -e "$STATE/rolling-back" ] || cp -PT --remove-destination "$STATE/previous" "$STATE/current"
          echo "WATCHER ENDED" >>"$LOG"
        else
          echo $((left - 1)) >"$STATE/watcher"
        fi
      '';
      programs = pkgs.symlinkJoin {
        name = "deploying-host";
        paths = [
          # `os`, Darwin when absent.
          (pkgs.writeShellScriptBin "uname" ''
            [ "$*" = -s ] || exit 1
            cat "$STATE/os" 2>/dev/null || echo Darwin
          '')
          # `comin` is `not-running`, `unreadable`, or the number of reads that
          # find comin as `busy` says before it is idle.
          (pkgs.writeShellScriptBin "comin" ''
            [ "$*" = "status --json" ] || exit 1
            [ ! -e "$STATE/late-switch" ] || mv "$STATE/late-switch" "$STATE/switch"
            busy=$(cat "$STATE/comin")
            case $busy in
              not-running) exit 1 ;;
              unreadable) echo "rpc error: code = Unavailable" ;;
              0) echo ${lib.escapeShellArg (cominState { })} ;;
              *)
                echo $((busy - 1)) >"$STATE/comin"
                cat "$STATE/busy"
                ;;
            esac
          '')
          # The switch lock's file and the kernel's table beside it: `switch` is
          # the number of reads that find a switch running before it ends, and
          # `late-switch` the same for one that starts while comin is read. The
          # table always has another file with the same inode, and a try of the
          # lock, which is shared.
          (pkgs.writeShellScriptBin "stat" ''
            [ "$1 $2 $3 $#" = "-c %Hd %Ld %i $STATE/switch.lock 3" ] || exit 125
            [ ! -e "$STATE/switch-unreadable" ] || exit 1
            echo "0 300 4711"
            exec >"$STATE/locks"
            echo "1: FLOCK  ADVISORY  WRITE 810 00:2c:4711 0 EOF"
            echo "2: FLOCK  ADVISORY  READ 812 00:12c:4711 0 EOF"
            left=$(cat "$STATE/switch" 2>/dev/null || echo 0)
            [ "$left" != 0 ] || exit 0
            echo "3: FLOCK  ADVISORY  WRITE 811 00:12c:4711 0 EOF"
            if [ "$left" = 1 ]; then
              rm "$STATE/switch"
              echo "SWITCH ENDED" >>"$LOG"
            else
              echo $((left - 1)) >"$STATE/switch"
            fi
          '')
          (pkgs.writeShellScriptBin "launchctl" ''
            [ "$*" = "print system/fixture.fleet-deploy-watch" ] || exit 125
            exec ${watcher}
          '')
          (pkgs.writeShellScriptBin "systemctl" ''
            [ "$*" = "list-units --plain --no-legend fleet-deploy-watch-*" ] || exit 125
            ${watcher}
            status=$?
            [ "$status" = 113 ] || exit "$status"
          '')
        ];
      };
    in
    {
      inherit cominState;
      cominBusy = cominState {
        building = true;
        deploying = true;
        status = "running";
      };
      # The /etc/fleet-deploy-watch of a Mac with the watcher installed.
      watchEtc = pkgs.runCommand "fixture-fleet-deploy-watch" { } ''
        mkdir $out
        printf system >$out/domain
        printf fixture.fleet-deploy-watch >$out/label
      '';
      # `comin` is also `absent`, as when the file is; `etc` is the
      # host's /etc/fleet-deploy-watch.
      status = pkgs.writeShellScript "deploying-host-status" ''
        export STATE=$1 LOG=$2
        command=''${3#sudo }
        comin=$(cat "$STATE/comin" 2>/dev/null || echo absent)
        program=${programs}/bin/comin
        [ "$comin" != absent ] || program=/absent/comin
        command=''${command//\/run\/current-system\/sw\/bin\/comin/$program}
        command=''${command//\/etc\/fleet-deploy-watch/$STATE/etc}
        command=''${command//\/run\/nixos\/switch-to-configuration.lock/$STATE/switch.lock}
        command=''${command//\/proc\/locks/$STATE/locks}
        PATH=${programs}/bin:$PATH exec ${pkgs.runtimeShell} -c "$command"
      '';
    };
}
