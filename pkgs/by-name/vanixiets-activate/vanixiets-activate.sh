# Activate a host with the flake's .#darwin, .#os or .#home app, from the
# repository root.
#   vanixiets-activate auto [nh flags]            this machine, by platform
#   vanixiets-activate darwin <hostname> [flags]  Homebrew update, then .#darwin
#   vanixiets-activate os <hostname> [flags]
#   vanixiets-activate home <username> [flags]
# nh flags such as --dry, --ask and --verbose pass through unchanged.
# VANIXIETS_ACTIVATE_BREW and VANIXIETS_ACTIVATE_NIXOS_MARKER override the
# Homebrew and NixOS marker paths for the package's check.

brew="${VANIXIETS_ACTIVATE_BREW:-/opt/homebrew/bin/brew}"
nixos_marker="${VANIXIETS_ACTIVATE_NIXOS_MARKER:-/etc/NIXOS}"

usage() {
  echo "usage: vanixiets-activate auto [flags] | darwin <hostname> [flags] | os <hostname> [flags] | home <username> [flags]" >&2
  exit 2
}

activate() {
  local app="$1" target="$2"
  shift 2
  exec nix --accept-flake-config run ".#$app" -- "$target" . "$@"
}

darwin() {
  if [ -x "$brew" ]; then
    "$brew" update
  fi
  activate darwin "$@"
}

[ "$#" -ge 1 ] || usage
command="$1"
shift

case "$command" in
  auto)
    if [ "$(uname -s)" = Darwin ]; then
      host="$(uname -n)"
      darwin "${host%%.*}" "$@"
    elif [ -f "$nixos_marker" ]; then
      activate os "$(uname -n)" "$@"
    else
      activate home "$USER" "$@"
    fi
    ;;
  darwin)
    [ "$#" -ge 1 ] || usage
    darwin "$@"
    ;;
  os | home)
    [ "$#" -ge 1 ] || usage
    activate "$command" "$@"
    ;;
  *)
    usage
    ;;
esac
