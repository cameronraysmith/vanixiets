# checks.x86_64-linux.fleet-converge-gate: the gate's decision
# (pkgs/by-name/fleet-converge-gate), run as built with `--judge` over
# fixtures. The accepting fixture is a server host with no hold, a forward
# commit, no Needs-Push and no rejection; each other case changes one input
# of it and must be refused with that rule's reason, or, for the inputs a
# rule must not refuse (an expired or released hold, a Needs-Push naming
# another host, each known line kind), accepted. A hold is the base of the
# backward rule only once an activation of its closure follows it.
# Then the gate runs whole against stand-ins for comin and systemd, with the
# real deploy-record-append: a hold whose append holds the record's lock when
# the gate starts is read and refused, and a hold appended while the gate
# accepts lands only after comin's acceptance and after comin shows the
# generation taken, or the gate's wait for that times out with a log line.
# A comin status that hangs is cut off: before the acceptance the gate does
# not accept, and while it waits for the start the wait ends with the log line.
# Run as comin's post-build command (COMIN_PHASE=build), the gate reads no
# comin status, hands the generation to its own unit and returns at once;
# that run reads comin until the generation is submitted and judges it, or
# gives up after submitWait without accepting.
# The arm step run as on darwin, against a stand-in launchctl, records only
# the stopped org.nixos.* jobs whose last exit was not 0.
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
      m1 = "1111111111111111111111111111111111111111";
      m2 = "2222222222222222222222222222222222222222";
      m0 = "0000000000000000000000000000000000000000";
      deploy = "dddddddddddddddddddddddddddddddddddddddd";
      c1 = "/nix/store/11111111111111111111111111111111-nixos-system-cinnabar";
      c2 = "/nix/store/22222222222222222222222222222222-nixos-system-cinnabar";
      now = "2026-11-30T12:00:00.000Z";
      mainTime = "2026-11-30T09:00:00.000Z";

      message = extra: ''
        deploy: main ${m2}

        Main: ${m2}
        ${extra}'';
      activation = closure: ts: {
        host = "cinnabar";
        inherit closure ts;
        previous_closure = c1;
      };
      converged = {
        host = "cinnabar";
        kind = "converged";
        converged = "cccccccccccccccccccccccccccccccccccccccc";
        commit = m1;
        closure = c1;
        generation = "41";
        ts = "2026-11-29T08:00:00.000Z";
      };
      hold = until: commit: {
        host = "cinnabar";
        kind = "hold";
        hold = "r-1";
        by = "cameron";
        session = "s-1";
        inherit commit until;
        ts = "2026-11-30T10:00:00.000Z";
      };
      release = {
        host = "cinnabar";
        kind = "release";
        release = "r-1";
        by = "cameron";
        ts = "2026-11-30T10:30:00.000Z";
      };
      steeringRelease = release // {
        steering = true;
      };
      # A deploy's hold with the closure it resolved.
      deployHold =
        until: commit:
        hold until commit
        // {
          closure = c2;
        };
      baseRecord = [
        (activation c1 "2026-11-29T07:59:00Z")
        converged
      ];

      base = {
        config = {
          host = "cinnabar";
          laptop = false;
          observeOnly = false;
          nixbotMetrics = null;
          idleSeconds = 1800;
        };
        facts = {
          deploying = false;
          headMain = m2;
          descends.${m1} = true;
          inherit mainTime;
        };
        generation = {
          uuid = "6d1f0b3a-0c4e-4f7e-9a51-3b2a1c0d9e8f";
          inherit deploy;
          message = message "";
        };
        inherit now;
      };
      laptop = {
        config = base.config // {
          host = "pyrite";
          laptop = true;
        };
      };
      magnetite = {
        config = base.config // {
          host = "magnetite";
          nixbotMetrics = "http://127.0.0.1:9180/metrics";
        };
      };

      # name -> { fixture overrides; record; accept; code (first refusal); }
      cases = {
        accepting = {
          accept = true;
        };
        hold-active = {
          record = baseRecord ++ [ (hold "2026-11-30T13:00:00.000Z" m1) ];
          code = "hold";
        };
        # clan-update-ask's hold, whose session is the reserved `hand`.
        hand-hold-active = {
          record = baseRecord ++ [
            (
              deployHold "2026-11-30T13:00:00.000Z" m1
              // {
                session = "hand";
              }
            )
          ];
          code = "hold";
        };
        hold-expired = {
          record = baseRecord ++ [ (hold "2026-11-30T11:00:00.000Z" m1) ];
          accept = true;
        };
        hold-released = {
          record = baseRecord ++ [
            (hold "2026-11-30T13:00:00.000Z" m1)
            release
          ];
          accept = true;
        };
        hold-released-by-steering = {
          record = baseRecord ++ [
            (deployHold "2026-11-30T13:00:00.000Z" m1)
            steeringRelease
          ];
          accept = true;
        };
        # A deploy that died holding its host without activating: once the
        # hold expires, its commit m0 is no base, so the head's m2 is accepted.
        hold-never-activated-expired = {
          record = [
            (activation c1 "2026-11-29T07:59:00Z")
            (deployHold "2026-11-30T11:00:00.000Z" m0)
          ];
          accept = true;
        };
        # The same hold followed by an activation of its closure is the base.
        hold-activated-is-base = {
          record = [
            (activation c1 "2026-11-29T07:59:00Z")
            (deployHold "2026-11-30T11:00:00.000Z" m0)
            (activation c2 "2026-11-30T10:01:00.000Z")
          ];
          code = "backward";
        };
        # The hold names m1 and the generation's newer, vetted m2 descends from
        # it: a merge releases nothing.
        hold-during-newer-vetted-commit = {
          record = baseRecord ++ [ (hold "2026-12-01T10:00:00.000Z" m1) ];
          code = "hold";
        };
        backward = {
          set.facts = base.facts // {
            descends.${m1} = false;
          };
          code = "backward";
        };
        unattributed-at-head = {
          record = [ (activation c1 "2026-11-29T07:59:00Z") ];
          accept = true;
        };
        unattributed-behind-head = {
          record = [ (activation c1 "2026-11-29T07:59:00Z") ];
          set.facts = base.facts // {
            headMain = m0;
          };
          code = "backward";
        };
        rejected = {
          record = baseRecord ++ [
            {
              host = "cinnabar";
              kind = "rejected";
              rejected = deploy;
              commit = m2;
              reason = "failed units: nginx.service";
              ts = "2026-11-30T11:00:00.000Z";
            }
          ];
          code = "rejected";
        };
        needs-push-other-host = {
          set.generation = base.generation // {
            message = message "Needs-Push: pyrite";
          };
          accept = true;
        };
        laptop-active = {
          set = laptop // {
            facts = base.facts // {
              idleSeconds = 60;
              onAC = true;
            };
          };
          code = "laptop-active";
        };
        laptop-on-battery = {
          set = laptop // {
            facts = base.facts // {
              idleSeconds = 2000;
              onAC = false;
            };
          };
          code = "laptop-battery";
        };
        laptop-idle-on-ac = {
          set = laptop // {
            facts = base.facts // {
              idleSeconds = 2000;
              onAC = true;
            };
          };
          accept = true;
        };
        nixbot-busy = {
          set = magnetite // {
            facts = base.facts // {
              queueDepth = 2;
            };
          };
          code = "nixbot-busy";
        };
        nixbot-idle = {
          set = magnetite // {
            facts = base.facts // {
              queueDepth = 0;
            };
          };
          accept = true;
        };
        nixbot-unanswered = {
          set = magnetite;
          code = "nixbot-unknown";
        };
        observe-only = {
          set.config = base.config // {
            observeOnly = true;
          };
          code = "observe-only";
        };
        deploying = {
          set.facts = base.facts // {
            deploying = true;
          };
          code = "deploying";
        };
        unknown-line = {
          record = baseRecord ++ [
            {
              host = "cinnabar";
              kind = "paused";
              ts = "2026-11-30T11:00:00.000Z";
            }
          ];
          code = "record";
          reason = "line 3 is of no known kind";
        };
        unknown-key-set = {
          record = baseRecord ++ [
            (
              hold "2026-11-30T11:00:00.000Z" m1
              // {
                extra = "x";
              }
            )
          ];
          code = "record";
        };
        no-main-trailer = {
          set.generation = base.generation // {
            message = "deploy\n";
          };
          code = "trailer";
        };
        every-kind = {
          record = baseRecord ++ [
            (hold "2026-11-30T11:00:00.000Z" m1)
            release
            {
              host = "cinnabar";
              kind = "waiting";
              waiting = "needs-push";
              commit = m1;
              ts = "2026-11-30T10:40:00.000Z";
            }
            {
              host = "cinnabar";
              kind = "rejected";
              rejected = deploy;
              commit = m0;
              reason = "failed units";
              ts = "2026-11-30T10:50:00.000Z";
            }
            (activation c1 "2026-11-30T10:55:00.000Z" // { kind = "activation"; })
            (converged // { ts = "2026-11-30T10:56:00.000Z"; })
          ];
          accept = true;
        };
        darwin-evaluation-logged = {
          set = {
            config = base.config // {
              host = "argentum";
            };
            facts = base.facts // {
              pressureLevel = 4;
              swapouts = 123;
            };
          };
          accept = true;
          log = "argentum generation 6d1f0b3a-0c4e-4f7e-9a51-3b2a1c0d9e8f (dddddddddddd, main 222222222222) evaluated: memory pressure level 4, swap-outs 123";
        };
      };

      fixtureOf =
        name: case:
        pkgs.writeText "fleet-converge-gate-${name}.json" (
          builtins.toJSON (lib.recursiveUpdate base (case.set or { }) // { record = "RECORD"; })
        );
      recordOf =
        name: lines:
        pkgs.writeText "fleet-converge-gate-${name}.jsonl" (
          lib.concatMapStrings (l: builtins.toJSON l + "\n") lines
        );

      run = name: case: ''
        cp ${recordOf name (case.record or baseRecord)} "$TMPDIR/${name}.jsonl"
        chmod u+w "$TMPDIR/${name}.jsonl"
        judge ${name} ${fixtureOf name case} ${if case.accept or false then "true" else "false"} ${
          lib.escapeShellArg (case.code or "")
        } ${lib.escapeShellArg (case.reason or "")} ${lib.escapeShellArg (case.log or "")}
        [ "$(wc -l <"$TMPDIR/${name}.jsonl")" = ${toString (lib.length (case.record or baseRecord))} ] \
          || { echo "${name}: the record gained a line"; failed=1; }
      '';

      needsPush = {
        set.generation = base.generation // {
          message = message "Needs-Push: cinnabar magnetite";
        };
      };
      pushLine = activation c2 "2026-11-30T09:30:00.000Z";

      # The gate run whole: comin's state with generation u-1 pending at m2.
      cominState = pkgs.writeText "fleet-converge-gate-comin-state.json" (
        builtins.toJSON {
          deploy_confirmer.submitted = "u-1";
          store.generations = [
            {
              uuid = "u-1";
              source.git = {
                selected_commit_id = deploy;
                selected_commit_msg = message "";
              };
            }
          ];
          builder.repository_path = "";
          deployer.is_deploying = false;
          fetcher.git_repository_status.remotes = [ { main.commit_msg = message ""; } ];
        }
      );
      activeHold = builtins.toJSON (deployHold "2099-01-01T00:00:00.000Z" m1);
      holdAppend = ''
        (
          deploy-record-append --file "$TMPDIR/live.jsonl" ${
            lib.escapeShellArg (
              builtins.toJSON (removeAttrs (deployHold "2099-01-01T00:00:00.000Z" m1) [ "ts" ])
            )
          }
          echo hold >>"$TMPDIR/events"
        ) </dev/null >/dev/null 2>&1 &
      '';
      # comin status: the second read is the one inside the acceptance; with
      # $TMPDIR/race present it starts a hold's append there, and with
      # $TMPDIR/append-on-accept the acceptance does. After the acceptance,
      # comin shows the generation started once $TMPDIR/starts-after reads
      # (default 0) have not; `never` never does and `hang` never answers.
      # With $TMPDIR/hang-recheck the read inside the acceptance never answers.
      # While $TMPDIR/submit-after counts down from n, or holds `never`, comin
      # shows the generation built but not yet submitted for deployment.
      cominStub = pkgs.writeShellScript "comin" ''
        case "$1" in
          status)
            echo x >>"$TMPDIR/status-reads"
            s=$(cat "$TMPDIR/submit-after" 2>/dev/null || echo 0)
            if [ "$s" = never ] || [ "$s" -gt 0 ]; then
              [ "$s" = never ] || echo $((s - 1)) >"$TMPDIR/submit-after"
              jq '.deploy_confirmer.submitted = ""' ${cominState}
              exit 0
            fi
            if [ -e "$TMPDIR/hang-recheck" ] && [ "$(wc -l <"$TMPDIR/status-reads")" = 2 ]; then
              exec sleep 10
            fi
            if [ -e "$TMPDIR/race" ] && [ "$(wc -l <"$TMPDIR/status-reads")" = 2 ]; then
              ${holdAppend}
            fi
            if grep -qx accept "$TMPDIR/events" 2>/dev/null; then
              n=$(cat "$TMPDIR/starts-after" 2>/dev/null || echo 0)
              if [ "$n" = hang ]; then
                exec sleep 10
              elif [ "$n" = never ]; then
                cat ${cominState}
              elif [ "$n" -gt 0 ]; then
                echo $((n - 1)) >"$TMPDIR/starts-after"
                cat ${cominState}
              else
                echo started >>"$TMPDIR/events"
                jq '.deployer.deployment.generation.uuid = "u-1"' ${cominState}
              fi
            else
              cat ${cominState}
            fi
            ;;
          confirmation)
            echo accept >>"$TMPDIR/events"
            if [ -e "$TMPDIR/append-on-accept" ]; then
              ${holdAppend}
            fi
            ;;
        esac
      '';
      liveConfig = pkgs.writeText "fleet-converge-gate-live.json" (
        builtins.toJSON (
          base.config
          // {
            record = "RECORD";
            log = null;
            activationWait = 60;
            confirmWindow = 30;
            cominCommand = cominStub;
          }
        )
      );
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        fleet-converge-gate = {
          class = "medium";
          measured = false;
        };
      };
      checks.fleet-converge-gate =
        pkgs.runCommand "fleet-converge-gate"
          {
            nativeBuildInputs = [
              self'.packages.fleet-converge-gate
              self'.packages.deploy-record-append
              pkgs.flock
              pkgs.jq
              pkgs.python3
            ];
            source = ../../pkgs/by-name/fleet-converge-gate/fleet_converge_gate.py;
          }
          ''
            failed=0
            # judge NAME FIXTURE ACCEPT CODE REASON LOG
            judge() {
              jq --arg record "$TMPDIR/$1.jsonl" '.record = $record' "$2" >"$TMPDIR/$1.json"
              decision=$(fleet-converge-gate --judge "$TMPDIR/$1.json") || { echo "$1: the gate failed"; failed=1; return; }
              jq -e --argjson accept "$3" --arg code "$4" --arg reason "$5" --arg log "$6" '
                .accept == $accept
                and (if $accept then .refusals == [] else .refusals[0][0] == $code end)
                and ($reason == "" or (.refusals[0][1] | contains($reason)))
                and ($log == "" or any(.log[]; endswith($log)))
              ' <<<"$decision" >/dev/null || { echo "$1: $decision"; failed=1; }
            }
            ${lib.concatStrings (lib.mapAttrsToList run cases)}

            # needs-push: refused twice with one waiting line, then accepted
            # once a push deploy's activation follows the commit.
            record=$TMPDIR/needs-push.jsonl
            cp ${recordOf "needs-push" baseRecord} "$record"
            chmod u+w "$record"
            judge needs-push ${fixtureOf "needs-push" needsPush} false needs-push "" ""
            judge needs-push ${fixtureOf "needs-push" needsPush} false needs-push "" ""
            waiting=$(jq -c 'select(.kind == "waiting")' "$record")
            [ "$waiting" = '{"host":"cinnabar","kind":"waiting","waiting":"needs-push","commit":"${m2}","ts":"${now}"}' ] \
              || { echo "needs-push: waiting lines after two refusals: $waiting"; failed=1; }
            echo ${lib.escapeShellArg (builtins.toJSON pushLine)} >>"$record"
            judge needs-push ${fixtureOf "needs-push" needsPush} true "" "" ""
            [ "$(jq -c 'select(.kind == "waiting")' "$record" | wc -l)" = 1 ] \
              || { echo "needs-push: the accepting run appended a line"; failed=1; }

            # The gate run whole, with systemd's arming slowed to widen the
            # window between the record's read and comin's acceptance.
            mkdir "$TMPDIR/bin"
            printf '#!/bin/sh\necho "$*" >>"$TMPDIR/systemctl-calls"\n[ "$1" = --failed ] && echo "old.service loaded failed failed Old"\nexit 0\n' >"$TMPDIR/bin/systemctl"
            printf '#!/bin/sh\nsleep 1\n' >"$TMPDIR/bin/systemd-run"
            chmod +x "$TMPDIR/bin/systemctl" "$TMPDIR/bin/systemd-run"
            export PATH=$TMPDIR/bin:$PATH
            live() {
              rm -f "$TMPDIR/events" "$TMPDIR/status-reads" "$TMPDIR/race" "$TMPDIR/append-on-accept" "$TMPDIR/starts-after" "$TMPDIR/hang-recheck" "$TMPDIR/submit-after" "$TMPDIR/after-build.json" "$TMPDIR/arm/failed.json"
              echo ${lib.escapeShellArg (builtins.toJSON (activation c1 "2026-11-29T07:59:00Z"))} >"$TMPDIR/live.jsonl"
              jq --arg record "$TMPDIR/live.jsonl" --arg failed "$TMPDIR/arm/failed.json" --arg after "$TMPDIR/after-build.json" \
                '.record = $record | .failedAtArm = $failed | .afterBuild = $after' ${liveConfig} >"$TMPDIR/live.json"
            }

            # A hold whose append holds the lock as the gate starts.
            live
            ( flock -x 9; sleep 1; echo ${lib.escapeShellArg activeHold} >>"$TMPDIR/live.jsonl" ) 9>>"$TMPDIR/live.jsonl.lock" &
            sleep 0.3
            said=$(FLEET_CONVERGE_GATE_CONFIG=$TMPDIR/live.json timeout 60 fleet-converge-gate)
            wait
            if [ -e "$TMPDIR/events" ] || [[ $said != *"refused: hold"* ]]; then
              echo "live, hold appended as the gate starts: $said; events: $(cat "$TMPDIR/events" 2>/dev/null)"
              failed=1
            fi

            # A hold appended while the gate accepts.
            live
            touch "$TMPDIR/race"
            said=$(FLEET_CONVERGE_GATE_CONFIG=$TMPDIR/live.json timeout 60 fleet-converge-gate)
            for _ in $(seq 100); do grep -q hold "$TMPDIR/events" 2>/dev/null && break; sleep 0.1; done
            if [ "$(tr '\n' ' ' <"$TMPDIR/events")" != "accept started hold " ] || [[ $said != *accepted* ]]; then
              echo "live, hold appended while the gate accepts: $said; events: $(tr '\n' ' ' <"$TMPDIR/events")"
              failed=1
            fi
            # The units failed when it armed the watcher, for the health check.
            jq -e '. == {"id": "u1", "units": ["old.service"]}' "$TMPDIR/arm/failed.json" >/dev/null \
              || { echo "live: the arm's failed units: $(cat "$TMPDIR/arm/failed.json" 2>/dev/null)"; failed=1; }

            # The gate keeps the lock until comin shows the accepted
            # generation started, two polls after the acceptance, and then
            # lets a waiting append through.
            live
            touch "$TMPDIR/append-on-accept"
            echo 2 >"$TMPDIR/starts-after"
            said=$(FLEET_CONVERGE_GATE_CONFIG=$TMPDIR/live.json timeout 60 fleet-converge-gate)
            for _ in $(seq 100); do grep -q hold "$TMPDIR/events" 2>/dev/null && break; sleep 0.1; done
            if [ "$(tr '\n' ' ' <"$TMPDIR/events")" != "accept started hold " ] || [ "$(wc -l <"$TMPDIR/status-reads")" != 5 ] \
              || [[ $said == *"did not start"* ]]; then
              echo "live, deployment start seen: $said; events: $(tr '\n' ' ' <"$TMPDIR/events"); status reads: $(wc -l <"$TMPDIR/status-reads")"
              failed=1
            fi

            # comin never shows it started: the gate logs that after
            # deploymentStartWait and only then lets the append through.
            live
            touch "$TMPDIR/append-on-accept"
            echo never >"$TMPDIR/starts-after"
            jq --arg log "$TMPDIR/events" '.deploymentStartWait = 2 | .log = $log' "$TMPDIR/live.json" >"$TMPDIR/live-timeout.json"
            said=$(FLEET_CONVERGE_GATE_CONFIG=$TMPDIR/live-timeout.json timeout 60 fleet-converge-gate)
            for _ in $(seq 100); do grep -qx hold "$TMPDIR/events" 2>/dev/null && break; sleep 0.1; done
            if ! awk '
                $0 == "accept" { a = NR }
                /comin did not start generation u-1 within 2 s of its acceptance/ { l = NR }
                $0 == "hold" { h = NR }
                END { exit !(a && l && h && a < l && l < h) }
              ' "$TMPDIR/events" || [[ $said != *"did not start generation u-1 within 2 s"* ]]; then
              echo "live, deployment start never seen: $said; events: $(tr '\n' ';' <"$TMPDIR/events")"
              failed=1
            fi

            # comin status hangs while the gate waits for the start: the read
            # is cut off, the wait ends with its log line within seconds, and
            # only then does the waiting append go through.
            live
            touch "$TMPDIR/append-on-accept"
            echo hang >"$TMPDIR/starts-after"
            jq --arg log "$TMPDIR/events" '.deploymentStartWait = 2 | .log = $log' "$TMPDIR/live.json" >"$TMPDIR/live-hang.json"
            started=$(date +%s)
            said=$(FLEET_CONVERGE_GATE_CONFIG=$TMPDIR/live-hang.json timeout 60 fleet-converge-gate)
            took=$(($(date +%s) - started))
            for _ in $(seq 100); do grep -qx hold "$TMPDIR/events" 2>/dev/null && break; sleep 0.1; done
            if [ "$took" -ge 8 ] || ! awk '
                $0 == "accept" { a = NR }
                /comin did not start generation u-1 within 2 s of its acceptance/ { l = NR }
                $0 == "hold" { h = NR }
                END { exit !(a && l && h && a < l && l < h) }
              ' "$TMPDIR/events"; then
              echo "live, comin status hangs during the start wait: took $took s; $said; events: $(tr '\n' ';' <"$TMPDIR/events")"
              failed=1
            fi

            # comin status hangs inside the acceptance: the gate does not accept.
            live
            touch "$TMPDIR/hang-recheck"
            started=$(date +%s)
            said=$(FLEET_CONVERGE_GATE_CONFIG=$TMPDIR/live.json timeout 60 fleet-converge-gate)
            took=$(($(date +%s) - started))
            if [ "$took" -ge 8 ] || [ -e "$TMPDIR/events" ] || [[ $said != *"comin status failed before the acceptance (TimeoutExpired); not accepting"* ]]; then
              echo "live, comin status hangs inside the acceptance: took $took s; $said; events: $(cat "$TMPDIR/events" 2>/dev/null)"
              failed=1
            fi

            # comin's post-build command, which comin runs holding the lock
            # its status takes: the gate reads no comin status (here one would
            # hang), hands the generation to its own unit, starts that without
            # waiting, and exits 0 at once.
            live
            printf '#!/bin/sh\nexec sleep 10\n' >"$TMPDIR/bin/comin-hang"
            chmod +x "$TMPDIR/bin/comin-hang"
            jq --arg comin "$TMPDIR/bin/comin-hang" '.cominCommand = $comin' "$TMPDIR/live.json" >"$TMPDIR/build.json"
            rm -f "$TMPDIR/systemctl-calls"
            started=$(date +%s)
            said=$(COMIN_PHASE=build COMIN_STATUS=built COMIN_GENERATION=u-1 FLEET_CONVERGE_GATE_CONFIG=$TMPDIR/build.json timeout 60 fleet-converge-gate) \
              || { echo "build hand-off: the gate failed: $said"; failed=1; }
            took=$(($(date +%s) - started))
            if [ "$took" -ge 4 ] || [ "$(cat "$TMPDIR/systemctl-calls" 2>/dev/null)" != "start --no-block fleet-converge-gate.service" ] \
              || [ -e "$TMPDIR/status-reads" ] || ! jq -e '. == {"uuid": "u-1"}' "$TMPDIR/after-build.json" >/dev/null; then
              echo "build hand-off: took $took s; $said; systemctl: $(cat "$TMPDIR/systemctl-calls" 2>/dev/null); note: $(cat "$TMPDIR/after-build.json" 2>/dev/null)"
              failed=1
            fi

            # The started run reads comin until it shows the handed generation
            # submitted, two reads later, then judges and accepts it within
            # seconds, not at the end of submitWait; the note is consumed.
            echo 2 >"$TMPDIR/submit-after"
            started=$(date +%s)
            said=$(FLEET_CONVERGE_GATE_CONFIG=$TMPDIR/live.json timeout 60 fleet-converge-gate)
            took=$(($(date +%s) - started))
            if [ "$took" -ge 10 ] || [ "$(tr '\n' ' ' <"$TMPDIR/events")" != "accept started " ] || [ "$(wc -l <"$TMPDIR/status-reads")" -lt 4 ] \
              || [[ $said != *accepted* ]] || [ -e "$TMPDIR/after-build.json" ]; then
              echo "after the build, submitted on the third read: took $took s; $said; events: $(tr '\n' ' ' <"$TMPDIR/events" 2>/dev/null); status reads: $(wc -l <"$TMPDIR/status-reads")"
              failed=1
            fi

            # A failed build submits nothing: the post-build run hands nothing
            # and starts nothing.
            live
            rm -f "$TMPDIR/systemctl-calls"
            said=$(COMIN_PHASE=build COMIN_STATUS=failed COMIN_GENERATION=u-1 FLEET_CONVERGE_GATE_CONFIG=$TMPDIR/build.json timeout 60 fleet-converge-gate) \
              || { echo "failed build: the gate failed: $said"; failed=1; }
            if [ -e "$TMPDIR/systemctl-calls" ] || [ -e "$TMPDIR/after-build.json" ] || [ -e "$TMPDIR/status-reads" ]; then
              echo "failed build: systemctl: $(cat "$TMPDIR/systemctl-calls" 2>/dev/null); note: $(cat "$TMPDIR/after-build.json" 2>/dev/null)"
              failed=1
            fi

            # comin never submits it and nothing else is pending: the started
            # run gives up after submitWait with a log line and accepts
            # nothing.
            live
            echo '{"uuid": "u-1"}' >"$TMPDIR/after-build.json"
            echo never >"$TMPDIR/submit-after"
            jq '.submitWait = 2' "$TMPDIR/live.json" >"$TMPDIR/never.json"
            started=$(date +%s)
            said=$(FLEET_CONVERGE_GATE_CONFIG=$TMPDIR/never.json timeout 60 fleet-converge-gate)
            took=$(($(date +%s) - started))
            if [ "$took" -ge 8 ] || [ -e "$TMPDIR/events" ] || [ "$(wc -l <"$TMPDIR/live.jsonl")" != 1 ] \
              || [[ $said != *"comin did not submit generation u-1 within 2 s of its build"* ]]; then
              echo "after the build, never submitted: took $took s; $said; events: $(cat "$TMPDIR/events" 2>/dev/null)"
              failed=1
            fi

            # Nothing pending on an observe-only host: the gate's timer run
            # prints and logs nothing.
            live
            printf '#!/bin/sh\necho "{}"\n' >"$TMPDIR/bin/comin-idle"
            chmod +x "$TMPDIR/bin/comin-idle"
            jq --arg comin "$TMPDIR/bin/comin-idle" --arg log "$TMPDIR/idle.log" \
              '.cominCommand = $comin | .observeOnly = true | .log = $log' "$TMPDIR/live.json" >"$TMPDIR/idle.json"
            said=$(FLEET_CONVERGE_GATE_CONFIG=$TMPDIR/idle.json timeout 60 fleet-converge-gate)
            if [ -n "$said" ] || [ -e "$TMPDIR/idle.log" ] || [ "$(wc -l <"$TMPDIR/live.jsonl")" != 1 ]; then
              echo "live, nothing pending: $said; log: $(cat "$TMPDIR/idle.log" 2>/dev/null)"
              failed=1
            fi

            # The darwin arm records the stopped org.nixos.* jobs that last
            # exited other than 0, under the watcher's id, and leaves out
            # running jobs, clean exits and other labels; a mutant that also
            # records running jobs is caught.
            mkdir -p "$TMPDIR/darwin"
            printf 'PID\tStatus\tLabel\n412\t-9\torg.nixos.running\n-\t0\torg.nixos.clean\n-\t78\torg.nixos.broken\n-\t1\tcom.example.other\n' >"$TMPDIR/darwin/list"
            printf '#!/bin/sh\ncat "$TMPDIR/darwin/list"\n' >"$TMPDIR/darwin/launchctl"
            printf '#!/bin/sh\necho "$*" >"$TMPDIR/darwin/armed"\n' >"$TMPDIR/darwin/watch"
            chmod +x "$TMPDIR/darwin/launchctl" "$TMPDIR/darwin/watch"
            jq -n --arg d "$TMPDIR/darwin" '{failedAtArm: ($d + "/run/failed-at-arm.json"), watchCommand: ($d + "/watch")}' >"$TMPDIR/darwin/config.json"
            # darwin_arm SOURCE: the arm step of SOURCE, as on darwin.
            darwin_arm() {
              rm -f "$TMPDIR/darwin/run/failed-at-arm.json" "$TMPDIR/darwin/armed"
              PATH=$TMPDIR/darwin:$PATH python3 -c '
            import importlib.util, json, sys
            spec = importlib.util.spec_from_file_location("gate", sys.argv[1])
            gate = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(gate)
            gate.arm(json.load(open(sys.argv[2])), "u1", ["u1", "7200", "300", "{}"], darwin=True)
            ' "$1" "$TMPDIR/darwin/config.json"
            }
            snapshot='. == {"id": "u1", "jobs": {"org.nixos.broken": "78"}}'
            darwin_arm "$source" || { echo "darwin arm: the arm step failed"; failed=1; }
            jq -e "$snapshot" "$TMPDIR/darwin/run/failed-at-arm.json" >/dev/null \
              || { echo "darwin arm: the arm's failed jobs: $(cat "$TMPDIR/darwin/run/failed-at-arm.json" 2>/dev/null)"; failed=1; }
            [ "$(cat "$TMPDIR/darwin/armed" 2>/dev/null)" = "--arm u1 7200 300 {}" ] \
              || { echo "darwin arm: the watcher was not armed as the launchd job"; failed=1; }
            sed 's/parts\[0\] == "-" and //' "$source" >"$TMPDIR/darwin/mutant.py"
            if cmp -s "$source" "$TMPDIR/darwin/mutant.py"; then
              echo "darwin arm: the mutant is the gate itself"
              failed=1
            elif darwin_arm "$TMPDIR/darwin/mutant.py" && jq -e "$snapshot" "$TMPDIR/darwin/run/failed-at-arm.json" >/dev/null; then
              echo "darwin arm: a mutant recording running jobs passes"
              failed=1
            fi

            [ "$failed" = 0 ]
            touch $out
          '';
    };
}
