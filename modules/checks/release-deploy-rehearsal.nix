# checks.x86_64-linux.release-deploy-rehearsal: pkgs/by-name/release-deploy
# run as built against a local bare repository whose proposals the real
# advance-deploy made, then each mutant below, built with one rule removed,
# which must fail exactly the cases listed for it. It reaches no forge, and
# signs with a throwaway software key made here, so no PIN or touch is
# exercised.
{ config, lib, ... }:
let
  inherit (config.flake.lib.fleetConvergence) principal;
  mutate = config.flake.lib.rehearsalMutant;
  program = builtins.readFile ../../pkgs/by-name/release-deploy/release_deploy.py;
  branch = builtins.readFile ../../pkgs/by-name/advance-deploy/deploy_branch.py;
  # name -> what the mutant replaces, in the program or in deploy_branch.py,
  # and the cases that must fail against it.
  mutants = {
    unproposed-allowed = {
      branch = [
        "if main not in proposed:"
        "if False:"
      ];
      fails = [ "unproposed" ];
    };
    backwards-allowed = {
      branch = [
        "if current is not None and not is_ancestor(current, main):"
        "if False:"
      ];
      fails = [ "backwards" ];
    };
    off-main-allowed = {
      branch = [
        ''if not is_ancestor(main, "refs/heads/main"):''
        "if False:"
      ];
      fails = [ "off-main" ];
    };
    nameless-deploy-allowed = {
      branch = [
        "if released is None:"
        "if False:"
      ];
      fails = [ "nameless-deploy" ];
    };
    unlisted-key-allowed = {
      program = [
        "    if not keys:\n"
        "    if not keys:\n        return candidates[0], 'an unlisted key'\n    if False:\n"
      ];
      fails = [
        "unlisted-key"
        "unlisted-device"
      ];
    };
    unverified = {
      program = [
        "    require_release(new, head, allowed_signers)\n"
        ""
      ];
      fails = [ "other-signature" ];
    };
    unconfirmed = {
      program = [
        ''if answer.strip() != "yes":''
        ''if answer.strip() != "yes" and False:''
      ];
      fails = [
        "declined"
        "no-answer"
      ];
    };
    # A person's commit that landed through a batch goes unlisted.
    batched-commits-dropped = {
      program = [
        ''"log", "-z", "--topo-order"''
        ''"log", "-z", "--first-parent", "--topo-order"''
      ];
      fails = [
        "batch"
        "batch-first"
        "batch-people"
        "batch-updates"
      ];
    };
    updates-among-people = {
      program = [
        "if email not in machines:"
        "if True:"
      ];
      fails = [ "batch-people" ];
    };
    listed-by-date = {
      program = [
        ''"--topo-order", ''
        ""
      ];
      fails = [
        "batch-first"
        "batch-people"
      ];
    };
    cut-unsaid = {
      program = [
        "if len(updates) > UPDATES_SHOWN:"
        "if False:"
      ];
      fails = [ "batch-updates" ];
    };
    keys-unsaid = {
      program = [
        "    if keys:\n"
        "    if False:\n"
      ];
      fails = [ "batch-keys" ];
    };
    failed-signature-ignored = {
      program = [
        ''"-f", key, path).returncode != 0:''
        ''"-f", key, path).returncode != 0 and False:''
      ];
      fails = [
        "sign-wrong-pin"
        "sign-no-touch"
      ];
    };
    failed-download-ignored = {
      program = [
        "cwd=handles).returncode != 0:"
        "cwd=handles).returncode != 0 and False:"
      ];
      fails = [ "download-wrong-pin" ];
    };
    newest-at-signature = {
      program = [
        "signed_copy(deploy_commit(main, head, at_once), key, private)"
        "signed_copy(deploy_commit(proposed_mains(fetch_branch(PROPOSED))[0], head, at_once), key, private)"
      ];
      fails = [
        "named-older"
        "proposed-while-reading"
      ];
    };
    hand-in-overwritten = {
      program = [
        "f\"--force-with-lease=refs/heads/{SIGNED}:{signed or ''}\""
        ''"--force"''
      ];
      fails = [ "handed-in-while-signing" ];
    };
    deploy-not-reread = {
      program = [
        "if remote_head(DEPLOY) != head:"
        "if False:"
      ];
      fails = [ "deploy-moved-while-signing" ];
    };
    push-outcome-assumed = {
      program = [
        "raise Unsettled(f\"stopped"
        "raise Refusal(f\"stopped"
      ];
      fails = [ "interrupted-push" ];
    };
    all-unsigned = {
      program = [
        "deploy_commit(main, head, at_once)"
        "deploy_commit(main, head)"
      ];
      fails = [
        "all"
        "all-replaces-in-order"
        "all-first"
        "all-handed-in"
        "in-order-replaces-all"
      ];
    };
    other-way-ignored = {
      program = [
        "if handed_in == (main, at_once):"
        "if handed_in and handed_in[0] == main:"
      ];
      fails = [
        "all-replaces-in-order"
        "in-order-replaces-all"
      ];
    };
    pushes-deploy = {
      program = [
        ''f"{new}:refs/heads/{SIGNED}", check=False)''
        ''f"{new}:refs/heads/{SIGNED}", f"{new}:refs/heads/{DEPLOY}", check=False)''
      ];
      fails = [
        "first"
        "device"
        "handed-in"
        "named-older"
        "replaces-foreign"
        "replaces-taken"
        "backwards"
        "unsigned-deploy"
        "interrupted-push"
        "proposed-while-reading"
        "batch"
        "batch-first"
        "all"
        "all-replaces-in-order"
        "in-order-replaces-all"
        "all-first"
        "all-handed-in"
        "all-current"
      ];
    };
  };
