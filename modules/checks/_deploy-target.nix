# A deploy target for checks.x86_64-linux.fleet-deploy-request: `ssh` is the
# request command's sshCommand. It runs the command it is given, with the
# host's paths moved into $HOME/target (HOME is the request's state directory)
# and stand-ins for systemd, launchd, Nix and sudo, whose state is files there:
#
#   current, profile, boot   the running system, the system profile (links)
#                            and the system the boot entry names
#   record, watch/, etc      the deploy record, the watcher's directory and
#                            /etc/fleet-deploy-watch
#   units/                   one file per running watcher unit
#   failed-watcher           the watcher unit that ended failed
#   failed-services          what `systemctl --failed` lists
#   scenario                 what the watcher does with the confirmation:
#                            `confirmed`, `rolls-back` or `stays`
#   key.txt                  the machine key file
#   switch.lock              switch-to-configuration's own lock
#   fail                     the step that fails: `arm`, `before`, `after` or
#                            `unreadable` of the activation, `profile`, `boot`,
#                            or `boot-hangs`, a boot entry that takes 20 s
#   after                    record lines the activation leaves behind
#   hooks/<when>             run before the command that arms, activates or
#                            makes the start-up system (before-arm,
#                            before-activation, before-start-up), or after one
#                            that appended a hold, read the record or read its
#                            last hold (after-append, after-read,
#                            after-hold-read)
#   commands                 every command, and the events ARMED, DEPLOY,
#                            CONFIRM, REJECT, SET and BOOT
{
  pkgs,
  lib,
  deployingHost,
  append,
}:
let
  # activate <system>: the part of an activation both platforms share.
  activate = pkgs.writeShellScript "fixture-activate" ''
    echo DEPLOY >>"$STATE/commands"
    fail=$(cat "$STATE/fail")
    case $fail in
      before) exit 1 ;;
      unreadable)
        touch "$STATE/unreadable"
        exit 1
        ;;
    esac
    ln -sfn "$1" "$STATE/current"
    ${append} --file "$STATE/record" "{\"host\":\"$(cat "$STATE/host")\",\"kind\":\"activation\",\"closure\":\"$1\"}"
    cat "$STATE/after" >>"$STATE/record"
    [ "$fail" != after ]
  '';
  switchToConfiguration = pkgs.writeShellScript "fixture-switch-to-configuration" ''
    system=''${0%/bin/switch-to-configuration}
    case $1 in
      test) exec ${activate} "$system" ;;
      boot)
        [ "$(cat "$STATE/fail")" != boot ] || exit 1
        [ "$(cat "$STATE/fail")" != boot-hangs ] || sleep 20
        echo "BOOT $system" >>"$STATE/commands"
        echo "$system" >"$STATE/boot"
        ;;
      *) exit 1 ;;
    esac
  '';
  # armed <id> <activation-wait> <confirm-window>
  armed = ''
    [ -n "''${FLEET_DEPLOY_WATCH_RUNNING:-}" ] && [ -n "''${FLEET_DEPLOY_WATCH_STARTUP:-}" ] || exit 2
    [ "$(cat "$STATE/fail")" != arm ] || exit 1
    echo "ARMED $* $FLEET_DEPLOY_WATCH_RUNNING $FLEET_DEPLOY_WATCH_STARTUP" >>"$STATE/commands"
  '';
  watch = pkgs.writeShellScript "fixture-fleet-deploy-watch" ''
    verb=$1
    shift
    case $verb in
      --arm)
        [ ! -e "$STATE/watch/request" ] || exit 1
        ${armed}
        echo "$*" >"$STATE/watch/request"
        ;;
      --disarm) rm -f "$STATE/watch/request" ;;
      --confirm)
        echo "CONFIRM $1" >>"$STATE/commands"
        case $(cat "$STATE/scenario") in
          confirmed) rm -f "$STATE/watch/request" "$STATE/units/fleet-deploy-watch-$1" ;;
          rolls-back)
            ln -sfn "$(readlink -f "$STATE/previous")" "$STATE/current"
            exit 1
            ;;
          *) exit 1 ;;
        esac
        ;;
      --reject)
        echo "REJECT $*" >>"$STATE/commands"
        ln -sfn "$(readlink -f "$STATE/previous")" "$STATE/current"
        rm -f "$STATE/units/fleet-deploy-watch-$1"
        ;;
      *) exit 2 ;;
    esac
  '';
  # A NixOS or darwin system, as far as a deploy uses one.
  system =
    name:
    "${pkgs.runCommand "fixture-${name}" { } ''
      mkdir -p $out/bin $out/sw/bin
      touch $out/nixos-version
      ln -s ${switchToConfiguration} $out/bin/switch-to-configuration
      ln -s ${watch} $out/sw/bin/fleet-deploy-watch
      ln -s ${pkgs.writeShellScript "fixture-nix-env" ''
        [ "$1 $3" = "-p --set" ] && [ "$(cat "$STATE/fail")" != profile ] || exit 1
        echo "SET $4" >>"$STATE/commands"
        ln -sfn "$4" "$2"
      ''} $out/sw/bin/nix-env
      ln -s ${pkgs.writeShellScript "fixture-append" ''exec ${append} --file "$STATE/record" "$@"''} \
        $out/sw/bin/deploy-record-append
      ln -s ${pkgs.writeShellScript "fixture-darwin-rebuild" ''
        ln -sfn "$(readlink -f "$STATE/deploys")" "$STATE/profile"
        exec ${activate} "$(readlink -f "$STATE/deploys")"
      ''} $out/sw/bin/darwin-rebuild
      ln -s ${pkgs.writeShellScript "fixture-target-nix" "echo ${pkgs.age}"} $out/sw/bin/nix
    ''}";
  programs = pkgs.symlinkJoin {
    name = "fixture-target-programs";
    paths = [
      (pkgs.writeShellScriptBin "sudo" ''exec "$@"'')
      (pkgs.writeShellScriptBin "nix-store" ''[ "$1" = --realise ]'')
      (pkgs.writeShellScriptBin "launchctl" ''
        case $* in
          list) echo "PID Status Label" ;;
          "print system/fixture.fleet-deploy-watch") [ -e "$STATE/watch/request" ] || exit 113 ;;
          *) exit 1 ;;
        esac
      '')
      # The switch's unit outlives the call and does not inherit the caller's
      # lock, as systemd's; `show` tells how it goes. A unit waited for is
      # stopped after RuntimeMaxSec, which systemd-run reports as 1.
      (pkgs.writeShellScriptBin "systemd-run" ''
        unit= limit= grace=
        while :; do
          case $1 in
            --unit) unit=$2; shift 2 ;;
            --unit=*) unit=''${1#--unit=}; shift ;;
            -E) case $2 in *=*) export "$2" ;; esac; shift 2 ;;
            -p)
              case $2 in
                RuntimeMaxSec=*) limit=''${2#*=} ;;
                TimeoutStopSec=*) grace=''${2#*=} ;;
              esac
              shift 2
              ;;
            --) shift; break ;;
            -*) shift ;;
            *) break ;;
          esac
        done
        case $unit in
          fleet-deploy-watch-*)
            shift
            ${armed}
            touch "$STATE/units/$unit"
            ;;
          fleet-deploy-switch-*) { "$@"; echo $? >"$STATE/switched"; } >/dev/null 2>&1 9>&- & ;;
          *)
            exec 9>&-
            [ -n "$limit" ] || exec "$@"
            timeout -k "$grace" "$limit" "$@"
            status=$?
            case $status in 124 | 137) exit 1 ;; *) exit "$status" ;; esac
            ;;
        esac
      '')
      (pkgs.writeShellScriptBin "systemctl" ''
        case $* in
          "list-units --plain --no-legend --state=failed fleet-deploy-watch-*")
            [ ! -e "$STATE/failed-watcher" ] || echo "$(cat "$STATE/failed-watcher") loaded failed failed fixture"
            ;;
          "reset-failed "*) [ "$2" != "$(cat "$STATE/failed-watcher" 2>/dev/null)" ] || rm "$STATE/failed-watcher" ;;
          "is-active --quiet "*) [ -e "$STATE/units/$3" ] ;;
          "stop fleet-deploy-watch-"*) rm -f "$STATE"/units/$2 ;;
          "stop fleet-deploy-switch-"*) ;;
          "show -p ActiveState -p SubState fleet-deploy-switch-"*)
            case $(cat "$STATE/switched" 2>/dev/null || echo running) in
              running) echo ActiveState=active; echo SubState=running ;;
              0) echo ActiveState=active; echo SubState=exited ;;
              *) echo ActiveState=failed; echo SubState=failed ;;
            esac
            ;;
          "--failed --no-legend --plain") cat "$STATE/failed-services" ;;
          *) exit 1 ;;
        esac
      '')
    ];
  };
