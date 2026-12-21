# checks.x86_64-linux.clan-update-ask: the hand deploy's hold, comin wait and
# refusal of a Mac whose primary user has no desktop session.
# The script runs against stand-ins for nix, clan, ssh, dix, uname and id;
# ssh plays the target, whose record the real deploy-record-append writes and
# whose comin the real comin-idle-wait reads. The nix stand-in answers as
# personOf and the deployer's requesters do: crs58 and cameron are cameron,
# who has a steering key; runner has none; stranger is no flake user.
# Mutants that skip the hold, the release, the comin wait or the desktop
# session read, or update from the checkout rather than the recorded
# revision, must fail.
{ lib, ... }:
{
  perSystem =
    {
      pkgs,
      self',
      system,
      ...
    }:
    let
      deployed = "/nix/store/22222222222222222222222222222222-darwin-system-beta";
      previous = "/nix/store/11111111111111111111111111111111-darwin-system-beta";
      append = "/run/current-system/sw/bin/deploy-record-append";
      stubs = pkgs.symlinkJoin {
        name = "clan-update-ask-stubs";
        paths = [
          (pkgs.writeShellScriptBin "nix" ''
            case "$*" in
              "eval --json "*"#lib.hosts.beta "*) echo '{"deployUser":"op","fqdn":"beta.fixture","class":"darwin"}' ;;
              "eval --json "*"#lib.hosts.alpha "*) echo '{"deployUser":"root","fqdn":"alpha.fixture","class":"nixos"}' ;;
              "eval --raw "*"#lib.personOf --apply f: f \"crs58\"" | "eval --raw "*"#lib.personOf --apply f: f \"cameron\"") echo cameron ;;
              "eval --raw "*"#lib.personOf --apply f: f \"runner\"") echo runner ;;
              "eval --raw "*"#lib.personOf "*)
                echo "error: flake.lib.personOf: user is neither a flake.users key nor a flake.userAliases key" >&2
                exit 1
                ;;
              "eval --json "*"#lib.fleetDeployer.requestConfig "*) echo '{"cominWait":6,"probeTimeout":1}' ;;
              "eval "*"#lib.fleetDeployer.requesters --apply "*'r ? "cameron"'*) echo true ;;
              "eval "*"#lib.fleetDeployer.requesters --apply "*) echo false ;;
              # beta's primary user is ada; $FIXTURE/no-agents gives it no
              # launchd user agents.
              "eval --json "*"#darwinConfigurations."*)
                if [ -e "$FIXTURE/no-agents" ]; then
                  echo '{"primary":"ada","agents":false}'
                else
                  echo '{"primary":"ada","agents":true}'
                fi
                ;;
              "eval --raw "*)
                # $FIXTURE/dirty-clone: something writes into the clone.
                [ ! -e "$FIXTURE/dirty-clone" ] || touch "''${3%%#*}/stray"
                echo /nix/store/33333333333333333333333333333333-fixture.drv
                ;;
              "build "*"^*") echo ${deployed} ;;
              "build "*"^out") echo /nix/store/44444444444444444444444444444444-dix ;;
              *) exit 1 ;;
            esac
          '')
          (pkgs.writeShellScriptBin "clan" ''
            case "$1 $2" in
              "vars check") ;;
              "machines build") echo ${deployed} ;;
              "machines update")
                echo "update $*" >>"$FIXTURE/log"
                # The tree clan takes vars/ and sops/ from is its --flake.
                flake= prev=
                for a in "$@"; do
                  [ "$prev" != --flake ] || flake=$a
                  prev=$a
                done
                echo "tree $(git -C "$flake" rev-parse HEAD) $(git -C "$flake" status --porcelain --untracked-files=all | wc -l) $(cat "$flake/vars/recorded") $(test -e "$flake/vars/stale" && echo stale || echo clean)" >>"$FIXTURE/log"
                [ ! -e "$FIXTURE/fails-before" ] || exit 3
                echo ${deployed} >"$FIXTURE/current"
                deploy-record-append --file "$FIXTURE/record" "{\"host\":\"$3\",\"kind\":\"activation\",\"closure\":\"${deployed}\"}"
                [ ! -e "$FIXTURE/fails-after" ] || exit 3
                ;;
              *) exit 1 ;;
            esac
          '')
          (pkgs.writeShellScriptBin "ssh" ''
            while [ "$1" = -o ]; do shift 2; done
            target=$1
            shift
            cmd=$*
            echo "ssh $target $cmd" >>"$FIXTURE/log"
            [ ! -e "$FIXTURE/unreachable" ] || exit 255
            case $cmd in
              "test -x ${append}") [ -e "$FIXTURE/helper" ] ;;
              "readlink -f /run/current-system")
                [ ! -e "$FIXTURE/unreadable" ] || exit 255
                cat "$FIXTURE/current"
                ;;
              "${append} "* | "sudo ${append} "*)
                [ ! -e "$FIXTURE/append-fails" ] || exit 1
                eval "set -- ''${cmd#*${append} }"
                exec deploy-record-append --file "$FIXTURE/record" "$@"
                ;;
              *"/bin/dix diff "*) ;;
              # $FIXTURE/logged-out: the primary user has no desktop session.
              *"launchctl managername")
                if [ -e "$FIXTURE/logged-out" ]; then echo Background; else echo Aqua; fi
                ;;
              # $FIXTURE/comin is absent or the reads that find comin busy
              # before it is idle.
              *"comin status --json"*)
                busy=$(cat "$FIXTURE/comin" 2>/dev/null || echo absent)
                case $busy in
                  absent) echo absent ;;
                  0) echo ${lib.escapeShellArg cominIdle} ;;
                  *)
                    echo $((busy - 1)) >"$FIXTURE/comin"
                    echo ${lib.escapeShellArg cominBusy}
                    ;;
                esac
                ;;
              *) exit 1 ;;
            esac
          '')
          # $FIXTURE/no-root-key: the root identity file is missing.
          (pkgs.writeShellScriptBin "with-root-key" ''
            [ "$1" = --alone ] || exit 77
            shift
            [ ! -e "$FIXTURE/no-root-key" ] || exit 78
            [ "$1" = true ] || echo "with-root-key --alone $*" >>"$FIXTURE/log"
            exec "$@"
          '')
          (pkgs.writeShellScriptBin "dix" "")
          (pkgs.writeShellScriptBin "uname" ''cat "$FIXTURE/node"'')
          (pkgs.writeShellScriptBin "id" ''cat "$FIXTURE/account"'')
        ];
      };
      # The hold clan-update-ask writes, as the first line of the record.
      hold = pkgs.writeText "clan-update-ask-hold.jq" ''
        def t: sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601;
        .[0] | .host == $host and .kind == "hold" and .by == "cameron" and .session == "hand"
          and .commit == $rev and .closure == "${deployed}" and (.hold | test("^[0-9a-f]{12}$"))
          and ((.until | t) - (.ts | t) - 86400 | if . < 0 then -. else . end) <= 5
      '';
      # comin's `status --json`, building and deploying, and idle.
      cominState =
        busy:
        builtins.toJSON {
          builder = {
            is_evaluating = false;
            is_building = busy;
          };
          deployer = {
            is_deploying = busy;
            deployment.status = if busy then "running" else "done";
            generation_to_deploy = null;
          };
        };
      cominBusy = cominState true;
      cominIdle = cominState false;
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        clan-update-ask.class = "small";
      };
      checks.clan-update-ask =
        pkgs.runCommand "clan-update-ask"
          {
            nativeBuildInputs = [
              self'.packages.deploy-record-append
              self'.packages.comin-idle-wait
              pkgs.git
              pkgs.jq
            ];
            source = ../../pkgs/by-name/clan-update-ask/clan-update-ask.sh;
          }
          ''
            export PATH=${stubs}/bin:$PATH HOME=$TMPDIR
            failed=0
            fail() { echo "clan-update-ask: $1: $2"; failed=1; }

            # origin/main's revision records vars/recorded; the checkout is a
            # commit ahead of it and has an untracked file under vars/.
            git init -q "$TMPDIR/repo"
            mkdir "$TMPDIR/repo/vars"
            echo recorded >"$TMPDIR/repo/vars/recorded"
            git -C "$TMPDIR/repo" add vars
            git -C "$TMPDIR/repo" -c user.name=fixture -c user.email=fixture@example.org commit -q -m fixture
            git -C "$TMPDIR/repo" update-ref refs/remotes/origin/main HEAD
            rev=$(git -C "$TMPDIR/repo" rev-parse HEAD)
            echo ahead >"$TMPDIR/repo/vars/recorded"
            git -C "$TMPDIR/repo" -c user.name=fixture -c user.email=fixture@example.org commit -q -am ahead
            echo stale >"$TMPDIR/repo/vars/stale"

            # run <case> <host> <answer> [<script>]: one run against a fresh
            # target running ${previous} without comin, with the helper
            # installed, this host named node and the account crs58; $t is
            # the target, $status the program's exit status.
            run() {
              t=$TMPDIR/$1
              mkdir -p "$t"
              touch "$t/helper" "$t/log"
              echo node >"$t/node"
              echo crs58 >"$t/account"
              echo ${previous} >"$t/current"
              export FIXTURE=$t
              case $1 in
                local)
                  echo alpha >"$t/node"
                  echo cameron >"$t/account"
                  ;;
                stranger | runner) echo "$1" >"$t/account" ;;
                no-helper) rm "$t/helper" ;;
                append-fails | unreachable | fails-before | fails-after) touch "$t/$1" ;;
                unreadable) touch "$t/fails-before" "$t/unreadable" ;;
                mutant-release) touch "$t/fails-before" ;;
                comin-idle) echo 0 >"$t/comin" ;;
                comin-busy-idle) echo 1 >"$t/comin" ;;
                comin-busy | mutant-wait) echo 1000 >"$t/comin" ;;
                logged-out | mutant-session) touch "$t/logged-out" ;;
                no-root-key | dirty-clone) touch "$t/$1" ;;
                mutant-head) touch "$t/dirty-clone" ;;
                no-agents) touch "$t/no-agents" "$t/logged-out" ;;
              esac
              args=("$2")
              [ "$1" != extra-flag ] || args+=(--no-check)
              if (cd "$TMPDIR/repo" && echo "$3" | bash -o errexit -o nounset -o pipefail "''${4:-$source}" "''${args[@]}") >"$t/out" 2>&1; then
                status=0
              else
                status=$?
              fi
            }
            # record <host> <jq condition>: the hold is the record's first
            # line and the record meets the condition.
            record() {
              jq -se --arg host "$1" --arg rev "$rev" "($(cat ${hold})) and ($2)" "$t/record" >/dev/null 2>&1
            }
            held='length == 2 and (.[1] | .host == $host and .kind == "activation" and .closure == "${deployed}")'
            released='length == 2 and (.[0].hold as $h | .[1] | .host == $host and .kind == "release" and .release == $h and .by == "cameron")'
            updated() { grep -q '^update ' "$t/log"; }
            # waited: the hold, then comin's last read, then the update.
            waited() {
              awk '/deploy-record-append \047/ && !h { h = NR } /comin status --json/ { c = NR } /^update / { u = NR }
                END { exit !(h && c && h < c && c < u) }' "$t/log"
            }
            reads() { grep -c 'comin status --json' "$t/log" || true; }

            run remote beta y
            [ "$status" = 0 ] || fail remote "exit $status: $(cat "$t/out")"
            record beta "$held" || fail remote "the record is not the hold then the activation: $(cat "$t/record" 2>/dev/null)"
            grep -q "^ssh op@beta.fixture sudo ${append} '" "$t/log" \
              || fail remote "the hold was not appended with sudo on op@beta.fixture: $(cat "$t/log")"
            # The target has no comin, which is idle after one read as root.
            waited || fail remote "comin was not read between the hold and the update: $(cat "$t/log")"
            [ "$(reads)" = 1 ] || fail remote "comin was read $(reads) times, not once"
            grep -q "^ssh op@beta.fixture sudo sh -c " "$t/log" || fail remote "comin was not read with sudo: $(cat "$t/log")"
            # clan uploads the vars of the recorded revision, not the checkout's.
            grep -qx "tree $rev 0 recorded clean" "$t/log" \
              || fail remote "clan did not update from a clean tree at the recorded revision: $(cat "$t/log")"
            grep -qxF 'ssh op@beta.fixture sudo launchctl asuser "$(id -u -- ada)" sudo --user=ada -- launchctl managername' "$t/log" \
              || fail remote "the primary user's session was not read through asuser as ada with sudo: $(cat "$t/log")"

            # A Mac whose primary user has no desktop session is refused
            # before anything is built, held or activated; one without user
            # agents is not asked.
            run logged-out beta y
            [ "$status" = 1 ] || fail logged-out "exit $status, not 1: $(cat "$t/out")"
            ! updated || fail logged-out "the host was updated"
            [ ! -e "$t/record" ] || fail logged-out "the record changed: $(cat "$t/record")"
            ! grep -q 'dix diff' "$t/log" || fail logged-out "the program went on to the diff: $(cat "$t/log")"
            grep -qF "clan-update-ask: ada is not logged in at beta's desktop, and nix-darwin loads user agents in ada's desktop session, so the activation would abort partway; log in as ada" "$t/out" \
              || fail logged-out "no message naming the host, the user and the login: $(cat "$t/out")"

            run no-agents beta y
            [ "$status" = 0 ] || fail no-agents "exit $status: $(cat "$t/out")"
            record beta "$held" || fail no-agents "the record is not the hold then the activation: $(cat "$t/record" 2>/dev/null)"
            ! grep -q managername "$t/log" || fail no-agents "the session was read: $(cat "$t/log")"

            run local alpha y
            [ "$status" = 0 ] || fail local "exit $status: $(cat "$t/out")"
            record alpha "$held" || fail local "the record is not the hold then the activation: $(cat "$t/record" 2>/dev/null)"
            grep -q "^ssh root@localhost ${append} '" "$t/log" \
              || fail local "the hold was not appended without sudo on root@localhost: $(cat "$t/log")"
            grep -q "^ssh root@localhost sh -c " "$t/log" || fail local "comin was not read without sudo: $(cat "$t/log")"

            for c in stranger runner; do
              run "$c" beta y
              [ "$status" != 0 ] || fail "$c" "the program succeeded"
              [ ! -s "$t/log" ] || fail "$c" "the program went on: $(cat "$t/log")"
              [ ! -e "$t/record" ] || fail "$c" "the record changed: $(cat "$t/record")"
            done

            run declined beta n
            [ "$status" = 0 ] || fail declined "exit $status: $(cat "$t/out")"
            [ ! -e "$t/record" ] || fail declined "the record changed: $(cat "$t/record")"
            ! updated || fail declined "the host was updated"

            run no-helper beta y
            [ "$status" = 0 ] || fail no-helper "exit $status: $(cat "$t/out")"
            jq -se 'length == 1 and .[0].kind == "activation"' "$t/record" >/dev/null 2>&1 \
              || fail no-helper "the record is not one activation: $(cat "$t/record" 2>/dev/null)"

            for c in append-fails unreachable; do
              run "$c" beta y
              [ "$status" != 0 ] || fail "$c" "the program succeeded"
              ! updated || fail "$c" "the host was updated"
              [ ! -e "$t/record" ] || fail "$c" "the record changed: $(cat "$t/record")"
            done

            run fails-before beta y
            [ "$status" = 3 ] || fail fails-before "exit $status, not clan's 3: $(cat "$t/out")"
            record beta "$released" || fail fails-before "the record is not the hold then its release: $(cat "$t/record" 2>/dev/null)"

            run fails-after beta y
            [ "$status" = 3 ] || fail fails-after "exit $status, not clan's 3: $(cat "$t/out")"
            record beta "$held" || fail fails-after "the record is not the hold then the activation: $(cat "$t/record" 2>/dev/null)"

            run unreadable beta y
            [ "$status" = 3 ] || fail unreadable "exit $status, not clan's 3: $(cat "$t/out")"
            record beta 'length == 1' || fail unreadable "the record is not the hold alone: $(cat "$t/record" 2>/dev/null)"

            # comin idle, busy for one read and idle by the next within the
            # fixture's cominWait of 6 s, and busy past it.
            for c in comin-idle comin-busy-idle; do
              run "$c" beta y
              [ "$status" = 0 ] || fail "$c" "exit $status: $(cat "$t/out")"
              record beta "$held" || fail "$c" "the record is not the hold then the activation: $(cat "$t/record" 2>/dev/null)"
              waited || fail "$c" "the update did not follow the hold and comin's last read: $(cat "$t/log")"
            done
            [ "$(reads)" = 2 ] || fail comin-busy-idle "comin was read $(reads) times, not 2"

            run comin-busy beta y
            [ "$status" = 4 ] || fail comin-busy "exit $status, not 4: $(cat "$t/out")"
            record beta "$released" || fail comin-busy "the record is not the hold then its release: $(cat "$t/record" 2>/dev/null)"
            ! updated || fail comin-busy "the host was updated"
            grep -qxF "clan-update-ask: comin on beta had a build and a deployment in progress for 6 s; hold $(jq -rs '.[0].hold' "$t/record") is released" "$t/out" \
              || fail comin-busy "no message naming comin's work, the wait and the release: $(cat "$t/out")"
            grep -qxF "clan-update-ask: comin on beta has a build and a deployment in progress; waiting" "$t/out" \
              || fail comin-busy "no prefixed progress line: $(cat "$t/out")"

            # The update runs under with-root-key --alone, after a line that
            # names the host, the commit and the command.
            run root-key beta y
            grep -q "^with-root-key --alone clan machines update beta --flake " "$t/log" \
              || fail root-key "the update did not run under with-root-key --alone: $(cat "$t/log")"
            grep -qF "clan-update-ask: updating beta to origin/main $rev with the root key: with-root-key --alone clan machines update beta --flake " "$t/out" \
              || fail root-key "no line naming the host, the commit and the command: $(cat "$t/out")"

            # No root identity: refused before anything is built or held.
            run no-root-key beta y
            [ "$status" = 1 ] || fail no-root-key "exit $status, not 1: $(cat "$t/out")"
            [ ! -s "$t/log" ] || fail no-root-key "the program went on: $(cat "$t/log")"
            grep -q "no root identity is available here" "$t/out" || fail no-root-key "no plain message: $(cat "$t/out")"

            # An option for clan is refused before anything is built or held.
            run extra-flag beta y
            [ "$status" = 2 ] || fail extra-flag "exit $status, not 2: $(cat "$t/out")"
            [ ! -s "$t/log" ] || fail extra-flag "the program went on: $(cat "$t/log")"

            # A clone that no longer is origin/main unchanged is not deployed.
            run dirty-clone beta y
            [ "$status" = 1 ] || fail dirty-clone "exit $status, not 1: $(cat "$t/out")"
            ! updated || fail dirty-clone "the host was updated"
            record beta "$released" || fail dirty-clone "the record is not the hold then its release: $(cat "$t/record" 2>/dev/null)"

            # mutant <name> <sed program> <host>: the mutant differs from the
            # program, and the case run against it is left in $t.
            mutant() {
              sed "$2" "$source" >"$TMPDIR/$1.sh"
              if cmp -s "$source" "$TMPDIR/$1.sh"; then
                fail "$1" "the mutant is the program itself"
                return 1
              fi
              run "$1" "$3" y "$TMPDIR/$1.sh"
            }
            if mutant mutant-hold 's/^if ssh "\$target" test -x "\$append"; then$/if false; then/' beta; then
              ! record beta "$held" || fail mutant-hold "a program that never holds passes the remote case"
            fi
            if mutant mutant-release 's/^release() {$/release() { return 0/' beta; then
              ! record beta "$released" || fail mutant-release "a program that never releases passes the failed update"
            fi
            if mutant mutant-wait 's/^busy=\$(comin-idle-wait /busy=$(true /' beta; then
              ! { [ "$status" = 4 ] && ! updated; } || fail mutant-wait "a program that skips the wait passes the busy comin"
            fi
            if mutant mutant-tree 's/--flake "\$clone" "\''${update/--flake "$repo" "''${update/' beta; then
              ! grep -qx "tree $rev 0 recorded clean" "$t/log" || fail mutant-tree "a program that updates from the checkout passes the recorded tree"
            fi
            if mutant mutant-session 's/^    if \[\[ \$manager != Aqua \]\]; then$/    if false; then/' beta; then
              ! { [ "$status" = 1 ] && ! updated; } || fail mutant-session "a program that ignores the session passes the logged-out case"
            fi
            if mutant mutant-head 's/^if \[\[ \$(git -C "\$clone" rev-parse HEAD) != .*; then$/if false; then/' beta; then
              ! { [ "$status" = 1 ] && ! updated; } || fail mutant-head "a program that skips the clone check passes the changed clone"
            fi

            [ "$failed" = 0 ]
            touch $out
          '';
    };
}
