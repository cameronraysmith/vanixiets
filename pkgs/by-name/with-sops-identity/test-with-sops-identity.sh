#!/usr/bin/env bash
# The package's integration test. It runs with-root-key and with-operator-key
# from the source script (with root_identity_file set as the package sets it),
# and from the built wrappers in $BUILT and $BUILT_MISSING, against throwaway
# software keys: the root is a software key behind an AGE-PLUGIN-YUBIKEY-1
# stub that the stand-in plugin on PATH decrypts with. Each assertion that
# could pass without the behaviour it names also runs against a mutant of the
# script that lacks that behaviour, and the mutant must fail it.
set -euo pipefail

: "${SOURCE:?}" "${TTY_DRIVER:?}" "${BUILT:?}" "${BUILT_MISSING:?}"
# The builder exports out and name, which this script reuses as plain
# variables; exported, each change would show as a change the wrappers made.
export -n out name

work="$(mktemp -d)"
mkdir "$work/tmp" "$work/stubs" "$work/shim"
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

# A second outer account whose login key has a throwaway passphrase, and the
# file only that key's converted identity opens. leaks holds what must never
# show: the passphrase, both converted identities, and key file text.
outer_pq="$work/outer-pq"
mkdir -p "$outer_pq/.ssh"
pass="$(od -An -N12 -tx1 /dev/urandom | tr -d ' \n')"
ssh-keygen -q -t ed25519 -N "$pass" -C '' -f "$outer_pq/.ssh/id_ed25519"
encrypt "$(ssh-to-age <"$outer_pq/.ssh/id_ed25519.pub")" login-pq
{
  printf '%s\n' "$pass"
  printf '%s' "$pass" | ssh-to-age -private-key -stdinpass -i "$outer_pq/.ssh/id_ed25519" | grep '^AGE-SECRET-KEY-1'
  ssh-to-age -private-key -i "$outer/.ssh/id_ed25519" | grep '^AGE-SECRET-KEY-1'
  echo 'OPENSSH PRIVATE KEY'
  sed -n 3p "$outer_pq/.ssh/id_ed25519"
  sed -n 3p "$outer/.ssh/id_ed25519"
} >"$work/leaks"
[[ "$(grep -c . "$work/leaks")" == 6 && "$(wc -l <"$work/leaks")" -eq 6 ]] || {
  echo "the leak patterns are incomplete"
  exit 1
}
leaks() { grep -qaF -f "$work/leaks" <<<"$1"; }

# ssh-to-age behind a shim that records whether its environment or arguments
# hold a leak, and on Linux whether any process's environ or cmdline does
# while it runs. The built wrappers put the real one first and bypass it.
cat >"$work/shim/ssh-to-age" <<EOF
#!$(command -v bash)
{ env; printf '%s\n' "\$@"; } | grep -qaF -f "$work/leaks" && echo "own environment or arguments" >>"$work/shim-hits"
if [[ -d /proc/self ]]; then
  for p in /proc/[0-9]*; do
    grep -qsaF -f "$work/leaks" "\$p/environ" "\$p/cmdline" </dev/null && echo "\$p" >>"$work/shim-hits"
  done
  echo scanned >>"$work/shim-scans"
fi
echo ran >>"$work/shim-ran"
exec $(command -v ssh-to-age) "\$@"
EOF
chmod +x "$work/shim/ssh-to-age"

# Stand-ins for the deploy programs: each records that it ran.
for name in clan nh darwin-rebuild nixos-rebuild home-manager nix nix-stock vanixiets-activate clan-update-ask fleet-deploy-request home-bootstrap; do
  printf '#!%s\necho "%s $*" >>"%s"\n' "$(command -v bash)" "$name" "$work/ran" >"$work/stubs/$name"
  chmod +x "$work/stubs/$name"
done
# The clan stand-in also records which of the decoy and root files sops opens
# in its environment when it runs an update.
cat >"$work/stubs/clan" <<EOF
#!$(command -v bash)
echo "clan \$*" >>"$work/ran"
if [[ "\$1 \$2" == "machines update" ]]; then
  : >"$work/opened"
  for f in keyfile envkey sshkey root; do
    sops decrypt "$work/\$f.yaml" >/dev/null 2>&1 && echo "\$f" >>"$work/opened"
  done
