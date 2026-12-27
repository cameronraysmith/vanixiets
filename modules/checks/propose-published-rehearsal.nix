# checks.x86_64-linux.propose-published-rehearsal: pkgs/by-name/propose-published
# run as built, with the real advance-deploy, against a local bare repository
# whose main is a published commit. Then each mutant below, built with one rule
# removed, is run and must fail exactly the cases listed for it. The check
# reaches no forge: git's insteadOf turns the https:// target into the local
# repository, and a stand-in for ssh, which records the settings the real ssh
# reads from its arguments, serves the SSH target from it. Where a credential
# goes is read from a stand-in for advance-deploy that prints what it was given.
{ config, lib, ... }:
let
  mutate = config.flake.lib.rehearsalMutant;
  program = builtins.readFile ../../pkgs/by-name/propose-published/propose-published.sh;
  advance = builtins.readFile ../../pkgs/by-name/advance-deploy/advance_deploy.py;
  # name -> what the mutant replaces, in the program or in advance_deploy.py,
  # and the cases that must fail against it.
  mutants = {
    main-unread = {
      advance = [
        "if head != commit:"
        "if False:"
      ];
      fails = [ "moved-on" ];
    };
    tree-unread = {
      advance = [
        "if carried != tree:"
        "if False:"
      ];
      fails = [
        "other-files"
        "other-directory"
      ];
    };
    whole-checkout = {
      program = [
        "'HEAD:./'"
        "'HEAD:'"
      ];
      fails = [
        "proposed"
        "again"
        "lost"
        "https"
        "ssh"
        "ssh-address"
      ];
    };
    token-optional = {
      program = [
        ''[ -n "$token" ]''
        "true"
      ];
      fails = [
        "no-token"
        "empty-token"
      ];
    };
    target-optional = {
      program = [
        ''|| [ -z "$1" ] ''
        ""
      ];
      fails = [ "no-target" ];
    };
    token-for-every-host = {
      program = [
        ''"http.''${BASH_REMATCH[1]}/.extraHeader"''
        "http.extraHeader"
      ];
      fails = [ "https" ];
    };
    credentials-handed-on = {
      program = [
        "unset PUBLISH_TOKEN PUBLISH_KEY_FILE\n"
        ""
      ];
      fails = [
        "https"
        "ssh"
        "ssh-address"
      ];
    };
    key-optional = {
      program = [
        ''[ -n "$key" ]''
        "true"
      ];
      fails = [
        "no-key"
      ];
    };
    key-unread = {
      program = [
        ''{ [ -f "$key" ] && [ -r "$key" ]; }''
        "true"
      ];
      fails = [ "lost-key" ];
    };
    both-taken = {
      program = [
        ''[ -z "$token" ]''
        "true"
      ];
      fails = [ "ssh-with-both" ];
    };
    both-taken-https = {
      program = [
        ''[ -z "$key" ]''
        "true"
      ];
      fails = [ "https-with-both" ];
    };
    other-keys-offered = {
      program = [
        " -o IdentitiesOnly=yes -o IdentityAgent=none"
        ""
      ];
      fails = [
        "ssh"
        "ssh-address"
      ];
    };
    own-config-read = {
      program = [
        " -F none"
        ""
      ];
      fails = [
        "ssh"
        "ssh-address"
      ];
    };
    any-host-trusted = {
      program = [
        "StrictHostKeyChecking=yes"
        "StrictHostKeyChecking=accept-new"
      ];
      fails = [
        "ssh"
        "ssh-address"
      ];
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
      testSizes.checks.propose-published-rehearsal = {
        class = "medium";
        measured = false;
      };
      checks.propose-published-rehearsal =
        let
          # The settings a run's ssh would use, then the repository. `-G`
          # connects nowhere, and the arguments before the host are ssh's own.
          serves = pkgs.writeShellScriptBin "ssh" ''
            {
              echo "arguments: ''${*:1:$#-1}"
              echo "variables: ''${PUBLISH_TOKEN-none} ''${PUBLISH_KEY_FILE-none}"
              ${lib.getExe pkgs.openssh} -G "$@" | grep -E '^(user|hostname|identityfile|identitiesonly|identityagent|batchmode|stricthostkeychecking|globalknownhostsfile|proxycommand) '
              cat "$(${lib.getExe pkgs.openssh} -G "$@" | sed -n 's/^userknownhostsfile //p')"
            } >"$SSH_SAID"
            cd "$SSH_ROOT"
            # An ssh:// path starts at the root.
            exec sh -c "$(sed "s|'/|'|" <<<"''${*: -1}")"
          '';
          build =
            name: change: advance-deploy:
            lib.getExe (
              self'.packages.propose-published.override {
                inherit advance-deploy;
                openssh = serves;
                knownHosts = "forge.invalid stand-in\n";
                programText = mutate name program (change.program or null);
              }
            );
          real =
            name: change:
            build name change (
              self'.packages.advance-deploy.override {
                programText = mutate name advance (change.advance or null);
              }
            );
          prints =
            name: change:
            build name change (
              pkgs.writeShellScriptBin "advance-deploy" ''
                printf '%s\n' "arguments: $*" "credentials: ''${PUBLISH_TOKEN-none} ''${PUBLISH_KEY_FILE-none}" \
                  "github: $(git config --get-urlmatch http.extraHeader https://github.com/a/b.git || echo none)" \
                  "elsewhere: $(git config --get-urlmatch http.extraHeader https://example.org/a/b.git || echo none)"
              ''
            );
        in
        pkgs.runCommand "propose-published-rehearsal" { nativeBuildInputs = [ pkgs.git ]; } ''
          export HOME=$TMPDIR GIT_CONFIG_NOSYSTEM=1
          export GIT_AUTHOR_NAME=rehearsal GIT_AUTHOR_EMAIL=rehearsal@example.invalid
          export GIT_COMMITTER_NAME=rehearsal GIT_COMMITTER_EMAIL=rehearsal@example.invalid
          git config --global init.defaultBranch main
          git config --global include.path "$TMPDIR/forge.config"
          cd "$TMPDIR"

          git init -q --template= --bare main.git
          git -C main.git config uploadpack.allowFilter true
          git init -q --template= source
          mkdir -p source/some/directory source/some/other
          echo other >source/some/other/file
          git init -q --template= published
          # built TEXT: the directory's file holds TEXT in the source's HEAD.
          built() {
            echo "$1" >source/some/directory/file
            git -C source add -A; git -C source commit -q -m "source $1"
          }
          # publish TEXT: main becomes a commit of TEXT, whose id it prints.
          publish() {
            echo "$1" >published/file
            git -C published add -A; git -C published commit -q -m "published $1"
            git -C published push -q "file://$TMPDIR/main.git" main
            git -C published rev-parse HEAD
          }
          built one; c1=$(publish one)
          c2=$(publish two)
          git -C main.git update-ref refs/heads/main "$c1"

          fail() { echo "$1" >>"$dir/failed"; echo "$name: $1: $2"; }
          heads() { git -C "$repository" for-each-ref --format='%(refname) %(objectname)'; }
          run() {
            before=$(heads)
            status=0
            said=$("$@" 2>&1) || status=$?
          }
          # refused CASE TEXT PROGRAM ARGS...: the run fails with TEXT, and no
          # branch moves.
          refused() {
            local case=$1 text=$2
            shift 2
            run "$@"
            if [ "$status" = 0 ] || [[ $said != *"$text"* ]] || [ "$(heads)" != "$before" ]; then
              fail "$case" "status $status, branches $(heads) (were $before): $said"
            fi
          }
          # proposes CASE COMMIT COUNT: the run succeeds, and deploy-proposed is
          # a line of COUNT proposals whose newest names COMMIT.
          proposes() {
            run "$prog" "$target" "$2" "$source"
            if [ "$status" != 0 ] \
              || [ "$(git -C "$repository" log -1 --format=%s deploy-proposed)" != "deploy: main $2" ] \
              || [ "$(git -C "$repository" rev-list --first-parent --count main..deploy-proposed)" != "$3" ]; then
              fail "$1" "status $status, branches $(heads) (were $before): $said"
            fi
          }

          cases() {
            repository=$dir/main.git target=https://forge.invalid/main.git source=$TMPDIR/source/some/directory
            export PUBLISH_TOKEN=stand-in-token

            refused no-arguments "usage:" "$prog"
            refused no-target "usage:" "$prog" "" "$c1" "$source"
            refused no-commit "usage:" "$prog" "$target" "" "$source"
            refused unknown-target "deploy-proposed not moved" "$prog" https://forge.invalid/nowhere.git "$c1" "$source"
            refused no-directory "is no directory of a git checkout" "$prog" "$target" "$c1" "$TMPDIR"
            refused empty-token "PUBLISH_TOKEN is not set" env PUBLISH_TOKEN= "$prog" "$target" "$c1" "$source"
            refused no-token "PUBLISH_TOKEN is not set" env -u PUBLISH_TOKEN "$prog" "$target" "$c1" "$source"
            refused other-directory "carries other files" "$prog" "$target" "$c1" "$TMPDIR/source/some/other"

            proposes proposed "$c1" 1
            proposes again "$c1" 1
            [ "$(heads)" = "$before" ] || fail again "a second run moved a branch: $(heads)"
            # The source goes on before the next commit is published.
            built two
            refused other-files "carries other files" "$prog" "$target" "$c1" "$source"
            # main goes on after the commit was published and before the run.
            git -C "$repository" update-ref refs/heads/main "$c2"
            built one
            refused moved-on "main is at ''${c2:0:12}, not at the published ''${c1:0:12}" "$prog" "$target" "$c1" "$source"
            # The run that published c2 ended before this one.
            built two
            proposes lost "$c2" 2

            # The token as a header for the target's own origin, and nowhere
            # else: not in the arguments, the environment or another host's
            # requests.
            run "$prints" https://github.com/owner/name.git "$c2" "$source"
            header="Authorization: Basic $(printf x-access-token:stand-in-token | base64 -w0)"
            want="arguments: propose --remote https://github.com/owner/name.git --rev $c2 --built-tree $(git -C "$source" rev-parse HEAD:./)
          credentials: none none
          github: $header
          elsewhere: none"
            [ "$status $said" = "0 $want" ] || fail https "status $status: $said"

            key="$dir/deploy key"
            refused https-with-both "PUBLISH_KEY_FILE is set" env PUBLISH_KEY_FILE="$key" "$prog" "$target" "$c2" "$source"
            refused other-address "is neither an https:// nor an SSH address" "$prog" "file://$repository" "$c2" "$source"
            unset PUBLISH_TOKEN
            target=git@forge.invalid:owner/name.git
            refused no-key "PUBLISH_KEY_FILE is not set" "$prog" "$target" "$c2" "$source"
            refused lost-key "names no readable file" env PUBLISH_KEY_FILE="$key" "$prog" "$target" "$c2" "$source"
            echo stand-in >"$key"
            export PUBLISH_KEY_FILE=$key
            refused ssh-with-both "PUBLISH_TOKEN is set" env PUBLISH_TOKEN=stand-in-token "$prog" "$target" "$c2" "$source"
            # The proposal goes through ssh with that key, the known_hosts
            # given and nothing else ssh could take from the machine.
            export SSH_ROOT=$dir SSH_SAID=$dir/ssh-said
            want="arguments: -F none -i $key -o IdentitiesOnly=yes -o IdentityAgent=none -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=KNOWN -o GlobalKnownHostsFile=/dev/null git@forge.invalid
          variables: none none
          batchmode yes
          forge.invalid stand-in
          globalknownhostsfile /dev/null
          hostname forge.invalid
          identitiesonly yes
          identityagent none
          identityfile $key
          stricthostkeychecking true
          user git"
            for case in ssh ssh-address; do
              [ $case = ssh ] || target=ssh://git@forge.invalid/owner/name.git
              git -C "$repository" update-ref -d refs/heads/deploy-proposed
              rm -f "$SSH_SAID"
              proposes $case "$c2" 1
              said=$(sed -E 's|UserKnownHostsFile=[^ ]*|UserKnownHostsFile=KNOWN|; s| -o SendEnv=GIT_PROTOCOL||' <(head -n 2 "$SSH_SAID") <(tail -n +3 "$SSH_SAID" | sort))
              [ "$said" = "$want" ] || fail $case "ssh was given: $said"
            done
            unset PUBLISH_KEY_FILE
          }
          # against NAME PROGRAM PRINTS: every case in a directory of its own,
          # the failed ones listed in NAME/failed.
          against() {
            name=$1 prog=$2 prints=$3 dir=$TMPDIR/run/$1
            mkdir -p "$dir"
            cp -r main.git "$dir/main.git"
            mkdir "$dir/owner"
            ln -s ../main.git "$dir/owner/name.git"
            printf '[url "file://%s/"]\n  insteadOf = https://forge.invalid/\n' "$dir" >forge.config
            git -C published push -q "file://$dir/main.git" "$c2:refs/kept/next"
            : >"$dir/failed"
            cases
          }

          against real ${real "real" { }} ${prints "real" { }}
          [ ! -s run/real/failed ] || exit 1
          wrong=0
          ${lib.concatStrings (
            lib.mapAttrsToList (name: change: ''
              built one
              against ${name} ${real name change} ${prints name change} >${name}.log 2>&1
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
