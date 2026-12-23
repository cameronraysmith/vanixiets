# checks.x86_64-linux.fleet-converge-health: comin's post-deployment command
# beside the real rollback watcher armed as fleet-converge-gate arms it, with
# stand-ins for comin, systemctl and launchctl and file: URLs for the probes.
# A pass confirms the watcher and appends one convergence line; a wrong
# closure, a deployment comin does not record as done, a record naming
# another, a unit failed since the arm, an org.nixos.* job stopped with
# another status than at the arm, a probe silent through the settle, the
# collector down or a comin status that never answers make the watcher return
# the host with one rejected line naming the cause.
# It also builds ./_fleet-converge-signers.nix, the restart of comin for a
# changed allowed-signers list.
{ config, lib, ... }:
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
              self'.packages.fleet-deploy-watch
              self'.packages.deploy-record-append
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
            esac
            EOF
            cat >"$TMPDIR/bin/launchctl" <<'EOF'
            #!${pkgs.runtimeShell}
            r=$FLEET_DEPLOY_WATCH_ROOT
            if [ "$1" = list ]; then cat "$r/launchctl-list"; else echo "$*" >>"$r/launchctl"; fi
            EOF
            chmod +x "$TMPDIR/bin/"*
            export PATH=$TMPDIR/bin:$PATH

            # setup <case> <class>: a host running `old` whose watcher saw the
            # switch to `new`, healthy unless the case changes it.
            setup() {
              case=$1 class=$2
              r=$TMPDIR/$RANDOM
              export FLEET_DEPLOY_WATCH_ROOT=$r FLEET_DEPLOY_WATCH_UID=0
              if [ "$class" = darwin ]; then export FLEET_DEPLOY_WATCH_OS=Darwin; else export FLEET_DEPLOY_WATCH_OS=Linux; fi
              mkdir -p "$r/run/fleet-deploy" "$r/var/run/fleet-deploy" "$r/var/log" "$r/etc/fleet-deploy-watch" \
                "$r/sys/old/bin" "$r/sys/new" "$r/nix/var/nix/profiles/system-profiles" "$r/forge/info" "$r/cache"
              for s in "$r/sys/old/activate" "$r/sys/old/bin/switch-to-configuration"; do
                printf '#!${pkgs.runtimeShell}\necho rolled-back >>"%s/rollbacks"\nln -sfn "%s/sys/old" "%s/run/current-system"\n' "$r" "$r" "$r" >"$s"
                chmod +x "$s"
              done
              echo system >"$r/etc/fleet-deploy-watch/domain"
              echo org.vanixiets.fleet-deploy-watch >"$r/etc/fleet-deploy-watch/label"
              ln -s "$r/sys/old" "$r/run/current-system"
              ln -s "$r/sys/new" "$r/nix/var/nix/profiles/system-profiles/comin-7-link"
              ln -s comin-7-link "$r/nix/var/nix/profiles/system-profiles/comin"
              echo "$r/sys/new" >"$r/out-path"
              touch "$r/forge/info/refs" "$r/cache/nix-cache-info"
              printf 'PID\tStatus\tLabel\n412\t0\torg.nixos.otelcol\n-\t0\torg.nixos.activate-system\n' >"$r/launchctl-list"
              jq -n -c --arg c "$r/sys/new" '{host: "pyrite", kind: "activation", closure: $c, ts: "2026-12-01T00:00:00.000Z"}' \
                >"$r/var/log/deploy-record.jsonl"
              jq -n --arg r "$r" --arg class "$class" '{
                host: "pyrite", class: $class, record: ($r + "/var/log/deploy-record.jsonl"),
                currentSystem: ($r + "/run/current-system"), profile: ($r + "/nix/var/nix/profiles/system-profiles/comin"),
                settle: 0, probeTimeout: 2, probeInterval: 1, cominTimeout: 1, failedAtArm: ($r + "/failed-at-arm.json"),
                probes: {forge: ("file://" + $r + "/forge/info/refs"), cache: ("file://" + $r + "/cache/nix-cache-info")},
                collector: (if $class == "nixos" then "opentelemetry-collector" else "org.nixos.otelcol" end)
              }' >"$r/health.json"
              export FLEET_CONVERGE_HEALTH_CONFIG=$r/health.json
              late= comin_status=done comin_error=
            }

            # judge: arm the watcher, switch, run the health check, timed in
            # $took, and wait up to 7 s for the watcher to end.
            judge() {
              if [ "$class" = darwin ]; then
                printf '%s 7200 300\n%s\n' ${watchId} '{"host":"pyrite","rejected":"dddd","commit":"mmmm"}' >"$r/var/run/fleet-deploy/request"
                fleet-deploy-watch --run >"$r/watch.log" 2>&1 &
              else
                fleet-deploy-watch ${watchId} 7200 300 '{"host":"pyrite","rejected":"dddd","commit":"mmmm"}' >"$r/watch.log" 2>&1 &
              fi
              pid=$!
              sleep 1
              ln -sfn "$r/sys/new" "$r/run/current-system"
              sleep 6
              if [ -n "$late" ]; then (sleep 1 && touch "$late") & fi
              start=$SECONDS
              [ -z "$comin_status" ] || export COMIN_STATUS=$comin_status COMIN_ERROR_MSG=$comin_error
              COMIN_GENERATION=${uuid} COMIN_GIT_SHA=dddd COMIN_GIT_MSG="$(printf 'deploy: main mmmm\n\nMain: mmmm')" \
                fleet-converge-health >"$r/health.log" 2>&1 && status=0 || status=$?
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
              jq -e --arg c "$r/sys/new" 'select(.kind == "converged") | .host == "pyrite" and .converged == "dddd" and .commit == "mmmm" and .closure == $c and .generation == "7"' \
                "$r/var/log/deploy-record.jsonl" >/dev/null || fail "$case" "no convergence line: $(cat "$r/var/log/deploy-record.jsonl")"
              [ "$(count converged)" = 1 ] || fail "$case" "$(count converged) convergence lines, not 1"
            }

            # fails <reason>: rejected for a reason containing <reason>.
            fails() {
              [ "$status" = 1 ] || fail "$case" "exited $status: $(cat "$r/health.log")"
              [ -e "$r/rollbacks" ] || fail "$case" "the watcher did not return the host: $(tr '\n' ';' <"$r/watch.log")"
              [ "$(count converged)" = 0 ] || fail "$case" "a convergence line was appended"
              [ "$(count rejected)" = 1 ] || fail "$case" "$(count rejected) rejected lines, not 1"
              jq -e --arg want "$1" 'select(.kind == "rejected") | .rejected == "dddd" and .commit == "mmmm" and (.reason | contains($want))' \
                "$r/var/log/deploy-record.jsonl" >/dev/null || fail "$case" "no rejected line naming $1: $(cat "$r/var/log/deploy-record.jsonl")"
            }

            setup pass nixos
            judge
            passes

            # comin's profile still names a generation whose system is not
            # the deployed one (the watcher returned the host from it before):
            # healthy, but the convergence line carries no generation.
            setup "profile names another generation" nixos
            mkdir -p "$r/sys/other"
            ln -s "$r/sys/other" "$r/nix/var/nix/profiles/system-profiles/comin-8-link"
            ln -sfn comin-8-link "$r/nix/var/nix/profiles/system-profiles/comin"
            judge
            [ "$status" = 0 ] || fail "$case" "failed: $(cat "$r/health.log")"
            jq -e 'select(.kind == "converged") | has("generation") | not' "$r/var/log/deploy-record.jsonl" >/dev/null \
              || fail "$case" "the convergence line names a generation: $(cat "$r/var/log/deploy-record.jsonl")"

            setup "failed unit" nixos
            printf 'broken.service loaded failed failed Broken\n' >"$r/failed"
            judge
            fails "failed unit broken.service"

            # An activation script that fails, as a secrets install does,
            # leaves the new system running and no unit failed.
            setup "comin records the deployment as failed" nixos
            comin_status=failed comin_error="command $r/sys/new/bin/switch-to-configuration switch fails with exit status 2"
            judge
            fails "comin records the deployment as failed: command $r/sys/new/bin/switch-to-configuration switch fails with exit status 2"

            setup "darwin, comin records the deployment as failed" darwin
            comin_status=failed comin_error="system activation command $r/sys/new/activate fails with exit status 1"
            judge
            fails "comin records the deployment as failed: system activation command"

            # Without a verdict from comin, or with another than done, the
            # deployment is not known to have succeeded.
            setup "comin gives no status" nixos
            comin_status=
            judge
            fails "comin gave no status for the deployment"

            setup "comin gives another status" nixos
            comin_status=running
            judge
            fails "comin gives the deployment the status running, not done"

            setup "wrong closure" nixos
            echo "$r/sys/other" >"$r/out-path"
            judge
            fails "not the deployed $r/sys/other"

            setup "unreachable cache" nixos
            rm "$r/cache/nix-cache-info"
            judge
            fails "the cache"

            # The cache answers only after the first probes; the settle
            # period's retries find it.
            setup "cache back within the settle" nixos
            rm "$r/cache/nix-cache-info"
            late=$r/cache/nix-cache-info
            jq '.settle = 3' "$r/health.json" >"$r/h" && mv "$r/h" "$r/health.json"
            judge
            passes

            setup "unreachable forge" nixos
            rm "$r/forge/info/refs"
            judge
            fails "the forge"

            setup "collector down" nixos
            touch "$r/collector-down"
            judge
            fails "the collector opentelemetry-collector is not running"

            setup "record names another closure" nixos
            jq -n -c --arg c "$r/sys/other" '{host: "pyrite", kind: "activation", closure: $c, ts: "2026-12-01T00:01:00.000Z"}' \
              >>"$r/var/log/deploy-record.jsonl"
            judge
            fails "the newest activation line in the deploy record names another closure"

            # A deploy's hold appended while comin deploys names the closure
            # the deployer will activate next; it is not an activation.
            setup "hold for another closure after the activation" nixos
            jq -n -c --arg c "$r/sys/other" '{host: "pyrite", kind: "hold", hold: "h1", by: "op", commit: "eeee", closure: $c, until: "2026-12-02T00:01:00.000Z", ts: "2026-12-01T00:01:00.000Z"}' \
              >>"$r/var/log/deploy-record.jsonl"
            judge
            passes

            # A comin holding its lock never answers the status read, which
            # ends after the fixture's cominTimeout of 1 s.
            setup "comin status never answers" nixos
            touch "$r/comin-hangs"
            judge
            fails "comin status did not answer within 1 s"
            [ "$took" -le 3 ] || fail "$case" "the health check took $took s"

            # A unit already failed when the gate armed the watcher is not
            # the generation's; a unit failing since is.
            setup "failed before the arm" nixos
            printf 'old.service loaded failed failed Old\n' >"$r/failed"
            echo '{"id":"${watchId}","units":["old.service"]}' >"$r/failed-at-arm.json"
            judge
            passes

            setup "failed since the arm" nixos
            printf 'old.service loaded failed failed Old\nnew.service loaded failed failed New\n' >"$r/failed"
            echo '{"id":"${watchId}","units":["old.service"]}' >"$r/failed-at-arm.json"
            judge
            fails "failed unit new.service"
            jq -e 'select(.kind == "rejected") | .reason | contains("old.service") | not' "$r/var/log/deploy-record.jsonl" >/dev/null \
              || fail "$case" "the reason names the unit failed before the arm"

            setup "darwin pass" darwin
            judge
            passes

            # Without a snapshot of the arm every stopped failed job counts.
            setup "darwin failed job, no snapshot" darwin
            printf 'PID\tStatus\tLabel\n412\t0\torg.nixos.otelcol\n-\t78\torg.nixos.broken\n' >"$r/launchctl-list"
            judge
            fails "launchd job org.nixos.broken last exited 78"

            # A job stopped with the status it had when the gate armed the
            # watcher failed before the generation; a job failing since, or
            # stopped with another status, failed under it.
            setup "darwin failed before the arm" darwin
            printf 'PID\tStatus\tLabel\n412\t0\torg.nixos.otelcol\n-\t78\torg.nixos.broken\n' >"$r/launchctl-list"
            echo '{"id":"${watchId}","jobs":{"org.nixos.broken":"78"}}' >"$r/failed-at-arm.json"
            judge
            passes

            setup "darwin failed since the arm" darwin
            printf 'PID\tStatus\tLabel\n412\t0\torg.nixos.otelcol\n-\t78\torg.nixos.broken\n-\t1\torg.nixos.new\n' >"$r/launchctl-list"
            echo '{"id":"${watchId}","jobs":{"org.nixos.broken":"78"}}' >"$r/failed-at-arm.json"
            judge
            fails "launchd job org.nixos.new last exited 1"
            jq -e 'select(.kind == "rejected") | .reason | contains("org.nixos.broken") | not' "$r/var/log/deploy-record.jsonl" >/dev/null \
              || fail "$case" "the reason names the job failed before the arm"

            setup "darwin exit status changed since the arm" darwin
            printf 'PID\tStatus\tLabel\n412\t0\torg.nixos.otelcol\n-\t1\torg.nixos.broken\n' >"$r/launchctl-list"
            echo '{"id":"${watchId}","jobs":{"org.nixos.broken":"78"}}' >"$r/failed-at-arm.json"
            judge
            fails "launchd job org.nixos.broken last exited 1"

            # A kept-alive job relaunched after a failure runs with its last
            # exit status still non-zero.
            setup "darwin running job, failed before" darwin
            printf 'PID\tStatus\tLabel\n412\t0\torg.nixos.otelcol\n530\t-9\torg.nixos.nix-daemon\n' >"$r/launchctl-list"
            judge
            passes

            [ "$failed" = 0 ]
            touch $out
          '';
    };
}