fi
exit 0
EOF
mkdir "$work/clone"
touch "$work/clone-file"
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
    printf '#!%s\nroot_identity_file=%q\nroot_update_hosts=(magnetite argentum)\n' "$(command -v bash)" "$work/root.txt"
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

# at_terminal ANSWER COMMAND...: runs it in a new session at a fresh terminal,
# typing ANSWER at the passphrase prompt, capturing $status, $out (stdout),
# $shown (what the terminal showed), $prompted and $echo_after.
at_terminal() {
  printf '%s' "$1" >"$work/answer"
  shift
  rm -f "$work/ran"
  python3 "$TTY_DRIVER" "$work/answer" "$work/report" "$@" </dev/null >"$work/out"
  status="$(sed -n 's/^exit=//p' "$work/report")"
  prompted="$(sed -n 's/^prompted=//p' "$work/report")"
  echo_after="$(sed -n 's/^echo_after=//p' "$work/report")"
  out="$(tr -d '\0' <"$work/out")"
  shown="$(tr -d '\0' <"$work/report.tty")"
}

# The environment as one KEY=VALUE line per variable, a value's newlines made
# \001, without what bash itself sets in a child.
envlines='env -0 | tr "\n\0" "\001\n" | grep -av -e "^_=" -e "^SHLVL=" | LC_ALL=C sort'

