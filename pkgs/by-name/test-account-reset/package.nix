# test-account-reset: removes one application's state, or everything in the
# home but the account's key, from a test account. The build runs the program
# under stubs for macOS's commands; rm, mkdir, chmod and ls also stand in for
# a privacy prompt, Full Disk Access and data vaults, and ls for the stock
# deny-delete ACL. Each refusal must exit non-zero before any mutator runs,
# an app reset must call exactly the entry's removals, a home reset must
# keep the keep-list and leave each protected or unlistable location listed;
# no run may reach a prompt or call tccutil, by its path or on PATH.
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
    # protected MODE ARG...: an argument at or below a path of STUB_GUARDED
    # records a privacy prompt and fails, and one at or below a path of
    # STUB_SILENT (refused without Full Disk Access), STUB_SEALED (refused
    # even a listing) or STUB_DENIED (refused by its permissions) fails; in
    # MODE tree, for a recursive removal, so does an argument holding one.
    # Each list is newline-separated. The program's own globbing, which lists
    # the folders it descends into, is not watched.
    stub protected <<'EOF'
    mode=$1
    shift
    for a in "$@"; do
      case $a in -*) continue ;; esac
      for list in STUB_GUARDED STUB_SILENT STUB_SEALED STUB_DENIED; do
        while IFS= read -r g; do
          [ -n "$g" ] || continue
          hit=
          case "$a/" in "$g"/*) hit=1 ;; esac
          if [ "$mode" = tree ]; then case "$g/" in "$a"/*) hit=1 ;; esac; fi
          if [ -n "$hit" ]; then
            [ "$list" = STUB_GUARDED ] && echo "$a" >>"$STUB_PROMPTS"
            exit 1
          fi
        done <<<"''${!list}"
      done
    done
    EOF
    stub rm <<'EOF'
    echo "rm $*" >>"$STUB_CALLS"
    "$(dirname "$0")/protected" tree "$@" || exit 1
    exec ${rm} "$@"
    EOF
    # ls -lde prints macOS's deny-delete ACL line for a path of STUB_ACL; a
    # listing of a path of STUB_DENIED fails with EACCES, of another refused
    # one with EPERM.
    stub ls <<'EOF'
    p=
    for a in "$@"; do case $a in -*) ;; *) p=$a ;; esac; done
    while IFS= read -r d; do [ "$p" = "$d" ] && { echo "ls: $p: Permission denied" >&2; exit 1; }; done <<<"$STUB_DENIED"
    "$(dirname "$0")/protected" self "$p" || { echo "ls: $p: Operation not permitted" >&2; exit 1; }
    case $1 in
    -lde)
      ${coreutils}/bin/ls -ld -- "$p" || exit 1
      while IFS= read -r k; do [ "$p" = "$k" ] && echo " 0: group:everyone deny delete"; done <<<"$STUB_ACL"
      ;;
    *) exec ${coreutils}/bin/ls "$@" ;;
    esac
    EOF
    mkdir -p "$t/watch"
    for c in mkdir chmod; do
      { echo "#!${runtimeShell}"; echo "\"$t/stub/protected\" self \"\$@\" || exit 1"; echo "exec ${coreutils}/bin/$c \"\$@\""; } >"$t/watch/$c"
      chmod +x "$t/watch/$c"
    done
    stub security <<'EOF'
    echo "security $*" >>"$STUB_CALLS"
    case $1 in
    find-generic-password) [ -e "$STUB_KEYCHAIN" ] ;;
    delete-generic-password) ${rm} -f "$STUB_KEYCHAIN" ;;
    esac
    EOF
    # tccutil, by its macOS path and first on PATH, records any call; a reset
    # from any account reaches the system TCC database, so none may happen.
    stub tccutil <<'EOF'
    echo "tccutil $*" >>"$STUB_TCCUTIL"
    EOF
    cp "$t/stub/tccutil" "$t/watch/tccutil"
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
      -e "s|/bin/ls|$t/stub/ls|g" \
      -e "s|/usr/bin/security|$t/stub/security|g" \
      -e "s|/usr/bin/tccutil|$t/stub/tccutil|g" \
      -e "s|/usr/bin/plutil|$t/stub/plutil|g" \
      -e "s|/Users/|$t/Users/|g" \
      -e "s|^export PATH=\"|export PATH=\"$t/watch:|" \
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
    home=$t/Users/runner
    guarded=(Desktop Documents Downloads Movies Music Pictures "Library/Application Support/AddressBook"
      Library/Calendars Library/CloudStorage Library/Containers "Library/Group Containers" "Library/Mobile Documents"
      Library/Photos)
    fullDisk=(.Trash Library/Mail Library/Messages Library/Safari "Library/Application Support/com.apple.TCC")
    sealed=(Library/Biome "Library/Application Support/FaceTime" Library/Metadata/CoreSpotlight)
    acl=(Library Public "Public/Drop Box" Library/Caches Library/Fonts)
    guardedPaths=$(printf "$home/%s\n" "''${guarded[@]}")
    fullDiskPaths=$(printf "$home/%s\n" "''${fullDisk[@]}")
    sealedPaths=$(printf "$home/%s\n" "''${sealed[@]}")
    aclPaths=$(printf "$home/%s\n" "''${acl[@]}")
    run() {
      local status=0
      STUB_USER=''${USER_:-runner} STUB_UID=''${UID_:-502} STUB_HOST=''${HOST_:-stibnite} \
        STUB_CONSOLE=''${CONSOLE_:-root} STUB_GUI=''${GUI_:-0} STUB_PROCESS=''${PROCESS_:-} \
        STUB_MDFIND=''${MDFIND_:-} STUB_MDFIND_EXIT=''${MDFIND_EXIT_:-0} \
        STUB_GUARDED=$guardedPaths STUB_SILENT="$fullDiskPaths"$'\n'"''${SILENT_:-}" \
        STUB_SEALED=$sealedPaths STUB_ACL=$aclPaths STUB_DENIED=''${DENIED_:-} \
        STUB_PROMPTS=$t/prompts STUB_CALLS=$calls STUB_KEYCHAIN=$t/keychain STUB_TCCUTIL=$t/tccutil \
        "''${PROGRAM_:-$program}" "$@" >"$t/out" 2>"$t/err" || status=$?
      [ ! -e "$t/prompts" ] || fail "a privacy prompt was reached: $(cat "$t/prompts")"
      [ ! -e "$t/tccutil" ] || fail "tccutil was called: $(cat "$t/tccutil")"
      return "$status"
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

    # A path that is, lies in or holds a protected location is refused by its
    # name in any case, and one that reaches one through a symlink once
    # resolved; each Full Disk Access-only location is refused too.
    withPaths '["Library/Containers/com.raycast.macos"]'
    PROGRAM_=$t/program2 refused "$home/Library/Containers/com.raycast.macos touches $home/Library/Containers (other applications' data containers)" app raycast
    withPaths '["desktop/x"]'
    PROGRAM_=$t/program2 refused "$home/desktop/x touches $home/Desktop (the Desktop folder)" app raycast
    withPaths '["Library/Application Support"]'
    PROGRAM_=$t/program2 refused "$home/Library/Application Support touches $home/Library/Application Support/AddressBook (contacts)" app raycast
    mkdir -p "$home/Desktop"
    ln -s "$home/Desktop" "$home/ToDesktop"
    withPaths '["ToDesktop/x"]'
    PROGRAM_=$t/program2 refused "$home/ToDesktop/x resolves into $home/Desktop (the Desktop folder)" app raycast
    for g in "''${fullDisk[@]}"; do
      withPaths "[\"$g/x\"]"
      PROGRAM_=$t/program2 refused "$home/$g/x touches $home/$g (" app raycast
    done

    # A home reset keeps the keep-list, leaves every protected location as it
    # is and lists it, empties every deny-delete ACL folder in place, leaves
    # and lists the folders macOS will not list, even one inside a plain
    # folder (Library/Metadata), which is then emptied around it and not
    # refused, and succeeds.
    protectedFiles=(Desktop/d Documents/notes/a Downloads/d Movies/m Music/Music/m
      "Pictures/Photos Library.photoslibrary/db" "Library/Application Support/AddressBook/ab" Library/Calendars/c
      Library/CloudStorage/s Library/Containers/com.x/c "Library/Group Containers/group.x/g"
      "Library/Mobile Documents/com~apple~CloudDocs/i" Library/Photos/p
      .Trash/t Library/Mail/m Library/Messages/m Library/Safari/s "Library/Application Support/com.apple.TCC/TCC.db")
    sealedFiles=(Library/Biome/b "Library/Application Support/FaceTime/f" Library/Metadata/CoreSpotlight/c)
    keptFiles=(.ssh/id_ed25519 .ssh/id_ed25519.pub .config/sops/age/keys.txt .CFUserTextEncoding)
    goneFiles=(.ssh/known_hosts .config/sops/other.yaml .zshrc "Library/Application Support/other/o" Library/Caches/c
      Library/Fonts/f Public/p "Public/Drop Box/d" Library/Metadata/other/o)
    for f in "''${protectedFiles[@]}" "''${sealedFiles[@]}" "''${keptFiles[@]}" "''${goneFiles[@]}"; do
      mkdir -p "$(dirname "$home/$f")"
      touch "$home/$f"
    done
    chmod 0750 "$home/Desktop"
    ${rm} -f "$calls"
    run home || fail "home failed: $(cat "$t/err")"
    for f in "''${protectedFiles[@]}" "''${sealedFiles[@]}" "''${keptFiles[@]}"; do
      [ -e "$home/$f" ] || fail "$f was removed"
    done
    for f in "''${goneFiles[@]}" Linked ToDesktop; do
      [ ! -e "$home/$f" ] && [ ! -L "$home/$f" ] || fail "$f was kept"
    done
    for a in "''${acl[@]}"; do
      [ -d "$home/$a" ] || fail "the deny-delete folder $a was removed"
    done
    [ "$(stat -c %a "$home/Desktop")" = 750 ] || fail "Desktop's mode was changed"
    [ "$(LC_ALL=C ls -A "$home/Library/Application Support" | LC_ALL=C sort | tr '\n' ' ')" = "AddressBook FaceTime com.apple.TCC " ] ||
      fail "Library/Application Support keeps more than AddressBook, FaceTime and com.apple.TCC"
    [ "$(stat -c %a "$home/Library")" = 700 ] || fail "Library is not 0700"
    [ "$(ls -A "$home/Library/Metadata")" = CoreSpotlight ] || fail "Library/Metadata keeps more than CoreSpotlight"
    [ "$(stat -c %a "$home/Public")" = 755 ] && [ "$(ls -A "$home/Public")" = "Drop Box" ] || fail "Public does not hold Drop Box alone, or is not 0755"
    for g in "''${guarded[@]}" "''${fullDisk[@]}"; do
      grep -qF "  $home/$g (" "$t/out" || fail "$g was not listed as left: $(cat "$t/out")"
    done
    for s in "''${sealed[@]}"; do
      sed -n '/refuses to list them/,$p' "$t/out" | grep -qx "  $home/$s" || fail "$s was not listed as unlistable: $(cat "$t/out")"
    done

    # An entry outside the protected locations that macOS refuses is named
    # and fails the reset; nothing else is listed as refused.
    touch "$home/Library/stuck"
    if SILENT_=$home/Library/stuck run home; then fail "a refused entry did not fail the reset"; fi
    [ "$(grep '^  ' "$t/err")" = "  $home/Library/stuck" ] || fail "refused: $(cat "$t/err")"

    # A folder whose listing fails for another reason than EPERM, such as a
    # root-owned 0700 folder, is refused and fails the reset; the folder
    # holding it is not.
    ${rm} -f "$home/Library/stuck"
    mkdir -p "$home/.cache/nix"
    touch "$home/.cache/nix/n"
    if DENIED_=$home/.cache/nix run home; then fail "a folder refusing its listing with EACCES did not fail the reset"; fi
    [ "$(grep '^  ' "$t/err")" = "  $home/.cache/nix" ] || fail "refused: $(cat "$t/err")"
  '';
  meta = {
    description = "Reset one application's state, or the whole home, of a test account that is logged out";
    license = lib.licenses.mit;
    mainProgram = "test-account-reset";
  };
}
