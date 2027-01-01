# flake.lib.releaseDeployRehearsal: what release-deploy-rehearsal and
# release-deploy-rehearsal-keys share. Both run the program as built, and its
# mutants, against local bare repositories, with a throwaway software key behind
# a stand-in for the security key.
#
# - releaseDeploy NAME CHANGE: the program with CHANGE's mutations of its text
#   (`program`) or of deploy_branch.py (`branch`), and CHANGE's nixVersions.
# - repositories: origin.git, whose main is the proposed commit c1, released as
#   r1, with `work` to make further commits in.
# - programRun: what one run of a program needs, and `against`.
# - mutantsFail: every mutant must fail exactly the cases it lists.
# - keysUnsaid: the mutation that prints no line about keys.
{ config, lib, ... }:
let
  inherit (config.flake.lib.fleetConvergence) principal;
  mutate = config.flake.lib.rehearsalMutant;
  program = builtins.readFile ../../pkgs/by-name/release-deploy/release_deploy.py;
  branch = builtins.readFile ../../pkgs/by-name/advance-deploy/deploy_branch.py;
in
{
  flake.lib.releaseDeployRehearsal =
    { pkgs, self' }:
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
          nixVersions = change.nixVersions or pkgs.nixVersions;
          programText = mutate name program (change.program or null);
          advance-deploy = self'.packages.advance-deploy.override {
            branchText = mutate name branch (change.branch or null);
          };
        };
    in
    {
      inherit releaseDeploy;
      nativeBuildInputs = [
        self'.packages.advance-deploy
        pkgs.git
        pkgs.openssh
      ];
      keysUnsaid = [
        "    for line in keys:\n"
        "    for line in []:\n"
      ];
      repositories = ''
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
        c1=$(main_commit 1 "feat: one"); p1=$(propose "$c1")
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
      '';
      programRun = ''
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
        run() {
          local answer=$1
          shift
          before="$(head_of deploy-proposed) $(head_of deploy)"
          status=0
          said=$(printf '%b' "$answer" | TMPDIR=$dir/tmp NIX_REMOTE=dummy:// NIX_CACHE_HOME=$dir/cache DEVICE=$dir/device SSH_AUTH_SOCK=$dir/agent "$prog" \
            --remote "file://$dir/origin.git" --allowed-signers "''${ALLOWED:-$TMPDIR/allowed}" \
            --server pyrite --server cinnabar --server magnetite "$@" 2>&1) || status=$?
          [ -z "$(ls "$dir/tmp")" ] || fail "$case" "left $(ls "$dir/tmp") behind"
        }
        # against NAME PROGRAM REPOSITORY: runs `cases` on a copy of the
        # repository, in a directory of its own, and lists the failed ones in
        # run/NAME/failed.
        against() {
          name=$1 prog=$2 dir=$TMPDIR/run/$1
          mkdir -p "$dir"
          cp -r "$3" "$dir/origin.git"
          : >"$dir/failed"
          cases
        }
      '';
      # `cases` against each mutant on a copy of `repository`.
      mutantsFail = repository: mutants: ''
        ${lib.concatStrings (
          lib.mapAttrsToList (name: change: ''
            (against ${name} ${lib.getExe (releaseDeploy name change)} ${repository} >${name}.log) &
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
      '';
    };
}
