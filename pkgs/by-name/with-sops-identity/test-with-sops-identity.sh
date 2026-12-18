#!/usr/bin/env bash
# The package's integration test. It runs with-root-key and with-operator-key
# from the source script (with root_identity_file set as the package sets it),
# and from the built wrappers in $BUILT and $BUILT_MISSING, against throwaway
# software keys: the root is a software key behind an AGE-PLUGIN-YUBIKEY-1
# stub that the stand-in plugin on PATH decrypts with. Each assertion that
# could pass without the behaviour it names also runs against a mutant of the
# script that lacks that behaviour, and the mutant must fail it.
set -euo pipefail

: "${SOURCE:?}" "${BUILT:?}" "${BUILT_MISSING:?}"
# The builder exports out and name, which this script reuses as plain
# variables; exported, each change would show as a change the wrappers made.
export -n out name

work="$(mktemp -d)"
mkdir "$work/tmp" "$work/stubs"
export TMPDIR="$work/tmp"
failures=0

fail() {
  echo "FAIL: $*"
  failures=$((failures + 1))
}
ok() { echo "ok: $*"; }

# The outer account: a default key file and an ssh login key, each a decoy for
# the isolated modes, plus a decoy in SOPS_AGE_KEY.
outer="$work/outer"
mkdir -p "$outer/.ssh" "$outer/.config/sops/age"
export HOME="$outer" XDG_CONFIG_HOME="$outer/.config"
unset SOPS_AGE_KEY_FILE SOPS_AGE_KEY_CMD SOPS_AGE_SSH_PRIVATE_KEY_FILE SOPS_AGE_SSH_PRIVATE_KEY_CMD GNUPGHOME
age-keygen -pq=false -o "$outer/.config/sops/age/keys.txt" 2>/dev/null
age-keygen -pq=false -o "$work/env-decoy.txt" 2>/dev/null
age-keygen -pq=false -o "$work/root-secret.txt" 2>/dev/null
ssh-keygen -q -t ed25519 -N '' -C '' -f "$outer/.ssh/id_ed25519"
SOPS_AGE_KEY="$(grep '^AGE-SECRET-KEY-1' "$work/env-decoy.txt")"
export SOPS_AGE_KEY

stub="$(grep '^AGE-SECRET-KEY-1' "$work/root-secret.txt" | age-plugin-yubikey --stub)"
root_recipient="$(age-keygen -y "$work/root-secret.txt")"
printf '# Recipient: %s\n%s\n' "$root_recipient" "$stub" >"$work/root.txt"

encrypt() {
  printf 'v: %s\n' "$2" >"$work/$2.plain.yaml"
  sops encrypt --age "$1" --input-type yaml --output-type yaml "$work/$2.plain.yaml" >"$work/$2.yaml"
}
encrypt "$(age-keygen -y "$outer/.config/sops/age/keys.txt")" keyfile
encrypt "$(age-keygen -y "$work/env-decoy.txt")" envkey
# sops reads ~/.ssh/id_ed25519 as an ssh identity, which opens a stanza for
# the ssh public key, not one for its ssh-to-age image: sshkey is the decoy,
# login the file only the converted operator identity opens.
encrypt "$(cut -d' ' -f1-2 "$outer/.ssh/id_ed25519.pub")" sshkey
encrypt "$(ssh-to-age <"$outer/.ssh/id_ed25519.pub")" login
encrypt "$root_recipient" root

# Stand-ins for the deploy programs: each records that it ran.
for name in clan nh darwin-rebuild nixos-rebuild home-manager nix nix-stock vanixiets-activate clan-update-ask fleet-deploy-request home-bootstrap; do
  printf '#!%s\necho "%s $*" >>"%s"\n' "$(command -v bash)" "$name" "$work/ran" >"$work/stubs/$name"
  chmod +x "$work/stubs/$name"
done
cat >"$work/stubs/sudo" <<EOF
#!$(command -v bash)
while [[ "\${1:-}" == -* ]]; do [[ "\$1" == -u ]] && shift; shift; done
exec "\$@"
EOF
chmod +x "$work/stubs/sudo"
ln -s clan "$work/stubs/renamed-tool"
export PATH="$work/stubs:$PATH"

