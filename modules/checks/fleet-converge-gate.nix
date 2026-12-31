# checks.x86_64-linux.fleet-converge-gate: the gate's decision
# (pkgs/by-name/fleet-converge-gate), run as built with `--judge` over
# fixtures. The accepting fixture is a server host with no hold, a forward
# commit, a key file holding the machine key the commit names and no
# rejection; each other case changes one input of it and must be refused with
# that rule's reason, or, for the inputs a rule must not refuse (an expired or
# released hold, each known line kind), accepted. A hold is the base of the
# backward rule only once an activation of its closure follows it.
# The waits only a person ends are judged over real key files and a git
# repository standing in for comin's: a machine key the commit names and the
# host lacks, which ends when the key is there and not at a push; a replaced
# key beside the earlier one; files re-encrypted without a change of key; a
# key file or key.json that cannot be read; a host with no attributed commit.
# Over the same repository: a release with other files than its Main: commit,
# a commit that main or deploy-proposed does not hold as last fetched, which
# writes nothing and is accepted once a fetch brings it, a branch that is
# missing, and a release on a commit that is none.
# The rows of _machine-key-rule.nix are the deployer's check's too.
# No output may hold an identity. keyMutants names the mutant of each rule.
# Then the gate runs whole, on the PATH of its unit and no other program,
# against stand-ins for comin and systemd, with the
# real deploy-record-append: a hold whose append holds the record's lock when
# the gate starts is read and refused, and a hold appended while the gate
# accepts lands only after comin's acceptance and after comin shows the
# generation taken, or the gate's wait for that times out with a log line.
# A comin status that hangs is cut off: before the acceptance the gate does
# not accept, and while it waits for the start the wait ends with the log line.
# A release that arrives between the arming and the acceptance is not taken for
# the one judged: nothing is accepted, the armed watcher is ended, comin's confirmation cleared, and the next
# run judges the new one. Mutants that confirm what is pending, or keep the
# watcher, fail.
# Run as comin's post-build command (COMIN_PHASE=build), the gate reads no
# comin status, hands the generation to its own unit and returns at once;
# that run reads comin until the generation is submitted and judges it, or
# gives up after submitWait without accepting.
# The arm step run as on darwin, against a stand-in launchctl, records only
# the stopped org.nixos.* jobs whose last exit was not 0.
# A watcher that does not start, on either system, leaves no file, and the
# gate accepts nothing and says so in one line. That is posted once after an
# hour of its own, and not when a later try succeeds.
# A refusal kept in the rendered refusal file is posted once at default
# priority after an hour, not before, not again, and tried again after a
# failed post; the file survives a restart that empties /run and /tmp, an
# acceptance removes it, and an observe-only host keeps none and posts
# nothing. A release with other files is posted at once, once, at high
# priority, whatever else refuses it. Each of those has a mutant that fails with its message.
# A pending generation waits while another watcher runs, and none is armed;
# this generation's own watcher is replaced, and one left behind for a release
# comin never took is ended, while one whose release comin has, or whose host
# changed, stays. The arm passes the system the
# host runs and the one it starts from.
# Last, the pass that finishes an interrupted confirmation, over a fixture
# host: with the accepted verdict on disk it repeats the start-up step and
# writes the line, once; after a restart it writes the line only when the host
# runs the release and starts from it; it does nothing under a hold, beside a
# watcher, while comin deploys, or for a release that is not done, rejected,
# unconfirmed or not running; a hold appended meanwhile lands after its line;
# a step that fails is posted once and tried again. finishMutants names the
# mutant of each rule.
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
  movedSource = import ./_moved-source.nix { inherit config lib withSystem; };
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
      m1 = "1111111111111111111111111111111111111111";
      m2 = "2222222222222222222222222222222222222222";
      m0 = "0000000000000000000000000000000000000000";
      deploy = "dddddddddddddddddddddddddddddddddddddddd";
      c1 = "/nix/store/11111111111111111111111111111111-nixos-system-cinnabar";
      c2 = "/nix/store/22222222222222222222222222222222-nixos-system-cinnabar";
      now = "2026-11-30T12:00:00.000Z";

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
        hold = "0123456789a1";
        by = "cameron";
        session = "s-1";
        inherit commit until;
        ts = "2026-11-30T10:00:00.000Z";
      };
      release = {
        host = "cinnabar";
        kind = "release";
        release = "0123456789a1";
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
      olderHoldRecord = baseRecord ++ [
        (
          deployHold "2026-11-30T13:00:00.000Z" m1
          // {
            hold = "0123456789a0";
            by = "raquel";
            ts = "2026-11-30T09:59:00.000Z";
          }
        )
        (deployHold "2026-11-30T13:00:00.000Z" m1)
        release
      ];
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
          keyFile = "/var/lib/sops-nix/key.txt";
          keyJson = "sops/machines/cinnabar/key.json";
        };
        facts = {
          deploying = false;
          headMain = m2;
          descends.${m1} = true;
          heldKeys = [ "age1fixture" ];
          namedKeys = [ "age1fixture" ];
          ownFiles = true;
          onMain = true;
          proposed = true;
          watchers = [ ];
        };
        generation = {
          uuid = "6d1f0b3a-0c4e-4f7e-9a51-3b2a1c0d9e8f";
          inherit deploy;
          message = message "";
        };
        inherit now;
      };
      mac = {
        config = base.config // {
          host = "argentum";
          laptop = true;
          inherit (self.lib.fleetConvergence.gateConfigOf "argentum" "") idleSeconds;
        };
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
        # A release that every server takes at once.
        accepting-at-once = {
          set.generation = base.generation // {
            message = message "Servers: all at once";
          };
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
        # A session's hold still stands after a newer deploy released its own.
        hold-older-stands = {
          record = olderHoldRecord;
          code = "hold";
          reason = "held by raquel";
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
        mac-in-use-on-ac = {
          set = mac // {
            facts = base.facts // {
              onAC = true;
              withoutSession = [ ];
            };
          };
          accept = true;
        };
        mac-on-battery = {
          set = mac // {
            facts = base.facts // {
              onAC = false;
            };
          };
          code = "laptop-battery";
        };
        mac-without-session = {
          set = mac // {
            facts = base.facts // {
              onAC = true;
              withoutSession = [ "ada" ];
            };
          };
          code = "no-session";
        };
        nixbot-busy = {
          set = magnetite // {
            facts = base.facts // {
              nixbotWork = 2;
            };
          };
          code = "nixbot-busy";
        };
        nixbot-idle = {
          set = magnetite // {
            facts = base.facts // {
              nixbotWork = 0;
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
        other-watcher = {
          set.facts.watchers = [ "fleet-deploy-watch-0123456789ab" ];
          code = "watcher";
          reason = "fleet-deploy-watch-0123456789ab runs";
        };
        watchers-unread = {
          set.facts = {
            watchers = null;
            watchersUnread = "No such file or directory";
          };
          code = "watcher";
          reason = "could not be read: No such file or directory";
        };
        activating = {
          set.facts.activating = true;
          code = "activating";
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
              kind = "waiting";
              waiting = "machine-key";
              commit = m1;
              ts = "2026-11-30T10:45:00.000Z";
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

      # A file needed for partitioning, which only an install sends.
      zfsKey = self.lib.vars.relPath {
        generator = "zfs";
        file = "key";
        machine = "pyrite";
      };
      # The base fixture for the cases judged against a repository, whose
      # commits the check makes, so it sets their shas with jq.
      repositoryFixture = fixtureOf "repository" { };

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
      # comin status: the first read is that of the pass that finishes an
      # interrupted confirmation, the third the one inside the acceptance; with
      # $TMPDIR/race present it starts a hold's append there, and with
      # $TMPDIR/append-on-accept the acceptance does. After the acceptance,
      # comin shows the generation started once $TMPDIR/starts-after reads
      # (default 0) have not; `never` never does and `hang` never answers.
      # With $TMPDIR/hang-recheck the read inside the acceptance never answers.
      # While $TMPDIR/submit-after counts down from n, or holds `never`, comin
      # shows the generation built but not yet submitted for deployment.
      cominStub = pkgs.writeShellScript "comin" ''
        PATH=$BUILDER_PATH
        case "$1" in
          status)
            echo x >>"$TMPDIR/status-reads"
            s=$(cat "$TMPDIR/submit-after" 2>/dev/null || echo 0)
            if [ "$s" = never ] || [ "$s" -gt 0 ]; then
              [ "$s" = never ] || echo $((s - 1)) >"$TMPDIR/submit-after"
              jq '.deploy_confirmer.submitted = ""' "$TMPDIR/comin-state.json"
              exit 0
            fi
            if [ -e "$TMPDIR/hang-recheck" ] && [ "$(wc -l <"$TMPDIR/status-reads")" = 3 ]; then
              exec sleep 10
            fi
            if [ -e "$TMPDIR/race" ] && [ "$(wc -l <"$TMPDIR/status-reads")" = 3 ]; then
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
                jq '.deployer.deployment.generation.uuid = .deploy_confirmer.submitted' "$TMPDIR/comin-state.json"
              fi
            else
              cat "$TMPDIR/comin-state.json"
            fi
            ;;
        esac
      '';
      # comin's Confirm call, as its confirmer answers it: the pending
      # generation is taken, and another id stays in `confirmed`, an empty one
      # in place of it.
      confirmStub = pkgs.writeShellScript "grpcurl" ''
        PATH=$BUILDER_PATH
        [ "$1 $2 $3 $5 $6 $7 $9 ''${10} $#" = "-plaintext -unix -import-path -proto services.proto -d /run/comin-grpc.sock protobuf.Comin/Confirm 10" ] \
          && [ -e "$4/services.proto" ] && [ "$(jq -r .for <<<"$8")" = deploy ] || { echo "not comin's call: $*" >&2; exit 1; }
        uuid=$(jq -r .generationUuid <<<"$8")
        [ -n "$uuid" ] || [ ! -e "$TMPDIR/clear-fails" ] || exit 1
        if [ "$uuid" != "$(jq -r .deploy_confirmer.submitted "$TMPDIR/comin-state.json")" ]; then
          jq --arg uuid "$uuid" '.deploy_confirmer.confirmed = $uuid' "$TMPDIR/comin-state.json" >"$TMPDIR/confirmed.json"
          mv "$TMPDIR/confirmed.json" "$TMPDIR/comin-state.json"
          exit 0
        fi
        echo accept >>"$TMPDIR/events"
        if [ -e "$TMPDIR/append-on-accept" ]; then
          ${holdAppend}
        fi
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
            keyFile = "LIVE/key.txt";
            currentSystem = "LIVE/running";
            profile = "LIVE/profile";
            verdicts = "LIVE/verdicts";
            activationLock = "LIVE/activation.lock";
          }
        )
      );
      # The refusal file and post settings as a host renders them.
      rendered = self.lib.fleetConvergence.gateConfigOf "cinnabar" "/var/lib/sops-nix/key.txt";
      movedKeyJson = (movedSource.convergence.gateConfigOf "cinnabar" "").keyJson;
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
      # name -> { the text replaced; its replacement; the finishing case that
      # fails; what it says }.
      finishMutants = {
        unchangedNever = {
          from = "    if generation is None:\n        record_unchanged(config)\n";
          to = "";
          case = "unchangedRelease";
          says = "unchangedRelease: no line says that nothing was activated";
        };
        unchangedAsActivated = {
          from = '', "activated": False})'';
          to = "})";
          case = "unchangedRelease";
          says = "unchangedRelease: no line says that nothing was activated";
        };
        unchangedTwice = {
          from = ''judged.get(deploy) == "converged" or '';
          to = "";
          case = "unchangedRelease";
          says = "unchangedRelease: the second pass wrote";
        };
        unchangedHeld = {
          from = ''refuse("hold", f"held'';
          to = ''str(f"held'';
          case = "unchangedUnderHold";
          says = "unchangedUnderHold: wrote";
        };
        unchangedWatched = {
          from = ''refuse("watcher", f"the rollback'';
          to = ''str(f"the rollback'';
          case = "unchangedBesideWatcher";
          says = "unchangedBesideWatcher: wrote";
        };
        unchangedActivating = {
          from = '', "activating": activation_runs(config)}'';
          to = "}";
          case = "unchangedBesideActivation";
          says = "unchangedBesideActivation: wrote";
        };
        unchangedRejected = {
          from = ''refuse("rejected", f"main'';
          to = ''str(f"main'';
          case = "unchangedRejectedRelease";
          says = "unchangedRejectedRelease: wrote";
        };
        unchangedLastRejected = {
          from = ''or judged.get(last_deploy) != "converged"'';
          to = "";
          case = "unchangedAfterRejection";
          says = "unchangedAfterRejection: wrote";
        };
        unchangedNotDone = {
          from = ''if deployment.get("status") not in ("done", "failed") or deployer.get("generation_to_deploy") or '';
          to = "if ";
          case = "unchangedBeforeDone";
          says = "unchangedBeforeDone: wrote";
        };
        unchangedOnlyDone = {
          from = ''deployment.get("status") not in ("done", "failed") or deployer'';
          to = ''deployment.get("status") != "done" or deployer'';
          case = "unchangedAfterFailedUnits";
          says = "unchangedAfterFailedUnits: no line";
        };
        unchangedOnceConverged = {
          from = "judged = {line[kind]: kind for";
          to = ''judged = {} if not entries else {line[kind]: "converged" for'';
          case = "unchangedRejectedAgain";
          says = "unchangedRejectedAgain: wrote";
        };
        unchangedVerdictUnread = {
          from = ''if deployment.get("status") == "failed" and verdict_of'';
          to = "if False and verdict_of";
          case = "unchangedBeforeTheRejectedLine";
          says = "unchangedBeforeTheRejectedLine: wrote";
        };
        unchangedAnySystem = {
          from = " or built.get(\"out_path\") != closure:";
          to = ":";
          case = "changedRelease";
          says = "changedRelease: wrote";
        };
        unchangedUnbuilt = {
          from = "built.get(\"build_status\") != \"built\" or ";
          to = "";
          case = "unchangedUnbuilt";
          says = "unchangedUnbuilt: wrote";
        };
        unchangedNotRunning = {
          from = "if runs != closure or starts != closure:";
          to = "if starts != closure:";
          case = "unchangedNotRunning";
          says = "unchangedNotRunning: wrote";
        };
        unchangedNotStarted = {
          from = "if runs != closure or starts != closure:";
          to = "if runs != closure:";
          case = "unchangedNotStartedFrom";
          says = "unchangedNotStartedFrom: wrote";
        };
        systemsReadFirst =
          let
            lines = lib.concatMapStrings (line: "        ${line}\n");
            others = [
              ''facts = {**host_facts(still, state, generation, entries, {}), "activating": activation_runs(config)}''
              "result = decide(still, facts, generation, entries, datetime.now(timezone.utc))"
            ];
            systems = ''runs, starts = (os.path.realpath(config[path]) for path in ("currentSystem", "profile"))'';
          in
          {
            from = lines (
              others
              ++ [
                "# Read last: an activation that ended before the watcher and the"
                "# activation were read above has changed them by now."
                systems
              ]
            );
            to = lines ([ systems ] ++ others);
            case = "movedBetweenReads";
            says = "movedBetweenReads: wrote";
          };
        movedUnsaid = {
          from = ''log_once(config, f"fleet'';
          to = ''str(f"fleet'';
          case = "unchangedNotRunning";
          says = "unchangedNotRunning: logged 0 times for the first release";
        };
        movedEachPass = {
          from = "            if any(text in line for line in f):";
          to = "            if False:";
          case = "unchangedNotRunning";
          says = "unchangedNotRunning: logged 2 times for the first release";
        };
        movedOnceForAll = {
          from = "            if any(text in line for line in f):";
          to = ''if any("comin does not deploy" in line for line in f):'';
          case = "unchangedNotRunning";
          says = "unchangedNotRunning: logged 0 times for the second release";
        };
        unchangedKeyMissing = {
          from = ''refuse("machine-key", f"main'';
          to = ''str(f"main'';
          case = "unchangedNotHeld";
          says = "unchangedNotHeld: wrote";
        };
        unchangedBackward = {
          from = ''refuse("backward", f"main'';
          to = ''str(f"main'';
          case = "unchangedBackward";
          says = "unchangedBackward: wrote";
        };
        unchangedLaptop = {
          from = ''"laptop": False, "nixbotMetrics": None'';
          to = "";
          case = "unchangedInUse";
          says = "unchangedInUse: ";
        };
        lockedCounted = {
          from = ''props.get("LockedHint") == "yes" or '';
          to = "";
          case = "console";
          says = "console: locked: 0.0, not inf";
        };
        greeterCounted = {
          from = ''or props.get("Class") == "greeter"'';
          to = "";
          case = "console";
          says = "console: greeter: 0.0, not inf";
        };
        stepsUncounted = {
          from = "return None if builds is None else builds + items";
          to = "return builds";
          case = "nixbotWork";
          says = "nixbotWork: a step runs: 0.0, not 1.0";
        };
        reportsCounted = {
          from = ''(?!.*kind="deliver")'';
          to = "";
          case = "nixbotWork";
          says = "nixbotWork: a report waits: 1.0, not 0.0";
        };
        otherSession = {
          from = ''"show-session", session,'';
          to = ''"show-session", "7",'';
          case = "console";
          says = "console: locked: 0.0, not inf";
        };
        everySessionIdle = {
          from = ''if props.get("LockedHint") == "yes" or'';
          to = "if True or";
          case = "console";
          says = "console: inUse: inf, not 0.0";
        };
        underHold = {
          from = "if active_hold(entries, datetime.now(timezone.utc)) is not None:";
          to = "if False:";
          case = "held";
          says = "held: acted";
        };
        besideWatcher = {
          from = "if watchers != []:";
          to = "if False:";
          case = "watched";
          says = "watched: acted";
        };
        whileDeploying = {
          from = ''if deployer.get("is_deploying") or deployer.get("generation_to_deploy"):'';
          to = "if False:";
          case = "deploying";
          says = "deploying: acted";
        };
        besideActivation = {
          from = "        if activation_runs(config):";
          to = "        if False:";
          case = "activating";
          says = "activating: acted";
        };
        notDone = {
          from = ''or deployment.get("status") != "done"):'';
          to = "):";
          case = "failed";
          says = "failed: acted";
        };
        onlyDone = {
          from = ''if verdict != "confirmed" and (verdict is not None or'';
          to = ''if verdict not in (None, "confirmed") or ('';
          case = "failedUnits";
          says = "failedUnits: not finished";
        };
        everyPass = {
          from = "if any(line.get(kind) == deploy";
          to = "if False and any(line.get(kind) == deploy";
          case = "stopped";
          says = "stopped: the second pass acted";
        };
        anySystem = {
          from = "if runs != closure or (verdict";
          to = "if (verdict";
          case = "restartedInside";
          says = "restartedInside: acted";
        };
        anyVerdict = {
          from = ''if verdict != "confirmed" and (verdict is not None or'';
          to = "if verdict is None and (";
          case = "unconfirmed";
          says = "unconfirmed: acted";
        };
        anyStartUp = {
          from = " or (verdict is None and starts != closure)";
          to = "";
          case = "startsElsewhere";
          says = "startsElsewhere: acted";
        };
        confirmedReadFirst =
          let
            read = ''os.path.realpath(config["currentSystem"])'';
          in
          {
            from = [
              "        verdict = verdict_of(config, uuid)\n"
              "if ${read} != closure:"
              "if runs != closure or (verdict"
            ];
            to = [
              "        first = ${read}\n        verdict = verdict_of(config, uuid)\n"
              "if first != closure:"
              "if first != closure or (verdict"
            ];
            case = "movedBeforeVerdict";
            says = "movedBeforeVerdict: acted";
          };
        stepUnread = {
          from = "if runs != closure or (verdict";
          to = "if verdict is None and runs != closure or (verdict";
          case = "movedInStep";
          says = "movedInStep: a convergence line was appended";
        };
        stepSkipped = {
          from = "why = set_start_up(config, closure, darwin=darwin)";
          to = "why = None";
          case = "stopped";
          says = "stopped: the start-up step ran as";
        };
        shellFromPath = {
          from = ''"/bin/sh", "-c", WATCHERS'';
          to = ''"sh", "-c", WATCHERS'';
          case = "stopped";
          says = "whether a rollback watcher runs could not be read: [Errno 2] No such file or directory: 'sh'";
        };
        neverEnds = {
          from = "        if own_watcher(config, watch_id, watchers_now()[0] or []) is None:";
          to = "        if True:";
          case = "neverAccepted";
          says = "neverAccepted: the watcher was not ended";
        };
        endsLostAnswer = {
          from = ''if deployer.get("is_deploying") or watch_id in ['';
          to = "if None in [";
          case = "lostAnswer";
          says = "lostAnswer: the watcher was ended";
        };
        endsActivated = {
          from = ''if os.path.realpath(config["currentSystem"]) != running:'';
          to = "if False:";
          case = "activatedUnseen";
          says = "activatedUnseen: the watcher was ended";
        };
        endsOthers = {
          from = "if own_watcher(config, watch_id, watchers_now()[0] or []) is None:";
          to = "if not watchers_now()[0]:";
          case = "otherWatcher";
          says = "otherWatcher: the watcher was ended";
        };
        unlocked = {
          from = "        fcntl.flock(lock, fcntl.LOCK_EX)\n        try:\n            entries = read_record(read_lines(config[\"record\"]))\n        except Unreadable:\n";
          to = "        try:\n            entries = read_record(read_lines(config[\"record\"]))\n        except Unreadable:\n";
          case = "overtaken";
          says = "overtaken: the hold landed before the pass ended";
        };
      };
      machineKeyRule = import ./_machine-key-rule.nix { inherit pkgs lib; };
      # How the gate judges each row of the rule.
      keyVerdicts =
        lib.mapAttrs (_: _: "accepted") (lib.filterAttrs (_: row: row.taken) machineKeyRule.rows)
        // {
          noneInCommon = "machine-key";
          noKeyFile = "machine-key";
          emptyKeyJson = "machine-key";
          unparsedKeyFile = "machine-key-unknown";
          noIdentity = "machine-key-unknown";
          noKeyJson = "machine-key-unknown";
          keyJsonNotJson = "machine-key-unknown";
        };
      # name -> { the texts replaced; their replacements; the key case that
      # fails; what it says }.
      keyMutants =
        let
          unattributed = "if attributed is None:\n            refuse(\"needs-push\"";
          compared = "elif not set(held) & set(named):";
        in
        {
          firstIdentity = {
            from = [ "timeout=COMIN_TIMEOUT).stdout.split()\n    except FileNotFoundError" ];
            to = [ "timeout=COMIN_TIMEOUT).stdout.split()[:1]\n    except FileNotFoundError" ];
            case = "replaced";
            says = "replaced: machine-key, not accepted";
          };
          pushEnds = {
            from = [ compared ];
            to = [
              "elif not set(held) & set(named) and not any(k == \"activation\" and i and entries[i - 1][0] == \"hold\" for i, (k, _, _) in enumerate(entries)):"
            ];
            case = "pushed";
            says = "pushed: accepted, not machine-key";
          };
          # What a gate reading the key.json of its own build would compare
          # with: the one of the commit the host runs.
          ownBuild = {
            from = [ ''f"{main}:{key_json}"'' ];
            to = [ ''f"{attributed_commit(entries)}:{key_json}"'' ];
            case = "notHeld";
            says = "notHeld: accepted, not machine-key";
          };
          pathDiff = {
            from = [
              unattributed
              ''facts = {"namedKeys": named}''
            ];
            to = [
              "if attributed is None or facts.get(\"changed\"):\n            refuse(\"needs-push\""
              ''facts = {"namedKeys": named, "changed": bool(git("diff", "--name-only", attributed_commit(entries), main, "--", "sops/secrets").stdout)}''
            ];
            case = "otherFiles";
            says = "otherFiles: needs-push, not accepted";
          };
          trailerRead = {
            from = [ unattributed ];
            to = [
              "if host in str(trailers(generation[\"message\"]).get(\"needs-push\")):\n            refuse(\"needs-push\""
            ];
            case = "unattributed";
            says = "unattributed: accepted, not needs-push";
          };
          identityWritten = {
            from = [ "which holds {short(held)}\")" ];
            to = [ "which holds {open(config['keyFile']).read()}\")" ];
            case = "notHeld";
            says = "notHeld: an identity was written";
          };
          parseErrorWritten = {
            from = [ "could not be derived\")" ];
            to = [ "could not be derived: {open(config['keyFile']).read()}\")" ];
            case = "rule";
            says = "unparsedKeyFile: an identity was written";
          };
          emptyListTaken = {
            from = [ compared ];
            to = [ "elif named and not set(held) & set(named):" ];
            case = "rule";
            says = "emptyKeyJson: accepted, not machine-key";
          };
          otherFilesTaken = {
            from = [ "trees[0].stdout == trees[1].stdout if" ];
            to = [ "True if" ];
            case = "otherTree";
            says = "otherTree: accepted, not other-files";
          };
          offMainTaken = {
            from = [ "{0: True, 1: False}" ];
            to = [ "{0: True, 1: True}" ];
            case = "mainBehind";
            says = "mainBehind: accepted, not off-main";
          };
          unproposedTaken = {
            from = [ "any(main_of(m) == main for" ];
            to = [ "any(main_of(m) for" ];
            case = "proposedBehind";
            says = "proposedBehind: accepted, not unproposed";
          };
          mainsMessagesRead = {
            from = [ '', "--not", MAIN)'' ];
            to = [ ")" ];
            case = "namedOnMain";
            says = "namedOnMain: accepted, not unproposed";
          };
          unreadTaken = {
            from = [ "if facts.get(name) is None]" ];
            to = [ "if False]" ];
            case = "proposedMissing";
            says = "proposedMissing: accepted, not unproven";
          };
          # A branch not fetched yet condemns the release for good.
          behindRejected = {
            from = [ "                refuse(code, text)\n" ];
            to = [
              "                refuse(code, text)\n                result[\"append\"].append({\"host\": host, \"kind\": \"rejected\", \"rejected\": deploy, \"commit\": main, \"reason\": code})\n"
            ];
            case = "mainBehind";
            says = "mainBehind: the record changed";
          };
          # The gate itself, whose package lacks age.
          withoutAge = {
            from = [ ];
            to = [ ];
            without = [ pkgs.age ];
            case = "notHeld";
            says = "notHeld: machine-key-unknown, not accepted";
          };
          waitsTwice = {
            from = [ "if not any(kind == \"waiting\" and" ];
            to = [ "if not any(False and" ];
            case = "notHeld";
            says = "notHeld: waiting lines";
          };
          oneWaitPerCommit = {
            from = [ ''line["waiting"] == value and '' ];
            to = [ "" ];
            case = "unattributedNotHeld";
            says = "unattributedNotHeld: waiting lines";
          };
        };
      refusalMutants = {
        noPost = {
          from = [ "if post is not None:" ];
          to = [ "if False:" ];
          says = "posts over an hour, not 1";
        };
        underHour = {
          from = [ ''<= config["refusalPostAfter"]'' ];
          to = [ "<= 0" ];
          says = "posted under an hour";
        };
        repost = {
          from = [ ''if held["posted"] or (not urgent'' ];
          to = [ "if (not urgent" ];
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
          from = [ "            state = {**state, \"posted\": False}\n" ];
          to = [ "" ];
          says = "the failed post was not tried again";
        };
        laptopPosts = {
          from = [ "    if codes and codes <= LAPTOP_CODES:\n        return None, None\n" ];
          to = [ "" ];
          says = "a laptop in use posted";
        };
        otherFilesWaits = {
          from = [ "(not urgent and lasted" ];
          to = [ "(lasted" ];
          says = "other files were not posted at once";
        };
        otherFilesBehind = {
          from = [ ''(urgent or result["refusals"])[0]'' ];
          to = [ ''result["refusals"][0]'' ];
          says = "wrong post of other files";
        };
        otherFilesQuiet = {
          from = [ ''"high" if urgent else "default"'' ];
          to = [ ''"default"'' ];
          says = "wrong post of other files";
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
              self'.packages.deploy-record-append.held
              pkgs.age
              pkgs.flock
              pkgs.git
              pkgs.jq
              pkgs.procps
              pkgs.python3
            ];
            source = ../../pkgs/by-name/fleet-converge-gate/fleet_converge_gate.py;
            # For the mutants, which run beside the packaged program.
            PYTHONPATH = self'.packages.fleet-converge-gate.modules;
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

            # Programs run from here on with the PATH of the gate's unit, on
            # which systemd is a stand-in; its arming is slowed to widen the
            # window between the record's read and comin's acceptance.
            mkdir "$TMPDIR/bin"
            printf '#!/bin/sh\necho "$*" >>"$TMPDIR/systemctl-calls"\n[ "$1" = --failed ] && echo "old.service loaded failed failed Old"\n[ "$1" = list-units ] && [ -e "$TMPDIR/bus-down" ] && { cat "$TMPDIR/bus-down" >&2; exit 1; }\n[ "$1" = list-units ] && cat "$TMPDIR/watchers" 2>/dev/null\n[ "$1" = stop ] && rm -f "$TMPDIR/watchers"\nexit 0\n' >"$TMPDIR/bin/systemctl"
            printf '#!/bin/sh\necho "$*" >>"$TMPDIR/systemd-run-calls"\n[ ! -e "$TMPDIR/arm-fails" ] || exit 1\nsleep 1\n[ ! -e "$TMPDIR/comin-next.json" ] || mv "$TMPDIR/comin-next.json" "$TMPDIR/comin-state.json"\n' >"$TMPDIR/bin/systemd-run"
            chmod +x "$TMPDIR/bin/systemctl" "$TMPDIR/bin/systemd-run"
            export PATH=$TMPDIR/bin:$PATH
            export BUILDER_PATH=$PATH
            ${host.unitPath}
            unit_path "$TMPDIR/unit" ${host.pathOf "fleet-converge-gate"}
            unit=$TMPDIR/unit
            cp ${confirmStub} "$unit/grpcurl"
            packaged=$(command -v fleet-converge-gate)
            # on_unit <command>...: run with the PATH of the gate's unit alone.
            on_unit() { PATH=$unit timeout 60 "$@"; }
            for program in comin fleet-deploy-watch; do
              [ -e "$unit/$program" ] || { echo "the gate's unit has no $program"; failed=1; }
            done

            # Main commits A; B, which names another machine key for cinnabar; C,
            # which re-encrypts pyrite's stored key and changes a file only an
            # install sends; one per row of _machine-key-rule.nix, with its
            # key.json for cinnabar; and a deploy head of each. C's head carries
            # a trailer the gate does not read.
            export HOME=$TMPDIR GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
            export GIT_AUTHOR_DATE=2026-11-30T09:00:00Z GIT_COMMITTER_DATE=2026-11-30T09:00:00Z
            mkdir "$TMPDIR/keys"
            age-keygen -pq=false -o "$TMPDIR/keys/old" 2>/dev/null
            age-keygen -pq -o "$TMPDIR/keys/new" 2>/dev/null
            work=$TMPDIR/work
            git init -q -b main "$work"
            # name_key TREE FILE KEY: FILE in TREE names KEY's public half.
            name_key() {
              mkdir -p "$1/$(dirname "$2")"
              jq -n --arg key "$(age-keygen -y "$TMPDIR/keys/$3")" '[{publickey: $key, type: "age"}]' >"$1/$2"
            }
            for host in cinnabar pyrite galena; do name_key "$work" "sops/machines/$host/key.json" old; done
            mkdir -p "$work/sops/secrets" "$work/${zfsKey}"
            echo 1 | tee "$work/sops/secrets/pyrite-age.key" >"$work/${zfsKey}/secret"
            commit() { git -C "$work" add -A && git -C "$work" commit -q --allow-empty -m "$1" && git -C "$work" rev-parse HEAD; }
            # deploy_head MAIN [PARENT [TRAILER]]: a deploy commit of MAIN's tree.
            deploy_head() {
              git -C "$work" commit-tree "$1^{tree}" $([ -n "$2" ] && echo -p "$2") -p "$1" \
                -m "deploy: main $1" -m "Main: $1$([ -n "$3" ] && printf '\n%s' "$3")"
            }
            A=$(commit A)
            name_key "$work" sops/machines/cinnabar/key.json new
            B=$(commit B)
            echo 2 | tee "$work/sops/secrets/pyrite-age.key" >"$work/${zfsKey}/secret"
            C=$(commit C)
            headA=$(deploy_head "$A")
            headB=$(deploy_head "$B" "$headA")
            headC=$(deploy_head "$C" "$headB" "Needs-Push: pyrite cinnabar")
            declare -A mains heads
            head=$headC
            for row in ${toString (lib.attrNames machineKeyRule.rows)}; do
              rm -f "$work/sops/machines/cinnabar/key.json"
              [ ! -e "${machineKeyRule.files}/$row/key.json" ] || cat "${machineKeyRule.files}/$row/key.json" >"$work/sops/machines/cinnabar/key.json"
              mains[$row]=$(commit "$row")
              head=$(deploy_head "''${mains[$row]}" "$head")
              heads[$row]=$head
            done
            # The flake in a directory, whose key file names another key than
            # the one at the top.
            name_key "$work" sops/machines/cinnabar/key.json old
            name_key "$work" ${movedKeyJson} new
            D=$(commit D)
            head=$(deploy_head "$D" "$head")
            headD=$head
            git -C "$work" update-ref refs/heads/deploy "$head"
            git clone -q --bare "$work" "$TMPDIR/comin.git"
            # The branches as comin's fetch leaves them. The line of deploy
            # heads has the form of the proposals'.
            git -C "$TMPDIR/comin.git" update-ref refs/remotes/origin/main "$D"
            git -C "$TMPDIR/comin.git" update-ref refs/remotes/origin/deploy-proposed "$headD"

            # repo_case NAME HOST ATTRIBUTED HEAD: the fixture and record of
            # HOST pending deploy head HEAD, attributed to ATTRIBUTED by a
            # convergence line, or to nothing when it is empty. Its key file is
            # $TMPDIR/NAME.key.
            repo_case() {
              jq --arg repo "$TMPDIR/comin.git" --arg host "$2" --arg deploy "$4" --arg record "$TMPDIR/$1.jsonl" \
                --arg key "$TMPDIR/$1.key" --arg message "$(git -C "$work" log -1 --format=%B "$4")" \
                --arg head "$(git -C "$work" log -1 --format=%B "$4" | sed -n 's/^Main: //p')" '
                  .repository = $repo | .config.host = $host | .facts.headMain = $head | .record = $record
                  | .config.keyFile = $key | .config.keyJson = "sops/machines/" + $host + "/key.json"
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
            # verdict NAME WANT: $GATE judges the case NAME as WANT, `accepted`
            # or every refusal's code, and writes no identity.
            verdict() {
              said=$(on_unit $GATE --judge "$TMPDIR/$1.fixture.json" 2>&1) || echo "$1: the gate failed: $said"
              got=$(jq -r 'if .accept then "accepted" else [.refusals[][0]] | join(",") end' <<<"$said")
              [ "$got" = "$2" ] || echo "$1: $got, not $2"
              ! grep -q AGE-SECRET-KEY <<<"$said$(cat "$TMPDIR/$1.jsonl")" || echo "$1: an identity was written"
            }
            # waiting_for NAME MAIN VALUE...: the record gained one waiting line
            # of each VALUE for MAIN, and none else.
            waiting_for() {
              got=$(jq -r 'select(.kind == "waiting") | .host + " " + .waiting + " " + .commit + " " + .ts' "$TMPDIR/$1.jsonl")
              want=$(for value in "''${@:3}"; do echo "$(jq -r .config.host "$TMPDIR/$1.fixture.json") $value $2 ${now}"; done)
              [ "$got" = "$want" ] || echo "$1: waiting lines: $got"
            }
            unchanged() { cmp -s "$TMPDIR/$1.jsonl" "$TMPDIR/$1.start.jsonl" || echo "$1: the record changed: $(tail -n 1 "$TMPDIR/$1.jsonl")"; }

            # Refused twice, then accepted once the key is there, with no
            # deploy in between.
            notHeld() {
              cat "$TMPDIR/keys/old" >"$TMPDIR/notHeld.key"
              repo_case notHeld cinnabar "$A" "$headB"
              verdict notHeld machine-key
              verdict notHeld machine-key
              waiting_for notHeld "$B" machine-key
              for key in old new; do
                [[ $said == *"$(age-keygen -y "$TMPDIR/keys/$key" | cut -c1-16)"* ]] || echo "notHeld: the refusal does not name the $key key: $said"
              done
              cat "$TMPDIR/keys/new" >>"$TMPDIR/notHeld.key"
              verdict notHeld accepted
              waiting_for notHeld "$B" machine-key
            }
            # A push deploy after the waiting line.
            pushed() {
              cat "$TMPDIR/keys/old" >"$TMPDIR/pushed.key"
              repo_case pushed cinnabar "$A" "$headB"
              verdict pushed machine-key
              jq -c --arg commit "$A" 'if .kind == "hold" then .commit = $commit else . end' ${
                recordOf "pushed" [
                  (deployHold "2026-11-30T13:00:00.000Z" m1 // { ts = "2026-11-30T12:01:00.000Z"; })
                  (activation c2 "2026-11-30T12:02:00.000Z")
                  (release // { ts = "2026-11-30T12:03:00.000Z"; })
                ]
              } >>"$TMPDIR/pushed.jsonl"
              verdict pushed machine-key
              waiting_for pushed "$B" machine-key
            }
            replaced() {
              cat "$TMPDIR/keys/new" "$TMPDIR/keys/old" >"$TMPDIR/replaced.key"
              for head in "$headA" "$headB"; do
                repo_case replaced cinnabar "$A" "$head"
                verdict replaced accepted
                unchanged replaced
              done
            }
            otherFiles() {
              cat "$TMPDIR/keys/old" >"$TMPDIR/otherFiles.key"
              repo_case otherFiles pyrite "$A" "$headC"
              verdict otherFiles accepted
              unchanged otherFiles
            }
            # One waiting line for a missing key, and none where the keys cannot
            # be compared.
            rule() {
              while read -r row want; do
                rm -f "$TMPDIR/$row.key"
                [ ! -e "${machineKeyRule.files}/$row/key.txt" ] || cat "${machineKeyRule.files}/$row/key.txt" >"$TMPDIR/$row.key"
                repo_case "$row" cinnabar "$A" "''${heads[$row]}"
                verdict "$row" "$want"
                if [ "$want" = machine-key ]; then waiting_for "$row" "''${mains[$row]}" machine-key; else unchanged "$row"; fi
              done <<<${
                lib.escapeShellArg (
                  lib.concatStringsSep "\n" (
                    lib.mapAttrsToList (row: _: "${row} ${keyVerdicts.${row}}") machineKeyRule.rows
                  )
                )
              }
            }
            unattributed() {
              cat "$TMPDIR/keys/old" >"$TMPDIR/unattributed.key"
              for host in cinnabar galena; do
                repo_case unattributed "$host" "" "$headA"
                verdict unattributed needs-push
                verdict unattributed needs-push
                waiting_for unattributed "$A" needs-push
              done
            }
            # The key file is the one under the source's directory. A gate given
            # the path at the top refuses.
            inDirectory() {
              cat "$TMPDIR/keys/new" >"$TMPDIR/inDirectory.key"
              repo_case inDirectory cinnabar "$A" "$headD"
              verdict inDirectory machine-key
              jq '.config.keyJson = "${movedKeyJson}"' "$TMPDIR/inDirectory.fixture.json" >"$TMPDIR/inDirectory.json"
              mv "$TMPDIR/inDirectory.json" "$TMPDIR/inDirectory.fixture.json"
              verdict inDirectory accepted
            }
            # The commit already waits for a push when the key is found missing.
            unattributedNotHeld() {
              cat "$TMPDIR/keys/new" >"$TMPDIR/unattributedNotHeld.key"
              repo_case unattributedNotHeld cinnabar "" "$headB"
              verdict unattributedNotHeld needs-push
              cat "$TMPDIR/keys/old" >"$TMPDIR/unattributedNotHeld.key"
              verdict unattributedNotHeld needs-push,machine-key
              verdict unattributedNotHeld needs-push,machine-key
              waiting_for unattributedNotHeld "$B" needs-push machine-key
            }
            # proof NAME HEAD: the case NAME of HEAD, judged against a copy of
            # comin's repository, $seen, whose branches the case changes.
            proof() {
              cat "$TMPDIR/keys/new" >"$TMPDIR/$1.key"
              repo_case "$1" cinnabar "$A" "$2"
              seen=$TMPDIR/$1.git
              rm -rf "$seen"
              cp -r "$TMPDIR/comin.git" "$seen"
              jq --arg seen "$seen" '.repository = $seen' "$TMPDIR/$1.fixture.json" >"$TMPDIR/$1.json"
              mv "$TMPDIR/$1.json" "$TMPDIR/$1.fixture.json"
            }
            # B's release with a file of C's tree.
            otherTree() {
              proof otherTree "$(git -C "$work" commit-tree "$C^{tree}" -p "$headA" -p "$B" -m "deploy: main $B" -m "Main: $B")"
              git -C "$seen" fetch -q "$work" "$(jq -r .generation.deploy "$TMPDIR/otherTree.fixture.json")"
              verdict otherTree other-files
              unchanged otherTree
            }
            # behind NAME BRANCH AT WANT: BRANCH of comin's repository is at AT,
            # or missing for `-`: WANT, which writes nothing, and accepted
            # once a fetch brought the branch.
            behind() {
              proof "$1" "$headB"
              now_at=$(git -C "$seen" rev-parse "refs/remotes/origin/$2")
              if [ "$3" = - ]; then git -C "$seen" update-ref -d "refs/remotes/origin/$2"
              else git -C "$seen" update-ref "refs/remotes/origin/$2" "$3"; fi
              verdict "$1" "$4"
              unchanged "$1"
              git -C "$seen" update-ref "refs/remotes/origin/$2" "$now_at"
              verdict "$1" accepted
            }
            mainBehind() { behind mainBehind main "$A" off-main; }
            proposedBehind() { behind proposedBehind deploy-proposed "$headA" unproposed; }
            mainMissing() { behind mainMissing main - unproven; }
            proposedMissing() { behind proposedMissing deploy-proposed - unproven; }
            # A commit of main whose message names B, below the first proposal.
            namedOnMain() {
              proof namedOnMain "$headB"
              git -C "$seen" update-ref refs/remotes/origin/main "$(git -C "$seen" commit-tree "$D^{tree}" -p "$D" -m landed -m "Main: $B")"
              landed=$(git -C "$seen" rev-parse refs/remotes/origin/main)
              git -C "$seen" update-ref refs/remotes/origin/deploy-proposed \
                "$(git -C "$seen" commit-tree "$landed^{tree}" -p "$landed" -m "deploy: main $landed" -m "Main: $landed")"
              verdict namedOnMain unproposed
              unchanged namedOnMain
            }
            # B's release on a commit that is no release.
            onStray() {
              stray=$(git -C "$work" commit-tree "$C^{tree}" -p "$headA" -m stray)
              onStrayHead=$(deploy_head "$B" "$stray")
              proof onStray "$onStrayHead"
              git -C "$seen" fetch -q "$work" "$onStrayHead"
              verdict onStray accepted
              unchanged onStray
            }
            GATE=$packaged
            for case in otherTree mainBehind proposedBehind mainMissing proposedMissing namedOnMain onStray rule inDirectory notHeld pushed replaced otherFiles unattributed unattributedNotHeld; do
              "$case" >"$TMPDIR/key.log" 2>&1
              if [ -s "$TMPDIR/key.log" ]; then
                cat "$TMPDIR/key.log"
                failed=1
              fi
            done
            ${lib.concatStrings (
              lib.mapAttrsToList (name: m: ''
                cp "$source" "$TMPDIR/key-${name}.py"
                chmod +w "$TMPDIR/key-${name}.py"
                ${lib.concatStrings (
                  lib.zipListsWith (f: t: ''
                    substituteInPlace "$TMPDIR/key-${name}.py" --replace-fail ${lib.escapeShellArg f} ${lib.escapeShellArg t}
                  '') m.from m.to
                )}
                GATE="${lib.getExe pkgs.python3} $TMPDIR/key-${name}.py"
                unit=$TMPDIR/unit:${
                  lib.makeBinPath (lib.subtractLists (m.without or [ ]) self'.packages.fleet-converge-gate.tools)
                }
                ${m.case} >"$TMPDIR/key.log" 2>&1
                if grep -qF ${lib.escapeShellArg m.says} "$TMPDIR/key.log"; then
                  echo ${lib.escapeShellArg "key mutant ${name} rejected: ${m.says}"}
                else
                  echo "key mutant ${name} is not told apart on ${m.case}: $(cat "$TMPDIR/key.log")"
                  failed=1
                fi
              '') keyMutants
            )}
            unit=$TMPDIR/unit

            # waits GATE VALUE...: GATE reads a waiting line of each VALUE, and
            # of no other. The package states the values to evaluation.
            waits() {
              gate=$1
              shift
              for value in "$@" other; do
                jq -c --arg waiting "$value" '.waiting = $waiting' <<<${
                  lib.escapeShellArg (
                    builtins.toJSON {
                      host = "cinnabar";
                      kind = "waiting";
                      commit = m1;
                      ts = "2026-11-30T10:40:00.000Z";
                    }
                  )
                } | cat ${recordOf "waits" baseRecord} - >"$TMPDIR/waits.jsonl"
                jq --arg record "$TMPDIR/waits.jsonl" '.record = $record' ${fixtureOf "waits" { }} >"$TMPDIR/waits.json"
                want=true
                [ "$value" != other ] || want=false
                [ "$($gate --judge "$TMPDIR/waits.json" | jq .accept)" = "$want" ] || echo "waits: a waiting line of $value is not read as stated"
              done
            }
            stated=(${lib.escapeShellArgs self'.packages.fleet-converge-gate.waitingValues})
            waits fleet-converge-gate "''${stated[@]}" >"$TMPDIR/waits.log"
            if [ -s "$TMPDIR/waits.log" ]; then cat "$TMPDIR/waits.log"; failed=1; fi
            # waits_mutant NAME TO SAYS VALUE...: the judge's test replaced.
            waits_mutant() {
              sed "s/line\[\"waiting\"\] not in WAITING/$2/" "$source" >"$TMPDIR/$1.py"
              cmp -s "$source" "$TMPDIR/$1.py" && { echo "$1: the mutant is the gate itself"; failed=1; }
              waits "python3 $TMPDIR/$1.py" "''${@:4}" >"$TMPDIR/$1.log"
              if grep -qF "$3" "$TMPDIR/$1.log"; then echo "waits mutant $1 rejected: $3"; else echo "waits mutant $1 is not told apart"; failed=1; fi
            }
            waits_mutant statesMore 'line["waiting"] != "needs-push"' "line of machine-key is not" needs-push machine-key
            waits_mutant statesLess False "line of other is not" "''${stated[@]}"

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
            # An older hold that stands, and another watcher.
            cp ${fixtureOf "older-hold" { }} "$TMPDIR/older-hold.fixture.json"
            cat ${recordOf "older-hold" olderHoldRecord} >"$TMPDIR/older-hold.start.jsonl"
            mutant newest-hold-only older-hold $'            if ended is None or ended < ts:\n                return line\n' \
              $'            return line if ended is None or ended < ts else None\n'
            cp ${fixtureOf "other-watcher" cases.other-watcher} "$TMPDIR/other-watcher.fixture.json"
            cat ${recordOf "other-watcher" baseRecord} >"$TMPDIR/other-watcher.start.jsonl"
            mutant watcher-unread other-watcher 'elif watchers:' 'elif False:'
            cp ${fixtureOf "activating" cases.activating} "$TMPDIR/activating.fixture.json"
            cat ${recordOf "activating" baseRecord} >"$TMPDIR/activating.start.jsonl"
            mutant activation-ignored activating 'if facts.get("activating"):' 'if False:'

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
                --argjson laptop "''${5:-false}" --argjson own "''${6:-true}" '
                .record = $record | .now = $now | .config.observeOnly = $observe | .facts.ownFiles = $own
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
                  and contains("hold") and contains("root on cinnabar ends it"))' "$REFUSAL_ROOT/posts" >/dev/null 2>&1 \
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
              # Other files, beside a hold.
              rm -f "$REFUSAL_ROOT/posts"
              refusal_judge "$gate" false 2026-11-30T23:00:00.000Z "$held" false false
              [ "$(sent)" = 1 ] || echo "refusal: other files were not posted at once"
              refusal_judge "$gate" false 2026-11-30T23:05:00.000Z "$held" false false
              refusal_judge "$gate" false 2026-12-01T01:00:00.000Z "$held" false false
              [ "$(sent)" -le 1 ] || echo "refusal: other files were posted a second time"
              jq -se --arg deploy "${builtins.substring 0 12 base.generation.deploy}" 'length == 1 and (.[0]
                | any(.args[]; . == "Priority: high")
                and (.message | contains("other-files: \($deploy) has other files than its main 222222222222")))' \
                "$REFUSAL_ROOT/posts" >/dev/null 2>&1 \
                || echo "refusal: wrong post of other files: $(cat "$REFUSAL_ROOT/posts" 2>/dev/null)"
            }
            refusal_sequence fleet-converge-gate ${rendered.refusal} >"$TMPDIR/refusal.log"
            if [ -s "$TMPDIR/refusal.log" ]; then cat "$TMPDIR/refusal.log"; failed=1; fi
            # advises FILTER TEXT...: the post of a lasting refusal, of the
            # fixture changed by FILTER, contains each TEXT, what to do about it.
            cp "$REFUSAL_ROOT/fixture.json" "$REFUSAL_ROOT/idle.json"
            advises() {
              rm -f "$REFUSAL_ROOT$REFUSAL" "$REFUSAL_ROOT/posts"
              cp ${clearRecord} "$REFUSAL_ROOT/advised.jsonl"
              chmod +w "$REFUSAL_ROOT/advised.jsonl"
              for at in 2026-11-30T21:00:00.000Z 2026-11-30T22:00:01.000Z; do
                jq --arg now "$at" --arg record "$REFUSAL_ROOT/advised.jsonl" ".now = \$now | .record = \$record | .config.laptop = false | .facts.ownFiles = true | $1" \
                  "$REFUSAL_ROOT/idle.json" >"$REFUSAL_ROOT/fixture.json"
                fleet-converge-gate --judge "$REFUSAL_ROOT/fixture.json" >/dev/null
              done
              for text in "''${@:2}"; do
                jq -se --arg text "$text" 'length == 1 and (.[0].message | contains($text))' "$REFUSAL_ROOT/posts" >/dev/null \
                  || { echo "refusal: the post does not say $text: $(cat "$REFUSAL_ROOT/posts" 2>/dev/null)"; failed=1; }
              done
            }
            advises '.facts.watchers = ["fleet-deploy-watch-0123456789ab"]' \
              "to end the watcher on purpose, run as root on cinnabar: systemctl stop fleet-deploy-watch-0123456789ab;"
            advises '.facts.heldKeys = []' "just host update-ask cinnabar" "with a root key" "sops/machines/cinnabar/key.json"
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

            # The gate run whole.
            git init -q -b main "$TMPDIR/live-repo"
            name_key "$TMPDIR/live-repo" sops/machines/cinnabar/key.json old
            git -C "$TMPDIR/live-repo" add -A
            git -C "$TMPDIR/live-repo" commit -q -m live
            live_main=$(git -C "$TMPDIR/live-repo" rev-parse HEAD)
            live_head=$(git -C "$TMPDIR/live-repo" commit-tree "$live_main^{tree}" -p "$live_main" -m "deploy: main $live_main" -m "Main: $live_main")
            git -C "$TMPDIR/live-repo" update-ref refs/remotes/origin/main "$live_main"
            git -C "$TMPDIR/live-repo" update-ref refs/remotes/origin/deploy-proposed "$live_head"
            jq --arg repo "$TMPDIR/live-repo" --arg head "$live_head" --arg message "deploy: main $live_main

            Main: $live_main" '
                .builder.repository_path = $repo
                | .store.generations[0].source.git.selected_commit_msg = $message
                | .store.generations[0].source.git.selected_commit_id = $head
                | .fetcher.git_repository_status.remotes[0].main.commit_msg = $message
              ' ${cominState} >"$TMPDIR/comin-state.json"
            cp "$TMPDIR/comin-state.json" "$TMPDIR/comin-first.json"
            # The live host runs one system and starts from another.
            mkdir -p "$TMPDIR/live/verdicts" "$TMPDIR/live/running-system" "$TMPDIR/live/start-up-system"
            ln -s running-system "$TMPDIR/live/running"
            ln -s start-up-system "$TMPDIR/live/profile"
            cp "$TMPDIR/keys/old" "$TMPDIR/live/key.txt"
            live() {
              rm -f "$TMPDIR/watchers" "$TMPDIR/systemd-run-calls" "$TMPDIR/systemctl-calls"
              rm -f "$TMPDIR/events" "$TMPDIR/status-reads" "$TMPDIR/race" "$TMPDIR/append-on-accept" "$TMPDIR/starts-after" "$TMPDIR/hang-recheck" "$TMPDIR/submit-after" "$TMPDIR/after-build.json" "$TMPDIR/arm/failed.json"
              echo ${lib.escapeShellArg (builtins.toJSON (activation c1 "2026-11-29T07:59:00Z"))} >"$TMPDIR/live.jsonl"
              jq -c --arg commit "$live_main" '.commit = $commit' <<<${lib.escapeShellArg (builtins.toJSON converged)} >>"$TMPDIR/live.jsonl"
              jq --arg record "$TMPDIR/live.jsonl" --arg failed "$TMPDIR/arm/failed.json" --arg after "$TMPDIR/after-build.json" --arg live "$TMPDIR/live" \
                'map_values(if type == "string" then sub("^LIVE"; $live) else . end) | .record = $record | .failedAtArm = $failed | .afterBuild = $after' ${liveConfig} >"$TMPDIR/live.json"
            }

            # A hold whose append holds the lock as the gate starts.
            live
            ( flock -x 9; sleep 1; echo ${lib.escapeShellArg activeHold} >>"$TMPDIR/live.jsonl" ) 9>>"$TMPDIR/live.jsonl.lock" &
            sleep 0.3
            said=$(FLEET_CONVERGE_GATE_CONFIG=$TMPDIR/live.json on_unit "$packaged")
            wait
            if [ -e "$TMPDIR/events" ] || [[ $said != *"refused: hold"* ]]; then
              echo "live, hold appended as the gate starts: $said; events: $(cat "$TMPDIR/events" 2>/dev/null)"
              failed=1
            fi

            # A hold appended while the gate accepts.
            live
            touch "$TMPDIR/race"
            said=$(FLEET_CONVERGE_GATE_CONFIG=$TMPDIR/live.json on_unit "$packaged")
            for _ in $(seq 100); do grep -q hold "$TMPDIR/events" 2>/dev/null && break; sleep 0.1; done
            if [ "$(tr '\n' ' ' <"$TMPDIR/events")" != "accept started hold " ] || [[ $said != *accepted* ]]; then
              echo "live, hold appended while the gate accepts: $said; events: $(tr '\n' ' ' <"$TMPDIR/events")"
              failed=1
            fi
            # What it found when it armed the watcher.
            jq -e --arg running "$TMPDIR/live/running-system" '. == {"id": "u1", "running": $running, "units": ["old.service"]}' "$TMPDIR/arm/failed.json" >/dev/null \
              || { echo "live: the arm's failed units: $(cat "$TMPDIR/arm/failed.json" 2>/dev/null)"; failed=1; }
            # Both systems, each read from its own link.
            armed="--quiet --collect --unit fleet-deploy-watch-u1 -E FLEET_DEPLOY_WATCH_RUNNING=$TMPDIR/live/running-system -E FLEET_DEPLOY_WATCH_STARTUP=$TMPDIR/live/start-up-system fleet-deploy-watch u1 60 30 "
            [[ $(cat "$TMPDIR/systemd-run-calls") == "$armed{"* ]] && [ "$(wc -l <"$TMPDIR/systemd-run-calls")" = 1 ] \
              || { echo "live: the watcher was armed as: $(cat "$TMPDIR/systemd-run-calls")"; failed=1; }
            ! grep -q '^stop' "$TMPDIR/systemctl-calls" || { echo "live: the arm stopped a watcher: $(cat "$TMPDIR/systemctl-calls")"; failed=1; }

            # Another deploy's watcher runs: refused, nothing armed or stopped.
            live
            echo "fleet-deploy-watch-0123456789ab.service loaded active running fleet-deploy-watch" >"$TMPDIR/watchers"
            said=$(FLEET_CONVERGE_GATE_CONFIG=$TMPDIR/live.json on_unit "$packaged")
            if [[ $said != *"refused: watcher"* ]] || [ -e "$TMPDIR/events" ] || [ -e "$TMPDIR/systemd-run-calls" ] || grep -q '^stop' "$TMPDIR/systemctl-calls"; then
              echo "live, another watcher runs: $said; armed: $(cat "$TMPDIR/systemd-run-calls" 2>/dev/null); systemctl: $(cat "$TMPDIR/systemctl-calls")"
              failed=1
            fi

            # The watcher does not start: nothing accepted, nothing of it
            # kept, and one line says so.
            live
            touch "$TMPDIR/arm-fails"
            said=$(FLEET_CONVERGE_GATE_CONFIG=$TMPDIR/live.json on_unit "$packaged" 2>&1)
            status=$?
            rm "$TMPDIR/arm-fails"
            if [ "$status" != 0 ] || [ -e "$TMPDIR/events" ] || [ -e "$TMPDIR/arm/failed.json" ] || [[ $said == *Traceback* ]] \
              || [ "$(grep -c "generation u-1 refused: no-watcher: the rollback watcher did not start (exit status 1)" <<<"$said")" != 1 ]; then
              echo "live, the watcher does not start: exit $status: $said; events: $(cat "$TMPDIR/events" 2>/dev/null)"
              failed=1
            fi

            # Another activation holds its lock: refused at once, nothing armed.
            # Once it ended, its lock file stays and is free.
            live
            flock -x "$TMPDIR/live/activation.lock" sleep 60 &
            holder=$!
            for _ in $(seq 100); do flock -n "$TMPDIR/live/activation.lock" true || break; sleep 0.1; done
            said=$(FLEET_CONVERGE_GATE_CONFIG=$TMPDIR/live.json on_unit "$packaged")
            if [[ $said != *"refused: activating"* ]] || [ -e "$TMPDIR/events" ] || [ -e "$TMPDIR/systemd-run-calls" ]; then
              echo "live, another activation runs: $said"
              failed=1
            fi
            pkill -P "$holder"
            wait "$holder" || true
            said=$(FLEET_CONVERGE_GATE_CONFIG=$TMPDIR/live.json on_unit "$packaged")
            [[ $said == *accepted* ]] || { echo "live, the other activation ended: $said"; failed=1; }

            # This generation's own, left by an acceptance without an answer,
            # is stopped and armed anew.
            live
            echo "fleet-deploy-watch-u1.service loaded active running fleet-deploy-watch" >"$TMPDIR/watchers"
            said=$(FLEET_CONVERGE_GATE_CONFIG=$TMPDIR/live.json on_unit "$packaged")
            if [[ $said != *accepted* ]] || [ "$(grep '^stop' "$TMPDIR/systemctl-calls")" != "stop fleet-deploy-watch-u1" ] || [ ! -e "$TMPDIR/systemd-run-calls" ]; then
              echo "live, its own watcher runs: $said; systemctl: $(cat "$TMPDIR/systemctl-calls")"
              failed=1
            fi

            # replaced GATE...: another release becomes pending while the gate
            # arms the watcher of the one it judged; says what is wrong.
            replaced() {
              live
              cp "$TMPDIR/comin-first.json" "$TMPDIR/comin-state.json"
              jq '.store.generations += [.store.generations[0] | .uuid = "u-2"] | .deploy_confirmer.submitted = "u-2"' "$TMPDIR/comin-first.json" >"$TMPDIR/comin-next.json"
              said=$(FLEET_CONVERGE_GATE_CONFIG=$TMPDIR/live.json PATH=$unit:$PATH timeout 60 "$@")
              [ ! -e "$TMPDIR/events" ] || echo "a release the gate did not judge was accepted: $said; events: $(tr '\n' ' ' <"$TMPDIR/events")"
              [ "$(cut -d ' ' -f 4 "$TMPDIR/systemd-run-calls")" = fleet-deploy-watch-u1 ] || echo "armed: $(cat "$TMPDIR/systemd-run-calls")"
              [ "$(grep '^stop' "$TMPDIR/systemctl-calls")" = "stop fleet-deploy-watch-u1" ] || echo "the watcher of the release not taken stays: $(cat "$TMPDIR/systemctl-calls")"
              [[ $said == *"comin did not take generation u-1, since another one is pending by now"* ]] || echo "the log does not say it: $said"
              [ "$(wc -l <"$TMPDIR/live.jsonl")" = 2 ] || echo "the record gained a line: $(tail -n 1 "$TMPDIR/live.jsonl")"
              if [ -e "$TMPDIR/clear-fails" ]; then
                [[ $said == *"comin keeps the confirmation of generation u-1, since clearing it failed"* ]] || echo "the failed clearing is not logged: $said"
              else
                jq -e '.deploy_confirmer | .confirmed == "" and .submitted == "u-2"' "$TMPDIR/comin-state.json" >/dev/null || echo "comin's confirmer is left with $(jq -c .deploy_confirmer "$TMPDIR/comin-state.json")"
              fi
            }
            # A clearing that fails changes nothing else.
            touch "$TMPDIR/clear-fails"
            wrong=$(replaced "$packaged")
            rm "$TMPDIR/clear-fails"
            # The next run judges and accepts the release that arrived.
            wrong+=$(replaced "$packaged")
            rm -f "$TMPDIR/systemd-run-calls"
            said=$(FLEET_CONVERGE_GATE_CONFIG=$TMPDIR/live.json on_unit "$packaged")
            if [ "$(tr '\n' ' ' <"$TMPDIR/events")" != "accept started " ] || [ "$(cut -d ' ' -f 4 "$TMPDIR/systemd-run-calls")" != fleet-deploy-watch-u2 ]; then
              wrong+=" the next run: $said; events: $(cat "$TMPDIR/events" 2>/dev/null)"
            fi
            [ -z "$wrong" ] || { echo "live, another release arrives at the arming: $wrong"; failed=1; }
            # replaced_mutant NAME FROM TO SAYS.
            replaced_mutant() {
              python3 -c '
            import sys
            text = open(sys.argv[1]).read()
            open(sys.argv[2], "w").write(text.replace(sys.argv[3], sys.argv[4]))
            ' "$source" "$TMPDIR/$1.py" "$2" "$3"
              cmp -s "$source" "$TMPDIR/$1.py" && { echo "$1: the mutant is the gate itself"; failed=1; }
              said=$(replaced "$(command -v python3)" "$TMPDIR/$1.py")
              if grep -qF "$4" <<<"$said"; then echo "acceptance mutant $1 rejected: $4"; else echo "acceptance mutant $1 is not told apart: $said"; failed=1; fi
            }
            replaced_mutant whatIsPending 'confirm(generation["uuid"])' 'confirm(pending_generation(comin_state(config))["uuid"])' \
              "a release the gate did not judge was accepted"
            replaced_mutant keepsWatcher $'        disarm(config, watch_id)\n        try:' '        try:' "the watcher of the release not taken stays"
            replaced_mutant keepsConfirmation 'confirm("")' 'pass' "comin's confirmer is left with"
            cp "$TMPDIR/comin-first.json" "$TMPDIR/comin-state.json"

            # The gate keeps the lock until comin shows the accepted
            # generation started, two polls after the acceptance, and then
            # lets a waiting append through.
            live
            touch "$TMPDIR/append-on-accept"
            echo 2 >"$TMPDIR/starts-after"
            said=$(FLEET_CONVERGE_GATE_CONFIG=$TMPDIR/live.json on_unit "$packaged")
            for _ in $(seq 100); do grep -q hold "$TMPDIR/events" 2>/dev/null && break; sleep 0.1; done
            if [ "$(tr '\n' ' ' <"$TMPDIR/events")" != "accept started hold " ] || [ "$(wc -l <"$TMPDIR/status-reads")" != 6 ] \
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
            said=$(FLEET_CONVERGE_GATE_CONFIG=$TMPDIR/live-timeout.json on_unit "$packaged")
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
            said=$(FLEET_CONVERGE_GATE_CONFIG=$TMPDIR/live-hang.json on_unit "$packaged")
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
            said=$(FLEET_CONVERGE_GATE_CONFIG=$TMPDIR/live.json on_unit "$packaged")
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
            said=$(COMIN_PHASE=build COMIN_STATUS=built COMIN_GENERATION=u-1 FLEET_CONVERGE_GATE_CONFIG=$TMPDIR/build.json on_unit "$packaged") \
              || { echo "build hand-off: the gate failed: $said"; failed=1; }
            took=$(($(date +%s) - started))
            if [ "$took" -ge 4 ] || [ "$(cat "$TMPDIR/systemctl-calls" 2>/dev/null)" != "start --no-block fleet-converge-gate.service" ] \
              || [ -e "$TMPDIR/status-reads" ] || ! jq -e '. == {"uuid": "u-1"}' "$TMPDIR/after-build.json" >/dev/null; then
              echo "build hand-off: took $took s; $said; systemctl: $(cat "$TMPDIR/systemctl-calls" 2>/dev/null); note: $(cat "$TMPDIR/after-build.json" 2>/dev/null)"
              failed=1
            fi

            # The started run reads comin until it shows the handed generation
            # submitted, two reads after the finishing pass's, then judges and accepts it within
            # seconds, not at the end of submitWait; the note is consumed.
            echo 3 >"$TMPDIR/submit-after"
            started=$(date +%s)
            said=$(FLEET_CONVERGE_GATE_CONFIG=$TMPDIR/live.json on_unit "$packaged")
            took=$(($(date +%s) - started))
            if [ "$took" -ge 10 ] || [ "$(tr '\n' ' ' <"$TMPDIR/events")" != "accept started " ] || [ "$(wc -l <"$TMPDIR/status-reads")" -lt 5 ] \
              || [[ $said != *accepted* ]] || [ -e "$TMPDIR/after-build.json" ]; then
              echo "after the build, submitted on the third read: took $took s; $said; events: $(tr '\n' ' ' <"$TMPDIR/events" 2>/dev/null); status reads: $(wc -l <"$TMPDIR/status-reads")"
              failed=1
            fi

            # A failed build submits nothing: the post-build run hands nothing
            # and starts nothing.
            live
            rm -f "$TMPDIR/systemctl-calls"
            said=$(COMIN_PHASE=build COMIN_STATUS=failed COMIN_GENERATION=u-1 FLEET_CONVERGE_GATE_CONFIG=$TMPDIR/build.json on_unit "$packaged") \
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
            said=$(FLEET_CONVERGE_GATE_CONFIG=$TMPDIR/never.json on_unit "$packaged")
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
            said=$(FLEET_CONVERGE_GATE_CONFIG=$TMPDIR/idle.json on_unit "$packaged")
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
            printf '#!/bin/sh\necho "$FLEET_DEPLOY_WATCH_RUNNING $FLEET_DEPLOY_WATCH_STARTUP $*" >"$TMPDIR/darwin/armed"\n' >"$TMPDIR/darwin/watch"
            rm -f "$TMPDIR/watchers"
            chmod +x "$TMPDIR/darwin/launchctl" "$TMPDIR/darwin/watch"
            jq -n --arg d "$TMPDIR/darwin" --arg live "$TMPDIR/live" '{currentSystem: ($live + "/running"), profile: ($live + "/profile"), verdicts: $live, failedAtArm: ($d + "/run/failed-at-arm.json"), watchCommand: ($d + "/watch")}' >"$TMPDIR/darwin/config.json"
            # A Mac that restarted while its release was watched is returned,
            # once: not while a watcher runs, a hold stands or comin deploys,
            # nor after a verdict, which removes the file.
            cat >"$TMPDIR/darwin/unsettled.py" <<'EOF'
            import importlib.util, json, os, sys
            from datetime import datetime, timedelta, timezone

            spec = importlib.util.spec_from_file_location("gate", sys.argv[1])
            gate = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(gate)
            d = sys.argv[2]
            calls = []
            gate.subprocess.run = lambda argv, **_: calls.append(argv)
            config = {"host": "argentum", "unsettled": d + "/unsettled", "verdicts": d, "record": d + "/record",
                      "profile": d + "/old", "currentSystem": d + "/old", "watchCommand": "watch"}

            def case(name, returns, stays, unsettled=True, verdict=None, watchers=(), held=False, deploying=False, current="old", since=float("inf")):
                calls.clear()
                for f in ("unsettled", "u1.verdict", "record"):
                    if os.path.exists(f"{d}/{f}"):
                        os.remove(f"{d}/{f}")
                if unsettled:
                    open(d + "/unsettled", "w").write("u1 /release")
                if verdict:
                    open(d + "/u1.verdict", "w").write(verdict + "\n")
                if held:
                    until = gate.format_ts(datetime.now(timezone.utc) + timedelta(hours=1))
                    open(d + "/record", "w").write(json.dumps({"host": "argentum", "kind": "hold", "hold": "0123456789ab", "by": "ada",
                                                               "commit": "c", "until": until, "ts": until}) + "\n")
                gate.started_at = lambda: since
                gate.watchers_now = lambda: (list(watchers), None)
                gate.comin_state = lambda _: {"deployer": {"is_deploying": deploying}}
                gate.return_after_restart({**config, "currentSystem": f"{d}/{current}"})
                got = (calls == [["watch", "--return", "u1", "/release"]], os.path.exists(d + "/unsettled"))
                if got != (returns, stays):
                    print(f"darwin restart: {name}: returned and kept the file: {got}, not {(returns, stays)}")
                    sys.exit(1)

            case("nothing armed", False, False, unsettled=False)
            case("restarted", True, True)
            case("no restart, the release never ran", False, False, since=0)
            case("no restart, the release runs", True, True, current="new", since=0)
            case("watched", False, True, watchers=["system/watch"])
            case("held", False, True, held=True)
            case("deploying", False, True, deploying=True)
            case("rejected", False, False, verdict="rejected")
            case("confirmed", False, False, verdict="confirmed")
            case("confirmed, start-up step missing", False, True, verdict="confirmed", current="new")
            EOF
            mkdir -p "$TMPDIR/darwin/restart/old" "$TMPDIR/darwin/restart/new"
            PYTHONPATH=${self'.packages.fleet-converge-gate.modules} python3 "$TMPDIR/darwin/unsettled.py" "$source" "$TMPDIR/darwin/restart" || failed=1

            # darwin_arm SOURCE: the arm step of SOURCE, as on darwin.
            darwin_arm() {
              rm -f "$TMPDIR/darwin/run/failed-at-arm.json" "$TMPDIR/darwin/armed"
              PATH=$TMPDIR/darwin:$PATH python3 -c '
            import importlib.util, json, sys
            spec = importlib.util.spec_from_file_location("gate", sys.argv[1])
            gate = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(gate)
            gate.arm(json.load(open(sys.argv[2])), "u1", ["u1", "7200", "300", "{}"], "/release", darwin=True)
            ' "$1" "$TMPDIR/darwin/config.json"
            }
            snapshot='del(.running) == {"id": "u1", "jobs": {"org.nixos.broken": "78"}}'
            darwin_arm "$source" || { echo "darwin arm: the arm step failed"; failed=1; }
            jq -e "$snapshot" "$TMPDIR/darwin/run/failed-at-arm.json" >/dev/null \
              || { echo "darwin arm: the arm's failed jobs: $(cat "$TMPDIR/darwin/run/failed-at-arm.json" 2>/dev/null)"; failed=1; }
            [ "$(cat "$TMPDIR/darwin/armed" 2>/dev/null)" = "$TMPDIR/live/running-system $TMPDIR/live/start-up-system --arm u1 7200 300 {}" ] \
              || { echo "darwin arm: the watcher was not armed as the launchd job with both systems: $(cat "$TMPDIR/darwin/armed")"; failed=1; }
            # A watcher that does not start leaves neither file.
            cat >"$TMPDIR/darwin/unarmed.py" <<'EOF'
            import importlib.util, json, os, sys

            spec = importlib.util.spec_from_file_location("gate", sys.argv[1])
            gate = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(gate)
            d = sys.argv[2]
            config = {**json.load(open(d + "/config.json")), "unsettled": d + "/run/unsettled"}
            for watch, why in ((d + "/fails", "exit status 64"), (d + "/absent", "No such file")):
                try:
                    gate.arm({**config, "watchCommand": watch}, "u1", ["u1", "7200", "300", "{}"], "/release", darwin=True)
                    sys.exit(f"darwin arm: {watch} counts as started")
                except gate.NotArmed as e:
                    if why not in str(e):
                        sys.exit(f"darwin arm: {watch}: {e}")
                left = [f for f in (config["failedAtArm"], config["unsettled"]) if os.path.exists(f)]
                if left:
                    sys.exit(f"darwin arm: a watcher that did not start leaves {left}")
            EOF
            printf '#!/bin/sh\nexit 64\n' >"$TMPDIR/darwin/fails"
            chmod +x "$TMPDIR/darwin/fails"
            PATH=$TMPDIR/darwin:$PATH PYTHONPATH=${self'.packages.fleet-converge-gate.modules} python3 "$TMPDIR/darwin/unarmed.py" "$source" "$TMPDIR/darwin" || failed=1

            # The post of a watcher that does not start. Whole judgements of an
            # acceptable generation, with the arm step of each system.
            cat >"$TMPDIR/darwin/unarmed-post.py" <<'EOF'
            import importlib.util, json, os, sys
            from datetime import datetime, timedelta, timezone

            spec = importlib.util.spec_from_file_location("gate", sys.argv[1])
            gate = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(gate)
            d = sys.argv[2]
            os.makedirs(d + "/post", exist_ok=True)
            os.environ["PATH"] = f"{d}/post:{os.environ['PATH']}"
            refusal = d + "/post/refusal.json"
            generation = {"uuid": "u-1", "deploy": "d" * 40, "message": "deploy: main " + "a" * 40 + "\n\nMain: " + "a" * 40}
            posts, confirmed, refusals = [], [], []
            gate.comin_state = lambda *_, **__: {}
            gate.pending_generation = lambda _: generation
            gate.host_facts = lambda *_: {}
            gate.activation_runs = lambda _: False
            gate.return_after_restart = gate.end_leftover_watcher = gate.finish_confirmation = lambda _: None
            gate.watchers_now = lambda: ([], None)
            gate.failed_now = lambda _: {}
            gate.confirm = confirmed.append
            gate.await_deployment_start = lambda *_: True
            gate.send_post = lambda _, title, message, priority: posts.append((title, message, priority))
            gate.decide = lambda *_: {"accept": not refusals, "refusals": list(refusals), "append": [], "log": [], "watchers": []}

            def program(name, status):
                with open(f"{d}/post/{name}", "w") as f:
                    f.write(f"#!/bin/sh\nexit {status}\n")
                os.chmod(f"{d}/post/{name}", 0o755)

            def judged(starts, minutes=0):
                """One judgement, MINUTES after the last."""
                if minutes and os.path.exists(refusal):
                    held = json.load(open(refusal))
                    held["since"] = gate.format_ts(gate.parse_ts(held["since"]) - timedelta(minutes=minutes))
                    json.dump(held, open(refusal, "w"))
                for name in ("systemd-run", "watch"):
                    program(name, 0 if starts else 64)
                gate.judge_once(config, None)

            def expect(what, got, wanted):
                if got != wanted:
                    sys.exit(f"{system}: {what}: {got}, not {wanted}")

            for system in ("darwin", "nixos"):
                gate.arm.__defaults__ = (system == "darwin",)
                config = {**json.load(open(d + "/config.json")), "host": "fixture", "record": d + "/post/record", "activationWait": 7200, "confirmWindow": 300,
                          "failedAtArm": d + "/post/failed.json", "refusal": refusal, "refusalPostAfter": 3600, "post": "", "watchCommand": "watch",
                          "keyFile": "k", "keyJson": "j", **({"unsettled": d + "/post/unsettled"} if system == "darwin" else {})}
                # One try that fails and the next that succeeds.
                judged(False)
                judged(True, 90)
                expect("posts after one failed try", (len(posts), len(confirmed), os.path.exists(refusal)), (0, 1, False))
                # An hour of failed tries.
                judged(False)
                judged(False, 30)
                expect("posts within the hour", len(posts), 0)
                judged(False, 31)
                expect("posts after the hour", len(posts), 1)
                title, message, priority = posts[0]
                expect("the post", (title, priority, "no-watcher: the rollback watcher did not start (exit status 64)" in message, "every 5 minutes" in message),
                       ("fixture refuses main " + "a" * 12, "default", True, True))
                judged(False, 90)
                expect("posts of the same failure", len(posts), 1)
                judged(True)
                # A hold that was refused, and posted, for longer.
                refusals.append(("hold", "held"))
                judged(True)
                judged(True, 61)
                refusals.clear()
                judged(False)
                expect("posts at the first failed try after a hold", len(posts), 2)
                judged(False, 61)
                expect("posts after a hold and an hour", len(posts), 3)
                judged(True)
                posts.clear()
                confirmed.clear()
            EOF
            PYTHONPATH=${self'.packages.fleet-converge-gate.modules} python3 "$TMPDIR/darwin/unarmed-post.py" "$source" "$TMPDIR/darwin" >"$TMPDIR/unarmed-post.log" \
              || { cat "$TMPDIR/unarmed-post.log"; failed=1; }
            # Without the refusal, or without its own hour.
            for mutant in 's/"accept": False, "refusals": \[refusal\]/"accept": True/' 's/ or (not_armed and not held.get("notArmed"))//'; do
              sed "$mutant" "$source" >"$TMPDIR/darwin/mutant.py"
              if cmp -s "$source" "$TMPDIR/darwin/mutant.py"; then
                echo "watcher post: the mutant is the gate itself: $mutant"
                failed=1
              elif PYTHONPATH=${self'.packages.fleet-converge-gate.modules} python3 "$TMPDIR/darwin/unarmed-post.py" "$TMPDIR/darwin/mutant.py" "$TMPDIR/darwin" >/dev/null 2>&1; then
                echo "watcher post: a mutant passes: $mutant"
                failed=1
              fi
            done

            sed 's/parts\[0\] == "-" and //' "$source" >"$TMPDIR/darwin/mutant.py"
            if cmp -s "$source" "$TMPDIR/darwin/mutant.py"; then
              echo "darwin arm: the mutant is the gate itself"
              failed=1
            elif darwin_arm "$TMPDIR/darwin/mutant.py" && jq -e "$snapshot" "$TMPDIR/darwin/run/failed-at-arm.json" >/dev/null; then
              echo "darwin arm: a mutant recording running jobs passes"
              failed=1
            fi

            # The finishing pass. A host under $F whose comin last deployed the
            # release `new`, confirmed, and whose hook was stopped before the
            # start-up step; $F/events holds that step's commands.
            cat >"$TMPDIR/bin/nix-env" <<'EOF'
            #!${pkgs.runtimeShell}
            [ "$1 $3" = "-p --set" ] || exit 1
            ln -sfn "$4" "$2-9-link"
            ln -sfn "$(basename "$2")-9-link" "$2"
            echo profile >>"$F/events"
            EOF
            cat >"$TMPDIR/bin/comin-finish" <<'EOF'
            #!${pkgs.runtimeShell}
            PATH=$BUILDER_PATH
            if [ -e "$F/overtake" ]; then
              hold=$(cat "$F/overtake")
              rm "$F/overtake"
              (deploy-record-append --file "$F/record.jsonl" "$hold" && echo hold >>"$F/events") </dev/null >/dev/null 2>&1 &
              sleep 1
            fi
            cat "$F/state.json"
            EOF
            chmod +x "$TMPDIR/bin/nix-env" "$TMPDIR/bin/comin-finish"
            finishable() {
              F=$(mktemp -d "$TMPDIR/finish-XXXXXX")
              export F
              mkdir -p "$F/sys/old/bin" "$F/sys/new/bin" "$F/verdicts" "$F/run"
              cat >"$F/sys/new/bin/switch-to-configuration" <<'EOF'
            #!${pkgs.runtimeShell}
            echo "$1" >>"$F/events"
            [ ! -e "$F/boot-fails" ] || { echo "no space left on /boot"; exit 1; }
            EOF
              chmod +x "$F/sys/new/bin/switch-to-configuration"
              ln -s "$F/sys/new" "$F/current"
              ln -s "$F/sys/old" "$F/system-8-link"
              ln -s system-8-link "$F/system"
              printf 'confirmed\n\n' >"$F/verdicts/u9.verdict"
              cp "$TMPDIR/live.jsonl" "$F/record.jsonl"
              rm -f "$TMPDIR/watchers"
              printf '{"command":"%s","tokenFile":"/fixture/token","topic":"fleet-alerts"}\n' ${postRecorder} >"$F/post.json"
              jq -n --arg out "$F/sys/new" --arg deploy ${deploy} --arg message ${lib.escapeShellArg (message "")} '
                {deployer: {is_deploying: false, generation_to_deploy: null, deployment: {status: "done", generation: {uuid: "u-9",
                  out_path: $out, source: {git: {selected_commit_id: $deploy, selected_commit_msg: $message}}}}}}' >"$F/state.json"
              jq -n --arg f "$F" --arg comin "$TMPDIR/bin/comin-finish" '{host: "cinnabar", observeOnly: false, record: ($f + "/record.jsonl"),
                cominCommand: $comin, afterBuild: ($f + "/after"), currentSystem: ($f + "/current"), profile: ($f + "/system"),
                failedAtArm: ($f + "/failed.json"),
                log: ($f + "/gate.log"), verdicts: ($f + "/verdicts"), startUpTimeout: 10, startUpGrace: 5, activationLock: ($f + "/activation.lock"), startUpPosted: ($f + "/run/posted"), post: ($f + "/post.json")}' >"$F/config.json"
            }
            edit_state() { jq "$1" "$F/state.json" >"$F/state.new" && mv "$F/state.new" "$F/state.json"; }
            pass() { FLEET_CONVERGE_GATE_CONFIG=$F/config.json on_unit $GATE >>"$F/log" 2>&1 || echo "$1: the gate failed: $(cat "$F/log")"; }
            events() { cat "$F/events" 2>/dev/null | paste -s -d ' ' -; }
            finished() { grep -c '"kind":"converged","converged":"${deploy}"' "$F/record.jsonl" || true; }
            nothing() {
              pass "$1"
              [ -z "$(events)" ] && [ "$(finished)" = 0 ] || echo "$1: acted: $(events); $(tail -n 1 "$F/record.jsonl")"
            }
            stopped() {
              finishable
              pass stopped
              [ "$(events)" = "profile boot" ] || echo "stopped: the start-up step ran as: $(events); $(cat "$F/log")"
              jq -e --arg c "$F/sys/new" 'select(.kind == "converged" and .converged == "${deploy}")
                | .host == "cinnabar" and .commit == "${m2}" and .closure == $c and .generation == "9"' "$F/record.jsonl" >/dev/null \
                || echo "stopped: no convergence line: $(tail -n 1 "$F/record.jsonl"); $(cat "$F/log")"
              pass stopped
              [ "$(events)" = "profile boot" ] && [ "$(finished)" = 1 ] || echo "stopped: the second pass acted: $(events); $(finished) lines"
            }
            restarted() {
              finishable
              rm "$F/verdicts/"*
              ln -sfn "$F/sys/new" "$F/system-8-link"
              pass restarted
              [ -z "$(events)" ] && [ "$(finished)" = 1 ] || echo "restarted: $(events); $(finished) lines; $(cat "$F/log")"
            }
            restartedInside() {
              finishable
              rm "$F/verdicts/"*
              ln -sfn "$F/sys/new" "$F/system-8-link"
              ln -sfn "$F/sys/old" "$F/current"
              nothing restartedInside
            }
            startsElsewhere() { finishable; rm "$F/verdicts/"*; nothing startsElsewhere; }
            # Without a verdict nothing shows that a failed deployment was
            # confirmed, though the host runs it and starts from it.
            failed() {
              finishable
              rm "$F/verdicts/"*
              ln -sfn "$F/sys/new" "$F/system-8-link"
              edit_state '.deployer.deployment.status = "failed"'
              nothing failed
            }
            # Units failed in the switch, recovered, and the release was
            # confirmed; comin keeps the deployment as failed.
            failedUnits() {
              finishable
              edit_state '.deployer.deployment.status = "failed"'
              pass failedUnits
              [ "$(events)" = "profile boot" ] && [ "$(finished)" = 1 ] || echo "failedUnits: not finished: $(events); $(finished) lines; $(cat "$F/log")"
            }
            rejected() {
              finishable
              echo '{"host":"cinnabar","kind":"rejected","rejected":"${deploy}","commit":"${m2}","reason":"x","ts":"2026-11-30T11:00:00.000Z"}' >>"$F/record.jsonl"
              nothing rejected
            }
            unconfirmed() {
              finishable
              printf 'unconfirmed\n\n' >"$F/verdicts/u9.verdict"
              ln -sfn "$F/sys/new" "$F/system-8-link"
              nothing unconfirmed
            }
            # An activation ends after the watcher and the activation were read:
            # the verdict is a pipe, whose writer moves the system once the
            # gate opens it.
            movedBeforeVerdict() {
              finishable
              rm "$F/verdicts/u9.verdict"
              mkfifo "$F/verdicts/u9.verdict"
              timeout 30 ${pkgs.runtimeShell} -c 'exec >"$F/verdicts/u9.verdict"; ln -sfn "$F/sys/old" "$F/current"; echo confirmed' &
              nothing movedBeforeVerdict
              wait $!
              [ "$(readlink "$F/current")" = "$F/sys/old" ] || echo "movedBeforeVerdict: the system was not moved"
            }
            # The system changes while the start-up step runs.
            movedInStep() {
              finishable
              echo 'ln -sfn "$F/sys/old" "$F/current"' >>"$F/sys/new/bin/switch-to-configuration"
              pass movedInStep
              [ "$(events)" = "profile boot" ] || echo "movedInStep: the start-up step ran as: $(events); $(cat "$F/log")"
              [ "$(finished)" = 0 ] || echo "movedInStep: a convergence line was appended"
            }
            held() { finishable; echo ${lib.escapeShellArg activeHold} >>"$F/record.jsonl"; nothing held; }
            watched() {
              finishable
              echo "fleet-deploy-watch-0123456789ab.service loaded active running fleet-deploy-watch" >"$TMPDIR/watchers"
              nothing watched
              rm "$TMPDIR/watchers"
            }
            deploying() {
              finishable
              edit_state '.deployer.is_deploying = true'
              nothing deploying
              finishable
              edit_state '.deployer.generation_to_deploy = {uuid: "u-10"}'
              nothing deploying
            }
            activating() {
              finishable
              exec 8>"$F/activation.lock"
              flock -x 8
              nothing activating
              exec 8>&-
            }
            # A hold appended after the pass read the record.
            overtaken() {
              finishable
              echo ${
                lib.escapeShellArg (
                  builtins.toJSON (removeAttrs (deployHold "2099-01-01T00:00:00.000Z" m1) [ "ts" ])
                )
              } >"$F/overtake"
              pass overtaken
              for _ in $(seq 100); do grep -q hold "$F/events" && break; sleep 0.1; done
              [ "$(events)" = "profile boot hold" ] && [ "$(tail -n 1 "$F/record.jsonl" | jq -r .kind)" = hold ] \
                || echo "overtaken: the hold landed before the pass ended: $(events); $(tail -n 2 "$F/record.jsonl")"
            }
            # The release after comin's last one leaves the system as it is:
            # the last release names A and has its line, and the one built
            # after it names B.
            unchangedAfter() {
              finishable
              mkdir -p "$F/sys/other"
              rm "$F/verdicts/"*
              ln -sfn "$F/sys/new" "$F/system-8-link"
              cat "$TMPDIR/keys/old" "$TMPDIR/keys/new" >"$F/key"
              jq --arg F "$F" '.keyFile = ($F + "/key") | .keyJson = "sops/machines/cinnabar/key.json"' "$F/config.json" >"$F/config.new"
              mv "$F/config.new" "$F/config.json"
              release_state "$headA" "$headB"
              jq -nc --arg deploy "$headA" --arg commit "$A" --arg closure "$F/sys/new" '{host: "cinnabar", kind: "converged",
                converged: $deploy, commit: $commit, closure: $closure, ts: "2026-11-30T11:00:00.000Z"}' >>"$F/record.jsonl"
              cp "$F/record.jsonl" "$F/before.jsonl"
            }
            # release_state LAST BUILT: comin deployed the head LAST and built BUILT.
            release_state() {
              jq -n --arg out "$F/sys/new" --arg repo "$TMPDIR/comin.git" --arg last "$1" --arg built "$2" \
                --arg lastMessage "$(git -C "$work" log -1 --format=%B "$1")" --arg builtMessage "$(git -C "$work" log -1 --format=%B "$2")" '
                def generation($uuid; $deploy; $message): {uuid: $uuid, out_path: $out, build_status: "built",
                  source: {git: {selected_commit_id: $deploy, selected_commit_msg: $message}}};
                {builder: {repository_path: $repo, generation: generation("u-10"; $built; $builtMessage)},
                  deploy_confirmer: {submitted: ""},
                  deployer: {is_deploying: false, generation_to_deploy: null,
                    deployment: {status: "done", generation: generation("u-9"; $last; $lastMessage)}}}' >"$F/state.json"
            }
            # The record gained nothing.
            writes_nothing() {
              pass "$1"
              cmp -s "$F/record.jsonl" "$F/before.jsonl" || echo "$1: wrote $(tail -n 1 "$F/record.jsonl")"
              [ -z "$(events)" ] || echo "$1: acted: $(events)"
            }
            unchangedLine() {
              [ "$(wc -l <"$F/record.jsonl")" = "$(($(wc -l <"$F/before.jsonl") + 1))" ] && tail -n 1 "$F/record.jsonl" \
                | jq -e --arg d "$headB" --arg m "$B" --arg c "$F/sys/new" '.kind == "converged" and .converged == $d and .commit == $m
                    and .closure == $c and .activated == false and .generation == "8" and .host == "cinnabar"' >/dev/null
            }
            unchangedRelease() {
              unchangedAfter
              pass unchangedRelease
              unchangedLine || echo "unchangedRelease: no line says that nothing was activated: $(tail -n 1 "$F/record.jsonl"); $(cat "$F/log")"
              pass unchangedRelease
              pass unchangedRelease
              [ "$(wc -l <"$F/record.jsonl")" = "$(($(wc -l <"$F/before.jsonl") + 1))" ] || echo "unchangedRelease: the second pass wrote $(tail -n 1 "$F/record.jsonl")"
              [ -z "$(events)" ] || echo "unchangedRelease: acted: $(events)"
            }
            unchangedUnderHold() {
              unchangedAfter
              echo ${lib.escapeShellArg activeHold} >>"$F/record.jsonl"
              cp "$F/record.jsonl" "$F/before.jsonl"
              writes_nothing unchangedUnderHold
            }
            unchangedBesideWatcher() {
              unchangedAfter
              echo "fleet-deploy-watch-0123456789ab.service loaded active running fleet-deploy-watch" >"$TMPDIR/watchers"
              writes_nothing unchangedBesideWatcher
              rm "$TMPDIR/watchers"
            }
            unchangedBesideActivation() {
              unchangedAfter
              exec 8>"$F/activation.lock"
              flock -x 8
              writes_nothing unchangedBesideActivation
              exec 8>&-
            }
            # A rejection of the commit the unchanged release names.
            unchangedRejectedRelease() {
              unchangedAfter
              jq -nc --arg deploy "$headC" --arg commit "$B" '{host: "cinnabar", kind: "rejected", rejected: $deploy, commit: $commit,
                reason: "x", ts: "2026-11-30T11:01:00.000Z"}' >>"$F/record.jsonl"
              cp "$F/record.jsonl" "$F/before.jsonl"
              writes_nothing unchangedRejectedRelease
            }
            # comin's last deployment was rejected without a change of system.
            unchangedAfterRejection() {
              unchangedAfter
              sed -i '$d' "$F/record.jsonl"
              jq -nc --arg deploy "$headA" --arg commit "$A" --arg first "$(git -C "$work" rev-parse "$A")" '
                {host: "cinnabar", kind: "converged", converged: "${deploy}", commit: $first, closure: "/nix/store/x", ts: "2026-11-30T10:59:00.000Z"},
                {host: "cinnabar", kind: "rejected", rejected: $deploy, commit: $commit, reason: "x", ts: "2026-11-30T11:00:00.000Z"}' >>"$F/record.jsonl"
              cp "$F/record.jsonl" "$F/before.jsonl"
              writes_nothing unchangedAfterRejection
            }
            unchangedBeforeDone() {
              for state in '.deployer.deployment.status = "running"' '.deployer.generation_to_deploy = {uuid: "u-10"}'; do
                unchangedAfter
                edit_state "$state"
                writes_nothing unchangedBeforeDone
              done
            }
            # comin's last deployment stayed failed and was confirmed.
            unchangedAfterFailedUnits() {
              unchangedAfter
              edit_state '.deployer.deployment.status = "failed"'
              pass unchangedAfterFailedUnits
              unchangedLine || echo "unchangedAfterFailedUnits: no line: $(tail -n 1 "$F/record.jsonl"); $(cat "$F/log")"
            }
            # comin deployed again a release that had converged, its switch
            # failed and it was rejected; the system returned to is the same.
            rejectedAgain() {
              unchangedAfter
              edit_state '.deployer.deployment.status = "failed"'
              printf 'rejected\n\n' >"$F/verdicts/u9.verdict"
            }
            unchangedRejectedAgain() {
              rejectedAgain
              rm "$F/verdicts/"*
              jq -nc --arg deploy "$headA" --arg commit "$A" '{host: "cinnabar", kind: "rejected", rejected: $deploy,
                commit: $commit, reason: "x", ts: "2026-11-30T11:02:00.000Z"}' >>"$F/record.jsonl"
              cp "$F/record.jsonl" "$F/before.jsonl"
              writes_nothing unchangedRejectedAgain
            }
            # The watcher writes its verdict before the rejected line.
            unchangedBeforeTheRejectedLine() { rejectedAgain; writes_nothing unchangedBeforeTheRejectedLine; }
            unchangedUnbuilt() { unchangedAfter; edit_state '.builder.generation.build_status = "failed"'; writes_nothing unchangedUnbuilt; }
            changedRelease() { unchangedAfter; edit_state '.builder.generation.out_path += "er"'; writes_nothing changedRelease; }
            # A push deploy moved the host since: said once for each release.
            unchangedNotRunning() {
              unchangedAfter
              ln -sfn "$F/sys/old" "$F/current"
              for round in "first $headB $B" "second $headC $C"; do
                read -r name deploy main <<<"$round"
                release_state "$headA" "$deploy"
                writes_nothing unchangedNotRunning
                writes_nothing unchangedNotRunning
                times=$(grep -cF "comin does not deploy ''${deploy:0:12} (main ''${main:0:12}): it deployed that system last, $F/sys/new, but the host runs $F/sys/old" "$F/gate.log" 2>/dev/null || true)
                [ "$times" = 1 ] || echo "unchangedNotRunning: logged ''${times:-0} times for the $name release"
              done
            }
            # An activation ends after the watcher and before the systems are
            # read: the key file is read between the two.
            movedBetweenReads() {
              unchangedAfter
              printf '#!%s\nln -sfn "%s/sys/old" "%s/current"\nexec %s "$@"\n' ${pkgs.runtimeShell} "$F" "$F" ${lib.getExe' pkgs.age "age-keygen"} >"$TMPDIR/unit-finish/age-keygen"
              chmod +x "$TMPDIR/unit-finish/age-keygen"
              writes_nothing movedBetweenReads
              [ "$(readlink "$F/current")" = "$F/sys/old" ] || echo "movedBetweenReads: the system was not moved"
              rm "$TMPDIR/unit-finish/age-keygen"
            }
            unchangedNotStartedFrom() { unchangedAfter; ln -sfn "$F/sys/old" "$F/system-8-link"; writes_nothing unchangedNotStartedFrom; }
            # The release names a machine key the host lacks: it waits, once.
            unchangedNotHeld() {
              unchangedAfter
              cat "$TMPDIR/keys/old" >"$F/key"
              pass unchangedNotHeld
              pass unchangedNotHeld
              [ "$(tail -n +"$(($(wc -l <"$F/before.jsonl") + 1))" "$F/record.jsonl" | jq -r '.kind + " " + (.waiting // "")')" = "waiting machine-key" ] \
                || echo "unchangedNotHeld: wrote $(tail -n 1 "$F/record.jsonl")"
            }
            # A person deployed a newer commit with the same system since.
            unchangedBackward() {
              unchangedAfter
              jq -nc --arg commit "$C" --arg closure "$F/sys/new" '{host: "cinnabar", kind: "converged", converged: "${deploy}",
                commit: $commit, closure: $closure, ts: "2026-11-30T11:01:00.000Z"}' >>"$F/record.jsonl"
              cp "$F/record.jsonl" "$F/before.jsonl"
              writes_nothing unchangedBackward
            }
            # Nothing is activated, so neither a person at the console nor a
            # build keeps the line away.
            unchangedInUse() {
              unchangedAfter
              jq '.laptop = true | .idleSeconds = 1800 | .nixbotMetrics = "http://127.0.0.1:9/metrics"' "$F/config.json" >"$F/config.new"
              mv "$F/config.new" "$F/config.json"
              pass unchangedInUse
              unchangedLine || echo "unchangedInUse: no line: $(cat "$F/log")"
            }
            # What the console's session tells: name, its properties, the
            # seconds idle_seconds answers.
            console() {
              # Session 6 is the seat's active one; any other, an ssh login or
              # the user's manager, has no seat and is not locked.
              cat >"$TMPDIR/bin/loginctl" <<EOF
            #!${pkgs.runtimeShell}
            case "\$1 \$2" in
              "show-seat seat0") echo 6 ;;
              "show-session 6") cat "$TMPDIR/session" ;;
              *) printf '%s\n' Type=tty Class=user LockedHint=no IdleHint=no IdleSinceHintMonotonic=0 ;;
            esac
            EOF
              chmod +x "$TMPDIR/bin/loginctl"
              read_console() {
                printf '%s\n' "''${@:3}" >"$TMPDIR/session"
                got=$(PYTHONPATH=${self'.packages.fleet-converge-gate.modules} PATH=$TMPDIR/bin:$PATH ${lib.getExe pkgs.python3} -c '
            import importlib.util, sys
            spec = importlib.util.spec_from_file_location("gate", sys.argv[1])
            gate = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(gate)
            print(gate.idle_seconds(False))
            ' "$consoleGate")
                [ "$got" = "$2" ] || echo "console: $1: $got, not $2"
              }
              consoleGate=$source
              [ "$GATE" = "$packaged" ] || consoleGate=''${GATE##* }
              read_console inUse 0.0 IdleHint=no IdleSinceHintMonotonic=0 LockedHint=no Class=user
              read_console locked inf Type=wayland IdleHint=no IdleSinceHintMonotonic=0 LockedHint=yes Class=user
              read_console greeter inf IdleHint=no IdleSinceHintMonotonic=0 LockedHint=no Class=greeter
              rm "$TMPDIR/bin/loginctl"
            }
            # What nixbot's metrics tell: name, the answer, the metrics' lines.
            nixbotWork() {
              workGate=$source
              [ "$GATE" = "$packaged" ] || workGate=''${GATE##* }
              read_work() {
                got=$(printf '%s\n' "''${@:3}" | PYTHONPATH=${self'.packages.fleet-converge-gate.modules} ${lib.getExe pkgs.python3} -c '
            import importlib.util, sys
            spec = importlib.util.spec_from_file_location("gate", sys.argv[1])
            gate = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(gate)
            print(gate.nixbot_work(sys.stdin.read()))
            ' "$workGate")
                [ "$got" = "$2" ] || echo "nixbotWork: $1: $got, not $2"
              }
              ended='nixbot_work_queue{kind="effect",status="done"} 67048'
              read_work idle 0.0 "nixbot_queue_depth 0" "$ended" 'nixbot_work_queue{kind="change",status="failed"} 1'
              read_work "a build runs" 2.0 "nixbot_queue_depth 2" "$ended"
              read_work "a step runs" 1.0 "nixbot_queue_depth 0" "$ended" 'nixbot_work_queue{kind="effect",status="running"} 1'
              read_work "a merge waits for its steps" 1.0 'nixbot_work_queue{kind="change",status="pending"} 1' "nixbot_queue_depth 0"
              read_work "a report waits" 0.0 "nixbot_queue_depth 0" 'nixbot_work_queue{kind="deliver",status="pending"} 1'
              read_work "no metrics" None "<html>Bad Gateway</html>"
            }
            # The step fails twice, posted once, and then succeeds.
            stepFails() {
              finishable
              export REFUSAL_ROOT=$F
              touch "$F/boot-fails"
              pass stepFails
              pass stepFails
              [ "$(finished)" = 0 ] || echo "stepFails: a convergence line was appended"
              [ "$(jq -s length "$F/posts" 2>/dev/null)" = 1 ] || echo "stepFails: posts: $(cat "$F/posts" 2>/dev/null); $(cat "$F/log")"
              jq -e 'any(.args[]; . == "Priority: high") and (.message | contains("cinnabar") and contains("no space left on /boot"))' "$F/posts" >/dev/null \
                || echo "stepFails: wrong post: $(cat "$F/posts" 2>/dev/null)"
              rm "$F/boot-fails"
              pass stepFails
              [ "$(finished)" = 1 ] || echo "stepFails: the third pass did not finish it: $(cat "$F/log")"
            }
            # A watcher the gate armed for generation u-10, in a record with a
            # hold, under which it does nothing else.
            leftover() {
              finishable
              echo ${lib.escapeShellArg activeHold} >>"$F/record.jsonl"
              jq -n --arg running "$F/sys/new" '{id: "u10", running: $running, units: []}' >"$F/failed.json"
              echo "fleet-deploy-watch-''${1:-u10}.service loaded active running fleet-deploy-watch" >"$TMPDIR/watchers"
              rm -f "$TMPDIR/systemctl-calls"
            }
            stays() {
              pass "$1"
              ! grep -q '^stop' "$TMPDIR/systemctl-calls" || echo "$1: the watcher was ended: $(cat "$F/log")"
              rm -f "$TMPDIR/watchers"
            }
            neverAccepted() {
              leftover
              pass neverAccepted
              [ "$(grep '^stop' "$TMPDIR/systemctl-calls")" = "stop fleet-deploy-watch-u10" ] || echo "neverAccepted: the watcher was not ended: $(cat "$F/log")"
              rm -f "$TMPDIR/watchers"
            }
            # The acceptance's answer was lost: comin is about to deploy the
            # release, deploys it, or has.
            lostAnswer() {
              leftover
              edit_state '.deployer.generation_to_deploy = {uuid: "u-10"}'
              stays lostAnswer
              leftover
              edit_state '.deployer.is_deploying = true'
              stays lostAnswer
              leftover
              edit_state '.deployer.deployment.generation.uuid = "u-10"'
              stays lostAnswer
            }
            # comin was cut off after it activated the release, and shows the
            # deployment before it.
            activatedUnseen() { leftover; ln -sfn "$F/sys/old" "$F/current"; stays activatedUnseen; }
            otherWatcher() { leftover 0123456789ab; stays otherWatcher; }
            # The shell itself, or what it runs, cannot be used: nothing is
            # done, and the log says why.
            unread() {
              finishable
              echo "Failed to connect to bus" >"$TMPDIR/bus-down"
              nothing unread
              grep -q 'whether a rollback watcher runs could not be read: .*Failed to connect to bus' "$F/log" || echo "unread: the cause is not logged: $(cat "$F/log")"
              rm "$TMPDIR/bus-down"
            }
            live
            unit_path "$TMPDIR/unit-finish" ${host.pathOf "fleet-converge-gate"}
            unit=$TMPDIR/unit-finish
            GATE=$packaged
            for case in movedBeforeVerdict movedInStep unread neverAccepted lostAnswer activatedUnseen otherWatcher stopped restarted restartedInside startsElsewhere failed failedUnits rejected unconfirmed held watched deploying activating overtaken stepFails unchangedRelease unchangedUnderHold unchangedBesideWatcher unchangedBesideActivation unchangedRejectedRelease unchangedAfterRejection unchangedBeforeDone unchangedAfterFailedUnits unchangedRejectedAgain unchangedBeforeTheRejectedLine unchangedUnbuilt changedRelease unchangedNotRunning movedBetweenReads unchangedNotStartedFrom unchangedNotHeld unchangedBackward unchangedInUse console nixbotWork; do
              "$case" >"$TMPDIR/finish.log" 2>&1
              if [ -s "$TMPDIR/finish.log" ]; then
                cat "$TMPDIR/finish.log"
                failed=1
              fi
            done
            # The mutants run without the package's wrapper, which adds these.
            unit=$unit:${lib.makeBinPath self'.packages.fleet-converge-gate.tools}
            ${lib.concatStrings (
              lib.mapAttrsToList (name: m: ''
                cp "$source" "$TMPDIR/finish-${name}.py"
                chmod +w "$TMPDIR/finish-${name}.py"
                ${lib.concatStrings (
                  lib.zipListsWith (f: t: ''
                    substituteInPlace "$TMPDIR/finish-${name}.py" --replace-fail ${lib.escapeShellArg f} ${lib.escapeShellArg t}
                  '') (lib.toList m.from) (lib.toList m.to)
                )}
                GATE="${lib.getExe pkgs.python3} $TMPDIR/finish-${name}.py"
                ${m.case} >"$TMPDIR/finish.log" 2>&1
                if grep -qF ${lib.escapeShellArg m.says} "$TMPDIR/finish.log"; then
                  echo ${lib.escapeShellArg "finishing mutant ${name} rejected: ${m.says}"}
                else
                  echo "finishing mutant ${name} is not told apart on ${m.case}: $(cat "$TMPDIR/finish.log")"
                  failed=1
                fi
              '') finishMutants
            )}

            [ "$failed" = 0 ]
            touch $out
          '';
    };
}
