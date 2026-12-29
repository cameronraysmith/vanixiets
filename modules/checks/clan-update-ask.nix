# checks.x86_64-linux.clan-update-ask: the hand deploy's fetch of the signed
# release and its floor, its hold and its wait for comin. A Mac whose primary
# user has no desktop session is refused.
# The script runs against stand-ins for nix, clan, ssh, dix, uname and id;
# ssh plays the target, whose record the real deploy-record-append writes and
# whose rollback watcher, comin and running switch the real comin-idle-wait
# reads. The nix stand-in answers as
# personOf does: crs58 and cameron are cameron, runner is runner and stranger
# is no flake user.
# The source's repository is a bare one beside the checkout, whose origin/main
# is stale in every case; its flake lies at the top, and in a directory once.
# Its main is a commit ahead of the release that its `deploy` names, as after a
# merge nobody has released. The release is signed by a key made here. No
# commit without a listed key's signature is deployed, nor is one whose files
# are not those of the commit of main it names.
# The recipe `just host update-ask` runs too, with the nix stand-in running the
# script in place of the program it is given.
# The hold is released when the update ends, activated or not. An older hold
# that is unfinished makes the program give way: it prints the command that
# releases that hold, which the check then runs.
# Mutants that skip the hold, the release, the read of older holds, the last
# read of the program's own hold, the comin wait, the desktop session
# read or the floor must fail. So must those that skip the signature or the
# comparison of the files, or that deploy main. So must those that deploy the
# local origin/main, at once or when the fetch fails. The last three fetch into
# the checkout, update from it, or do not hand over.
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
              # The recipe's run, from the commit it names, and the program's
              # own, from the clone.
              "--accept-flake-config run .?rev="*"#clan-update-ask -- "*)
                ref=''${3#*rev=}
                echo "recipe ''${ref%%#*}" >>"$FIXTURE/log"
                shift 4
                exec bash -o errexit -o nounset -o pipefail "$PROGRAM" "$@"
                ;;
              "--accept-flake-config run "*"#clan-update-ask -- "*)
                at=''${3%%#*}
                echo "program $(git -C "''${at#path:}" rev-parse HEAD) ''${*:5}" >>"$FIXTURE/log"
                shift 4
                # $FIXTURE/old-release: the released program takes main, and
                # takes a host alone.
                if [ -e "$FIXTURE/old-release" ] && [ $# != 1 ]; then
                  echo "clan-update-ask: takes the host alone" >&2
                  exit 2
                fi
                exec bash -o errexit -o nounset -o pipefail "$RELEASED" "$@"
                ;;
              "eval --json "*"#lib.hosts.beta "*) echo '{"deployUser":"op","fqdn":"beta.fixture","class":"darwin"}' ;;
              "eval --json "*"#lib.hosts.alpha "*) echo '{"deployUser":"root","fqdn":"alpha.fixture","class":"nixos"}' ;;
              "eval --raw "*"#lib.personOf --apply f: f \"crs58\"" | "eval --raw "*"#lib.personOf --apply f: f \"cameron\"") echo cameron ;;
              "eval --raw "*"#lib.personOf --apply f: f \"runner\"") echo runner ;;
              "eval --raw "*"#lib.personOf "*)
                echo "error: flake.lib.personOf: user is neither a flake.users key nor a flake.userAliases key" >&2
                exit 1
                ;;
              "eval --json "*"#lib.fleetDeployer.requestConfig "*) echo "{\"cominWait\":$(cat "$FIXTURE/comin-wait" 2>/dev/null || echo 6),\"probeTimeout\":1}" ;;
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
                  [ "$prev" != --flake ] || flake=''${a#path:}
                  prev=$a
                done
                echo "tree $(git -C "$flake" rev-parse HEAD) $(git -C "$flake" status --porcelain --untracked-files=all | wc -l) $(cat "$flake/vars/recorded") $(test -e "$flake/vars/stale" && echo stale || echo clean)" >>"$FIXTURE/log"
                [ ! -e "$FIXTURE/fails-before" ] || exit 3
                echo ${deployed} >"$FIXTURE/current"
                deploy-record-append --file "$FIXTURE/record" "{\"host\":\"$3\",\"kind\":\"activation\",\"closure\":\"${deployed}\"}"
                [ ! -e "$FIXTURE/cut-after" ] || touch "$FIXTURE/unreachable"
                [ ! -e "$FIXTURE/fails-after" ] && [ ! -e "$FIXTURE/cut-after" ] || exit 3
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
              "grep -E "*" /var/log/deploy-record.jsonl")
                eval "''${cmd/\/var\/log\/deploy-record.jsonl/\"\$FIXTURE/record\"}"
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
              *"comin status --json"*)
                # $FIXTURE/release-own: a person at the host releases the
                # newest hold while the program waits.
                if [ -e "$FIXTURE/release-own" ]; then
                  rm "$FIXTURE/release-own"
                  deploy-record-append --file "$FIXTURE/record" "$(jq -cs '[.[] | select(.kind == "hold")][-1] | {host, kind: "release", release: .hold, by: "root on beta"}' "$FIXTURE/record")"
                fi
                exec ${deployingHost.status} "$FIXTURE" "$FIXTURE/log" "$cmd"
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
      # The hold clan-update-ask writes, as the first line it appends.
      hold = pkgs.writeText "clan-update-ask-hold.jq" ''
        def t: sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601;
        .[0] | .host == $host and .kind == "hold" and .by == $by and .session == "hand"
          and .commit == $rev and .closure == "${deployed}" and (.hold | test("^[0-9a-f]{12}$"))
          and ((.until | t) - (.ts | t) - 86400 | if . < 0 then -. else . end) <= 5
      '';
      older = "/nix/store/66666666666666666666666666666666-darwin-system-beta";
      deployingHost = import ./_deploying-host.nix { inherit pkgs lib; };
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
              pkgs.just
              pkgs.openssh
            ];
            justfiles = lib.fileset.toSource {
              root = ../../justfiles;
              fileset = lib.fileset.unions [
                ../../justfiles/common.just
                ../../justfiles/host.just
              ];
            };
            starter = ../../scripts/host-update-ask.sh;
            source = ../../pkgs/by-name/clan-update-ask/clan-update-ask.sh;
          }
          ''
            export PATH=${stubs}/bin:$PATH HOME=$TMPDIR
            failed=0
            fail() { echo "clan-update-ask: $1: $2"; failed=1; }

            export GIT_AUTHOR_NAME=fixture GIT_AUTHOR_EMAIL=fixture@example.org
            export GIT_COMMITTER_NAME=fixture GIT_COMMITTER_EMAIL=fixture@example.org
            # commit <repo> <content>: commit vars/recorded holding <content>.
            commit() {
              mkdir -p "$1/vars"
              echo "$2" >"$1/vars/recorded"
              git -C "$1" add vars/recorded
              git -C "$1" commit -q -m "$2"
              git -C "$1" rev-parse HEAD
            }
            # release <repo.git> <commit> <key> [<files of>]: a commit on the
            # repository's deploy that names <commit> of main, signed by <key>,
            # or by none when that is empty; prints it.
            release() {
              local head made
              head=$(git -C "$1" rev-parse -q --verify refs/heads/deploy) || head=
              made=$(git -C "$1" -c gpg.format=ssh -c gpg.ssh.program=ssh-keygen -c user.signingkey="$3" \
                commit-tree ''${3:+-S} ''${head:+-p "$head"} -p "$2" -m "deploy: main $2" -m "Main: $2" "''${4:-$2}^{tree}")
              git -C "$1" update-ref refs/heads/deploy "$made"
              echo "$made"
            }
            mkdir "$TMPDIR/keys"
            for k in release foreign; do ssh-keygen -q -t ed25519 -N "" -C "$k" -f "$TMPDIR/keys/$k"; done
            echo "release@fixture namespaces=\"git\" $(cat "$TMPDIR/keys/release.pub")" >"$TMPDIR/signers"
            export CLAN_UPDATE_ASK_SIGNERS=$TMPDIR/signers
            # The checkout's origin/main is the floor. The source's release is
            # a commit later, $rev, which the checkout lacks.
            # The source's main is one later still, $unreleased.
            # The release of old.git is the floor's parent.
            # The checkout is a commit ahead of its origin/main and has an
            # untracked file under vars/.
            repo=$TMPDIR/repo
            git init -q --bare -b main "$TMPDIR/origin.git"
            git init -q --bare -b main "$TMPDIR/old.git"
            git init -q -b main "$repo"
            git -C "$repo" remote add origin "$TMPDIR/origin.git"
            below=$(commit "$repo" below)
            git -C "$repo" push -q "$TMPDIR/old.git" main
            release "$TMPDIR/old.git" "$below" "$TMPDIR/keys/release" >/dev/null
            floor=$(commit "$repo" floor)
            git -C "$repo" push -q origin main
            git clone -q "$TMPDIR/origin.git" "$TMPDIR/other"
            mkdir -p "$TMPDIR/other/fleet/flake/vars"
            echo in-directory >"$TMPDIR/other/fleet/flake/vars/recorded"
            git -C "$TMPDIR/other" add fleet
            rev=$(commit "$TMPDIR/other" recorded)
            unreleased=$(commit "$TMPDIR/other" unreleased)
            git -C "$TMPDIR/other" push -q origin main
            tip=$(release "$TMPDIR/origin.git" "$rev" "$TMPDIR/keys/release")
            signed=$(git -C "$TMPDIR/origin.git" log -1 --format=%cd --date=format-local:'%Y-%m-%d %H:%M' "$tip")
            # What stands on deploy above the release in the refused cases.
            for c in unsigned foreign other-files; do cp -r "$TMPDIR/origin.git" "$TMPDIR/$c.git"; done
            unsigned=$(release "$TMPDIR/unsigned.git" "$unreleased" "")
            foreign=$(release "$TMPDIR/foreign.git" "$unreleased" "$TMPDIR/keys/foreign")
            other=$(release "$TMPDIR/other-files.git" "$rev" "$TMPDIR/keys/release" "$unreleased")
            git clone -q --bare --single-branch -b main "$TMPDIR/origin.git" "$TMPDIR/no-release.git"
            commit "$repo" ahead >/dev/null
            echo stale >"$repo/vars/stale"
            export CLAN_UPDATE_ASK_FLOOR=$floor
            # The recipe lies in a directory, as in orbifold, and once at the
            # top, as in the public repository.
            recipes=$repo/platform/vanixiets/justfiles
            mkdir -p "$repo/platform/vanixiets"
            cp -r --no-preserve=mode "$justfiles" "$recipes"
            cp -r --no-preserve=mode "$justfiles" "$repo/justfiles"
            for d in "$repo/platform/vanixiets" "$repo"; do
              install -D -m 755 "$starter" "$d/scripts/host-update-ask.sh"
              patchShebangs "$d/scripts"
            done
            # What jj and git read from the checkout's repository.
            refs() {
              git -C "$repo" for-each-ref
              git -C "$repo" rev-parse HEAD
              cat "$repo/.git/FETCH_HEAD" 2>/dev/null || echo "no FETCH_HEAD"
            }
            refs_before=$(refs)
            [ "$(git -C "$repo" rev-parse origin/main)" = "$floor" ] || fail fixture "the checkout's origin/main is not stale"
            ! git -C "$repo" cat-file -e "$rev" 2>/dev/null || fail fixture "the checkout has the release already"

            # run <case> <host> <answer> [<script>]: one run against a fresh
            # target running ${previous} without comin, with the helper
            # installed, this host named node and the account crs58; $t is
            # the target, $status the program's exit status. A case named
            # recipe-* goes through `just host update-ask`, which runs
            # <script> as the program it selects.
            run() {
              t=$TMPDIR/$1
              mkdir -p "$t"
              touch "$t/helper" "$t/log"
              echo node >"$t/node"
              echo crs58 >"$t/account"
              echo ${previous} >"$t/previous"
              cp "$t/previous" "$t/current"
              printf '%s' ${lib.escapeShellArg deployingHost.cominBusy} >"$t/busy"
              ln -sfn ${deployingHost.watchEtc} "$t/etc"
              export FIXTURE=$t
              export CLAN_UPDATE_ASK_ADDRESS=$TMPDIR/origin.git CLAN_UPDATE_ASK_DIRECTORY=.
              case $1 in
                fetch-fails | mutant-fallback | recipe-fetch-fails | recipe-mutant-fallback) CLAN_UPDATE_ASK_ADDRESS=$TMPDIR/absent.git ;;
                unsigned | mutant-unverified) CLAN_UPDATE_ASK_ADDRESS=$TMPDIR/unsigned.git ;;
                foreign | mutant-any-signature) CLAN_UPDATE_ASK_ADDRESS=$TMPDIR/foreign.git ;;
                other-files | mutant-other-files) CLAN_UPDATE_ASK_ADDRESS=$TMPDIR/other-files.git ;;
                no-release) CLAN_UPDATE_ASK_ADDRESS=$TMPDIR/no-release.git ;;
                recipe-old-release) touch "$t/old-release" ;;
                below-floor | mutant-floor | recipe-below-floor) CLAN_UPDATE_ASK_ADDRESS=$TMPDIR/old.git ;;
                directory | mutant-directory | mutant-plain-directory) CLAN_UPDATE_ASK_DIRECTORY=fleet/flake ;;
                local)
                  echo alpha >"$t/node"
                  echo cameron >"$t/account"
                  ;;
                stranger | runner) echo "$1" >"$t/account" ;;
                no-helper) rm "$t/helper" ;;
                append-fails | unreachable | fails-before | fails-after | cut-after) touch "$t/$1" ;;
                mutant-release | recipe-fails) touch "$t/fails-before" ;;
                released-meanwhile | mutant-own-hold) touch "$t/release-own" ;;
                older-hand)
                  echo alpha >"$t/node"
                  echo Linux >"$t/os"
                  ;;
                comin-idle) echo 0 >"$t/comin" ;;
                comin-busy-idle) echo 1 >"$t/comin" ;;
                comin-busy | mutant-wait) echo 1000 >"$t/comin" ;;
                watcher)
                  echo 0 >"$t/comin"
                  echo 1 >"$t/watcher"
                  ;;
                watcher-returning)
                  echo alpha >"$t/node"
                  echo Linux >"$t/os"
                  echo 0 >"$t/comin"
                  echo 1 >"$t/watcher"
                  touch "$t/rolling-back"
                  echo /nix/store/55555555555555555555555555555555-rejected >"$t/current"
                  ;;
                watcher-stays)
                  echo 0 >"$t/comin"
                  echo 1000 >"$t/watcher"
                  ;;
                switch-*)
                  touch "$t/switch.lock"
                  echo 0 >"$t/comin"
                  if [ "$2" = alpha ]; then
                    echo alpha >"$t/node"
                    echo Linux >"$t/os"
                  fi
                  case $1 in
                    switch-ends) echo 1 >"$t/switch" ;;
                    switch-late) echo 1000 >"$t/late-switch" ;;
                    switch-unreadable) touch "$t/$1" ;;
                    switch-stays | switch-mac) echo 1000 >"$t/switch" ;;
                  esac
                  # One read decides where the switch does not end.
                  [ "$1" = switch-ends ] || echo 0 >"$t/comin-wait"
                  ;;
                watcher-stays-nixos)
                  echo alpha >"$t/node"
                  echo Linux >"$t/os"
                  echo 1000 >"$t/watcher"
                  # One read decides.
                  echo 0 >"$t/comin-wait"
                  ;;
                logged-out | mutant-session) touch "$t/logged-out" ;;
                no-root-key | dirty-clone) touch "$t/$1" ;;
                mutant-head) touch "$t/dirty-clone" ;;
                no-agents) touch "$t/no-agents" "$t/logged-out" ;;
              esac
              if [ -n "$seed" ] && [ ! -e "$t/record" ]; then
                printf '%s\n' "$seed" >"$t/record"
              fi
              seeded=$(wc -l 2>/dev/null <"$t/record" || echo 0)
              # A run plays the released program unless its name says that it
              # is started by a person.
              args=(--released "$2")
              [[ $1 != recipe-* && $1 != by-hand* ]] || args=("$2")
              [ "$1" != by-hand-older-recipe ] || args=(--from-main "$2")
              [ "$1" != extra-flag ] || args+=(--no-check)
              cmd=(bash -o errexit -o nounset -o pipefail "''${4:-$source}")
              export PROGRAM=''${4:-$source} RELEASED=$source
              [[ $1 != recipe-* ]] || cmd=(just --justfile "$recipes/host.just" update-ask)
              if (cd "$repo" && echo "$3" | "''${cmd[@]}" "''${args[@]}") >"$t/out" 2>&1; then
                status=0
              else
                status=$?
              fi
            }
            # Lines the target's record holds before the next runs.
            seed=
            # record <host> <jq condition> [<by>]: the hold is the first line
            # the run appended and the lines it appended meet the condition.
            record() {
              tail -n +$((seeded + 1)) "$t/record" \
                | jq -se --arg host "$1" --arg rev "$rev" --arg by "''${3:-cameron}" "($(cat ${hold})) and ($2)" >/dev/null 2>&1
            }
            released='length == 2 and (.[0].hold as $h | .[1] | .host == $host and .kind == "release" and .release == $h and .by == $by)'
            held='length == 3 and (.[1] | .host == $host and .kind == "activation" and .closure == "${deployed}") and (del(.[1]) | '"$released"')'
            updated() { grep -q '^update ' "$t/log"; }
            # waited: the hold, then comin's last read, then the update.
            waited() {
              awk '/deploy-record-append \047/ && !h { h = NR } /comin status --json/ { c = NR } /^update / { u = NR }
                END { exit !(h && c && h < c && c < u) }' "$t/log"
            }
            reads() { grep -c 'comin status --json' "$t/log" || true; }
            # The older holds are read after the hold was appended.
            read_after() {
              awk '/deploy-record-append \047/ && !h { h = NR } /grep -E / && !g { g = NR } END { exit !(h && g && h < g) }' "$t/log"
            }

            run remote beta y
            [ "$status" = 0 ] || fail remote "exit $status: $(cat "$t/out")"
            record beta "$held" || fail remote "the record is not the hold, the activation and the release: $(cat "$t/record" 2>/dev/null)"
            read_after || fail remote "the record was not read after the hold: $(cat "$t/log")"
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

            # The local origin/main is stale: the fetched commit is deployed,
            # held and named, and the checkout's refs are as they were.
            run stale-ref beta y
            [ "$status" = 0 ] || fail stale-ref "exit $status: $(cat "$t/out")"
            grep -qx "tree $rev 0 recorded clean" "$t/log" \
              || fail stale-ref "clan did not update from the fetched commit: $(cat "$t/log")"
            record beta "$held" || fail stale-ref "the hold does not name the fetched commit: $(cat "$t/record" 2>/dev/null)"
            grep -qxF "clan-update-ask: beta from ''${rev:0:12}, the signed release (signed $signed)" "$t/out" \
              || fail stale-ref "no line naming the fetched commit: $(cat "$t/out")"
            [ "$(refs)" = "$refs_before" ] || fail stale-ref "the checkout's refs changed: $(refs)"

            # The flake in a directory of the repository: evaluated there, and
            # handed to clan as path: and that directory of the clone, since
            # clan drops the directory of any other local reference.
            in_directory() {
              [ "$status" = 0 ] && grep -qx "tree $rev 0 in-directory clean" "$t/log" \
                && grep -q '^update .* --flake path:/[^ ]*/fleet/flake ' "$t/log"
            }
            run directory beta y
            in_directory || fail directory "exit $status, not updated from the directory: $(cat "$t/log" "$t/out")"

            # refused <case> <message>: nothing was read on the target, held
            # or updated, and the message was printed.
            refused() {
              [ "$status" = 1 ] || fail "$1" "exit $status, not 1: $(cat "$t/out")"
              [ ! -s "$t/log" ] || fail "$1" "the program went on: $(cat "$t/log")"
              [ ! -e "$t/record" ] || fail "$1" "the record changed: $(cat "$t/record")"
              grep -qxF "clan-update-ask: $2; beta not activated" "$t/out" || fail "$1" "no plain message: $(cat "$t/out")"
            }
            run fetch-fails beta y
            refused fetch-fails "could not fetch the release, the branch deploy, from $TMPDIR/absent.git; nothing local is deployed instead"
            run below-floor beta y
            refused below-floor "the release is $below, which does not descend from the floor $floor (modules/lib/secret-rotation/_activation-floor.nix), so the machine key it stores for beta may be one that was replaced since"

            run no-release beta y
            refused no-release "could not fetch the release, the branch deploy, from $TMPDIR/no-release.git; nothing local is deployed instead"
            # The newest commit of deploy is unsigned, or signed by a key that
            # is not listed, above a good release.
            run unsigned beta y
            refused unsigned "''${unsigned:0:12}, the newest commit of deploy, is not signed by a release key this program knows, so it is no release; find out who pushed it, or fetch if the keys changed"
            run foreign beta y
            refused foreign "''${foreign:0:12}, the newest commit of deploy, is not signed by a release key this program knows, so it is no release; find out who pushed it, or fetch if the keys changed"
            run other-files beta y
            refused other-files "the signed commit ''${other:0:12} of deploy does not hold the files of one commit of main that it names, so it is no release"
            CLAN_UPDATE_ASK_SIGNERS="" run no-keys beta y
            refused no-keys "this build of the program knows no release key; run it as the flake's app: nix run .#clan-update-ask -- beta"

            # The recipe starts the stale origin/main's program, which runs
            # the fetched commit's; that one deploys the fetched commit.
            started() { [ "$(grep -E '^(recipe|program) ' "$t/log")" = "$1" ]; }
            run recipe-stale-ref beta y
            [ "$status" = 0 ] || fail recipe-stale-ref "exit $status: $(cat "$t/out")"
            started "recipe $floor
            program $rev --released beta" || fail recipe-stale-ref "the fetched commit's program did not run: $(cat "$t/log")"
            grep -qx "tree $rev 0 recorded clean" "$t/log" \
              || fail recipe-stale-ref "clan did not update from the fetched commit: $(cat "$t/log")"
            grep -qxF "clan-update-ask: running clan-update-ask of ''${rev:0:12}, the signed release" "$t/out" \
              || fail recipe-stale-ref "no line naming the program's commit: $(cat "$t/out")"
            [ "$(refs)" = "$refs_before" ] || fail recipe-stale-ref "the checkout's refs changed: $(refs)"
            starting="update-ask: starting the program of this checkout's origin/main $floor, which fetches the signed release. If it refuses with 'takes the host alone', that origin/main is older than --from-release and would deploy main: fetch and run again"
            [ "$(head -n 1 "$t/out")" = "$starting" ] || fail recipe-stale-ref "the recipe did not first name the program it starts: $(cat "$t/out")"
            # At the top of its repository the recipe refuses to start a program.
            nested=$recipes recipes=$repo/justfiles
            run recipe-at-the-top beta y
            [ "$status" != 0 ] && [ ! -s "$t/log" ] && grep -q "^update-ask: this is a clone of the public repository, .*; nothing was started$" "$t/out" \
              || fail recipe-at-the-top "exit $status, not refused before anything ran: $(cat "$t/out" "$t/log")"
            sed -i 's/^if \[ -z "$prefix" \]; then$/if false; then/' "$repo/scripts/host-update-ask.sh"
            run recipe-mutant-anywhere beta y
            started "recipe $floor
            program $rev --released beta" || fail recipe-mutant-anywhere "without the test the recipe did not run at the top: $(cat "$t/out")"
            recipes=$nested
            # Started by a person without the recipe, or by the recipe of an
            # older checkout, the program hands over all the same.
            for c in by-hand by-hand-older-recipe; do
              run "$c" beta y
              [ "$status" = 0 ] || fail "$c" "exit $status: $(cat "$t/out")"
              grep -qx "program $rev --released beta" "$t/log" || fail "$c" "the release's program did not run: $(cat "$t/log")"
              grep -qx "tree $rev 0 recorded clean" "$t/log" || fail "$c" "clan did not update from the release: $(cat "$t/log")"
            done
            # A released program that would take main is not let.
            run recipe-old-release beta y
            [ "$status" = 2 ] || fail recipe-old-release "exit $status, not 2: $(cat "$t/out")"
            ! updated || fail recipe-old-release "the host was updated"
            [ ! -e "$t/record" ] || fail recipe-old-release "the record changed: $(cat "$t/record")"
            grep -qxF "clan-update-ask: the program of the release ''${rev:0:12} is from before it deployed releases: it takes main, signed or not, so it was not let; release a newer commit with just release and run again; beta not activated" "$t/out" \
              || fail recipe-old-release "no message saying what to do: $(cat "$t/out")"
            run recipe-fails beta y
            [ "$status" = 3 ] || fail recipe-fails "exit $status, not clan's 3: $(cat "$t/out")"
            for c in fetch-fails below-floor; do
              run "$c" beta y
              message=$(grep '^clan-update-ask: ' "$t/out")
              run "recipe-$c" beta y
              [ "$status" = 1 ] || fail "recipe-$c" "exit $status, not 1: $(cat "$t/out")"
              [ "$(cat "$t/log")" = "recipe $floor" ] || fail "recipe-$c" "the recipe went on: $(cat "$t/log")"
              [ ! -e "$t/record" ] || fail "recipe-$c" "the record changed: $(cat "$t/record")"
              grep -qxF "$message" "$t/out" || fail "recipe-$c" "not the program's message: $(cat "$t/out")"
            done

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
            record beta "$held" || fail no-agents "the record is not the hold, the activation and the release: $(cat "$t/record" 2>/dev/null)"
            ! grep -q managername "$t/log" || fail no-agents "the session was read: $(cat "$t/log")"

            run local alpha y
            [ "$status" = 0 ] || fail local "exit $status: $(cat "$t/out")"
            record alpha "$held" || fail local "the record is not the hold, the activation and the release: $(cat "$t/record" 2>/dev/null)"
            grep -q "^ssh root@localhost ${append} '" "$t/log" \
              || fail local "the hold was not appended without sudo on root@localhost: $(cat "$t/log")"
            grep -q "^ssh root@localhost sh -c " "$t/log" || fail local "comin was not read without sudo: $(cat "$t/log")"

            run stranger beta y
            [ "$status" = 1 ] || fail stranger "exit $status, not 1: $(cat "$t/out")"
            [ ! -s "$t/log" ] || fail stranger "the program went on: $(cat "$t/log")"
            [ ! -e "$t/record" ] || fail stranger "the record changed: $(cat "$t/record")"

            run declined beta n
            [ "$status" = 0 ] || fail declined "exit $status: $(cat "$t/out")"
            [ ! -e "$t/record" ] || fail declined "the record changed: $(cat "$t/record")"
            ! updated || fail declined "the host was updated"

            run no-helper beta y
            [ "$status" = 0 ] || fail no-helper "exit $status: $(cat "$t/out")"
            jq -se 'length == 1 and .[0].kind == "activation"' "$t/record" >/dev/null 2>&1 \
              || fail no-helper "the record is not one activation: $(cat "$t/record" 2>/dev/null)"

            # An account without a steering key deploys under its own name.
            run runner beta y
            [ "$status" = 0 ] || fail runner "exit $status: $(cat "$t/out")"
            record beta "$held" runner || fail runner "the record is not runner's hold, the activation and the release: $(cat "$t/record" 2>/dev/null)"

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
            record beta "$held" || fail fails-after "the record is not the hold, the activation and the release: $(cat "$t/record" 2>/dev/null)"

            # The target stops answering during the update.
            run cut-after beta y
            [ "$status" = 3 ] || fail cut-after "exit $status, not clan's 3: $(cat "$t/out")"
            record beta 'length == 2 and .[1].kind == "activation"' || fail cut-after "the record is not the hold and the activation: $(cat "$t/record" 2>/dev/null)"
            grep -qxF "clan-update-ask: clan machines update failed; hold $(jq -rs '.[0].hold' "$t/record") could not be released and stays until $(jq -rs '.[0].until' "$t/record")" "$t/out" \
              || fail cut-after "no message naming the hold and its expiry: $(cat "$t/out")"

            # A hold of session <s> by <by>, set <ago>, expiring <until>.
            held_line() {
              jq -cn --arg hold "$1" --arg by "$2" --arg session "$3" --arg ts "$(date -u -d "$4" +%Y-%m-%dT%H:%M:%S.%3NZ)" \
                --arg until "$(date -u -d "$5" +%Y-%m-%dT%H:%M:%S.%3NZ)" \
                '{host: "beta", kind: "hold", $hold, $by, $session, commit: "0123abc", closure: "${older}", $until, $ts}'
            }
            line() { jq -cn --arg kind "$1" --arg value "$2" --arg ts "$(date -u -d "$3" +%Y-%m-%dT%H:%M:%S.%3NZ)" "{host: \"beta\", \$kind, $4: \$value, \$ts}"; }
            abc=$(held_line abcabcabcabc op s-1 '-192 min' '+20 hours')
            def=$(held_line defdefdefdef op s-2 '-60 min' '+20 hours')
            def_released=$(line release defdefdefdef '-50 min' 'by: "op", release')
            abc_activated=$(line activation ${older} '-190 min' closure)
            abc_until=$(jq -r .until <<<"$abc")

            # Against an older hold that is unfinished, though a newer one
            # was released after it, the program gives way and says how to
            # tell whether that deploy is dead, how to release its hold, and
            # what follows, in that order. After that command it deploys.
            for c in older-unfinished older-behind-released; do
              seed=$abc
              [ "$c" = older-unfinished ] || seed=$abc$'\n'$def$'\n'$def_released
              run "$c" beta y
              [ "$status" = 4 ] || fail "$c" "exit $status, not 4: $(cat "$t/out")"
              record beta "$released" || fail "$c" "the record did not gain the hold and its release: $(cat "$t/record")"
              ! updated || fail "$c" "the host was updated"
              [ "$(reads)" = 0 ] || fail "$c" "comin was waited for: $(cat "$t/log")"
              printf '%s\n' \
                "clan-update-ask: an older deploy of beta has not finished: hold abcabcabcabc, set by op (session s-1), until $abc_until; hold $(tail -n 1 "$t/record" | jq -r .release) is released" \
                "clan-update-ask: whether the deploy of hold abcabcabcabc is dead: the hold is 3 h 12 min old; see on beta whether the rollback watcher fleet-deploy-watch-abcabcabcabc runs: cat /var/run/fleet-deploy/watching (it prints abcabcabcabc while the watcher runs); a deploy under way can wait 1 min or more before it starts its watcher" \
                "clan-update-ask: if it is dead, release hold abcabcabcabc with this command, as root on beta, or with a steering key:" \
                "${append} '{\"host\":\"beta\",\"kind\":\"release\",\"release\":\"abcabcabcabc\",\"by\":\"root on beta\"}'" \
                "clan-update-ask: after that command a deploy still under way is no longer kept apart from this one: it stops when it finds its hold released before it activates, and goes on beside this one when it is past that; then run just host update-ask beta again" \
                "clan-update-ask: gave way to the older deploy" \
                "clan-update-ask: beta not activated" >"$t/expected"
              tail -n 7 "$t/out" | diff "$t/expected" - || fail "$c" "not the messages expected"
            done
            ssh root@beta.fixture "$(grep '^${append} ' "$t/out")" || fail "$c" "the printed command failed"
            tail -n 1 "$t/record" | jq -e '.release == "abcabcabcabc" and .by == "root on beta"' >/dev/null || fail "$c" "the printed command released nothing: $(cat "$t/record")"
            : >"$t/log"
            run "$c" beta y
            [ "$status" = 0 ] || fail "$c" "after the printed command, exit $status: $(cat "$t/out")"
            record beta "$held" || fail "$c" "after the printed command, the record did not gain the hold, the activation and the release: $(cat "$t/record")"

            # A hand deploy runs no watcher and nothing but its own end or
            # its expiry ends its hold, so its person is named and no command
            # printed; a hold without a closure is unfinished.
            by_hand=$(held_line abcabcabcabc raquel hand '-5 min' '+115 min' | jq -c 'del(.closure)')
            seed=$by_hand
            run older-hand alpha y
            [ "$status" = 4 ] || fail older-hand "exit $status, not 4: $(cat "$t/out")"
            ! updated || fail older-hand "the host was updated"
            grep -qxF "clan-update-ask: whether the deploy of hold abcabcabcabc is dead: the hold is 0 h 5 min old, and a hand deploy runs no rollback watcher, so ask raquel whether that run goes on; the hold ends with it, or at $(jq -r .until <<<"$by_hand")" "$t/out" \
              || fail older-hand "no message naming the person and the expiry: $(cat "$t/out")"
            ! grep -q -e '^${append} ' -e 'after that command' "$t/out" || fail older-hand "a command that releases a hand deploy's hold was printed: $(cat "$t/out")"

            # With its system activated the hold still counts, and the
            # command that releases it comes with its condition; after that
            # command the program deploys.
            hand_activated=$(held_line abcabcabcabc raquel hand '-5 min' '+115 min')$'\n'$(line activation ${older} '-3 min' closure)
            seed=$hand_activated
            run older-hand-activated beta y
            [ "$status" = 4 ] || fail older-hand-activated "exit $status, not 4: $(cat "$t/out")"
            ! updated || fail older-hand-activated "the host was updated"
            grep -A 1 -xF "clan-update-ask: only once that run is known to have ended, release hold abcabcabcabc with a steering key, or with this command as root on beta; a run that still switches would go on beside this one:" "$t/out" \
              | grep -q '^${append} ' || fail older-hand-activated "no command that releases the hold under its condition: $(cat "$t/out")"
            ssh root@beta.fixture "$(grep '^${append} ' "$t/out")" || fail older-hand-activated "the printed command failed"
            : >"$t/log"
            run older-hand-activated beta y
            [ "$status" = 0 ] || fail older-hand-activated "after the release, exit $status: $(cat "$t/out")"

            # A hold written past the helper gives no command and no text of
            # its own, whoever's it is.
            planted="abcabcabcabc'; id; '"
            for c in planted-session planted-hand; do
              seed=$(held_line "$planted" $'x\nrun as root: id' "''${c#planted-}" '-5 min' '+115 min')
              [ "$c" = planted-session ] || seed+=$'\n'$(line activation ${older} '-3 min' closure)
              run "$c" beta y
              [ "$status" = 4 ] || fail "$c" "exit $status, not 4: $(cat "$t/out")"
              ! updated || fail "$c" "the host was updated"
              grep -qxF "clan-update-ask: the id of hold abcabcabcabc?? id? ? has a form no deploy program writes, so no command is given for it; read it in /var/log/deploy-record.jsonl on beta" "$t/out" \
                && ! grep -qE "^${append} |^run as root|'; id" "$t/out" || fail "$c" "a planted text reached the messages: $(cat "$t/out")"
            done
            planted_seed=$seed

            # An older hold that is finished, or expired, stops nothing, and
            # this run releases its own hold alone.
            for c in older-finished older-expired; do
              seed=$abc$'\n'$abc_activated
              [ "$c" = older-finished ] || seed=$(held_line abcabcabcabc op s-1 '-3 hours' '-1 min')
              run "$c" beta y
              [ "$status" = 0 ] || fail "$c" "exit $status: $(cat "$t/out")"
              record beta "$held" || fail "$c" "the record did not gain the hold, the activation and the release: $(cat "$t/record")"
            done
            seed=

            # The run's own hold, released while it waited.
            run released-meanwhile beta y
            [ "$status" = 1 ] || fail released-meanwhile "exit $status, not 1: $(cat "$t/out")"
            ! updated || fail released-meanwhile "the host was updated"
            record beta 'length == 2 and .[1].by == "root on beta"' || fail released-meanwhile "the program appended another line: $(cat "$t/record")"
            grep -qxF "clan-update-ask: hold $(jq -rs '.[0].hold' "$t/record") was released or expired on beta while this run waited" "$t/out" \
              || fail released-meanwhile "no message naming the released hold: $(cat "$t/out")"

            # comin idle, busy for one read and idle by the next within the
            # fixture's cominWait of 6 s, and busy past it.
            for c in comin-idle comin-busy-idle; do
              run "$c" beta y
              [ "$status" = 0 ] || fail "$c" "exit $status: $(cat "$t/out")"
              record beta "$held" || fail "$c" "the record is not the hold, the activation and the release: $(cat "$t/record" 2>/dev/null)"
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

            # comin reads idle throughout while a rollback watcher runs: the
            # update comes only after a read that follows the watcher's own
            # end, on darwin and, with the watcher returning the host, on
            # NixOS. Nothing but the status read touches the watcher.
            ended() {
              awk '/^WATCHER ENDED$/ { w = NR } /comin status --json/ { c = NR } /^update / { u = NR }
                END { exit !(w && w < c && c < u) }' "$t/log"
            }
            for c in "watcher beta" "watcher-returning alpha"; do
              read -r name on <<<"$c"
              run "$name" "$on" y
              [ "$status" = 0 ] || fail "$name" "exit $status: $(cat "$t/out")"
              record "$on" "$held" || fail "$name" "the record is not the hold, the activation and the release: $(cat "$t/record" 2>/dev/null)"
              ended || fail "$name" "the update did not wait for the watcher's end: $(cat "$t/log")"
              [ "$(reads)" = 2 ] || fail "$name" "the host was read $(reads) times, not 2"
              ! grep 'fleet-deploy-watch' "$t/log" | grep -qv 'comin status --json' || fail "$name" "the watcher was touched: $(cat "$t/log")"
            done
            run watcher-stays beta y
            [ "$status" = 4 ] || fail watcher-stays "exit $status, not 4: $(cat "$t/out")"
            record beta "$released" || fail watcher-stays "the record is not the hold then its release: $(cat "$t/record" 2>/dev/null)"
            ! updated || fail watcher-stays "the host was updated"
            grep -qxF "clan-update-ask: the rollback watcher fixture.fleet-deploy-watch ran on beta for 6 s; to end the watcher on purpose, run as root on beta: launchctl bootout system/fixture.fleet-deploy-watch; after that nothing returns beta to its previous system, and a return already under way may stop partway; hold $(jq -rs '.[0].hold' "$t/record") is released" "$t/out" \
              || fail watcher-stays "no message naming the watcher, the wait, the command that ends it and the release: $(cat "$t/out")"
            run watcher-stays-nixos alpha y
            [ "$status" = 4 ] || fail watcher-stays-nixos "exit $status, not 4: $(cat "$t/out")"
            ! updated || fail watcher-stays-nixos "the host was updated"
            grep -qxF "clan-update-ask: the rollback watcher fleet-deploy-watch-0123456789ab ran on alpha for 0 s; to end the watcher on purpose, run as root on alpha: systemctl stop fleet-deploy-watch-0123456789ab; after that nothing returns alpha to its previous system, and a return already under way may stop partway; hold $(jq -rs '.[0].hold' "$t/record") is released" "$t/out" \
              || fail watcher-stays-nixos "no message naming the watcher, the wait, the command that ends it and the release: $(cat "$t/out")"

            # Nothing is left of the deploy that started a switch but the
            # switch: the update waits for its end, and gives way to one that
            # does not end, starts while comin is read, or cannot be read. A
            # try of the lock and a lock on another file hold up nothing, and
            # on a Mac the file means nothing.
            run switch-ends alpha y
            [ "$status" = 0 ] || fail switch-ends "exit $status: $(cat "$t/out")"
            awk '/^SWITCH ENDED$/ { s = NR } /comin status --json/ { c = NR } /^update / { u = NR }
              END { exit !(s && s < c && c < u) }' "$t/log" || fail switch-ends "the update did not wait for the switch's end: $(cat "$t/log")"
            [ "$(reads)" = 2 ] || fail switch-ends "the host was read $(reads) times, not 2"
            for c in switch-stays switch-late switch-unreadable; do
              run "$c" alpha y
              [ "$status" = 4 ] || fail "$c" "exit $status, not 4: $(cat "$t/out")"
              ! updated || fail "$c" "the host was updated"
              record alpha "$released" || fail "$c" "the record is not the hold then its release: $(cat "$t/record" 2>/dev/null)"
              says="a switch-to-configuration (process 811) ran on alpha for 0 s; to see what the switch waits for, run as root on alpha: systemctl status 811"
              [ "$c" != switch-unreadable ] || says="whether a switch-to-configuration runs on alpha could not be read for 0 s"
              grep -qxF "clan-update-ask: $says; hold $(jq -rs '.[0].hold' "$t/record") is released" "$t/out" || fail "$c" "no message naming the switch: $(cat "$t/out")"
            done
            run switch-idle alpha y
            { [ "$status" = 0 ] && updated; } || fail switch-idle "a free lock kept the host busy: $(cat "$t/out")"
            run switch-mac beta y
            { [ "$status" = 0 ] && updated; } || fail switch-mac "a Mac waited for a switch lock: $(cat "$t/out")"

            # The update runs under with-root-key --alone, after a line that
            # names the host, the commit and the command.
            run root-key beta y
            grep -q "^with-root-key --alone clan machines update beta --flake " "$t/log" \
              || fail root-key "the update did not run under with-root-key --alone: $(cat "$t/log")"
            grep -qF "clan-update-ask: updating beta to $rev, the signed release, with the root key: with-root-key --alone clan machines update beta --flake " "$t/out" \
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

            # A clone that no longer is the fetched commit unchanged is not deployed.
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
            if mutant mutant-tree 's/--flake "\$flake" "\''${update/--flake "$repo" "''${update/' beta; then
              ! grep -qx "tree $rev 0 recorded clean" "$t/log" || fail mutant-tree "a program that updates from the checkout passes the recorded tree"
            fi
            if mutant mutant-directory 's/ || flake=path:\$clone\/\$CLAN_UPDATE_ASK_DIRECTORY$/ || true/' beta; then
              ! in_directory || fail mutant-directory "a program that takes the repository's top passes the directory case"
            fi
            if mutant mutant-plain-directory 's/ || flake=path:/ || flake=/' beta; then
              ! in_directory || fail mutant-plain-directory "a program that hands clan a plain path passes the directory case"
            fi
            if mutant mutant-session 's/^    if \[\[ \$manager != Aqua \]\]; then$/    if false; then/' beta; then
              ! { [ "$status" = 1 ] && ! updated; } || fail mutant-session "a program that ignores the session passes the logged-out case"
            fi
            if mutant mutant-head 's/^if \[\[ \$(git -C "\$clone" rev-parse HEAD) != .*; then$/if false; then/' beta; then
              ! { [ "$status" = 1 ] && ! updated; } || fail mutant-head "a program that skips the clone check passes the changed clone"
            fi
            seed=$by_hand
            if mutant mutant-hand-command 's/^      if \[\[ \$session == hand \]\]; then$/      if false; then/' beta; then
              grep -q '^${append} ' "$t/out" || fail mutant-hand-command "a program that treats a hand hold as another printed no command: $(cat "$t/out")"
            fi
            seed=$planted_seed
            if mutant mutant-any-id 's/^      if ! \[\[ \$id =~ .* \]\]; then$/      if false; then/' beta; then
              grep -q '^${append} ' "$t/out" || fail mutant-any-id "a program that gives a command for any id printed none: $(cat "$t/out")"
            fi
            if mutant mutant-raw-text 's/gsub("\[^A-Za-z0-9 [^"]*"; "?")/./' beta; then
              grep -q "'; id" "$t/out" || fail mutant-raw-text "a program that shows the record's texts as they stand did not show the planted one: $(cat "$t/out")"
            fi
            seed=$hand_activated
            if mutant mutant-hand-activated 's/(\.session == "hand" or (finished(\$i) | not))/(finished($i) | not)/' beta; then
              updated || fail mutant-hand-activated "a program that takes a hand hold for finished once its system was activated did not update the host: $(cat "$t/out")"
            fi
            seed=$abc
            if mutant mutant-older 's/^  older=\$(judge /  older=$(true /' beta; then
              updated || fail mutant-older "a program that reads no older hold did not update the host: $(cat "$t/out")"
            fi
            seed=$abc$'\n'$def$'\n'$def_released
            if mutant mutant-newest 's/^  older=\$(judge .range(\$at) as \$i/  older=$(judge '"'"'([range($at) | select($lines[.].kind == "hold")] | last \/\/ empty) as $i/' beta; then
              updated || fail mutant-newest "a program that reads only the newest older hold did not update the host: $(cat "$t/out")"
            fi
            seed=
            if mutant mutant-own-hold 's/^  still=\$(judge /  still=$(echo true; : /' beta; then
              updated || fail mutant-own-hold "a program that does not read its own hold again did not update the host: $(cat "$t/out")"
            fi
            # These update the host to a commit their rule keeps out. `unsigned`
            # takes any newest commit, `own` that commit itself, and `any` a
            # release whatever files it holds.
            unsigned='s/^if ! git -C "\$clone" -c gpg.* verify-commit "\$tip"; then$/if false; then/'
            own='s/^rev=\$(git -C "\$clone" log .*$/rev=$tip/'
            any='s/^if \[\[ ! \$rev =~ .* ||$/if false \&\&/'
            deploys() { grep -qx "tree $1 clean" "$t/log"; }
            if mutant mutant-unverified "$unsigned" beta; then
              deploys "$unreleased 0 unreleased" || fail mutant-unverified "a program that checks no signature did not deploy the unsigned commit: $(cat "$t/out")"
            fi
            if mutant mutant-any-signature 's/^if ! git -C "\$clone" -c gpg.* verify-commit "\$tip"; then$/if ! git -C "$clone" cat-file commit "$tip" | grep "^gpgsig" >\/dev\/null; then/' beta; then
              deploys "$unreleased 0 unreleased" || fail mutant-any-signature "a program that takes any signature did not deploy the foreign commit: $(cat "$t/out")"
            fi
            if mutant mutant-other-files "$any" beta; then
              updated || fail mutant-other-files "a program that compares no files did not update the host: $(cat "$t/out")"
            fi
            if mutant mutant-main "$unsigned;$own;"'s/ refs\/heads\/deploy; then$/ refs\/heads\/main; then/' beta; then
              deploys "$unreleased 0 unreleased" || fail mutant-main "a program that takes main did not deploy the unreleased commit: $(cat "$t/out")"
            fi
            if mutant mutant-local-ref "$any;"'s/^rev=\$(git -C "\$clone" log .*$/rev=$(git -C "$repo" rev-parse origin\/main)/' beta; then
              deploys "$floor 0 floor" || fail mutant-local-ref "a program that deploys the local origin/main did not deploy the stale commit: $(cat "$t/out")"
            fi
            if mutant mutant-fallback "$unsigned;$own;"'s/ fetch -q --no-tags "\$url" refs\/heads\/deploy; then$/ fetch -q --no-tags "$url" refs\/heads\/deploy \&\& ! git -C "$clone" fetch -q "$repo" refs\/remotes\/origin\/main; then/' beta; then
              deploys "$floor 0 floor" || fail mutant-fallback "a program that falls back to the local origin/main did not deploy it when the fetch failed: $(cat "$t/out")"
            fi
            if mutant mutant-floor 's/^if ! git -C "\$clone" merge-base --is-ancestor .*; then$/if false; then/' beta; then
              deploys "$below 0 below" || fail mutant-floor "a program without the floor did not deploy the commit below it: $(cat "$t/out")"
            fi
            # A program that goes on itself, though a person started it.
            if mutant recipe-mutant-stays 's/^if \[\[ -z \$released \]\]; then$/if false; then/' beta; then
              started "recipe $floor" || fail recipe-mutant-stays "the release's program ran: $(cat "$t/log")"
            fi
            # A program from before --from-release refuses the recipe's call,
            # below the line that says what to do about it. A recipe that does
            # not name the option lets it go on.
            if mutant recipe-old-program 's/^  --from-release | --from-main) shift ;;$/  --from-main) shift ;;/' beta; then
              [ "$status" = 2 ] || fail recipe-old-program "exit $status, not 2: $(cat "$t/out")"
              started "recipe $floor" || fail recipe-old-program "the old program went on: $(cat "$t/log")"
              [ "$(head -n 1 "$t/out")" = "$starting" ] && grep -q "^clan-update-ask: takes the host alone" "$t/out" \
                || fail recipe-old-program "the refusal and its explanation were not both printed: $(cat "$t/out")"
            fi
            started_by=$repo/platform/vanixiets/scripts/host-update-ask.sh
            cp "$started_by" "$TMPDIR/host-update-ask.sh"
            sed -i 's/ -- --from-release "\$@"$/ -- "$@"/' "$started_by"
            ! cmp -s "$TMPDIR/host-update-ask.sh" "$started_by" || fail recipe-mutant-no-option "the mutant is the script itself"
            run recipe-mutant-no-option beta y "$TMPDIR/recipe-old-program.sh"
            [ "$status" = 0 ] || fail recipe-mutant-no-option "the old program refused a call without the option: $(cat "$t/out")"
            cp "$TMPDIR/host-update-ask.sh" "$started_by"

            # Last, since it moves the checkout's origin/main.
            [ "$(refs)" = "$refs_before" ] || fail refs "a run changed the checkout's refs: $(refs)"
            if mutant mutant-shared-fetch 's/^url=/git -C "$repo" fetch -q origin main\n&/' beta; then
              [ "$(refs)" != "$refs_before" ] || fail mutant-shared-fetch "a program that fetches into the checkout leaves its refs unchanged"
            fi

            [ "$failed" = 0 ]
            touch $out
          '';
    };
}
