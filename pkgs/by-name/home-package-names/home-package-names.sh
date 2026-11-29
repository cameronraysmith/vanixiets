usage="usage: home-package-names [system]"
if [[ $# -gt 1 ]]; then
  echo "$usage" >&2
  exit 2
fi
system=${1:-}
if [[ -z $system ]]; then
  system=$(nix eval --impure --raw --expr builtins.currentSystem)
fi
nix --accept-flake-config eval --json .#lib.homePackageNames --apply "f: f \"$system\"" | jq --sort-keys .
