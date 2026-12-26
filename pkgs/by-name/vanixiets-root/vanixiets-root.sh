# vanixiets-root: prints the directory that holds vanixiets in the git
# repository it is run in: the nearest one, from the current directory up to
# the repository's top, with modules/lib/_fleet-source.nix. Fails where there
# is none, so that no program works on another repository's files instead.
top=$(git rev-parse --show-toplevel)
dir=$(pwd -P)
while [ ! -e "$dir/modules/lib/_fleet-source.nix" ]; do
  if [ "$dir" = "$top" ] || [ "$dir" = / ]; then
    echo "vanixiets-root: no vanixiets here: no modules/lib/_fleet-source.nix from $(pwd -P) up to $top" >&2
    exit 1
  fi
  dir=$(dirname "$dir")
done
printf '%s\n' "$dir"
