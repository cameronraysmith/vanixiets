# tern-install <host> <archive>: realise the pinned Tern on that host alone,
# building there with no remote builder, and set /nix/var/nix/profiles/tern.
# Tern is named only by flake attribute, evaluated at origin/main, so this
# program holds no Tern path. It evaluates with the stock Nix of its runtime
# inputs on purpose: a drvPath from iets is not written to the store, so
# `nix copy --derivation` could not send it. A darwin host is refused, because
# a root install on a Mac is a system-level step that needs the repository
# owner's explicit go.

if [ "$#" -ne 2 ]; then
  echo "usage: tern-install <host> <archive>" >&2
  exit 2
fi
host=$1
archive=$2

if [ ! -f "$archive" ]; then
  echo "tern-install: $archive is not a file" >&2
  exit 1
fi

root=$(git rev-parse --show-toplevel)
flake="git+file://$root?rev=$(git rev-parse origin/main)"

system=$(nix eval --raw "$flake#lib.hosts.$host.system")
class=$(nix eval --raw "$flake#lib.hosts.$host.class")
if [ "$class" = darwin ]; then
  echo "tern-install: $host is a Mac; installing there as root is a system-level step that needs the repository owner's explicit go, and the Macs run the self-updating Tern.app" >&2
  exit 1
fi
attr="$flake#packages.$system.stencil-tern"

pinned=$(nix eval --raw "$attr.src.outputHash")
name=$(nix eval --raw "$attr.src.name")
actual=$(nix hash file --type sha256 --sri "$archive")
if [ "$actual" != "$pinned" ]; then
  echo "tern-install: $archive has $actual; packages.$system.stencil-tern pins $name at $pinned" >&2
  exit 1
fi

drv=$(nix eval --raw "$attr.drvPath")

# requireFile looks the archive up by its pinned name.
staging=$(mktemp -d)
trap 'rm -rf "$staging"' EXIT
cp "$archive" "$staging/$name"

local_host=$(uname -n)
local_host=${local_host%%.*}

if [ "$host" = "$local_host" ]; then
  # sudo resets PATH, so the store tools are named by path.
  sudo "$(command -v nix-store)" --add-fixed sha256 "$staging/$name" >/dev/null
  out=$(sudo "$(command -v nix)" build --builders '' --no-link --print-out-paths "$drv^out")
  sudo "$(command -v nix-env)" --profile /nix/var/nix/profiles/tern --set "$out"
elif [ "$class" = nixos ]; then
  target="root@$host.vanixiets.internal"
  nix copy --derivation --to "ssh-ng://$target" "$drv"
  # The archive arrives on stdin, in a directory the remote trap removes
  # whether the add or the build succeeds or not.
  # shellcheck disable=SC2029
  out=$(ssh "$target" "
    set -euo pipefail
    d=\$(mktemp -d)
    trap 'rm -rf \"\$d\"' EXIT
    cat > \"\$d/$name\"
    nix-store --add-fixed sha256 \"\$d/$name\" >/dev/null
    nix build --builders '' --no-link --print-out-paths '$drv^out'
  " <"$staging/$name")
  # shellcheck disable=SC2029
  ssh "$target" "nix-env --profile /nix/var/nix/profiles/tern --set '$out'"
else
  echo "tern-install: $host is a $class host; only a NixOS host is installed" >&2
  exit 1
fi

echo "tern-install: /nix/var/nix/profiles/tern on $host -> $out"
echo "tern-install: a running Tern keeps its old version until its session daemon restarts (Tern's tray, Restart session daemon, or quit and reopen Tern)"