in
{
  inherit system;
  agePackage = "${pkgs.age}";
  # The deployer's own `nix`, for a darwin target's source.
  nix = pkgs.writeShellScriptBin "nix" ''
    case $1 in
      flake) echo '{"path":"/nix/store/00000000000000000000000000000000-source"}' ;;
      copy) ;;
      *) exit 1 ;;
    esac
  '';
  ssh = pkgs.writeShellScript "fixture-target" ''
    export STATE=$HOME/target
    command=$2
    printf '%s\n' "$command" >>"$STATE/commands"
    case $command in
      true) exit 0 ;;
      *"comin status --json"*) exec ${deployingHost.status} "$STATE" "$STATE/commands" "$command" ;;
      "readlink -f /run/current-system") [ ! -e "$STATE/unreadable" ] || exit 255 ;;
    esac
    before= after=
    case $command in
      *FLEET_DEPLOY_WATCH_RUNNING*) before=arm ;;
      *"switch-to-configuration test"* | *"darwin-rebuild switch"*) before=activation ;;
      *"deploy-record-append"*'"kind":"hold"'*) after=append ;;
      *'(hold|release|closure)'*) after=read ;;
    esac
    case $command in *"nix-env -p"*) before=start-up ;; esac
    case $command in *'grep '*'"kind":"hold"'*) after=hold-read ;; esac
    export PATH=${programs}/bin:${
      lib.makeBinPath [
        pkgs.bash
        pkgs.coreutils
        pkgs.flock
        pkgs.gnugrep
        pkgs.jq
      ]
    }
    hook() { [ ! -x "$STATE/hooks/$1" ] || "$STATE/hooks/$1"; }
    [ -z "$before" ] || hook "before-$before"
    command=''${command//\/run\/current-system/$STATE/current}
    command=''${command//\/nix\/var\/nix\/profiles\/system/$STATE/profile}
    command=''${command//\/var\/log\/deploy-record.jsonl/$STATE/record}
    command=''${command//\/var\/lib\/sops-nix\/key.txt/$STATE/key.txt}
    command=''${command//\/etc\/fleet-deploy-watch/$STATE/etc}
    command=''${command//\/run\/nixos\/switch-to-configuration.lock/$STATE/switch.lock}
    command=''${command//\/var\/run\/fleet-deploy/$STATE/watch}
    command=''${command//\/run\/fleet-deploy/$STATE/watch}
    bash -c "$command"
    status=$?
    [ -z "$after" ] || hook "after-$after"
    exit "$status"
  '';
}
