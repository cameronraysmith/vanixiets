# checks.x86_64-linux.fleet-converge-health: comin's post-deployment command
# beside the real rollback watcher armed as fleet-converge-gate arms it.
# Stand-ins take the place of comin, systemctl and launchctl. The cache is a
# file: URL, and in one case a server that refuses urllib's User-Agent as
# Cloudflare does. The forge is a local repository, and in one case one that
# refuses an anonymous read.
#
# A pass confirms the watcher and appends one convergence line. Each of the
# following makes the watcher return the host with one rejected line naming
# the cause:
# - a wrong closure;
# - a deployment comin does not record as done, but for one whose failed units
#   work again, described below;
# - a record naming another closure;
# - a unit failed since the arm;
# - an org.nixos.* job stopped with another status than at the arm;
# - a probe silent through the settle;
# - the collector down;
# - a comin status that never answers.
#
# On NixOS the confirmed release becomes the system the host starts from
# before its line is written. There a confirmation refused because the
# watcher's window ended leaves the profile and the boot entry alone and
# writes no line. A start-up step that fails, or outlasts its bound, writes no
# line, does not return the host and is posted once at high priority. A
# release comin activated nothing of, since it changes a switch inhibitor of
# the running system, is rejected with the command that takes it. A deployment
# comin records as failed because units failed in the switch passes only when
# the switch's output, read from the journal, names those units alone and each
# works again within `recover`. It passes too when what failed is the
# activation as a user who was logging in or out, or a login that had to be
# killed at its end. The texts of the first are what switch-to-configuration
# prints here, run without a user manager; the others are held against its
# source. The mutants startUpFirst,
# lineBeforeStartUp, refusalIgnored, lineAfterFailure, unbounded,
# inhibitorsUnread, everyUnchanged, fromAnySystem, withoutCredential,
# defaultAgent, unitsNeverRecover, statusAlone, brokenUnread, unknownIgnored,
# listsJudged, statusJudged, statusHidesAll, suppressedUnread, olderSwitch,
# neverRan, oldRunCounts, targetsHaveVersions, targetsSuffice, loopCounts,
# stopsWaited, goneCounts, noWait, anyExit, failedBeforeCounts, absentUnread,
# lostUnread, presentAbsent, lingerUnread, logindAsked, doubtIsNo,
# userUnitsUnread, cyclicExplained, lineBefore, laterLogout, crashIsLogout,
# restartIsLogin, restartIsLogout, endUnread, exitUnread, exitSuffices,
# laterExit, anyFollowing, lostBusUnread, lostDirectoryUnread,
# killedUnread, anyLoginFailure and neverUp each fail their case. So does the program itself in a unit whose PATH lacks nix-env
# (unitWithoutNixEnv).
# checks.x86_64-linux.fleet-converge-signers runs the restart of comin for what
# it started with.
{
  config,
  lib,
  self,
  ...
}:
let
  host = self.lib.convergingHost { };
