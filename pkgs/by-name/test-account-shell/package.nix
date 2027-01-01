# test-account-shell: a shell for a test account without the host's shell
# contributions, and a report of what the host gives it regardless
# (flake.lib.testAccounts, flake.lib.testAccountConfounders). The build runs
# the program under stubs for macOS's id, scutil and env. The program must
# refuse another account and a missing default-profile file before starting
# anything, and start zsh under a cleared environment otherwise. When it is run
# once with a real env and zsh, the account's ~/.zshenv must take effect once.
{
  lib,
  inputs,
  writeShellApplication,
  writeText,
  runtimeShell,
  coreutils,
  gnused,
  jq,
  zsh,
}:
let
  records = writeText "test-accounts.json" (builtins.toJSON inputs.self.lib.testAccounts);
  confounders = writeText "test-account-confounders.json" (
    builtins.toJSON inputs.self.lib.testAccountConfounders
  );
in
writeShellApplication {
  name = "test-account-shell";
  runtimeInputs = [
    coreutils
    gnused
    jq
  ];
  text = ''
    records=${records}
    confounders=${confounders}
  ''
  + builtins.readFile ./test-account-shell.sh;
  derivationArgs.postCheck = ''
    t=$TMPDIR/cases
    mkdir -p "$t/stub" "$t/profile/etc/profile.d" "$t/profile/etc/ssl/certs" "$t/etc/paths.d"
    printf '/usr/local/bin\n/usr/bin\n/bin\n/usr/sbin\n/sbin\n' >"$t/etc/paths"
    printf '/System/Cryptexes/App/usr/bin\n' >"$t/etc/paths.d/10-cryptex"
    printf '/usr/local/MacGPG2/bin\n' >"$t/etc/paths.d/MacGPG2"
    cat >"$t/stub/id" <<'EOF'
    #!${runtimeShell}
    case $1 in -un) echo "$STUB_USER" ;; -u) echo "$STUB_UID" ;; *) exit 2 ;; esac
    EOF
    cat >"$t/stub/scutil" <<'EOF'
    #!${runtimeShell}
    echo "$STUB_HOST"
    EOF
    cat >"$t/stub/env" <<'EOF'
    #!${runtimeShell}
    printf '%s\n' "$@" >"$STUB_CALLS"
    EOF
    chmod +x "$t/stub/"*
    sed -e "s|/usr/bin/id|$t/stub/id|g" \
      -e "s|/usr/sbin/scutil|$t/stub/scutil|g" \
      -e "s|/usr/bin/env|$t/stub/env|g" \
      -e "s|/nix/var/nix/profiles/default|$t/profile|g" \
      -e "s|/etc/paths|$t/etc/paths|g" \
      "$target" >"$t/program"
    chmod +x "$t/program"
    sed -e "s|/usr/bin/id|$t/stub/id|g" \
      -e "s|/usr/sbin/scutil|$t/stub/scutil|g" \
      -e "s|/usr/bin/env|${coreutils}/bin/env|g" \
      -e "s|/bin/zsh|${zsh}/bin/zsh|g" \
      -e "s|/nix/var/nix/profiles/default|$t/profile|g" \
      -e "s|/etc/paths|$t/etc/paths|g" \
      -e "s|/Users/|$t/Users/|g" \
      "$target" >"$t/real"
    chmod +x "$t/real"
    export PATH=${
      lib.makeBinPath [
        coreutils
        gnused
      ]
    }:$PATH
    fail() { echo "test-account-shell check: $*" >&2; exit 1; }

    run() {
      STUB_USER=$1 STUB_UID=$2 STUB_HOST=$3 STUB_CALLS=$t/calls "$t/program" "''${@:4}" 2>"$t/err" >"$t/out"
    }

    # Another account: refused, naming it, before anything starts.
    rm -f "$t/calls"
    if run crs58 501 stibnite -c true; then fail "crs58 was not refused"; fi
    grep -q "crs58 (uid 501) is no test account of stibnite" "$t/err" || fail "crs58's refusal: $(cat "$t/err")"
    [ ! -e "$t/calls" ] || fail "env ran for crs58"

    # The test account on another host: refused.
    if run runner 502 argentum -c true; then fail "runner on argentum was not refused"; fi
    [ ! -e "$t/calls" ] || fail "env ran on argentum"

    # The default profile lacks the installer's files: refused.
    if run runner 502 stibnite -c true; then fail "a missing nix-daemon.sh was not refused"; fi
    grep -q "nix-daemon.sh is missing" "$t/err" || fail "missing-profile refusal: $(cat "$t/err")"
    [ ! -e "$t/calls" ] || fail "env ran without the default profile"

    # The test account on its host: a cleared environment, macOS's PATH, a
    # zsh -f sourcing the default profile before the account's shell starts.
    touch "$t/profile/etc/profile.d/nix-daemon.sh" "$t/profile/etc/ssl/certs/ca-bundle.crt"
    run runner 502 stibnite -c 'echo $PATH' || fail "runner was refused: $(cat "$t/err")"
    head -1 "$t/calls" | grep -qx -- -i || fail "env was not called with -i: $(cat "$t/calls")"
    grep -qx "PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:/System/Cryptexes/App/usr/bin" "$t/calls" || fail "PATH: $(cat "$t/calls")"
    grep -qx "NIX_SSL_CERT_FILE=$t/profile/etc/ssl/certs/ca-bundle.crt" "$t/calls" || fail "NIX_SSL_CERT_FILE: $(cat "$t/calls")"
    grep -qx "HOME=/Users/runner" "$t/calls" || fail "HOME: $(cat "$t/calls")"
    [ "$(grep -c = "$t/calls")" = 9 ] || fail "the environment holds more than its nine variables: $(cat "$t/calls")"
    grep -qx /bin/zsh "$t/calls" && grep -qx -- -f "$t/calls" || fail "zsh -f not started: $(cat "$t/calls")"
    grep -qx 'echo $PATH' "$t/calls" || fail "the command was not passed: $(cat "$t/calls")"

    # With a real env and zsh, a ~/.zshenv that appends to PATH takes effect
    # once: the PATH is macOS's followed by its tail, once.
    mkdir -p "$t/Users/runner"
    echo 'export PATH="$PATH:/opt/homebrew/bin:$HOME/.local/bin"' >"$t/Users/runner/.zshenv"
    STUB_USER=runner STUB_UID=502 STUB_HOST=stibnite "$t/real" -c 'print -r -- $PATH' >"$t/out" 2>"$t/err" ||
      fail "the real shell failed: $(cat "$t/err")"
    [ "$(cat "$t/out")" = "/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:/System/Cryptexes/App/usr/bin:/opt/homebrew/bin:$t/Users/runner/.local/bin" ] ||
      fail "the account's PATH tail is not there exactly once: $(cat "$t/out")"

    # The report prints every inventory entry with its handling.
    run runner 502 stibnite --report || fail "--report failed: $(cat "$t/err")"
    [ "$(grep -c '^\[\(removed\|absent\|residual\|stock\)\] ' "$t/out")" = ${toString (lib.length inputs.self.lib.testAccountConfounders)} ] || fail "--report rows: $(cat "$t/out")"
    grep -qx -- -f "$t/calls" && grep -qxF '. "$1"; exec /bin/zsh -d -c "$2"' "$t/calls" ||
      fail "a report probe does not start like the shell, a zsh -f sourcing the profile and then zsh -d: $(cat "$t/calls")"

    # A report probe sees the PATH the shell gives: run for real with one
    # probe printing it, the profile's PATH followed by the account's tail
    # once.
    echo '[{"name":"path","source":"test","handling":"residual","probe":"print -r -- $PATH"}]' >"$t/confounders.json"
    sed "s|^confounders=.*|confounders=$t/confounders.json|" "$t/real" >"$t/real-report"
    chmod +x "$t/real-report"
    STUB_USER=runner STUB_UID=502 STUB_HOST=stibnite "$t/real-report" --report >"$t/out" 2>"$t/err" ||
      fail "the real report failed: $(cat "$t/err")"
    grep -qx "    /usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:/System/Cryptexes/App/usr/bin:/opt/homebrew/bin:$t/Users/runner/.local/bin" "$t/out" ||
      fail "the report's probe saw another PATH: $(cat "$t/out")"
  '';
  meta = {
    description = "Start a test account's shell without the host's shell contributions, or report what the host gives every account";
    license = lib.licenses.asl20;
    mainProgram = "test-account-shell";
  };
}