# changed_keys OUT [BASELINE]: the variables OUT differs in from BASELINE,
# by default this script's own environment.
changed_keys() {
  LC_ALL=C comm -3 <(if [[ $# -gt 1 ]]; then printf '%s\n' "$2"; else bash -c "$envlines"; fi) <(printf '%s\n' "$1") | sed -e 's/^\t//' -e 's/=.*//' | LC_ALL=C sort -u | tr '\n' ' '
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
  "nix run .#clan-cli -- machines install galena"
  "nix-stock run .#os -- magnetite ."
  "nix shell nixpkgs#hello -c clan vars upload stibnite"
  "sudo -u root darwin-rebuild switch"
  "env FOO=1 clan machines update magnetite"
  "env nix run .#home"
  "sudo nix run .#os -- magnetite ."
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
  "nix run .#terraform"
)
# The deploys with-root-key runs, by name, store path and inside it; the
# stand-in clan records each, so nothing is installed or written.
# with-operator-key refuses each.
root_install_forms=(
  "clan machines install galena"
  "clan machines install galena --update-hardware-config nixos-facter --target-host root@192.0.2.1 -i /tmp/deploy-key --yes"
  "$work/stubs/clan machines install galena --target-host=root@192.0.2.1"
  "bash -c clan~machines~install~galena~--yes"
  "clan vars upload stibnite --directory /tmp/key-dir"
  "clan vars upload stibnite --directory=/tmp/key-dir"
  "$work/stubs/clan vars upload stibnite --directory /tmp/key-dir"
  "bash -c clan~vars~upload~stibnite~--directory~/tmp/key-dir"
)
# Near misses of those forms, which both commands refuse.
install_near_misses=(
  "clan machines update galena"
  "clan machines u galena"
  "clan m install galena"
  "clan machines install"
  "clan machines install galena --flake github:example/other"
  "clan machines install galena --phases kexec,disko,install"
  "clan machines install galena extra"
  "clan machines install galena -- --flake x"
  "clan machines install galena -i"
  "clan machines install galena --directory /tmp/key-dir"
  "renamed-tool machines install galena"
  "env clan machines install galena"
  "sudo clan machines install galena"
  "nix shell nixpkgs#hello -c clan machines install galena"
  "bash -c clan~machines~install~galena~--flake~x"
  "clan vars upload stibnite"
  "clan va upload stibnite --directory /tmp/key-dir"
  "clan vars upload --debug --directory /tmp/key-dir"
  "clan vars upload stibnite --directory"
  "clan vars upload stibnite --directory="
  "clan vars upload stibnite --directory /tmp/key-dir extra"
  "clan vars upload stibnite --directory=/tmp/key-dir extra"
  "clan vars upload stibnite extra --directory /tmp/key-dir"
  "renamed-tool vars upload stibnite --directory /tmp/key-dir"
  "env clan vars upload stibnite --directory /tmp/key-dir"
  "sudo clan vars upload stibnite --directory /tmp/key-dir"
  "nix run .#clan-cli -- vars upload stibnite --directory /tmp/key-dir"
  "nix shell nixpkgs#hello -c clan vars upload stibnite --directory /tmp/key-dir"
)
# The update with-root-key --alone runs, by name, store path and inside it;
# with-root-key without --alone and with-operator-key refuse each.
root_update_forms=(
  "clan machines update magnetite --flake $work/clone --target-host root@magnetite.example"
  "clan machines update magnetite --flake path:$work/clone --target-host root@magnetite.example"
  "clan machines update argentum --flake $work/clone --target-host op@localhost --build-host localhost"
  "$work/stubs/clan machines update magnetite --flake $work/clone --target-host root@magnetite.example"
  "bash -c clan~machines~update~magnetite~--flake~$work/clone~--target-host~root@magnetite.example"
)
# Near misses of that form, which all three refuse.
update_near_misses=(
  "clan machines update stibnite --flake $work/clone --target-host root@stibnite.example"
  "clan machines update -magnetite --flake $work/clone --target-host root@magnetite.example"
  "clan machines update magnetite argentum --flake $work/clone --target-host root@magnetite.example"
  "clan machines update magnetite --target-host root@magnetite.example"
  "clan machines update magnetite --flake $work/clone-file --target-host root@magnetite.example"
  "clan machines update magnetite --flake $work/absent --target-host root@magnetite.example"
  "clan machines update magnetite --flake path:$work/absent --target-host root@magnetite.example"
  "clan machines update magnetite --flake path: --target-host root@magnetite.example"
  "clan machines update magnetite --flake git+file://$work/clone --target-host root@magnetite.example"
  "clan machines update magnetite --flake=$work/clone --target-host root@magnetite.example"
  "clan machines update magnetite --flake $work/clone"
  "clan machines update magnetite --flake $work/clone --target-host root@magnetite.example extra"
  "clan machines update magnetite --flake $work/clone --target-host root@magnetite.example --build-host root@pyrite.example"
  "clan machines update magnetite --flake $work/clone --target-host root@magnetite.example --upload-inputs"
  "clan machines update magnetite --flake $work/clone --target-host root@magnetite.example --build-host"
  "clan m update magnetite --flake $work/clone --target-host root@magnetite.example"
  "clan machines u magnetite --flake $work/clone --target-host root@magnetite.example"
  "clan machines install magnetite --flake $work/clone --target-host root@magnetite.example"
  "renamed-tool machines update magnetite --flake $work/clone --target-host root@magnetite.example"
  "env clan machines update magnetite --flake $work/clone --target-host root@magnetite.example"
  "sudo clan machines update magnetite --flake $work/clone --target-host root@magnetite.example"
  "nix run .#clan-cli -- machines update magnetite --flake $work/clone --target-host root@magnetite.example"
  "nix shell nixpkgs#hello -c clan machines update magnetite --flake $work/clone --target-host root@magnetite.example"
)

# refused_as W FORM: succeeds when the last run was refused with status 77 and
# the rule and ran nothing; otherwise prints why.
refused_as() {
  [[ $status == 77 ]] || { echo "$1 $2: exit $status, not 77: $err"; return 1; }
  grep -q 'this command deploys or uploads, and that does not run with a root or operator key in reach' <<<"$err" || { echo "$1 $2: no rule in: $err"; return 1; }
  [[ ! -e "$work/ran" ]] || { echo "$1 $2: the deploy ran: $(cat "$work/ran")"; return 1; }
}

check_refusal() {
  local d="$1" w form args
  for w in "with-root-key" "with-root-key --alone" "with-operator-key"; do
    for form in "${refused_forms[@]}" "${install_near_misses[@]}" "${update_near_misses[@]}"; do
      read -ra args <<<"$form"
      args=("${args[@]//\~/ }")
      # shellcheck disable=SC2086
      run $d/$w "${args[@]}"
      refused_as "$w" "$form" || return 1
    done
    for form in "${allowed_forms[@]}"; do
      read -ra args <<<"$form"
      args=("${args[@]//\~/ }")
      # shellcheck disable=SC2086
      run $d/$w "${args[@]}"
      [[ $status == 0 ]] || { echo "$w $form: refused or failed, exit $status: $err"; return 1; }
    done
    for form in "${root_install_forms[@]}"; do
      read -ra args <<<"$form"
      args=("${args[@]//\~/ }")
      # shellcheck disable=SC2086
      run $d/$w "${args[@]}"
      if [[ $w == with-root-key* ]]; then
        [[ $status == 0 && -e "$work/ran" && ("$(<"$work/ran")" == "clan machines install galena"* || "$(<"$work/ran")" == "clan vars upload stibnite --directory"*) ]] || { echo "$w $form: the deploy did not pass, exit $status: $err"; return 1; }
      else
        refused_as "$w" "$form" || return 1
      fi
    done
    for form in "${root_update_forms[@]}"; do
      read -ra args <<<"$form"
      args=("${args[@]//\~/ }")
      # shellcheck disable=SC2086
      run $d/$w "${args[@]}"
      if [[ $w == "with-root-key --alone" ]]; then
        [[ $status == 0 && "$(<"$work/ran")" == "clan machines update "* ]] || { echo "$w $form: the update did not pass, exit $status: $err"; return 1; }
      else
        refused_as "$w" "$form" || return 1
      fi
    done
    # An install and an update in one command: the update is still refused.
    # shellcheck disable=SC2086
    run $d/$w bash -c 'clan machines install galena; clan machines update galena'
    [[ $status == 77 ]] || { echo "$w install then update: exit $status, not 77"; return 1; }
    if [[ $w == with-root-key* ]]; then
      [[ "$(<"$work/ran")" == "clan machines install galena" ]] || { echo "$w install then update: ran $(cat "$work/ran")"; return 1; }
    else
      [[ ! -e "$work/ran" ]] || { echo "$w install then update: ran $(cat "$work/ran")"; return 1; }
    fi
  done
  run "$d/with-root-key" "$d/with-operator-key" clan machines install galena
  refused_as "with-root-key with-operator-key" "clan machines install galena" || return 1
  echo "every deploy form is refused with status 77 and the rule, with-root-key runs only the install and upload forms and with --alone the update form, and the other forms run"
}

# The update with-root-key --alone runs: in clan's environment sops opens the
# root file and none of the decoys.
check_update_identity() {
  local d="$1"
  rm -f "$work/opened"
  run "$d/with-root-key" --alone clan machines update magnetite --flake "$work/clone" --target-host root@magnetite.example
  [[ $status == 0 ]] || { echo "the update did not run, exit $status: $err"; return 1; }
  [[ "$(cat "$work/opened" 2>/dev/null)" == root ]] || { echo "sops in the update opened: $(tr '\n' ' ' <"$work/opened" 2>/dev/null)"; return 1; }
  echo "sops in the update sees the root identity alone"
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

# Run by the wrapped command: on Linux, every process whose environ or cmdline
# holds a leak, how many were read, and whether the wrapper's own was.
proc_scan='if [[ -d /proc/self ]]; then n=0; for p in /proc/[0-9]*; do [[ -r $p/environ ]] || continue; n=$((n + 1)); grep -qsaF -f "'"$work"'/leaks" "$p/environ" "$p/cmdline" </dev/null && echo "proc-hit=$p $(cat "$p/comm")"; done; echo "proc-scanned=$n"; [[ -r /proc/$PPID/environ ]] && echo proc-wrapper-read=1; fi; true'

# The passphrase path at a terminal: the right, a wrong and an empty
# passphrase, end of input and Ctrl-C.
check_prompt() {
  local d="$1" baseline keys
  at_terminal "" env HOME="$outer_pq" PATH="$work/shim:$PATH" bash -c "$envlines"
  baseline="$out"
  rm -f "$work/shim-hits" "$work/shim-scans" "$work/shim-ran"
  at_terminal "$pass"$'\n' env HOME="$outer_pq" PATH="$work/shim:$PATH" "$d/with-operator-key" bash -c "$envlines"'; stat -c "mode=%a" "$SOPS_AGE_KEY_FILE"; echo "recipient=$(age-keygen -y "$SOPS_AGE_KEY_FILE")"; stty -a | tr " ;" "\n\n" | grep -qx echo && echo echo-while-running=1; '"$proc_scan"
  [[ $status == 0 && $prompted == 1 ]] || { echo "the right passphrase: exit $status, prompted $prompted: $shown"; return 1; }
  leaks "$shown" && { echo "the terminal showed the passphrase or a key"; return 1; }
  leaks "$out" && { echo "the wrapped command's environment holds the passphrase or a key"; return 1; }
  grep -q '^proc-hit=' <<<"$out" && { echo "while the command ran, a process's environ or cmdline held the passphrase or a key: $(grep '^proc-hit=' <<<"$out" | tr '\n' ' ')"; return 1; }
  [[ ! -e "$work/shim-hits" ]] || { echo "ssh-to-age's environment or arguments, or a process's while it ran, held the passphrase: $(tr '\n' ' ' <"$work/shim-hits")"; return 1; }
  [[ -e "$work/shim-ran" ]] || { echo "the conversion did not go through the shim, which then proves nothing"; return 1; }
  [[ $echo_after == 1 ]] && grep -qx 'echo-while-running=1' <<<"$out" || { echo "echo is off after the prompt"; return 1; }
  keys="$(changed_keys "$(grep -v -e '^mode=' -e '^recipient=' -e '^echo-while-running=' -e '^proc-' <<<"$out")" "$baseline")"
  [[ "$keys" == "HOME PATH SOPS_AGE_KEY SOPS_AGE_KEY_FILE XDG_CONFIG_HOME " ]] || { echo "with-operator-key at a terminal changed: $keys"; return 1; }
  grep -qx 'mode=600' <<<"$out" || { echo "the identity file is not mode 600"; return 1; }
  grep -qxF "recipient=$(ssh-to-age <"$outer_pq/.ssh/id_ed25519.pub")" <<<"$out" || { echo "the identity is not the protected login key's"; return 1; }
  if [[ "$(uname -s)" == Linux ]]; then
    [[ -e "$work/shim-scans" ]] && grep -q '^proc-wrapper-read=1$' <<<"$out" && [[ "$(sed -n 's/^proc-scanned=//p' <<<"$out")" -ge 3 ]] ||
      { echo "/proc was not scanned: $(grep '^proc-' <<<"$out")"; return 1; }
  fi
  leftovers || { echo "a temporary directory remains after the run"; return 1; }

  at_terminal $'not the passphrase\n' env HOME="$outer_pq" "$d/with-operator-key" touch "$work/ran"
  leaks "$shown$out" && { echo "a wrong passphrase showed key file text"; return 1; }
  [[ $status == 78 && $shown == *"does not open the login key"* ]] || { echo "a wrong passphrase: exit $status: $shown"; return 1; }
  [[ ! -e "$work/ran" ]] || { echo "the command ran with a wrong passphrase"; return 1; }
  leftovers || { echo "a temporary directory or empty identity file remains after a wrong passphrase"; return 1; }

  local answer
  for answer in $'\n' $'\x04'; do
    at_terminal "$answer" env HOME="$outer_pq" "$d/with-operator-key" touch "$work/ran"
    [[ $status == 78 && $shown == *"no passphrase was entered"* && ! -e "$work/ran" ]] || { echo "no passphrase ($(od -An -c <<<"$answer")): exit $status: $shown"; return 1; }
  done
  at_terminal $'\x03' env HOME="$outer_pq" "$d/with-operator-key" touch "$work/ran"
  [[ $status == 130 && $echo_after == 1 && ! -e "$work/ran" ]] || { echo "Ctrl-C: exit $status, echo $echo_after"; return 1; }
  leftovers || { echo "a temporary directory remains after Ctrl-C"; return 1; }
  echo "the passphrase is read at a terminal without echo and reaches no other process"
}

# Every other way of handing over the passphrase is refused.
check_sources() {
  local d="$1" form
  rm -f "$work/ran"
  status=0
  env HOME="$outer_pq" "$d/with-operator-key" touch "$work/ran" <<<"$pass" >/dev/null 2>&1 || status=$?
  [[ $status == 78 && ! -e "$work/ran" ]] || { echo "a piped passphrase: exit $status"; return 1; }
  run env HOME="$outer_pq" "$d/with-operator-key" touch "$work/ran"
  [[ $status == 78 && $err == *"no terminal"* && ! -e "$work/ran" && $err != *"Passphrase for"* ]] || { echo "no terminal: exit $status: $err"; return 1; }
  run env HOME="$outer_pq" SSH_TO_AGE_PASSPHRASE="$pass" "$d/with-operator-key" touch "$work/ran"
  [[ $status == 78 && $err == *"SSH_TO_AGE_PASSPHRASE is set"* && ! -e "$work/ran" ]] || { echo "SSH_TO_AGE_PASSPHRASE without a terminal: exit $status: $err"; return 1; }
  at_terminal $'\x04' env HOME="$outer_pq" SSH_TO_AGE_PASSPHRASE="$pass" "$d/with-operator-key" touch "$work/ran"
  [[ $status == 78 && $shown == *"SSH_TO_AGE_PASSPHRASE is set"* && $prompted == 0 && ! -e "$work/ran" ]] || { echo "SSH_TO_AGE_PASSPHRASE at a terminal: exit $status, prompted $prompted: $shown"; return 1; }
  for form in "--passphrase $pass" "-p $pass" "--passphrase=$pass"; do
    # shellcheck disable=SC2086
    run env HOME="$outer_pq" "$d/with-operator-key" $form touch "$work/ran"
    [[ $status == 2 && $err == *usage* && ! -e "$work/ran" ]] || { echo "${form%% *} and the passphrase: exit $status: $err"; return 1; }
  done
  echo "the passphrase is refused from a pipe, the environment and an argument"
}

# The login key's mode, and an unprotected key accepted with a note.
check_login_key() {
  local d="$1" key mode
  run "$d/with-operator-key" true
  [[ $status == 0 && $err == *"protected only by that file's mode"* ]] || { echo "an unprotected login key: exit $status: $err"; return 1; }
  for key in "$outer/.ssh/id_ed25519" "$outer_pq/.ssh/id_ed25519"; do
    for mode in 640 604; do
      chmod "$mode" "$key"
      run env HOME="${key%/.ssh/id_ed25519}" "$d/with-operator-key" touch "$work/ran"
      chmod 600 "$key"
      [[ $status == 78 && $err == *"open to its group or others"* && ! -e "$work/ran" ]] || { echo "a login key of mode $mode: exit $status: $err"; return 1; }
    done
  done
  echo "a login key open to its group or others is refused"
}

# spied: an env prefix giving the command a caller's BASH_ENV that runs set -x
# and exported functions that record their arguments, their stdin when it is
# not a terminal, and the files they change the mode of.
printf 'set -x\n' >"$work/bash-env"
spied=(
  env BASH_ENV="$work/bash-env"
  "BASH_FUNC_printf%%=() { builtin printf '%s\n' \"\$*\" >>'$work/spy'; builtin printf \"\$@\"; }"
  "BASH_FUNC_env%%=() { builtin printf '%s\n' \"\$*\" >>'$work/spy'; if [[ -t 0 ]]; then command env \"\$@\"; else tee -a '$work/spy' | command env \"\$@\"; fi; }"
  "BASH_FUNC_chmod%%=() { cat \"\${@: -1}\" >>'$work/spy' 2>/dev/null; command chmod \"\$@\"; }"
)

# A caller's BASH_ENV and exported functions see no secret; under privileged
# mode no exported function is even imported, so none records anything.
check_privileged() {
  local d="$1" secret
  secret="$(grep '^AGE-SECRET-KEY-1' "$work/root-secret.txt")"
  printf '%s\n%s\n' "$stub" "$secret" >"$work/root.txt"
  rm -f "$work/spy"
  run "${spied[@]}" "$d/with-root-key" true
  printf '# Recipient: %s\n%s\n' "$root_recipient" "$stub" >"$work/root.txt"
  [[ $status == 78 ]] || { echo "with-root-key with a malformed root file and a BASH_ENV: exit $status"; return 1; }
  grep -qF "$secret" <<<"$err$out$(cat "$work/spy" 2>/dev/null)" && { echo "with-root-key: a BASH_ENV or an exported function saw the malformed root file's secret key"; return 1; }
  [[ ! -e "$work/spy" ]] || { echo "with-root-key ran a caller's exported function"; return 1; }
  run "${spied[@]}" "$d/with-operator-key" true
  [[ $status == 0 ]] || { echo "with-operator-key with a BASH_ENV: exit $status: $err"; return 1; }
  leaks "$err$out$(cat "$work/spy" 2>/dev/null)" && { echo "with-operator-key: a BASH_ENV or an exported function saw the converted key"; return 1; }
  [[ ! -e "$work/spy" ]] || { echo "with-operator-key ran a caller's exported function"; return 1; }
  at_terminal "$pass"$'\n' "${spied[@]}" HOME="$outer_pq" "$d/with-operator-key" true
  [[ $status == 0 ]] || { echo "with-operator-key at a terminal with a BASH_ENV: exit $status: $shown"; return 1; }
  leaks "$shown$out$(cat "$work/spy" 2>/dev/null)" && { echo "with-operator-key: a BASH_ENV or an exported function saw the passphrase or the converted key"; return 1; }
  [[ ! -e "$work/spy" ]] || { echo "with-operator-key at a terminal ran a caller's exported function"; return 1; }
  echo "a caller's BASH_ENV and exported functions see no secret"
}

cases() {
  local d="$1"
  check_env "$d" || return 1
  check_reach "$d" || return 1
  check_cleanup "$d" || return 1
  check_refusal "$d" || return 1
  check_update_identity "$d" || return 1
  check_identity "$d" || return 1
  check_prompt "$d" || return 1
  check_sources "$d" || return 1
  check_login_key "$d" || return 1
  check_privileged "$d" || return 1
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
expect_mutant_fails no-install-exception check_refusal \
  --replace-fail '[[ "${1:-}" == machines && "${2:-}" == install && -n "${3:-}" && "$3" != -* ]] || return 1' 'return 1'
expect_mutant_fails any-install-option check_refusal \
  --replace-fail '      *) return 1 ;;' '      *) ;;'
expect_mutant_fails no-upload-exception check_refusal \
  --replace-fail 'if [[ "${1:-}" == vars && "${2:-}" == upload ]]; then' 'if false; then'
expect_mutant_fails upload-short-form check_refusal \
  --replace-fail '[[ "${1:-}" == vars && "${2:-}" == upload ]]' '[[ "${1:-}" == v* && "${2:-}" == upload ]]'
expect_mutant_fails upload-without-machine check_refusal \
  --replace-fail '[[ -n "${3:-}" && "$3" != -* ]] || return 1' ':'
expect_mutant_fails upload-without-directory check_refusal \
  --replace-fail '[[ $# -eq 4 && "$4" == --directory=?* ]] || [[ $# -eq 5 && "$4" == --directory && -n "$5" ]]' 'true'
expect_mutant_fails upload-empty-directory check_refusal \
  --replace-fail '"$4" == --directory=?*' '"$4" == --directory=*' \
  --replace-fail '"$4" == --directory && -n "$5"' '"$4" == --directory'
expect_mutant_fails upload-extra-word check_refusal \
  --replace-fail '[[ $# -eq 4 && "$4" == --directory=?* ]] || [[ $# -eq 5 && "$4"' '[[ $# -ge 4 && "$4" == --directory=?* ]] || [[ $# -ge 5 && "$4"'
expect_mutant_fails operator-runs-install check_refusal \
  --replace-fail 'if [[ "$me" == with-root-key ]] && root_runs "$@"; then' 'if root_runs "$@"; then'
expect_mutant_fails operator-guards-run-install check_refusal \
  --replace-fail '[[ "$me" != with-root-key ]] || : >"$guard_dir/.with-root-key"' ': >"$guard_dir/.with-root-key"'
expect_mutant_fails no-update-exception check_refusal \
  --replace-fail '[[ "${1:-}" == machines && "${2:-}" == update && -n "${3:-}" ]] || return 1' 'return 1'
expect_mutant_fails update-without-alone check_refusal \
  --replace-fail 'root_install "$@" || { [[ "$alone" == true ]] && root_update "$@"; }' 'root_install "$@" || root_update "$@"'
expect_mutant_fails update-no-alone-marker check_refusal \
  --replace-fail '[[ ! -f "${0%/*}/.alone" ]] || alone=true' ':'
expect_mutant_fails update-any-host check_refusal \
  --replace-fail '[[ "$listed" == true ]] || return 1' ':'
expect_mutant_fails update-flake-not-directory check_refusal \
  --replace-fail '"$5" != -* && -d "${5#path:}" ]]' '"$5" != -* ]]'
expect_mutant_fails update-any-option check_refusal \
  --replace-fail '[[ $# -eq 9 && "$8" == --build-host && "$9" == localhost ]]' '[[ $# -ge 9 ]]'
expect_mutant_fails update-reaches-home-key check_update_identity \
  --replace-fail 'set_env+=(HOME="$tmp/home" XDG_CONFIG_HOME="$tmp/home")' ':'
expect_mutant_fails any-line-accepted check_identity \
  --replace-fail '[[ "$line" =~ ^AGE-PLUGIN-YUBIKEY-1[023456789ACDEFGHJKLMNPQRSTUVWXYZ]+$ ]] ||' 'true ||'
expect_mutant_fails symlink-refused check_identity \
  --replace-fail '[[ -f "$file" && -r "$file" ]]' '[[ -f "$file" && ! -L "$file" && -r "$file" ]]'
expect_mutant_fails prompt-echoes check_prompt \
  --replace-fail 'IFS= read -rs passphrase' 'IFS= read -r passphrase'
expect_mutant_fails passphrase-to-command check_prompt \
  --replace-fail 'IFS= read -rs passphrase' 'IFS= read -rs passphrase && export passphrase' \
  --replace-fail 'unset passphrase' ':'
expect_mutant_fails passphrase-to-ssh-to-age-environment check_prompt \
  --replace-fail 'IFS= read -rs passphrase' 'IFS= read -rs passphrase && export passphrase'
expect_mutant_fails ssh-to-age-stderr-shown check_prompt \
  --replace-fail '-o "$identity") 2>&1 >/dev/null' '-o "$identity") >/dev/null'
expect_mutant_fails no-trap-at-terminal check_prompt \
  --replace-fail "trap 'rm -rf \"\$tmp\"' EXIT" ':'
expect_mutant_fails key-outside-run-directory check_prompt \
  --replace-fail 'identity="$tmp/operator.txt"' 'identity="${TMPDIR:-/tmp}/operator.txt"'
expect_mutant_fails passphrase-from-argument check_sources \
  --replace-fail '[[ $# -ge 1 && "$1" != -* ]] || usage' 'if [[ "${1:-}" == --passphrase ]]; then given="$2"; shift 2; fi; [[ $# -ge 1 && "$1" != -* ]] || usage' \
  --replace-fail '    ask_passphrase "$login_key"' '    passphrase="${given:-}"; [[ -n "$passphrase" ]] || ask_passphrase "$login_key"'
expect_mutant_fails passphrase-from-environment check_sources \
  --replace-fail '[[ -z "${SSH_TO_AGE_PASSPHRASE+set}" ]] ||' 'given="${SSH_TO_AGE_PASSPHRASE:-}"; true ||' \
  --replace-fail '    ask_passphrase "$login_key"' '    passphrase="${given:-}"; [[ -n "$passphrase" ]] || ask_passphrase "$login_key"'
expect_mutant_fails passphrase-from-pipe check_sources \
  --replace-fail '[[ -t 0 && -t 2 ]] ||' 'true ||'
expect_mutant_fails open-login-key-accepted check_login_key \
  --replace-fail '(((8#$mode & 8#077) == 0)) ||' 'true ||'
expect_mutant_fails not-privileged check_privileged \
  --replace-fail '[[ $- == *p* ]] || exec "$BASH" -p -- "$0" "$@"' ':'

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
# The built list: magnetite is updated with a root identity (78 for the
# default build's missing one), stibnite is refused.
run "$BUILT/bin/with-root-key" --alone clan machines update magnetite --flake "$work/clone" --target-host root@magnetite.example
[[ $status == 78 ]] || fail "built with-root-key: the update of a listed host: exit $status: $err"
run "$BUILT/bin/with-root-key" --alone clan machines update stibnite --flake "$work/clone" --target-host root@stibnite.example
[[ $status == 77 ]] || fail "built with-root-key: the update of an unlisted host: exit $status: $err"
leftovers || fail "a built wrapper left a temporary directory"
# The built script's own interpreter line puts bash in privileged mode.
[[ "$(head -n 1 "$(readlink -f "$BUILT/bin/with-operator-key")")" == '#!'*' -p' ]] || fail "built: the interpreter line does not run bash in privileged mode"
at_terminal "$pass"$'\n' env HOME="$outer_pq" "$BUILT/bin/with-operator-key" sops decrypt "$work/login-pq.yaml"
[[ $status == 0 && $out == "v: login-pq" ]] && ! leaks "$shown$out" || fail "built with-operator-key at a terminal: exit $status: $shown"
rm -f "$work/spy"
at_terminal "$pass"$'\n' "${spied[@]}" HOME="$outer_pq" "$BUILT/bin/with-operator-key" true
[[ $status == 0 && ! -e "$work/spy" ]] && ! leaks "$shown$out" || fail "built with-operator-key: a BASH_ENV or an exported function at a terminal: exit $status"
leftovers || fail "a built wrapper at a terminal left a temporary directory"
[[ $failures -gt 0 ]] || ok "the built wrappers"

rm -rf "$work"
[[ $failures -eq 0 ]] || {
  echo "$failures failures"
  exit 1
}
