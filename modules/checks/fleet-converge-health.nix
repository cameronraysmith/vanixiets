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
# works again within `recover`. It passes too when the switch met the ending
# session of a user who has logged out since. The output's texts are held
# against the source of switch-to-configuration. The mutants startUpFirst,
# lineBeforeStartUp, refusalIgnored, lineAfterFailure, unbounded,
# inhibitorsUnread, everyUnchanged, fromAnySystem, withoutCredential,
# defaultAgent, unitsNeverRecover, statusAlone, brokenUnread, unknownIgnored,
# listsJudged, statusJudged, statusHidesAll, suppressedUnread, olderSwitch,
# neverRan, oldRunCounts, targetsHaveVersions, targetsSuffice, loopCounts,
# stopsWaited, goneCounts, noWait, anyExit, failedBeforeCounts, endedUnread,
# anySession and anyUserError each fail
# their case. So does the program itself in a unit whose PATH lacks nix-env
# (unitWithoutNixEnv).
# It also builds ./_fleet-converge-signers.nix, the restart of comin for what
# it started with.
{
  config,
  lib,
  self,
  inputs,
  withSystem,
  ...
}:
let
  host = import ./_converging-host.nix { inherit self inputs withSystem; };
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
      privateForge = import ./_private-forge.nix { inherit pkgs; };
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
      movedSource = import ./_moved-source.nix {
        inherit config lib withSystem;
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
      stepFailed = "closure, why)}\", file=sys.stderr)\n            return 1\n";
      mutants = {
        startUpFirst =
          mutant "startUpFirst" "fleet_converge_health" confirms
            "    set_start_up(config, closure)\n${confirms}";
        lineBeforeStartUp =
          mutant "lineBeforeStartUp" "fleet_converge_health" "        why = set_start_up(config, closure)\n"
            (
              "        run(\"deploy-record-append\", \"--file\", config[\"record\"], json.dumps(convergence_line(config, deploy, commit, closure)))\n"
              + "        why = set_start_up(config, closure)\n"
            );
        refusalIgnored = mutant "refusalIgnored" "fleet_converge_health" refused (
          lib.removeSuffix "        return 1\n" refused
        );
        lineAfterFailure = mutant "lineAfterFailure" "fleet_converge_health" stepFailed (
          lib.removeSuffix "            return 1\n" stepFailed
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
          mutant "suppressedUnread" "fleet_converge_health" ", \"+\", f\"MESSAGE_ID={SUPPRESSED}\"]"
            "]";
        olderSwitch =
          mutant "olderSwitch" "fleet_converge_health"
            "                    return lines[::-1], int(entry[\"__MONOTONIC_TIMESTAMP\"])\n"
            (
              "                    if lines.count(\"@\") == 1:\n"
              + "                        return [line for line in lines[::-1] if line != \"@\"], int(entry[\"__MONOTONIC_TIMESTAMP\"])\n"
              + "                    lines.append(\"@\")\n"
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
            "if all(unit.endswith(\".target\") for unit in named) and (named or not ended):"
            "if not (named or ended):";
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
        endedUnread =
          mutant "endedUnread" "fleet_converge_health"
            "    lines, ended = without_ended_users(lines, since)\n"
            "    ended = []\n";
        anySession =
          mutant "anySession" "fleet_converge_health" "        if not (gone or anew):\n"
            "        if False:\n";
        anyUserError =
          mutant "anyUserError" "fleet_converge_health" "    stopping, failed, other = read_switch(lines)\n"
            "    stopping, failed, other = read_switch([line for line in lines if not line.startswith((\"Error:\", \"warning: user\"))])\n";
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
            signersRestart = import ./_fleet-converge-signers.nix {
              inherit pkgs lib;
              inherit (self'.packages.fleet-converge-health) signers;
            };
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
            # A user's activation opens the bus before it reads or changes a
            # unit, and prints this text when it cannot.
            sed -n '/^fn do_user_switch/,/^}/p' "$switch" >"$TMPDIR/user-switch.rs"
            [ "$(grep -nE 'systemd1_proxy|new_session\(\)\.context\("Failed to open dbus connection"\)' "$TMPDIR/user-switch.rs" | head -n 1 | grep -c new_session)" = 1 ] \
              || fail switch "a user's activation no longer opens the bus first, or says it in other words; read it against USER_ENDING"
            grep -qF '"reloading user units for {name}..."' "$TMPDIR/switch.rs" || fail switch "the switch names a user in other words; read it against USER_ENDING"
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
            cat >"$TMPDIR/bin/journalctl" <<'EOF'
            #!${pkgs.runtimeShell}
            case " $* " in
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
              export FLEET_DEPLOY_WATCH_ROOT=$r FLEET_DEPLOY_WATCH_UID=0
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
              # comin sets a Mac's system profile before it activates.
              if [ "$class" = darwin ]; then
                ln -s "$r/sys/new" "$r/nix/var/nix/profiles/system-9-link"
                ln -sfn system-9-link "$r/nix/var/nix/profiles/system"
              fi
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
              # On NixOS after the confirmation and before the line; a Mac's
              # start-up system is comin's to set.
              if [ "$class" = nixos ]; then want="profile boot"; else want=; fi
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
                and any(.args[]; . == "Title: pyrite does not start from main mmmm")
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
            # unit <name> <ActiveState> <Result> <when it last started> [LoadState]
            unit() {
              printf 'LoadState=%s\nActiveState=%s\nResult=%s\nActiveEnterTimestampMonotonic=%s\nExecMainStartTimestampMonotonic=%s\n' "''${5:-loaded}" "$2" "$3" "$4" "$4" >"$r/units/$1.new"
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
              grep -q 'failed in the switch and work again: a.x2db.socket, net.target, post.service, slow.service; their stop failed and they stopped or started anew since: anew.service, gone.service$' "$r/health.log" || fail "$case" "wrong units: $(cat "$r/health.log")"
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
              fails "their stop failed and they still run as before the switch: old.service"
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
            # The switch met the user manager of op as it ended: its bus was
            # closed and its directory still there.
            ending=("reloading user units for op..." "Error: Failed to open dbus connection" "" "Caused by:"
              "    Failed to connect to socket /run/user/998/bus: Connection refused" "warning: user activation for op failed")
            sessionEnded() {
              unitsFailed "the session of a user was ending"
              switched "''${ending[@]}" "restarting sysinit-reactivation.target"
              unit user@998.service inactive success 0
              judge
              passes
              grep -q 'work again: none; the session of these users was ending in the switch and has ended: op$' "$r/health.log" || fail "$case" "wrong users: $(cat "$r/health.log")"
            }
            # The user logged in again after the switch began.
            sessionAnew() {
              unitsFailed "the user logged in again"
              switched "''${ending[@]}"
              unit user@998.service active success $((since + 1000))
              judge
              passes
            }
            # sessionLeft <case> <ActiveState> <line>...: the same text of a
            # user whose manager runs since before the switch or has not
            # ended, or another text of one that has.
            sessionLeft() {
              unitsFailed "$1"
              switched "''${@:3}" "Failed to start post.service"
              unit post.service inactive success $((since + 60000))
              unit user@998.service "$2" success 1
              judge
              fails "exit status 4 (comin's log names the step); the switch said: "
            }
            sessionLives() { sessionLeft "the user is still logged in" active "''${ending[@]}"; }
            sessionStillEnds() { sessionLeft "the user manager has not ended" deactivating "''${ending[@]}"; }
            sessionEndedAnotherError() {
              sessionLeft "another error of a user who logged out" inactive "''${ending[0]}" \
                "Error: Failed to subscribe to systemd dbus messages" "''${ending[5]}"
            }
            sessionEndedOfAnother() {
              sessionLeft "another user's activation failed too" inactive "''${ending[@]}" "warning: user activation for ada failed"
            }
            # The activation script failed beside it.
            sessionEndedAndMore() { sessionLeft "a session ended and the script failed" inactive "Failed to run activate script" "''${ending[@]}"; }
            # A target named alone is no less a failure beside it.
            sessionEndedAndTarget() {
              unitsFailed "a session ended and a target failed"
              switched "''${ending[@]}" "Failed to start net.target"
              unit user@998.service inactive success 0
              unit net.target active success $((since + 1000))
              judge
              fails "the switch names no failed unit but net.target"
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
              fails "the forge ($r/forge.git) does not answer"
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
              fails "launchd job org.nixos.broken last exited 78"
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
              fails "launchd job org.nixos.new last exited 1"
              jq -e 'select(.kind == "rejected") | .reason | contains("org.nixos.broken") | not' "$r/var/log/deploy-record.jsonl" >/dev/null \
                || fail "$case" "the reason names the job failed before the arm"
            }

            darwinExitStatusChangedSinceTheArm() {
              setup "darwin exit status changed since the arm" darwin
              printf 'PID\tStatus\tLabel\n412\t0\torg.nixos.otelcol\n-\t1\torg.nixos.broken\n' >"$r/launchctl-list"
              echo '{"id":"${watchId}","jobs":{"org.nixos.broken":"78"}}' >"$r/failed-at-arm.json"
              judge
              fails "launchd job org.nixos.broken last exited 1"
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
              want="run \`nix-env -p $r/nix/var/nix/profiles/system --set $r/sys/new && $r/sys/new/bin/switch-to-configuration boot\`, then restart it"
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
              sessionEnded sessionAnew sessionLives sessionStillEnds sessionEndedAnotherError sessionEndedOfAnother sessionEndedAndMore sessionEndedAndTarget \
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
            apart mutantFails endedUnread ${mutants.endedUnread} "the switch said: Error: Failed to open dbus connection" sessionEnded
            apart mutantFails anySession ${mutants.anySession} "the watcher did not return the host" sessionLives
            apart mutantFails anyUserError ${mutants.anyUserError} "the watcher did not return the host" sessionEndedAnotherError
            apart mutantFails withoutCredential ${mutants.withoutCredential} "the forge (${movedSource.source.address}) does not answer" privateForge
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
