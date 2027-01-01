# nix-store-fseventsd: makes, removes and reports the marker that keeps
# fseventsd from delivering events on the Nix store volume. The darwin base
# part base-nix-store-fseventsd runs it from activation and installs it on
# every Mac. The check runs the program against a scratch directory standing
# in for /nix, with the device and boot-time readings stubbed; the --probe
# path needs fseventsd and a Nix daemon, so the check does not run it. Only
# aarch64-darwin is packaged; elsewhere this file yields null.
{
  lib,
  stdenv,
  writeShellApplication,
  runtimeShell,
  coreutils,
  fswatch,
  gnugrep,
  gnused,
}:
if stdenv.hostPlatform.system != "aarch64-darwin" then
  null
else
  writeShellApplication {
    name = "nix-store-fseventsd";
    runtimeInputs = [
      coreutils
      fswatch
      gnugrep
      gnused
    ];
    text = builtins.readFile ./nix-store-fseventsd.sh;
    derivationArgs.postCheck = ''
      export PATH=${
        lib.makeBinPath [
          coreutils
          gnugrep
          gnused
        ]
      }:$PATH
      t=$TMPDIR/cases
      mkdir -p "$t"
      # stat -c %d PATH: with STUB_VOLUME set, PATH/.. reads as another
      # device, so the scratch root counts as the root of its own volume.
      {
        echo "#!${runtimeShell}"
        echo 'if [ -n "''${STUB_VOLUME:-}" ]; then case $3 in */..) echo 1 ;; *) echo 2 ;; esac; exit 0; fi'
        echo 'exec stat "$@"'
      } >"$t/stat"
      {
        echo "#!${runtimeShell}"
        echo 'echo "{ sec = $STUB_BOOT, usec = 0 } Thu Jan  1 00:00:00 1970"'
      } >"$t/sysctl"
      chmod +x "$t/stat" "$t/sysctl"
      sed -e "s|stat -c %d|$t/stat -c %d|g" -e "s|/usr/sbin/sysctl|$t/sysctl|" "$target" >"$t/run"
      chmod +x "$t/run"
      grep -qF "$t/stat -c %d" "$t/run" || { echo "the device reading was not rewritten" >&2; exit 1; }
      grep -qF "$t/sysctl" "$t/run" || { echo "the boot-time reading was not rewritten" >&2; exit 1; }

      fail() { echo "nix-store-fseventsd check: $*" >&2; exit 1; }
      # expect STATUS SAYS COMMAND...: the run exits STATUS and its output
      # holds SAYS ("" for no output at all).
      expect() {
        local want=$1 says=$2 got=0
        shift 2
        "$@" >"$t/out" 2>&1 || got=$?
        [ "$got" = "$want" ] || fail "$* exited $got, not $want: $(cat "$t/out")"
        if [ -z "$says" ]; then
          [ ! -s "$t/out" ] || fail "$* printed: $(cat "$t/out")"
        else
          grep -qF -- "$says" "$t/out" || fail "$* did not say \`$says\`: $(cat "$t/out")"
        fi
      }
      r=$t/nix
      mkdir "$r"

      expect 0 "" "$t/run" deliver "$r"
      [ -z "$(ls -A "$r")" ] || fail "deliver wrote into a root that held nothing"

      expect 0 "is not the root of its own volume" "$t/run" ignore "$r"
      [ ! -e "$r/.fseventsd" ] || fail "a marker was written outside a volume root"
      expect 4 "the marker does not apply" "$t/run" status "$r"

      export STUB_VOLUME=1 STUB_BOOT=1000
      expect 0 "" "$t/run" deliver "$r"
      [ -z "$(ls -A "$r")" ] || fail "deliver wrote into a volume root that held nothing"
      expect 1 "is absent" "$t/run" status "$r"
      expect 0 "takes effect after the next restart" "$t/run" ignore "$r"
      [ -f "$r/.fseventsd/ignore" ] || fail "no marker after ignore"
      [ "$(stat -c %a "$r/.fseventsd")" = 755 ] || fail "the directory's mode is $(stat -c %a "$r/.fseventsd")"
      [ "$(stat -c %a "$r/.fseventsd/ignore")" = 644 ] || fail "the marker's mode is $(stat -c %a "$r/.fseventsd/ignore")"
      expect 3 "made after the last restart" "$t/run" status "$r"

      touch -d @500 "$r/.fseventsd/ignore"
      expect 0 "" "$t/run" ignore "$r"
      [ "$(stat -c %Y "$r/.fseventsd/ignore")" = 500 ] || fail "a second ignore rewrote the marker"
      expect 0 "predates the last restart" "$t/run" status "$r"

      : >"$r/.fseventsd/no_log"
      expect 1 "checks it first" "$t/run" status "$r"
      expect 0 "takes effect after the next restart" "$t/run" ignore "$r"
      [ ! -e "$r/.fseventsd/no_log" ] || fail "ignore left no_log in place"
      [ "$(stat -c %Y "$r/.fseventsd/ignore")" = 500 ] || fail "removing no_log rewrote the marker"

      expect 0 "takes effect after the next restart" "$t/run" deliver "$r"
      [ ! -e "$r/.fseventsd" ] || fail "deliver left the empty directory"
      expect 0 "" "$t/run" deliver "$r"
      expect 1 "is absent" "$t/run" status "$r"

      "$t/run" ignore "$r" 2>/dev/null
      : >"$r/.fseventsd/kept"
      expect 0 "removed" "$t/run" deliver "$r"
      [ -f "$r/.fseventsd/kept" ] || fail "deliver removed a directory that held another file"
      rm -r "$r/.fseventsd"

      : >"$r/.fseventsd"
      got=0
      "$t/run" ignore "$r" 2>/dev/null || got=$?
      [ "$got" != 0 ] || fail "ignore succeeded where .fseventsd is a file"
      rm "$r/.fseventsd"

      expect 2 "usage:" "$t/run" frobnicate
      expect 2 "usage:" "$t/run" ignore "$r" "$r"
    '';
    meta = {
      description = "Make, remove and report the marker that keeps fseventsd from delivering Nix store events";
      license = lib.licenses.asl20;
      mainProgram = "nix-store-fseventsd";
      platforms = [ "aarch64-darwin" ];
    };
  }
