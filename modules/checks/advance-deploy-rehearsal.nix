# checks.x86_64-linux.advance-deploy-rehearsal: the advance-deploy program
# (pkgs/by-name/advance-deploy) run as built against a local bare repository
# served over file:// as a partial clone, with a throwaway deploy key, a
# second key and allowed-signers files in comin's form. main carries the
# repository's own push-only path list.
#
# Refused, with deploy absent or unchanged: no DEPLOY_SIGNING_KEY; an empty
# allowed-signers file; a commit only on another branch, and one the
# repository lacks; a key whose signature the allowed signers reject.
# Accepted: the first run creates deploy as one signed commit of C's tree
# with C as its only parent and `Main: <C>`; a second run for C changes
# nothing; a run for a descendant moves deploy to a signed commit of its tree
# with the old head and the commit as parents, with no Needs-Push for paths
# beside the listed ones (a sibling directory, a longer file name), and
# `Needs-Push: pyrite` alone for a file under pyrite's last listed path,
# which the fixture takes from the list itself.
# Then a run for an ancestor of deploy's Main: commit succeeds without moving
# deploy, saying it is superseded, and a commit on main beside it (reached
# through a merge) is refused as not descending; the merge itself is
# accepted, a commit changing argentum's and cinnabar's paths names both,
# one trailer each, and a commit moving cinnabar's file out of its listed
# path names cinnabar. Each head verifies with git
# verify-commit against the deploy key's allowed-signers line and fails
# against the other key's; an unsigned head and one signed by the other key
# fail it too. deploy-wave-2, set to the first head, is never moved.
{ config, lib, ... }:
let
  inherit (config.flake.lib.fleetConvergence) principal pushOnlyPaths;
  pyritePath =
    let
      path = lib.last pushOnlyPaths.pyrite;
      beside = "${path}ring/value";
    in
    assert lib.assertMsg
      (
        !lib.hasSuffix "/" path
        && !lib.any (
          p: lib.hasPrefix (lib.removeSuffix "/" p + "/") beside || p == beside
        ) pushOnlyPaths.pyrite
      )
      "advance-deploy-rehearsal: pyrite's last push-only path must end without a slash, and <path>ring must lie outside every listed path";
    path;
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
        advance-deploy-rehearsal = {
          class = "medium";
          measured = false;
        };
      };
      checks.advance-deploy-rehearsal =
        pkgs.runCommand "advance-deploy-rehearsal"
          {
            nativeBuildInputs = [
              self'.packages.advance-deploy
              pkgs.git
              pkgs.openssh
            ];
            pushPaths = ../lib/fleet-convergence-push-paths.json;
          }
          ''
            export HOME=$TMPDIR GIT_CONFIG_NOSYSTEM=1 GIT_PAGER=cat
            export GIT_AUTHOR_NAME=rehearsal GIT_AUTHOR_EMAIL=rehearsal@example.invalid
            export GIT_COMMITTER_NAME=rehearsal GIT_COMMITTER_EMAIL=rehearsal@example.invalid
            git config --global init.defaultBranch main
            cd "$TMPDIR"
            failed=0

            ssh-keygen -q -t ed25519 -N "" -C deploy -f deploy-key
            ssh-keygen -q -t ed25519 -N "" -C other -f other-key
            printf '%s namespaces="git" %s\n' ${principal} "$(cat deploy-key.pub)" >allowed
            printf '%s namespaces="git" %s\n' ${principal} "$(cat other-key.pub)" >allowed-other
            : >allowed-none

            git init -q --bare origin.git
            git -C origin.git config uploadpack.allowFilter true
            git -C origin.git config uploadpack.allowAnySHA1InWant true
            remote=file://$TMPDIR/origin.git
            git init -q work
            mkdir -p work/modules/lib
            cp "$pushPaths" work/modules/lib/fleet-convergence-push-paths.json

            # commit NAME FILE...: a commit on the work tree's branch adding
            # each FILE, pushed when that branch is main.
            commit() {
              local name=$1
              shift
              for f in "$@"; do
                mkdir -p "work/$(dirname "$f")"
                echo "$name" >"work/$f"
              done
              git -C work add -A
              git -C work commit -qm "$name"
              if [ "$(git -C work branch --show-current)" = main ]; then
                git -C work push -q "$remote" HEAD:main
              fi
              git -C work rev-parse HEAD
            }
            deploy_head() { git -C origin.git rev-parse -q --verify refs/heads/deploy || true; }
            # run KEY REV [ALLOWED]: sets said and status.
            run() {
              status=0
              said=$(DEPLOY_SIGNING_KEY="$(cat "$1")" advance-deploy --remote "$remote" --allowed-signers "$TMPDIR/''${3:-allowed}" --rev "$2" 2>&1) || status=$?
            }
            # refused CASE KEY REV ALLOWED TEXT
            refused() {
              local before
              before=$(deploy_head)
              run "$2" "$3" "$4"
              if [ "$status" = 0 ] || [[ $said != *"$5"* ]] || [ "$(deploy_head)" != "$before" ]; then
                echo "$1: status $status, deploy $(deploy_head) (was $before): $said"
                failed=1
              fi
            }
            verifies() { git -C origin.git -c gpg.ssh.allowedSignersFile="$TMPDIR/$2" verify-commit "$1" 2>/dev/null; }
            # advanced CASE REV PARENTS TRAILERS: the run for REV moved deploy
            # to a commit of REV's tree with PARENTS and exactly TRAILERS,
            # signed by the deploy key alone.
            advanced() {
              local new expected
              run deploy-key "$2"
              new=$(deploy_head)
              expected=$(printf 'deploy: main %s\n\nMain: %s\n%s' "$2" "$2" "$4")
              if [ "$status" != 0 ] || [ -z "$new" ] \
                || [ "$(git -C origin.git log -1 --format=%P "$new")" != "$3" ] \
                || [ "$(git -C origin.git rev-parse "$new^{tree}")" != "$(git -C origin.git rev-parse "$2^{tree}")" ] \
                || [ "$(git -C origin.git log -1 --format=%B "$new")" != "$expected" ]; then
                echo "$1: status $status, deploy $new: $said"
                git -C origin.git log -1 --format='parents %P%n%B' "$new" 2>&1
                failed=1
              fi
              verifies "$new" allowed || { echo "$1: the head does not verify against the deploy key"; failed=1; }
              ! verifies "$new" allowed-other || { echo "$1: the head verifies against the other key"; failed=1; }
            }

            c1=$(commit c1 README)
            git -C work checkout -qb side
            side=$(commit side elsewhere)
            git -C work push -q "$remote" HEAD:side
            git -C work checkout -q main

            refused no-key /dev/null "$c1" allowed "DEPLOY_SIGNING_KEY is not set"
            refused no-signer deploy-key "$c1" allowed-none "names no signer"
            refused other-branch deploy-key "$side" allowed "is not on main"
            refused unknown deploy-key 0123456789abcdef0123456789abcdef01234567 allowed "is not on main"
            refused other-key other-key "$c1" allowed "does not verify"
            [ -z "$(deploy_head)" ] || { echo "deploy exists before the first accepted run"; failed=1; }

            advanced first "$c1" "$c1" ""
            d1=$(deploy_head)
            git -C origin.git update-ref refs/heads/deploy-wave-2 "$d1"
            run deploy-key "$c1"
            if [ "$status" != 0 ] || [[ $said != *"nothing to push"* ]] || [ "$(deploy_head)" != "$d1" ]; then
              echo "again: status $status, deploy $(deploy_head): $said"
              failed=1
            fi

            c2=$(commit c2 README sops/machines/pyritex/key.json ${pyritePath}ring/value)
            advanced forward "$c2" "$d1 $c2" ""
            d2=$(deploy_head)
            c3=$(commit c3 ${pyritePath}/secret)
            advanced needs-push "$c3" "$d2 $c3" "Needs-Push: pyrite"
            d3=$(deploy_head)

            run deploy-key "$c2"
            if [ "$status" != 0 ] || [[ $said != *"superseded by deploy's main $c3; deploy not moved"* ]] || [ "$(deploy_head)" != "$d3" ]; then
              echo "behind: status $status, deploy $(deploy_head) (was $d3): $said"
              failed=1
            fi
            git -C work checkout -qb beside "$c2"
            s1=$(commit s1 beside)
            git -C work checkout -q main
            git -C work merge -q --no-edit beside
            git -C work push -q "$remote" HEAD:main
            m4=$(git -C work rev-parse HEAD)
            refused beside deploy-key "$s1" allowed "does not descend"
            advanced merge "$m4" "$d3 $m4" ""
            d4=$(deploy_head)
            c5=$(commit c5 sops/machines/cinnabar/key.json sops/secrets/argentum-age.key)
            refused other-key-later other-key "$c5" allowed "does not verify"
            advanced two-hosts "$c5" "$d4 $c5" "Needs-Push: argentum
            Needs-Push: cinnabar"
            d5=$(deploy_head)

            message=$(printf 'deploy: main %s\n\nMain: %s\n' "$c5" "$c5")
            unsigned=$(git -C origin.git commit-tree "$c5^{tree}" -p "$d5" -p "$c5" -m "$message")
            ! verifies "$unsigned" allowed || { echo "unsigned: an unsigned head verifies"; failed=1; }
            foreign=$(git -C origin.git -c gpg.format=ssh -c user.signingkey="$TMPDIR/other-key" commit-tree -S "$c5^{tree}" -p "$d5" -p "$c5" -m "$message")
            ! verifies "$foreign" allowed || { echo "foreign: a head signed by the other key verifies"; failed=1; }

            git -C work mv sops/machines/cinnabar/key.json moved-key.json
            git -C work commit -qm c6
            git -C work push -q "$remote" HEAD:main
            c6=$(git -C work rev-parse HEAD)
            advanced rename "$c6" "$d5 $c6" "Needs-Push: cinnabar"

            [ "$(git -C origin.git rev-parse refs/heads/deploy-wave-2)" = "$d1" ] \
              || { echo "deploy-wave-2 moved"; failed=1; }

            [ "$failed" = 0 ]
            touch $out
          '';
    };
}
