#!/usr/bin/env bash
# with-root-key [--alone] and with-operator-key: one command with one sops
# identity, deploys refused (status 77) also inside it via guards on PATH,
# except the install and upload forms with-root-key runs (root_install) and
# the update with-root-key --alone runs (root_update).
# sops adds every identity source it finds, so isolation (--alone, always in
# with-operator-key) empties HOME and XDG_CONFIG_HOME and unsets the other
# SOPS_AGE_* sources and GNUPGHOME. with-operator-key converts the login key
# into a per-run temporary directory removed on exit, which SIGKILL or a
# crash leaves behind, so that path stays per-run, never a fixed one.
# Status 78: bad identity. README.md says why each refusal exists.

# Privileged mode, before anything is read: bash then runs no BASH_ENV file
# and imports no exported function, either of which could see a passphrase.
[[ $- == *p* ]] || exec "$BASH" -p -- "$0" "$@"
set -euo pipefail

# package.nix sets runtime_path, root_identity_file and root_update_hosts
# ahead of this text.
caller_path="$PATH"
PATH="${runtime_path:+$runtime_path:}$PATH"
root_identity_file="${root_identity_file:-}"
[[ -v root_update_hosts ]] || root_update_hosts=()

me="${0##*/}"
self="$(readlink -f "$0")"
# Runners that reset PATH (sudo's secure_path) need their own guard; env,
# nice and the like resolve the command through PATH, where the guards are.
guard_names=(clan nh darwin-rebuild nixos-rebuild home-manager nix nix-stock sudo doas vanixiets-activate clan-update-ask fleet-deploy-request home-bootstrap)
always_refused=" vanixiets-activate clan-update-ask fleet-deploy-request home-bootstrap darwin-switch nixos-switch home-switch "
deploy_apps=" darwin os home default vanixiets-activate clan-update-ask fleet-deploy-request home-bootstrap "
nix_subcommands="run shell develop build eval flake profile path-info copy store log derivation hash key nar print-dev-env realisation registry repl search why-depends fmt bundle config daemon edit upgrade-nix env"

die() {
  local status="$1"
  shift
  printf '%s: %s\n' "$me" "$*" >&2
  exit "$status"
}

refuse() {
  die 77 "refused ($*): this command deploys or uploads, and that does not run with a root or operator key in reach. To activate this machine, run the command again without with-root-key or with-operator-key. To deploy another host, run 'just host update-ask <host>', also without them: it takes the root key itself. To install a machine or its key, use a form with-root-key allows, listed in pkgs/by-name/with-sops-identity/README.md."
}

# resolve NAME: the path NAME runs as from caller_path, skipping every guard,
# this run's or an enclosing wrapper's.
resolve() {
  local name="$1" dir dirs
  if [[ "$name" == */* ]]; then
    printf '%s\n' "$name"
    return 0
  fi
  IFS=: read -ra dirs <<<"$caller_path"
  for dir in "${dirs[@]}"; do
    [[ -n "$dir" && -x "$dir/$name" && ! -d "$dir/$name" ]] || continue
    [[ "$(readlink -f "$dir/$name")" != */with-sops-identity ]] || continue
    printf '%s\n' "$dir/$name"
    return 0
  done
  return 1
}

normalize() {
  local n="${1##*/}"
  n="${n#.}"
  printf '%s\n' "${n%-wrapped}"
}

# names_of COMMAND: the name it was given by and the name of the file it
# resolves to, so a renamed link or a store path is judged by what it runs.
names_of() {
  local path
  normalize "$1"
  if path="$(resolve "$1")" && path="$(readlink -f "$path")"; then
    normalize "$path"
  fi
}

# words ARGS...: the arguments that are not options, up to a lone --.
words() {
  local a
  for a in "$@"; do
    [[ "$a" == -- ]] && break
    [[ "$a" == -* ]] || printf '%s\n' "$a"
  done
}

clan_deploy() {
  local w
  mapfile -t w < <(words "$@")
  case "${w[0]:-} ${w[1]:-}" in
    "machines update" | "machines u" | "m update" | "m u" | "machines install" | "m install" | "vars upload" | "va upload")
      return 0
      ;;
  esac
  return 1
}

# is_clan COMMAND: succeeds when every name COMMAND goes by is clan.
is_clan() {
  local n names
  mapfile -t names < <(names_of "$1")
  for n in "${names[@]}"; do
    [[ "$n" == clan ]] || return 1
  done
}

