# checks.x86_64-linux.advance-deploy-rehearsal: pkgs/by-name/advance-deploy
# run as built against local bare repositories, then each mutant below, built
# with one rule removed, which must fail exactly the cases listed for it. No
# private key is here, and it reaches no forge: git's signing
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
        ''"-m", message_of(main))''
        ''"-m", message_of(main) + "\nNeeds-Push: pyrite")''
      ];
      fails = [
        "first"
        "forward"
        "merge"
      ];
    };
    proposes-to-deploy = {
      program = [
        "push(PROPOSED, new)"
        ''[push(b, new) for b in (PROPOSED, "deploy")]''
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
        ''git("push", "--quiet", "origin"''
        ''git("push", "--quiet", "--force", "origin"''
      ];
      fails = [
        "overtaken-proposal"
        "overtaken-twice"
      ];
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
            heads() { echo "$(head_of deploy-proposed) $(head_of deploy)"; }
            run() {
              before=$(heads)
              status=0
              said=$("$prog" "$1" --remote "file://$repository" "''${@:2}" 2>&1) || status=$?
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
            cases() {
              repository=$dir/main.git
              git -C "$repository" update-ref refs/heads/deploy "$m1"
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

            }
            # against NAME PROGRAM: every case in a directory of its own, the
            # failed ones listed in NAME/failed.
            against() {
              name=$1 prog=$2 dir=$TMPDIR/run/$1
              mkdir -p "$dir"
              cp -r main.git "$dir/main.git"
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
