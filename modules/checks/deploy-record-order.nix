# checks.x86_64-linux.deploy-record-order: the order judge of
# flake.lib.deployRecordObligations (modules/system/deploy-record.nix) over
# literal activation scripts. It accepts a darwin script that reads the
# previous system before launchd reloads activate-system and before the
# relink, with only blank and comment lines between the record and the
# relink, and a NixOS script that runs the record before the relink; it finds
# exactly one problem in each mutant: a darwin script without the read, one
# that reads after the activate-system reload (F86: the profile already names
# the new system), one that reads after the relink, one whose record does not
# take the read, one with a command between the record and the relink, and a
# NixOS script whose record runs after the relink.
# It then runs the record script itself against a stand-in link that already
# names the new system, as on darwin after the reload: given the earlier read
# it writes that as previous_closure, given an empty read it writes none, and
# without one it reads the link, as on NixOS.
# Last, deploy-record-append takes every kind of line the programs write and
# refuses a planted hold id, host name, `by`, `session` or second object, each
# with the mutant that takes it; a host whose name it refuses does not evaluate.
#
# The real scripts are judged by modules/checks/machines.nix on every
# nixos-<host> and darwin-<host> check; the fixtures are literals, so this
# check runs on x86_64-linux only.
{ self, lib, ... }:
{
  perSystem =
    {
      pkgs,
      self',
      system,
      ...
    }:
    let
      o = self.lib.deployRecordObligations;
      script = "/nix/store/00000000000000000000000000000000-deploy-record-h/bin/deploy-record-h";
      read = ''
        deployRecordPrevious=
        if [ -e /run/current-system ]; then
          deployRecordPrevious=$(readlink -f /run/current-system)
        fi
      '';
      reload = "launchctl load -w '/Library/LaunchDaemons/org.nixos.activate-system.plist'\n";
      record = "${script} \"$systemConfig\" \"$deployRecordPrevious\"\n";
      relink = "ln -sfn \"$(readlink -f \"$systemConfig\")\" /run/current-system\n";
      darwin = text: {
        isDarwin = true;
        inherit text;
        problems = 1;
      };
      cases = {
        darwinAccepted = darwin (read + reload + record + "\n  # Make current.\n" + relink) // {
          problems = 0;
        };
        nixosAccepted = {
          isDarwin = false;
          text = "${script} \"$systemConfig\"\n" + relink;
          problems = 0;
        };
        darwinNoRead = darwin (reload + "${script} \"$systemConfig\"\n" + relink);
        darwinReadAfterReload = darwin (reload + read + record + relink);
        darwinReadAfterRelink = darwin (relink + read + reload + record);
        darwinRecordWithoutRead = darwin (read + reload + "${script} \"$systemConfig\"\n" + relink);
        darwinSnippetAfterRecord = darwin (read + reload + record + "echo late\n" + relink);
        nixosRecordAfterRelink = {
          isDarwin = false;
          text = relink + "${script} \"$systemConfig\"\n";
          problems = 1;
        };
      };
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        deploy-record-order.class = "small";
      };
      checks.deploy-record-order =
        let
          append = lib.getExe self'.packages.deploy-record-append;
          appendHeld = lib.getExe self'.packages.deploy-record-append.held;
          flock = lib.getExe pkgs.flock;
          record = self.lib.deployRecordScript {
            inherit pkgs append;
            hostName = "h";
            file = "/build/records.jsonl";
            currentSystem = "/build/current-system";
            profile = "/build/profiles/system";
          };
          # Every kind of line a program writes, in the shapes they are written.
          written = pkgs.writeText "deploy-record-written.jsonl" (
            lib.concatMapStrings (line: builtins.toJSON ({ host = "h"; } // line) + "\n") [
              {
                kind = "activation";
                closure = "/nix/store/0c-nixos-system-h-27.05+x?=y";
                previous_closure = "/nix/store/0b-darwin-system-h";
                generation = "42";
              }
              {
                kind = "hold";
                hold = "0123456789ab";
                by = "cameron";
                session = "van.round_1-1224";
                commit = "0492282a927e0000000000000000000000000000";
                closure = "/nix/store/0c-nixos-system-h-27.05+x?=y";
                until = "2026-12-01T12:00:00.000Z";
              }
              {
                kind = "hold";
                hold = "0123456789ab";
                by = "op";
                commit = "c";
                until = "2026-12-01T12:00:00.000Z";
              }
              {
                kind = "hold";
                hold = "0123456789ab";
                by = "op";
                session = "repair b9748cdf01bc";
                commit = "c";
                closure = "/nix/store/a";
                until = "2026-12-01T12:00:00.000Z";
              }
              {
                kind = "release";
                release = "0123456789ab";
                by = "agent-for-cameron";
              }
              {
                kind = "release";
                release = "0123456789ab";
                by = "op";
                steering = true;
              }
              {
                kind = "release";
                release = "0123456789ab";
                by = "root on h";
              }
              {
                kind = "converged";
                converged = "d";
                commit = "c";
                closure = "/nix/store/a";
                generation = "42";
              }
              {
                kind = "converged";
                converged = "d";
                commit = "c";
                closure = "/nix/store/a";
                activated = false;
              }
              {
                kind = "rejected";
                rejected = "d";
                commit = "c";
                reason = "failed unit \"x\"; it's\nsaid `$(y)`";
              }
              {
                kind = "waiting";
                waiting = "machine-key";
                commit = "c";
              }
            ]
          );
          # Lines that would put a text of their writer's choosing before a
          # person: <the mutant that takes it> <the line>.
          planted =
            let
              hold = {
                host = "h";
                kind = "hold";
                hold = "0123456789ab";
                by = "op";
                commit = "c";
                until = "2026-12-01T12:00:00.000Z";
              };
              release = {
                host = "h";
                kind = "release";
                release = "0123456789ab";
                by = "op";
              };
              ids = [
                "0123456789ab'; id; '"
                "0123456789ab\n"
                "0123456789ab\nid"
                "$(id)"
                "0123456789ab0"
                "0123456789AB"
                ""
              ];
              texts = [
                "op'; id"
                "op\nrun this"
                "op\u001b[2K"
                "$(id)"
                "`id`"
                "op\"x"
                (lib.concatStrings (lib.genList (_: "a") 129))
              ];
            in
            map (id: [
              "anyId"
              (hold // { hold = id; })
            ]) ids
            ++ map (id: [
              "anyId"
              (release // { release = id; })
            ]) ids
            ++ map (text: [
              "anyText"
              (hold // { by = text; })
            ]) texts
            ++ map (text: [
              "anyText"
              (hold // { session = text; })
            ]) texts
            ++ map (text: [
              "anyText"
              (release // { by = text; })
            ]) texts
            ++ [
              [
                "anyText"
                (hold // { until = "2026-12-01\nrun this"; })
              ]
              [
                "anyText"
                (hold // { commit = "c'"; })
              ]
              [
                "anyHost"
                {
                  host = "h'; id; '";
                  kind = "waiting";
                  waiting = "needs-push";
                  commit = "c";
                }
              ]
              [
                "anyHost"
                {
                  host = "h\n";
                  kind = "activation";
                  closure = "/nix/store/a";
                }
              ]
            ];
          mutants =
            lib.mapAttrs
              (
                name:
                { from, to }:
                pkgs.runCommand "deploy-record-append-${name}" { } ''
                  cp ${append} $out
                  chmod +w $out
                  substituteInPlace $out --replace-fail ${lib.escapeShellArg from} ${lib.escapeShellArg to}
                ''
              )
              {
                anyId = {
                  from = ''def id: form("[0-9a-f]{12}");'';
                  to = "def id: true;";
                };
                anyText = {
                  from = ''(.by | name) and ((has("session") | not) or (.session | name)) and all(del(.hold, .release)[]; plain)'';
                  to = "true";
                };
                anyHost = {
                  from = ".host | form($host)";
                  to = ''.host | type == "string"'';
                };
                manyObjects = {
                  from = "length == 1 and (.[0]";
                  to = "(.[-1]";
                };
              };
          newestClosure = pkgs.writeText "deploy-record-newest-closure.jq" self.lib.deployRecordNewestClosure;
          mixed = pkgs.writeText "deploy-record-mixed.jsonl" ''
            {"host":"h","closure":"/nix/store/old","ts":"2026-11-01T00:00:00Z"}
            {"host":"h","kind":"activation","closure":"/nix/store/running","previous_closure":"/nix/store/old","generation":"7","ts":"2026-11-02T00:00:00.000Z"}
            {"host":"h","kind":"hold","hold":"abcabcabcabc","by":"op","session":"s","commit":"c","until":"2026-11-03T00:00:00Z","ts":"2026-11-02T00:00:00.001Z"}
            {"host":"h","kind":"release","release":"abcabcabcabc","by":"op","ts":"2026-11-02T00:00:00.002Z"}
          '';
          holdOnly = pkgs.writeText "deploy-record-hold-only.jsonl" ''
            {"host":"h","kind":"hold","hold":"abcabcabcabc","by":"op","session":"s","commit":"c","until":"2026-11-03T00:00:00Z","ts":"2026-11-02T00:00:00.001Z"}
          '';
        in
        self.lib.judgeCases
          {
            name = "deploy-record-order";
            judge =
              case:
              o.orderProblems {
                name = "h";
                inherit script;
                inherit (case) isDarwin text;
              };
            inherit cases;
          }
          (
            pkgs.runCommand "deploy-record-order" { nativeBuildInputs = [ pkgs.jq ]; } ''
              mkdir -p /build/old /build/new /build/profiles
              ln -s /build/new /build/current-system
              fail() { echo "deploy-record-order: $*"; exit 1; }
              last() { tail -n 1 "''${1:-/build/records.jsonl}"; }
              ${record} /build/new /build/old
              jq -e '.kind == "activation" and .closure == "/build/new" and .previous_closure == "/build/old" and (has("generation") | not)' <<<"$(last)" >/dev/null ||
                fail "the earlier read was not written as previous_closure: $(last)"
              ${record} /build/new ""
              jq -e 'has("previous_closure") | not' <<<"$(last)" >/dev/null ||
                fail "an empty read wrote a previous_closure: $(last)"
              ${record} /build/new
              jq -e '.previous_closure == "/build/new"' <<<"$(last)" >/dev/null ||
                fail "without a read the link was not read: $(last)"

              ln -s /build/new /build/profiles/system-42-link
              ln -s /build/old /build/profiles/system-41-link
              ln -s system-42-link /build/profiles/system
              ${record} /build/new
              jq -e '.generation == "42"' <<<"$(last)" >/dev/null ||
                fail "a profile link resolving to the activated system wrote no generation 42: $(last)"
              ln -sfn system-41-link /build/profiles/system
              ${record} /build/new
              jq -e 'has("generation") | not' <<<"$(last)" >/dev/null ||
                fail "a profile link resolving to another system wrote a generation: $(last)"
              n=$(wc -l </build/records.jsonl)
              [ "$n" = 5 ] || fail "the record script appended $n lines, not 5"

              export LD_PRELOAD=${pkgs.libfaketime}/lib/libfaketime.so.1 FAKETIME="2026-11-30 12:00:00"
              ms() { date -u -d "$1" +%s%3N; }
              f=/build/append.jsonl
              ${append} --file "$f" '{"host":"h","kind":"waiting","waiting":"needs-push","commit":"c"}'
              ${append} --file "$f" '{"host":"h","kind":"waiting","waiting":"needs-push","commit":"d"}'
              [ "$(jq -r .ts "$f" | paste -s -d ' ' -)" = "2026-11-30T12:00:00.000Z 2026-11-30T12:00:00.001Z" ] ||
                fail "two lines in one millisecond: $(paste -s -d ' ' "$f")"
              jq -e '.commit == "d" and .waiting == "needs-push"' <<<"$(last "$f")" >/dev/null ||
                fail "the second line lost its fields: $(last "$f")"
              [ -e "$f.lock" ] || fail "no lock file beside the record"

              printf '%s\n' '{"host":"h","kind":"activation","closure":"/nix/store/x","ts":"2026-11-30T12:00:01.250Z"}' >>"$f"
              ${append} --file "$f" '{"host":"h","kind":"release","release":"abcabcabcabc","by":"op"}'
              [ "$(jq -r .ts <<<"$(last "$f")")" = "2026-11-30T12:00:01.251Z" ] ||
                fail "a clock one second behind the last line: $(last "$f")"
              printf '%s\n' '{"host":"h","closure":"/nix/store/y","ts":"2026-11-30T12:00:05Z"}' >>"$f"
              ${append} --file "$f" '{"host":"h","kind":"release","release":"abcabcabcabc","by":"op"}'
              [ "$(jq -r .ts <<<"$(last "$f")")" = "2026-11-30T12:00:05.001Z" ] ||
                fail "a clock behind a last line without milliseconds: $(last "$f")"

              c=/build/concurrent.jsonl
              for i in $(seq 1 20); do
                ${append} --file "$c" "{\"host\":\"h\",\"kind\":\"waiting\",\"waiting\":\"needs-push\",\"commit\":\"$i\"}" &
              done
              wait
              [ "$(wc -l <"$c")" = 20 ] || fail "twenty concurrent calls appended $(wc -l <"$c") lines"
              prev=0
              while read -r ts; do
                now=$(ms "$ts")
                [ "$prev" = 0 ] || [ "$now" = "$((prev + 1))" ] || fail "concurrent calls: $ts is not 1 ms after the line before"
                prev=$now
              done < <(jq -r .ts "$c")
              unset LD_PRELOAD FAKETIME

              # A free lock is taken without a word; a held one is waited for,
              # said once, and the line lands after the holder's own, which the
              # program built for a holder appends without waiting.
              w=/build/waiting.jsonl
              ${append} --file "$w" '{"host":"h","kind":"waiting","waiting":"needs-push","commit":"a"}' 2>/build/free.err
              [ ! -s /build/free.err ] || fail "a free lock was reported: $(cat /build/free.err)"
              exec 8>>"$w.lock"
              ${flock} -x 8
              ${append} --file "$w" '{"host":"h","kind":"waiting","waiting":"needs-push","commit":"c"}' 2>/build/wait.err 8>&- &
              for _ in $(seq 50); do [ ! -s /build/wait.err ] || break; sleep 0.1; done
              timeout 10 ${appendHeld} --file "$w" '{"host":"h","kind":"waiting","waiting":"needs-push","commit":"b"}' ||
                fail "the holder's own append failed or waited for its lock"
              [ "$(wc -l <"$w")" = 2 ] || fail "a line was appended while another held the lock: $(paste -s -d ' ' "$w")"
              exec 8>&-
              wait
              [ "$(jq -r .commit "$w" | paste -s -d ' ' -)" = "a b c" ] || fail "the waiting line did not land last: $(paste -s -d ' ' "$w")"
              [ "$(cat /build/wait.err)" = "deploy-record-append: waiting for $w.lock, which another writer or fleet-converge-gate holds" ] ||
                fail "the wait was not said once: $(cat /build/wait.err)"

              while read -r line; do
                ${append} --file /build/written.jsonl "$line" || fail "a line the programs write was refused: $line"
              done <${written}
              [ "$(jq -c 'del(.ts)' /build/written.jsonl)" = "$(cat ${written})" ] || fail "a line was changed: $(cat /build/written.jsonl)"

              # A planted line is refused, says so without its raw text, and
              # is taken by the program without the rule.
              refused() {
                status=0
                ${append} --file /build/planted.jsonl "$2" 2>/build/planted.err || status=$?
                [ "$status" = 2 ] && [ ! -e /build/planted.jsonl ] || fail "exit $status for the planted line $2"
                [ "$(wc -l </build/planted.err)" = 1 ] || fail "the refusal repeats a planted text: $(cat /build/planted.err)"
                case $1 in
                  ${lib.concatStrings (
                    lib.mapAttrsToList (name: program: "${name}) mutant=${program} ;;\n") mutants
                  )}
                esac
                ${pkgs.runtimeShell} "$mutant" --file "/build/$1.jsonl" "$2" || fail "the mutant $1 refuses $2 too"
              }
              ${lib.concatMapStrings (
                case: "refused ${lib.head case} ${lib.escapeShellArg (builtins.toJSON (lib.last case))}\n"
              ) planted}
              refused manyObjects '{"host":"h","kind":"release","release":"$(id)","by":"op"} {"host":"h","kind":"waiting","waiting":"needs-push","commit":"c"}'
              ${lib.optionalString
                (builtins.tryEval (
                  self.lib.deployRecordScript {
                    inherit pkgs append;
                    hostName = "h'";
                  }
                )).success
                ''fail "a host whose name the helper refuses evaluates"''
              }

              before=$(wc -l <"$f")
              for bad in '{"host":"h","waiting":"needs-push"}' '{"host":"h","kind":"waiting","ts":"2026-11-30T12:00:00Z"}' '[]' 'not json'; do
                status=0
                ${append} --file "$f" "$bad" 2>/dev/null || status=$?
                [ "$status" = 2 ] || fail "the malformed call $bad exited $status, not 2"
              done
              [ "$(wc -l <"$f")" = "$before" ] || fail "a malformed call appended a line"

              [ "$(jq -rn -f ${newestClosure} ${mixed})" = /nix/store/running ] ||
                fail "the readers' program did not take the activation before the hold and release lines: $(jq -rn -f ${newestClosure} ${mixed})"
              [ "$(jq -rn -f ${newestClosure} ${holdOnly})" = "" ] ||
                fail "the readers' program found a closure in a record of one hold line"
              touch $out
            ''
          );
    };
}
