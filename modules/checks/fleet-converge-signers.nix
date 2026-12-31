# checks.x86_64-linux.fleet-converge-signers: the restart of comin for a
# changed unit or launchd job, with stand-ins for comin, systemctl and
# launchctl. comin restarts once, only when it started with something else,
# and never while it deploys, is about to deploy, does not answer, while a
# switch runs, or while the deploy record's lock is held. A wait past the
# bound is posted once, with its reason, and outlives a failed post. Each rule
# has a mutant of the program that must fail its case.
{ lib, ... }:
{
  perSystem =
    {
      pkgs,
      self',
      system,
      ...
    }:
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.fleet-converge-signers = {
        class = "medium";
        measured = false;
      };
      checks.fleet-converge-signers =
        pkgs.runCommand "fleet-converge-signers"
          {
            nativeBuildInputs = [
              pkgs.flock
              pkgs.jq
            ];
            program = lib.getExe self'.packages.fleet-converge-health.signers;
          }
          ''
            mkdir -p "$TMPDIR/bin"
            # comin's answers, one line of status per read, the last one kept.
            cat >"$TMPDIR/bin/comin" <<'EOS'
            #!${pkgs.runtimeShell}
            r=$FLEET_CONVERGE_SIGNERS_ROOT
            echo read >>"$r/reads"
            line=$(head -n 1 "$r/status")
            [ "$(wc -l <"$r/status")" = 1 ] || sed -i 1d "$r/status"
            [ "$line" != silent ] || exit 1
            echo "$line"
            EOS
            # Any restart notes how many reads preceded it and whether the
            # record's lock was held by its caller, then runs the new list.
            cat >"$TMPDIR/bin/restarted" <<'EOS'
            #!${pkgs.runtimeShell}
            r=$FLEET_CONVERGE_SIGNERS_ROOT
            if flock -n "$r/var/log/deploy-record.jsonl.lock" true; then held=free; else held=held; fi
            [ ! -e "$r/holding" ] || touch "$r/early"
            echo "$(wc -l <"$r/reads") $held" >>"$r/restarts"
            EOS
            # The ntfy client: one line per post; the first fails in a root that
            # says so.
            cat >"$TMPDIR/bin/ntfy" <<'EOS'
            #!${pkgs.runtimeShell}
            r=$FLEET_CONVERGE_SIGNERS_ROOT
            if [ -e "$r/fail-once" ]; then rm "$r/fail-once"; echo x >>"$r/failed-posts"; exit 1; fi
            echo "$NTFY_TOKEN_FILE|$*" >>"$r/posts"
            EOS
            cat >"$TMPDIR/bin/systemctl" <<'EOS'
            #!${pkgs.runtimeShell}
            r=$FLEET_CONVERGE_SIGNERS_ROOT
            case "$*" in
              "show -P ActiveState comin.service") cat "$r/state" ;;
              "show -P MainPID comin.service") echo 7 ;;
              "restart comin.service") exec restarted ;;
              *) exit 1 ;;
            esac
            EOS
            cat >"$TMPDIR/bin/launchctl" <<'EOS'
            #!${pkgs.runtimeShell}
            r=$FLEET_CONVERGE_SIGNERS_ROOT
            # An unloaded job answers one more read, and a load before that fails.
            case "$*" in
              "print system/com.github.nlewo.comin")
                case $(cat "$r/state") in
                  active) tr '\0' '\n' <"$r/proc/7/environ" | sed 's/=/ => /' ;;
                  ending) echo inactive >"$r/state" ;;
                  *) exit 113 ;;
                esac
                ;;
              "bootout system/com.github.nlewo.comin") echo ending >"$r/state"; exit 36 ;;
              "bootstrap system /Library/LaunchDaemons/com.github.nlewo.comin.plist")
                [ "$(cat "$r/state")" = inactive ] || { touch "$r/early"; exit 5; }
                printf 'FLEET_CONVERGE_COMIN_UNIT=%s\0' "$(cat "$r/installed")" >"$r/proc/7/environ"
                echo active >"$r/state"
                exec restarted
                ;;
              *) exit 1 ;;
            esac
            EOS
            chmod +x "$TMPDIR/bin/"*
            export PATH=$TMPDIR/bin:$PATH

            idle='{"deployer":{"is_deploying":false,"generation_to_deploy":null}}'
            deploying='{"deployer":{"is_deploying":true,"generation_to_deploy":null}}'
            queued='{"deployer":{"is_deploying":false,"generation_to_deploy":{"uuid":"u"}}}'
            old=$TMPDIR/old-signers new=$TMPDIR/new-signers

            # setup OS WITH STATUS...: a running comin that started with
            # WITH and gives each STATUS in turn.
            setup() {
              r=$(mktemp -d)
              export FLEET_CONVERGE_SIGNERS_ROOT=$r FLEET_CONVERGE_SIGNERS_OS=$1
              mkdir -p "$r/var/log" "$r/proc/7" "$r/etc/fleet-converge"
              echo "$new" >"$r/installed"
              echo '{"host":"pyrite"}' >"$r/etc/fleet-converge/health.json"
              echo "{\"command\":\"$TMPDIR/bin/ntfy\",\"tokenFile\":\"/token\",\"topic\":\"fleet-alerts\"}" >"$r/etc/fleet-converge/post.json"
              : >"$r/posts"
              echo active >"$r/state"
              : >"$r/reads"
              : >"$r/restarts"
              printf '%s\0' PATH=/bin "FLEET_CONVERGE_COMIN_UNIT=$2" LANG=C >"$r/proc/7/environ"
              : >"$r/proc/locks"
              shift 2
              printf '%s\n' "$@" >"$r/status"
            }
            run() { timeout 60 bash "$1" "$new" >"$r/said" 2>&1; }

            # Each case returns nonzero, saying why, when the program does
            # something else. restarted_after N: one restart, under the lock,
            # after N status reads.
            restarted_after() {
              [ "$(cat "$r/restarts")" = "$1 held" ] || { echo "restarts: $(tr '\n' ';' <"$r/restarts") want $1 held; $(cat "$r/said")"; return 1; }
            }
            untouched() { [ ! -s "$r/restarts" ] || { echo "restarted: $(cat "$r/said")"; return 1; }; }

            # posted REASON: exactly one post, of high priority, on the convergence
            # topic with the token, naming the host, the old list and REASON.
            posted() {
              [ "$(wc -l <"$r/posts")" = 1 ] || { echo "$(wc -l <"$r/posts") posts: $(cat "$r/posts" "$r/said")"; return 1; }
              local want
              for want in "/token|" " fleet-alerts -H Priority: high" "comin on pyrite still runs with its old configuration" "$1"; do
                grep -qF -- "$want" "$r/posts" || { echo "the post lacks $want: $(cat "$r/posts")"; return 1; }
              done
            }
            unposted() { [ ! -s "$r/posts" ] || { echo "posted: $(cat "$r/posts")"; return 1; }; }
            # A bound of 1 s, which the second turn of the wait is past.
            soon() { export FLEET_CONVERGE_SIGNERS_POST_AFTER=1; }

            case_changed() { setup Linux "$old" "$idle"; run "$1" && restarted_after 3; }
            # A comin whose unit carried no identity yet.
            case_unnamed() { setup Linux "$old" "$idle"; printf '%s\0' PATH=/bin >"$r/proc/7/environ"; run "$1" && restarted_after 3; }
            # switch SECONDS: a switch that comin did not start holds its lock.
            switch() {
              mkdir -p "$r/run/nixos"
              touch "$r/run/nixos/switch-to-configuration.lock" "$r/holding"
              printf '1: FLOCK  ADVISORY  WRITE 811 %02x:%02x:%s 0 EOF\n' \
                $(stat -c '%Hd %Ld %i' "$r/run/nixos/switch-to-configuration.lock") >"$r/proc/locks"
              { sleep "$1"; rm "$r/holding"; : >"$r/proc/locks"; } &
            }
            case_switching() {
              setup Linux "$old" "$idle"
              switch 5
              run "$1" || return 1
              [ "$(grep -c ' held$' "$r/restarts")" = 1 ] || { echo "restarts: $(cat "$r/restarts" "$r/said")"; return 1; }
              [ ! -e "$r/early" ] || { echo "restarted while a switch ran"; return 1; }
            }
            case_post_switching() { soon; setup Linux "$old" "$idle"; switch 5; run "$1" && posted "a switch is running"; }
            case_unchanged() { setup Linux "$new" "$idle"; run "$1" && untouched; }
            case_deploying() { setup Linux "$old" "$deploying" "$deploying" "$idle"; run "$1" && restarted_after 5 && unposted; }
            case_queued() { setup Linux "$old" "$queued" "$idle"; run "$1" && restarted_after 4; }
            case_silent() { setup Linux "$old" silent "$idle"; run "$1" && restarted_after 4; }
            # An accepted generation comin has taken from its queue and not
            # yet shown as deploying: the second read under the lock finds it.
            case_starting() { setup Linux "$old" "$idle" "$idle" "$deploying" "$idle"; run "$1" && restarted_after 6; }
            case_stopped() { setup Linux "$old" "$idle"; echo inactive >"$r/state"; run "$1" && untouched; }
            case_locked() {
              setup Linux "$old" "$idle"
              hold 5
              run "$1" && restarted_after 3 || return 1
              [ ! -e "$r/early" ] || { echo "restarted while the lock was held"; return 1; }
            }
            # hold SECONDS: another process holds the record's lock from now on.
            hold() {
              flock "$r/var/log/deploy-record.jsonl.lock" bash -c 'touch "$1/holding"; sleep "$2"; rm "$1/holding"' hold "$r" "$1" &
              until [ -e "$r/holding" ]; do sleep 0.1; done
            }
            case_post_busy() { soon; setup Linux "$old" "$deploying" "$deploying" "$idle"; run "$1" && restarted_after 5 && posted "busy with a deployment"; }
            case_post_silent() { soon; setup Linux "$old" silent silent "$idle"; run "$1" && restarted_after 5 && posted "status does not answer"; }
            case_post_locked() { soon; setup Linux "$old" "$idle"; hold 11; run "$1" && posted "holds the deploy record's lock"; }
            case_post_once() { soon; setup Linux "$old" "$deploying" "$deploying" "$deploying" "$deploying" "$idle"; run "$1" && restarted_after 7 && posted "busy"; }
            # The first post fails: the wait goes on, posts at a later turn and
            # restarts comin.
            case_post_failing() {
              soon
              setup Linux "$old" "$deploying" "$deploying" "$deploying" "$deploying" "$idle"
              touch "$r/fail-once"
              run "$1" && restarted_after 7 && posted "busy" || return 1
              [ "$(wc -l <"$r/failed-posts")" = 1 ] || { echo "the failing client was not reached"; return 1; }
            }
            case_darwin_changed() {
              setup Darwin "$old" "$deploying" "$idle"
              run "$1" && restarted_after 4 || return 1
              [ ! -e "$r/early" ] || { echo "loaded before the old job was gone"; return 1; }
              # The next activation of the same job restarts nothing.
              : >"$r/restarts"
              run "$1" && untouched
            }
            case_darwin_unchanged() { setup Darwin "$new" "$idle"; run "$1" && untouched; }
            case_darwin_not_loaded() { setup Darwin "$old" "$idle"; echo inactive >"$r/state"; run "$1" && untouched; }

            # The cases and mutants run at once, each on its own root; a failure is
            # a line in $failures.
            failures=$TMPDIR/failures
            : >"$failures"
            for name in changed unnamed switching post_switching unchanged deploying queued silent starting stopped locked post_busy post_silent post_locked post_once post_failing darwin_changed darwin_unchanged darwin_not_loaded; do
              { said=$("case_$name" "$program") || echo "$name: $said" >>"$failures"; } &
            done

            # mutant CASE SED-EXPRESSION: the edited program fails CASE.
            mutant() {
              local file
              file=$(mktemp)
              sed "$2" "$program" >"$file"
              ! cmp -s "$program" "$file" || { echo "mutant for $1 changes nothing: $2" >>"$failures"; return 0; }
              bash -n "$file" 2>/dev/null || { echo "mutant for $1 does not parse: $2" >>"$failures"; return 0; }
              { ! ("case_$1" "$file") >/dev/null || echo "$1 passes with $2" >>"$failures"; } &
            }
            mutant unnamed 's/^    grep -qxF .*/    ! grep -q ^FLEET_CONVERGE_COMIN_UNIT= <<<"$environment" || &/'
            mutant switching 's/if switching; then/if false; then/'
            mutant post_switching 's/why="a switch is running"/:/'
            mutant unchanged 's/while running && ! current 2>\/dev\/null/while running/; s/ && ! current 2>\/dev\/null; then/; then/'
            mutant deploying 's/\.is_deploying == false and //'
            mutant queued 's/ and \.generation_to_deploy == null//'
            mutant silent '/status does not answer"/{n;s/return 1/return 0/;}'
            mutant starting 's/idle && sleep 1 && idle/idle \&\& sleep 1/'
            mutant stopped 's/inactive | failed) return 1/inactive | failed) return 0/'
            mutant locked 's/! flock -x -w 10 9/false/'
            mutant deploying 's/ && \[ "$SECONDS" -ge "$post_at" \]//'
            mutant post_busy 's/why="comin is busy.*/:/'
            mutant post_silent 's/why="comin.s status.*/:/'
            mutant post_locked 's/why="another process.*/:/'
            mutant post_once 's/posted=1/:/'
            mutant post_failing 's/^    echo "fleet-converge-signers: could not post.*/&\n    exit 1/'
            mutant post_failing 's/^    post_at=.*/    posted=1/'
            mutant darwin_changed 's/if ! running && launchctl bootstrap/if launchctl bootstrap/'
            mutant darwin_changed 's/^    launchctl bootout .*/    launchctl kickstart -k "$job"/'
            mutant darwin_not_loaded 's/while running && ! current/while ! current/'

            wait
            cat "$failures"
            [ ! -s "$failures" ]
            touch $out
          '';
    };
}
