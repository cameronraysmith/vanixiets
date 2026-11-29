usage="usage: update-package <package> [version]"
package=${1:?$usage}
version=${2:-}
if [[ $# -gt 2 ]]; then
  echo "$usage" >&2
  exit 2
fi

if [[ -f "pkgs/by-name/$package/pin.json" ]]; then
  if [[ -z $version ]]; then
    echo "$package is pinned by pkgs/by-name/$package/pin.json; name the version to realize:" >&2
    echo "  just nix update-package $package <version>" >&2
    echo "Renovate's pull request for this package (branch renovate/$package) or its Dependency Dashboard issue names the newest release." >&2
    exit 2
  fi
  nix --accept-flake-config run .#realize-pin -- "$package" "$version"
else
  if [[ -n $version ]]; then
    echo "$package has no pin.json; its updateScript chooses the version, so run: just nix update-package $package" >&2
    exit 2
  fi
  update_script=$(nix --accept-flake-config build ".#$package.updateScript" --no-link --print-out-paths)
  echo "Running updateScript for $package..."
  "$update_script"
fi
echo "Update complete. Review changes with: git diff"
