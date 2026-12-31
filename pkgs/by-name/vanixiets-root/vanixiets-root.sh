# vanixiets-root: prints the directory that holds vanixiets in the git
# repository it is run in. That is the nearest one with
# modules/lib/fleet-convergence.nix, from the current directory up to the
# repository's top. Fails where there is none, so that no program works on
# another repository's files instead.
#
# vanixiets-root --own <command>: prints nothing, and fails in <command>'s name
# where git's top level is not that directory. A command that writes to
# vanixiets' public repository calls it first, since from another repository
# that holds vanixiets it would publish that one. Outside a working tree there
# is nothing to publish, and it succeeds.
own=
if [ "${1:-}" = --own ]; then
  own=$2
  git rev-parse --show-toplevel >/dev/null 2>&1 || exit 0
fi
top=$(git rev-parse --show-toplevel)

# modules/apps/release/own-repository-only.cjs says the same.
refuse() {
  echo "$own: refused, nothing was done: this writes to the public repository of vanixiets, and git's top level here, $top, is not a checkout of it" >&2
  exit 1
}

dir=$(pwd -P)
while [ ! -e "$dir/modules/lib/fleet-convergence.nix" ]; do
  if [ "$dir" = "$top" ] || [ "$dir" = / ]; then
    [ -z "$own" ] || refuse
    echo "vanixiets-root: no vanixiets here: no modules/lib/fleet-convergence.nix from $(pwd -P) up to $top" >&2
    exit 1
  fi
  dir=$(dirname "$dir")
done
if [ -z "$own" ]; then
  printf '%s\n' "$dir"
elif [ "$dir" != "$top" ]; then
  refuse
fi
