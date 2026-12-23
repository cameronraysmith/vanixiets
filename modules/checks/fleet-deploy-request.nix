# checks.x86_64-linux.fleet-deploy-request: the forced command's parser and
# authorization (pkgs/by-name/fleet-deploy-request), run as built with
# `--parse <requester>` over SSH_ORIGINAL_COMMAND fixtures against a fixture
# configuration. Accepted forms exit 0; each mutant must be refused with
# status 3. Then the forced command itself runs refused requests against a
# fixture forge, with the resolve and cache steps stubbed, and each
# requests.jsonl record must keep every field known when it was refused (F79).
# Then it deploys to a darwin fixture target played by sshCommand, which
# fails the confirmation in two runs: a target still running
# the deployed closure is `unconfirmed` (9), never `rolled-back`; one back on
# the closure it ran before is `rolled-back` (8); a confirmed one is
# `deployed` (0). Every run that activates arms the watcher through the target's own
# `fleet-deploy-watch --arm`, never a launchctl command built here.
# Each deploy must append one hold line with its closure, 24 h or as long as
# `--hold` asks, through the real deploy-record-append before it reads
# comin's status, and activate only once one read finds no rollback watcher
# running and then comin with nothing in progress; comin absent or not running
# is idle, and busy, unreadable or unanswered throughout ends busy (4), an
# unanswered read within the wait plus the probe timeout. While a watcher
# runs, one returning the host included, comin reads idle and the deploy
# neither activates nor stops it. A deploy that does not activate releases its
# own hold; one whose deploy command fails after activating, or on a target
# whose running system then cannot be read, keeps it. Releases
# against seeded holds append a release line only for the holding session or
# the steering key, and only while no deploy holds the host's lock; a hand
# hold (session `hand`, which no request may name) only for the steering key.
# A deploy while a hand hold is the newest active one is refused with nothing
# appended; one after the hand hold expired or was released proceeds.
# A target that answers no SSH ends unreachable (5) before the commit is
# evaluated: none of the resolve, cache and vars stand-ins may run (F83).
# With deploysDarwin false, a deploy of the darwin target is refused (3)
# naming the hand deploy, with no hold line appended and nothing run on it.
# The deploy path itself is exercised by vmTests.x86_64-linux.fleet-deployer.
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
      config = pkgs.writeText "fleet-deploy-fixture.json" (
        builtins.toJSON {
          targets = {
            alpha = {
              class = "nixos";
              deployUser = "root";
            };
            beta = {
              class = "darwin";
              deployUser = "op";
            };
          };
          requesters = {
            op = [
              "alpha"
              "beta"
            ];
            pat = [ "beta" ];
          };
        }
      );
      # The cache check refuses every closure, so a request ends there with
      # its commit and closure resolved.
      closure = "/nix/store/00000000000000000000000000000000-fixture";
      recordConfig = pkgs.writeText "fleet-deploy-record-fixture.json" (
        builtins.toJSON {
          targets.alpha = {
            class = "nixos";
            deployUser = "root";
            targetHost = "root@alpha";
          };
          requesters = {
            op = [ "alpha" ];
            pat = [ ];
          };
          machines = [ "alpha" ];
          slots = 1;
          lockWait = 0;
          probeTimeout = 1;
          cacheStore = "fixture-cache";
          resolveCommand = pkgs.writeShellScript "resolve" ''
            echo '{"closure": "${closure}", "targetHost": "root@alpha"}'
          '';
          cacheCheckCommand = pkgs.writeShellScript "cache-check" "exit 1";
          # alpha answers the probe that precedes evaluation (F83).
          sshCommand = pkgs.writeShellScript "fixture-ssh" "exit 0";
        }
      );
      records = [
        # description, requester, command, jq condition on its record and on
        # $notice, the record rendered by fleet-deploy-notify's notice.jq
        [
          "refused at the cache check keeps commit and closure"
          "op"
          "deploy alpha --session s-1"
          ''.outcome == "refused" and .commit == $head and .closure == "${closure}" and .machine == "alpha" and .session == "s-1" and $notice == "refused: op asked to deploy alpha at \($head) (session s-1): ${closure} is not in fixture-cache: CI has not built it"''
        ]
        [
          "refused at target validation keeps session"
          "op"
          "deploy gamma --session s-2"
          ''.outcome == "refused" and .session == "s-2" and .machine == null and $notice == "refused: op asked to deploy \"gamma\" at main (session s-2): \"gamma\" is not a deploy target"''
        ]
        [
          "refused for a disallowed target keeps session and machine"
          "pat"
          "deploy alpha --session s-3"
          ''.outcome == "refused" and .session == "s-3" and .machine == "alpha" and $notice == "refused: pat asked to deploy alpha at main (session s-3): pat may not deploy alpha"''
        ]
        [
          "a target with ';' and spaces is reported whole"
          "op"
          "deploy magnetite;touch /tmp/canary --session s-4"
          ''.outcome == "refused" and .session == "s-4" and .target == "magnetite;touch /tmp/canary" and .reason == "\"magnetite;touch /tmp/canary\" is not a deploy target" and $notice == "refused: op asked to deploy \"magnetite;touch /tmp/canary\" at main (session s-4): \"magnetite;touch /tmp/canary\" is not a deploy target"''
        ]
        [
          "a target with a command substitution is reported whole"
          "op"
          "deploy magnetite$(touch /tmp/canary)"
          ''.outcome == "refused" and .reason == "\"magnetite$(touch /tmp/canary)\" is not a deploy target" and $notice == "refused: op asked to deploy \"magnetite$(touch /tmp/canary)\" at main (session none): \"magnetite$(touch /tmp/canary)\" is not a deploy target"''
        ]
        [
          "a command outside printable ASCII is malformed"
          "op"
          "deploy alphé --session s-5"
          ''.outcome == "refused" and .reason == "malformed command" and .target == null and $notice == "refused: op asked to deploy ? at main (session none): malformed command"''
        ]
        [
          "a command with a control character is malformed"
          "op"
          "deploy al\tpha"
          ''.outcome == "refused" and .reason == "malformed command" and .target == null''
        ]
        [
          "a hold over 72 hours is refused before anything is resolved"
          "op"
          "deploy alpha --session s-6 --hold 73"
          ''.outcome == "refused" and .reason == "--hold takes a whole number of hours from 1 to 72" and .commit == null and .hold == null and $notice == "refused: op asked to deploy ? at main (session s-6): --hold takes a whole number of hours from 1 to 72"''
        ]
      ];
      # A darwin target played from $HOME/target: HOME is the state directory
      # in every step (private_environment). The confirmation's result is the
      # run's scenario; `rolls-back` also returns the target to its previous
      # closure, as its watcher would.
      previousClosure = "/nix/store/11111111111111111111111111111111-previous";
      deployedClosure = "/nix/store/22222222222222222222222222222222-deployed";
      append = lib.getExe self'.packages.deploy-record-append;
      deployingHost = import ./_deploying-host.nix { inherit pkgs lib; };
      inherit (deployingHost) cominState cominBusy;
      targetStub = pkgs.writeShellScript "fixture-target" ''
        t=$HOME/target
        printf '%s\n' "$2" >>"$t/commands"
        case "$2" in
          true) exit 0 ;;
          "readlink -f /run/current-system")
            [ ! -e "$t/unreadable" ] || exit 255
            cat "$t/current"
            ;;
          *"touch "*"/run/fleet-deploy/"*".confirmed")
            case $(cat "$t/scenario") in
              confirmed) exit 0 ;;
              rolls-back)
                cp "$t/previous" "$t/current"
                exit 1
                ;;
              *) exit 1 ;;
            esac
            ;;
          "sudo /run/current-system/sw/bin/deploy-record-append "*)
            eval "set -- ''${2#sudo /run/current-system/sw/bin/deploy-record-append }"
            exec ${append} --file "$t/record" "$@"
            ;;
          "sudo sh -c "*"comin status --json"*) exec ${deployingHost.status} "$t" "$t/commands" "$2" ;;
          # Arming stops every watcher unit on NixOS, and fails on darwin
          # while the job is loaded.
          "systemctl stop 'fleet-deploy-watch-*' ; systemd-run "*)
            [ ! -e "$t/watcher" ] || echo "WATCHER STOPPED" >>"$t/commands"
            ;;
          "sudo /run/current-system/sw/bin/fleet-deploy-watch --arm "*) [ ! -e "$t/watcher" ] ;;
          "grep -E '\"kind\":\"(hold|release)\"' /var/log/deploy-record.jsonl") grep -E '"kind":"(hold|release)"' "$t/record" ;;
          "grep '\"closure\"' /var/log/deploy-record.jsonl | tail -n 1") grep '"closure"' "$t/record" | tail -n 1 ;;
          "sudo launchctl list") echo "PID Status Label" ;;
          *) exit 0 ;;
        esac
      '';
      # The hold the request wrote: exactly one line naming it, its fields,
      # and its length (until less ts, within the time the request took to
      # append it).
      holdCheck = pkgs.writeText "hold-check.jq" ''
        def t: sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601;
        [.[] | select(.kind == "hold" and .hold == $id)]
        | length == 1
          and (.[0] | .host == "beta" and .by == "op" and .commit == $head and .closure == "${deployedClosure}"
            and .session == (if $session == "" then null else $session end)
            and ((.until | t) - (.ts | t) - $hours * 3600 | if . < 0 then -. else . end) <= 5)
      '';
      deployConfig = pkgs.writeText "fleet-deploy-deploy-fixture.json" (
        builtins.toJSON {
          targets.beta = {
            class = "darwin";
            deployUser = "op";
            targetHost = "op@beta";
          };
          requesters = {
            op = [ "beta" ];
            pat = [ ];
          };
          machines = [ "beta" ];
          slots = 1;
          lockWait = 0;
          probeTimeout = 1;
          settle = 0;
          confirmWindow = 0;
          rollbackGrace = 0;
          activationWait = 60;
          cominWait = 12;
          # The darwin fixture stands for a fleet in which Macs are deployed.
          deploysDarwin = true;
          cacheStore = "fixture-cache";
          resolveCommand = pkgs.writeShellScript "resolve" ''
            echo '{"closure": "${deployedClosure}", "targetHost": "op@beta"}'
          '';
          cacheCheckCommand = pkgs.writeShellScript "cache-check" "exit 0";
          varsCheckCommand = pkgs.writeShellScript "vars-check" "exit 0";
          deployCommand = pkgs.writeShellScript "deploy" ''
            echo DEPLOY >>"$HOME/target/commands"
            case $(cat "$HOME/target/fail" 2>/dev/null) in
              before) exit 1 ;;
              unreadable)
                touch "$HOME/target/unreadable"
                exit 1
                ;;
            esac
            echo "$4" >"$HOME/target/current"
            printf '{"host":"beta","kind":"activation","closure":"%s","ts":"2026-11-30T12:00:00.000Z"}\n' "$4" >>"$HOME/target/record"
            cat "$HOME/target/after" >>"$HOME/target/record"
            if [ "$(cat "$HOME/target/fail" 2>/dev/null)" = after ]; then exit 1; fi
          '';
          sshCommand = targetStub;
        }
      );
      # An asleep target (F83): every SSH attempt fails, and each evaluating
      # step records that it ran. The request must end unreachable (5) with
      # none of them run, i.e. before the commit is evaluated.
      unreachableConfig = pkgs.writeText "fleet-deploy-unreachable-fixture.json" (
        builtins.toJSON {
          targets.alpha = {
            class = "nixos";
            deployUser = "root";
            targetHost = "root@alpha";
          };
          requesters = {
            op = [ "alpha" ];
            pat = [ ];
          };
          machines = [ "alpha" ];
          slots = 1;
          lockWait = 0;
          probeTimeout = 1;
          cacheStore = "fixture-cache";
          resolveCommand = pkgs.writeShellScript "resolve" ''
            echo resolve >>"$HOME/evaluated"
            echo '{"closure": "${closure}", "targetHost": "root@alpha"}'
          '';
          cacheCheckCommand = pkgs.writeShellScript "cache-check" ''echo cache-check >>"$HOME/evaluated"'';
          varsCheckCommand = pkgs.writeShellScript "vars-check" ''echo vars-check >>"$HOME/evaluated"'';
          sshCommand = pkgs.writeShellScript "fixture-ssh-asleep" "exit 255";
        }
      );
      deploys = [
        {
          description = "a confirmed deploy is deployed, with a 24 h hold on a host without comin";
          outcome = ''.outcome == "deployed" and .hours == 24 and .hold == .id'';
        }
        {
          description = "a confirmed deploy followed by hold and release lines is deployed";
          outcome = ''.outcome == "deployed"'';
          after = ''
            {"host":"beta","kind":"hold","hold":"abc","by":"op","session":"s","commit":"c","until":"2026-12-01T12:00:00.001Z","ts":"2026-11-30T12:00:00.001Z"}
            {"host":"beta","kind":"release","release":"abc","by":"op","ts":"2026-11-30T12:00:00.002Z"}
          '';
        }
        {
          description = "a later line carrying another closure, then a hold line, is unhealthy";
          status = 7;
          outcome = ''.outcome == "unhealthy" and (.reason | contains("names another closure"))'';
          after = ''
            {"host":"beta","kind":"activation","closure":"${previousClosure}","ts":"2026-11-30T12:00:00.001Z"}
            {"host":"beta","kind":"hold","hold":"abc","by":"op","session":"s","commit":"c","until":"2026-12-01T12:00:00.002Z","ts":"2026-11-30T12:00:00.002Z"}
          '';
        }
        {
          description = "a failed confirmation on the deployed closure is not rolled back";
          scenario = "stays";
          status = 9;
          outcome = ''.outcome == "unconfirmed" and (.reason | contains("${deployedClosure}"))'';
        }
        {
          description = "a failed confirmation back on the previous closure is rolled back";
          scenario = "rolls-back";
          status = 8;
          outcome = ''.outcome == "rolled-back" and (.reason | contains("${previousClosure}"))'';
        }
        {
          description = "--hold 72 writes a 72 h hold";
          command = "deploy beta --hold 72 --session s-72";
          session = "s-72";
          hours = 72;
          comin = "0";
          outcome = ''.outcome == "deployed" and .hours == 72 and .session == "s-72"'';
        }
        {
          description = "a host whose comin does not run and without the watcher installed is idle";
          comin = "not-running";
          watchInstalled = false;
          outcome = ''.outcome == "deployed"'';
        }
        {
          description = "comin busy for two reads is waited for, then the deploy proceeds";
          comin = "2";
          reads = 3;
          outcome = ''.outcome == "deployed"'';
        }
        {
          description = "comin busy throughout ends busy and releases its own hold";
          comin = "1000";
          reads = null;
          status = 4;
          activates = false;
          outcome = ''.outcome == "busy" and (.reason | contains("a build and a deployment")) and (.id as $id | .reason | endswith("hold \($id) is released"))'';
        }
        {
          description = "comin evaluating only is busy";
          comin = "1";
          busy = cominState { evaluating = true; };
          reads = 2;
          outcome = ''.outcome == "deployed"'';
        }
        {
          description = "a running deployment alone is busy";
          comin = "1";
          busy = cominState { status = "running"; };
          reads = 2;
          outcome = ''.outcome == "deployed"'';
        }
        {
          description = "an unreadable comin status is busy, not idle";
          comin = "unreadable";
          reads = null;
          status = 4;
          activates = false;
          outcome = ''.outcome == "busy" and (.reason | contains("an unreadable comin status")) and (.reason | endswith("is released"))'';
        }
        {
          # A comin holding its lock: the one read ends after the fixture's
          # probeTimeout plus its cominWait, 13 s, not 30 s after the probe.
          description = "a comin status that never answers ends busy within the wait";
          comin = "hangs";
          status = 4;
          activates = false;
          within = 20;
          outcome = ''.outcome == "busy" and (.reason | contains("an unanswered comin status")) and (.reason | endswith("is released"))'';
        }
        {
          description = "a deploy command failing before activation releases its own hold";
          fail = "before";
          status = 6;
          released = true;
          outcome = ''.outcome == "failed" and (.id as $id | .reason == "the deploy command failed; hold \($id) is released")'';
        }
        {
          description = "a deploy command failing after activation keeps the hold";
          fail = "after";
          status = 6;
          outcome = ''.outcome == "failed" and (.id as $id | .reason == "the deploy command failed, but op@beta runs ${deployedClosure}; hold \($id) stays; health not checked")'';
        }
        {
          description = "a deploy command failing on a target whose running system cannot be read keeps the hold";
          fail = "unreadable";
          status = 6;
          outcome = ''.outcome == "failed" and (.id as $id | .reason == "the deploy command failed, and the running system of op@beta could not be read; hold \($id) stays; health not checked")'';
        }
        {
          description = "a generation comin is about to deploy is busy";
          comin = "1";
          busy = cominState { pending = true; };
          reads = 2;
          outcome = ''.outcome == "deployed"'';
        }
        {
          description = "a generation comin keeps about to deploy ends busy";
          comin = "1000";
          busy = cominState { pending = true; };
          reads = null;
          status = 4;
          activates = false;
          outcome = ''.outcome == "busy" and (.reason | contains("a pending deployment in progress"))'';
        }
        {
          # comin reads idle before it marks an accepted release's deployment
          # started, and the watcher runs from before the acceptance.
          description = "a rollback watcher is waited for though comin reads idle throughout";
          comin = "0";
          watcher = "2";
          reads = 3;
          outcome = ''.outcome == "deployed"'';
        }
        {
          description = "on NixOS a watcher returning the host is waited for, not stopped";
          class = "nixos";
          comin = "0";
          watcher = "1";
          rollingBack = true;
          reads = 2;
          outcome = ''.outcome == "deployed" and .previous == "${previousClosure}"'';
        }
        {
          # cominWait 0: one read decides.
          description = "a watcher past the wait ends busy, naming it and the command that ends it, on darwin";
          watcher = "1000";
          cominWait = 0;
          status = 4;
          activates = false;
          outcome = ''.outcome == "busy" and (.id as $id | .reason == "the rollback watcher fixture.fleet-deploy-watch ran on beta for 0 s; to end the watcher on purpose, run as root on beta: launchctl bootout system/fixture.fleet-deploy-watch; after that nothing returns beta to its previous system, and a return already under way may stop partway; hold \($id) is released")'';
        }
        {
          description = "a watcher past the wait ends busy, naming it and the command that ends it, on NixOS";
          class = "nixos";
          watcher = "1000";
          cominWait = 0;
          status = 4;
          activates = false;
          outcome = ''.outcome == "busy" and (.id as $id | .reason == "the rollback watcher fleet-deploy-watch-0123456789ab ran on beta for 0 s; to end the watcher on purpose, run as root on beta: systemctl stop fleet-deploy-watch-0123456789ab; after that nothing returns beta to its previous system, and a return already under way may stop partway; hold \($id) is released")'';
        }
        {
          description = "an unreadable watcher is busy, on darwin";
          comin = "0";
          watcher = "unreadable";
          cominWait = 0;
          status = 4;
          activates = false;
          outcome = ''.outcome == "busy" and (.id as $id | .reason == "the state of the rollback watcher on beta could not be read for 0 s; hold \($id) is released")'';
        }
        {
          description = "an unreadable watcher is busy, on NixOS";
          class = "nixos";
          comin = "0";
          watcher = "unreadable";
          cominWait = 0;
          status = 4;
          activates = false;
          outcome = ''.outcome == "busy" and (.id as $id | .reason == "the state of the rollback watcher on beta could not be read for 0 s; hold \($id) is released")'';
        }
      ]
      ++
        map
          (state: {
            description = "a watcher unit that is ${state} runs";
            class = "nixos";
            comin = "0";
            watcher = "1000";
            watcherState = state;
            cominWait = 0;
            status = 4;
            activates = false;
            outcome = ''.outcome == "busy" and (.reason | startswith("the rollback watcher fleet-deploy-watch-0123456789ab ran on beta"))'';
          })
          [
            "activating"
            "deactivating"
          ]
      ++ [
        {
          description = "a hand hold that expired does not stop a deploy";
          seed = [ (holdLine "h-1" "cameron" "hand" "2020-01-01T00:00:00.000Z") ];
          outcome = ''.outcome == "deployed"'';
        }
        {
          description = "a hand hold a steering key released does not stop a deploy";
          seed = [
            (holdLine "h-1" "cameron" "hand" ahead)
            ''{"host":"beta","kind":"release","release":"h-1","by":"cameron","steering":true,"ts":"2026-11-30T12:00:01.000Z"}''
          ];
          outcome = ''.outcome == "deployed"'';
        }
      ];
      # Each case has a state and run directory of its own and runs beside the
      # others, since most of them wait for comin or a watcher.
      deployRun =
        index:
        {
          description,
          outcome,
          scenario ? "confirmed",
          status ? 0,
          after ? "",
          command ? "deploy beta",
          session ? "",
          hours ? 24,
          comin ? "absent",
          busy ? cominBusy,
          reads ? 1,
          activates ? true,
          fail ? "",
          released ? !activates,
          seed ? [ ],
          within ? null,
          class ? "darwin",
          cominWait ? 12,
          watcher ? null,
          watcherState ? "active",
          watchInstalled ? true,
          rollingBack ? false,
        }:
        ''
          (
          failed=0
          c=$TMPDIR/deploys/${toString index}
          t=$c/state/target
          mkdir -p "$t"
          echo ${previousClosure} >"$t/previous"
          cp "$t/previous" "$t/current"
          printf '{"host":"beta","closure":"%s","ts":"2026-11-29T12:00:00Z"}\n' ${previousClosure} >"$t/record"
          ${lib.optionalString (seed != [ ]) ''
            printf '%s\n' ${lib.concatMapStringsSep " " lib.escapeShellArg seed} >>"$t/record"
          ''}
          printf '%s' ${lib.escapeShellArg after} >"$t/after"
          echo ${scenario} >"$t/scenario"
          echo ${comin} >"$t/comin"
          printf '%s' ${lib.escapeShellArg busy} >"$t/busy"
          echo ${lib.escapeShellArg fail} >"$t/fail"
          echo ${if class == "nixos" then "Linux" else "Darwin"} >"$t/os"
          ${lib.optionalString (class == "darwin" && watchInstalled) ''
            ln -s ${deployingHost.watchEtc} "$t/etc"
          ''}
          ${lib.optionalString (watcher != null) ''
            echo ${watcher} >"$t/watcher"
            echo ${watcherState} >"$t/watcher-state"
          ''}
          ${lib.optionalString rollingBack ''
            touch "$t/rolling-back"
            echo /nix/store/33333333333333333333333333333333-rejected >"$t/current"
          ''}
          jq --arg c "$c" '.stateDir = $c + "/state" | .runDir = $c + "/run" | .targets.beta.class = "${class}" | .cominWait = ${toString cominWait}' \
            "$TMPDIR/deploy-config.json" >"$c/config.json"
          : >"$t/commands"
          set +e
          start=$SECONDS
          FLEET_DEPLOY_CONFIG=$c/config.json SSH_ORIGINAL_COMMAND=${lib.escapeShellArg command} \
            fleet-deploy-request op >/dev/null
          status=$?
          took=$((SECONDS - start))
          line=$(tail -n 1 "$c/state/requests.jsonl")
          jq -e ${lib.escapeShellArg outcome} <<<"$line" >/dev/null
          holds=$?
          id=$(jq -r .id <<<"$line")
          jq -s -e --arg id "$id" --arg head "$head" --arg session ${lib.escapeShellArg session} \
            --argjson hours ${toString hours} -f ${holdCheck} "$t/record" >/dev/null
          held=$?
          # A request that did not activate releases its own hold, once.
          releases=$(jq -c --arg id "$id" 'select(.kind == "release" and .release == $id)' "$t/record" | wc -l)
          # The hold is appended before comin is read, and the activation
          # follows comin's last read, which follows the watcher's own end.
          awk -v activates=${if activates then "1" else "0"} -v watched=${
            if watcher != null then "1" else "0"
          } '
            /deploy-record-append/ && !h { h = NR }
            /comin status --json/ { c = NR }
            /^WATCHER ENDED$/ { w = NR }
            /^WATCHER STOPPED$/ { stopped = 1 }
            /^DEPLOY$/ { d = NR }
            END { exit !(h && c && h < c && !stopped && (activates ? c < d && (!watched || w && w < c) : !d)) }
          ' "$t/commands"
          ordered=$?
          reads=$(grep -c 'comin status --json' "$t/commands")
          armed=0
          ${lib.optionalString activates ''
            grep -qx ${
              if class == "nixos" then
                ''"systemctl stop 'fleet-deploy-watch-\*' ; systemd-run --quiet --collect --unit fleet-deploy-watch-$id /run/current-system/sw/bin/fleet-deploy-watch $id 60 0"''
              else
                ''"sudo /run/current-system/sw/bin/fleet-deploy-watch --arm $id 60 0"''
            } "$t/commands"
            armed=$?
          ''}
          set -e
          if [ "$status" != ${toString status} ] || [ "$holds" != 0 ] || [ "$held" != 0 ] || [ "$ordered" != 0 ] \
            || [ "$armed" != 0 ] || [ "$releases" != ${if released then "1" else "0"} ] ${
              lib.optionalString (reads != null) ''|| [ "$reads" != ${toString reads} ]''
            } ${lib.optionalString (within != null) ''|| [ "$took" -gt ${toString within} ]''}; then
            echo "deploy "${lib.escapeShellArg description}": status $status in $took s, record $line, comin reads $reads, hold $held, order $ordered, deploy record: $(tr '\n' ';' <"$t/record"), target commands: $(tr '\n' ';' <"$t/commands")"
            failed=1
          fi
          exit "$failed"
          ) >"$TMPDIR/deploys/${toString index}.log" 2>&1 &
          deploys+=($!)
        '';
      # Releases of beta against seeded lines: description, key, command,
      # the seeded lines, expected status, and the hold a release line must
      # name (empty when nothing may be appended).
      holdLine =
        id: by: session: until:
        builtins.toJSON (
          {
            host = "beta";
            kind = "hold";
            hold = id;
            inherit by until;
            commit = "0123abc";
            ts = "2026-11-30T12:00:00.000Z";
          }
          // lib.optionalAttrs (session != null) { inherit session; }
        );
      ahead = "2099-01-01T00:00:00.000Z";
      releases = [
        [
          "the holding session releases its hold"
          "op"
          "release beta --session s-1"
          [ (holdLine "abc" "op" "s-1" ahead) ]
          0
          "abc"
        ]
        [
          "another session of the same requester is refused"
          "op"
          "release beta --session s-2"
          [ (holdLine "abc" "op" "s-1" ahead) ]
          3
          ""
        ]
        [
          "a release without the hold's session is refused"
          "op"
          "release beta"
          [ (holdLine "abc" "op" "s-1" ahead) ]
          3
          ""
        ]
        [
          "the steering key releases a session's hold"
          "--steering op"
          "release beta"
          [ (holdLine "abc" "op" "s-1" ahead) ]
          0
          "abc"
        ]
        [
          "the steering key releases another requester's hold"
          "--steering op"
          "release beta"
          [ (holdLine "abc" "pat" "x" ahead) ]
          0
          "abc"
        ]
        [
          "a sessionless hold is released by its sessionless requester"
          "op"
          "release beta"
          [ (holdLine "abc" "op" null ahead) ]
          0
          "abc"
        ]
        [
          "a sessionless release of a hand hold is refused"
          "op"
          "release beta"
          [ (holdLine "abc" "op" "hand" ahead) ]
          3
          ""
        ]
        [
          "a release naming a session is refused against a hand hold"
          "op"
          "release beta --session s-1"
          [ (holdLine "abc" "op" "hand" ahead) ]
          3
          ""
        ]
        [
          "a release naming the reserved session hand is refused"
          "op"
          "release beta --session hand"
          [ (holdLine "abc" "op" "hand" ahead) ]
          3
          ""
        ]
        [
          "the steering key releases a hand hold"
          "--steering op"
          "release beta"
          [ (holdLine "abc" "op" "hand" ahead) ]
          0
          "abc"
        ]
        [
          "an expired hold is not released"
          "op"
          "release beta --session s-1"
          [ (holdLine "abc" "op" "s-1" "2020-01-01T00:00:00.000Z") ]
          3
          ""
        ]
        [
          "a released hold is not released again"
          "--steering op"
          "release beta"
          [
            (holdLine "abc" "op" "s-1" ahead)
            ''{"host":"beta","kind":"release","release":"abc","by":"op","ts":"2026-11-30T12:00:01.000Z"}''
          ]
          3
          ""
        ]
        [
          "a newer hold supersedes the session's older one"
          "op"
          "release beta --session s-1"
          [
            (holdLine "abc" "op" "s-1" ahead)
            (holdLine "def" "op" "s-2" ahead)
          ]
          3
          ""
        ]
        [
          "a release while a deploy holds the host lock ends busy"
          "op"
          "release beta --session s-1"
          [ (holdLine "abc" "op" "s-1" ahead) ]
          4
          ""
          true
        ]
      ];
      releaseRun =
        case:
        let
          status = lib.elemAt case 4;
          steering = lib.hasPrefix "--steering" (lib.elemAt case 1);
          locked = lib.length case > 6 && lib.elemAt case 6;
        in
        ''
          t=$TMPDIR/deploy-state/target
          rm -rf "$t"
          mkdir -p "$t" "$TMPDIR/deploy-run/lock"
          printf '%s\n' ${lib.concatMapStringsSep " " lib.escapeShellArg (lib.elemAt case 3)} >"$t/record"
          : >"$t/commands"
          before=$(wc -l <"$t/record")
          ${lib.optionalString locked ''
            ( flock -x 9; sleep 2 ) 9>>"$TMPDIR/deploy-run/lock/beta" &
            locker=$!
            sleep 0.5
          ''}
          set +e
          SSH_ORIGINAL_COMMAND=${lib.escapeShellArg (lib.elemAt case 2)} fleet-deploy-request ${lib.elemAt case 1} >/dev/null
          status=$?
          ${lib.optionalString locked ''
            wait "$locker"
          ''}
          line=$(tail -n 1 "$TMPDIR/deploy-state/requests.jsonl")
          lines=$(wc -l <"$t/record")
          named=${lib.escapeShellArg (lib.elemAt case 5)}
          if [ -n "$named" ]; then
            tail -n 1 "$t/record" | jq -e --arg named "$named" --argjson steering ${lib.boolToString steering} '
              keys == (["by", "host", "kind", "release", "ts"] + (if $steering then ["steering"] else [] end) | sort)
              and .release == $named and .by == "op" and .host == "beta"
              and (if $steering then .steering == true else true end)
            ' >/dev/null && [ "$lines" = $((before + 1)) ]
          else
            [ "$lines" = "$before" ]
          fi
          appended=$?
          jq -e --arg outcome ${
            if status == 0 then
              "released"
            else if status == 4 then
              "busy"
            else
              "refused"
          } '.verb == "release" and .outcome == $outcome' <<<"$line" >/dev/null
          recorded=$?
          set -e
          if [ "$status" != ${toString status} ] || [ "$appended" != 0 ] || [ "$recorded" != 0 ]; then
            echo "release "${lib.escapeShellArg (lib.elemAt case 0)}": status $status, record $line, deploy record: $(tr '\n' ';' <"$t/record")"
            failed=1
          fi
        '';
      notice = "${self'.packages.fleet-deploy-request}/share/fleet-deploy-request/notice.jq";
      record = case: ''
        set +e
        SSH_ORIGINAL_COMMAND=${lib.escapeShellArg (lib.elemAt case 2)} \
          fleet-deploy-request ${lib.elemAt case 1} >/dev/null
        status=$?
        line=$(tail -n 1 "$TMPDIR/state/requests.jsonl")
        notice=$(jq -r -f ${notice} <<<"$line")
        jq -e --arg head "$head" --arg notice "$notice" ${lib.escapeShellArg (lib.elemAt case 3)} <<<"$line" >/dev/null
        holds=$?
        set -e
        if [ "$status" != 3 ] || [ "$holds" != 0 ]; then
          echo "record "${lib.escapeShellArg (lib.elemAt case 0)}": status $status, record $line, notice $notice"
          failed=1
        fi
      '';
      cases = [
        # requester, command, expected status
        [
          "op"
          "deploy alpha"
          0
        ]
        [
          "op"
          "deploy beta 0123abc"
          0
        ]
        [
          "op"
          "deploy alpha 0123456789abcdef0123456789abcdef01234567 --session s-1.a_B"
          0
        ]
        [
          "pat"
          "deploy beta --session x"
          0
        ]
        [
          "op"
          ""
          3
        ]
        [
          "op"
          "deploy"
          3
        ]
        [
          "op"
          "deploy alpha; reboot"
          3
        ]
        [
          "op"
          "deploy alpha $(id)"
          3
        ]
        [
          "op"
          "deploy github:evil/flake#alpha"
          3
        ]
        [
          "op"
          "deploy alpha refs/heads/feature"
          3
        ]
        [
          "op"
          "deploy alpha 0123abc extra"
          3
        ]
        [
          "op"
          "deploy alpha  0123abc"
          3
        ]
        [
          "op"
          "deploy gamma"
          3
        ]
        [
          "op"
          "deploy stibnite"
          3
        ]
        [
          "pat"
          "deploy alpha"
          3
        ]
        [
          "nobody"
          "deploy alpha"
          3
        ]
        [
          "op"
          "deploy alpha 0123ABC"
          3
        ]
        [
          "op"
          "deploy alpha --session ${lib.fixedWidthString 65 "x" ""}"
          3
        ]
        [
          "op"
          "deploy alpha --session"
          3
        ]
        [
          "op"
          "deploy alpha --session hand"
          3
        ]
        [
          "op"
          "release alpha --session hand"
          3
        ]
        [
          "op"
          "shell"
          3
        ]
        [
          "op"
          "deploy alpha --hold 72"
          0
        ]
        [
          "op"
          "deploy alpha 0123abc --hold 1 --session s-1"
          0
        ]
        [
          "op"
          "deploy alpha --hold 73"
          3
        ]
        [
          "op"
          "deploy alpha --hold 0"
          3
        ]
        [
          "op"
          "deploy alpha --hold 24h"
          3
        ]
        [
          "op"
          "deploy alpha --hold"
          3
        ]
        [
          "op"
          "deploy alpha --hold 2 --hold 3"
          3
        ]
        [
          "op"
          "release alpha"
          0
        ]
        [
          "op"
          "release alpha --session s-1"
          0
        ]
        [
          "op"
          "release alpha 0123abc"
          3
        ]
        [
          "op"
          "release alpha --hold 2"
          3
        ]
        [
          "pat"
          "release alpha"
          3
        ]
        [
          "--steering op"
          "release beta"
          0
        ]
        [
          "--steering pat"
          "release beta --session x"
          0
        ]
        [
          "--steering op"
          "deploy beta"
          3
        ]
        [
          "--steering pat"
          "release alpha"
          3
        ]
      ];
      run = case: ''
        set +e
        SSH_ORIGINAL_COMMAND=${lib.escapeShellArg (lib.elemAt case 1)} \
          fleet-deploy-request --parse ${lib.elemAt case 0} >/dev/null
        status=$?
        set -e
        if [ "$status" != ${toString (lib.elemAt case 2)} ]; then
          echo "case ${lib.escapeShellArg "${lib.elemAt case 0}: ${lib.elemAt case 1}"}: status $status, expected ${toString (lib.elemAt case 2)}"
          failed=1
        fi
      '';
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        fleet-deploy-request.class = "small";
      };
      checks.fleet-deploy-request =
        pkgs.runCommand "fleet-deploy-request"
          {
            nativeBuildInputs = [
              self'.packages.fleet-deploy-request
              pkgs.git
              pkgs.flock
              pkgs.jq
            ];
            FLEET_DEPLOY_CONFIG = config;
          }
          ''
            failed=0
            ${lib.concatMapStrings run cases}

            export HOME=$TMPDIR
            git init --quiet -b main "$TMPDIR/forge"
            git -C "$TMPDIR/forge" -c user.name=fixture -c user.email=fixture@localhost \
              commit --quiet --allow-empty -m fixture
            head=$(git -C "$TMPDIR/forge" rev-parse HEAD)
            mkdir "$TMPDIR/state"
            jq --arg tmp "$TMPDIR" \
              '.stateDir = $tmp + "/state" | .runDir = $tmp + "/run" | .forge = $tmp + "/forge"' \
              ${recordConfig} >"$TMPDIR/record-config.json"
            export FLEET_DEPLOY_CONFIG=$TMPDIR/record-config.json
            ${lib.concatMapStrings record records}

            mkdir "$TMPDIR/deploy-state"
            jq --arg tmp "$TMPDIR" \
              '.stateDir = $tmp + "/deploy-state" | .runDir = $tmp + "/deploy-run" | .forge = $tmp + "/forge"' \
              ${deployConfig} >"$TMPDIR/deploy-config.json"
            export FLEET_DEPLOY_CONFIG=$TMPDIR/deploy-config.json
            mkdir "$TMPDIR/deploys"
            deploys=()
            ${lib.concatStrings (lib.imap0 deployRun deploys)}
            for i in "''${!deploys[@]}"; do
              wait "''${deploys[$i]}" || failed=1
              cat "$TMPDIR/deploys/$i.log"
            done

            # A deploy while a hand hold is the newest active one is refused
            # before it appends anything or runs anything on the target but
            # the record's read.
            t=$TMPDIR/deploy-state/target
            rm -rf "$t"
            mkdir -p "$t"
            echo ${previousClosure} >"$t/current"
            printf '%s\n' ${lib.escapeShellArg (holdLine "h-1" "cameron" "hand" ahead)} >"$t/record"
            echo absent >"$t/comin"
            : >"$t/commands"
            set +e
            SSH_ORIGINAL_COMMAND="deploy beta" fleet-deploy-request op >/dev/null
            status=$?
            set -e
            line=$(tail -n 1 "$TMPDIR/deploy-state/requests.jsonl")
            if [ "$status" != 3 ] \
              || ! jq -e '.outcome == "refused" and .reason == "beta is held by cameron'"'"'s own deploy until ${ahead}; a steering key releases it, or it expires"' <<<"$line" >/dev/null \
              || [ "$(wc -l <"$t/record")" != 1 ] || grep -q -e deploy-record-append -e '^DEPLOY$' "$t/commands"; then
              echo "deploy against a hand hold: status $status, record $line, deploy record: $(tr '\n' ';' <"$t/record"), target commands: $(tr '\n' ';' <"$t/commands")"
              failed=1
            fi

            # Macs not deployed: refused before any hold or command on beta.
            rm -rf "$t"
            mkdir -p "$t"
            echo ${previousClosure} >"$t/current"
            printf '{"host":"beta","closure":"%s","ts":"2026-11-29T12:00:00Z"}\n' ${previousClosure} >"$t/record"
            : >"$t/commands"
            jq '.deploysDarwin = false' "$TMPDIR/deploy-config.json" >"$TMPDIR/no-darwin-config.json"
            set +e
            FLEET_DEPLOY_CONFIG=$TMPDIR/no-darwin-config.json SSH_ORIGINAL_COMMAND="deploy beta" fleet-deploy-request op >/dev/null
            status=$?
            set -e
            line=$(tail -n 1 "$TMPDIR/deploy-state/requests.jsonl")
            if [ "$status" != 3 ] \
              || ! jq -e '.outcome == "refused" and .hold == null and .reason == "beta is a Mac; the fleet deployer does not deploy Macs yet. Deploy it by hand: just host update-ask beta"' <<<"$line" >/dev/null \
              || [ "$(wc -l <"$t/record")" != 1 ] || [ -s "$t/commands" ]; then
              echo "deploy of a Mac while Macs are not deployed: status $status, record $line, deploy record: $(tr '\n' ';' <"$t/record"), target commands: $(tr '\n' ';' <"$t/commands")"
              failed=1
            fi
            ${lib.concatMapStrings releaseRun releases}

            mkdir "$TMPDIR/asleep-state"
            jq --arg tmp "$TMPDIR" \
              '.stateDir = $tmp + "/asleep-state" | .runDir = $tmp + "/asleep-run" | .forge = $tmp + "/forge"' \
              ${unreachableConfig} >"$TMPDIR/asleep-config.json"
            set +e
            FLEET_DEPLOY_CONFIG=$TMPDIR/asleep-config.json SSH_ORIGINAL_COMMAND="deploy alpha" \
              fleet-deploy-request op >/dev/null
            status=$?
            set -e
            outcome=$(tail -n 1 "$TMPDIR/asleep-state/requests.jsonl" | jq -r .outcome)
            if [ "$status" != 5 ] || [ "$outcome" != unreachable ] || [ -e "$TMPDIR/asleep-state/evaluated" ]; then
              echo "asleep target: status $status, outcome $outcome, evaluated before the probe: $(tr '\n' ' ' <"$TMPDIR/asleep-state/evaluated" 2>/dev/null)"
              failed=1
            fi
            [ "$failed" = 0 ]
            touch $out
          '';
    };
}
