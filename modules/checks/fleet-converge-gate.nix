# checks.x86_64-linux.fleet-converge-gate: the gate's decision
# (pkgs/by-name/fleet-converge-gate), run as built with `--judge` over
# fixtures. The accepting fixture is a server host with no hold, a forward
# commit, no push-only path changed since its attributed commit and no
# rejection; each other case changes one input of it and must be refused
# with that rule's reason, or, for the inputs a rule must not refuse (an
# expired or released hold, another host's push-only change, each known line
# kind), accepted. A hold is the base of the backward rule only once an
# activation of its closure follows it.
# Needs-push is also judged against a git repository standing in for
# comin's, with deploy heads a host can sleep through, a host with no
# attributed commit, and a path dropped from the push-only list.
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
# A refusal kept in the rendered refusal file is posted once at default
# priority after an hour, not before, not again, and tried again after a
# failed post; the file survives a restart that empties /run and /tmp, an
# acceptance removes it, and an observe-only host keeps none and posts
# nothing. Each of those has a mutant that fails with its message.
{ lib, self, ... }:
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
          needsPush.${m1} = [ ];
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
        # hold expires, its commit m0 is no base, so the host has no
        # attributed commit and waits for a push rather than for backward.
        hold-never-activated-expired = {
          record = [
            (activation c1 "2026-11-29T07:59:00Z")
            (deployHold "2026-11-30T11:00:00.000Z" m0)
          ];
          code = "needs-push";
          appends = 1;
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
        # No attributed commit: the host waits for a push even at the head.
        unattributed-at-head = {
          record = [ (activation c1 "2026-11-29T07:59:00Z") ];
          code = "needs-push";
          appends = 1;
        };
        unattributed-behind-head = {
          record = [ (activation c1 "2026-11-29T07:59:00Z") ];
          set.facts = base.facts // {
            headMain = m0;
          };
          code = "backward";
          appends = 1;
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
          set.facts.needsPush.${m1} = [ "pyrite" ];
          accept = true;
        };
        # The repository cannot tell what changed since the attributed m0.
        needs-push-unknown = {
          record = [
            (activation c1 "2026-11-29T07:59:00Z")
            (converged // { commit = m0; })
          ];
          set.facts.descends.${m0} = true;
          code = "needs-push-unknown";
        };
        # No attributed commit and a push activation after the commit: a
        # reinstall writes one too, so only an attributed commit ends the wait.
        unattributed-after-push = {
          record = [ (activation c1 "2026-11-30T09:30:00.000Z") ];
          code = "needs-push";
          appends = 1;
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
        [ "$(wc -l <"$TMPDIR/${name}.jsonl")" = ${
          toString (lib.length (case.record or baseRecord) + case.appends or 0)
        } ] \
          || { echo "${name}: the record gained a line"; failed=1; }
      '';

      needsPush = {
        set.facts.needsPush.${m1} = [
          "cinnabar"
          "magnetite"
        ];
      };
      # The base fixture for the cases judged against a repository, whose
      # commits the check makes, so it sets their shas with jq.
      repositoryFixture = fixtureOf "repository" { };
      pushLine = activation c2 "2026-11-30T09:30:00.000Z";

      # The gate run whole: comin's state with generation u-1 pending, which
      # the check copies to $TMPDIR/comin-state.json naming a repository at
      # whose one commit the record attributes the host.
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
              jq '.deploy_confirmer.submitted = ""' "$TMPDIR/comin-state.json"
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
                cat "$TMPDIR/comin-state.json"
              elif [ "$n" -gt 0 ]; then
                echo $((n - 1)) >"$TMPDIR/starts-after"
                cat "$TMPDIR/comin-state.json"
              else
                echo started >>"$TMPDIR/events"
                jq '.deployer.deployment.generation.uuid = "u-1"' "$TMPDIR/comin-state.json"
              fi
            else
              cat "$TMPDIR/comin-state.json"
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
      # The refusal file and post settings as a host renders them.
      rendered = self.lib.fleetConvergence.gateConfigOf "cinnabar";
      heldRecord = recordOf "refusal-held" (baseRecord ++ [ (deployHold "2099-01-01T00:00:00.000Z" m1) ]);
      clearRecord = recordOf "refusal-clear" baseRecord;
      # Records each post as JSON with its exit status, which
      # $REFUSAL_ROOT/post-status sets, and its curl arguments less `-H`.
      postRecorder = pkgs.writeShellScript "ntfy-send-recorder" ''
        status=$(cat "$REFUSAL_ROOT/post-status" 2>/dev/null || echo 0)
        headers=()
        for a in "''${@:3}"; do [ "$a" = -H ] || headers+=("$a"); done
        ${lib.getExe pkgs.jq} -nc --arg message "$1" --arg topic "$2" --arg token "''${NTFY_TOKEN_FILE:-}" \
          --argjson status "$status" '{message: $message, topic: $topic, token: $token, status: $status, args: $ARGS.positional}' \
          --args "''${headers[@]}" >>"$REFUSAL_ROOT/posts"
        exit "$status"
      '';
      refusalMutants = {
        noPost = {
          from = [ "if post is not None and not send_post(config, post):" ];
          to = [ "if post is not None and False:" ];
          says = "posts over an hour, not 1";
        };
        underHour = {
          from = [ ''<= config["refusalPostAfter"]'' ];
          to = [ "<= 0" ];
          says = "posted under an hour";
        };
        repost = {
          from = [ ''if held["posted"] or (now'' ];
          to = [ "if (now" ];
          says = "posted a second time";
        };
        keptOnAccept = {
          from = [ ''if result["accept"] or config.get("observeOnly"):'' ];
          to = [ ''if config.get("observeOnly"):'' ];
          says = "the acceptance left the refusal file";
        };
        observeOnlyPosts = {
          from = [ ''if result["accept"] or config.get("observeOnly"):'' ];
          to = [ ''if result["accept"]:'' ];
          says = "an observe-only host posted";
        };
        noRetry = {
          from = [ "        state = held\n" ];
          to = [ "        pass\n" ];
          says = "the failed post was not tried again";
        };
        laptopPosts = {
          from = [ "    if codes and codes <= LAPTOP_CODES:\n        return None, None\n" ];
          to = [ "" ];
          says = "a laptop in use posted";
        };
      };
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
              pkgs.git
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

            # Against a repository standing in for comin's: main A, M3 that
            # changes a push-only file of cinnabar, M5 that changes nothing
            # listed, M6 that moves that file out of the list and M7 that drops
            # sops/machines/cinnabar from the list and changes a file under it,
            # and deploy heads D1 (A), D3 (M3, naming cinnabar), D5 (M5), D6
            # and D7, all of a time after the base record.
            export HOME=$TMPDIR GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
            export GIT_AUTHOR_DATE=2026-11-30T09:00:00Z GIT_COMMITTER_DATE=2026-11-30T09:00:00Z
            work=$TMPDIR/work
            list=$work/modules/lib/fleet-convergence-push-paths.json
            git init -q -b main "$work"
            mkdir -p "$work/modules/lib" "$work/sops/machines/cinnabar"
            cp ${../lib/fleet-convergence-push-paths.json} "$list"
            chmod u+w "$list"
            echo 1 >"$work/sops/machines/cinnabar/key.json"
            echo 1 >"$work/sops/machines/cinnabar/other.json"
            echo 1 >"$work/README"
            commit() { git -C "$work" add -A && git -C "$work" commit -q -m "$1" && git -C "$work" rev-parse HEAD; }
            # deploy_head MAIN [PARENT [TRAILER]]: a deploy commit of MAIN's tree.
            deploy_head() {
              git -C "$work" commit-tree "$1^{tree}" $([ -n "$2" ] && echo -p "$2") -p "$1" \
                -m "deploy: main $1" -m "Main: $1$([ -n "$3" ] && printf '\n%s' "$3")"
            }
            A=$(commit A)
            echo 2 >"$work/sops/machines/cinnabar/key.json"
            M3=$(commit M3)
            echo 2 >"$work/README"
            M5=$(commit M5)
            mkdir "$work/attic"
            git -C "$work" mv sops/machines/cinnabar/key.json attic/key.json
            M6=$(commit M6)
            jq '.cinnabar -= ["sops/machines/cinnabar"]' "$list" >"$list.new"
            mv "$list.new" "$list"
            echo 2 >"$work/sops/machines/cinnabar/other.json"
            M7=$(commit M7)
            D1=$(deploy_head "$A")
            D3=$(deploy_head "$M3" "$D1" "Needs-Push: cinnabar")
            D5=$(deploy_head "$M5" "$D3")
            D6=$(deploy_head "$M6" "$D5" "Needs-Push: cinnabar")
            D7=$(deploy_head "$M7" "$D6" "Needs-Push: cinnabar")
            git -C "$work" update-ref refs/heads/deploy "$D7"
            git clone -q --bare "$work" "$TMPDIR/comin.git"
            # repo_case NAME HOST ATTRIBUTED HEAD: the fixture and record of
            # HOST pending deploy head HEAD, attributed to ATTRIBUTED by a
            # convergence line, or to nothing when it is empty.
            repo_case() {
              jq --arg repo "$TMPDIR/comin.git" --arg host "$2" --arg deploy "$4" \
                --arg message "$(git -C "$work" log -1 --format=%B "$4")" \
                --arg head "$(git -C "$work" log -1 --format=%B "$4" | sed -n 's/^Main: //p')" '
                  .repository = $repo | .config.host = $host | .facts.headMain = $head
                  | .generation.deploy = $deploy | .generation.message = $message
                ' ${repositoryFixture} >"$TMPDIR/$1.fixture.json"
              jq -c --arg host "$2" '.host = $host' \
                <<<${lib.escapeShellArg (builtins.toJSON (activation c1 "2026-11-29T07:59:00Z"))} >"$TMPDIR/$1.jsonl"
              if [ -n "$3" ]; then
                jq -c --arg host "$2" --arg commit "$3" '.host = $host | .commit = $commit' \
                  <<<${lib.escapeShellArg (builtins.toJSON converged)} >>"$TMPDIR/$1.jsonl"
              fi
              cp "$TMPDIR/$1.jsonl" "$TMPDIR/$1.start.jsonl"
            }
            # waiting_is NAME MAIN [HOST]: the record holds exactly one waiting
            # line, HOST's (cinnabar's) for MAIN, in the format of the fixture runs.
            waiting_is() {
              waiting=$(jq -c 'select(.kind == "waiting")' "$TMPDIR/$1.jsonl")
              [ "$waiting" = '{"host":"'"''${3:-cinnabar}"'","kind":"waiting","waiting":"needs-push","commit":"'"$2"'","ts":"${now}"}' ] \
                || { echo "$1: waiting lines: $waiting"; failed=1; }
            }

            # cinnabar converged to A, slept through D3, which names it, and
            # is pending D5, which does not: refused twice, one waiting line.
            repo_case skipped-head cinnabar "$A" "$D5"
            judge skipped-head "$TMPDIR/skipped-head.fixture.json" false needs-push "needs a push deploy to cinnabar" ""
            judge skipped-head "$TMPDIR/skipped-head.fixture.json" false needs-push "" ""
            waiting_is skipped-head "$M5"

            # pyrite at A pending D5: none of its push-only paths changed.
            repo_case not-named pyrite "$A" "$D5"
            judge not-named "$TMPDIR/not-named.fixture.json" true "" "" ""
            cmp -s "$TMPDIR/not-named.jsonl" "$TMPDIR/not-named.start.jsonl" || { echo "not-named: the record changed"; failed=1; }

            # No attributed commit: cinnabar and galena, which the list gives
            # no path, both wait for a push at D5, whose trailer names nobody.
            repo_case unattributed cinnabar "" "$D5"
            judge unattributed "$TMPDIR/unattributed.fixture.json" false needs-push "" ""
            waiting_is unattributed "$M5"
            repo_case unattributed-unlisted galena "" "$D5"
            judge unattributed-unlisted "$TMPDIR/unattributed-unlisted.fixture.json" false needs-push "" ""
            waiting_is unattributed-unlisted "$M5" galena

            # cinnabar at M5 pending D6, which moves its push-only file out.
            repo_case renamed-out cinnabar "$M5" "$D6"
            judge renamed-out "$TMPDIR/renamed-out.fixture.json" false needs-push "" ""
            waiting_is renamed-out "$M6"

            # cinnabar at M6 pending D7, which drops the path from the list in
            # the commit that changes the file under it.
            repo_case dropped-from-list cinnabar "$M6" "$D7"
            judge dropped-from-list "$TMPDIR/dropped-from-list.fixture.json" false needs-push "" ""
            waiting_is dropped-from-list "$M7"

            # mutant NAME CASE [FROM TO]...: the gate with each FROM replaced
            # by its TO accepts CASE's first judgement, which the gate refuses.
            mutant() {
              name=$1 case=$2
              shift 2
              python3 -c '
            import sys
            text = open(sys.argv[1]).read()
            for old, new in zip(sys.argv[3::2], sys.argv[4::2]):
                text = text.replace(old, new)
            open(sys.argv[2], "w").write(text)
            ' "$source" "$TMPDIR/$name.py" "$@"
              cmp -s "$source" "$TMPDIR/$name.py" && { echo "$name: the mutant is the gate itself"; failed=1; return; }
              cp "$TMPDIR/$case.start.jsonl" "$TMPDIR/$case.jsonl"
              jq --arg record "$TMPDIR/$case.jsonl" '.record = $record' "$TMPDIR/$case.fixture.json" >"$TMPDIR/$name.json"
              python3 "$TMPDIR/$name.py" --judge "$TMPDIR/$name.json" | jq -e '.accept' >/dev/null \
                || { echo "$name: the mutant is not told apart on $case"; failed=1; }
            }
            pushed='[host] if attributed is None else facts.get("needsPush", {}).get(attributed)'
            trust='[h for v in trailers(generation["message"]).get("needs-push", []) for h in v.split()]'
            mutant trailer-only skipped-head "$pushed" "$trust"
            mutant unattributed-trailer unattributed '[host] if attributed is None' "$trust if attributed is None"
            # The split by push-only paths: an unattributed host waits only
            # when the Main: commit's list gives it a path.
            mutant unattributed-split unattributed-unlisted \
              '[host] if attributed is None' 'facts.get("needsPush", {}).get("") if attributed is None' \
              'attributed is None or main_time' 'main_time' \
              $'            facts["needsPush"] = {attributed: hosts}\n' \
              $'            facts["needsPush"] = {attributed: hosts}\n    else:\n        lists = push_lists(git, (main,)) or {}\n        facts["needsPush"] = {"": sorted(h for h, p in lists.items() if p)}\n'
            mutant pending-tree-only dropped-from-list 'push_lists(git, (attributed, main))' 'push_lists(git, (main,))'
            mutant renames-followed renamed-out '"--no-renames", ' ""

            # The refusal post. refusal_judge GATE OBSERVE NOW RECORD: one
            # judgement of the held fixture with the rendered refusal settings
            # under $REFUSAL_ROOT, the refusal file at $REFUSAL.
            case "${rendered.refusal}" in
              /run/* | /var/run/* | /tmp/* | /private/tmp/*)
                echo "refusal: the rendered refusal file ${rendered.refusal} does not outlive a reboot"
                failed=1
                ;;
            esac
            refusal_judge() {
              jq --arg record "$4" --arg now "$3" --argjson observe "$2" --arg root "$REFUSAL_ROOT" --arg refusal "$REFUSAL" \
                --argjson laptop "''${5:-false}" '
                .record = $record | .now = $now | .config.observeOnly = $observe
                | .config.refusal = $root + $refusal | .config.refusalPostAfter = ${toString rendered.refusalPostAfter}
                | .config.post = $root + ${builtins.toJSON rendered.post}
                | if $laptop then .config.laptop = true | .facts.idleSeconds = 0 | .facts.onAC = true else . end
              ' ${fixtureOf "refusal" { }} >"$REFUSAL_ROOT/fixture.json"
              $1 --judge "$REFUSAL_ROOT/fixture.json" >/dev/null || echo "refusal: the gate failed at $3"
            }
            # refusal_sequence GATE REFUSAL: prints one `refusal: ` line per
            # broken property.
            refusal_sequence() {
              gate=$1
              export REFUSAL=$2 REFUSAL_ROOT=$TMPDIR/refusal-root
              rm -rf "$REFUSAL_ROOT"
              mkdir -p "$REFUSAL_ROOT$(dirname ${rendered.post})" "$REFUSAL_ROOT/run" "$REFUSAL_ROOT/tmp"
              printf '{"command":"%s","tokenFile":"/fixture/token","topic":"${self.lib.fleetConvergence.topic}"}' ${postRecorder} \
                >"$REFUSAL_ROOT${rendered.post}"
              cp ${heldRecord} "$REFUSAL_ROOT/held.jsonl"
              cp ${clearRecord} "$REFUSAL_ROOT/clear.jsonl"
              chmod u+w "$REFUSAL_ROOT/held.jsonl" "$REFUSAL_ROOT/clear.jsonl"
              sent() { if [ -e "$REFUSAL_ROOT/posts" ]; then jq -s 'map(select(.status == 0)) | length' "$REFUSAL_ROOT/posts"; else echo 0; fi; }
              held=$REFUSAL_ROOT/held.jsonl
              refusal_judge "$gate" false 2026-11-30T12:00:00.000Z "$held"
              [ -e "$REFUSAL_ROOT$REFUSAL" ] || echo "refusal: no refusal file after the first refusal"
              refusal_judge "$gate" false 2026-11-30T12:30:00.000Z "$held"
              [ "$(sent)" = 0 ] || echo "refusal: posted under an hour"
              # A restart empties /run and /tmp.
              rm -rf "$REFUSAL_ROOT/run" "$REFUSAL_ROOT/var/run" "$REFUSAL_ROOT/tmp"
              [ -e "$REFUSAL_ROOT$REFUSAL" ] || echo "refusal: the refusal file did not survive a restart"
              refusal_judge "$gate" false 2026-11-30T13:00:01.000Z "$held"
              [ "$(sent)" = 1 ] || echo "refusal: $(sent) posts over an hour, not 1"
              jq -se 'map(select(.status == 0)) | .[0] | .topic == "${self.lib.fleetConvergence.topic}" and .token == "/fixture/token"
                and any(.args[]; . == "Priority: default") and any(.args[]; . == "Title: cinnabar refuses main 222222222222")
                and (.message | contains("cinnabar has refused generation ${base.generation.uuid} (main 222222222222)")
                  and contains("hold") and contains("ssh fleet-deployer release cinnabar"))' "$REFUSAL_ROOT/posts" >/dev/null 2>&1 \
                || echo "refusal: wrong post: $(cat "$REFUSAL_ROOT/posts" 2>/dev/null)"
              refusal_judge "$gate" false 2026-11-30T14:00:00.000Z "$held"
              [ "$(sent)" -le 1 ] || echo "refusal: posted a second time"
              refusal_judge "$gate" false 2026-11-30T14:10:00.000Z "$REFUSAL_ROOT/clear.jsonl"
              [ ! -e "$REFUSAL_ROOT$REFUSAL" ] || echo "refusal: the acceptance left the refusal file"
              before=$(sent)
              refusal_judge "$gate" true 2026-11-30T15:00:00.000Z "$held"
              refusal_judge "$gate" true 2026-11-30T16:00:01.000Z "$held"
              [ "$(sent)" = "$before" ] || echo "refusal: an observe-only host posted"
              [ ! -e "$REFUSAL_ROOT$REFUSAL" ] || echo "refusal: an observe-only host kept a refusal file"
              # A post that fails is tried again by the next judgement.
              refusal_judge "$gate" false 2026-11-30T17:00:00.000Z "$held"
              echo 1 >"$REFUSAL_ROOT/post-status"
              refusal_judge "$gate" false 2026-11-30T18:00:01.000Z "$held"
              rm "$REFUSAL_ROOT/post-status"
              refusal_judge "$gate" false 2026-11-30T18:05:00.000Z "$held"
              [ "$(sent)" = $((before + 1)) ] || echo "refusal: the failed post was not tried again"
              # A laptop in use, refused only for that, keeps no file and posts
              # nothing: ConvergenceBehind reports a laptop behind for long.
              rm -f "$REFUSAL_ROOT$REFUSAL"
              before=$(sent)
              refusal_judge "$gate" false 2026-11-30T19:00:00.000Z "$REFUSAL_ROOT/clear.jsonl" true
              refusal_judge "$gate" false 2026-11-30T20:00:01.000Z "$REFUSAL_ROOT/clear.jsonl" true
              [ "$(sent)" = "$before" ] || echo "refusal: a laptop in use posted"
              [ ! -e "$REFUSAL_ROOT$REFUSAL" ] || echo "refusal: a laptop in use kept a refusal file"
            }
            refusal_sequence fleet-converge-gate ${rendered.refusal} >"$TMPDIR/refusal.log"
            if [ -s "$TMPDIR/refusal.log" ]; then cat "$TMPDIR/refusal.log"; failed=1; fi
            # A refusal file under /run, which a restart empties.
            refusal_sequence fleet-converge-gate /run/fleet-converge/refusal.json >"$TMPDIR/refusal-run.log"
            if grep -q 'refusal: the refusal file did not survive a restart' "$TMPDIR/refusal-run.log"; then
              echo "refusal mutant runRefusal rejected: the refusal file did not survive a restart"
            else
              echo "refusal: a refusal file under /run is not told apart: $(cat "$TMPDIR/refusal-run.log")"
              failed=1
            fi
            ${lib.concatStrings (
              lib.mapAttrsToList (name: m: ''
                    python3 -c '
                import sys
                text = open(sys.argv[1]).read()
                for old, new in zip(sys.argv[3::2], sys.argv[4::2]):
                    assert old in text, old
                    text = text.replace(old, new)
                open(sys.argv[2], "w").write(text)
                ' "$source" "$TMPDIR/refusal-${name}.py" ${
                  lib.concatStringsSep " " (
                    lib.zipListsWith (f: t: "${lib.escapeShellArg f} ${lib.escapeShellArg t}") m.from m.to
                  )
                }
                    refusal_sequence "python3 $TMPDIR/refusal-${name}.py" ${rendered.refusal} >"$TMPDIR/refusal-${name}.log"
                    if grep -qF ${lib.escapeShellArg m.says} "$TMPDIR/refusal-${name}.log"; then
                      echo ${lib.escapeShellArg "refusal mutant ${name} rejected: ${m.says}"}
                    else
                      echo "refusal mutant ${name} is not told apart: $(cat "$TMPDIR/refusal-${name}.log")"
                      failed=1
                    fi
              '') refusalMutants
            )}

            # The gate run whole, with systemd's arming slowed to widen the
            # window between the record's read and comin's acceptance.
            mkdir "$TMPDIR/bin"
            printf '#!/bin/sh\necho "$*" >>"$TMPDIR/systemctl-calls"\n[ "$1" = --failed ] && echo "old.service loaded failed failed Old"\nexit 0\n' >"$TMPDIR/bin/systemctl"
            printf '#!/bin/sh\nsleep 1\n' >"$TMPDIR/bin/systemd-run"
            chmod +x "$TMPDIR/bin/systemctl" "$TMPDIR/bin/systemd-run"
            export PATH=$TMPDIR/bin:$PATH
            git init -q -b main "$TMPDIR/live-repo"
            mkdir -p "$TMPDIR/live-repo/modules/lib"
            echo '{"pyrite": ["sops/machines/pyrite"]}' >"$TMPDIR/live-repo/modules/lib/fleet-convergence-push-paths.json"
            git -C "$TMPDIR/live-repo" add -A
            git -C "$TMPDIR/live-repo" commit -q -m live
            live_main=$(git -C "$TMPDIR/live-repo" rev-parse HEAD)
            jq --arg repo "$TMPDIR/live-repo" --arg message "deploy: main $live_main

            Main: $live_main" '
                .builder.repository_path = $repo
                | .store.generations[0].source.git.selected_commit_msg = $message
                | .fetcher.git_repository_status.remotes[0].main.commit_msg = $message
              ' ${cominState} >"$TMPDIR/comin-state.json"
            live() {
              rm -f "$TMPDIR/events" "$TMPDIR/status-reads" "$TMPDIR/race" "$TMPDIR/append-on-accept" "$TMPDIR/starts-after" "$TMPDIR/hang-recheck" "$TMPDIR/submit-after" "$TMPDIR/after-build.json" "$TMPDIR/arm/failed.json"
              echo ${lib.escapeShellArg (builtins.toJSON (activation c1 "2026-11-29T07:59:00Z"))} >"$TMPDIR/live.jsonl"
              jq -c --arg commit "$live_main" '.commit = $commit' <<<${lib.escapeShellArg (builtins.toJSON converged)} >>"$TMPDIR/live.jsonl"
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
            if [ "$took" -ge 8 ] || [ -e "$TMPDIR/events" ] || [ "$(wc -l <"$TMPDIR/live.jsonl")" != 2 ] \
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
            if [ -n "$said" ] || [ -e "$TMPDIR/idle.log" ] || [ "$(wc -l <"$TMPDIR/live.jsonl")" != 2 ]; then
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
