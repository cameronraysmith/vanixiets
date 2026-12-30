# flake.lib.fleetRepairCases: fleet-repair against the fixture target of
# checks.x86_64-linux.fleet-deploy-request, as shell that sets `failed`. A
# case runs the program at a terminal in the flake's directory of a clone
# whose commits are R, X and N. R is the last one the target took. X, on R, is
# the repair. N, on R, is a release that carries the repair under another id.
# After a repair the gate the servers run judges N over the record the repair
# left. `mutants` breaks one rule each, with the case each must fail.
{ lib, ... }:
{
  flake.lib.fleetRepairCases =
    {
      pkgs,
      self',
      target,
      deployConfig,
      previousClosure,
      deployedClosure,
      machineKeyRule,
      clock,
    }:
    let
      address = "192.0.2.7";
      fleet = pkgs.writeText "fleet-repair-lib.json" (
        builtins.toJSON {
          host = {
            class = "nixos";
            publicIPv4 = address;
            targetHost = "root@alpha";
          };
          person = "op";
          recover = 0;
          config = removeAttrs deployConfig [
            "agePackage"
            "sshCommand"
          ];
        }
      );
      system = pkgs.writeText "fleet-repair-system.json" (
        builtins.toJSON (
          lib.mapAttrs
            (_: out: {
              inherit out;
              drv = "/nix/store/00000000000000000000000000000000-fixture.drv";
            })
            {
              system = deployedClosure;
              age = "${pkgs.age}";
            }
        )
      );
      programs = pkgs.symlinkJoin {
        name = "fleet-repair-programs";
        paths = [
          (pkgs.writeShellScriptBin "nix" ''
            echo "$NIX_SSHOPTS $*" >>"$HOME/nix"
            case $* in
              "--accept-flake-config eval --json git+file://"*"/clone?rev=$X&dir=fleet/flake#.lib --apply "*) cat ${fleet} ;;
              "--accept-flake-config eval --json git+file://"*"/clone?rev=$X&dir=fleet/flake#nixosConfigurations.alpha --apply "*) cat ${system} ;;
              "--accept-flake-config build "*"--store ssh-ng://root@alpha "*) [[ $NIX_SSHOPTS == *"HostName=${address} "* ]] ;;
              *) exit 1 ;;
            esac
          '')
          # Refuses new logins once the system is active when `silent` exists, and
          # then runs the earlier system, as its watcher returned it.
          (pkgs.writeShellScriptBin "ssh" ''
            command=''${*: -1}
            [[ $* == *"-o HostName=${address} "* ]] || exit 255
            [ "$command" != true ] || [[ $* == *"-o ControlPath=none "* ]] || exit 255
            t=$HOME/target
            if [ "$command" = true ] && [ -e "$t/silent" ] && grep -qx DEPLOY "$t/commands"; then
              ln -sfn ${previousClosure} "$t/current"
              exit 255
            fi
            exec ${deployConfig.sshCommand} "''${*: -2:1}" "''${command//\/etc\/fleet-converge/$t}"
          '')
        ];
      };
      # terminal <file> <answers> <command>...: the command at a terminal; types
      # one letter of the answers at each question, and nothing once they are used
      # up, and writes what it showed to the file.
      terminal = pkgs.writeText "terminal.py" ''
        import os
        import pty
        import sys

        shown, answered, answers = b"", 0, sys.argv[2]
        pid, fd = pty.fork()
        if pid == 0:
            os.execvp(sys.argv[3], sys.argv[3:])
        while True:
            try:
                read = os.read(fd, 4096)
            except OSError:
                break
            if not read:
                break
            shown += read
            if answered < len(answers) and shown.count(b"[y/N]") > answered:
                os.write(fd, answers[answered].encode() + b"\n")
                answered += 1
        with open(sys.argv[1], "wb") as f:
            f.write(shown)
        sys.exit(os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1]))
      '';
      recorder = pkgs.writeShellScript "record-post" ''
        printf '%s\n' "$NTFY_TOKEN_FILE $2: $1 $*" >>"$HOME/posts"
      '';

      stands = lib.trim ''
        [ "$status" = 0 ] && runs ${deployedClosure} && starts ${deployedClosure} && [ "$(lines release)" = 0 ] \
          && jq -se --arg R "$R" --arg session "repair ''${X:0:12}" '[.[] | select(.kind == "hold")] | length == 1 and (.[0]
            | .commit == $R and .session == $session and .closure == "${deployedClosure}" and .by == "op"
              and (keys == ["by", "closure", "commit", "hold", "host", "kind", "session", "ts", "until"]))' "$t/record" >/dev/null
      '';
      returned = lib.trim ''
        [ "$status" = 8 ] && runs ${previousClosure} && starts ${previousClosure} && [ "$(lines hold) $(lines release)" = "1 1" ] \
          && [ ! -e "$h/posts" ]
      '';
      untouched = lib.trim ''
        runs ${previousClosure} && [ "$(lines hold)" = 0 ] && ! grep -qx DEPLOY "$t/commands"
      '';
      cases = {
        # The post, what the gate reads and the command that ends the hold.
        healthy.holds = ''
          ${stands} && grep -q "^/fixture/token fleet-alerts: alpha: repair by hand from ''${X:0:12}, deployed" "$h/posts" \
            && grep -q "Release nothing older than ''${R:0:12} for alpha" "$h/posts" && grep -q "Release nothing older than ''${R:0:12} for alpha" "$h/shown" \
            && grep -q 'contains it' "$h/shown" && grep -q 'once a release exists that contains the repair' "$h/shown" \
            && [ "$(gate "$h" '+1 hour')" = hold ] && [ "$(gate "$h" '+73 hours')" = accepted ]
        '';
        # The command the report prints ends the hold, and the gate takes N at once.
        released.holds = ''
          ${stands} && end=$(tr -d '\r' <"$h/shown" | grep '^ssh ') && at "$h" bash -c "$end" \
            && [ "$(lines release)" = 1 ] && [ "$(gate "$h" '+1 hour')" = accepted ]
        '';
        # The announcement cannot be sent.
        unannounced = {
          before = ''rm "$t/post.json"'';
          holds = "${stands} && grep -q 'could not announce' \"$h/shown\"";
        };
        # A unit that had failed before does not count.
        failedBefore = {
          before = ''echo "old.service loaded failed failed fixture" >"$t/failed-services"'';
          holds = stands;
        };
        worse = {
          before = ''hook before-activation 'echo "new.service loaded failed failed fixture" >"$STATE/failed-services"' '';
          holds = "${returned} && grep -q 'failed unit new.service' \"$h/shown\" && ! grep -q '^CONFIRM ' \"$t/commands\"";
        };
        # The activation fails after the switch, with no unit failed.
        failedKept = {
          before = ''echo after >"$t/fail"'';
          answer = "yy";
          holds = "${stands} && grep -q 'reported a failure' \"$h/shown\"";
        };
        failedUnanswered = {
          unanswered = true;
          before = ''echo after >"$t/fail"'';
          holds = "${returned} && ! grep -q '^CONFIRM ' \"$t/commands\"";
        };
        silent = {
          before = ''touch "$t/silent"'';
          holds = "${returned} && ! grep -q '^CONFIRM ' \"$t/commands\"";
        };
        declined = {
          answer = "n";
          holds = ''[ "$status" = 0 ] && ${untouched}'';
        };
        noTerminal = {
          terminal = false;
          holds = ''[ "$status" = 3 ] && [ ! -e "$h/nix" ] && [ ! -s "$t/commands" ]'';
        };
        otherKey = {
          before = ''cp -f ${machineKeyRule.files}/noneInCommon/key.txt "$t/key.txt"'';
          holds = ''[ "$status" = 3 ] && runs ${previousClosure} && ! grep -qx DEPLOY "$t/commands" && [ "$(lines hold) $(lines release)" = "1 1" ]'';
        };
      };
      mutants = {
        keyAdded = {
          file = "fleet_deploy_request.py";
          from = ''line["closure"] = closure'';
          to = ''line["closure"] = closure; line["repair"] = commit'';
          case = "healthy";
          shows = ''[ "$(gate "$h" '+73 hours')" = record ]'';
        };
        namesItsCommit = {
          from = "carry_out(request, {}, commit,";
          to = "carry_out(request, {}, rev,";
          case = "healthy";
          shows = ''[ "$(gate "$h" '+73 hours')" = backward ]'';
        };
        confirmsWorse = {
          from = "        if problems:\n            why";
          to = "        if False:\n            why";
          case = "worse";
          shows = "runs ${deployedClosure}";
        };
        asksNobody = {
          from = "if self.switch_failed and not problems and";
          to = "if False and";
          case = "failedUnanswered";
          shows = "runs ${deployedClosure}";
        };
        countsEarlierFailures = {
          from = " if p not in self.before]";
          to = "]";
          case = "failedBefore";
          shows = "runs ${previousClosure}";
        };
        skipsTheLogin = {
          from = "        if not self.reachable(target):\n            say";
          to = "        if False:\n            say";
          case = "silent";
          shows = "starts ${deployedClosure}";
        };
        needsNoTerminal = {
          from = "if not (sys.stdin.isatty() and sys.stderr.isatty()):";
          to = "if False:";
          case = "noTerminal";
          shows = ''[ -e "$h/nix" ]'';
        };
        stopsWithoutAnnouncement = {
          from = "        except (KeyError, OSError, TypeError, ValueError, subprocess.TimeoutExpired):";
          to = "        except ZeroDivisionError:";
          case = "unannounced";
          shows = ''[ "$status" = 1 ]'';
        };
      };
      caseOf = name: case: ''
        case_${name}() {
          h=$TMPDIR/repair/$1
          t=$h/target
          mkdir -p "$t"
          ${target {
            host = "alpha";
          }}
          jq -nc --arg R "$R" '{host: "alpha", kind: "converged", converged: "d0", commit: $R, closure: "${previousClosure}", ts: "2026-11-29T12:00:01.000Z"}' >>"$t/record"
          echo '{"command":"${recorder}","tokenFile":"/fixture/token","topic":"fleet-alerts"}' >"$t/post.json"
          ${case.before or ""}
          program=$2
          ${lib.optionalString (case.unanswered or false) ''
            program=$h/program
            cp -r "$2" "$program"
            substituteInPlace "$program/fleet_repair.py" --replace-fail "ANSWER = 90" "ANSWER = 1"
          ''}
          status=0
          ( cd "$clone/fleet/flake" && at "$h" ${
            lib.optionalString (case.terminal or true) ''python3 ${terminal} "$h/shown" ${case.answer or "y"} ''
          }env PYTHONPATH="$program" ${clock} "$program/fleet_repair.py" alpha "$X" </dev/null >"$h/out" 2>&1 ) || status=$?
          ${case.holds}
        }
      '';
    in
    ''
      clone=$TMPDIR/repair/clone
      mkdir -p "$clone/fleet/flake/sops/machines/alpha" "$TMPDIR/repair/program"
      cp ${machineKeyRule.files}/held/key.json "$clone/fleet/flake/sops/machines/alpha/key.json"
      git init --quiet -b main "$clone"
      repair_git() { git -C "$clone" -c user.name=fixture -c user.email=fixture@localhost "$@"; }
      repair_git add .
      repair_git commit --quiet -m R
      R=$(repair_git rev-parse HEAD)
      N=$(repair_git commit-tree "$R^{tree}" -p "$R" -m N)
      repair_git update-ref refs/remotes/origin/main "$N"
      D=$(repair_git commit-tree "$N^{tree}" -p "$N" -m "deploy: main $N" -m "Main: $N")
      repair_git update-ref refs/remotes/origin/deploy-proposed "$D"
      repair_git commit --quiet --allow-empty -m X
      X=$(repair_git rev-parse HEAD)
      export X
      cp ${self'.packages.fleet-deploy-request.modules}/* ${../../pkgs/by-name/fleet-repair/fleet_repair.py} "$TMPDIR/repair/program"
      mv "$TMPDIR/repair/program"/*fleet_repair.py "$TMPDIR/repair/program/fleet_repair.py"
      chmod +w "$TMPDIR/repair/program/fleet_repair.py"

      # known <program>: whether the program's ssh takes the key of an sshd that is
      # pinned under the fleet's name alone. The login after it is refused.
      ssh-keygen -q -t ed25519 -N "" -f "$TMPDIR/repair/host-key"
      echo "alpha $(cut -d ' ' -f 1,2 "$TMPDIR/repair/host-key.pub")" >"$TMPDIR/repair/known-hosts"
      echo "HostKey $TMPDIR/repair/host-key" >"$TMPDIR/repair/sshd"
      printf '%s\n' "ProxyCommand ${pkgs.openssh}/bin/sshd -i -e -f $TMPDIR/repair/sshd" \
        "UserKnownHostsFile $TMPDIR/repair/known-hosts" "GlobalKnownHostsFile none" "StrictHostKeyChecking yes" >"$TMPDIR/repair/ssh"
      known() {
        local argv
        mapfile -t argv < <(PYTHONPATH=$1 python3 -c '
      from fleet_repair import Repair
      server = Repair.__new__(Repair)
      server.address, server.config = "${address}", {"probeTimeout": 600}
      print(*server.ssh_argv("root@alpha"), "true", sep="\n")')
        ${pkgs.openssh}/bin/ssh -F "$TMPDIR/repair/ssh" "''${argv[@]:1}" 2>"$TMPDIR/repair/login" && return 1
        grep -q 'Permission denied' "$TMPDIR/repair/login"
      }
      known "$TMPDIR/repair/program" || { echo "repair, host key: $(cat "$TMPDIR/repair/login")"; failed=1; }
      mkdir "$TMPDIR/repair/unnamed"
      cp "$TMPDIR/repair/program"/*.py "$TMPDIR/repair/unnamed"
      substituteInPlace "$TMPDIR/repair/unnamed/fleet_repair.py" --replace-fail "HostKeyAlias={target.split('@')[-1]}" "HostKeyAlias=none"
      if known "$TMPDIR/repair/unnamed" || ! grep -q 'Host key verification failed' "$TMPDIR/repair/login"; then
        echo "repair, host key: a program that does not name the server is not told apart: $(cat "$TMPDIR/repair/login")"
        failed=1
      fi

      at() { HOME=$1 USER=fixture PATH=${programs}/bin:$PATH "''${@:2}"; }
      runs() { [ "$(readlink -f "$t/current")" = "$1" ]; }
      starts() { [ "$(readlink -f "$t/profile")" = "$1" ] && [ "$(cat "$t/boot")" = "$1" ]; }
      lines() { grep -c "\"kind\":\"$1\"" "$t/record" || true; }
      hook() {
        printf '#!%s\n%s\n' ${pkgs.runtimeShell} "$2" >"$t/hooks/$1"
        chmod +x "$t/hooks/$1"
      }
      # gate <home> <when>: what the servers' gate says to N then: accepted, or the
      # code of its first refusal.
      gate() {
        cp "$1/target/record" "$1/judged"
        jq -n --arg record "$1/judged" --arg N "$N" --arg D "$D" --arg repository "$clone" --arg now "$(date -u -d "$2" +%Y-%m-%dT%H:%M:%S.000Z)" '{
          config: {host: "alpha", keyFile: "${machineKeyRule.files}/held/key.txt", keyJson: "fleet/flake/sops/machines/alpha/key.json"},
          facts: {deploying: false, watchers: [], activating: false, headMain: $N},
          generation: {uuid: "u-1", deploy: $D, message: "deploy: main \($N)\n\nMain: \($N)"},
          $record, $repository, $now
        }' >"$1/judge.json"
        ${lib.getExe self'.packages.fleet-converge-gate} --judge "$1/judge.json" | jq -r 'if .accept then "accepted" else .refusals[0][0] end'
      }
      ${lib.concatStrings (lib.mapAttrsToList caseOf cases)}
      ${lib.concatMapStrings (name: ''
        case_${name} ${name} "$TMPDIR/repair/program" || {
          echo "repair, ${name}: status $status, $(cat "$h/shown" "$h/out" 2>/dev/null), deploy record: $(tr '\n' ';' <"$t/record"), target commands: $(tr '\n' ';' <"$t/commands")"
          failed=1
        }
      '') (lib.attrNames cases)}
      ${lib.concatStrings (
        lib.mapAttrsToList (name: m: ''
          mkdir "$TMPDIR/repair/${name}-program"
          cp "$TMPDIR/repair/program"/*.py "$TMPDIR/repair/${name}-program"
          chmod +w "$TMPDIR/repair/${name}-program"/*
          substituteInPlace "$TMPDIR/repair/${name}-program/${m.file or "fleet_repair.py"}" --replace-fail ${lib.escapeShellArg m.from} ${lib.escapeShellArg m.to}
          if case_${m.case} mutant-${name} "$TMPDIR/repair/${name}-program" || ! ( ${m.shows} ); then
            echo "repair mutant ${name} is not told apart on ${m.case}: status $status, $(cat "$h/shown" "$h/out" 2>/dev/null), deploy record: $(tr '\n' ';' <"$t/record")"
            failed=1
          fi
        '') mutants
      )}
    '';
}
