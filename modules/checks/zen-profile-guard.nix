# checks.x86_64-linux.zen-profile-guard: the guard against three config
# roots, one whose installs.ini opens the profile (exit 0), one whose
# installs.ini opens only another profile (exit 1, printing every Default=),
# and one with no installs.ini (exit 0 with a warning).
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
      # nixbot: 0 runs, too few to class
      testSizes.checks.zen-profile-guard = {
        class = "medium";
        measured = false;
      };
      checks.zen-profile-guard =
        pkgs.runCommand "zen-profile-guard"
          {
            nativeBuildInputs = [
              self'.packages.zen-profile-guard
              pkgs.gnugrep
            ];
          }
          ''
            profile='abcd1234.Default (release)'
            installs() {
              mkdir -p "$1"
              printf '[278CDD2020B02885]\nDefault=Profiles/%s\nLocked=1\n\n[9EBD2AC824310766]\nDefault=Profiles/wqult0xo.Default (twilight)\nLocked=1\n' "$2" > "$1/installs.ini"
            }
            expect() {
              local want=$1 name=$2 root=$3 got=0
              zen-profile-guard "$root" "$profile" 2> "$name.err" || got=$?
              if [[ $got != "$want" ]]; then
                echo "$name: expected exit $want, got $got" >&2
                cat "$name.err" >&2
                exit 1
              fi
            }

            installs matching "$profile"
            expect 0 matching matching

            installs mismatching 'zzzz9999.Other'
            expect 1 mismatching mismatching
            grep -Fx 'Default=Profiles/zzzz9999.Other' mismatching.err
            grep -Fx 'Default=Profiles/wqult0xo.Default (twilight)' mismatching.err

            mkdir absent
            expect 0 absent absent
            grep -F 'absent; launch Zen once' absent.err

            touch $out
          '';
    };
}
