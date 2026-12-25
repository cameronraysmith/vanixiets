# checks.x86_64-linux.advance-deploy-rehearsal: pkgs/by-name/advance-deploy
# run as built against local bare repositories, then each mutant below, built
# with one rule removed, which must fail exactly the cases listed for it. The
# releases it moves `deploy` to are the ones release-deploy made in
# release-deploy-rehearsal, whose output also holds the commits that break one
# rule each. No private key is here, and it reaches no forge: git's signing
# program is a stand-in that signs whatever git asks it to, so that a program
# asking for a signature would get one and the cases would show it.
{ config, lib, ... }:
let
  mutate = config.flake.lib.rehearsalMutant;
  program = builtins.readFile ../../pkgs/by-name/advance-deploy/advance_deploy.py;
  branch = builtins.readFile ../../pkgs/by-name/advance-deploy/deploy_branch.py;
  # name -> what the mutant replaces, in the program or in deploy_branch.py,
  # and the cases that must fail against it.
  mutants = {
    signs-proposals = {
      branch = [
        ''return out(*args, "-m"''
        ''return out(*args, "-S", "-m"''
      ];
      fails = [
        "first"
        "forward"
        "merge"
      ];
    };
    second-trailer = {
      branch = [
        ''"-m", message_of(main, at_once))''
        ''"-m", message_of(main, at_once) + "\nNeeds-Push: pyrite")''
      ];
      fails = [
        "first"
        "forward"
        "merge"
      ];
    };
    proposes-to-deploy = {
      program = [
        "push({PROPOSED: new})"
        "push({PROPOSED: new, DEPLOY: new})"
      ];
      fails = [
        "first"
        "forward"
        "merge"
      ];
    };
    off-main-proposed = {
      program = [
        ''or not is_ancestor(commit, "refs/heads/main"):''
        "or False:"
      ];
      fails = [ "other-branch" ];
    };
    push-forced = {
      branch = [
        ''git("push", "--quiet", "--atomic"''
        ''git("push", "--quiet", "--force", "--atomic"''
      ];
      fails = [
        "overtaken-beside"
        "overtaken-ahead"
        "overtaken-proposal"
        "overtaken-twice"
        "at-once-overtaken"
      ];
    };
    push-not-atomic = {
      branch = [
        ''git("push", "--quiet", "--atomic"''
        ''git("push", "--quiet"''
      ];
      fails = [ "at-once-overtaken" ];
    };
    proposes-once = {
      program = [
        "for last in (False, True):"
        "for last in (True,):"
      ];
      fails = [ "overtaken-proposal" ];
    };
    second-refusal-ignored = {
      program = [
        "if last:"
        "if last and False:"
      ];
      fails = [ "overtaken-twice" ];
    };
    superseded-proposed = {
      program = [
        "if is_ancestor(commit, previous):"
        "if False:"
      ];
      fails = [ "behind" ];
    };
    beside-proposed = {
      program = [
        "if not is_ancestor(previous, commit):"
        "if False:"
      ];
      fails = [ "beside" ];
    };
    signature-unread = {
      branch = [
        ''require_verified(commit, allowed_signers, f"{commit[:12]} does not verify against {allowed_signers}")''
        "pass"
      ];
      fails = [
        "unsigned"
        "unlisted"
        "at-once-unsigned"
        "at-once-added"
        "at-once-removed"
      ];
    };
    # The trailer decides before the signature is read.
    at-once-before-signature = {
      program = [
        "    main, at_once = require_release(signed, head, allowed_signers)\n"
        "    if \"Servers: all at once\" in git(\"log\", \"-1\", \"--format=%B\", signed).stdout:\n        main, at_once = released_main(signed), True\n    else:\n        main, at_once = require_release(signed, head, allowed_signers)\n"
      ];
      fails = [
        "at-once-unsigned"
        "at-once-added"
        "at-once-twice"
      ];
    };
    at-once-ignored = {
      program = [
        "if at_once:"
        "if at_once and False:"
      ];
      fails = [
        "at-once"
        "at-once-creates"
        "at-once-first"
        "at-once-wave-beside"
        "at-once-wave-ahead"
        "at-once-overtaken"
      ];
    };
    only-deploy-moved = {
      program = [
        "push(dict.fromkeys(heads, signed))"
        "push({DEPLOY: signed})"
      ];
      fails = [
        "at-once"
        "at-once-creates"
        "at-once-first"
        "at-once-overtaken"
      ];
    };
    always-at-once = {
      program = [
        "if at_once:"
        "if at_once or True:"
      ];
      fails = [
        "move-first"
        "move-forward"
        "overtaken-same"
        "overtaken-ahead"
        "overtaken-beside"
        "after-at-once"
      ];
    };
    wave-branch-required = {
      program = [
        ''"--wave-branch", action="append", default=[]''
        ''"--wave-branch", action="append", required=True''
      ];
      fails = [ "one-wave" ];
    };
    wave-branch-unread = {
      program = [
        ''candidates(line, end, heads[branch], branch, f"the release {signed[:12]}")''
        "candidates(line, end, None, branch, end)"
      ];
      fails = [
        "at-once-wave-beside"
        "at-once-wave-ahead"
      ];
    };
    message-unread = {
      branch = [
        "if main is None or not at_once and message != message_of(main):"
        "if main is None:"
      ];
      fails = [
        "two-trailers"
        "at-once-twice"
        "at-once-other"
      ];
    };
    head-unread = {
      branch = [
        "if head is not None and parents[:1] != [head]:"
        "if False:"
      ];
      fails = [
        "off-head"
        "first-on-deploy"
      ];
    };
    parents-unread = {
      branch = [
        "if parents != ([main] if head is None else [head, main]):"
        "if False:"
      ];
      fails = [
        "without-main"
        "first-with-more"
      ];
    };
    tree-unread = {
      branch = [
        ''if out("rev-parse", f"{commit}^{{tree}}") != out("rev-parse", f"{main}^{{tree}}"):''
        "if False:"
      ];
      fails = [ "other-tree" ];
    };
    proposals-unread = {
      branch = [
        "if main not in proposed:"
        "if False:"
      ];
      fails = [ "unproposed" ];
    };
    off-main-released = {
      branch = [
        ''if not is_ancestor(main, "refs/heads/main"):''
        "if False:"
      ];
      fails = [ "off-main-release" ];
    };
    nameless-deploy-first = {
      branch = [
        "if released is None:"
        "if False:"
      ];
      fails = [ "nameless-deploy" ];
    };
    backwards-moved = {
      branch = [
        "if current is not None and not is_ancestor(current, main):"
        "if False:"
      ];
      fails = [ "backwards" ];
    };
  };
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
        advance-deploy-rehearsal.class = "medium";
      };
      checks.advance-deploy-rehearsal =
        let
          releases = self'.checks.release-deploy-rehearsal;
          advanceDeploy =
            name: change:
            self'.packages.advance-deploy.override {
              programText = mutate name program (change.program or null);
              branchText = mutate name branch (change.branch or null);
              git = overtaken;
            };
          # Runs $OVERTAKE, another run's push, right before the program's own.
          overtaken = pkgs.writeShellScriptBin "git" ''
            if [ "$1" = push ] && [ -x "''${OVERTAKE-}" ]; then env -u GIT_DIR "$OVERTAKE"; fi
            exec ${lib.getExe pkgs.git} "$@"
          '';
          # What git runs as `ssh-keygen -Y sign … <file>`.
          signsAnything = pkgs.writeShellScript "signs-anything" ''
            printf '%s\n' "-----BEGIN SSH SIGNATURE-----" stand-in "-----END SSH SIGNATURE-----" >"''${@: -1}.sig"
          '';
        in
        pkgs.runCommand "advance-deploy-rehearsal"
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
            git config --global gpg.format ssh
            git config --global gpg.ssh.program ${signsAnything}
            git config --global user.signingkey stand-in
            git config --global commit.gpgsign true
            cd "$TMPDIR"
            : >allowed-none
            source ${releases}/ids
            if grep -rlE 'PRIVATE[ ]KEY' "$TMPDIR" ${releases}; then
              echo "a private key is in the rehearsal's inputs"
              exit 1
            fi

            git init -q --template= --bare main.git
            git -C main.git config uploadpack.allowFilter true
            git -C main.git config uploadpack.allowAnySHA1InWant true
            git init -q --template= work
            # commit NAME: a commit on the work tree's branch, pushed there.
            commit() {
              echo "$1" >"work/$1"
              git -C work add -A
              git -C work commit -q --no-gpg-sign -m "$1"
              git -C work push -q "file://$TMPDIR/main.git" HEAD
              git -C work rev-parse HEAD
            }
            m1=$(commit m1)
            git -C work checkout -qb side; side=$(commit side); git -C work checkout -q main
            m2=$(commit m2); m3=$(commit m3)
            git -C work checkout -qb beside "$m2"; beside=$(commit beside); git -C work checkout -q main
            git -C work merge -q --no-edit --no-gpg-sign beside
            git -C work push -q "file://$TMPDIR/main.git" HEAD
            m4=$(git -C work rev-parse HEAD)

            fail() { echo "$1" >>"$dir/failed"; echo "$name: $1: $2"; }
            head_of() { git -C "$repository" rev-parse -q --verify "refs/heads/$1" || echo -; }
            heads() { echo "$(head_of deploy-proposed) $(head_of deploy) $(head_of deploy-signed) $(head_of deploy-wave-2) $(head_of deploy-wave-3)"; }
            run() {
              before=$(heads)
              status=0
              waves=()
              [ "$1" != move ] || [ -n "''${ONE_WAVE:-}" ] || waves=(--wave-branch deploy-wave-2 --wave-branch deploy-wave-3)
              said=$("$prog" "$1" --remote "file://$repository" "''${waves[@]}" "''${@:2}" 2>&1) || status=$?
            }
            # stays CASE STATUS TEXT ARGS...: the run ends with STATUS and
            # TEXT and moves no branch.
            stays() {
              local case=$1 want=$2 text=$3
              shift 3
              run "$@"
              if [ "$status" != "$want" ] || [[ $said != *"$text"* ]] || [ "$(heads)" != "$before" ]; then
                fail "$case" "status $status, branches $(heads) (were $before): $said"
              fi
            }
            # proposed CASE REV PARENTS: deploy-proposed moves to an unsigned
            # commit of REV's tree with PARENTS and Main: as its only trailer,
            # and no other branch moves.
            proposed() {
              local case=$1 rev=$2 parents=$3 new
              run propose --rev "$rev"
              new=$(head_of deploy-proposed)
              if [ "$status" != 0 ] || [ "$new" = - ] \
                || [ "$(heads)" != "$new ''${before#* }" ] \
                || [ "$(git -C "$repository" log -1 --format=%P "$new")" != "$parents" ] \
                || [ "$(git -C "$repository" rev-parse "$new^{tree}")" != "$(git -C "$repository" rev-parse "$rev^{tree}")" ] \
                || [ "$(git -C "$repository" log -1 --format=%B "$new")" != "$(printf 'deploy: main %s\n\nMain: %s' "$rev" "$rev")" ] \
                || git -C "$repository" cat-file commit "$new" | grep -q '^gpgsig'; then
                fail "$case" "status $status, branches $(heads) (were $before): $said"
                git -C "$repository" cat-file commit "$new" || true
              fi
            }
            # state PROPOSED DEPLOY SIGNED: the branches before a move, `-`
            # for none.
            state() {
              local branch
              for branch in deploy-proposed deploy deploy-signed; do
                if [ "$1" = - ]; then git -C "$repository" update-ref -d "refs/heads/$branch" 2>/dev/null || true
                else git -C "$repository" update-ref "refs/heads/$branch" "$1"; fi
                shift
              done
            }
            # handed_in CASE SIGNED TEXT: a hand-in on the first release that
            # breaks the rule TEXT names.
            handed_in() {
              state "$p5" "$first" "$2"
              stays "$1" 1 "$3" move --allowed-signers ${releases}/allowed
            }

            cases() {
              repository=$dir/main.git
              git -C "$repository" update-ref refs/heads/deploy "$m1"
              git -C "$repository" update-ref refs/heads/deploy-wave-2 "$m1"
              stays unknown 1 "is not on main" propose --rev 0123456789abcdef0123456789abcdef01234567
              stays short 1 "is not a full commit id" propose --rev "''${m1:0:12}"
              proposed first "$m1" "$m1"
              stays again 0 "nothing to push" propose --rev "$m1"
              # In a copy: a proposal for the older m2 lands before m3's push,
              # which goes on top of it; one that lands before each push
              # fails the run and stays.
              cp -r "$repository" "$dir/proposals.git"
              repository=$dir/proposals.git
              {
                echo "#!${pkgs.runtimeShell}"
                echo "cd $repository && [ ! -e older ] || exit 0"
                echo "git update-ref refs/heads/deploy-proposed \$(git commit-tree --no-gpg-sign $m2^{tree} -p deploy-proposed -p $m2 -m 'deploy: main $m2' -m 'Main: $m2')"
                echo "git rev-parse deploy-proposed >older"
              } >"$dir/overtake"
              chmod +x "$dir/overtake"
              first_proposal=$(head_of deploy-proposed)
              OVERTAKE=$dir/overtake run propose --rev "$m3"
              if [ "$status" != 0 ] || [ "$(git -C "$repository" log -1 --format=%P deploy-proposed)" != "$(cat "$repository/older") $m3" ]; then
                fail overtaken-proposal "status $status, branches $(heads) (were $before): $said"
              fi
              git -C "$repository" update-ref refs/heads/deploy-proposed "$first_proposal"
              sed -i 's/ && .*exit 0//' "$dir/overtake"
              OVERTAKE=$dir/overtake run propose --rev "$m3"
              if [ "$status" != 1 ] || [ "$(head_of deploy-proposed)" != "$(cat "$repository/older")" ]; then
                fail overtaken-twice "status $status, branches $(heads) (were $before): $said"
              fi

              repository=$dir/main.git
              proposed forward "$m3" "$(head_of deploy-proposed) $m3"
              stays behind 0 "superseded by the proposed main $m3; deploy-proposed not moved" propose --rev "$m2"
              stays beside 1 "does not descend from the proposed main ''${m3:0:12}" propose --rev "$beside"
              proposed merge "$m4" "$(head_of deploy-proposed) $m4"
              stays other-branch 1 "is not on main" propose --rev "$side"

              repository=$dir/releases.git
              git -C "$repository" update-ref refs/heads/deploy-wave-2 "$c1"
              state "$p5" - -
              stays nothing-handed-in 0 "deploy-signed does not exist" move --allowed-signers ${releases}/allowed
              state "$p5" - "$first"
              stays no-signer 1 "names no signer" move --allowed-signers "$TMPDIR/allowed-none"
              state - - "$first"
              stays no-proposals 1 "deploy-proposed does not exist" move --allowed-signers ${releases}/allowed

              # moves CASE FROM TO: deploy moves to the release TO, and no
              # other branch moves.
              moves() {
                state "$p5" "$2" "$3"
                run move --allowed-signers ${releases}/allowed
                if [ "$status" != 0 ] || [ "$(heads)" != "$p5 $3 $3 $c1 -" ]; then
                  fail "$1" "status $status, branches $(heads) (were $before): $said"
                fi
              }
              moves move-first - "$first"
              moves move-forward "$first" "$forward"
              stays move-again 0 "nothing to move" move --allowed-signers ${releases}/allowed

              # overtaken_by CASE STATUS HEAD: deploy goes to HEAD after the
              # program judged the release and before it pushes, and stays.
              overtaken_by() {
                state "$p5" "$first" "$forward"
                { echo "#!${pkgs.runtimeShell}"; echo "git -C $repository update-ref refs/heads/deploy $3"; } >"$dir/overtake"
                chmod +x "$dir/overtake"
                OVERTAKE=$dir/overtake run move --allowed-signers ${releases}/allowed
                if [ "$status" != "$2" ] || [ "$(heads)" != "$p5 $3 $forward $c1 -" ]; then
                  fail "$1" "status $status, branches $(heads) (were $before): $said"
                fi
              }
              overtaken_by overtaken-same 0 "$forward"
              overtaken_by overtaken-ahead 1 "$backwards"
              overtaken_by overtaken-beside 1 "$unsigned"

              handed_in unsigned "$unsigned" "does not verify against"
              handed_in unlisted "$unlisted" "does not verify against"
              handed_in two-trailers "$two_trailers" "does not carry a release's message"
              handed_in off-head "$off_head" "is not on the deploy head ''${first:0:12}"
              handed_in without-main "$without_main" "has other parents than the deploy head and its Main: commit"
              handed_in other-tree "$other_tree" "carries another tree than its Main: commit"
              handed_in unproposed "$unproposed" "main ''${c2:0:12} was not proposed"
              state "$p5" - "$off_head"
              stays first-with-more 1 "has other parents than its Main: commit alone" move --allowed-signers ${releases}/allowed
              state "$pside" "$first" "$off_main"
              stays off-main-release 1 "is not on main, though deploy-proposed names it" move --allowed-signers ${releases}/allowed
              state "$p5" "$nameless" "$on_nameless"
              stays nameless-deploy 1 "the deploy head ''${nameless:0:12} names no single Main: commit" move --allowed-signers ${releases}/allowed
              state "$p5" "$forward" "$first"
              stays first-on-deploy 1 "is not on the deploy head ''${forward:0:12}" move --allowed-signers ${releases}/allowed
              state "$p5" "$forward" "$backwards"
              stays backwards 1 "does not descend from the released main ''${c5:0:12}" move --allowed-signers ${releases}/allowed

              # Releases to all servers at once, over the wave branches given.
              waves_at() {
                local branch
                for branch in deploy-wave-2 deploy-wave-3; do
                  if [ "$1" = - ]; then git -C "$repository" update-ref -d "refs/heads/$branch" 2>/dev/null || true
                  else git -C "$repository" update-ref "refs/heads/$branch" "$1"; fi
                  shift
                done
              }
              # all_at CASE STATUS HEADS: the run ends with STATUS and deploy
              # and the wave branches at HEADS.
              all_at() {
                run move --allowed-signers ${releases}/allowed
                if [ "$status" != "$2" ] || [ "$(head_of deploy) $(head_of deploy-wave-2) $(head_of deploy-wave-3)" != "$3" ]; then
                  fail "$1" "status $status, branches $(heads) (were $before): $said"
                fi
              }
              state "$p5" "$first" "$at_once"; waves_at "$first" "$c1"
              all_at at-once 0 "$at_once $at_once $at_once"
              [[ $said = *"deploy-wave-3 moved from ''${c1:0:12} to ''${at_once:0:12}, the release of main ''${c5:0:12} to all servers at once"* ]] || fail at-once "$said"
              stays at-once-again 0 "nothing to move" move --allowed-signers ${releases}/allowed
              state "$p5" "$first" "$at_once"; waves_at "$first" -
              all_at at-once-creates 0 "$at_once $at_once $at_once"
              state "$p1" - "$at_once_first"; waves_at - -
              all_at at-once-first 0 "$at_once_first $at_once_first $at_once_first"
              # A plan of one wave has no wave branch to name.
              state "$p5" "$first" "$at_once"; waves_at - -
              ONE_WAVE=1 all_at one-wave 0 "$at_once - -"
              # The next release in order leaves the wave branches behind it.
              state "$p6" "$at_once" "$on_at_once"; waves_at "$at_once" "$at_once"
              all_at after-at-once 0 "$on_at_once $at_once $at_once"
              state "$p5" "$first" "$at_once"; waves_at "$first" "$unsigned"
              stays at-once-wave-beside 1 "deploy-wave-3 ''${unsigned:0:12} is not on the release ''${at_once:0:12}'s first-parent line; a person must move deploy-wave-3; deploy not moved" move --allowed-signers ${releases}/allowed
              state "$p5" "$first" "$at_once"; waves_at "$on_at_once" "$first"
              stays at-once-wave-ahead 1 "a person must move deploy-wave-2" move --allowed-signers ${releases}/allowed
              # Another run moves a wave branch beside it before the push.
              state "$p5" "$first" "$at_once"; waves_at "$first" "$first"
              echo "git -C $repository update-ref refs/heads/deploy-wave-3 $unsigned" | cat <(echo "#!${pkgs.runtimeShell}") - >"$dir/overtake"
              OVERTAKE=$dir/overtake all_at at-once-overtaken 1 "$first $first $unsigned"
              waves_at "$first" "$first"
              handed_in at-once-unsigned "$at_once_unsigned" "does not verify against"
              handed_in at-once-added "$at_once_added" "does not verify against"
              handed_in at-once-removed "$at_once_removed" "does not verify against"
              handed_in at-once-twice "$at_once_twice" "does not carry a release's message"
              handed_in at-once-other "$at_once_other" "does not carry a release's message"
            }
            # against NAME PROGRAM: every case in a directory of its own, the
            # failed ones listed in NAME/failed.
            against() {
              name=$1 prog=$2 dir=$TMPDIR/run/$1
              mkdir -p "$dir"
              cp -r main.git "$dir/main.git"
              cp -r ${releases}/origin.git "$dir/releases.git"
              chmod -R u+w "$dir/releases.git"
              : >"$dir/failed"
              cases
            }

            against real ${lib.getExe (advanceDeploy "real" { })}
            [ ! -s run/real/failed ] || exit 1
            ${lib.concatStrings (
              lib.mapAttrsToList (name: change: ''
                (against ${name} ${lib.getExe (advanceDeploy name change)} >${name}.log 2>&1) &
              '') mutants
            )}
            wait
            wrong=0
            ${lib.concatStrings (
              lib.mapAttrsToList (name: change: ''
                printf '%s\n' ${lib.escapeShellArgs change.fails} | sort -u >want
                if ! sort -u run/${name}/failed | diff -u --label "cases mutant ${name} must fail" --label "failed" want -; then
                  cat ${name}.log
                  wrong=1
                fi
                echo "mutant ${name}: $(tr '\n' ' ' <run/${name}/failed)"
              '') mutants
            )}
            [ "$wrong" = 0 ]
            touch $out
          '';
    };
}
