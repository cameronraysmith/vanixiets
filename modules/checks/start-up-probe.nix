# checks.x86_64-linux.start-up-probe: the probe of
# modules/nixos/start-up-probe.nix on a fixture host. Each condition has a
# case, and each mutant must fail the case its name gives.
{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      inherit (self.lib.startUpProbe) seriesName;
      # The fixture's paths are relative to the directory each case runs in.
      probe = self.lib.startUpProbe.probe pkgs {
        out = "start-up.prom";
        systemctl = "./systemctl";
        current = "current";
        profile = "profile";
        record = "record";
      };
      mutants = {
        same = {
          from = "!= \"$(readlink";
          to = "!= \"x$(readlink";
        };
        held = {
          from = "! held && ";
          to = "";
        };
        expired = {
          from = "> $now";
          to = "> \"\"";
        };
        released = {
          from = ".release == $id";
          to = "false";
        };
        watched = {
          from = " && ! watched";
          to = "";
        };
        garbled = {
          from = "fromjson?";
          to = "fromjson";
        };
      };
      mutant =
        name:
        { from, to }:
        pkgs.runCommand "start-up-probe-${name}" { } ''
          cp ${lib.getExe probe} "$out"
          chmod +w "$out"
          substituteInPlace "$out" --replace-fail ${lib.escapeShellArg from} ${lib.escapeShellArg to}
        '';
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.start-up-probe.class = "small";
      checks.start-up-probe = pkgs.runCommand "start-up-probe" { } ''
        mkdir a b host
        cd host
        hold='{"kind":"hold","hold":"aaaaaaaaaaaa","until":"2999-01-01T00:00:00.000Z"}'
        release='{"kind":"release","release":"aaaaaaaaaaaa"}'
        # judge <probe> <case>: whether the probe writes the case's value.
        judge() {
          ln -sfn ../a current
          ln -sfn ../b profile
          printf '#!${pkgs.runtimeShell}\n' >systemctl
          chmod +x systemctl
          : >record
          want=0
          case $2 in
            same) ln -sfn ../a profile ;;
            differs) want=1 ;;
            noRecord) rm record; want=1 ;;
            held) echo "$hold" >record ;;
            expired) echo "''${hold/2999/1999}" >record; want=1 ;;
            released) printf '%s\n' "$hold" "$release" >record; want=1 ;;
            heldAgain) printf '%s\n' "$hold" "$release" "''${hold/aaaaaaaaaaaa/bbbbbbbbbbbb}" >record ;;
            garbled) printf '%s\n' '{"kind":' "$hold" >record ;;
            watched) echo 'echo "fleet-deploy-watch-x.service loaded active running"' >>systemctl ;;
          esac
          rm -f start-up.prom
          "$1" && grep -qxF "${seriesName} $want" start-up.prom
        }
        for case in same differs noRecord held expired released heldAgain garbled watched; do
          judge ${lib.getExe probe} "$case" || { echo "FAIL: $case"; cat start-up.prom; exit 1; }
          echo "ok: $case"
        done
        ${lib.concatStrings (
          lib.mapAttrsToList (name: change: ''
            if judge ${mutant name change} ${name} 2>/dev/null; then echo "FAIL: the mutant ${name} passed its case"; exit 1; fi
            echo "ok: mutant ${name} rejected"
          '') mutants
        )}
        touch "$out"
      '';
    };
}
