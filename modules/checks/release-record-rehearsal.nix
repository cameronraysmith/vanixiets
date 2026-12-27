# checks.x86_64-linux.release-record-rehearsal: pkgs/by-name/release-record
# run as built against a local bare repository, then each mutant below, built
# with one rule removed, which must fail exactly the cases listed for it. It
# reaches no forge and signs with throwaway software keys made here. Its
# output, a repository whose `deploy` holds two releases under an unsigned
# head, with its allowed-signers file, is what devloop-ingest's
# release-record.service reads.
{ config, lib, ... }:
let
  inherit (config.flake.lib.fleetConvergence) allowedSignersText;
  mutate = config.flake.lib.rehearsalMutant;
  program = builtins.readFile ../../pkgs/by-name/release-record/release_record.py;
  # name -> what the mutant replaces, and the cases that must fail against it.
  mutants = {
    unverified-recorded = {
      program = [
        "            continue\n        main = main_of(commit)"
        "        main = main_of(commit)"
      ];
      fails = [
        "unsigned-head"
        "again"
        "all-released"
        "nothing-verifies"
        "other-key"
      ];
    };
    unnamed-recorded = {
      program = [
        "if main is None:"
        "if False:"
      ];
      fails = [ "names-no-main" ];
    };
    main-counted = {
      program = [
        '', "--not", "refs/heads/main")''
        ")"
      ];
      fails = [
        "unsigned-head"
        "again"
        "all-released"
        "names-no-main"
        "other-key"
        "joined"
        "moved-address"
      ];
    };
    first-parents-recorded = {
      program = [
        ''"rev-list", "--topo-order"''
        ''"rev-list", "--first-parent", "--topo-order"''
      ];
      fails = [ "joined" ];
    };
    first-parents-counted = {
      program = [
        ''"rev-list", "--count"''
        ''"rev-list", "--first-parent", "--count"''
      ];
      fails = [ "joined" ];
    };
    old-address-kept = {
      program = [
        "    git(\"config\", \"remote.origin.url\", remote)\n"
        ""
      ];
      fails = [ "moved-address" ];
    };
    recorded-again = {
      program = [
        "in known:"
        "in known and False:"
      ];
      fails = [
        "printed-again"
        "again"
        "all-released"
        "moved-address"
      ];
    };
    author-time = {
      program = [
        "--format=%ct"
        "--format=%at"
      ];
      fails = [
        "unsigned-head"
        "again"
        "all-released"
        "names-no-main"
        "other-key"
        "joined"
        "moved-address"
      ];
    };
    head-once = {
      program = [
        "    append(heads, head=head"
        "    if not os.path.exists(heads):\n        append(heads, head=head"
      ];
      fails = [
        "again"
        "all-released"
        "moved-address"
      ];
    };
    side-commits-counted = {
      program = [
        ''"log", "--first-parent", "--reverse"''
        ''"log", "--reverse"''
      ];
      fails = [
        "unsigned-head"
        "again"
        "all-released"
        "names-no-main"
        "other-key"
        "moved-address"
      ];
    };
    known-release-forgotten = {
      program = [
        "            released = main_of(commit)\n"
        ""
      ];
      fails = [
        "again"
        "all-released"
      ];
    };
    printed-every-run = {
      program = [
        "if refused.exists() and "
        "if False and "
      ];
      fails = [ "printed-again" ];
    };
    main-unread-without-branch = {
      program = [
        "    append(mains, project"
        "    if head is not None:\n        append(mains, project"
      ];
      fails = [
        "main-read"
        "main-skipped"
      ];
    };
    skip-unseen = {
      program = [
        ", re.IGNORECASE"
        ""
      ];
      fails = [ "main-skipped" ];
    };
    skip-in-first-line = {
      program = [
        "\"--format=%B\", main_head"
        "\"--format=%s\", main_head"
      ];
      fails = [ "main-skipped" ];
    };
    no-branch-fails = {
      program = [
        "nothing was released yet\")\n        return"
        "nothing was released yet\")\n        sys.exit(1)"
      ];
      fails = [ "no-branch" ];
    };
    outage-fails = {
      program = [
        "< TOLERATED_SECONDS"
        "< 0"
      ];
      fails = [ "short-outage" ];
    };
    outage-hidden = {
      program = [
        " and time.time() - last_read.stat().st_mtime < TOLERATED_SECONDS"
        ""
      ];
      fails = [ "long-outage" ];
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
      testSizes.checks.release-record-rehearsal = {
        class = "medium";
        measured = false;
      };
      checks.release-record-rehearsal =
        let
          releaseRecord =
            name: change:
            self'.packages.release-record.override {
              programText = mutate name program (change.program or null);
            };
        in
        pkgs.runCommand "release-record-rehearsal"
          {
            nativeBuildInputs = [
              pkgs.git
              pkgs.jq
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

            ssh-keygen -q -t ed25519 -N "" -C "stand-in steering" -f steering
            ssh-keygen -q -t ed25519 -N "" -C "unlisted" -f unlisted
            printf '%s' ${lib.escapeShellArg (allowedSignersText [ "@key@" ])} >allowed
            substituteInPlace allowed --replace-fail @key@ "$(cat steering.pub)"

            git init -q --bare origin.git
            git -C origin.git config uploadpack.allowFilter true
            tree=$(git -C origin.git hash-object -w -t tree /dev/null)
            # commit KEY MESSAGE HOUR PARENT...: a commit at HOUR o'clock UTC,
            # written an hour before, signed with KEY unless it is `none`.
            commit() {
              local key=$1 message=$2 hour=$3 args=() parents=()
              shift 3
              for parent in "$@"; do parents+=(-p "$parent"); done
              [ "$key" = none ] || args=(-S)
              GIT_AUTHOR_DATE="2026-12-01T0$((hour - 1)):00:00Z" GIT_COMMITTER_DATE="2026-12-01T0$hour:00:00Z" \
                git -C origin.git -c gpg.format=ssh -c user.signingkey="$TMPDIR/$key" \
                commit-tree "''${args[@]}" "$tree" "''${parents[@]}" -m "$message"
            }
            # release KEY HOUR MAIN [HEAD]: a commit of a release's shape.
            release() {
              commit "$1" "deploy: main $3

            Main: $3" "$2" ''${4:+"$4"} "$3"
            }
            m1=$(commit none one 1)
            m2=$(commit none two 2 "$m1")
            m3=$(commit none three 3 "$m2")
            beside=$(commit none beside 7 "$m3")
            m4=$(commit none four 8 "$m3" "$beside")
            git -C origin.git update-ref refs/heads/main "$m4"
            skipped=$(commit none "docs: nine

            [CI Skip]" 9 "$m4")
            r1=$(release steering 4 "$m1")
            r2=$(release steering 5 "$m2" "$r1")
            unsigned=$(release none 6 "$m3" "$r2")
            other=$(release unlisted 6 "$m3" "$r2")
            nameless=$(commit steering "names no main commit" 5 "$r1" "$m2")
            # A release to all servers at once is recorded like any other.
            all=$(commit steering "deploy: main $m4

            Main: $m4
            Servers: all at once" 6 "$r2" "$m4")
            steeringless=$(release unlisted 6 "$m1")
            # A commit that is no release, whose first parent is the older
            # release, and a release on top of it.
            joining=$(commit none stray 6 "$r1" "$r2")
            joined=$(release steering 7 "$m4" "$joining")
            r3=$(release steering 6 "$m3" "$nameless")

            fail() { echo "$1" >>"$dir/failed"; echo "$name: $1: $2"; }
            fresh() { rm -rf "$dir/state" "$dir"/*.jsonl; mkdir "$dir/state"; }
            deploy() { git -C "$dir/origin.git" update-ref refs/heads/deploy "$1"; }
            run() {
              status=0
              said=$("$prog" --remote "file://''${remote:-$dir/origin.git}" --allowed-signers allowed --state "$dir/state" \
                --releases "$dir/releases.jsonl" --heads "$dir/heads.jsonl" \
                --project acme/served --mains "$dir/mains.jsonl" 2>&1) || status=$?
            }
            row() { echo "$1 $2 $3 2026-12-01T0$4:00:00.000000Z"; }
            # holds CASE HEADS ROW...: the run passed and the files hold
            # exactly these release rows and heads, each head as
            # HEAD:UNRELEASED:HOUR, the hour of the oldest unreleased merge.
            holds() {
              local case=$1 heads=$2 want got
              shift 2
              want=$(printf '%s\n' "$@")
              got=$(jq -r '"\(.release) \(.commit) \(.position) \(.ts)"' "$dir/releases.jsonl" 2>/dev/null || true)
              [ "$status" = 0 ] || fail "$case" "exit $status: $said"
              [ "$got" = "$want" ] || fail "$case" "releases: $got; want: $want"
              got=$(jq -r '"\(.head):\(.unreleased // "-"):\(.unreleased_since // "-" | .[11:13])"' "$dir/heads.jsonl" 2>/dev/null | paste -s -d ' ' - || true)
              [ "$got" = "$heads" ] || fail "$case" "heads: $got; want: $heads"
            }
            # reads CASE ROW: the newest reading of main, taken just now.
            reads() {
              local got
              got=$(jq -rs 'last | if (.ts | sub("[.][0-9]+Z"; "Z") | fromdate) > now - 60 then "\(.project) \(.commit_sha) \(.skip_ci)" else "old" end' "$dir/mains.jsonl" 2>/dev/null || true)
              [ "$got" = "$2" ] || fail "$1" "main: $got; want: $2"
            }
            cases() {
              fresh
              run
              holds no-branch "" ""
              reads main-read "acme/served $m4 false"
              git -C "$dir/origin.git" update-ref refs/heads/main "$skipped"
              run
              reads main-skipped "acme/served $skipped true"
              git -C "$dir/origin.git" update-ref refs/heads/main "$m4"
              deploy "$unsigned"
              run
              holds unsigned-head "$unsigned:2:03" "$(row "$r1" "$m1" 1 4)" "$(row "$r2" "$m2" 2 5)"
              deploy "$unsigned"
              run
              [ "$status:$said" = 0: ] || fail printed-again "exit $status: $said"
              deploy "$r2"
              run
              holds again "$unsigned:2:03 $unsigned:2:03 $r2:2:03" "$(row "$r1" "$m1" 1 4)" "$(row "$r2" "$m2" 2 5)"

              deploy "$all"
              run
              holds all-released "$unsigned:2:03 $unsigned:2:03 $r2:2:03 $all:0:" "$(row "$r1" "$m1" 1 4)" "$(row "$r2" "$m2" 2 5)" "$(row "$all" "$m4" 3 6)"

              fresh
              deploy "$steeringless"
              run
              holds nothing-verifies "$steeringless:-:" ""

              fresh
              deploy "$other"
              run
              holds other-key "$other:2:03" "$(row "$r1" "$m1" 1 4)" "$(row "$r2" "$m2" 2 5)"

              fresh
              deploy "$r3"
              run
              holds names-no-main "$r3:1:08" "$(row "$r1" "$m1" 1 4)" "$(row "$r3" "$m3" 3 6)"

              fresh
              deploy "$joined"
              run
              holds joined "$joined:0:" "$(row "$r1" "$m1" 1 4)" "$(row "$r2" "$m2" 2 5)" "$(row "$joined" "$m4" 4 7)"

              # The repository goes to another address, and another one stands
              # at the old.
              fresh
              deploy "$r1"
              run
              cp -r "$dir/origin.git" "$dir/elsewhere.git"
              git -C "$dir/elsewhere.git" update-ref refs/heads/deploy "$r2"
              remote=$dir/elsewhere.git run
              holds moved-address "$r1:3:02 $r2:2:03" "$(row "$r1" "$m1" 1 4)" "$(row "$r2" "$m2" 2 5)"
              deploy "$r3"
              run

              mv "$dir/origin.git" "$dir/away.git"
              touch "$dir/state/last-read"
              run
              [ "$status" = 0 ] || fail short-outage "exit $status: $said"
              touch -d '61 minutes ago' "$dir/state/last-read"
              run
              [ "$status" = 1 ] || fail long-outage "exit $status: $said"
            }
            # against NAME PROGRAM: every case in a directory of its own, the
            # failed ones listed in NAME/failed.
            against() {
              name=$1 prog=$2 dir=$TMPDIR/run/$1
              mkdir -p "$dir"
              cp -r origin.git "$dir/origin.git"
              : >"$dir/failed"
              cases
            }

            against real ${lib.getExe (releaseRecord "real" { })}
            [ ! -s run/real/failed ] || exit 1
            ${lib.concatStrings (
              lib.mapAttrsToList (name: change: ''
                (against ${name} ${lib.getExe (releaseRecord name change)} >${name}.log) &
              '') mutants
            )}
            wait
            wrong=0
            ${lib.concatStrings (
              lib.mapAttrsToList (name: change: ''
                printf '%s\n' ${lib.escapeShellArgs change.fails} | sort -u >want
                if sort -u run/${name}/failed | diff -u --label "cases mutant ${name} must fail" --label "failed" want -; then
                  echo "mutant ${name} rejected: $(paste -s -d ' ' want)"
                else
                  cat ${name}.log
                  wrong=1
                fi
              '') mutants
            )}
            [ "$wrong" = 0 ]

            mkdir $out
            git -C origin.git update-ref refs/heads/deploy "$unsigned"
            cp -r origin.git allowed $out/
            jq -n --arg first "$r1" --arg second "$r2" --arg head "$unsigned" --arg firstMain "$m1" --arg secondMain "$m2" \
              '{$first, $second, $head, $firstMain, $secondMain}' >$out/commits.json
          '';
    };
}
