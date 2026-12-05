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
# - changed, unconfirmed: returns to the recorded system once the window ends,
#   and, armed without a rejected line as the deployer arms it, appends none;
# - unchanged, unconfirmed: ends after activation-wait without rolling back.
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
      launchctl = pkgs.writeShellScriptBin "launchctl" ''echo "$*" >>"$FLEET_DEPLOY_WATCH_ROOT/launchctl"'';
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
      watch = lib.getExe self'.packages.fleet-deploy-watch;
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
      };
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      # Size classes (declare-test-size-classes design D1, D2): the median of
      # nixbot's uncached runs of at least 1 s, read 2026-11-24
      # (logs/tsc-4-durations-runs-20261124-141600.log).
      testSizes.checks = {
        # nixbot: 0 runs, too few to class (design D4)
        fleet-deploy-watch = {
          class = "medium";
          measured = false;
        };
      };
      checks.fleet-deploy-watch =
        pkgs.runCommand "fleet-deploy-watch"
          {
            nativeBuildInputs = [
              self'.packages.fleet-deploy-watch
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
              export FLEET_DEPLOY_WATCH_ROOT=$TMPDIR/root-$RANDOM
              r=$FLEET_DEPLOY_WATCH_ROOT
              mkdir -p "$r/run" "$r/var/run/fleet-deploy" "$r/run/fleet-deploy" "$r/etc/fleet-deploy-watch" \
                "$r/sys/old/bin" "$r/sys/new" "$r/nix/var/nix/profiles" "$r/var/log"
              for s in "$r/sys/old/activate" "$r/sys/old/bin/switch-to-configuration"; do
                printf '#!${pkgs.runtimeShell}\necho rolled-back >>"%s/rollbacks"\nln -sfn "%s/sys/old" "%s/run/current-system"\n' "$r" "$r" "$r" >"$s"
                chmod +x "$s"
              done
              ln -s "$r/sys/old" "$r/run/current-system"
              echo system >"$r/etc/fleet-deploy-watch/domain"
              echo org.vanixiets.fleet-deploy-watch >"$r/etc/fleet-deploy-watch/label"
              if [ "$os" = Darwin ]; then confirm=$r/var/run/fleet-deploy; else confirm=$r/run/fleet-deploy; fi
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

            for os in Linux Darwin; do
              setup "$os"
              start same 7200 300
              touch "$confirm/same.confirmed"
              if ended "same closure, confirmed" 7; then
                rolledBack && fail "same closure, confirmed" "rolled back"
                unloaded || fail "same closure, confirmed" "job not unloaded"
              fi

              setup "$os"
              start changed 7200 300
              ln -sfn "$r/sys/new" "$r/run/current-system"
              sleep 6
              touch "$confirm/changed.confirmed"
              if ended "changed, confirmed" 7; then
                rolledBack && fail "changed, confirmed" "rolled back"
                unloaded || fail "changed, confirmed" "job not unloaded"
              fi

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

              rejectPosted

              setup "$os"
              start idle 5 300
              if ended "unchanged, unconfirmed" 12; then
                rolledBack && fail "unchanged, unconfirmed" "rolled back"
                unloaded || fail "unchanged, unconfirmed" "job not unloaded"
              fi

              setup "$os"
              start local 7200 300 "$line"
              switched
              give 0 --confirm local || fail "local confirm" "refused: $(cat "$r/verdicts")"
              if ended "local confirm" 7; then
                rolledBack && fail "local confirm" "rolled back"
                unloaded || fail "local confirm" "job not unloaded"
                [ "$(rejections)" = 0 ] || fail "local confirm" "appended a rejected line"
              fi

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

              setup "$os"
              start first 7200 300 "$line"
              switched
              give 0 --confirm first || fail "confirm, then reject" "confirmation refused: $(cat "$r/verdicts")"
              give 0 --reject first "late" && fail "confirm, then reject" "the rejection was accepted"
              if ended "confirm, then reject" 7; then
                rolledBack && fail "confirm, then reject" "rolled back"
                [ "$(rejections)" = 0 ] || fail "confirm, then reject" "appended a rejected line"
              fi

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

              setup "$os"
              start legacy 7200 300 "$line"
              switched
              give 0 --reject legacy "failed unit x.service" || fail "deployer confirm after a reject" "reject refused"
              touch "$confirm/legacy.confirmed"
              if ended "deployer confirm after a reject" 7; then
                rolledBack || fail "deployer confirm after a reject" "did not roll back: $(tr '\n' ';' <"$r/log")"
                [ "$(rejections)" = 1 ] || fail "deployer confirm after a reject" "$(rejections) rejected lines, not 1"
              fi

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
            done

            os=Linux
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
            unset POST_STATUS

            # mutantFails <name> <bin> <message>: the post case on that
            # watcher fails with the message.
            mutantFails() {
              if (failed=0; PATH=$2/bin:$PATH; rejectPosted; [ "$failed" = 0 ]) >"$TMPDIR/$1.log" 2>&1; then
                fail "mutant $1" "passed the post case"
              elif grep -qF "$3" "$TMPDIR/$1.log"; then
                echo "mutant $1 rejected: $3"
              else
                fail "mutant $1" "failed otherwise: $(cat "$TMPDIR/$1.log")"
              fi
            }
            mutantFails noPost ${mutants.noPost} "rejection posted: 0 posts, not 1"
            mutantFails postBeforeRollback ${mutants.postBeforeRollback} "rejection posted: posted before the host was back"
            mutantFails defaultPriority ${mutants.defaultPriority} "rejection posted: not posted at high priority"

            [ "$failed" = 0 ]
            touch $out
          '';
    };
}
