# Activate a host with the flake's .#darwin, .#os or .#home app, from the
# repository root.
#   vanixiets-activate auto [nh flags]            this machine, by platform
#   vanixiets-activate darwin <hostname> [flags]  Homebrew update, then .#darwin
#   vanixiets-activate os <hostname> [flags]
#   vanixiets-activate home <username> [flags]
# nh flags such as --dry, --ask and --verbose pass through unchanged.
# --main, in any position before a `--`, activates a clean temporary clone of
# origin/main (fetched first) instead of the working copy, which in a jj
# development join also holds every unlanded chain. The clone is removed on
# exit and --main never reaches nh.
# VANIXIETS_ACTIVATE_BREW and VANIXIETS_ACTIVATE_NIXOS_MARKER override the
# Homebrew and NixOS marker paths for the package's check.

brew="${VANIXIETS_ACTIVATE_BREW:-/opt/homebrew/bin/brew}"
nixos_marker="${VANIXIETS_ACTIVATE_NIXOS_MARKER:-/etc/NIXOS}"

usage() {
  echo "usage: vanixiets-activate [--main] auto [flags] | darwin <hostname> [flags] | os <hostname> [flags] | home <username> [flags]" >&2
  exit 2
}

main=false
args=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    --main) main=true ;;
    --)
      args+=("$@")
      break
      ;;
    *) args+=("$1") ;;
  esac
  shift
done
set -- "${args[@]}"

activate() {
  local app="$1" target="$2" repo rev
  shift 2
  if [ "$main" = false ]; then
    exec nix --accept-flake-config run ".#$app" -- "$target" . "$@"
  fi
  repo="$(git rev-parse --show-toplevel)"
  git -C "$repo" fetch -q origin main
  rev="$(git -C "$repo" rev-parse origin/main)"
  clone="$(mktemp -d)"
  trap 'rm -rf "$clone"' EXIT
  git clone -q --shared --no-checkout "$repo" "$clone"
  git -C "$clone" checkout -q --detach "$rev"
  echo "vanixiets-activate: $app $target from origin/main $rev"
  nix --accept-flake-config run "$clone#$app" -- "$target" "$clone" "$@"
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
