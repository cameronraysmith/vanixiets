# checks.x86_64-linux.fleet-deploy-watch: the rollback watcher
# (pkgs/by-name/fleet-deploy-watch) run as built against a fixture root
# (FLEET_DEPLOY_WATCH_ROOT), once as on NixOS and once as the darwin job
# (`--run`, FLEET_DEPLOY_WATCH_OS=Darwin, a recording launchctl). Polling is
# every 5 s, so "promptly" means within 7 s.
#
# - same closure, confirmed (F90): the system never changes and the deployer
#   confirms; the watcher ends promptly without rolling back, and on darwin
#   unloads its job;
# - changed, confirmed: ends promptly without rolling back;
# - changed, unconfirmed: returns to the previous system once the window ends,
#   and, armed without a rejected line as the deployer arms it, appends none;
# - unchanged, unconfirmed: ends after activation-wait without rolling back.
#
# The two systems it returns to, what the host ran and what it started from:
# - armed with both and started after the activation, it returns the host;
# - armed on a host that runs one system and starts from another, it returns
#   each, and runs no start-up step, since the start-up system did not move;
# - given neither, as an older deployer arms it, it reads both at its start,
#   and puts back a start-up system that deployer moved before it activated;
# - given one alone it refuses to start, and `--arm` to arm;
# - without a system profile at the arming it returns the running system.
# The mutants selfReads, runningBecomesStartUp, returnsBySwitch,
# leavesStartUp and acceptsOne each fail their case.
#
# Armed with a rejected line as fleet-converge-gate arms it: a root
# `--confirm` ends it without returning; a `--reject` returns at once with
# one rejected line; the second verdict, the deployer's confirmation after a
# reject, another id's, a non-root one and any after the window's or a stop's
# closing verdict are refused; the window's end or a reject at it gives one
# rejected line.
#
# With /etc/fleet-converge/post.json, as an enrolled host has it: a rejected
# line is posted once, at high priority, to its topic with its token file,
# naming the host and the commit, after the host is back; a post that fails
# is tried three times and the watcher still ends; a watcher armed without a
# rejected line posts nothing. The mutants noPost, postBeforeRollback and
# defaultPriority each fail a named post case.
#
# The watcher on a real host is observed by vmTests.x86_64-linux.fleet-deployer
# (NixOS) and task 5.4 of delegate-fleet-deploys (darwin).
{ lib, ... }:
{
  perSystem =
    {
      pkgs,
      self',
      system,
      ...
    }:
    let
      # `print` answers as for a job that is not loaded.
      launchctl = pkgs.writeShellScriptBin "launchctl" ''
        [ "$1" != print ] || exit 113
        echo "$*" >>"$FLEET_DEPLOY_WATCH_ROOT/launchctl"
      '';
      # `nix-env -p <profile> --set <system>` over the fixture's systems, which
      # are no store paths.
      nixEnv = pkgs.writeShellScriptBin "nix-env" ''
        [ "$1 $3" = "-p --set" ] && [ -d "$4" ] || exit 1
        n=$(($(ls -d "$2"-*-link | wc -l) + 1))
        ln -s "$4" "$2-$n-link"
        ln -sfn "$(basename "$2")-$n-link" "$2"
        echo "$4" >>"$FLEET_DEPLOY_WATCH_ROOT/profile-sets"
      '';
      # Records each post as JSON in the fixture root: message, topic, token
      # file, the curl arguments less their `-H`s, and whether the host was
      # back yet.
      recorder = pkgs.writeShellScript "ntfy-send-recorder" ''
        r=$FLEET_DEPLOY_WATCH_ROOT
        if [ -e "$r/rollbacks" ]; then back=yes; else back=no; fi
        headers=()
        for a in "''${@:3}"; do [ "$a" = -H ] || headers+=("$a"); done
        ${lib.getExe pkgs.jq} -nc --arg message "$1" --arg topic "$2" --arg token "''${NTFY_TOKEN_FILE:-}" \
          --arg back "$back" '{message: $message, topic: $topic, token: $token, back: $back, args: $ARGS.positional}' \
          --args "''${headers[@]}" >>"$r/posts"
        exit "''${POST_STATUS:-0}"
      '';
      watcher = self'.packages.fleet-deploy-watch.override { nix = nixEnv; };
      watch = lib.getExe watcher;
      mutant =
        name: from: to:
        pkgs.runCommand "fleet-deploy-watch-${name}" { } ''
          mkdir -p "$out/bin"
          cp ${watch} "$out/bin/fleet-deploy-watch"
          chmod +w "$out/bin/fleet-deploy-watch"
          substituteInPlace "$out/bin/fleet-deploy-watch" --replace-fail ${lib.escapeShellArg from} ${lib.escapeShellArg to}
        '';
      mutants = {
        noPost = mutant "noPost" "    back\n    announce\n" "    back\n";
        postBeforeRollback =
          mutant "postBeforeRollback" "    back\n    announce\n"
            "    announce\n    back\n";
        defaultPriority = mutant "defaultPriority" ''-H "Priority: high"'' ''-H "Priority: default"'';
        selfReads = mutant "selfReads" ''if [ -z "$running" ]; then'' "if true; then";
        runningBecomesStartUp =
          mutant "runningBecomesStartUp" "before=$running\n"
            "before=$running\nstartup=$running\n";
        returnsBySwitch =
          mutant "returnsBySwitch" ''"$before/bin/switch-to-configuration" test''
            ''"$before/bin/switch-to-configuration" switch'';
        leavesStartUp = mutant "leavesStartUp" ''if [ "$(starts)" = "$startup" ]; then'' "if true; then";
        acceptsOne = mutant "acceptsOne" "bothOrNeither() {\n" "bothOrNeither() {\n  return 0\n";
      };
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        fleet-deploy-watch = {
          class = "medium";
          measured = false;
        };
      };
      checks.fleet-deploy-watch =
        pkgs.runCommand "fleet-deploy-watch"
          {
            nativeBuildInputs = [
              watcher
              launchctl
              pkgs.jq
            ];
          }
          ''
            failed=0
            fail() { echo "fleet-deploy-watch: $os $1: $2"; failed=1; }

            # setup <os>: a fresh fixture root running the system `old`.
            setup() {
              os=$1
              FLEET_DEPLOY_WATCH_ROOT=$(mktemp -d "$TMPDIR/root-XXXXXX")
              export FLEET_DEPLOY_WATCH_ROOT
              r=$FLEET_DEPLOY_WATCH_ROOT
              mkdir -p "$r/run" "$r/var/run/fleet-deploy" "$r/run/fleet-deploy" "$r/etc/fleet-deploy-watch" \
                "$r/sys/old/bin" "$r/sys/first/bin" "$r/sys/new" "$r/nix/var/nix/profiles" "$r/var/log"
              for s in old first; do
                printf '#!${pkgs.runtimeShell}\nr=%s s=%s\n' "$r" "$s" | tee "$r/sys/$s/activate" >"$r/sys/$s/bin/switch-to-configuration"
                cat >>"$r/sys/$s/activate" <<'EOF'
            echo rolled-back >>"$r/rollbacks"
            ln -sfn "$r/sys/$s" "$r/run/current-system"
            EOF
                cat >>"$r/sys/$s/bin/switch-to-configuration" <<'EOF'
            case "$1" in boot | switch) echo "$r/sys/$s" >"$r/boot-entry" ;; esac
            case "$1" in test | switch)
              echo rolled-back >>"$r/rollbacks"
              ln -sfn "$r/sys/$s" "$r/run/current-system"
              ;;
            esac
            EOF
                chmod +x "$r/sys/$s/activate" "$r/sys/$s/bin/switch-to-configuration"
              done
              ln -s "$r/sys/old" "$r/run/current-system"
              startsFrom old
              echo system >"$r/etc/fleet-deploy-watch/domain"
              echo org.vanixiets.fleet-deploy-watch >"$r/etc/fleet-deploy-watch/label"
              if [ "$os" = Darwin ]; then confirm=$r/var/run/fleet-deploy; else confirm=$r/run/fleet-deploy; fi
            }

            # startsFrom <system>: the host's system profile and boot entry.
            startsFrom() {
              ln -sfn "$r/sys/$1" "$r/nix/var/nix/profiles/system-1-link"
              ln -sfn system-1-link "$r/nix/var/nix/profiles/system"
              echo "$r/sys/$1" >"$r/boot-entry"
            }
            # hostIs <case> <running> <start-up>: what the host runs, and what
            # its profile and, on NixOS, its boot entry name.
            hostIs() {
              [ "$(readlink -f "$r/run/current-system")" = "$r/sys/$2" ] \
                || fail "$1" "the host runs $(readlink -f "$r/run/current-system"), not $2: $(tr '\n' ';' <"$r/log")"
              [ "$(readlink -f "$r/nix/var/nix/profiles/system")" = "$r/sys/$3" ] \
                || fail "$1" "the profile names $(readlink -f "$r/nix/var/nix/profiles/system"), not $3: $(tr '\n' ';' <"$r/log")"
              [ "$os" = Darwin ] || [ "$(cat "$r/boot-entry")" = "$r/sys/$3" ] \
                || fail "$1" "the boot entry names $(cat "$r/boot-entry"), not $3: $(tr '\n' ';' <"$r/log")"
            }

            # arm <running> <start-up> <id> <activation-wait> <confirm-window>:
            # a watcher given the two systems, on darwin through `--arm`, which
            # cannot give files to root here and only says so.
            arm() {
              export FLEET_DEPLOY_WATCH_RUNNING=$1 FLEET_DEPLOY_WATCH_STARTUP=$2
              shift 2
              if [ "$os" = Darwin ]; then
                FLEET_DEPLOY_WATCH_OS=Darwin FLEET_DEPLOY_WATCH_UID=0 fleet-deploy-watch --arm "$@" "$line" >"$r/arm.log" 2>&1
                unset FLEET_DEPLOY_WATCH_RUNNING FLEET_DEPLOY_WATCH_STARTUP
                FLEET_DEPLOY_WATCH_OS=Darwin fleet-deploy-watch --run >"$r/log" 2>&1 &
              else
                FLEET_DEPLOY_WATCH_OS=Linux fleet-deploy-watch "$@" "$line" >"$r/log" 2>&1 &
              fi
              pid=$!
              unset FLEET_DEPLOY_WATCH_RUNNING FLEET_DEPLOY_WATCH_STARTUP
              sleep 1
            }

            armedLate() {
              setup "$os"
              ln -sfn "$r/sys/new" "$r/run/current-system"
              arm "$r/sys/old" "$r/sys/old" late 5 5
              ended "armed late" 20 && hostIs "armed late" old old
            }
            armedApart() {
              setup "$os"
              startsFrom first
              arm "$r/sys/old" "$r/sys/first" apart 7200 300
              switched
              give 0 --reject apart "failed unit x.service" || fail "armed apart" "refused: $(cat "$r/verdicts")"
              if ended "armed apart" 7; then
                hostIs "armed apart" old first
                [ ! -e "$r/profile-sets" ] || fail "armed apart" "the profile was set though it had not moved"
              fi
            }
            # An older deployer passes no system and moves the start-up system
            # before it activates.
            olderDeployer() {
              setup "$os"
              startsFrom first
              start older 7200 5
              startsFrom new
              ln -sfn "$r/sys/new" "$r/run/current-system"
              ended "older deployer" 20 && hostIs "older deployer" old first
            }
            givenOne() {
              for name in FLEET_DEPLOY_WATCH_RUNNING FLEET_DEPLOY_WATCH_STARTUP; do
                setup "$os"
                if [ "$os" = Darwin ]; then how=--arm; else how=; fi
                status=0
                env "$name=$r/sys/old" FLEET_DEPLOY_WATCH_OS="$os" FLEET_DEPLOY_WATCH_UID=0 \
                  timeout 3 fleet-deploy-watch $how one 7200 300 >"$r/log" 2>&1 || status=$?
                [ "$status" = 2 ] && grep -qF "given $name without" "$r/log" \
                  || fail "given one" "$name alone: exit $status, $(tr '\n' ';' <"$r/log")"
                [ ! -e "$confirm/watching" ] && [ ! -e "$confirm/request" ] || fail "given one" "$name alone left a watcher or a request"
              done
            }
            noProfile() {
              setup "$os"
              rm "$r/nix/var/nix/profiles/"*
              arm "$r/sys/old" "$r/nix/var/nix/profiles/system" bare 7200 5
              startsFrom new
              ln -sfn "$r/sys/new" "$r/run/current-system"
              ended "no profile" 20 && hostIs "no profile" old new
            }

            # start <id> <activation-wait> <confirm-window> [<rejected-line>]
            start() {
              if [ "$os" = Darwin ]; then
                if [ "$#" = 4 ]; then
                  printf '%s %s %s\n%s\n' "$1" "$2" "$3" "$4" >"$r/var/run/fleet-deploy/request"
                else
                  echo "$2 $3" | sed "s/^/$1 /" >"$r/var/run/fleet-deploy/request"
                fi
                FLEET_DEPLOY_WATCH_OS=Darwin fleet-deploy-watch --run >"$r/log" 2>&1 &
              else
                FLEET_DEPLOY_WATCH_OS=Linux fleet-deploy-watch "$@" >"$r/log" 2>&1 &
              fi
              pid=$!
              sleep 1
            }

            # give <uid> <args>: a verdict from the host, as <uid>.
            give() {
              uid=$1
              shift
              FLEET_DEPLOY_WATCH_OS=$os FLEET_DEPLOY_WATCH_UID=$uid fleet-deploy-watch "$@" >>"$r/verdicts" 2>&1
            }

            line='{"host":"pyrite","rejected":"dddd","commit":"mmmm"}'
            rejections() { cat "$r/var/log/deploy-record.jsonl" 2>/dev/null | grep -c '"kind":"rejected"' || true; }
            switched() { ln -sfn "$r/sys/new" "$r/run/current-system"; sleep 6; }

            # ended <case> <seconds>: the watcher exits within <seconds>.
            ended() {
              for _ in $(seq "$2"); do
                kill -0 "$pid" 2>/dev/null || { wait "$pid"; return 0; }
                sleep 1
              done
              fail "$1" "still running after $2 s: $(tr '\n' ';' <"$r/log")"
              kill "$pid"
              return 1
            }

            rolledBack() { [ -e "$r/rollbacks" ]; }
            unloaded() { [ "$os" != Darwin ] || grep -qx 'bootout system/org.vanixiets.fleet-deploy-watch' "$r/launchctl" 2>/dev/null; }

            # posting: post.json naming the recorder, as an enrolled host has it.
            posting() {
              mkdir -p "$r/etc/fleet-converge"
              printf '{"command":"%s","tokenFile":"/fixture/token","topic":"fleet-converge"}\n' ${recorder} \
                >"$r/etc/fleet-converge/post.json"
            }
            posts() { if [ -e "$r/posts" ]; then jq -s length "$r/posts"; else echo 0; fi; }

            # rejectPosted: a local rejection, posted once at high priority
            # after the host is back.
            rejectPosted() {
              setup "$os"
              posting
              start posted 7200 300 "$line"
              switched
              give 0 --reject posted "failed unit x.service" || fail "rejection posted" "refused: $(cat "$r/verdicts")"
              if ended "rejection posted" 7; then
                [ "$(posts)" = 1 ] || fail "rejection posted" "$(posts) posts, not 1"
                jq -e '.back == "yes"' "$r/posts" >/dev/null || fail "rejection posted" "posted before the host was back"
                jq -e 'any(.args[]; . == "Priority: high")' "$r/posts" >/dev/null || fail "rejection posted" "not posted at high priority"
                jq -e '.topic == "fleet-converge" and .token == "/fixture/token" and any(.args[]; . == "Title: pyrite rejected main mmmm")
                  and (.message | contains("pyrite") and contains("main mmmm") and contains("failed unit x.service"))' "$r/posts" >/dev/null \
                  || fail "rejection posted" "wrong post: $(cat "$r/posts" 2>/dev/null)"
              fi
            }

            sameClosureConfirmed() {
              setup "$os"
              start same 7200 300
              touch "$confirm/same.confirmed"
              if ended "same closure, confirmed" 7; then
                rolledBack && fail "same closure, confirmed" "rolled back"
                unloaded || fail "same closure, confirmed" "job not unloaded"
              fi
            }

            changedConfirmed() {
              setup "$os"
              start changed 7200 300
              ln -sfn "$r/sys/new" "$r/run/current-system"
              sleep 6
              touch "$confirm/changed.confirmed"
              if ended "changed, confirmed" 7; then
                rolledBack && fail "changed, confirmed" "rolled back"
                unloaded || fail "changed, confirmed" "job not unloaded"
              fi
            }

            changedUnconfirmed() {
              setup "$os"
              posting
              start unconfirmed 7200 5
              ln -sfn "$r/sys/new" "$r/run/current-system"
              if ended "changed, unconfirmed" 20; then
                rolledBack || fail "changed, unconfirmed" "did not roll back: $(tr '\n' ';' <"$r/log")"
                [ "$(readlink "$r/run/current-system")" = "$r/sys/old" ] || fail "changed, unconfirmed" "not back on the recorded system"
                [ -e "$r/var/log/deploy-record.jsonl" ] && fail "changed, unconfirmed" "appended to the record without a rejected line"
                [ "$(posts)" = 0 ] || fail "changed, unconfirmed" "posted without a rejected line"
              fi
            }

            unchangedUnconfirmed() {
              setup "$os"
              start idle 5 300
              if ended "unchanged, unconfirmed" 12; then
                rolledBack && fail "unchanged, unconfirmed" "rolled back"
                unloaded || fail "unchanged, unconfirmed" "job not unloaded"
              fi
            }

            localConfirm() {
              setup "$os"
              start local 7200 300 "$line"
              switched
              give 0 --confirm local || fail "local confirm" "refused: $(cat "$r/verdicts")"
              if ended "local confirm" 7; then
                rolledBack && fail "local confirm" "rolled back"
                unloaded || fail "local confirm" "job not unloaded"
                [ "$(rejections)" = 0 ] || fail "local confirm" "appended a rejected line"
              fi
            }

            localReject() {
              setup "$os"
              start rejected 7200 300 "$line"
              switched
              give 0 --reject rejected "failed unit x.service" || fail "local reject" "refused: $(cat "$r/verdicts")"
              give 0 --confirm rejected && fail "local reject" "a confirmation after the rejection was accepted"
              if ended "local reject" 7; then
                rolledBack || fail "local reject" "did not roll back: $(tr '\n' ';' <"$r/log")"
                [ "$(rejections)" = 1 ] || fail "local reject" "$(rejections) rejected lines, not 1"
                jq -e 'select(.kind == "rejected") | .reason == "failed unit x.service" and .rejected == "dddd" and .commit == "mmmm" and .host == "pyrite"' \
                  "$r/var/log/deploy-record.jsonl" >/dev/null || fail "local reject" "wrong rejected line: $(cat "$r/var/log/deploy-record.jsonl")"
              fi
            }

            confirmThenReject() {
              setup "$os"
              start first 7200 300 "$line"
              switched
              give 0 --confirm first || fail "confirm, then reject" "confirmation refused: $(cat "$r/verdicts")"
              give 0 --reject first "late" && fail "confirm, then reject" "the rejection was accepted"
              if ended "confirm, then reject" 7; then
                rolledBack && fail "confirm, then reject" "rolled back"
                [ "$(rejections)" = 0 ] || fail "confirm, then reject" "appended a rejected line"
              fi
            }

            unknownId() {
              setup "$os"
              start watched 7200 300 "$line"
              switched
              give 0 --reject stale "stale" && fail "unknown id" "a rejection of another id was accepted"
              give 0 --confirm stale && fail "unknown id" "a confirmation of another id was accepted"
              give 1000 --reject watched "not root" && fail "not root" "a rejection from another user was accepted"
              sleep 6
              kill -0 "$pid" 2>/dev/null || fail "unknown id" "the watcher ended: $(tr '\n' ';' <"$r/log")"
              rolledBack && fail "unknown id" "rolled back"
              give 0 --confirm watched || fail "unknown id" "the watched id's confirmation was refused: $(cat "$r/verdicts")"
              ended "unknown id" 7 || true
            }

            unconfirmedWithARejectedLine() {
              setup "$os"
              posting
              start window 7200 5 "$line"
              ln -sfn "$r/sys/new" "$r/run/current-system"
              if ended "unconfirmed with a rejected line" 20; then
                rolledBack || fail "unconfirmed with a rejected line" "did not roll back"
                [ "$(rejections)" = 1 ] || fail "unconfirmed with a rejected line" "$(rejections) rejected lines, not 1"
                [ "$(posts)" = 1 ] || fail "unconfirmed with a rejected line" "$(posts) posts, not 1"
              fi
              [ "$(head -n 1 "$confirm/window.verdict")" = unconfirmed ] || fail "unconfirmed with a rejected line" "the window claimed no verdict"
              echo window >"$confirm/watching"
              give 0 --confirm window && fail "unconfirmed with a rejected line" "a late confirmation was accepted"
            }

            rejectAtTheWindowsEnd() {
              setup "$os"
              start edge 7200 5 "$line"
              ln -sfn "$r/sys/new" "$r/run/current-system"
              # The window ends at the watcher's poll about 10 s after start.
              sleep 9
              if give 0 --reject edge "edge reason"; then won=1; else won=0; fi
              if ended "reject at the window's end" 12; then
                rolledBack || fail "reject at the window's end" "did not roll back"
                [ "$(rejections)" = 1 ] || fail "reject at the window's end" "$(rejections) rejected lines, not 1"
                if grep -q 'edge reason' "$r/var/log/deploy-record.jsonl"; then said=1; else said=0; fi
                [ "$said" = "$won" ] || fail "reject at the window's end" "reject accepted: $won, its reason recorded: $said"
              fi
            }

            deployerConfirmAfterAReject() {
              setup "$os"
              start legacy 7200 300 "$line"
              switched
              give 0 --reject legacy "failed unit x.service" || fail "deployer confirm after a reject" "reject refused"
              touch "$confirm/legacy.confirmed"
              if ended "deployer confirm after a reject" 7; then
                rolledBack || fail "deployer confirm after a reject" "did not roll back: $(tr '\n' ';' <"$r/log")"
                [ "$(rejections)" = 1 ] || fail "deployer confirm after a reject" "$(rejections) rejected lines, not 1"
              fi
            }

            stopped() {
              setup "$os"
              start stopped 7200 300 "$line"
              switched
              if [ "$os" = Darwin ]; then
                FLEET_DEPLOY_WATCH_OS=Darwin fleet-deploy-watch --disarm
                [ "$(head -n 1 "$confirm/stopped.verdict")" = ended ] || fail "stopped" "--disarm closed no verdict"
              fi
              kill -TERM "$pid"
              if ended "stopped" 7; then
                rolledBack && fail "stopped" "rolled back"
                [ "$(head -n 1 "$confirm/stopped.verdict")" = ended ] || fail "stopped" "no closing verdict"
              fi
              echo stopped >"$confirm/watching"
              give 0 --confirm stopped && fail "stopped" "a later confirmation was accepted"
              give 0 --reject stopped "late" && fail "stopped" "a later rejection was accepted"
            }

            postFailing() {
              setup "$os"
              posting
              export POST_STATUS=1
              start unposted 7200 300 "$line"
              switched
              give 0 --reject unposted "x" || fail "post failing" "refused"
              if ended "post failing" 20; then
                rolledBack || fail "post failing" "did not roll back"
                [ "$(posts)" = 3 ] || fail "post failing" "$(posts) attempts, not 3"
                grep -q 'could not post the rejection' "$r/log" || fail "post failing" "no line saying so"
              fi
            }

            # Rejected before the host changed: the post does not say it returned.
            rejectedUnchanged() {
              setup "$os"
              posting
              start unchanged 7200 300 "$line"
              give 0 --reject unchanged "comin activated nothing" || fail "rejected unchanged" "refused: $(cat "$r/verdicts")"
              if ended "rejected unchanged" 7; then
                rolledBack && fail "rejected unchanged" "rolled back"
                [ "$(posts)" = 1 ] && jq -e '.message | startswith("pyrite kept its system and will not take main mmmm")' "$r/posts" >/dev/null \
                  || fail "rejected unchanged" "wrong post: $(cat "$r/posts" 2>/dev/null)"
              fi
            }

            # mutantFails <name> <bin> <message> [<case>]: that case, the post
            # one by default, fails on that watcher with the message.
            mutantFails() {
              if (failed=0; PATH=$2/bin:$PATH; "''${4:-rejectPosted}"; [ "$failed" = 0 ]) >"$TMPDIR/$1.log" 2>&1; then
                fail "mutant $1" "passed its case"
              elif grep -qF "$3" "$TMPDIR/$1.log"; then
                echo "mutant $1 rejected: $3"
              else
                fail "mutant $1" "failed otherwise: $(cat "$TMPDIR/$1.log")"
              fi
            }
            # apart <command>...: a case on its own, at most 12 at once,
            # since each spends its time waiting for the watcher's polls.
            # collect prints what they said and fails the check for a failed one.
            mkdir "$TMPDIR/apart"
            started=0
            apart() {
              while [ "$(jobs -rp | wc -l)" -ge 12 ]; do wait -n || true; done
              started=$((started + 1))
              (
                failed=0
                "$@"
                [ "$failed" = 0 ]
              ) >"$TMPDIR/apart/$started.log" 2>&1 || touch "$TMPDIR/apart/$started.failed" &
            }
            collect() {
              wait
              cat "$TMPDIR/apart/"*.log
              [ -z "$(find "$TMPDIR/apart" -name '*.failed')" ] || failed=1
            }

            for os in Linux Darwin; do
              for run in rejectedUnchanged sameClosureConfirmed changedConfirmed changedUnconfirmed rejectPosted unchangedUnconfirmed localConfirm \
                localReject confirmThenReject unknownId unconfirmedWithARejectedLine rejectAtTheWindowsEnd deployerConfirmAfterAReject \
                stopped armedLate armedApart olderDeployer givenOne noProfile; do
                apart "$run"
              done
            done
            os=Linux
            apart postFailing
            apart mutantFails noPost ${mutants.noPost} "rejection posted: 0 posts, not 1"
            apart mutantFails postBeforeRollback ${mutants.postBeforeRollback} "rejection posted: posted before the host was back"
            apart mutantFails defaultPriority ${mutants.defaultPriority} "rejection posted: not posted at high priority"
            apart mutantFails selfReads ${mutants.selfReads} "armed late: the host runs" armedLate
            apart mutantFails runningBecomesStartUp ${mutants.runningBecomesStartUp} "armed apart: the profile names" armedApart
            apart mutantFails returnsBySwitch ${mutants.returnsBySwitch} "armed apart: the boot entry names" armedApart
            apart mutantFails leavesStartUp ${mutants.leavesStartUp} "older deployer: the profile names" olderDeployer
            apart mutantFails acceptsOne ${mutants.acceptsOne} "given one: FLEET_DEPLOY_WATCH_RUNNING alone" givenOne
            collect

            [ "$failed" = 0 ]
            touch $out
          '';
    };
}
