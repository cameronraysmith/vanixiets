# test-account-reset: removes one application's state, or everything in the
# home but the account's key, from a test account (flake.lib.testAccounts,
# flake.testAccountAppResets). The build runs the program under stubs for
# macOS's id, scutil, stat, launchctl, pgrep and mdfind, with recording stubs
# for every command that changes state (defaults, rm, security, tccutil,
# plutil): each refusal must exit non-zero with its own message before any of
# them runs, an app reset must call exactly the entry's removals, and a home
# reset must keep only the keep-list and recreate the stock folders.
{
  lib,
  inputs,
  writeShellApplication,
  writeText,
  runtimeShell,
  coreutils,
  gnused,
  jq,
}:
let
  records = writeText "test-accounts.json" (builtins.toJSON inputs.self.lib.testAccounts);
  resets = writeText "test-account-app-resets.json" (
    builtins.toJSON inputs.self.testAccountAppResets
  );
  rm = lib.getExe' coreutils "rm";
in
writeShellApplication {
  name = "test-account-reset";
  runtimeInputs = [
    coreutils
    jq
  ];
  text = ''
    records=${records}
    resets=${resets}
  ''
  + builtins.readFile ./test-account-reset.sh;
  derivationArgs.postCheck = ''
    t=$TMPDIR/cases
    mkdir -p "$t/stub"
    stub() {
      { echo "#!${runtimeShell}"; cat; } >"$t/stub/$1"
      chmod +x "$t/stub/$1"
    }
    stub id <<'EOF'
    case $1 in -un) echo "$STUB_USER" ;; -u) echo "$STUB_UID" ;; *) exit 2 ;; esac
    EOF
    stub scutil <<'EOF'
    echo "$STUB_HOST"
    EOF
    stub stat <<'EOF'
    echo "$STUB_CONSOLE"
    EOF
    stub launchctl <<'EOF'
    [ "$STUB_GUI" = 1 ]
    EOF
    # pgrep -u UID -f PATTERN: matches when the one stubbed process's command
    # line holds PATTERN.
    stub pgrep <<'EOF'
    [ -n "$STUB_PROCESS" ] && case $STUB_PROCESS in *"$4"*) true ;; *) false ;; esac
    EOF
    stub mdfind <<'EOF'
    [ -n "$STUB_MDFIND" ] && echo "$STUB_MDFIND"
    exit "''${STUB_MDFIND_EXIT:-0}"
    EOF
    stub defaults <<'EOF'
    echo "defaults $*" >>"$STUB_CALLS"
    EOF
    stub rm <<'EOF'
    echo "rm $*" >>"$STUB_CALLS"
    exec ${rm} "$@"
    EOF
    stub security <<'EOF'
    echo "security $*" >>"$STUB_CALLS"
    case $1 in
    find-generic-password) [ -e "$STUB_KEYCHAIN" ] ;;
    delete-generic-password) ${rm} -f "$STUB_KEYCHAIN" ;;
    esac
    EOF
    stub tccutil <<'EOF'
    echo "tccutil $*" >>"$STUB_CALLS"
    EOF
    stub plutil <<'EOF'
    echo "plutil $*" >>"$STUB_CALLS"
    EOF
    program=$t/program
    sed -e "s|/usr/bin/id|$t/stub/id|g" \
      -e "s|/usr/sbin/scutil|$t/stub/scutil|g" \
      -e "s|/usr/bin/stat|$t/stub/stat|g" \
      -e "s|/bin/launchctl|$t/stub/launchctl|g" \
      -e "s|/usr/bin/pgrep|$t/stub/pgrep|g" \
      -e "s|/usr/bin/mdfind|$t/stub/mdfind|g" \
      -e "s|/usr/bin/defaults|$t/stub/defaults|g" \
      -e "s|/bin/rm|$t/stub/rm|g" \
      -e "s|/usr/bin/security|$t/stub/security|g" \
      -e "s|/usr/bin/tccutil|$t/stub/tccutil|g" \
      -e "s|/usr/bin/plutil|$t/stub/plutil|g" \
      -e "s|/Users/|$t/Users/|g" \
      "$target" >"$program"
    chmod +x "$program"
    export PATH=${
      lib.makeBinPath [
        coreutils
        gnused
      ]
    }:$PATH
    fail() { echo "test-account-reset check: $*" >&2; exit 1; }

    calls=$t/calls
    run() {
      STUB_USER=''${USER_:-runner} STUB_UID=''${UID_:-502} STUB_HOST=''${HOST_:-stibnite} \
        STUB_CONSOLE=''${CONSOLE_:-root} STUB_GUI=''${GUI_:-0} STUB_PROCESS=''${PROCESS_:-} \
        STUB_MDFIND=''${MDFIND_:-} STUB_MDFIND_EXIT=''${MDFIND_EXIT_:-0} \
        STUB_CALLS=$calls STUB_KEYCHAIN=$t/keychain "''${PROGRAM_:-$program}" "$@" >"$t/out" 2>"$t/err"
    }
    # A refusal exits non-zero, says `$1`, and calls no stubbed mutator.
    refused() {
      local says=$1
      shift
      ${rm} -f "$calls"
      if run "$@"; then fail "not refused ($says)"; fi
      grep -qF -- "$says" "$t/err" || fail "expected \`$says\`, got: $(cat "$t/err")"
      grep -q "nothing was removed" "$t/err" || fail "no refusal ($says): $(cat "$t/err")"
      [ ! -e "$calls" ] || fail "a mutator ran ($says): $(cat "$calls")"
    }

    USER_=crs58 UID_=501 refused "crs58 (uid 501) is no test account of stibnite" app raycast
    HOST_=argentum refused "runner (uid 502) is no test account of argentum" home
    CONSOLE_=runner refused "runner is logged in at the console" app raycast
    GUI_=1 refused "runner has a desktop session (launchctl gui/502)" home
    PROCESS_=/Applications/Raycast.app/Contents/MacOS/Raycast \
      refused "/Applications/Raycast.app runs under runner" app raycast
    PROCESS_="/usr/bin/open -b com.raycast.macos" refused "com.raycast.macos runs under runner" app raycast
    MDFIND_=/Volumes/Apps/Raycast.app PROCESS_=/Volumes/Apps/Raycast.app/Contents/MacOS/Raycast \
      refused "/Volumes/Apps/Raycast.app (com.raycast.macos) runs under runner" app raycast
    MDFIND_EXIT_=1 refused "Spotlight could not search for com.raycast.macos" app raycast
    refused "no reset entry for nosuch; the applications that can be reset are: raycast" app nosuch

    # An app reset removes exactly the entry's state.
    home=$t/Users/runner
    mkdir -p "$home/Library/Caches/com.raycast.macos" "$home/.config/raycast" "$home/Library/Caches/other"
    touch "$t/keychain"
    ${rm} -f "$calls"
    run app raycast || fail "app raycast failed: $(cat "$t/err")"
    grep -qx "defaults delete com.raycast.macos" "$calls" || fail "no defaults delete: $(cat "$calls")"
    grep -qx "rm -rf -- $home/Library/Caches/com.raycast.macos" "$calls" || fail "cache not removed: $(cat "$calls")"
    grep -qx "rm -rf -- $home/.config/raycast" "$calls" || fail ".config/raycast not removed: $(cat "$calls")"
    [ -d "$home/Library/Caches/other" ] || fail "another application's cache was removed"
    grep -qx "security delete-generic-password -s com.raycast.macos" "$calls" || fail "keychain item not removed: $(cat "$calls")"
    grep -qx "plutil -remove AppleSymbolicHotKeys.64 .*" "$calls" || fail "hotkey 64 not removed: $(cat "$calls")"
    grep -qx "defaults import com.apple.symbolichotkeys .*" "$calls" || fail "hotkeys not imported: $(cat "$calls")"
    grep -qx "tccutil reset All com.raycast.macos" "$calls" || fail "grants not reset: $(cat "$calls")"

    # A table the Nix option would reject, to show what the program itself
    # does with it: a path holding a newline is one path, and a path whose
    # parent is a symlink out of the home is refused before anything is removed.
    withPaths() {
      ${lib.getExe jq} --argjson p "$1" '.raycast.paths = $p' ${resets} >"$t/resets.json"
      sed "s|${resets}|$t/resets.json|" "$program" >"$t/program2"
      chmod +x "$t/program2"
    }
    mkdir -p "$home/Library/Caches/a" "$home/Library/Caches/b" "$home/Library/Caches/a"$'\n'"b"
    withPaths '["Library/Caches/a\nb"]'
    ${rm} -f "$calls"
    PROGRAM_=$t/program2 run app raycast || fail "newline path: $(cat "$t/err")"
    [ ! -e "$home/Library/Caches/a"$'\n'"b" ] || fail "the newline path was not removed"
    [ -d "$home/Library/Caches/a" ] && [ -d "$home/Library/Caches/b" ] || fail "the newline path was split"
    mkdir -p "$t/outside/x"
    ln -s "$t/outside" "$home/Linked"
    withPaths '["Linked/x"]'
    PROGRAM_=$t/program2 refused "resolves to $(realpath "$t/outside"), outside $home" app raycast
    [ -d "$t/outside/x" ] || fail "a path behind a symlinked folder was removed"

    # A home reset keeps only the keep-list and recreates the stock folders.
    mkdir -p "$home/.ssh" "$home/.config/sops/age" "$home/Documents/notes"
    touch "$home/.ssh/id_ed25519" "$home/.ssh/id_ed25519.pub" "$home/.ssh/known_hosts" \
      "$home/.config/sops/age/keys.txt" "$home/.config/sops/other.yaml" "$home/.CFUserTextEncoding" \
      "$home/.zshrc" "$home/Documents/notes/a"
    ${rm} -f "$calls"
    run home || fail "home failed: $(cat "$t/err")"
    left=$(cd "$home" && find . -type f | sort | tr '\n' ' ')
    [ "$left" = "./.CFUserTextEncoding ./.config/sops/age/keys.txt ./.ssh/id_ed25519 ./.ssh/id_ed25519.pub " ] || fail "home keeps: $left"
    for folder in Desktop Documents Downloads Library Movies Music Pictures; do
      [ "$(stat -c %a "$home/$folder")" = 700 ] || fail "$folder is not 0700"
      [ -z "$(ls -A "$home/$folder")" ] || fail "$folder is not empty"
    done
    [ "$(stat -c %a "$home/Public")" = 755 ] || fail "Public is not 0755"
    grep -qx "tccutil reset All" "$calls" || fail "the account's grants were not reset: $(cat "$calls")"
  '';
  meta = {
    description = "Reset one application's state, or the whole home, of a test account that is logged out";
    license = lib.licenses.mit;
    mainProgram = "test-account-reset";
  };
}