# root_install COMMAND ARGS...: succeeds when COMMAND ARGS is one of these two
# of the deploys with-root-key runs:
# - `clan machines install <machine>` with no option but those the OpenTofu
#   provisioner passes (modules/terranix), because a machine whose key only
#   the root keys open is installed with one;
# - `clan vars upload <machine> --directory <dir>`, which writes the machine
#   key into a local directory and logs in nowhere, because a Mac whose key
#   only the root keys open installs it from there.
#
# Another name, subcommand, option or word, or any command in front of it,
# stays refused.
root_install() {
  local a i
  is_clan "$1" || return 1
  shift
  if [[ "${1:-}" == vars && "${2:-}" == upload ]]; then
    [[ -n "${3:-}" && "$3" != -* ]] || return 1
    [[ $# -eq 4 && "$4" == --directory=?* ]] || [[ $# -eq 5 && "$4" == --directory && -n "$5" ]]
    return
  fi
  [[ "${1:-}" == machines && "${2:-}" == install && -n "${3:-}" && "$3" != -* ]] || return 1
  for ((i = 4; i <= $#; i++)); do
    a="${!i}"
    case "$a" in
      --yes | --update-hardware-config=* | --target-host=*) ;;
      --update-hardware-config | --target-host | -i)
        i=$((i + 1))
        [[ $i -le $# ]] || return 1
        ;;
      *) return 1 ;;
    esac
  done
}

# root_update COMMAND ARGS...: succeeds when COMMAND ARGS is the update
# clan-update-ask runs, `clan machines update <machine> --flake <dir>
# --target-host <target>`, optionally followed by `--build-host localhost`,
# with <machine> one of root_update_hosts and <dir> an existing directory,
# given as its path or as path:<path>.
# Only with-root-key --alone runs it, so that sops reads the root identity
# alone, never the caller's own key files. Any other option, form or word,
# or any command in front of it, stays refused.
root_update() {
  local h listed=false
  is_clan "$1" || return 1
  shift
  [[ "${1:-}" == machines && "${2:-}" == update && -n "${3:-}" ]] || return 1
  for h in "${root_update_hosts[@]}"; do
    [[ "$3" != "$h" ]] || listed=true
  done
  [[ "$listed" == true ]] || return 1
  [[ "${4:-}" == --flake && -n "${5:-}" && "$5" != -* && -d "${5#path:}" ]] || return 1
  [[ "${6:-}" == --target-host && -n "${7:-}" && "$7" != -* ]] || return 1
  [[ $# -eq 7 ]] || [[ $# -eq 9 && "$8" == --build-host && "$9" == localhost ]]
}

# root_runs COMMAND ARGS...: succeeds when with-root-key runs COMMAND ARGS,
# alone says whether sops sees the root identity alone.
root_runs() {
  root_install "$@" || { [[ "$alone" == true ]] && root_update "$@"; }
}

nh_deploy() {
  local w i
  mapfile -t w < <(words "$@")
  for ((i = 0; i < ${#w[@]}; i++)); do
    case "${w[i]}" in
      os | darwin | home)
        case "${w[i + 1]:-}" in
          switch | boot | test | rollback) return 0 ;;
        esac
        return 1
        ;;
    esac
  done
  return 1
}

any_word() {
  local set="$1" a
  shift
  while IFS= read -r a; do
    [[ "$set" == *" $a "* ]] && return 0
  done < <(words "$@")
  return 1
}

# nix_deploy ARGS...: `nix run` of a deploy app, or of the flake's default
# app, which is the home switch; `nix run` of clan with deploy arguments; and
# the command of `nix shell` or `nix develop`.
# The subcommand is the first word that names one, because a setting given
# before it (--option name value) also leaves non-option words.
nix_deploy() {
  local a i installable="" sub="" after=()
  for ((i = 1; i <= $#; i++)); do
    a="${!i}"
    if [[ "$a" == -- ]]; then
      after=("${@:i+1}")
      break
    fi
    if [[ "$a" == -c || "$a" == --command ]] && [[ "$sub" == shell || "$sub" == develop ]]; then
      deploy_form "${@:i+1}"
      return
    fi
    [[ "$a" == -* ]] && continue
    if [[ -z "$sub" ]]; then
      [[ " $nix_subcommands " == *" $a "* ]] && sub="$a"
    elif [[ "$a" == *#* && -z "$installable" ]]; then
      installable="$a"
    fi
  done
  [[ "$sub" == run ]] || return 1
  [[ -n "$installable" ]] || return 0
  local attr="${installable##*#}"
  attr="${attr##*.}"
  attr="${attr//\"/}"
  [[ "$deploy_apps" == *" ${attr:-default} "* ]] && return 0
  if [[ "$attr" == clan || "$attr" == clan-cli ]]; then
    clan_deploy "${after[@]}"
    return
  fi
  return 1
}

# skip_to_command PROGRAM ARGS...: the index in ARGS where a command runner
# (sudo, env, nice...) starts the command it runs; 0 when there is none.
command_index() {
  local prog="$1" i a
  shift
  for ((i = 1; i <= $#; i++)); do
    a="${!i}"
    case "$prog:$a" in
      *:--) echo $((i + 1)); return ;;
      sudo:-u | sudo:-g | sudo:-C | sudo:-D | sudo:-h | sudo:-p | sudo:-r | sudo:-t | sudo:-U | sudo:-T | doas:-u | doas:-C | env:-u | env:-C | env:-S | nice:-n | timeout:-s | timeout:-k)
        i=$((i + 1))
        ;;
      env:*=*) ;;
      *:-*) ;;
      timeout:*)
        echo $((i + 1))
        return
        ;;
      *)
        echo "$i"
        return
        ;;
    esac
  done
  echo 0
}

# deploy_form COMMAND ARGS...: succeeds when COMMAND ARGS is a deploy.
deploy_form() {
  [[ $# -ge 1 ]] || return 1
  local cmd="$1" name idx
  shift
  while IFS= read -r name; do
    [[ "$always_refused" == *" $name "* ]] && return 0
    case "$name" in
      clan) clan_deploy "$@" && return 0 ;;
      nh) nh_deploy "$@" && return 0 ;;
      darwin-rebuild) any_word " switch activate rollback " "$@" && return 0 ;;
      nixos-rebuild) { any_word " switch boot test " "$@" || [[ " $* " == *" --rollback "* ]]; } && return 0 ;;
      home-manager) any_word " switch " "$@" && return 0 ;;
      nix | nix-stock) nix_deploy "$@" && return 0 ;;
      sudo | doas | env | nohup | nice | timeout)
        idx="$(command_index "$name" "$@")"
        [[ "$idx" -gt 0 ]] && deploy_form "${@:idx}" && return 0
        ;;
    esac
  done < <(names_of "$cmd")
  return 1
}

check_stub() {
  local file="$1" line stubs=0
  [[ -n "$file" ]] || die 78 "this build names no root identity file."
  [[ -f "$file" && -r "$file" ]] || die 78 "the root identity file $file is missing or unreadable."
  while IFS= read -r line || [[ -n "$line" ]]; do
    case "$line" in
      '#'* | '') continue ;;
    esac
    # The line is never printed: a malformed file may hold a secret key.
    [[ "$line" =~ ^AGE-PLUGIN-YUBIKEY-1[023456789ACDEFGHJKLMNPQRSTUVWXYZ]+$ ]] ||
      die 78 "the root identity file $file holds a line that is neither a comment nor an AGE-PLUGIN-YUBIKEY-1 stub."
    stubs=$((stubs + 1))
  done <"$file"
  [[ "$stubs" -eq 1 ]] || die 78 "the root identity file $file holds $stubs AGE-PLUGIN-YUBIKEY-1 stubs; it must hold exactly one."
}

