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
# without one it reads the link, as on NixOS. With a system profile naming
# system-42-link it writes "generation":"42" when that link resolves to the
# activated system and no generation when it resolves to another.
# Last it runs deploy-record-append (pkgs/by-name/deploy-record-append) under
# a clock frozen by libfaketime: two lines in one millisecond, a clock one
# second behind the last line (with and without milliseconds in that line's
# ts), and twenty concurrent calls each get a ts 1 ms after the line before;
# a call without kind, with ts or with no object appends nothing and exits 2.
# flake.lib.deployRecordNewestClosure, the readers' program, takes the
# newest line carrying a closure from a record mixing a line written before
# kind existed, an activation and hold and release lines after it.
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
      # Size classes (declare-test-size-classes design D1, D2): the median of
      # nixbot's uncached runs of at least 1 s, read 2026-11-24
      # (logs/tsc-4-durations-runs-20261124-141600.log).
      testSizes.checks = {
        # nixbot: 0 runs, too few to class (design D4)
        deploy-record-order = {
          class = "medium";
          measured = false;
        };
      };
      checks.deploy-record-order =
        let
          append = lib.getExe self'.packages.deploy-record-append;
          record = self.lib.deployRecordScript {
            inherit pkgs append;
            hostName = "h";
            file = "/build/records.jsonl";
            currentSystem = "/build/current-system";
            profile = "/build/profiles/system";
          };
          newestClosure = pkgs.writeText "deploy-record-newest-closure.jq" self.lib.deployRecordNewestClosure;
          mixed = pkgs.writeText "deploy-record-mixed.jsonl" ''
            {"host":"h","closure":"/nix/store/old","ts":"2026-11-01T00:00:00Z"}
            {"host":"h","kind":"activation","closure":"/nix/store/running","previous_closure":"/nix/store/old","generation":"7","ts":"2026-11-02T00:00:00.000Z"}
            {"host":"h","kind":"hold","hold":"abc","by":"op","session":"s","commit":"c","until":"2026-11-03T00:00:00Z","ts":"2026-11-02T00:00:00.001Z"}
            {"host":"h","kind":"release","release":"abc","by":"op","ts":"2026-11-02T00:00:00.002Z"}
          '';
          holdOnly = pkgs.writeText "deploy-record-hold-only.jsonl" ''
            {"host":"h","kind":"hold","hold":"abc","by":"op","session":"s","commit":"c","until":"2026-11-03T00:00:00Z","ts":"2026-11-02T00:00:00.001Z"}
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

              # The helper under a frozen clock.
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
              ${append} --file "$f" '{"host":"h","kind":"release","release":"abc","by":"op"}'
              [ "$(jq -r .ts <<<"$(last "$f")")" = "2026-11-30T12:00:01.251Z" ] ||
                fail "a clock one second behind the last line: $(last "$f")"
              printf '%s\n' '{"host":"h","closure":"/nix/store/y","ts":"2026-11-30T12:00:05Z"}' >>"$f"
              ${append} --file "$f" '{"host":"h","kind":"release","release":"abc","by":"op"}'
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
