# checks.x86_64-linux.zerotier-mss-clamp-hooks: the iptables branch's hooks
# (flake.lib.zerotierMssClampHooks) exit with the status of a failing
# listing, deletion or insertion, for each of iptables and ip6tables, and
# exit 0 when every command succeeds. A stub stands in for both tools: it
# lists the rules the hooks own, so the deletion runs, and fails the one
# action a case names. The mutant without the hooks' `|| exit $?` must be
# rejected. The rules' effect on packets is judged by
# vmTests.x86_64-linux.zerotier-mss-clamp-runtime.
#
# The check runs the hook text flake.lib.zerotierMssClampHooks gives, the
# function the module installs from, not a host's evaluated configuration,
# so it evaluates no machine.
{ config, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      hooks = config.flake.lib.zerotierMssClampHooks [
        "iptables"
        "ip6tables"
      ];
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        zerotier-mss-clamp-hooks = {
          class = "medium";
          measured = false;
        };
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        zerotier-mss-clamp-hooks =
          pkgs.runCommand "zerotier-mss-clamp-hooks"
            {
              start = hooks.start;
              stop = hooks.stop;
              listing = lib.concatMapStrings (rule: "-A ${rule}\n") hooks.rules;
              passAsFile = [
                "start"
                "stop"
                "listing"
              ];
            }
            ''
              # run <hook file> <failing tool> <failing action> <its status>
              run() {
                bash -c '
                  hook=$1 fail_tool=$2 action=$3 code=$4 listing=$5
                  stub() {
                    local tool=$1
                    shift
                    if [[ $tool == "$fail_tool" ]]; then
                      for arg in "$@"; do
                        if [[ $arg == "$action" ]]; then return "$code"; fi
                      done
                    fi
                    if [[ " $* " == *" -S "* ]]; then cat "$listing"; fi
                  }
                  iptables() { stub iptables "$@"; }
                  ip6tables() { stub ip6tables "$@"; }
                  source "$hook"
                ' _ "$@" "$listingPath"
              }

              # judge <start file> <stop file>: prints each failed case, and
              # fails when there is one.
              judge() {
                local failed=0 status
                for hook in "$1" "$2"; do
                  status=0
                  run "$hook" none none 0 || status=$?
                  if [ "$status" != 0 ]; then echo "FAIL: $hook exits $status with every command succeeding"; failed=1; fi
                done
                for tool in iptables ip6tables; do
                  for case in "$2 -S 42" "$2 -D 43" "$1 -A 44"; do
                    read -r hook action code <<< "$case"
                    status=0
                    run "$hook" "$tool" "$action" "$code" || status=$?
                    if [ "$status" != "$code" ]; then
                      echo "FAIL: $tool $action failing with $code: $hook exits $status"
                      failed=1
                    fi
                  done
                done
                return $failed
              }

              judge "$startPath" "$stopPath"

              sed 's/ || exit \$?//' "$startPath" > start-mutant
              sed 's/ || exit \$?//' "$stopPath" > stop-mutant
              for hook in start stop; do
                path=''${hook}Path
                if cmp -s "''${!path}" "$hook-mutant"; then
                  echo "FAIL: the mutant changed nothing in the $hook hook"
                  exit 1
                fi
              done
              if judge start-mutant stop-mutant > mutant.out; then
                echo "FAIL: the hooks without || exit \$? were accepted"
                exit 1
              fi
              echo "mutant without || exit \$? rejected: $(head -n 1 mutant.out)"
              touch $out
            '';
      };
    };
}