in
{
  perSystem =
    {
      pkgs,
      self',
      system,
      ...
    }:
    let
      uuid = "0123abcd-4567-89ef-0123-456789abcdef";
      watchId = "0123abcd4567";
      # The configuration hosts render, whose comin timeout must stay 10 s,
      # and a control with another value that the pin must reject.
      production = config.flake.lib.fleetConvergence.healthConfigOf "pyrite" "nixos";
      productionConfig = pkgs.writeText "health-production.json" (builtins.toJSON production);
      # nix-env as the watcher and the health check call it, over the fixture's
      # systems, which are no store paths; it records its call as an event.
      nixEnv = pkgs.writeShellScriptBin "nix-env" ''
        [ "$1 $3" = "-p --set" ] && [ -d "$4" ] || exit 1
        ln -sfn "$4" "$2-9-link"
        ln -sfn "$(basename "$2")-9-link" "$2"
        echo profile >>"$FLEET_DEPLOY_WATCH_ROOT/events"
      '';
      # The recorder of the posts: one JSON line each.
      recorder = pkgs.writeShellScript "ntfy-send-recorder" ''
        ${lib.getExe pkgs.jq} -nc --arg message "$1" --arg topic "$2" --arg token "$NTFY_TOKEN_FILE" \
          '{message: $message, topic: $topic, token: $token, args: $ARGS.positional}' --args -- "''${@:3}" \
          >>"$FLEET_DEPLOY_WATCH_ROOT/posts"
      '';
      token = "fixture-token";
      privateForge = self'.packages.private-forge;
      refusingCache = pkgs.writeText "refusing-cache.py" ''
        import http.server, os, sys


        class Handler(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                refused = self.headers.get("User-Agent", "").startswith("Python-urllib")
                self.send_response(403 if refused else 200)
                self.end_headers()


        server = http.server.HTTPServer(("127.0.0.1", 0), Handler)
        with open(sys.argv[1] + ".new", "w") as f:
            f.write(str(server.server_port))
        os.rename(sys.argv[1] + ".new", sys.argv[1])
        server.serve_forever()
      '';
      movedSource = self.lib.movedSource {
        credential = "${pkgs.writeText "fixture-token" token}";
      };
      # Each mutant is the program, or its module start_up.py, with one text
      # replaced.
      mutant =
        name: file: from: to:
        pkgs.runCommand "fleet-converge-health-${name}" { } ''
          mkdir -p "$out/bin"
          cp ${../../pkgs/by-name/fleet-converge-health}/{fleet_converge_health,start_up}.py "$out/bin/"
          chmod +w "$out/bin/"*
          substituteInPlace "$out/bin/${file}.py" --replace-fail ${lib.escapeShellArg from} ${lib.escapeShellArg to}
          printf '#!%s\nPATH=$PATH:${lib.makeBinPath [ pkgs.git ]} exec ${lib.getExe pkgs.python3} %s/bin/fleet_converge_health.py\n' ${pkgs.runtimeShell} "$out" \
            >"$out/bin/fleet-converge-health"
          chmod +x "$out/bin/fleet-converge-health"
        '';
      confirms = "    verdict = run(\"fleet-deploy-watch\", \"--confirm\", watch_id)\n";
      refused = "the watcher refused the confirmation: {verdict.stderr.strip()}\", file=sys.stderr)\n        return 1\n";
      stepFailed = "closure, why)}\", file=sys.stderr)\n        return 1\n";
      mutants = {
        startUpFirst =
          mutant "startUpFirst" "fleet_converge_health" confirms
            "    set_start_up(config, closure)\n${confirms}";
        lineBeforeStartUp = mutant "lineBeforeStartUp" "fleet_converge_health" "    why = set_start_up(" (
          "    run(\"deploy-record-append\", \"--file\", config[\"record\"], json.dumps(convergence_line(config, deploy, commit, closure)))\n"
          + "    why = set_start_up("
        );
        refusalIgnored = mutant "refusalIgnored" "fleet_converge_health" refused (
          lib.removeSuffix "        return 1\n" refused
        );
        lineAfterFailure = mutant "lineAfterFailure" "fleet_converge_health" stepFailed (
          lib.removeSuffix "        return 1\n" stepFailed
        );
        unitsNeverRecover =
          mutant "unitsNeverRecover" "fleet_converge_health"
            "refused = switch_problem(config, error, closure, before)"
            "refused = deployment_problem(verdict, error)";
        statusAlone =
          mutant "statusAlone" "fleet_converge_health"
            "        refused = switch_problem(config, error, closure, before)\n"
            "        refused = None if error.endswith(\"exit status 4\") else deployment_problem(verdict, error)\n";
        brokenUnread = mutant "brokenUnread" "fleet_converge_health" "    if other:\n" "    if False:\n";
        unknownIgnored =
          mutant "unknownIgnored" "fleet_converge_health"
            " or not listed and SUSPICIOUS.match(line) and not UNITS_LISTED.fullmatch(line)"
            "";
        listsJudged =
          mutant "listsJudged" "fleet_converge_health" " and not UNITS_LISTED.fullmatch(line)"
            "";
        statusJudged =
          mutant "statusJudged" "fleet_converge_health" "            listed = True\n"
            "            listed = False\n";
        statusHidesAll =
          mutant "statusHidesAll" "fleet_converge_health" "BROKEN.fullmatch(line) or not listed and"
            "not listed and";
        suppressedUnread =
          mutant "suppressedUnread" "fleet_converge_health" ", \"+\", f\"MESSAGE_ID={SUPPRESSED}\")"
            ")";
        olderSwitch = mutant "olderSwitch" "fleet_converge_health" "            return lines[::-1], at\n" (
          "            if any(line == \"@\" for _, line in lines):\n"
          + "                return [line for line in lines[::-1] if line[1] != \"@\"], at\n"
          + "            lines.append((at, \"@\"))\n"
        );
        neverRan = mutant "neverRan" "fleet_converge_health" " and ran\n" "\n";
        oldRunCounts = mutant "oldRunCounts" "fleet_converge_health" "(active > since and " "(";
        loopCounts =
          mutant "loopCounts" "fleet_converge_health" " and time.monotonic() * 1e6 - active >= steady * 1e6"
            "";
        targetsHaveVersions =
          mutant "targetsHaveVersions" "fleet_converge_health" "unit.endswith(\".target\") or "
            "";
        targetsSuffice =
          mutant "targetsSuffice" "fleet_converge_health"
            "if all(unit.endswith(\".target\") for unit in named) and (named or not absent):"
            "if not (named or absent):";
        stopsWaited = mutant "stopsWaited" "fleet_converge_health" "    if left:\n" "    if False:\n";
        goneCounts =
          mutant "goneCounts" "fleet_converge_health"
            "        return state.get(\"ActiveState\") == \"inactive\"\n"
            "        return True\n";
        noWait = mutant "noWait" "fleet_converge_health" "time.monotonic() + config[\"recover\"]" "0";
        anyExit =
          mutant "anyExit" "fleet_converge_health" "fails with exit status 4\""
            "fails with exit status .\"";
        failedBeforeCounts =
          mutant "failedBeforeCounts" "fleet_converge_health" "judged = waiting = failed - known"
            "judged = waiting = failed";
        absentUnread =
          mutant "absentUnread" "fleet_converge_health" "if not lost and not faulty and came_or_left"
            "if False and came_or_left";
        lostUnread = mutant "lostUnread" "fleet_converge_health" "if not lost and " "if ";
        presentAbsent =
          mutant "presentAbsent" "fleet_converge_health" "came_or_left(user, begun, at)"
            "True";
        lingerUnread =
          mutant "lingerUnread" "fleet_converge_health" "    if lingers(user):\n"
            "    if False:\n";
        logindAsked =
          mutant "logindAsked" "fleet_converge_health" "return user in os.listdir(LINGER)"
            "return run(\"loginctl\", \"show-user\", user, \"-p\", \"Linger\", \"--value\").stdout.strip() == \"yes\"";
        doubtIsNo =
          mutant "doubtIsNo" "fleet_converge_health" "    except OSError:\n        return True\n"
            "    except OSError:\n        return False\n";
        userUnitsUnread =
          mutant "userUnitsUnread" "fleet_converge_health" "not lost and not faulty"
            "not lost";
        cyclicExplained =
          mutant "cyclicExplained" "fleet_converge_health" "(?:Transaction for \\S+ is destructive"
            "(?:(?!Unit |Operation refused).*|Transaction for \\S+ is destructive";
        lineBefore =
          mutant "lineBefore" "fleet_converge_health" "user, begun, first = m[1], at, len(kept)"
            "user, begun, first = m[1], lines[lines.index((at, line)) - 1][0], len(kept)";
        laterLogout =
          mutant "laterLogout" "fleet_converge_health" "        if at > failed:\n"
            "        if False:\n";
        crashIsLogout =
          mutant "crashIsLogout" "fleet_converge_health" "        was_up = unit == manager and"
            "        was_up = False and unit == manager and";
        exitUnread =
          mutant "exitUnread" "fleet_converge_health" "            exits.append(at)\n"
            "            pass\n";
        exitSuffices =
          mutant "exitSuffices" "fleet_converge_health" "following == (\"stop\", \"done\") and any("
            "any(";
        anyFollowing =
          mutant "anyFollowing" "fleet_converge_health" "following == (\"stop\", \"done\")"
            "following";
        laterExit =
          mutant "laterExit" "fleet_converge_health" "any(at < said <= failed for said in exits)"
            "exits";
        lostDirectoryUnread =
          mutant "lostDirectoryUnread" "fleet_converge_health"
            "    r\"|\\s*(?:No such file or directory|Permission denied) \\(os error \\d+\\)\"\n"
            "";
        lostBusUnread =
          mutant "lostBusUnread" "fleet_converge_health"
            "    r\"|\\s*Failed to read/write data, disconnected from D-Bus\\?\"\n"
            "";
        restartIsLogin =
          mutant "restartIsLogin" "fleet_converge_health"
            "if job == \"restart\" or (number, \"restart\") in ended:"
            "if job == \"restart\":";
        restartIsLogout =
          mutant "restartIsLogout" "fleet_converge_health"
            "        if job == \"restart\" or (number, \"restart\") in ended:\n            return False\n"
            "        if job == \"restart\":\n            return True\n";
        endUnread =
          mutant "endUnread" "fleet_converge_health" "return (number, \"stop\") in ended"
            "return True";
        killedUnread = mutant "killedUnread" "fleet_converge_health" "    if m is None:\n" "    if True:\n";
        anyLoginFailure =
          mutant "anyLoginFailure" "fleet_converge_health" "state.get(\"Result\") == \"timeout\" and "
            "";
        neverUp = mutant "neverUp" "fleet_converge_health" " and was_up" "";
        defaultAgent =
          mutant "defaultAgent" "fleet_converge_health"
            ", headers={\"User-Agent\": \"fleet-converge-health\"}"
            "";
        withoutCredential =
          mutant "withoutCredential" "fleet_converge_health" ", **probe[\"environment\"]}"
            "}";
        unbounded =
          mutant "unbounded" "start_up" "timeout=max(0, deadline - time.monotonic())"
            "timeout=None";
        inhibitorsUnread =
          mutant "inhibitorsUnread" "fleet_converge_health" "    if not changed:\n"
            "    if True:\n";
        everyUnchanged =
          mutant "everyUnchanged" "fleet_converge_health" "    if not changed:\n"
            "    if False:\n";
        fromAnySystem =
          mutant "fromAnySystem" "fleet_converge_health" " or before.get(\"running\") != running:"
            ":";
      };
      window = (config.flake.lib.fleetConvergence.gateConfigOf "pyrite" "").confirmWindow;
      controlConfig = pkgs.writeText "health-control.json" (
        builtins.toJSON (production // { cominTimeout = 9; })
      );
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        fleet-converge-health = {
          class = "medium";
          measured = false;
        };
      };
      checks.fleet-converge-health =
        pkgs.runCommand "fleet-converge-health"
          {
            nativeBuildInputs = [
              self'.packages.fleet-converge-health
              (self'.packages.fleet-deploy-watch.override { nix = nixEnv; })
              nixEnv
              self'.packages.deploy-record-append
              pkgs.git
              pkgs.jq
            ];
          }
          ''
            failed=0
            fail() { echo "fleet-converge-health: $1: $2"; failed=1; }

            pinned() { jq -e '.cominTimeout == 10' "$1" >/dev/null; }
            pinned ${productionConfig} || fail production "the rendered cominTimeout is not 10: $(jq .cominTimeout ${productionConfig})"
            ! pinned ${controlConfig} || fail production "the pin accepts a cominTimeout of 9"

            jq -e --argjson window ${toString window} '.settle + .recover + .cominTimeout + 60 <= $window' ${productionConfig} >/dev/null \
              || fail production "the settle, the recovery and comin's timeout leave less than 60 s of the ${toString window} s window"

            # The source sets status 4 in no place the health check does not
            # know, and prints what it reads.
            switch=${pkgs.switch-to-configuration-ng.src}/src/main.rs
            sed -n '/^fn do_system_switch/,$p' "$switch" >"$TMPDIR/switch.rs"
            [ "$(grep -c 'exit_code = 2;' "$TMPDIR/switch.rs") $(grep -c 'exit_code = 4;' "$TMPDIR/switch.rs")" = "1 9" ] \
              || fail switch "switch-to-configuration sets its exit status in other places; read them against BROKEN, UNIT_FAILED and UNITS_FAILED"
            grep -qF '"reloading user units for {name}..."' "$TMPDIR/switch.rs" || fail switch "the switch names a user in other words; read it against USER_BEGINS"
            # Every failure that the activation as a user can name, read against
            # LOGIN_EXPLAINS: those of a lost bus or directory, of a job, and of a
            # unit file.
            sed -n '/^fn get_active_units/,/^}/p;/^fn block_on_jobs/,/^}/p;/^fn do_user_switch/,/^}/p' "$switch" \
              | grep -oE '"(Failed to|warning:) [^"]*("|$)' | LC_ALL=C sort -u >"$TMPDIR/user-texts"
            diff - "$TMPDIR/user-texts" <<'EOF' || fail switch "the activation as a user names other failures; read them against LOGIN_EXPLAINS"
            "Failed to add signal match for systemd removed jobs"
            "Failed to create {}"
            "Failed to get full path to current executable"
            "Failed to list systemd units"
            "Failed to open dbus connection"
            "Failed to process dbus messages while waiting for jobs"
            "Failed to process dbus messages"
            "Failed to read user manager environment: {err}"
            "Failed to reload user unit {unit}: {err}"
            "Failed to remove jobs token"
            "Failed to remove {}"
            "Failed to restart nixos-activation.service: {err}"
            "Failed to restart user unit {unit}: {err}"
            "Failed to set permissions on {}"
            "Failed to start user unit {unit}: {err}"
            "Failed to subscribe to systemd dbus messages"
            "Failed to {job} user unit {unit}"
            "warning: the following user units failed: {}\n\
            EOF
            # What a user manager says when it is told to end.
            grep -qx 'Description=Exit the Session' ${pkgs.systemd}/example/systemd/user/exit.target \
              && grep -rqaF 'Activating special unit %s...' ${pkgs.systemd}/lib/systemd \
              || fail systemd "a user manager that ends says it in other words; read them against MANAGER_EXITS"
            # The list of failed units is its last text of its own.
            [ "$(sed '/^}/q' "$TMPDIR/switch.rs" | sed -n '/the following units failed/,$p' | grep -cE 'print(ln)?!')" = 0 ] \
              || fail switch "switch-to-configuration prints something after its list of failed units"
            while IFS= read -r text; do
              grep -qF -- "$text" "$TMPDIR/switch.rs" || fail switch "switch-to-configuration no longer prints: $text"
            done <<'EOF'
            "Failed to run activate script"
            "Unable to list users with logind: {err}"
            "warning: failed to stat {} for user {name}; \
            "warning: user activation for {name} failed"
            "Failed to restart {SYSINIT_REACTIVATION_TARGET}: {err}"
            "Failed to reload {unit}: {err}"
            "Failed to restart {unit}: {err}"
            "Failed to start {unit}: {err}"
            "Failed to {job} {unit}"
            "warning: the following units failed: {}"
            EOF

            # What the activation as a user prints while that user logs in or
            # out, from the program itself: before the manager listens, once it
            # has closed its bus, and before it has joined the bus.
            me=$(id -un) uid=$(id -u)
            mkdir -p "$TMPDIR/user"/{early,closed,alone}
            ${lib.getExe pkgs.python3} -c 'import socket, sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$TMPDIR/user/closed/bus"
            ${lib.getExe' pkgs.dbus "dbus-daemon"} --config-file=${pkgs.dbus}/share/dbus-1/session.conf \
              --address="unix:path=$TMPDIR/user/alone/bus" --nopidfile --fork --print-pid >"$TMPDIR/bus.pid"
            program=$(readlink -f ${lib.getExe' pkgs.switch-to-configuration-ng "switch-to-configuration"})
            asUser() {
              ! env -i XDG_RUNTIME_DIR="$TMPDIR/user/$1" __NIXOS_SWITCH_TO_CONFIGURATION_PARENT_EXE="$program" \
                TOPLEVEL="$TMPDIR" OLD_TOPLEVEL="$TMPDIR" NIXOS_ACTION=test "$program" >"$TMPDIR/user/$1.said" 2>&1 \
                || fail switch "a user's activation succeeds without a manager ($1)"
              grep -qF "$2" "$TMPDIR/user/$1.said" || fail switch "a user's activation says of a manager that is not there ($1): $(cat "$TMPDIR/user/$1.said")"
              cat "$TMPDIR/user/$1.said"
            }
            asUser early "Unable to autolaunch a dbus-daemon"
            asUser closed "Connection refused"
            asUser alone "Failed to subscribe to systemd dbus messages"
            kill "$(cat "$TMPDIR/bus.pid")"

            mkdir -p "$TMPDIR/bin"
            cat >"$TMPDIR/bin/comin" <<'EOF'
            #!${pkgs.runtimeShell}
            [ ! -e "$FLEET_DEPLOY_WATCH_ROOT/comin-hangs" ] || exec sleep 60
            printf '{"store":{"generations":[{"uuid":"${uuid}","out_path":"%s"}]}}\n' "$(cat "$FLEET_DEPLOY_WATCH_ROOT/out-path")"
            EOF
            cat >"$TMPDIR/bin/systemctl" <<'EOF'
            #!${pkgs.runtimeShell}
            r=$FLEET_DEPLOY_WATCH_ROOT
            case "$1" in
              --failed) cat "$r/failed" 2>/dev/null ;;
              is-active) [ ! -e "$r/collector-down" ] ;;
              show)
                shown=$r/units/''${!#}
                # A unit with a .back file recovers one second after the health
                # check first looks at it, however late a busy host starts it.
                if [ -e "$shown.back" ]; then
                  if [ -e "$r/back" ]; then
                    shown=$shown.back
                  elif mkdir "$r/looked" 2>/dev/null; then
                    (sleep 1 && touch "$r/back") >/dev/null 2>&1 &
                  fi
                fi
                # @<n>@ stands for the time n seconds ago.
                while IFS= read -r line; do
                  if [[ $line =~ ^(.*)@([0-9]+)@$ ]]; then
                    line=''${BASH_REMATCH[1]}$(${lib.getExe pkgs.python3} -c "import time; print(int((time.monotonic() - ''${BASH_REMATCH[2]}) * 1e6))")
                  fi
                  echo "$line"
                done <"$shown"
                ;;
            esac
            EOF
            # logind restarts and does not answer.
            printf '#!${pkgs.runtimeShell}\nexit 1\n' >"$TMPDIR/bin/loginctl"
            cat >"$TMPDIR/bin/journalctl" <<'EOF'
            #!${pkgs.runtimeShell}
            case " $* " in
              *" --reverse "*" --boot _PID=1 UNIT=user@$(id -u).service UNIT=user-runtime-dir@$(id -u).service + _SYSTEMD_UNIT=user@$(id -u).service _COMM=systemd MESSAGE=Activating special unit Exit the Session... ") tac "$FLEET_DEPLOY_WATCH_ROOT/jobs" ;;
              *" --reverse "*" _SYSTEMD_INVOCATION_ID=fixture-run + MESSAGE_ID="*) tac "$FLEET_DEPLOY_WATCH_ROOT/journal" ;;
              *" --reverse "*" _SYSTEMD_INVOCATION_ID=fixture-run "*) tac "$FLEET_DEPLOY_WATCH_ROOT/journal" | grep -v MESSAGE_ID ;;
              *) exit 1 ;;
            esac
            EOF
            cat >"$TMPDIR/bin/launchctl" <<'EOF'
            #!${pkgs.runtimeShell}
            r=$FLEET_DEPLOY_WATCH_ROOT
            if [ "$1" = list ]; then cat "$r/launchctl-list"; else echo "$*" >>"$r/launchctl"; fi
            EOF
            chmod +x "$TMPDIR/bin/"*
            # The rollback watcher and nix-env are this check's, over fixtures.
            ln -s "$(command -v nix-env)" "$(command -v fleet-deploy-watch)" "$TMPDIR/bin/"
            export PATH=$TMPDIR/bin:$PATH
            ${host.unitPath}
            unit_path "$TMPDIR/unit" ${host.pathOf "comin"}
            unit_path "$TMPDIR/unit-without-nix-env" ${host.pathOf "comin"}
            rm "$TMPDIR/unit-without-nix-env/nix-env"
            unit=$TMPDIR/unit

            mkdir "$TMPDIR/private"
            git init -q --bare "$TMPDIR/private/forge.git"
            ${lib.getExe privateForge} 8177 "$TMPDIR/private" ${token} 2>/dev/null &
            forge=$!

            # The token is for the source's origin alone.
            (
              ${lib.toShellVars movedSource.convergence.sourceEnvironment}
              export ${toString (lib.attrNames movedSource.convergence.sourceEnvironment)} GIT_TERMINAL_PROMPT=0
              printf 'protocol=http\nhost=127.0.0.1:8177\n\n' | git credential fill | grep -qx password=${token} \
                && ! printf 'protocol=http\nhost=other.example\n\n' | git credential fill 2>/dev/null | grep password=
            ) || {
              echo "the source's credential is not offered to its origin alone"
              exit 1
            }

            # setup <case> <class>: a host running `old` whose watcher saw the
            # switch to `new`, healthy unless the case changes it.
            setup() {
              case=$1 class=$2
              r=$(mktemp -d "$TMPDIR/root-XXXXXX")
              export FLEET_DEPLOY_WATCH_ROOT=$r FLEET_DEPLOY_WATCH_UID=0 FLEET_DEPLOY_WATCH_CAFFEINATE=true
              if [ "$class" = darwin ]; then export FLEET_DEPLOY_WATCH_OS=Darwin; else export FLEET_DEPLOY_WATCH_OS=Linux; fi
              mkdir -p "$r/run/fleet-deploy" "$r/var/run/fleet-deploy" "$r/var/log" "$r/etc/fleet-deploy-watch" \
                "$r/sys/old/bin" "$r/sys/new/bin" "$r/nix/var/nix/profiles" "$r/cache"
              for s in "$r/sys/old/activate" "$r/sys/old/bin/switch-to-configuration"; do
                printf '#!${pkgs.runtimeShell}\necho rolled-back >>"%s/rollbacks"\nln -sfn "%s/sys/old" "%s/run/current-system"\n' "$r" "$r" "$r" >"$s"
                chmod +x "$s"
              done
              printf '#!${pkgs.runtimeShell}\n[ "$1" = boot ] || exit 1\nr=%s\n' "$r" >"$r/sys/new/bin/switch-to-configuration"
              cat >>"$r/sys/new/bin/switch-to-configuration" <<'EOF'
            [ ! -e "$r/boot-hangs" ] || sleep 20
            [ ! -e "$r/boot-fails" ] || { echo "no space left on /boot"; exit 1; }
            grep -q '"kind":"converged"' "$r/var/log/deploy-record.jsonl" && echo line >>"$r/events"
            [ "$(head -n 1 "$r"/run/fleet-deploy/*.verdict 2>/dev/null)" = confirmed ] || echo unconfirmed >>"$r/events"
            echo boot >>"$r/events"
            EOF
              chmod +x "$r/sys/new/bin/switch-to-configuration"
              echo system >"$r/etc/fleet-deploy-watch/domain"
              echo org.vanixiets.fleet-deploy-watch >"$r/etc/fleet-deploy-watch/label"
              ln -s "$r/sys/old" "$r/run/current-system"
              ln -s "$r/sys/old" "$r/nix/var/nix/profiles/system-8-link"
              ln -s system-8-link "$r/nix/var/nix/profiles/system"
              printf '{"command":"%s","tokenFile":"/fixture/token","topic":"fleet-alerts"}\n' ${recorder} >"$r/post.json"
              echo "$r/sys/new" >"$r/out-path"
              cp -r "$TMPDIR/private/forge.git" "$r/forge.git"
              touch "$r/cache/nix-cache-info"
              printf 'PID\tStatus\tLabel\n412\t0\torg.nixos.otelcol\n-\t0\torg.nixos.activate-system\n' >"$r/launchctl-list"
              jq -n -c --arg c "$r/sys/new" '{host: "pyrite", kind: "activation", closure: $c, ts: "2026-12-01T00:00:00.000Z"}' \
                >"$r/var/log/deploy-record.jsonl"
              jq -n --arg r "$r" --arg class "$class" '{
                host: "pyrite", class: $class, record: ($r + "/var/log/deploy-record.jsonl"),
                currentSystem: ($r + "/run/current-system"), profile: ($r + "/nix/var/nix/profiles/system"),
                startUpTimeout: 5, startUpGrace: 5, startUpPosted: ($r + "/start-up-posted"), post: ($r + "/post.json"),
                settle: 0, recover: 4, steady: 1, probeTimeout: 2, probeInterval: 1, cominTimeout: 1, failedAtArm: ($r + "/failed-at-arm.json"),
                probes: {forge: {address: ($r + "/forge.git"), environment: {}}, cache: ("file://" + $r + "/cache/nix-cache-info")},
                collector: (if $class == "nixos" then "opentelemetry-collector" else "org.nixos.otelcol" end)
              }' >"$r/health.json"
              export FLEET_CONVERGE_HEALTH_CONFIG=$r/health.json
              mkdir "$r/units"
              : >"$r/journal"
              : >"$r/jobs"
              mkdir "$r/linger"
              export FLEET_CONVERGE_LINGER=$r/linger
              at=1000
              export INVOCATION_ID=fixture-run
              late= comin_status=done comin_error= window=300 stays= before= trailer=
            }

            # judge: arm the watcher, switch (unless $stays), run the health
            # check, whose seconds $took holds, and wait for the watcher to end.
            # The health check gets the PATH of comin's unit alone, after
            # $before; a Mac's job gets the builder's, which stands in for the
            # system's directories that end the job's own.
            judge() {
              if [ "$class" = darwin ]; then
                printf '%s 7200 %s\n%s\n' ${watchId} "$window" '{"host":"pyrite","rejected":"dddd","commit":"mmmm"}' >"$r/var/run/fleet-deploy/request"
                fleet-deploy-watch --run >"$r/watch.log" 2>&1 &
              else
                FLEET_DEPLOY_WATCH_RUNNING=$r/sys/old FLEET_DEPLOY_WATCH_STARTUP=$r/sys/old \
                  fleet-deploy-watch ${watchId} 7200 "$window" '{"host":"pyrite","rejected":"dddd","commit":"mmmm"}' >"$r/watch.log" 2>&1 &
              fi
              pid=$!
              sleep 1
              [ -n "$stays" ] || ln -sfn "$r/sys/new" "$r/run/current-system"
              sleep 6
              if [ -n "$late" ]; then (sleep 1 && touch "$late") & fi
              health=$(command -v fleet-converge-health)
              if [ "$class" = darwin ]; then path=$PATH; else path=''${before:+$before:}$unit; fi
              start=$SECONDS
              [ -z "$comin_status" ] || export COMIN_STATUS=$comin_status COMIN_ERROR_MSG=$comin_error
              COMIN_GENERATION=${uuid} COMIN_GIT_SHA=dddd COMIN_GIT_MSG="$(printf 'deploy: main mmmm\n\nMain: mmmm%b' "$trailer")" \
                PATH=$path "$health" >"$r/health.log" 2>&1 && status=0 || status=$?
              took=$((SECONDS - start))
              unset COMIN_STATUS COMIN_ERROR_MSG
              for _ in $(seq 7); do
                kill -0 "$pid" 2>/dev/null || break
                sleep 1
              done
              kill -0 "$pid" 2>/dev/null && { fail "$case" "the watcher is still running: $(tr '\n' ';' <"$r/watch.log")"; kill "$pid"; }
              return 0
            }

            count() { grep -c "\"kind\":\"$1\"" "$r/var/log/deploy-record.jsonl" || true; }

            passes() {
              [ "$status" = 0 ] || fail "$case" "failed: $(cat "$r/health.log")"
              [ -e "$r/rollbacks" ] && fail "$case" "the watcher returned the host"
              [ "$(count rejected)" = 0 ] || fail "$case" "a rejected line was appended"
              jq -e --arg c "$r/sys/new" 'select(.kind == "converged") | .host == "pyrite" and .converged == "dddd" and .commit == "mmmm" and .closure == $c and .generation == "9"' \
                "$r/var/log/deploy-record.jsonl" >/dev/null || fail "$case" "no convergence line: $(cat "$r/var/log/deploy-record.jsonl")"
              [ "$(count converged)" = 1 ] || fail "$case" "$(count converged) convergence lines, not 1"
              # After the confirmation and before the line; a Mac has no boot
              # entry.
              if [ "$class" = nixos ]; then want="profile boot"; else want=profile; fi
              [ "$(events)" = "$want" ] || fail "$case" "the start-up step ran as: $(events), not: $want"
            }
            events() { cat "$r/events" 2>/dev/null | paste -s -d ' ' -; }
            startsFrom() { readlink -f "$r/nix/var/nix/profiles/system"; }
            posts() { if [ -e "$r/posts" ]; then jq -s length "$r/posts"; else echo 0; fi; }

            # fails <reason>: rejected for a reason containing <reason>.
            fails() {
              [ "$status" = 1 ] || fail "$case" "exited $status: $(cat "$r/health.log")"
              [ -e "$r/rollbacks" ] || fail "$case" "the watcher did not return the host: $(tr '\n' ';' <"$r/watch.log")"
              [ "$(count converged)" = 0 ] || fail "$case" "a convergence line was appended"
              [ "$(count rejected)" = 1 ] || fail "$case" "$(count rejected) rejected lines, not 1"
              jq -e --arg want "$1" 'select(.kind == "rejected") | .rejected == "dddd" and .commit == "mmmm" and (.reason | contains($want))' \
                "$r/var/log/deploy-record.jsonl" >/dev/null || fail "$case" "no rejected line naming $1: $(cat "$r/var/log/deploy-record.jsonl")"
            }

            passing() {
              setup pass nixos
              judge
              passes
            }

            # The second trailer of a release that every server takes at once
            # leaves the Main: commit readable.
            passingAtOnce() {
              setup "pass at once" nixos
              trailer='\nServers: all at once'
              judge
              passes
            }

            # The watcher's window ends after the health check judged the host
            # and before it confirms: the check's own confirmation waits until
            # the watcher returned the host, and is refused.
            windowEnded() {
              setup "window ended before the confirmation" nixos
              window=5
              mkdir "$r/bin"
              cat >"$r/bin/fleet-deploy-watch" <<'EOF'
            #!${pkgs.runtimeShell}
            if [ "$1" = --confirm ]; then
              for _ in $(seq 20); do
                [ ! -e "$FLEET_DEPLOY_WATCH_ROOT/rollbacks" ] || break
                sleep 1
              done
            fi
            PATH=''${PATH#"$FLEET_DEPLOY_WATCH_ROOT/bin:"}
            exec fleet-deploy-watch "$@"
            EOF
              chmod +x "$r/bin/fleet-deploy-watch"
              before=$r/bin
              judge
              [ "$status" = 1 ] || fail "$case" "exited $status: $(cat "$r/health.log")"
              grep -q 'the watcher refused the confirmation' "$r/health.log" || fail "$case" "no refusal: $(cat "$r/health.log")"
              [ -e "$r/rollbacks" ] || fail "$case" "the watcher did not return the host"
              [ "$(count converged)" = 0 ] || fail "$case" "a convergence line was appended"
              [ -z "$(events)" ] && [ "$(startsFrom)" = "$r/sys/old" ] \
                || fail "$case" "the start-up system was set: $(events); $(startsFrom)"
            }

            # A start-up step that fails after the accepted confirmation, or
            # does not end within the fixture's 5 s: posted once, no line, the
            # release stays.
            startUpFails() {
              setup "the start-up step $1" nixos
              touch "$r/boot-$1"
              judge
              [ "$status" = 1 ] || fail "$case" "exited $status: $(cat "$r/health.log")"
              [ "$took" -le 12 ] || fail "$case" "the health check took $took s"
              [ ! -e "$r/rollbacks" ] && [ "$(readlink -f "$r/run/current-system")" = "$r/sys/new" ] || fail "$case" "the host was returned"
              [ "$(count converged)$(count rejected)" = 00 ] || fail "$case" "a line was appended: $(cat "$r/var/log/deploy-record.jsonl")"
              [ "$(posts)" = 1 ] || fail "$case" "$(posts) posts, not 1"
              jq -e --arg want "$2" '.topic == "fleet-alerts" and .token == "/fixture/token" and any(.args[]; . == "Priority: high")
                and any(.args[]; . == "Title: pyrite could not set main mmmm as the boot default")
                and (.message | contains("pyrite runs main mmmm") and contains($want))' "$r/posts" >/dev/null \
                || fail "$case" "wrong post: $(cat "$r/posts" 2>/dev/null)"
            }

            # mutantFails <name> <bin> <message> <case>...: the case fails on
            # that health check with the message.
            mutantFails() {
              if (failed=0; PATH=$2/bin:$PATH; "''${@:4}"; [ "$failed" = 0 ]) >"$TMPDIR/$1.log" 2>&1; then
                fail "mutant $1" "passed its case"
              elif grep -qF "$3" "$TMPDIR/$1.log"; then
                echo "mutant $1 rejected: $3"
              else
                fail "mutant $1" "failed otherwise: $(cat "$TMPDIR/$1.log")"
              fi
            }

            failedUnit() {
              setup "failed unit" nixos
              printf 'broken.service loaded failed failed Broken\n' >"$r/failed"
              judge
              fails "failed unit broken.service"
            }

            # An activation script that fails, as a secrets install does,
            # leaves the new system running and no unit failed.
            cominRecordsTheDeploymentAsFailed() {
              setup "comin records the deployment as failed" nixos
              comin_status=failed comin_error="command $r/sys/new/bin/switch-to-configuration switch fails with exit status 2"
              judge
              fails "comin records the deployment as failed: command $r/sys/new/bin/switch-to-configuration switch fails with exit status 2"
            }

            darwinCominRecordsTheDeploymentAsFailed() {
              setup "darwin, comin records the deployment as failed" darwin
              comin_status=failed comin_error="system activation command $r/sys/new/activate fails with exit status 1"
              judge
              fails "comin records the deployment as failed: system activation command"
            }

            # logged <text>: comin logged it, a second after its last line.
            logged() {
              at=$((at + 1000))
              jq -nc --arg text "$1" --arg at "$at" '{__MONOTONIC_TIMESTAMP: $at,
                MESSAGE: "time=\"2026-12-01T00:00:00Z\" level=info msg=\($text | tojson)"}' >>"$r/journal"
            }
            # switched <line>...: a switch to the release printed the lines.
            switched() {
              logged "nix: running '$r/sys/new/bin/switch-to-configuration test'"
              since=$at
              logged "logs: activating the configuration..."
              local line
              for line in "$@"; do logged "logs: $line"; done
            }
            # unit <name> <ActiveState> <Result> <when it last started> [LoadState] [when it last stopped being active]
            unit() {
              printf 'LoadState=%s\nActiveState=%s\nResult=%s\nActiveEnterTimestampMonotonic=%s\nExecMainStartTimestampMonotonic=%s\nActiveExitTimestampMonotonic=%s\n' "''${5:-loaded}" "$2" "$3" "$4" "$4" "''${6:-0}" >"$r/units/$1.new"
              mv "$r/units/$1.new" "$r/units/$1"
            }
            # unitsFailed <case>: comin records the switch's status 4.
            unitsFailed() {
              setup "$1" nixos
              comin_status=failed comin_error="command $r/sys/new/bin/switch-to-configuration test fails with exit status 4"
            }

            # The lines that systemctl prints of a failed unit.
            unitStatus=("× post.service - Fleet alert evaluator" "     Active: failed (Result: exit-code) since Thu 2026-12-24 19:24:11 UTC; 17s ago"
              "Dec 24 19:24:11 pyrite post[7]: warning: heartbeat post failed" "Dec 24 19:24:11 pyrite systemd[1]: post.service: Failed with result 'exit-code'.")

            # The units that failed, or failed to stop, in a switch that
            # passes:
            # - a minute's timer unit that failed while the network
            #   restarted and ran again;
            # - a unit that waited for its automatic restart;
            # - a socket unit with an escaped name;
            # - a target that requires one of these units and stayed active;
            # - a unit the release dropped;
            # - a unit that started anew after its stop had failed.
            #
            # An earlier switch to the same release said worse.
            failedAndRecovered() {
              unitsFailed "units failed in the switch and recovered"
              switched "Failed to run activate script"
              switched "restarting the following units: failed-login-errors.service" "Failed to start post.service" \
                "Failed to stop gone.service" "Failed to stop anew.service" 'Failed to restart a\x2db.socket: a job was refused' "Failed to start net.target" \
                "the following new units were started: on-error.service" "warning: the following units failed: post.service, slow.service" \
                "''${unitStatus[@]}"
              unit post.service inactive success $((since + 60000))
              unit slow.service activating exit-code $((since + 1))
              unit gone.service inactive success 0 not-found
              unit 'a\x2db.socket' active success $((since + 2000))
              unit net.target active success 1
              unit anew.service active success $((since + 3000))
              unit slow.service.back active success $((since + 9000))
              judge
              passes
              grep -q 'failed in the switch and work again: a.x2db.socket, net.target, post.service, slow.service; units that failed to stop but have since stopped or restarted: anew.service, gone.service$' "$r/health.log" || fail "$case" "wrong units: $(cat "$r/health.log")"
            }
            # doesNotRecover <case> <ActiveState> <Result> <start against the switch's> [start itself] [LoadState]
            doesNotRecover() {
              unitsFailed "$1"
              switched "Failed to start late.service"
              unit late.service "$2" "$3" "''${5:-$((since + $4))}" "''${6:-loaded}"
              judge
              fails "exit status 4 (comin's log names the step); not working again: late.service"
              [ "$took" -le 8 ] || fail "$case" "the health check took $took s"
            }
            # It fails soon after every start, and is active at each look.
            failsAfterStarting() { doesNotRecover "a unit fails after every start" active success 0 @0@; }
            # Dropped by the release, and still running.
            goneButRunning() { doesNotRecover "a unit the release dropped runs" active success 0 @2@ not-found; }
            restartsForever() { doesNotRecover "a unit still waits for its restart" activating exit-code 5; }
            # Its dependency failed: it did not run, and is not failed either.
            neverStarted() { doesNotRecover "a unit was not started" inactive success -500; }
            # Its restart failed, so it still runs as the system before had it.
            stillTheOldRun() { doesNotRecover "a unit was not restarted" active success -500; }
            # switchSays <line> <its cause>: beside a unit that recovered.
            switchSays() {
              unitsFailed "the switch says $1"
              switched "$1" "Failed to start post.service"
              unit post.service inactive success $((since + 60000))
              unit web.service active success 1
              judge
              fails "exit status 4 (comin's log names the step); $2"
            }
            # In the program's own list of units a name may say anything; in a
            # line of its own that this check does not know, it rejects.
            unknownWarning() { switchSays "warning: the thing below is broken" "the switch said: warning: the thing below is broken"; }
            unknownError() { switchSays "setting up /etc: an Error occurred" "the switch said: setting up /etc: an Error occurred"; }
            # The program prints nothing after the units' status today.
            brokenAfterTheStatus() {
              unitsFailed "a broken line after the units' status"
              switched "warning: the following units failed: post.service" "''${unitStatus[@]}" "Failed to run activate script"
              unit post.service inactive success $((since + 60000))
              judge
              fails "the switch said: Failed to run activate script"
            }
            messagesSuppressed() {
              unitsFailed "journald left messages out"
              switched "Failed to start post.service"
              jq -nc '{__MONOTONIC_TIMESTAMP: "9", MESSAGE_ID: "a596d6fe7bfa4994828e72309e95d61e", MESSAGE: "Suppressed 12 messages from comin.service"}' >>"$r/journal"
              unit post.service inactive success $((since + 60000))
              judge
              fails "the switch said: Suppressed 12 messages from comin.service"
            }
            # The old process runs on; nothing is waited for.
            stopFailed() {
              unitsFailed "a unit did not stop"
              switched "Failed to stop old.service"
              unit old.service active success 1
              judge
              fails "units that failed to stop and still run as before the switch: old.service"
              [ "$took" -le 3 ] || fail "$case" "the health check took $took s"
            }
            # A target stays active when a unit it wants failed.
            targetAlone() {
              unitsFailed "a target named alone"
              switched "Failed to start net.target"
              unit net.target active success $((since + 1000))
              judge
              fails "the switch names no failed unit but net.target"
            }
            activationScriptFailed() { switchSays "Failed to run activate script" "the switch said: Failed to run activate script"; }
            reloadFailed() { switchSays "Failed to reload web.service" "the switch said: Failed to reload web.service"; }
            userActivationFailed() { switchSays "warning: user activation for op failed" "the switch said: warning: user activation for op failed"; }
            # asMe <case> <line>...: a switch whose activation as $me failed,
            # with what the program said in user/<case>.said and the lines. It ran
            # from $begun to $over.
            asMe() {
              local said
              mapfile -t said <"$TMPDIR/user/$1.said"
              said=("reloading user units for $me..." "''${said[@]}" "''${@:2}" "warning: user activation for $me failed")
              switched "''${said[@]}" "''${after[@]}"
              begun=$((since + 2000)) over=$((since + 1000 * (''${#said[@]} + 1)))
            }
            after=()
            # job <unit> <type> <when> [result]: systemd logged the job $number of
            # the user's manager (user@) or directory (user-runtime-dir@).
            job() {
              jq -nc --arg unit "$1$uid.service" --arg type "$2" --arg at "$3" --arg result "''${4:-}" --arg id "$number" \
                '{__MONOTONIC_TIMESTAMP: $at, UNIT: $unit, JOB_TYPE: $type, JOB_ID: $id} + if $result == "" then {} else {JOB_RESULT: $result} end' >>"$r/jobs"
            }
            wasUp() {
              number=1 && job user-runtime-dir@ start 1 done
              number=2 && job user@ start 2 && job user@ start 3 "done"
            }
            crashed() { jq -nc --arg unit "user@$uid.service" --arg at "$1" '{__MONOTONIC_TIMESTAMP: $at, UNIT: $unit, MESSAGE: "Main process exited"}' >>"$r/jobs"; }
            leaves() {
              number=3 && job user@ stop "$1" && crashed $(($1 + 1)) && job user@ stop $(($1 + 2)) "done"
              number=4 && job user-runtime-dir@ stop $(($1 + 3)) && job user-runtime-dir@ stop $(($1 + 4)) "done"
            }
            comes() {
              number=5 && job user-runtime-dir@ start "$1" && job user-runtime-dir@ start $(($1 + 1)) "done"
              number=6 && job user@ start $(($1 + 2))
            }
            # restarts <when> <gap>: what systemd logs of one restart.
            restarts() {
              number=7 && job user@ stop "$1" && job user@ restart $(($1 + $2)) "done"
              job user@ start $(($1 + 2 * $2)) && job user@ start $(($1 + 3 * $2)) "done"
            }
            notReloaded() {
              judge
              passes
              grep -q "work again: none; units not reloaded for users who were logging in or out: $me\$" "$r/health.log" || fail "$case" "wrong users: $(cat "$r/health.log")"
              [ "$took" -le 3 ] || fail "$case" "the health check took $took s"
            }
            # The directory is there and the manager not yet up.
            loginBefore() {
              unitsFailed "a login just before the switch"
              asMe early
              comes $((begun - 500))
              job user@ start $((over + 500)) "done"
              notReloaded
            }
            loginMeanwhile() {
              unitsFailed "a login while the switch activates as that user"
              asMe alone
              comes $((begun - 500))
              job user@ start $((over - 500)) "done"
              notReloaded
            }
            # systemd ends the manager 10 s after the last logout.
            logoutBefore() {
              unitsFailed "a logout just before the switch"
              asMe closed
              wasUp && leaves $((begun - 500))
              notReloaded
            }
            # systemd refuses jobs beside the one that ends the manager.
            midway="Failed to restart nixos-activation.service: Transaction for nixos-activation.service/restart is destructive (exit.target has 'start' job queued, but 'stop' is included in transaction)."
            logoutMeanwhile() {
              unitsFailed "a logout in the middle of the switch"
              asMe closed "$midway"
              wasUp && leaves $((over - 500))
              notReloaded
            }
            loginAgain() {
              unitsFailed "a logout in the switch and a login after it"
              asMe closed
              wasUp && leaves $((begun + 500)) && comes $((over + 500))
              rmdir "$r/linger"
              notReloaded
            }
            # exits <when>: the manager says that it was told to end.
            exits() { jq -nc --arg at "$1" '{__MONOTONIC_TIMESTAMP: $at, MESSAGE: "Activating special unit Exit the Session..."}' >>"$r/jobs"; }
            # What the switch said as the manager was told to end while it
            # reloaded, which is when systemd logs no beginning of the stop.
            whileReloading=(
              "Failed to start user unit basic.target: Transaction for basic.target/start is destructive (systemd-tmpfiles-setup.service has 'stop' job queued, but 'start' is included in transaction)."
              "Failed to start user unit paths.target: Connection was disconnected before a reply was received"
              "Failed to start user unit default.target: Connection is closed"
              "Failed to start user unit timers.target: Connection is closed"
              "Failed to start user unit sockets.target: Connection is closed"
              "restarting the following user units: nixos-activation.service"
              "Failed to restart nixos-activation.service: Connection is closed"
              "Error: Failed to remove jobs token" "" "Caused by:" "    Connection is closed"
            )
            # said <line>...: as asMe, with these lines alone.
            said() {
              : >"$TMPDIR/user/$BASHPID.said"
              asMe "$BASHPID" "$@"
            }
            # endsUnlogged <when> [type]: the end of a job without its beginning.
            endsUnlogged() { number=3 && job user@ "''${2:-stop}" "$1" "done"; }
            logoutInReload() {
              unitsFailed "a logout while the user manager reloads"
              said "''${whileReloading[@]}"
              wasUp && exits $((over - 500)) && endsUnlogged $((over + 500))
              notReloaded
            }
            # The other texts of a bus that is lost on the way.
            busLost() {
              unitsFailed "a logout at any step of the activation: $1"
              said "''${@:2}"
              wasUp && exits $((over - 500)) && endsUnlogged $((over + 500))
              notReloaded
            }
            busLostAtAJob() { busLost "at a job" "Error: Failed to process dbus messages while waiting for jobs" "" "Caused by:" "    Failed to read/write data, disconnected from D-Bus?"; }
            busLostAtHome() { busLost "at the home" "Error: Failed to process dbus messages" "" "Caused by:" "    Failed to read/write data, disconnected from D-Bus?"; }
            busLostEarly() { busLost "at the signals" "Error: Failed to add signal match for systemd removed jobs" "" "Caused by:" "    Connection is closed"; }
            busLostAtTheUnits() { busLost "at the units" "Error: Failed to list systemd units" "" "Caused by:" "    Connection was disconnected before a reply was received"; }
            directoryLost() { busLost "at the lists" "Error: Failed to remove /run/user/$uid/nixos/start-list" "" "Caused by:" "    Permission denied (os error 13)"; }
            managerLost() {
              busLost "before the bus" "Failed to reload user unit a.service: Remote peer disconnected" "Failed to restart user unit b.service: The name is not activatable" \
                "Failed to start user unit c.service: Could not activate remote peer 'org.freedesktop.systemd1': unit failed" \
                "Failed to start user unit d.service: Message recipient disconnected from message bus without replying"
            }
            # wordsStand <case>: the same words, and the switch counts them.
            wordsStand() {
              unitsFailed "the words of a lost bus: $1"
              said "''${whileReloading[@]}"
              wasUp
            }
            standsLost() { stands "Failed to start user unit basic.target: Transaction for"; }
            lostWithoutStop() { wordsStand "no stop" && standsLost; }
            lostInACrash() { wordsStand "a crash" && crashed $((over - 500)) && standsLost; }
            lostInACrashThenLogin() { wordsStand "a crash and a login" && crashed $((over - 500)) && comes $((over + 500)) && standsLost; }
            lostWithoutAWord() { wordsStand "a stop later, and the manager did not say it ended" && endsUnlogged $((over + 500)) && standsLost; }
            lostBeforeTheExit() { wordsStand "the manager was told to end later" && exits $((over + 300)) && endsUnlogged $((over + 500)) && standsLost; }
            lostAndNotEnded() { wordsStand "the manager has not ended" && exits $((over - 500)) && standsLost; }
            lostInARestart() {
              wordsStand "a restart" && exits $((over - 500)) && endsUnlogged $((over + 500)) restart
              job user@ start $((over + 600)) && job user@ start $((over + 700)) "done"
              standsLost
            }
            lostAsALingerer() {
              wordsStand "a lingering user" && exits $((over - 500)) && endsUnlogged $((over + 500))
              touch "$r/linger/$me"
              standsLost
            }
            # stands <what the switch said>: the activation as $me counts.
            stands() {
              judge
              fails "exit status 4 (comin's log names the step); the switch said: $1"
            }
            userStays() {
              unitsFailed "the user stays"
              asMe closed
              wasUp
              stands "Error: Failed to open dbus connection"
            }
            logoutAfter() {
              unitsFailed "a logout after the activation as that user failed"
              asMe closed
              wasUp && leaves $((over + 500))
              stands "Error: Failed to open dbus connection"
            }
            managerCrashed() {
              unitsFailed "the user manager crashed and a later login started it"
              asMe closed
              wasUp && crashed $((begun + 500)) && comes $((over + 500))
              stands "Error: Failed to open dbus connection"
            }
            noJobs() {
              unitsFailed "the journal holds no job of the user manager"
              asMe closed
              stands "Error: Failed to open dbus connection"
            }
            # restarted <gap>: a restart that began before the failure and is
            # nobody's login or logout.
            restarted() {
              unitsFailed "a restart of the user manager with $1 us between its steps"
              asMe closed "$midway"
              wasUp && restarts $((over - 500)) "$1"
              stands "Error: Failed to open dbus connection"
            }
            restartStops() { restarted 600; }
            restartBetween() { restarted 400; }
            restartStarts() { restarted 200; }
            stillStops() {
              unitsFailed "a stop of the user manager that has not ended"
              asMe closed
              wasUp && number=3 && job user@ stop $((over - 500))
              stands "Error: Failed to open dbus connection"
            }
            # The manager was up before the activation began.
            loginInTheSilence() {
              unitsFailed "a login after the line before the activation"
              asMe closed
              comes $((since + 1100)) && job user@ start $((since + 1500)) "done"
              stands "Error: Failed to open dbus connection"
            }
            # A lost line may have named a failed service.
            linesLost() {
              unitsFailed "journald left messages out while a user logged out"
              asMe closed
              wasUp && leaves $((over - 500))
              jq -nc --arg at $((begun + 500)) '{__MONOTONIC_TIMESTAMP: $at, MESSAGE_ID: "a596d6fe7bfa4994828e72309e95d61e", MESSAGE: "Suppressed 12 messages from comin.service"}' >"$r/lost"
              jq -c --slurpfile lost "$r/lost" '., if .MESSAGE | contains("reloading user units") then $lost[] else empty end' "$r/journal" >"$r/with-lost"
              mv "$r/with-lost" "$r/journal"
              stands "Suppressed 12 messages from comin.service; Error: Failed to open dbus connection"
            }
            lingerUnknown() {
              unitsFailed "nobody can tell who lingers"
              asMe closed
              wasUp && leaves $((over - 500))
              rmdir "$r/linger" && touch "$r/linger"
              stands "Error: Failed to open dbus connection"
            }
            # A manager that runs without a login serves services of the host.
            userLingers() {
              unitsFailed "the manager of a lingering user ends"
              asMe closed "$midway"
              wasUp && leaves $((over - 500))
              touch "$r/linger/$me"
              stands "Error: Failed to open dbus connection"
            }
            # userUnitFails <line>: a fault of the release beside the logout.
            userUnitFails() {
              unitsFailed "beside a logout: $1"
              asMe closed "$1"
              wasUp && leaves $((over - 500))
              judge
              fails "$1"
            }
            userUnitJobFails() { userUnitFails "Failed to start user unit web.service"; }
            userUnitMissing() { userUnitFails "Failed to start user unit web.service: Unit web.service not found."; }
            userUnitMalformed() { userUnitFails "Error: Failed to parse systemd unit file /etc/systemd/user/web.service"; }
            userUnitsInARing() { userUnitFails "Failed to restart user unit web.service: Transaction order is cyclic. See system logs for details."; }
            # besideLogout <line>...: what else the switch said beside a logout.
            besideLogout() {
              unitsFailed "beside a logout: $1"
              after=("$@")
              asMe closed "$midway"
              after=()
              wasUp && leaves $((over - 500))
            }
            serviceBesideLogout() {
              besideLogout "Failed to start late.service"
              unit late.service failed exit-code $((since + 1))
              printf 'late.service loaded failed failed Late\n' >"$r/failed"
              judge
              fails "exit status 4 (comin's log names the step); not working again: late.service; failed unit late.service"
            }
            scriptBesideLogout() {
              besideLogout "Failed to run activate script"
              stands "Failed to run activate script"
            }
            anotherBesideLogout() {
              besideLogout "warning: user activation for ada failed"
              stands "warning: user activation for ada failed"
            }
            # A target named alone is no less a failure beside it.
            targetBesideLogout() {
              besideLogout "Failed to start net.target"
              unit net.target active success $((since + 1000))
              judge
              fails "the switch names no failed unit but net.target"
            }

            # loginFails <case> <unit> <Result> <last start> <when it stopped being active>:
            # the switch and systemctl name a login's unit as failed.
            loginFails() {
              unitsFailed "$1"
              switched "warning: the following units failed: $2"
              unit "$2" failed "$3" "$4" loaded "$5"
              printf '%s loaded failed failed Login\n' "$2" >"$r/failed"
              judge
            }
            sessionKilled() { loginFails "a session killed at its end" session-5.scope timeout 0 5000 && passes; }
            managerKilled() { loginFails "a user manager killed at its end" "user@$uid.service" timeout 1 5000 && passes; }
            sessionOutOfMemory() { loginFails "a session out of memory" session-5.scope oom-kill 0 5000 && fails "failed unit session-5.scope"; }
            managerNeverUp() { loginFails "a user manager that does not start" "user@$uid.service" timeout 5000 1 && fails "failed unit user@$uid.service"; }
            lingeringManagerKilled() {
              unitsFailed "the manager of a lingering user is killed"
              switched "warning: the following units failed: user@$uid.service"
              unit "user@$uid.service" failed timeout 1 loaded 5000
              printf 'user@%s.service loaded failed failed Login\n' "$uid" >"$r/failed"
              touch "$r/linger/$me"
              judge
              fails "failed unit user@$uid.service"
            }
            noUnitNamed() {
              unitsFailed "no unit named"
              switched "restarting sysinit-reactivation.target"
              judge
              fails "the switch names no failed unit"
            }
            noJournal() {
              unitsFailed "no journal of the switch"
              judge
              fails "the journal does not show what the switch printed"
            }
            # The activation script's own status, beside a unit that works.
            activationStatus() {
              unitsFailed "the activation script's status"
              comin_error="command $r/sys/new/bin/switch-to-configuration test fails with exit status 2"
              switched "Failed to start post.service"
              unit post.service active success $((since + 1000))
              judge
              fails "fails with exit status 2"
            }
            # A unit failed before the arm fails again in every switch.
            failedAgain() {
              unitsFailed "failed before the arm and again in the switch"
              switched "warning: the following units failed: old.service"
              unit old.service failed exit-code $((since + 1))
              printf 'old.service loaded failed failed Old\n' >"$r/failed"
              echo '{"id":"${watchId}","units":["old.service"]}' >"$r/failed-at-arm.json"
              judge
              passes
              grep -q 'work again: none; left out, since they had failed before: old.service$' "$r/health.log" || fail "$case" "wrong units: $(cat "$r/health.log")"
            }

            # Without a verdict from comin, or with another than done, the
            # deployment is not known to have succeeded.
            cominGivesNoStatus() {
              setup "comin gives no status" nixos
              comin_status=
              judge
              fails "comin gave no status for the deployment"
            }

            cominGivesAnotherStatus() {
              setup "comin gives another status" nixos
              comin_status=running
              judge
              fails "comin gives the deployment the status running, not done"
            }

            wrongClosure() {
              setup "wrong closure" nixos
              echo "$r/sys/other" >"$r/out-path"
              judge
              fails "not the deployed $r/sys/other"
            }

            unreachableCache() {
              setup "unreachable cache" nixos
              rm "$r/cache/nix-cache-info"
              judge
              fails "the cache"
            }

            # The cache answers only after the first probes; the settle
            # period's retries find it.
            cacheBackWithinTheSettle() {
              setup "cache back within the settle" nixos
              rm "$r/cache/nix-cache-info"
              late=$r/cache/nix-cache-info
              jq '.settle = 3' "$r/health.json" >"$r/h" && mv "$r/h" "$r/health.json"
              judge
              passes
            }

            cacheRefusesTheDefaultAgent() {
              setup "a cache that refuses urllib's User-Agent" nixos
              ${lib.getExe pkgs.python3} ${refusingCache} "$r/port" 2>/dev/null &
              cache=$!
              for _ in $(seq 50); do [ -s "$r/port" ] && break; sleep 0.1; done
              jq --arg url "http://127.0.0.1:$(cat "$r/port")/nix-cache-info" '.probes.cache = $url' "$r/health.json" >"$r/h" && mv "$r/h" "$r/health.json"
              judge
              kill "$cache"
              passes
            }

            unreachableForge() {
              setup "unreachable forge" nixos
              rm -r "$r/forge.git"
              judge
              fails "no successful response from the forge ($r/forge.git)"
            }

            privateForge() {
              setup "a forge that refuses an anonymous read" nixos
              jq --argjson forge ${lib.escapeShellArg (builtins.toJSON (movedSource.convergence.healthConfigOf "pyrite" "nixos").probes.forge)} '.probes.forge = $forge' "$r/health.json" >"$r/h" && mv "$r/h" "$r/health.json"
              judge
              passes
            }

            collectorDown() {
              setup "collector down" nixos
              touch "$r/collector-down"
              judge
              fails "the collector opentelemetry-collector is not running"
            }

            recordNamesAnotherClosure() {
              setup "record names another closure" nixos
              jq -n -c --arg c "$r/sys/other" '{host: "pyrite", kind: "activation", closure: $c, ts: "2026-12-01T00:01:00.000Z"}' \
                >>"$r/var/log/deploy-record.jsonl"
              judge
              fails "the newest activation line in the deploy record names another closure"
            }

            # A deploy's hold appended while comin deploys names the closure
            # the deployer will activate next; it is not an activation.
            holdForAnotherClosureAfterTheActivation() {
              setup "hold for another closure after the activation" nixos
              jq -n -c --arg c "$r/sys/other" '{host: "pyrite", kind: "hold", hold: "h1", by: "op", commit: "eeee", closure: $c, until: "2026-12-02T00:01:00.000Z", ts: "2026-12-01T00:01:00.000Z"}' \
                >>"$r/var/log/deploy-record.jsonl"
              judge
              passes
            }

            # A comin holding its lock never answers the status read, which
            # ends after the fixture's cominTimeout of 1 s.
            cominStatusNeverAnswers() {
              setup "comin status never answers" nixos
              touch "$r/comin-hangs"
              judge
              fails "comin status did not answer within 1 s"
              [ "$took" -le 3 ] || fail "$case" "the health check took $took s"
            }

            # A unit already failed when the gate armed the watcher is not
            # the generation's; a unit failing since is.
            failedBeforeTheArm() {
              setup "failed before the arm" nixos
              printf 'old.service loaded failed failed Old\n' >"$r/failed"
              echo '{"id":"${watchId}","units":["old.service"]}' >"$r/failed-at-arm.json"
              judge
              passes
            }

            failedSinceTheArm() {
              setup "failed since the arm" nixos
              printf 'old.service loaded failed failed Old\nnew.service loaded failed failed New\n' >"$r/failed"
              echo '{"id":"${watchId}","units":["old.service"]}' >"$r/failed-at-arm.json"
              judge
              fails "failed unit new.service"
              jq -e 'select(.kind == "rejected") | .reason | contains("old.service") | not' "$r/var/log/deploy-record.jsonl" >/dev/null \
                || fail "$case" "the reason names the unit failed before the arm"
            }

            darwinPass() {
              setup "darwin pass" darwin
              judge
              passes
            }

            # Without a snapshot of the arm every stopped failed job counts.
            darwinFailedJobNoSnapshot() {
              setup "darwin failed job, no snapshot" darwin
              printf 'PID\tStatus\tLabel\n412\t0\torg.nixos.otelcol\n-\t78\torg.nixos.broken\n' >"$r/launchctl-list"
              judge
              fails "launchd job org.nixos.broken last exited with status 78"
            }

            # A job stopped with the status it had when the gate armed the
            # watcher failed before the generation; a job failing since, or
            # stopped with another status, failed under it.
            darwinFailedBeforeTheArm() {
              setup "darwin failed before the arm" darwin
              printf 'PID\tStatus\tLabel\n412\t0\torg.nixos.otelcol\n-\t78\torg.nixos.broken\n' >"$r/launchctl-list"
              echo '{"id":"${watchId}","jobs":{"org.nixos.broken":"78"}}' >"$r/failed-at-arm.json"
              judge
              passes
            }

            darwinFailedSinceTheArm() {
              setup "darwin failed since the arm" darwin
              printf 'PID\tStatus\tLabel\n412\t0\torg.nixos.otelcol\n-\t78\torg.nixos.broken\n-\t1\torg.nixos.new\n' >"$r/launchctl-list"
              echo '{"id":"${watchId}","jobs":{"org.nixos.broken":"78"}}' >"$r/failed-at-arm.json"
              judge
              fails "launchd job org.nixos.new last exited with status 1"
              jq -e 'select(.kind == "rejected") | .reason | contains("org.nixos.broken") | not' "$r/var/log/deploy-record.jsonl" >/dev/null \
                || fail "$case" "the reason names the job failed before the arm"
            }

            darwinExitStatusChangedSinceTheArm() {
              setup "darwin exit status changed since the arm" darwin
              printf 'PID\tStatus\tLabel\n412\t0\torg.nixos.otelcol\n-\t1\torg.nixos.broken\n' >"$r/launchctl-list"
              echo '{"id":"${watchId}","jobs":{"org.nixos.broken":"78"}}' >"$r/failed-at-arm.json"
              judge
              fails "launchd job org.nixos.broken last exited with status 1"
            }

            # A kept-alive job relaunched after a failure runs with its last
            # exit status still non-zero.
            darwinRunningJobFailedBefore() {
              setup "darwin running job, failed before" darwin
              printf 'PID\tStatus\tLabel\n412\t0\torg.nixos.otelcol\n530\t-9\torg.nixos.nix-daemon\n' >"$r/launchctl-list"
              judge
              passes
            }

            # unactivated <case> <inhibitor of old> <of new> <system at the arm>:
            # comin records the release as done and activated nothing of it.
            unactivated() {
              setup "$1" nixos
              stays=1
              echo "{\"dbus-implementation\":\"$2\",\"dropped\":\"x\"}" >"$r/sys/old/switch-inhibitors"
              echo "{\"dbus-implementation\":\"$3\",\"added\":\"y\"}" >"$r/sys/new/switch-inhibitors"
              echo "{\"id\":\"${watchId}\",\"units\":[],\"running\":\"$r/sys/$4\"}" >"$r/failed-at-arm.json"
              jq -n -c --arg c "$r/sys/old" '{host: "pyrite", kind: "activation", closure: $c, ts: "2026-12-01T00:00:00.000Z"}' \
                >"$r/var/log/deploy-record.jsonl"
              judge
              [ "$status" = 1 ] && [ ! -e "$r/rollbacks" ] && [ "$(count converged)$(count rejected)" = 01 ] \
                || fail "$case" "exited $status: $(cat "$r/health.log"); $(cat "$r/var/log/deploy-record.jsonl")"
              reason=$(jq -r 'select(.kind == "rejected").reason' "$r/var/log/deploy-record.jsonl")
            }
            needsRestart() {
              unactivated "a release only a restart takes" dbus broker old
              want="run as root on pyrite: \`nix-env -p $r/nix/var/nix/profiles/system --set $r/sys/new && $r/sys/new/bin/switch-to-configuration boot\`, then restart pyrite"
              [[ $reason == "comin activated nothing, because the release changes dbus-implementation, which "*"$want" ]] \
                || fail "$case" "wrong reason: $reason"
            }
            sameInhibitors() {
              unactivated "not activated, the inhibitors unchanged" dbus dbus old
              [[ $reason == "the running system is $r/sys/old, not the deployed $r/sys/new; "* ]] || fail "$case" "wrong reason: $reason"
            }
            ranElsewhere() {
              unactivated "another system runs than at the arm" dbus broker first
              [[ $reason == "the running system is $r/sys/old, not the deployed $r/sys/new; "* ]] || fail "$case" "wrong reason: $reason"
            }

            # apart <command>...: a case on its own, at most 8 at once
            # beside the forge,
            # since each spends its time waiting for the watcher's polls.
            # collect prints what they said and fails the check for a failed one.
            mkdir "$TMPDIR/apart"
            started=0
            apart() {
              while [ "$(jobs -rp | wc -l)" -ge 9 ]; do wait -n || true; done
              started=$((started + 1))
              (
                failed=0
                "$@"
                [ "$failed" = 0 ]
              ) >"$TMPDIR/apart/$started.log" 2>&1 || touch "$TMPDIR/apart/$started.failed" &
            }
            collect() {
              kill "$forge"
              wait
              cat "$TMPDIR/apart/"*.log
              [ -z "$(find "$TMPDIR/apart" -name '*.failed')" ] || failed=1
            }

            for run in passing passingAtOnce windowEnded failedUnit cominRecordsTheDeploymentAsFailed \
              darwinCominRecordsTheDeploymentAsFailed cominGivesNoStatus cominGivesAnotherStatus wrongClosure \
              unreachableCache cacheBackWithinTheSettle cacheRefusesTheDefaultAgent unreachableForge privateForge collectorDown \
              recordNamesAnotherClosure holdForAnotherClosureAfterTheActivation cominStatusNeverAnswers failedBeforeTheArm \
              failedSinceTheArm darwinPass darwinFailedJobNoSnapshot darwinFailedBeforeTheArm \
              darwinFailedSinceTheArm darwinExitStatusChangedSinceTheArm darwinRunningJobFailedBefore \
              failedAndRecovered restartsForever neverStarted stillTheOldRun failsAfterStarting goneButRunning unknownWarning unknownError \
              brokenAfterTheStatus messagesSuppressed stopFailed targetAlone activationScriptFailed reloadFailed userActivationFailed \
              loginBefore loginMeanwhile logoutBefore logoutMeanwhile loginAgain userStays logoutAfter managerCrashed noJobs userLingers \
              restartStops restartBetween restartStarts stillStops loginInTheSilence linesLost lingerUnknown userUnitsInARing \
              logoutInReload busLostAtAJob busLostAtHome busLostEarly busLostAtTheUnits directoryLost managerLost \
              lostWithoutStop lostInACrash lostInACrashThenLogin lostWithoutAWord lostBeforeTheExit lostAndNotEnded lostInARestart lostAsALingerer \
              userUnitJobFails userUnitMissing userUnitMalformed serviceBesideLogout scriptBesideLogout anotherBesideLogout targetBesideLogout \
              sessionKilled managerKilled sessionOutOfMemory managerNeverUp lingeringManagerKilled \
              noUnitNamed noJournal activationStatus failedAgain needsRestart sameInhibitors ranElsewhere; do
              apart "$run"
            done
            apart startUpFails fails "ended with status 1: no space left on /boot"
            apart startUpFails hangs "did not end in time and was stopped"
            apart mutantFails startUpFirst ${mutants.startUpFirst} "the start-up system was set" windowEnded
            apart mutantFails refusalIgnored ${mutants.refusalIgnored} "the start-up system was set" windowEnded
            apart mutantFails lineBeforeStartUp ${mutants.lineBeforeStartUp} "the start-up step ran as: profile line boot" passing
            apart mutantFails lineAfterFailure ${mutants.lineAfterFailure} "a line was appended" startUpFails fails "no space"
            apart mutantFails unbounded ${mutants.unbounded} "the health check took" startUpFails hangs "did not end"
            apart mutantFails unitsNeverRecover ${mutants.unitsNeverRecover} "comin records the deployment as failed" failedAndRecovered
            apart mutantFails statusAlone ${mutants.statusAlone} "the watcher did not return the host" activationScriptFailed
            apart mutantFails brokenUnread ${mutants.brokenUnread} "the watcher did not return the host" reloadFailed
            apart mutantFails olderSwitch ${mutants.olderSwitch} "the switch said: Failed to run activate script" failedAndRecovered
            apart mutantFails neverRan ${mutants.neverRan} "the watcher did not return the host" neverStarted
            apart mutantFails oldRunCounts ${mutants.oldRunCounts} "the watcher did not return the host" stillTheOldRun
            apart mutantFails targetsHaveVersions ${mutants.targetsHaveVersions} "not working again: net.target" failedAndRecovered
            apart mutantFails unknownIgnored ${mutants.unknownIgnored} "the watcher did not return the host" unknownWarning
            apart mutantFails listsJudged ${mutants.listsJudged} "the switch said: restarting the following units" failedAndRecovered
            apart mutantFails statusJudged ${mutants.statusJudged} "the switch said:      Active: failed" failedAndRecovered
            apart mutantFails statusHidesAll ${mutants.statusHidesAll} "the watcher did not return the host" brokenAfterTheStatus
            apart mutantFails suppressedUnread ${mutants.suppressedUnread} "the watcher did not return the host" messagesSuppressed
            apart mutantFails targetsSuffice ${mutants.targetsSuffice} "the watcher did not return the host" targetAlone
            apart mutantFails loopCounts ${mutants.loopCounts} "the watcher did not return the host" failsAfterStarting
            apart mutantFails stopsWaited ${mutants.stopsWaited} "the watcher did not return the host" stopFailed
            apart mutantFails goneCounts ${mutants.goneCounts} "the watcher did not return the host" goneButRunning
            apart mutantFails noWait ${mutants.noWait} "not working again: slow.service" failedAndRecovered
            apart mutantFails anyExit ${mutants.anyExit} "the watcher did not return the host" activationStatus
            apart mutantFails failedBeforeCounts ${mutants.failedBeforeCounts} "not working again: old.service" failedAgain
            for run in loginBefore loginMeanwhile logoutBefore logoutMeanwhile loginAgain; do
              apart mutantFails "absentUnread-$run" ${mutants.absentUnread} "the switch said: Error: Failed to" "$run"
            done
            apart mutantFails presentAbsent ${mutants.presentAbsent} "the watcher did not return the host" userStays
            apart mutantFails lingerUnread ${mutants.lingerUnread} "the watcher did not return the host" userLingers
            apart mutantFails userUnitsUnread ${mutants.userUnitsUnread} "the watcher did not return the host" userUnitJobFails
            passed="the watcher did not return the host"
            apart mutantFails lostUnread ${mutants.lostUnread} "$passed" linesLost
            apart mutantFails logindAsked ${mutants.logindAsked} "$passed" userLingers
            apart mutantFails logindAsked-manager ${mutants.logindAsked} "$passed" lingeringManagerKilled
            apart mutantFails doubtIsNo ${mutants.doubtIsNo} "$passed" lingerUnknown
            apart mutantFails cyclicExplained ${mutants.cyclicExplained} "$passed" userUnitsInARing
            apart mutantFails lineBefore ${mutants.lineBefore} "$passed" loginInTheSilence
            apart mutantFails restartIsLogin ${mutants.restartIsLogin} "$passed" restartStarts
            apart mutantFails restartIsLogout ${mutants.restartIsLogout} "$passed" restartBetween
            apart mutantFails endUnread ${mutants.endUnread} "$passed" stillStops
            apart mutantFails exitUnread ${mutants.exitUnread} "the switch said: Failed to start user unit basic.target" logoutInReload
            apart mutantFails exitSuffices ${mutants.exitSuffices} "$passed" lostAndNotEnded
            apart mutantFails anyFollowing ${mutants.anyFollowing} "$passed" lostInARestart
            apart mutantFails laterExit ${mutants.laterExit} "$passed" lostBeforeTheExit
            apart mutantFails lingerUnread-reload ${mutants.lingerUnread} "$passed" lostAsALingerer
            apart mutantFails lostDirectoryUnread ${mutants.lostDirectoryUnread} "the switch said: Error: Failed to remove" directoryLost
            apart mutantFails lostBusUnread ${mutants.lostBusUnread} "the switch said: Error: Failed to process dbus messages" busLostAtAJob
            apart mutantFails laterLogout ${mutants.laterLogout} "the watcher did not return the host" logoutAfter
            apart mutantFails crashIsLogout ${mutants.crashIsLogout} "the watcher did not return the host" managerCrashed
            apart mutantFails killedUnread-session ${mutants.killedUnread} "failed unit session-5.scope" sessionKilled
            apart mutantFails killedUnread-manager ${mutants.killedUnread} "failed unit user@" managerKilled
            apart mutantFails anyLoginFailure ${mutants.anyLoginFailure} "the watcher did not return the host" sessionOutOfMemory
            apart mutantFails neverUp ${mutants.neverUp} "the watcher did not return the host" managerNeverUp
            apart mutantFails withoutCredential ${mutants.withoutCredential} "no successful response from the forge (${movedSource.source.address})" privateForge
            apart mutantFails defaultAgent ${mutants.defaultAgent} "the cache" cacheRefusesTheDefaultAgent
            withoutNixEnv() { unit=$TMPDIR/unit-without-nix-env passing; }
            apart mutantFails unitWithoutNixEnv ${self'.packages.fleet-converge-health} "nix-env could not run" withoutNixEnv
            apart mutantFails inhibitorsUnread ${mutants.inhibitorsUnread} "wrong reason: the running system is" needsRestart
            apart mutantFails everyUnchanged ${mutants.everyUnchanged} "wrong reason: comin activated nothing" sameInhibitors
            apart mutantFails fromAnySystem ${mutants.fromAnySystem} "wrong reason: comin activated nothing" ranElsewhere
            collect

            [ "$failed" = 0 ]
            touch $out
          '';
    };
}