usage() {
  die 2 "usage: with-root-key [--alone] <command> [args...] | with-operator-key <command> [args...]"
}

case "$me" in
  with-root-key | with-operator-key) ;;
  *)
    # The guard directory of with-root-key holds the marker .with-root-key,
    # and of with-root-key --alone also the marker .alone.
    alone=false
    [[ ! -f "${0%/*}/.alone" ]] || alone=true
    if [[ -f "${0%/*}/.with-root-key" ]] && root_runs "$me" "$@"; then
      :
    elif deploy_form "$me" "$@"; then
      refuse "$me $*"
    fi
    real="$(resolve "$me")" || die 127 "command not found"
    exec "$real" "$@"
    ;;
esac

alone=false
if [[ "$me" == with-root-key && "${1:-}" == --alone ]]; then
  alone=true
  shift
fi
[[ $# -ge 1 && "$1" != -* ]] || usage
if [[ "$me" == with-root-key ]] && root_runs "$@"; then
  :
elif deploy_form "$@"; then
  refuse "$*"
fi

# ask_passphrase LOGIN_KEY: reads the passphrase into the unexported variable
# passphrase, from a person at a terminal only. Not from /dev/tty: an agent's
# harness has one, the person's own pane, whose echo mode its TUI owns.
ask_passphrase() {
  [[ -t 0 && -t 2 ]] ||
    die 78 "the login key $1 is passphrase-protected and no terminal is attached to ask for it; with-operator-key reads the passphrase only from a person at a terminal, never from an argument, a pipe, the environment or the keychain."
  trap 'printf "\n" >&2; exit 129' HUP
  trap 'printf "\n" >&2; exit 130' INT
  trap 'printf "\n" >&2; exit 143' TERM
  printf 'Passphrase for the operator key (%s); type it only in your own terminal window, never in an agent'"'"'s: ' "$1" >&2
  IFS= read -rs passphrase || {
    printf '\n' >&2
    die 78 "no passphrase was entered."
  }
  printf '\n' >&2
  [[ -n "$passphrase" ]] || die 78 "no passphrase was entered."
}

if [[ "$me" == with-operator-key ]]; then
  alone=true
  [[ -z "${SSH_TO_AGE_PASSPHRASE+set}" ]] ||
    die 78 "SSH_TO_AGE_PASSPHRASE is set in this environment; the passphrase is read only from the terminal. Unset it, and change the passphrase if it was ever stored."
  login_key="$HOME/.ssh/id_ed25519"
  [[ -f "$login_key" ]] || die 78 "there is no login key at $login_key."
  [[ -r "$login_key" ]] || die 78 "the login key $login_key is unreadable."
  mode="$(stat -L -c %a "$login_key")"
  (((8#$mode & 8#077) == 0)) ||
    die 78 "the login key $login_key is open to its group or others (mode $mode), which ssh refuses too; set its mode to 600."
  # A caller's exported variable of the same name would pass the passphrase
  # to every child; unset first, the reads below make plain shell variables.
  unset -v passphrase conversion_error
  if probe="$(ssh-keygen -y -P '' -f "$login_key" 2>&1 >/dev/null </dev/null)"; then
    passphrase=
    printf '%s: the login key %s has no passphrase, so the operator key derived from it is protected only by that file'"'"'s mode.\n' "$me" "$login_key" >&2
  elif [[ "$probe" == *"incorrect passphrase"* ]]; then
    ask_passphrase "$login_key"
  else
    die 78 "ssh-keygen cannot load the login key $login_key."
  fi
else
  check_stub "$root_identity_file"
fi

tmp="$(mktemp -d "${TMPDIR:-/tmp}/with-sops-identity.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
guard_dir="$tmp/guards"
mkdir "$guard_dir"
[[ "$me" != with-root-key ]] || : >"$guard_dir/.with-root-key"
[[ "$me" != with-root-key || "$alone" != true ]] || : >"$guard_dir/.alone"
for name in "${guard_names[@]}"; do
  ln -s "$self" "$guard_dir/$name"
done

set_env=(PATH="$guard_dir:$caller_path")
unset_env=()
if [[ "$me" == with-operator-key ]]; then
  identity="$tmp/operator.txt"
  # ssh-to-age prints the whole key file in its error message, encrypted or
  # not, so its stderr is captured and only matched, never printed. A failed
  # conversion leaves an empty identity file, removed with $tmp.
  conversion_status=0
  conversion_error="$( (umask 077 && builtin printf '%s' "$passphrase" | env -u SSH_TO_AGE_PASSPHRASE ssh-to-age -private-key -stdinpass -i "$login_key" -o "$identity") 2>&1 >/dev/null)" || conversion_status=$?
  unset passphrase
  wrong_passphrase=false
  [[ "$conversion_error" != *"decryption password incorrect"* ]] || wrong_passphrase=true
  unset conversion_error
  if [[ "$conversion_status" -ne 0 ]]; then
    [[ "$wrong_passphrase" == false ]] ||
      die 78 "the passphrase does not open the login key $login_key."
    die 78 "ssh-to-age could not convert the login key $login_key."
  fi
  chmod 600 "$identity"
else
  identity="$root_identity_file"
fi
set_env+=(SOPS_AGE_KEY_FILE="$identity")
if [[ "$alone" == true ]]; then
  mkdir -m 700 "$tmp/home"
  set_env+=(HOME="$tmp/home" XDG_CONFIG_HOME="$tmp/home")
  unset_env=(-u SOPS_AGE_KEY -u SOPS_AGE_KEY_CMD -u SOPS_AGE_SSH_PRIVATE_KEY_FILE -u SOPS_AGE_SSH_PRIVATE_KEY_CMD -u GNUPGHOME)
fi

status=0
env "${unset_env[@]}" "${set_env[@]}" "$@" || status=$?
exit "$status"
