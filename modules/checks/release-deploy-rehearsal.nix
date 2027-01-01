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
      fails = [
        "unproposed"
        "outsider-asked"
        "main-ahead-asked"
      ];
    };
    backwards-allowed = {
      branch = [
        "if current is not None and not is_ancestor(current, main):"
        "if False:"
      ];
      fails = [
        "backwards"
        "stray-backwards"
        "on-trailered"
      ];
    };
    off-main-allowed = {
      branch = [
        ''if not is_ancestor(main, "refs/heads/main"):''
        "if False:"
      ];
      fails = [ "off-main" ];
    };
    strays-believed = {
      branch = [
        "                continue\n"
        "                pass\n"
      ];
      fails = [
        "unsigned-deploy"
        "stray-cleared"
        "stray-backwards"
        "other-keys"
      ];
    };
    first-parents-read = {
      branch = [
        ''"rev-list", "--topo-order"''
        ''"rev-list", "--first-parent", "--topo-order"''
      ];
      fails = [
        "stray-backwards"
        "stray-cleared"
      ];
    };
    # `deploy` holds releases that carry a second trailer.
    trailered-deploy-unread = {
      branch = [
        "if len(mains) == 1 and"
        "if len(mains) == 1 and len(trailers(message)) == 1 and"
      ];
      fails = [
        "on-trailered"
      ];
    };
    stray-left = {
      program = [
        "if main == current and not strays:"
        "if main == current:"
      ];
      fails = [ "stray-cleared" ];
    };
    stray-unsaid = {
      program = [
        "    if current and strays:\n"
        "    if False:\n"
      ];
      fails = [
        "nameless-deploy"
        "unsigned-deploy"
        "stray-cleared"
      ];
    };
    no-release-unsaid = {
      program = [
        "        if head:\n            say(f\"  WARNING"
        "        if False:\n            say(f\"  WARNING"
      ];
      fails = [ "other-keys" ];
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
    main-beside-taken = {
      program = [
        ''if not is_ancestor("refs/heads/main", expected) and not is_ancestor(expected, "refs/heads/main"):''
        "if False:"
      ];
      fails = [ "main-beside" ];
    };
    main-ahead-refused = {
      program = [
        ''if not is_ancestor("refs/heads/main", expected) and not is_ancestor(expected, "refs/heads/main"):''
        ''if not is_ancestor("refs/heads/main", expected):''
      ];
      fails = [
        "main-ahead"
        "main-ahead-asked"
      ];
    };
    outsiders-offered = {
      program = [
        "if main in history]"
        "if main in history or True]"
      ];
      fails = [
        "outsider-passed-by"
        "outsider-asked"
        "main-ahead"
        "main-ahead-asked"
      ];
    };
    unverified = {
      program = [
        "    require_verified(new, allowed_signers, f\"{new[:12]} does not verify against {allowed_signers}\")\n"
        "    if False:\n        require_verified(new, allowed_signers, f\"{new[:12]} does not verify against {allowed_signers}\")\n"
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
        "signed_copy(deploy_commit(main, head), key, private)"
        "signed_copy(deploy_commit(proposed_mains(fetch_branch(PROPOSED))[0], head), key, private)"
      ];
      fails = [
        "named-older"
        "proposed-while-reading"
        "outsider-passed-by"
        "main-ahead"
      ];
    };
    deploy-overwritten = {
      program = [
        (lib.concatStrings [
          "    if at is not None and not is_ancestor(at, new):\n"
          "        raise Refusal(f\"{DEPLOY} moved to {at[:12]} after this release was prepared, so the release is no longer based on its head; run the command again\")\n"
          "    try:\n"
          "        pushed = git(\"push\", \"--quiet\", "
        ])
        (lib.concatStrings [
          "    if at is not None and not is_ancestor(at, new):\n"
          "        say(at)\n"
          "    try:\n"
          "        pushed = git(\"push\", \"--quiet\", \"--force\", "
        ])
      ];
      fails = [ "deploy-moved-while-signing" ];
    };
    not-asked-before-push = {
      program = [
        "if at is not None and not is_ancestor(at, new):"
        "if at is not None and not is_ancestor(at, new) and False:"
      ];
      fails = [ "deploy-moved-while-signing" ];
    };
    refused-push-unsaid = {
      program = [
        "if holds != new:"
        "if holds != new and False:"
      ];
      fails = [ "refused-push" ];
    };
    push-outcome-assumed = {
      program = [
        "raise Unsettled(f\"stopped"
        "raise Refusal(f\"stopped"
      ];
      fails = [ "interrupted-push" ];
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
            # A commit that is no release names main's newest commit and has
            # the older release as its first parent, the newer as its second.
            stray=$(commit origin.git "$c6" "$c6" none "$r1" "$r5" "$c6")
            trailered=$(TRAILER=$'\nServers: all at once' commit origin.git "$c5" "$c5" steering "$r1" "$c5")
            lone=$(commit origin.git "$c1" "$c1" unlisted "$c1")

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
            # state PROPOSED DEPLOY: the branches before a case, `-`
            # for none, with a device that holds the stand-in key.
            state() {
              local branch
              for branch in deploy-proposed deploy; do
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
              before="$(head_of deploy-proposed) $(head_of deploy)"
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
                || [ "$(head_of deploy-proposed) $(head_of deploy)" != "$before" ]; then
                fail "$case" "status $status, deploy $(head_of deploy) (were $before): $said"
              fi
            }
            # unchanged CASE TEXT ARGS...: exit 0 with TEXT, asking nothing.
            unchanged() {
              case=$1
              local text=$2
              shift 2
              run "" "$@"
              if [ "$status" != 0 ] || [[ $said != *"$text"* ]] || [[ $said = *"Type yes"* ]] \
                || [ "$(head_of deploy)" != "''${before##* }" ]; then
                fail "$case" "status $status, deploy $(head_of deploy) (were $before): $said"
              fi
            }
            # released CASE MAIN PARENTS TEXT ARGS...: deploy holds a
            # release of MAIN with PARENTS, signed by the stand-in key.
            released() {
              case=$1
              local main=$2 parents=$3 text=$4 new
              shift 4
              run "yes\n" "$@"
              new=$(head_of deploy)
              if [ "$status" != 0 ] || [[ $said != *"$text"* ]] || [ "$new" = - ] \
                || [ "$(git -C "$dir/origin.git" log -1 --format=%P "$new")" != "$parents" ] \
                || [ "$(git -C "$dir/origin.git" rev-parse "$new^{tree}")" != "$(git -C "$dir/origin.git" rev-parse "$main^{tree}")" ] \
                || [ "$(git -C "$dir/origin.git" log -1 --format=%B "$new")" != "$(printf 'deploy: main %s\n\nMain: %s' "$main" "$main")" ] \
                || ! git -C "$dir/origin.git" -c gpg.ssh.allowedSignersFile="$TMPDIR/allowed" verify-commit "$new" 2>/dev/null; then
                fail "$case" "status $status, deploy $new: $said"
              fi
            }

            cases() {
              state - -
              refused no-proposal "deploy-proposed does not exist" "yes\n"
              state "$p1" -
              ALLOWED=$TMPDIR/allowed-none refused no-signer "names no signer" "yes\n"
              refused declined "not confirmed, so nothing was signed" "no\n"
              refused no-answer "not confirmed, so nothing was signed" ""
              state "$p1" -
              released first "$c1" "$c1" "covers everything on main up to this commit, 1 commit since the repository's first, the newest being" --key keys/steering
              [[ $said = *"Release 1, main $c1"$'\n'* ]] || fail first "$said"

              state "$p5" "$r1"
              refused unproposed "main ''${c2:0:12} was not proposed" "yes\n" "$c2"
              refused no-commit "names no known commit" "yes\n" 0123456789abcdef0123456789abcdef01234567
              refused no-id "'main' is not a commit id" "yes\n" main
              refused unlisted-key "unlisted is not among the signers" "yes\n" --key keys/unlisted
              unchanged current "is the current release; nothing to release" "$c1"

              released device "$c5" "$r1 $c5" "Signing with stand-in steering"
              transcript=$said
              case=merges
              if [[ $said != *"on main, which is 1 commit ahead of it"*"adds 4 commits"*"fix: five"*"docs: four?[2J"*"feat: three"*"fix: two"* ]]; then
                fail merges "$said"
              fi
              unchanged current "is the current release; nothing to release"
              state "$p5" "$r1"
              released named-older "$c3" "$r1 $c3" "2 newer proposed commits stay unreleased" "''${c3:0:12}"

              case=servers
              [[ $transcript = *"TO pyrite, cinnabar and magnetite: each takes it as soon as its own rules allow"* ]] || fail servers "$transcript"

              state "$pside" "$r1"
              refused off-main "''${side:0:12} is not on main, though deploy-proposed names it" "yes\n"
              # The newest commit the caller vouches for.
              state "$pside" "$r1"
              refused main-beside "main is at ''${c6:0:12}, which has diverged from ''${side:0:12}" "yes\n" --main "$side"
              refused main-unknown "the repository has no commit 0123456789ab" "yes\n" --main 0123456789abcdef0123456789abcdef01234567
              released outsider-passed-by "$c5" "$r1 $c5" "WARNING: ignoring 1 commit on deploy-proposed outside the history of ''${c6:0:12}" --main "$c6"
              state "$pside" "$r1"
              refused outsider-asked "main ''${side:0:12} was not proposed" "yes\n" --main "$c6" "$side"
              # main holds more than the caller vouches for, and all of it was proposed.
              state "$p6" "$r1"
              refused main-ahead-asked "main ''${c6:0:12} was not proposed" "yes\n" --main "$c5" "$c6"
              released main-ahead "$c5" "$r1 $c5" "WARNING: ignoring 1 commit on deploy-proposed outside the history of ''${c5:0:12}" --main "$c5"
              # main is not yet where the caller says it must come to.
              state "$p5" "$r1"
              git -C "$dir/origin.git" update-ref refs/heads/main "$c5"
              released main-behind "$c5" "$r1 $c5" "Release 2, main $c5" --main "$c6"
              git -C "$dir/origin.git" update-ref refs/heads/main "$c6"

              state "$p5" "$nameless"
              released nameless-deploy "$c5" "$nameless $c5" "WARNING: 1 commit on deploy above the newest release"

              state "$p6" "$r5"
              refused backwards "main ''${c3:0:12} does not descend from the released main ''${c5:0:12}" "yes\n" "$c3"
              state "$p5" "$foreign"
              released unsigned-deploy "$c5" "$foreign $c5" "WARNING: 1 commit on deploy above the newest release"
              state "$p5" "$stray"
              released stray-cleared "$c5" "$stray $c5" "WARNING: 1 commit on deploy above the newest release"
              state "$p5" "$stray"
              refused stray-backwards "main ''${c3:0:12} does not descend from the released main ''${c5:0:12}" "yes\n" "$c3"
              state "$p6" "$trailered"
              refused on-trailered "main ''${c3:0:12} does not descend from the released main ''${c5:0:12}" "yes\n" "$c3"
              released on-trailered "$c6" "$trailered $c6" "on the current release, main ''${c5:0:12}"
              [[ $said = *$'\n'"Release 3, main $c6"$'\n'* ]] || fail on-trailered "$said"
              state "$p5" "$lone"
              released other-keys "$c5" "$lone $c5" "WARNING: no commit on deploy is signed by a listed release key, so this program sees no release"
              [[ $said != *"above the newest release"* ]] || fail other-keys "$said"

              state "$p5" "$r1"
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

              state "$p5" "$r1"
              during sign 'kill -INT "$PROGRAM"' "exec ${pkgs.coreutils}/bin/sleep 1"
              refused interrupted "stopped; nothing was released" "yes\n"
              state "$p5" "$r1"
              during sign 'kill -TERM "$PROGRAM"' "exec ${pkgs.coreutils}/bin/sleep 1"
              refused terminated "stopped; nothing was released" "yes\n"

              # Stopped once the repository holds the release but before git
              # says so: the program does not claim to know, and the next run
              # does.
              state "$p5" "$r1"
              during sign 'echo "$PROGRAM" >program'
              { echo "#!${pkgs.runtimeShell}"; echo "kill -INT \$(cat $dir/program)"; echo "exec ${pkgs.coreutils}/bin/sleep 1"; } \
                >"$dir/origin.git/hooks/post-receive"
              chmod +x "$dir/origin.git/hooks/post-receive"
              case=interrupted-push
              run "yes\n"
              rm "$dir/origin.git/hooks/post-receive"
              if [ "$status" != 1 ] || [[ $said != *"run the command again, which says whether deploy holds it"* ]] \
                || [[ $said = *"nothing was released"* ]] || [ "$(head_of deploy)" = "$r1" ]; then
                fail "$case" "status $status, deploy $(head_of deploy): $said"
              fi
              unchanged interrupted-push "is the current release"

              state "$p5" "$r1"
              # A proposal lands after the release was printed: the release is
              # of the commit that was printed, and the next run offers c6.
              during read "git -C origin.git update-ref refs/heads/deploy-proposed $p6"
              released proposed-while-reading "$c5" "$r1 $c5" "release 2, main ''${c5:0:12}, is on deploy as"
              [ "$(head_of deploy-proposed)" = "$p6" ] || fail proposed-while-reading "no proposal landed"
              state "$p6" "$r1"
              during sign "git -C origin.git update-ref refs/heads/deploy $r5"
              case=deploy-moved-while-signing
              run "yes\n"
              if [ "$status" != 1 ] || [[ $said != *"after this release was prepared, so the release is no longer based on its head"* ]] \
                || [ "$(head_of deploy)" != "$r5" ]; then
                fail "$case" "status $status, deploy $(head_of deploy): $said"
              fi

              # The forge refuses the push, as a rule on the branch does.
              state "$p5" "$r1"
              printf '#!%s\necho "a rule forbids it" >&2\nexit 1\n' ${pkgs.runtimeShell} >"$dir/origin.git/hooks/pre-receive"
              chmod +x "$dir/origin.git/hooks/pre-receive"
              refused refused-push "a rule forbids it" "yes\n"
              [[ $said = *"nothing was released"* ]] || fail refused-push "$said"
              rm "$dir/origin.git/hooks/pre-receive"

              rm -rf "$dir/origin.git"
              cp -r batch.git "$dir/origin.git"
              state "$pb" "$r1"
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

              state "$pb" -
              released batch-first "$b" "$b" "20 commits since the repository's first, the newest being
            $(line keyed)" --updates-by "$machine"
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
            }

            against real ${lib.getExe (releaseDeploy "real" { })} | tee real.log
            [ ! -s run/real/failed ] || exit 1
            echo "--- one release, as the terminal shows it"
            sed 's/^/| /' run/real/transcript
            echo "--- one of a batch"
            sed 's/^/| /' run/real/batch-transcript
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

            touch $out
          '';
    };
}
