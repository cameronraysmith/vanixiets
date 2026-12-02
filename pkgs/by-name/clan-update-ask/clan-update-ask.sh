usage="usage: clan-update-ask <host> [clan machines update flags]"
host=${1:?$usage}
shift

repo=$(git rev-parse --show-toplevel)
rev=$(git -C "$repo" rev-parse origin/main)
clone=$(mktemp -d)
trap 'rm -rf "$clone"' EXIT
git clone -q --shared --no-checkout "$repo" "$clone"
git -C "$clone" checkout -q --detach "$rev"
export CLAN_NO_COMMIT=1

deploy=$(nix eval --json "$clone#lib.hosts.$host" --apply 'h: { inherit (h) deployUser fqdn class; }')
user=$(jq -r .deployUser <<<"$deploy")
fqdn=$(jq -r .fqdn <<<"$deploy")
class=$(jq -r .class <<<"$deploy")
echo "clan-update-ask: $host from origin/main ${rev:0:12}"

if ! clan vars check "$host" --flake "$clone"; then
  echo "clan-update-ask: $host's vars are incomplete at origin/main ${rev:0:12}; generate and publish them first" >&2
  exit 1
fi

node=$(uname -n)
if [[ $host == "${node%%.*}" ]]; then
  new=$(clan machines build "$host" --flake "$clone" --no-link | tail -n 1)
  [[ $new == /nix/store/* ]] || {
    echo "clan-update-ask: no system path from clan machines build: $new" >&2
    exit 1
  }
  dix diff "$(readlink -f /run/current-system)" "$new"
  update=(--target-host "$user@localhost" --build-host localhost)
else
  remote=$user@$fqdn
  drv=$(nix eval --raw "$clone#${class}Configurations.\"$host\".config.system.build.toplevel.drvPath")
  new=$(nix build --no-link --print-out-paths --eval-store auto --store "ssh-ng://$remote" "$drv^*")
  dixdrv=$(nix eval --raw "$clone#${class}Configurations.\"$host\".pkgs.dix.drvPath")
  dix=$(nix build --no-link --print-out-paths --eval-store auto --store "ssh-ng://$remote" "$dixdrv^out")
  # Both store paths expand here on purpose; the target runs dix by its store path.
  # shellcheck disable=SC2029
  ssh "$remote" "$dix/bin/dix" diff /run/current-system "$new"
  # The registry's targetHost names the ZeroTier address, which macOS Local
  # Network privacy refuses to clan's Nix-built ssh; activation reaches the
  # host by the same fqdn the diff uses, and builds there as before.
  update=(--target-host "$remote")
fi

printf 'Activate %s? [y/N] ' "$host"
read -r answer || answer=
if [[ $answer != [yY] ]]; then
  echo "clan-update-ask: $host not activated"
  exit 0
fi
clan machines update "$host" --flake "$clone" "${update[@]}" "$@"
if [[ -n $(git -C "$clone" status --porcelain) ]]; then
  echo "clan-update-ask: warning: the update changed the clone at origin/main:" >&2
  git -C "$clone" status --porcelain >&2
fi
