#!/usr/bin/env bash
# The install command of `.agents/environment.json` (Antigravity; a Cursor
# `.cursor/environment.json` takes the same form): installs the pinned Nix when
# absent, puts the Nix profiles on the platform's PATH, and runs sandbox-setup
# from main. Never prompts, reruns safely, and always exits 0, logging to
# ~/.local/state/sandbox-bootstrap/install.log; the `claude-sandbox-setup-script`
# check holds its `nix run` command to lib/caches.nix.

log_dir=$HOME/.local/state/sandbox-bootstrap
if mkdir -p "$log_dir" 2>/dev/null; then
  echo "sandbox-bootstrap: logging to $log_dir/install.log"
  exec >>"$log_dir/install.log" 2>&1
fi

log() {
  printf '%s %s\n' "$(date -u +%FT%TZ)" "$*"
}

# Runs a command as root: directly when this is root, else through
# passwordless sudo, which can_root has established.
as_root() {
  if [ "$(id -u)" = 0 ]; then
    "$@"
  else
    sudo -n "$@"
  fi
}

can_root() {
  [ "$(id -u)" = 0 ] || sudo -n true 2>/dev/null
}

# Prepends the invoking user's home-manager profile and the default Nix
# profile to the last PATH= line of /etc/environment, which the platform reads
# for every agent command, and changes no other line.
update_etc_environment() {
  local file=/etc/environment line n value quote='' new dir tmp
  [ -f "$file" ] || { log "no $file"; return; }
  line=$(grep -n '^PATH=' "$file" | tail -n 1)
  [ -n "$line" ] || { log "no PATH= line in $file"; return; }
  can_root || { log "no passwordless sudo; $file unchanged"; return; }
  n=${line%%:*}
  value=${line#*:PATH=}
  case $value in
    \"*\")
      quote='"'
      value=${value#\"}
      value=${value%\"}
      ;;
  esac
  new=$value
  for dir in /nix/var/nix/profiles/default/bin "$HOME/.nix-profile/bin"; do
    case ":$new:" in
      *":$dir:"*) ;;
      *) new=$dir:$new ;;
    esac
  done
  if [ "$new" = "$value" ]; then
    log "PATH in $file already names the Nix profiles"
    return
  fi
  tmp=$(mktemp) || { log "mktemp failed; $file unchanged"; return; }
  if LINE="PATH=$quote$new$quote" awk -v n="$n" 'NR == n { print ENVIRON["LINE"]; next } { print }' "$file" >"$tmp" &&
    as_root tee "$file" <"$tmp" >/dev/null; then
    log "PATH in $file now begins $HOME/.nix-profile/bin:/nix/var/nix/profiles/default/bin"
  else
    log "could not rewrite $file"
  fi
  rm -f "$tmp"
}

cd "$(dirname "${BASH_SOURCE[0]}")/.." || {
  log "cannot enter the repository root"
  exit 0
}
log "start user=$(id -un) root=$PWD"

daemon_profile=/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
if ! command -v nix >/dev/null 2>&1 && [ -r "$daemon_profile" ]; then
  # shellcheck source=/dev/null
  . "$daemon_profile"
fi
if ! command -v nix >/dev/null 2>&1; then
  if ! command -v make >/dev/null 2>&1; then
    log "no nix and no make; nothing done"
    exit 0
  fi
  log "installing Nix: make install-nix"
  make install-nix </dev/null || log "make install-nix exited $?"
  if [ -r "$daemon_profile" ]; then
    # shellcheck source=/dev/null
    . "$daemon_profile"
  fi
  if ! command -v nix >/dev/null 2>&1; then
    log "Nix is still absent; nothing more done"
    exit 0
  fi
fi

update_etc_environment

log "running sandbox-setup from main"
nix --extra-experimental-features 'nix-command flakes' run \
  --option substituters 'https://cache.nixos.org https://cache.scientistexperience.net?priority=45' \
  --option trusted-public-keys 'cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY= cache.scientistexperience.net-1:N9ZeWasooJLXEwaN+rd4MMyBuGpAtcUAXrEUPBT5cXI=' \
  --option accept-flake-config false \
  'git+https://github.com/cameronraysmith/vanixiets?ref=main&shallow=1#sandbox-setup' </dev/null
log "sandbox-setup exited $?"
exit 0