# mutate IN OUT --replace-fail FROM TO...: IN with each FROM replaced, which
# must occur in it.
mutate() {
  local content
  content="$(<"$1")"
  local out="$2"
  shift 2
  while [[ $# -gt 0 ]]; do
    [[ "$1" == --replace-fail && "$content" == *"$2"* ]] || {
      echo "mutation target missing: $2" >&2
      exit 1
    }
    content="${content//"$2"/"$3"}"
    shift 3
  done
  printf '%s\n' "$content" >"$out"
}

# variant NAME [mutate arguments]: the script as the package installs it,
# root_identity_file set ahead of it, optionally mutated.
variant() {
  local name="$1" dir="$work/variants/$1"
  shift
  mkdir -p "$dir"
  {
    printf '#!%s\nset -euo pipefail\nroot_identity_file=%q\n' "$(command -v bash)" "$work/root.txt"
    cat "$SOURCE"
  } >"$dir/src"
  if [[ $# -gt 0 ]]; then
    mutate "$dir/src" "$dir/with-sops-identity" "$@"
  else
    mv "$dir/src" "$dir/with-sops-identity"
  fi
  chmod +x "$dir/with-sops-identity"
  ln -s with-sops-identity "$dir/with-root-key"
  ln -s with-sops-identity "$dir/with-operator-key"
  printf '%s\n' "$dir"
}

# run COMMAND...: runs it with stdin closed, capturing $status, $out and $err.
run() {
  status=0
  rm -f "$work/ran"
  "$@" </dev/null >"$work/out" 2>"$work/err" || status=$?
  out="$(tr -d '\0' <"$work/out")"
  err="$(tr -d '\0' <"$work/err")"
}

# The environment as one KEY=VALUE line per variable, a value's newlines made
# \001, without what bash itself sets in a child.
envlines='env -0 | tr "\n\0" "\001\n" | grep -av -e "^_=" -e "^SHLVL=" | LC_ALL=C sort'

changed_keys() {
  LC_ALL=C comm -3 <(bash -c "$envlines") <(printf '%s\n' "$1") | sed -e 's/^\t//' -e 's/=.*//' | LC_ALL=C sort -u | tr '\n' ' '
}

# Each check_* takes a variant directory, prints its findings, and returns 1
# at its first failure.

check_env() {
  local d="$1" keys
  run "$d/with-root-key" bash -c "$envlines"
  [[ $status == 0 ]] || { echo "with-root-key env: exit $status: $err"; return 1; }
  keys="$(changed_keys "$out")"
  [[ "$keys" == "PATH SOPS_AGE_KEY_FILE " ]] || { echo "with-root-key changed: $keys"; return 1; }
  grep -qxF "SOPS_AGE_KEY_FILE=$work/root.txt" <<<"$out" || { echo "with-root-key: SOPS_AGE_KEY_FILE is not the root file"; return 1; }
  grep -qx "PATH=$TMPDIR/with-sops-identity\.[^/:]*/guards:$PATH" <<<"$out" || { echo "with-root-key: PATH is not the guards before the caller's PATH"; return 1; }

  run "$d/with-root-key" --alone bash -c "$envlines"'; echo "home-entries=$(ls -A "$HOME" | wc -l)"'
  [[ $status == 0 ]] || { echo "--alone env: exit $status: $err"; return 1; }
  keys="$(changed_keys "$(grep -v '^home-entries=' <<<"$out")")"
  [[ "$keys" == "HOME PATH SOPS_AGE_KEY SOPS_AGE_KEY_FILE XDG_CONFIG_HOME " ]] || { echo "--alone changed: $keys"; return 1; }
  grep -qx 'home-entries= *0' <<<"$out" || { echo "--alone: HOME is not empty"; return 1; }
  grep -q '^SOPS_AGE_KEY=' <<<"$out" && { echo "--alone: SOPS_AGE_KEY is still set"; return 1; }
  [[ "$(grep '^HOME=' <<<"$out" | cut -d= -f2)" == "$(grep '^XDG_CONFIG_HOME=' <<<"$out" | cut -d= -f2)" ]] || { echo "--alone: XDG_CONFIG_HOME is not HOME"; return 1; }

  run "$d/with-operator-key" bash -c "$envlines"'; stat -c "mode=%a" "$SOPS_AGE_KEY_FILE"; echo "recipient=$(age-keygen -y "$SOPS_AGE_KEY_FILE")"; echo "home-entries=$(ls -A "$HOME" | wc -l)"'
  [[ $status == 0 ]] || { echo "with-operator-key env: exit $status: $err"; return 1; }
  keys="$(changed_keys "$(grep -v -e '^mode=' -e '^recipient=' -e '^home-entries=' <<<"$out")")"
  grep -qx 'home-entries= *0' <<<"$out" || { echo "with-operator-key: HOME is not empty"; return 1; }
  [[ "$keys" == "HOME PATH SOPS_AGE_KEY SOPS_AGE_KEY_FILE XDG_CONFIG_HOME " ]] || { echo "with-operator-key changed: $keys"; return 1; }
  grep -qx 'mode=600' <<<"$out" || { echo "with-operator-key: the identity file is not mode 600"; return 1; }
  grep -qxF "recipient=$(ssh-to-age <"$outer/.ssh/id_ed25519.pub")" <<<"$out" || { echo "with-operator-key: the identity is not the login key's"; return 1; }
  echo "each command sets only what it documents"
}

# decrypts WHO FILE: succeeds when WHO (a command prefix) decrypts FILE.
decrypts() {
  local file="${*: -1}"
  run "${@:1:$#-1}" sops decrypt "$work/$file.yaml"
  [[ $status == 0 ]] && grep -qx "v: $file" <<<"$out"
}

check_reach() {
  local d="$1" f
  for f in keyfile envkey sshkey; do
    decrypts env "$f" || { echo "outside: the $f decoy does not decrypt, so its absence inside proves nothing"; return 1; }
    decrypts "$d/with-root-key" --alone "$f" && { echo "with-root-key --alone: the $f decoy decrypts"; return 1; }
  done
  decrypts env root && { echo "outside: the root file decrypts without the root identity"; return 1; }
  decrypts "$d/with-root-key" --alone root || { echo "with-root-key --alone: the root file does not decrypt: $err"; return 1; }
  decrypts "$d/with-root-key" root || { echo "with-root-key: the root file does not decrypt: $err"; return 1; }
  for f in keyfile envkey sshkey root; do
    decrypts "$d/with-operator-key" "$f" && { echo "with-operator-key: the $f file decrypts"; return 1; }
  done
  decrypts "$d/with-operator-key" login || { echo "with-operator-key: the login key's file does not decrypt: $err"; return 1; }
  echo "isolated modes reach only their own identity"
}

leftovers() { [[ -z "$(ls -A "$TMPDIR")" ]]; }

check_cleanup() {
  local d="$1" seen
  run "$d/with-operator-key" bash -c 'printf "%s\n" "$SOPS_AGE_KEY_FILE" "$HOME"; test -s "$SOPS_AGE_KEY_FILE"'
  [[ $status == 0 ]] || { echo "with-operator-key: no identity file during the run"; return 1; }
  seen="$out"
  while IFS= read -r f; do
    [[ ! -e "$f" ]] || { echo "with-operator-key: $f remains after exit"; return 1; }
  done <<<"$seen"
  leftovers || { echo "a temporary directory remains after a successful run"; return 1; }
  run "$d/with-operator-key" bash -c 'exit 3'
  [[ $status == 3 ]] || { echo "a failing command's status became $status"; return 1; }
  leftovers || { echo "a temporary directory remains after a failing command"; return 1; }
  run "$d/with-root-key" --alone bash -c 'kill -TERM $PPID; sleep 1'
  [[ $status == 143 ]] || { echo "TERM to the wrapper gave status $status"; return 1; }
  leftovers || { echo "a temporary directory remains after TERM"; return 1; }
  echo "the temporary directory and key file are removed on every exit"
}

refused_forms=(
  "clan machines update magnetite"
  "clan m u magnetite"
  "clan machines install galena --target-host x"
  "clan vars upload stibnite"
  "clan va upload stibnite"
  "renamed-tool machines update magnetite"
  "$work/stubs/clan machines update magnetite"
  "nh darwin switch . -H stibnite"
  "nh -v os boot ."
  "nh home switch ."
  "darwin-rebuild switch --flake ."
  "nixos-rebuild switch --flake ."
  "home-manager switch"
  "vanixiets-activate auto"
  "clan-update-ask magnetite"
  "fleet-deploy-request magnetite"
  "home-bootstrap"
  "nix run .#darwin -- stibnite ."
  "nix --accept-flake-config run .#vanixiets-activate -- auto"
  "nix --option sandbox true run .#apps.aarch64-darwin.home"
  "nix run git+file:///r?rev=abc#clan-update-ask -- magnetite"
  "nix run"
  "nix run ."
  "nix run .#clan-cli -- machines update magnetite"
  "nix-stock run .#os -- magnetite ."
  "nix shell nixpkgs#hello -c clan vars upload stibnite"
  "sudo -u root darwin-rebuild switch"
  "env FOO=1 clan machines update magnetite"
  "bash -c clan~machines~update~magnetite"
  "bash -c nix~--accept-flake-config~run~.#vanixiets-activate~--~auto"
  "bash -c sudo~darwin-rebuild~switch"
)
allowed_forms=(
  "clan machines list"
  "clan vars generate stibnite"
  "clan secrets users list"
  "nh darwin build ."
  "darwin-rebuild build --flake ."
  "nix run nixpkgs#hello"
  "nix build .#darwinConfigurations.stibnite.system"
  "nix shell nixpkgs#hello -c clan vars list stibnite"
  "sudo ls"
  "bash -c clan~secrets~users~list"
)

check_refusal() {
  local d="$1" w form args
  for w in "with-root-key" "with-root-key --alone" "with-operator-key"; do
    for form in "${refused_forms[@]}"; do
      read -ra args <<<"$form"
      args=("${args[@]//\~/ }")
      # shellcheck disable=SC2086
      run $d/$w "${args[@]}"
      [[ $status == 77 ]] || { echo "$w $form: exit $status, not 77: $err"; return 1; }
      grep -q 'deploys and uploads run only from a deployer' <<<"$err" || { echo "$w $form: no rule in: $err"; return 1; }
      [[ ! -e "$work/ran" ]] || { echo "$w $form: the deploy ran: $(cat "$work/ran")"; return 1; }
    done
    for form in "${allowed_forms[@]}"; do
      read -ra args <<<"$form"
      args=("${args[@]//\~/ }")
      # shellcheck disable=SC2086
      run $d/$w "${args[@]}"
      [[ $status == 0 ]] || { echo "$w $form: refused or failed, exit $status: $err"; return 1; }
    done
  done
  echo "every deploy form is refused with status 77 and the rule, and the other forms run"
}

check_identity() {
  local d="$1" secret
  secret="$(grep '^AGE-SECRET-KEY-1' "$work/root-secret.txt")"
  for body in "" "# only a comment" "$stub"$'\n'"$stub" "$stub"$'\n'"$secret" "$secret" "${stub,,}" "$stub " "$root_recipient"; do
    printf '%s\n' "$body" >"$work/root.txt"
    run "$d/with-root-key" touch "$work/ran"
    [[ $status == 78 ]] || { echo "a malformed root file was accepted (exit $status)"; return 1; }
    [[ ! -e "$work/ran" ]] || { echo "the command ran with a malformed root file"; return 1; }
    grep -qF "$secret" <<<"$err" && { echo "the error printed the secret key line"; return 1; }
    grep -q 'root identity file' <<<"$err" || { echo "unclear message: $err"; return 1; }
  done
  rm "$work/root.txt"
  run "$d/with-root-key" true
  [[ $status == 78 ]] && grep -q 'missing' <<<"$err" || { echo "a missing root file: exit $status: $err"; return 1; }
  printf '# Recipient: %s\n%s\n' "$root_recipient" "$stub" >"$work/root.txt"
  run "$d/with-root-key" true
  [[ $status == 0 ]] || { echo "the well-formed root file was rejected: $err"; return 1; }
  # home.file places the root file as a symlink to a read-only store file.
  cp "$work/root.txt" "$work/root-store.txt"
  chmod 444 "$work/root-store.txt"
  ln -sf "$work/root-store.txt" "$work/root.txt"
  local linked=0
  decrypts "$d/with-root-key" --alone root || linked=$?
  rm -f "$work/root.txt" "$work/root-store.txt"
  printf '# Recipient: %s\n%s\n' "$root_recipient" "$stub" >"$work/root.txt"
  [[ $linked == 0 ]] || { echo "a root file that is a symlink to a read-only file does not decrypt (exit $status): $err"; return 1; }

  mv "$outer/.ssh/id_ed25519" "$work/login.bak"
  run "$d/with-operator-key" true
  [[ $status == 78 ]] && grep -q 'no login key' <<<"$err" || { echo "an absent login key: exit $status: $err"; mv "$work/login.bak" "$outer/.ssh/id_ed25519"; return 1; }
  cp "$work/login.bak" "$outer/.ssh/id_ed25519"
  ssh-keygen -q -p -P '' -N 'a passphrase' -f "$outer/.ssh/id_ed25519" >/dev/null 2>&1
  run timeout 20 "$d/with-operator-key" true
  mv "$work/login.bak" "$outer/.ssh/id_ed25519"
  [[ $status == 78 ]] && grep -q 'passphrase-protected' <<<"$err" || { echo "a passphrase-protected login key: exit $status: $err"; return 1; }
  grep -q 'PRIVATE KEY' <<<"$err$out" && { echo "key material was printed"; return 1; }
  echo "malformed or absent identities are refused with status 78"
}

cases() {
  local d="$1"
  check_env "$d" || return 1
  check_reach "$d" || return 1
  check_cleanup "$d" || return 1
  check_refusal "$d" || return 1
  check_identity "$d" || return 1
}

# expect_mutant_fails NAME CHECK [mutate arguments]
expect_mutant_fails() {
  local name="$1" check="$2" d findings
  shift 2
  d="$(variant "$name" "$@")"
  if findings="$("$check" "$d")"; then
    fail "mutant $name passed $check"
  else
    ok "mutant $name fails $check: ${findings##*$'\n'}"
  fi
  rm -rf "${TMPDIR:?}"/*
}

real="$(variant real)"
if cases "$real"; then ok "the script passes every case"; else fail "the script"; fi

expect_mutant_fails extra-variable check_env \
  --replace-fail 'set_env+=(SOPS_AGE_KEY_FILE="$identity")' 'set_env+=(SOPS_AGE_KEY_FILE="$identity" EXTRA=1)'
expect_mutant_fails no-home check_reach \
  --replace-fail 'set_env+=(HOME="$tmp/home" XDG_CONFIG_HOME="$tmp/home")' 'set_env+=(XDG_CONFIG_HOME="$tmp/home")'
expect_mutant_fails no-config-home check_reach \
  --replace-fail 'set_env+=(HOME="$tmp/home" XDG_CONFIG_HOME="$tmp/home")' 'set_env+=(HOME="$tmp/home")'
expect_mutant_fails keeps-sops-age-key check_reach \
  --replace-fail 'unset_env=(-u SOPS_AGE_KEY ' 'unset_env=('
expect_mutant_fails no-trap check_cleanup \
  --replace-fail "trap 'rm -rf \"\$tmp\"' EXIT" ':'
expect_mutant_fails no-guards check_refusal \
  --replace-fail 'set_env=(PATH="$guard_dir:$caller_path")' 'set_env=(PATH="$caller_path")'
expect_mutant_fails no-top-level-check check_refusal \
  --replace-fail 'if deploy_form "$@"; then' 'if false; then'
expect_mutant_fails any-line-accepted check_identity \
  --replace-fail '[[ "$line" =~ ^AGE-PLUGIN-YUBIKEY-1[023456789ACDEFGHJKLMNPQRSTUVWXYZ]+$ ]] ||' 'true ||'
expect_mutant_fails symlink-refused check_identity \
  --replace-fail '[[ -f "$file" && -r "$file" ]]' '[[ -f "$file" && ! -L "$file" && -r "$file" ]]'

# The built wrappers: the package's preamble, the default build's empty
# identity path, and the guards finding the caller's programs behind the
# wrapper's own runtime inputs.
run "$BUILT/bin/with-root-key" true
[[ $status == 78 ]] && grep -q 'names no root identity file' <<<"$err" || fail "built default with-root-key: exit $status: $err"
run "$BUILT_MISSING/bin/with-root-key" --alone true
[[ $status == 78 ]] && grep -q 'missing' <<<"$err" || fail "built with-root-key with a missing file: exit $status: $err"
decrypts "$BUILT/bin/with-operator-key" login || fail "built with-operator-key: the login key's file does not decrypt: $err"
decrypts "$BUILT/bin/with-operator-key" keyfile && fail "built with-operator-key: the default key file decrypts"
run "$BUILT/bin/with-operator-key" bash -c 'clan machines update magnetite'
[[ $status == 77 && ! -e "$work/ran" ]] || fail "built with-operator-key: a nested deploy was not refused (exit $status)"
run "$BUILT/bin/with-operator-key" bash -c 'clan machines list'
[[ $status == 0 && -e "$work/ran" ]] || fail "built with-operator-key: the guard did not run the caller's clan (exit $status): $err"
run "$BUILT/bin/with-operator-key" bash -c 'printf "%s\n" "$PATH"'
grep -qx "$TMPDIR/with-sops-identity\.[^/:]*/guards:$PATH" <<<"$out" || fail "built with-operator-key: PATH is not the guards before the caller's PATH: $out"
leftovers || fail "a built wrapper left a temporary directory"
[[ $failures -gt 0 ]] || ok "the built wrappers"

rm -rf "$work"
[[ $failures -eq 0 ]] || {
  echo "$failures failures"
  exit 1
}
