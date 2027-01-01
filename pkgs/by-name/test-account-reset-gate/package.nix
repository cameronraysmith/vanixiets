# test-account-reset-gate: the program of apps.test-account-reset. It runs the
# fleet's test-account-reset, whose output path it has built in, only after a
# darwin clone run recorded that this output passed, in a record owned by
# stibnite's deploy account; otherwise it refuses, naming the clone test.
# The check runs the program against fixture records and a stub reset. Only
# aarch64-darwin is packaged; elsewhere this file yields null.
{
  lib,
  stdenv,
  inputs,
  writeShellApplication,
  runtimeShell,
  coreutils,
  gnused,
  jq,
  test-account-reset,
  # The darwin clone tests' records root and passing-record directory, from
  # flake.lib.devloopCollection, their one source.
  recordsRoot ? inputs.self.lib.devloopCollection.darwinVmTestRecordsRoot,
  passedDir ? inputs.self.lib.devloopCollection.darwinVmTestPassedDir,
}:
let
  operator = inputs.self.lib.hosts.stibnite.deployUser;
in
if stdenv.hostPlatform.system != "aarch64-darwin" then
  null
else
  writeShellApplication {
    name = "test-account-reset-gate";
    runtimeInputs = [
      coreutils
      jq
    ];
    text = ''
      reset=${lib.getExe test-account-reset}
      operator=${operator}
      root=${recordsRoot}
      passed=${passedDir}
    ''
    + builtins.readFile ./test-account-reset-gate.sh;
    derivationArgs.postCheck = ''
      export PATH=${
        lib.makeBinPath [
          coreutils
          gnused
          jq
        ]
      }:$PATH
      t=$TMPDIR/cases
      me=$(id -un)
      out=$t/store/0000000000000000000000000000000a-test-account-reset
      mkdir -p "$out/bin" "$t/root/darwin-vm-test/passed/darwin-test-account-reset"
      {
        echo "#!${runtimeShell}"
        echo 'printf "%s\n" "$@" >"$STUB_RAN"'
      } >"$out/bin/test-account-reset"
      chmod +x "$out/bin/test-account-reset"
      # stat -c %U -- PATH, answered from STUB_OWNERS ("PATH OWNER" lines),
      # since the sandbox has one account.
      {
        echo "#!${runtimeShell}"
        echo 'while read -r p o; do [ "$p" = "$4" ] && { echo "$o"; exit 0; }; done <<<"$STUB_OWNERS"'
        echo 'exec stat "$@"'
      } >"$t/stat"
      chmod +x "$t/stat"
      sed -e "s|^reset=.*|reset=$out/bin/test-account-reset|" \
        -e "s|^operator=.*|operator=$me|" \
        -e "s|^root=.*|root=$t/root|" \
        -e "s|^passed=.*|passed=$t/root/darwin-vm-test/passed|" \
        -e "s|stat -c %U --|$t/stat -c %U --|" \
        "$target" >"$t/gate"
      chmod +x "$t/gate"
      grep -q "^reset=$out/bin/test-account-reset$" "$t/gate" || { echo "the reset line was not rewritten" >&2; exit 1; }
      grep -q "^passed=$t/root/darwin-vm-test/passed$" "$t/gate" || { echo "the passed line was not rewritten" >&2; exit 1; }
      record=$t/root/darwin-vm-test/passed/darwin-test-account-reset/0000000000000000000000000000000a.json
      fail() { echo "test-account-reset-gate check: $*" >&2; exit 1; }
      refused() {
        local says=$1
        rm -f "$t/ran"
        if STUB_RAN=$t/ran "$t/gate" home 2>"$t/err"; then fail "not refused ($says)"; fi
        [ ! -e "$t/ran" ] || fail "the reset ran ($says)"
        grep -qF -- "$says" "$t/err" || fail "expected \`$says\`, got: $(cat "$t/err")"
        grep -qF "the clone test it needs, darwin-test-account-reset, is not defined" "$t/err" || fail "the refusal does not name the clone test: $(cat "$t/err")"
        grep -qF "$out" "$t/err" || fail "the refusal does not name the output: $(cat "$t/err")"
      }
      writeRecord() {
        jq -n --arg output "$1" --arg outcome "$2" '{output: $output, outcome: $outcome}' >"$record"
      }

      refused "there is no passing record $record"
      writeRecord "$out" passed
      STUB_OWNERS="$record runner" refused "$record is owned by runner, not $me"
      STUB_OWNERS="$t/root runner" refused "$t/root is owned by runner, not $me"
      chmod 0777 "$t/root"
      refused "$t/root has mode 777, writable by others than $me"
      chmod 0755 "$t/root"
      writeRecord /nix/store/0000000000000000000000000000000b-test-account-reset passed
      refused "names /nix/store/0000000000000000000000000000000b-test-account-reset, not $out"
      writeRecord "$out" failed
      refused "holds outcome failed, not passed"
      writeRecord "$out" passed
      STUB_RAN=$t/ran "$t/gate" app raycast || fail "a valid record was refused: $(cat "$t/err")"
      [ "$(cat "$t/ran")" = "app"$'\n'"raycast" ] || fail "the reset did not receive its arguments unchanged: $(cat "$t/ran")"
    '';
    meta = {
      description = "Run test-account-reset only after a darwin clone run passed this exact build of it";
      license = lib.licenses.asl20;
      mainProgram = "test-account-reset-gate";
      platforms = [ "aarch64-darwin" ];
    };
  }
