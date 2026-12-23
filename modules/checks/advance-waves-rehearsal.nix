# checks.x86_64-linux.advance-waves-rehearsal: pkgs/by-name/advance-waves run
# as built against a local bare repository whose deploy commits were signed
# with a throwaway key in a derivation of their own, over the real wave plan
# with fixture observations, then each mutant below, built from the program's
# source with one rule removed, which must fail at least one case. It reaches
# no forge or store and holds no private key.
{ config, lib, ... }:
let
  inherit (config.flake.lib) advanceWavesConfigOf;
  inherit (config.flake.lib.fleetConvergence) principal waves hosts;
  source = builtins.readFile ../../pkgs/by-name/advance-waves/advance_waves.py;
  # name -> [ from to ]: each removes the rule its name says.
  mutants = {
    no-soak = [
      ''>= config["soakSeconds"] for c, ts''
      ">= 0 for c, ts"
    ];
    no-halt = [
      "if c == commit})"
      "if False})"
    ];
    waits-for-observers = [
      ''waited = [h for h in source_wave["hosts"] if h in config["converging"]]''
      ''waited = list(source_wave["hosts"])''
    ];
    no-skip = [
      "silent = [h for h in waited if"
      "silent = [h for h in [] if"
    ];
    backwards = [
      "if commit == target:"
      "if False:"
    ];
    off-line-ref-walked = [
      ''raise Refusal(f"{branch} {target[:12]} is not on {source_branch}'s first-parent line; a person must move {branch}")''
      "return found"
    ];
    missing-report-as-silent = [
      ''if h in config["converging"] and h not in reporting})''
      ''if h in config["converging"] and h not in reporting and False})''
    ];
    stale-observations = [
      ''if age > config["maxAgeSeconds"]:''
      "if False:"
    ];
    settled-unread = [
      "require_current(config, observations, now)\n"
      "if len(set(remote_heads(remote, *(w[\"branch\"] for w in waves)).values())) == 1:\n        return\n    require_current(config, observations, now)\n"
    ];
    future-observations = [
      ''if -age > config["clockSkewSeconds"]:''
      "if False:"
    ];
    silent-rejecter-skipped = [
      "required = sorted(set(needed) | set(rejecters))"
      "required = sorted(set(needed))"
    ];
    empty-wave-holds = [
      "if not unsoaked:"
      "if waited and not unsoaked:"
    ];
    no-verify = [
      "require_verified(moved, "
      "require_verified(heads[branch] or moved, "
    ];
    tip-only = [
      "for commit, main in ahead:"
      "for commit, main in ahead[:1]:"
    ];
  };
  branchSource = builtins.readFile ../../pkgs/by-name/advance-deploy/deploy_branch.py;
  # The same, for rules in the git steps it shares with advance-deploy.
  branchMutants = {
    push-forced = [
      ''git("push", "--quiet", "--atomic"''
      ''git("push", "--quiet", "--force", "--atomic"''
    ];
    push-not-atomic = [
      ''git("push", "--quiet", "--atomic"''
      ''git("push", "--quiet"''
    ];
  };
  mutate =
    source: name:
    { from, to }:
    assert lib.assertMsg (lib.hasInfix from source)
      "advance-waves-rehearsal: mutant ${name} no longer matches the program";
    builtins.replaceStrings [ from ] [ to ] source;
  allConverging = builtins.toJSON (advanceWavesConfigOf hosts);
  serversOnly = builtins.toJSON (advanceWavesConfigOf [
    "cinnabar"
    "magnetite"
    "pyrite"
  ]);
  argentumObserving = builtins.toJSON (advanceWavesConfigOf (lib.remove "argentum" hosts));
in
{
  perSystem =
    {
      pkgs,
      self',
      system,
      ...
    }:
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        advance-waves-rehearsal = {
          class = "medium";
          measured = false;
        };
      };
      checks.advance-waves-rehearsal =
        let
          # Runs $OVERTAKE, another run's push, right before the program's own.
          overtaken = pkgs.writeShellScriptBin "git" ''
            if [ "$1" = push ] && [ -x "''${OVERTAKE-}" ]; then env -u GIT_DIR "$OVERTAKE"; fi
            exec ${lib.getExe pkgs.git} "$@"
          '';
          programs = {
            real = self'.packages.advance-waves.override { git = overtaken; };
          }
          // lib.mapAttrs (
            name: pair:
            self'.packages.advance-waves.override {
              git = overtaken;
              advance-deploy = self'.packages.advance-deploy.override {
                branchText = mutate branchSource name {
                  from = lib.elemAt pair 0;
                  to = lib.elemAt pair 1;
                };
              };
            }
          ) branchMutants
          // lib.mapAttrs (
            name: pair:
            # The mutated text, not a file written by a derivation: nixbot
            # evaluates without import from derivation.
            self'.packages.advance-waves.override {
              git = overtaken;
              programText = mutate source name {
                from = lib.elemAt pair 0;
                to = lib.elemAt pair 1;
              };
            }
          ) mutants;
          # The signed deploy commits, made with a throwaway key that stays
          # behind: the rehearsal's own directory holds no private key.
          deployCommits =
            pkgs.runCommand "advance-waves-deploy-commits"
              {
                nativeBuildInputs = [
                  pkgs.git
                  pkgs.openssh
                ];
              }
              ''
                export HOME=$TMPDIR GIT_CONFIG_NOSYSTEM=1 GIT_PAGER=cat
                export GIT_AUTHOR_NAME=rehearsal GIT_AUTHOR_EMAIL=rehearsal@example.invalid
                export GIT_COMMITTER_NAME=rehearsal GIT_COMMITTER_EMAIL=rehearsal@example.invalid
                git config --global init.defaultBranch main
                cd "$TMPDIR"
                ssh-keygen -q -t ed25519 -N "" -C deploy -f deploy-key
                printf '%s namespaces="git" %s\n' ${principal} "$(cat deploy-key.pub)" >allowed

                git init -q --template= --bare origin.git
                git -C origin.git config uploadpack.allowFilter true
                git -C origin.git config uploadpack.allowAnySHA1InWant true
                remote=file://$TMPDIR/origin.git
                git init -q work
                main_commit() {
                  echo "$1" >work/README
                  git -C work add -A
                  git -C work commit -qm "$1"
                  git -C work push -q "$remote" HEAD:main
                  git -C work rev-parse HEAD
                }
                # deploy_commit MAIN [PARENT] [KEY]: a deploy commit of MAIN's
                # tree naming it, signed with KEY (default the deploy key; "none"
                # unsigned).
                deploy_commit() {
                  local args=() key=''${3:-deploy-key}
                  [ "$key" = none ] || args=(-c gpg.format=ssh -c user.signingkey="$TMPDIR/$key" commit-tree -S)
                  [ "$key" != none ] || args=(commit-tree)
                  git -C origin.git "''${args[@]}" "$1^{tree}" ''${2:+-p "$2"} -p "$1" \
                    -m "$(printf 'deploy: main %s\n\nMain: %s\n' "$1" "$1")"
                }
                c1=$(main_commit c1); c2=$(main_commit c2); c3=$(main_commit c3); c4=$(main_commit c4)
                d1=$(deploy_commit "$c1"); d2=$(deploy_commit "$c2" "$d1")
                d3=$(deploy_commit "$c3" "$d2"); d4=$(deploy_commit "$c4" "$d3")
                unsigned=$(deploy_commit "$c4" "$d3" none)
                beside=$(deploy_commit "$c3" "$d1")
                mkdir $out
                for id in c1 c2 c3 c4 d1 d2 d3 d4 unsigned beside; do
                  echo "$id=''${!id}" >>$out/ids
                  git -C origin.git update-ref "refs/kept/$id" "''${!id}"
                done
                cp -r origin.git allowed $out/
              '';
        in
        assert lib.assertMsg
          (
            waves == [
              [
                "argentum"
                "pyrite"
              ]
              [ "cinnabar" ]
              [ "rosegold" ]
              [ "magnetite" ]
            ]
          )
          "advance-waves-rehearsal: its cases are written for the wave plan pyrite and argentum, cinnabar, rosegold, magnetite";
        pkgs.runCommand "advance-waves-rehearsal"
          {
            nativeBuildInputs = [
              pkgs.git
              pkgs.openssh
              pkgs.jq
            ];
            inherit allConverging argentumObserving serversOnly;
            passAsFile = [
              "allConverging"
              "argentumObserving"
              "serversOnly"
            ];
          }
          ''
            export HOME=$TMPDIR GIT_CONFIG_NOSYSTEM=1 GIT_PAGER=cat
            export GIT_AUTHOR_NAME=rehearsal GIT_AUTHOR_EMAIL=rehearsal@example.invalid
            export GIT_COMMITTER_NAME=rehearsal GIT_COMMITTER_EMAIL=rehearsal@example.invalid
            git config --global init.defaultBranch main
            cd "$TMPDIR"
            cp "$allConvergingPath" all.json
            cp "$argentumObservingPath" observing.json
            cp "$serversOnlyPath" servers.json

            cp ${deployCommits}/allowed allowed
            : >allowed-none
            cp -r ${deployCommits}/origin.git origin.git
            chmod -R u+w origin.git
            remote=file://$TMPDIR/origin.git
            source ${deployCommits}/ids
            if grep -rlE 'PRIVATE[ ]KEY' "$TMPDIR"; then
              echo "a private key is in the rehearsal's directory"
              exit 1
            fi

            now=2026-12-04T12:00:00Z
            now_s=$(date -u -d "$now" +%s)
            ago() { date -u -d "@$((now_s - $1))" +%Y-%m-%dT%H:%M:%S.000Z; }
            h=3600
            # obs: reset the observations, taken a minute ago; conv HOST
            # DEPLOY MAIN AGO, rej HOST DEPLOY MAIN AGO and seen HOST
            # AGO|never add to them.
            obs() { jq -n --arg t "$(ago 60)" '{asOf: $t, records: [], reporting: {}}' >obs.json; }
            add() { jq "$@" obs.json >obs.next && mv obs.next obs.json; }
            conv() { add --arg h "$1" --arg d "$2" --arg m "$3" --arg t "$(ago "$4")" \
              '.records += [{host: $h, kind: "converged", converged: $d, commit: $m, closure: "/nix/store/x", ts: $t}]'; }
            rej() { add --arg h "$1" --arg d "$2" --arg m "$3" --arg t "$(ago "$4")" \
              '.records += [{host: $h, kind: "rejected", rejected: $d, commit: $m, reason: "unit failed", ts: $t}]'; }
            seen() {
              if [ "$2" = never ]; then add --arg h "$1" '.reporting[$h] = null'
              else add --arg h "$1" --arg t "$(ago "$2")" '.reporting[$h] = $t'; fi
            }
            everyone_seen() { for host in argentum pyrite cinnabar rosegold magnetite; do seen "$host" 60; done; }
            # state DEPLOY W2 W3 W4: the remote's branches, "-" for none.
            branches=(deploy deploy-wave-2 deploy-wave-3 deploy-wave-4)
            state() {
              local i=0 rev
              for rev in "$@"; do
                if [ "$rev" = - ]; then git -C origin.git update-ref -d "refs/heads/''${branches[$i]}" 2>/dev/null || true
                else git -C origin.git update-ref "refs/heads/''${branches[$i]}" "$rev"; fi
                i=$((i + 1))
              done
            }
            refs() { for b in "''${branches[@]}"; do git -C origin.git rev-parse -q --verify "refs/heads/$b" || echo -; done | tr '\n' ' '; }

            # expect CASE STATUS "W2 W3 W4" TEXT [CONFIG] [ALLOWED]: run the
            # program over obs.json; the status, the wave branches after the
            # run and a text in its output must match.
            expect() {
              local status=0 said want
              said=$("$prog" --remote "$remote" --allowed-signers "$TMPDIR/''${6:-allowed}" \
                --config "$TMPDIR/''${5:-all.json}" --observations "$TMPDIR/obs.json" --now "$now" 2>&1) || status=$?
              want="$(git -C origin.git rev-parse -q --verify refs/heads/deploy || echo -) $3 "
              if [ "$status" != "$2" ] || [ "$(refs)" != "$want" ] || [[ $said != *"$4"* ]]; then
                echo "$1: status $status (want $2), branches $(refs)(want $want): $said"
                failed=$((failed + 1))
              fi
            }

            cases() {
              failed=0
              obs; conv pyrite "$d1" "$c1" $((3 * h)); conv argentum "$d1" "$c1" $((3 * h)); everyone_seen
              state "$d1" - - -
              expect no-signer 1 "- - -" "names no signer" all.json allowed-none
              state - - - -
              expect no-deploy 0 "- - -" "deploy does not exist"

              obs; conv pyrite "$d1" "$c1" $((3 * h)); everyone_seen; seen argentum $((25 * h))
              state "$d1" - - -
              expect laptop-asleep 0 "$d1 - -" "skipping argentum"
              obs; everyone_seen; seen argentum $((25 * h)); seen pyrite never
              state "$d1" - - -
              expect wave-silent 0 "$d1 - -" "skipping pyrite"

              obs; conv pyrite "$d1" "$c1" $((3 * h)); everyone_seen
              state "$d1" - - -
              expect observing 0 "$d1 - -" "moved" observing.json
              state "$d1" - - -
              expect observing-control 0 "- - -" "waits for argentum"

              obs; conv pyrite "$d1" "$c1" $((3 * h - 7201)); conv argentum "$d1" "$c1" $((3 * h)); everyone_seen
              state "$d1" - - -
              expect soak-short 0 "- - -" "waits for pyrite"
              obs; conv pyrite "$d1" "$c1" 7200; conv argentum "$d1" "$c1" $((3 * h)); everyone_seen
              state "$d1" - - -
              expect soak-reached 0 "$d1 - -" "moved"

              obs; everyone_seen
              for host in argentum pyrite; do conv "$host" "$d3" "$c3" $((3 * h)); done
              for host in cinnabar rosegold; do conv "$host" "$d2" "$c2" $((5 * h)); done
              rej pyrite "$d3" "$c3" $((2 * h))
              state "$d3" "$d2" "$d2" "$d2"
              expect halt 0 "$d2 $d2 $d2" "deploy-wave-2 halted at ''${d3:0:12}"

              obs; everyone_seen
              for host in argentum pyrite; do conv "$host" "$d2" "$c2" $((5 * h)); done
              conv cinnabar "$d2" "$c2" $((3 * h)); rej cinnabar "$d2" "$c2" $((2 * h))
              state "$d2" "$d2" "$d1" "$d1"
              expect halt-later-wave 0 "$d2 $d1 $d1" "deploy-wave-3 halted"

              obs; everyone_seen
              for host in argentum pyrite; do conv "$host" "$d4" "$c4" $((3 * h)); done
              rej pyrite "$d3" "$c3" $((5 * h))
              state "$d4" "$d2" "$d2" "$d2"
              expect fixed-after-halt 0 "$d4 $d2 $d2" "deploy-wave-2 moved to ''${d4:0:12}"

              obs; everyone_seen
              for host in argentum pyrite; do conv "$host" "$d2" "$c2" $((4 * h)); conv "$host" "$d3" "$c3" $h; done
              state "$d3" "$d1" "$d1" "$d1"
              expect older-candidate 0 "$d2 $d1 $d1" "deploy-wave-2 moved to ''${d2:0:12}"

              obs; everyone_seen
              for host in argentum pyrite cinnabar; do conv "$host" "$d2" "$c2" $((3 * h)); done
              state "$d2" "$d2" "$d1" "$d1"
              expect magnetite-waits 0 "$d2 $d2 $d1" "waits for rosegold"
              conv rosegold "$d2" "$c2" $((3 * h))
              state "$d2" "$d1" "$d1" "$d1"
              expect cascade 0 "$d2 $d2 $d2" "deploy-wave-4 moved"

              # pyrite, cinnabar and magnetite converge; the Macs are not
              # enrolled and say nothing. Rosegold's wave has no converging
              # host, so it and magnetite's follow cinnabar's soak together.
              servers_seen() { for host in pyrite cinnabar magnetite; do seen "$host" 60; done; }
              obs; servers_seen; conv pyrite "$d2" "$c2" 7199
              state "$d2" "$d1" "$d1" "$d1"
              expect servers-pyrite-soaking 0 "$d1 $d1 $d1" "waits for pyrite to converge" servers.json
              obs; servers_seen; conv pyrite "$d2" "$c2" 7200
              expect servers-pyrite-soaked 0 "$d2 $d1 $d1" "deploy-wave-3: ''${d2:0:12} waits for cinnabar" servers.json
              conv cinnabar "$d2" "$c2" 7199
              expect servers-cinnabar-soaking 0 "$d2 $d1 $d1" "deploy-wave-3: ''${d2:0:12} waits for cinnabar" servers.json
              conv cinnabar "$d2" "$c2" 7200
              expect servers-cinnabar-soaked 0 "$d2 $d2 $d2" "deploy-wave-4 moved to ''${d2:0:12}" servers.json

              # Another run moves deploy-wave-3 further before this one pushes
              # all three: this one moves none.
              obs; everyone_seen
              for host in argentum pyrite cinnabar rosegold; do conv "$host" "$d2" "$c2" $((3 * h)); done
              state "$d3" "$d1" "$d1" "$d1"
              { echo "#!${pkgs.runtimeShell}"; echo "git -C $PWD/origin.git update-ref refs/heads/deploy-wave-3 $d3"; } >overtake
              chmod +x overtake
              OVERTAKE=$PWD/overtake expect overtaken 1 "$d1 $d3 $d1" "no wave branch moved"

              state "$d3" "$d3" "$d3" "$d3"
              expect never-backwards 0 "$d3 $d3 $d3" "no wave branch moved"

              obs; everyone_seen
              for host in argentum pyrite; do conv "$host" "$d2" "$c2" $((3 * h)); done
              state "$d2" "$beside" - -
              expect beside 1 "$beside - -" "is not behind"

              obs; everyone_seen
              for host in argentum pyrite; do conv "$host" "$unsigned" "$c4" $((3 * h)); done
              conv cinnabar "$d3" "$c3" $((3 * h))
              state "$unsigned" "$d3" "$d2" -
              expect unsigned 1 "$d3 $d2 -" "does not verify"

              obs; add '.records += [{kind: "converged"}]'
              state "$d1" - - -
              expect malformed 1 "- - -" "names no host"

              obs; conv pyrite "$d1" "$c1" $((3 * h)); conv argentum "$d1" "$c1" $((3 * h))
              for host in pyrite cinnabar rosegold; do seen "$host" 60; done
              state "$d1" - - -
              expect missing-report 1 "- - -" "do not say when argentum last reported"
              obs; conv pyrite "$d1" "$c1" $((3 * h)); conv argentum "$d1" "$c1" $((3 * h)); everyone_seen
              add --arg t "$(ago 1801)" '.asOf = $t'
              state "$d1" - - -
              expect stale 1 "- - -" "more than 1800 s ago"
              state "$d2" "$d2" "$d2" "$d2"
              expect stale-settled 1 "$d2 $d2 $d2" "more than 1800 s ago"
              add --arg t "$(ago -61)" '.asOf = $t'
              state "$d1" - - -
              expect future 1 "- - -" "ahead of the clock"

              obs; everyone_seen; seen pyrite $((25 * h))
              rej pyrite "$d3" "$c3" $((30 * h))
              conv argentum "$d2" "$c2" $((4 * h)); conv argentum "$d4" "$c4" $((3 * h))
              state "$d4" "$d2" - -
              expect rejecter-asleep 0 "$d2 - -" "waits for pyrite to converge and soak 7200 s; pyrite rejected a commit it descends from"
              state "$d4" "$d1" - -
              expect rejecter-asleep-older 0 "$d2 - -" "deploy-wave-2 moved to ''${d2:0:12}"
              seen pyrite 60; conv pyrite "$d4" "$c4" $((3 * h))
              state "$d4" "$d2" - -
              expect rejecter-back 0 "$d4 - -" "deploy-wave-2 moved to ''${d4:0:12}"

              obs; everyone_seen
              for host in argentum pyrite; do conv "$host" "$d2" "$c2" $((3 * h)); done
              state "$d2" "$c2" - -
              expect off-line 1 "$c2 - -" "not on deploy's first-parent line; a person must move deploy-wave-2"
              state "$d2" "$c1" - -
              expect main-commit-ref 0 "$d2 - -" "deploy-wave-2 moved to ''${d2:0:12}"

              obs; conv pyrite "$d1" "$c1" $((3 * h)); conv argentum "$d1" "$c1" $((3 * h)); everyone_seen
              jq '.soakSeconds = "7200"' all.json >bad.json
              state "$d1" - - -
              expect bad-config 1 "- - -" "TypeError" bad.json

              obs; conv pyrite "$d1" "$c1" $((3 * h)); conv argentum "$d1" "$c1" $((3 * h)); everyone_seen
              state "$d1" - - -
              status=0
              said=$("$prog" --remote "$remote" --allowed-signers "$TMPDIR/allowed" --config "$TMPDIR/all.json" \
                --observations - --now "$now" <obs.json 2>&1) || status=$?
              if [ "$status" != 0 ] || [ "$(refs)" != "$d1 $d1 - - " ]; then
                echo "stdin: status $status, branches $(refs): $said"
                failed=$((failed + 1))
              fi
            }

            prog=${lib.getExe programs.real}
            cases
            [ "$failed" = 0 ] || { echo "the program failed $failed cases"; exit 1; }
            ${lib.concatMapStrings (name: ''
              prog=${lib.getExe programs.${name}}
              cases >/dev/null
              [ "$failed" != 0 ] || { echo "mutant ${name} passed every case"; exit 1; }
              echo "mutant ${name} failed $failed cases"
            '') (builtins.attrNames (mutants // branchMutants))}
            touch $out
          '';
    };
}
