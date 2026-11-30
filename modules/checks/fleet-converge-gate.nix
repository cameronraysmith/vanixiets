# checks.x86_64-linux.fleet-converge-gate: the gate's decision
# (pkgs/by-name/fleet-converge-gate), run as built with `--judge` over
# fixtures. The accepting fixture is a server host with no hold, a forward
# commit, no Needs-Push and no rejection; each other case changes one input
# of it and must be refused with that rule's reason, or, for the inputs a
# rule must not refuse (an expired or released hold, a Needs-Push naming
# another host, each known line kind), accepted. The needs-push case runs
# three times over one record: refused twice with one waiting line appended,
# then accepted after a push deploy's activation line.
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
        # One line of each kind the record admits, none of which refuses.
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
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      # Size classes (declare-test-size-classes design D1, D2).
      testSizes.checks = {
        # nixbot: 0 runs, too few to class (design D4)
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
              pkgs.jq
            ];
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

            [ "$failed" = 0 ]
            touch $out
          '';
    };
}