in
{
  # The text with `from` replaced by `to`; fails evaluation when the program
  # no longer holds `from`.
  flake.lib.rehearsalMutant =
    name: text: change:
    if change == null then
      text
    else
      assert lib.assertMsg (lib.hasInfix (lib.head change) text)
        "mutant ${name} no longer matches the program";
      builtins.replaceStrings [ (lib.head change) ] [ (lib.last change) ] text;

  perSystem =
    {
      pkgs,
      self',
      system,
      ...
    }:
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.release-deploy-rehearsal = {
        class = "medium";
        measured = false;
      };
      checks.release-deploy-rehearsal =
        let
          # Plays the security key in front of the real ssh-keygen: hands out
          # $DEVICE/handles for `-K`, fails as $DEVICE/fail says, and runs
          # $DEVICE/on-read or on-sign while the program waits.
          device = pkgs.writeShellScriptBin "ssh-keygen" ''
            real=${lib.getExe' pkgs.openssh "ssh-keygen"}
            fails() { [ "$(cat "$DEVICE/fail" 2>/dev/null)" = "$1" ]; }
            # What happens meanwhile, outside the clone the program's GIT_DIR names.
            meanwhile() { [ ! -x "$DEVICE/$1" ] || PROGRAM=$PPID env -u GIT_DIR "$DEVICE/$1"; }
            case " $* " in
              *" -K "*)
                if fails download-pin; then
                  echo "Unable to load resident keys: incorrect passphrase supplied to decrypt private key" >&2
                  exit 1
                fi
                meanwhile on-read || exit
                cp "$DEVICE"/handles/* .
                ;;
              *" -Y sign "*)
                [ -z "''${SSH_AUTH_SOCK-}" ] || { echo "the ssh agent was offered" >&2; exit 1; }
                if fails sign-pin; then
                  echo "Signing commit failed: incorrect passphrase supplied to decrypt private key" >&2
                  exit 255
                elif fails sign-touch; then
                  echo "Signing commit failed: invalid format" >&2
                  exit 255
                elif fails other-signature; then
                  exec "$real" -q -Y sign -n git -f "$DEVICE/other-key" "''${@: -1}"
                fi
                meanwhile on-sign || exit
                exec "$real" "$@"
                ;;
              *) exec "$real" "$@" ;;
            esac
          '';
          releaseDeploy =
            name: change:
            self'.packages.release-deploy.override {
              openssh = device;
              programText = mutate name program (change.program or null);
              advance-deploy = self'.packages.advance-deploy.override {
                branchText = mutate name branch (change.branch or null);
              };
            };
        in
        pkgs.runCommand "release-deploy-rehearsal"
          {
            nativeBuildInputs = [
              self'.packages.advance-deploy
              pkgs.git
              pkgs.openssh
            ];
          }
          ''
            export HOME=$TMPDIR GIT_CONFIG_NOSYSTEM=1 GIT_PAGER=cat
            git config --global init.defaultBranch main
            git config --global init.templateDir ""
            git config --global user.name rehearsal
            git config --global user.email rehearsal@example.invalid
            cd "$TMPDIR"

            mkdir keys
            ssh-keygen -q -t ed25519 -N "" -C "stand-in steering" -f keys/steering
            ssh-keygen -q -t ed25519 -N "" -C "unlisted" -f keys/unlisted
            printf '%s namespaces="git" %s\n' ${principal} "$(cat keys/steering.pub)" >allowed
            : >allowed-none

            git init -q --bare origin.git
            mkdir -p origin.git/hooks
            git -C origin.git config uploadpack.allowFilter true
            git -C origin.git config uploadpack.allowAnySHA1InWant true
            git init -q work
            main_commit() {
              echo "$1" >work/README
              git -C work add -A
              git -C work commit -qm "$2"
              git -C work push -q "file://$TMPDIR/origin.git" HEAD:main
              git -C work rev-parse HEAD
            }
            propose() {
              advance-deploy propose --remote "file://$TMPDIR/origin.git" --rev "$1" >/dev/null
              git -C origin.git rev-parse refs/heads/deploy-proposed
            }
            # Every commit but c2 is proposed. c4's subject holds an escape
            # sequence that would clear the terminal.
            c1=$(main_commit 1 "feat: one"); p1=$(propose "$c1")
            c2=$(main_commit 2 "fix: two")
            c3=$(main_commit 3 "feat: three"); p3=$(propose "$c3")
            c4=$(main_commit 4 "$(printf 'docs: four\033[2J')"); p4=$(propose "$c4")
            c5=$(main_commit 5 "fix: five"); p5=$(propose "$c5")
            c6=$(main_commit 6 "feat: six"); p6=$(propose "$c6")
            # A commit beside main, pushed to a branch of its own.
            git -C work checkout -qb side "$c5"
            echo side >work/README
            git -C work commit -qam "feat: side"
            git -C work push -q "file://$TMPDIR/origin.git" side
            side=$(git -C work rev-parse HEAD)
            # commit REPOSITORY TREE MAIN KEY PARENT...: a deploy commit made
            # without the program, signed with KEY unless it is `none`.
            commit() {
              local repository=$1 tree=$2 main=$3 key=$4 args=() parents=()
              shift 4
              for parent in "$@"; do parents+=(-p "$parent"); done
              [ "$key" = none ] || args=(-S)
              git -C "$repository" -c gpg.format=ssh -c user.signingkey="$TMPDIR/keys/$key" \
                commit-tree "''${args[@]}" "$tree^{tree}" "''${parents[@]}" \
                -m "deploy: main $main

            Main: $main''${TRAILER-}"
            }
            r1=$(commit origin.git "$c1" "$c1" steering "$c1")
            r5=$(commit origin.git "$c5" "$c5" steering "$r1" "$c5")
            foreign=$(commit origin.git "$c5" "$c5" none "$r1" "$c5")
            # A proposal of that commit, shaped as advance-deploy makes one.
            pside=$(commit origin.git "$side" "$side" none "$p5" "$side")
            nameless=$(git -C origin.git commit-tree "$c1^{tree}" -p "$r1" -m "names no main commit")

            # batch.git: on c1, a merge-queue batch of three pull requests: a
            # person's commit, 17 updates by a machine, and a person's commit
            # under vars/ that is dated first but lands last.
            machine='7+updates[bot]@example.invalid'
            cp -r origin.git batch.git
            pull() { git -C work checkout -qB "$1" "$c1"; }
            pull person
            echo x >work/person.txt
            git -C work add -A
            git -C work commit -qm "fix: batched"
            pull updates
            for i in $(seq 17); do
              git -C work commit -q --allow-empty --author="updates[bot] <$machine>" -m "chore(deps): update $i"
            done
            pull keyed
            mkdir work/vars
            echo x >work/vars/key
            git -C work add -A
            GIT_COMMITTER_DATE="2001-01-01T00:00:00Z" git -C work commit -qm "feat: keyed"
            pull batch
            for branch in person updates keyed; do
              git -C work merge -q --no-ff -m "Merge $(git -C work rev-parse "$branch") into gitea-mq/batch/7" "$branch"
            done
            b=$(git -C work rev-parse HEAD)
            line() { git -C work log -1 --format="    %h %cs %s" "$1" --; }
            people="$(line keyed)
            $(line person)"
            git -C work push -qf "file://$TMPDIR/batch.git" batch:main
            git -C batch.git update-ref refs/heads/deploy-proposed "$p1"
            advance-deploy propose --remote "file://$TMPDIR/batch.git" --rev "$b" >/dev/null
            pb=$(git -C batch.git rev-parse refs/heads/deploy-proposed)

            # The variables below belong to one program's run in its own
            # directory: origin.git, tmp for what the program leaves behind,
            # and device.
            fail() { echo "$1" >>"$dir/failed"; echo "$name: $1: $2"; }
            head_of() { git -C "$dir/origin.git" rev-parse -q --verify "refs/heads/$1" || echo -; }
            # state PROPOSED DEPLOY SIGNED: the branches before a case, `-`
            # for none, with a device that holds the stand-in key.
            state() {
              local branch
              for branch in deploy-proposed deploy deploy-signed; do
                if [ "$1" = - ]; then git -C "$dir/origin.git" update-ref -d "refs/heads/$branch" 2>/dev/null || true
                else git -C "$dir/origin.git" update-ref "refs/heads/$branch" "$1"; fi
                shift
              done
              rm -rf "$dir/device" "$dir/tmp"
              mkdir -p "$dir/device/handles" "$dir/tmp"
              cp keys/steering keys/steering.pub "$dir/device/handles/"
              cp keys/unlisted "$dir/device/other-key"
            }
            # during read|sign LINE...: what happens while the handles are
            # read or the signature is awaited.
            during() {
              { echo "#!${pkgs.runtimeShell}"; echo "cd $dir"; printf '%s\n' "''${@:2}"; } >"$dir/device/on-$1"
              chmod +x "$dir/device/on-$1"
            }
            run() {
              local answer=$1
              shift
              before="$(head_of deploy-proposed) $(head_of deploy) $(head_of deploy-signed)"
              status=0
              said=$(printf '%b' "$answer" | TMPDIR=$dir/tmp DEVICE=$dir/device SSH_AUTH_SOCK=$dir/agent "$prog" \
                --remote "file://$dir/origin.git" --allowed-signers "''${ALLOWED:-$TMPDIR/allowed}" \
                --server pyrite --server cinnabar --server magnetite "$@" 2>&1) || status=$?
              [ -z "$(ls "$dir/tmp")" ] || fail "$case" "left $(ls "$dir/tmp") behind"
            }
            # refused CASE TEXT ANSWER ARGS...: exit 1 with TEXT and every
            # branch where it was.
            refused() {
              case=$1
              local text=$2
              shift 2
              run "$@"
              if [ "$status" = 0 ] || [[ $said != *"$text"* ]] \
                || [ "$(head_of deploy-proposed) $(head_of deploy) $(head_of deploy-signed)" != "$before" ]; then
                fail "$case" "status $status, branches $(head_of deploy) $(head_of deploy-signed) (were $before): $said"
              fi
            }
            # unchanged CASE TEXT ARGS...: exit 0 with TEXT, asking nothing.
            unchanged() {
              case=$1
              local text=$2
              shift 2
              run "" "$@"
              if [ "$status" != 0 ] || [[ $said != *"$text"* ]] || [[ $said = *"Type yes"* ]] \
                || [ "$(head_of deploy-signed)" != "''${before##* }" ]; then
                fail "$case" "status $status, deploy-signed $(head_of deploy-signed) (were $before): $said"
              fi
            }
            # released CASE MAIN PARENTS TEXT ARGS...: deploy-signed holds a
            # release of MAIN with PARENTS, signed by the stand-in key, and
            # deploy is where it was. It carries $trailer after its Main:.
            trailer=
            released() {
              case=$1
              local main=$2 parents=$3 text=$4 new
              shift 4
              run "yes\n" "$@"
              new=$(head_of deploy-signed)
              if [ "$status" != 0 ] || [[ $said != *"$text"* ]] || [ "$new" = - ] \
                || [ "$(git -C "$dir/origin.git" log -1 --format=%P "$new")" != "$parents" ] \
                || [ "$(git -C "$dir/origin.git" rev-parse "$new^{tree}")" != "$(git -C "$dir/origin.git" rev-parse "$main^{tree}")" ] \
                || [ "$(git -C "$dir/origin.git" log -1 --format=%B "$new")" != "$(printf 'deploy: main %s\n\nMain: %s%s' "$main" "$main" "$trailer")" ] \
                || ! git -C "$dir/origin.git" -c gpg.ssh.allowedSignersFile="$TMPDIR/allowed" verify-commit "$new" 2>/dev/null \
                || [ "$(head_of deploy)" != "$(cut -d' ' -f2 <<<"$before")" ]; then
                fail "$case" "status $status, deploy-signed $new: $said"
              fi
            }

            cases() {
              state - - -
              refused no-proposal "deploy-proposed does not exist" "yes\n"
              state "$p1" - -
              ALLOWED=$TMPDIR/allowed-none refused no-signer "names no signer" "yes\n"
              refused declined "not confirmed, so nothing was signed" "no\n"
              refused no-answer "not confirmed, so nothing was signed" ""
              state "$p1" - -
              released first "$c1" "$c1" "covers everything on main up to this commit, 1 commit since the repository's first, the newest being" --key keys/steering

              state "$p5" "$r1" "$r1"
              refused unproposed "main ''${c2:0:12} was not proposed" "yes\n" "$c2"
              refused no-commit "names no known commit" "yes\n" 0123456789abcdef0123456789abcdef01234567
              refused no-id "'main' is not a commit id" "yes\n" main
              refused unlisted-key "unlisted is not among the signers" "yes\n" --key keys/unlisted
              unchanged current "is the current release; nothing to release" "$c1"

              released device "$c5" "$r1 $c5" "Signing with stand-in steering"
              transcript=$said
              case=merges
              if [[ $said != *"on main, which is 1 commit ahead of it"*"adds 4 commits"*"fix: five"*"docs: four?[2J"*"feat: three"*"fix: two"*"deploy-signed holds the current release"* ]]; then
                fail merges "$said"
              fi
              signed=$(head_of deploy-signed)
              unchanged handed-in "already handed in as ''${signed:0:12}"
              released named-older "$c3" "$r1 $c3" "2 newer proposed commits stay unreleased" "''${c3:0:12}"
              [[ $said = *"$signed, a release of main ''${c5:0:12} to one server after another that deploy has not taken yet; this release replaces it on the branch, but its signature stays good"* ]] \
                || fail named-older "$said"

              # The same commit handed in the other way is replaced.
              trailer=$'\nServers: all at once'
              state "$p5" "$r1" "$r1"
              released all "$c5" "$r1 $c5" "TO ALL AT ONCE: to pyrite, cinnabar and magnetite at once; none of them has tried it first." --all
              all_transcript=$said
              [[ $said = *"whether or not another rejects this release or rejected an earlier one"*"All servers take this commit at once. Type yes"*"is released to all servers at once as"* ]] || fail all "$said"
              signed=$(head_of deploy-signed)
              unchanged all-handed-in "a release of main ''${c5:0:12} to all servers at once is already handed in as ''${signed:0:12}" --all
              trailer=
              released in-order-replaces-all "$c5" "$r1 $c5" "$signed, a release of main ''${c5:0:12} to all servers at once that deploy has not taken yet; this release replaces it"
              [[ $said = *"ONE AFTER ANOTHER: to pyrite, then cinnabar, then magnetite;"* ]] || fail in-order-replaces-all "$said"
              signed=$(head_of deploy-signed)
              trailer=$'\nServers: all at once'
              # The app gives --all itself, so a person's comes second.
              released all-replaces-in-order "$c5" "$r1 $c5" "$signed, a release of main ''${c5:0:12} to one server after another that deploy has not taken yet; this release replaces it" --all --all "$c5"
              unchanged all-current "is the current release; nothing to release. --all changes nothing about a release that was taken" --all "$c1"
              state "$p1" - -
              released all-first "$c1" "$c1" "the first release" --all
              trailer=

              state "$pside" "$r1" "$r1"
              refused off-main "''${side:0:12} is not on main, though deploy-proposed names it" "yes\n"
              state "$p5" "$nameless" -
              refused nameless-deploy "names no single Main: commit; a person must look at it" "yes\n"

              state "$p5" "$r1" "$foreign"
              released replaces-foreign "$c5" "$r1 $c5" "$foreign, which cannot be released"
              state "$p6" "$r5" "$r1"
              released replaces-taken "$c6" "$r5 $c6" "$r1, which cannot be released"
              refused backwards "main ''${c3:0:12} does not descend from the released main ''${c5:0:12}" "yes\n" "$c3"
              state "$p5" "$foreign" -
              run ""
              case=unsigned-deploy
              [[ $said = *"is the current release"* ]] || fail unsigned-deploy "$said"
              state "$p6" "$foreign" -
              released unsigned-deploy "$c6" "$foreign $c6" "WARNING: the deploy head is signed by none of the steering keys"

              state "$p5" "$r1" "$r1"
              rm "$dir"/device/handles/*; cp keys/unlisted keys/unlisted.pub "$dir/device/handles/"
              refused unlisted-device "the security key holds no key that is among the signers" "yes\n"
              cp keys/steering keys/steering.pub "$dir/device/handles/"
              echo download-pin >"$dir/device/fail"
              refused download-wrong-pin "no key was read from a security key" "yes\n"
              echo sign-pin >"$dir/device/fail"
              refused sign-wrong-pin "no signature was made" "yes\n"
              echo sign-touch >"$dir/device/fail"
              refused sign-no-touch "no signature was made" "yes\n"
              echo other-signature >"$dir/device/fail"
              refused other-signature "does not verify against $TMPDIR/allowed" "yes\n"
              rm "$dir/device/fail"

              state "$p5" "$r1" "$r1"
              during sign 'kill -INT "$PROGRAM"' "exec ${pkgs.coreutils}/bin/sleep 1"
              refused interrupted "stopped; nothing was handed in" "yes\n"
              state "$p5" "$r1" "$r1"
              during sign 'kill -TERM "$PROGRAM"' "exec ${pkgs.coreutils}/bin/sleep 1"
              refused terminated "stopped; nothing was handed in" "yes\n"

              # Stopped once the repository holds the release but before git
              # says so: the program does not claim to know, and the next run
              # does.
              state "$p5" "$r1" "$r1"
              during sign 'echo "$PROGRAM" >program'
              { echo "#!${pkgs.runtimeShell}"; echo "kill -INT \$(cat $dir/program)"; echo "exec ${pkgs.coreutils}/bin/sleep 1"; } \
                >"$dir/origin.git/hooks/post-receive"
              chmod +x "$dir/origin.git/hooks/post-receive"
              case=interrupted-push
              run "yes\n"
              rm "$dir/origin.git/hooks/post-receive"
              if [ "$status" != 1 ] || [[ $said != *"run the command again, which says whether deploy-signed holds it"* ]] \
                || [[ $said = *"nothing was handed in"* ]] || [ "$(head_of deploy-signed)" = "$r1" ]; then
                fail "$case" "status $status, deploy-signed $(head_of deploy-signed): $said"
              fi
              unchanged interrupted-push "already handed in"

              state "$p5" "$r1" "$r1"
              # A proposal lands after the release was printed: the release is
              # of the commit that was printed, and the next run offers c6.
              during read "git -C origin.git update-ref refs/heads/deploy-proposed $p6"
              released proposed-while-reading "$c5" "$r1 $c5" "Release main $c5"
              [ "$(head_of deploy-proposed)" = "$p6" ] || fail proposed-while-reading "no proposal landed"
              state "$p5" "$r1" "$r1"
              during sign "git -C origin.git update-ref refs/heads/deploy-signed $foreign"
              case=handed-in-while-signing
              run "yes\n"
              if [ "$status" != 1 ] || [[ $said != *"deploy-signed changed since this release was printed"* ]] \
                || [ "$(head_of deploy-signed)" != "$foreign" ]; then
                fail "$case" "status $status, deploy-signed $(head_of deploy-signed): $said"
              fi
              state "$p6" "$r1" "$r5"
              during sign "git -C origin.git update-ref refs/heads/deploy $r5"
              case=deploy-moved-while-signing
              run "yes\n"
              if [ "$status" != 1 ] || [[ $said != *"deploy moved since this release was printed"* ]] \
                || [ "$(head_of deploy-signed)" != "$r5" ]; then
                fail "$case" "status $status, deploy-signed $(head_of deploy-signed): $said"
              fi

              rm -rf "$dir/origin.git"
              cp -r batch.git "$dir/origin.git"
              state "$pb" "$r1" "$r1"
              released batch "$b" "$r1 $b" "adds 19 commits in 3 merges, newest first:" --updates-by "$machine"
              batch_transcript=$said
              if [ "$(sed -n '/^  adds /,/^    updates/{//!p}' <<<"$said")" != "$people" ]; then
                fail batch-people "$said"
              fi
              # The command printed for the updates left out lists them all.
              updates=$(sed -n '/^    updates, merged by machine: 17$/,/^  [^ ]/{//!p}' <<<"$said")
              command=$(sed -n 's/^      and 2 more; all 17: git //p' <<<"$updates")
              if [ "$(grep -c '^      [0-9a-f]* .* chore(deps): update ' <<<"$updates")" != 15 ] \
                || [ "$(eval "git -C $dir/origin.git ''${command:-version}" | grep -c 'chore(deps): update ')" != 17 ]; then
                fail batch-updates "$said"
              fi
              [[ $said = *$'\n'"  CHANGES KEYS OR WHO MAY RELEASE: vars/"$'\n'* ]] || fail batch-keys "$said"

              state "$pb" - -
              released batch-first "$b" "$b" "20 commits since the repository's first, the newest being
            $(line keyed)
              deploy-signed holds nothing" --updates-by "$machine"
            }
            # against NAME PROGRAM: every case in a directory of its own, the
            # failed ones listed in NAME/failed.
            against() {
              name=$1 prog=$2 dir=$TMPDIR/run/$1
              mkdir -p "$dir"
              cp -r origin.git "$dir/origin.git"
              : >"$dir/failed"
              cases
              printf '%s\n' "$transcript" >"$dir/transcript"
              printf '%s\n' "$batch_transcript" >"$dir/batch-transcript"
              printf '%s\n' "$all_transcript" >"$dir/all-transcript"
            }

            against real ${lib.getExe (releaseDeploy "real" { })} | tee real.log
            [ ! -s run/real/failed ] || exit 1
            echo "--- one release, as the terminal shows it"
            sed 's/^/| /' run/real/transcript
            echo "--- one of a batch"
            sed 's/^/| /' run/real/batch-transcript
            echo "--- one to all servers at once"
            sed 's/^/| /' run/real/all-transcript
            echo "---"
            ${lib.concatStrings (
              lib.mapAttrsToList (name: change: ''
                (against ${name} ${lib.getExe (releaseDeploy name change)} >${name}.log) &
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
              '') mutants
            )}
            [ "$wrong" = 0 ]

            # The output, for advance-deploy-rehearsal: the command's own
            # releases, the first and the one on it, and commits that each
            # break one rule of a release, signed with the same key, which
            # stays behind.
            name=output prog=${lib.getExe (releaseDeploy "real" { })} dir=$TMPDIR/run/output
            mkdir -p "$dir"
            cp -r origin.git "$dir/origin.git"
            : >"$dir/failed"
            repository=$dir/origin.git
            state "$p1" - -
            released first "$c1" "$c1" "the first release"
            first=$(head_of deploy-signed)
            state "$p5" "$first" "$first"
            released forward "$c5" "$first $c5" "adds 4 commits"
            forward=$(head_of deploy-signed)
            trailer=$'\nServers: all at once'
            released at_once "$c5" "$first $c5" "TO ALL AT ONCE" --all
            at_once=$(head_of deploy-signed)
            state "$p1" - -
            released at_once_first "$c1" "$c1" "TO ALL AT ONCE" --all
            at_once_first=$(head_of deploy-signed)
            # reworded COMMIT MESSAGE: COMMIT, its signature kept, with another
            # message.
            reworded() {
              { git -C "$repository" cat-file commit "$1" | sed '/^$/,$d'; printf '\n%s' "$2"; } \
                | git -C "$repository" hash-object -t commit -w --stdin
            }
            plain="deploy: main $c5

            Main: $c5"
            [ ! -s "$dir/failed" ] || exit 1
            on() { commit "$repository" "$@"; }
            {
              echo "c1=$c1 c2=$c2 c3=$c3 c5=$c5 p1=$p1 p5=$p5"
              echo "first=$first forward=$forward"
              echo "unsigned=$(on "$c5" "$c5" none "$first" "$c5")"
              echo "unlisted=$(on "$c5" "$c5" unlisted "$first" "$c5")"
              echo "other_tree=$(on "$c3" "$c5" steering "$first" "$c5")"
              echo "unproposed=$(on "$c2" "$c2" steering "$first" "$c2")"
              echo "off_head=$(on "$c5" "$c5" steering "$c1" "$c5")"
              echo "without_main=$(on "$c5" "$c5" steering "$first")"
              echo "backwards=$(on "$c3" "$c3" steering "$forward" "$c3")"
              echo "pside=$pside off_main=$(on "$side" "$side" steering "$first" "$side")"
              nameless=$(git -C "$repository" commit-tree "$c1^{tree}" -p "$first" -m "names no main commit")
              echo "nameless=$nameless on_nameless=$(on "$c5" "$c5" steering "$nameless" "$c5")"
              echo "at_once=$at_once at_once_first=$at_once_first"
              echo "at_once_added=$(reworded "$forward" "$plain$trailer") at_once_removed=$(reworded "$at_once" "$plain")"
              echo "at_once_unsigned=$(TRAILER=$trailer on "$c5" "$c5" none "$first" "$c5")"
              echo "at_once_twice=$(TRAILER=$trailer$trailer on "$c5" "$c5" steering "$first" "$c5")"
              echo "at_once_other=$(TRAILER=$'\nServers: magnetite' on "$c5" "$c5" steering "$first" "$c5")"
              echo "on_at_once=$(on "$c6" "$c6" steering "$at_once" "$c6") p6=$p6"
              echo "two_trailers=$(TRAILER=$'\nNeeds-Push: pyrite' on "$c5" "$c5" steering "$first" "$c5")"
            } >ids
            mkdir $out
            cp ids allowed $out/
            cp -r "$repository" $out/origin.git
            i=0
            for id in $(sed 's/^[a-z_0-9]*=//' <(tr ' ' '\n' <ids)); do
              git -C $out/origin.git update-ref "refs/kept/$i" "$id"
              i=$((i + 1))
            done
            for branch in deploy-proposed deploy deploy-signed; do
              git -C $out/origin.git update-ref -d "refs/heads/$branch"
            done
            cp run/real/transcript $out/
          '';
    };
}
