# Activate a host with the flake's .#darwin, .#os or .#home app, from the
# repository root.
#   vanixiets-activate auto [nh flags]            this machine, by platform
#   vanixiets-activate darwin <hostname> [flags]  Homebrew update, then .#darwin
#   vanixiets-activate os <hostname> [flags]
#   vanixiets-activate home <username> [flags]
# nh flags such as --dry, --ask and --verbose pass through unchanged.
# --rev <rev> (or --rev=<rev>), in any position before a `--`, activates a
# clean temporary clone of one commit instead of the working copy, which in a
# jj development join also holds every unlanded chain; usage() states how
# <rev> resolves and what it refuses. --main is --rev main. The clone is
# removed on exit, and --main, --rev and --unmerged never reach nh. Fetches
# name one ref or commit and touch no local branch, HEAD or working copy:
# origin's main updates origin/main as a plain `git fetch origin main` does,
# and every other commit is fetched by id without writing a ref or FETCH_HEAD.
# VANIXIETS_ACTIVATE_BREW and VANIXIETS_ACTIVATE_NIXOS_MARKER override the
# Homebrew and NixOS marker paths for the package's check.

brew="${VANIXIETS_ACTIVATE_BREW:-/opt/homebrew/bin/brew}"
nixos_marker="${VANIXIETS_ACTIVATE_NIXOS_MARKER:-/etc/NIXOS}"
# The package sets the floors from modules/lib/secret-rotation/_activation-floor.nix:
# the oldest commit --rev activates, under each id it has. They are never read
# from the clone, so an old commit cannot bring an older floor.
read -ra floors <<<"$VANIXIETS_ACTIVATE_FLOOR"

usage() {
  cat >&2 <<'EOF'
usage: vanixiets-activate [--main | --rev <rev> [--unmerged]] auto [flags] | darwin <hostname> [flags] | os <hostname> [flags] | home <username> [flags]
--rev <rev> activates a clean clone of one commit, after fetching from origin:
  <branch>              that branch on origin (main is origin's main, never a local ref)
  <tag>                 that tag on origin
  pr/<n>, refs/pull/<n>/head
                        that pull request's head
  refs/heads/<b>, refs/tags/<t>
                        that ref on origin, for a name that is both a branch and a tag
  <commit id>           a full id, fetched from origin when the repository lacks it,
                        or an abbreviation of at least 4 characters naming exactly one
                        commit the repository has
--main is --rev main. The resolved commit is printed with whether it is on main.
A commit that is not on main is refused unless --unmerged is given.
A commit from before the re-encryption of every secret to post-quantum readers
is refused: its secrets do not decrypt with the hosts' present keys.
EOF
  exit 2
}

die() {
  echo "vanixiets-activate: $*" >&2
  exit 1
}

rev=
unmerged=false
set_rev() {
  if [ -n "$rev" ]; then
    echo "vanixiets-activate: give --main or --rev once" >&2
    usage
  fi
  case "$1" in
    "" | -*)
      echo "vanixiets-activate: --rev needs a branch, tag, pr/<n> or commit id" >&2
      usage
      ;;
  esac
  rev="$1"
}

args=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    --main) set_rev main ;;
    --unmerged) unmerged=true ;;
    --rev)
      set_rev "${2-}"
      shift
      ;;
    --rev=*) set_rev "${1#--rev=}" ;;
    --)
      args+=("$@")
      break
      ;;
    *) args+=("$1") ;;
  esac
  shift
done
set -- "${args[@]}"
if [ "$unmerged" = true ] && [ -z "$rev" ]; then
  echo "vanixiets-activate: --unmerged needs --rev or --main" >&2
  usage
fi

# fetch_id <id>: makes object <id> present, fetching it from origin by id when
# the repository lacks it.
fetch_id() {
  git -C "$repo" cat-file -e "$1" 2>/dev/null ||
    git -C "$repo" fetch -q --no-write-fetch-head origin "$1"
}

# resolve <rev>: sets commit to the one commit <rev> names, or exits.
resolve() {
  local ref="$1" n name id remote candidates kind
  local names=() found=() commits=()
  case "$ref" in
    pr/*)
      n="${ref#pr/}"
      [[ $n =~ ^[0-9]+$ ]] || die "$ref: a pull request is pr/<number>"
      names=("refs/pull/$n/head")
      ;;
    refs/pull/*/head)
      n="${ref#refs/pull/}"
      [[ ${n%/head} =~ ^[0-9]+$ ]] || die "$ref: a pull request is refs/pull/<number>/head"
      names=("$ref")
      ;;
    refs/heads/* | refs/tags/*) names=("$ref") ;;
    *)
      for name in "refs/heads/$ref" "refs/tags/$ref"; do
        if git check-ref-format "$name"; then
          names+=("$name")
        fi
      done
      ;;
  esac
  if [ "${#names[@]}" -gt 0 ]; then
    remote="$(git -C "$repo" ls-remote origin "${names[@]}")"
    while IFS=$'\t' read -r id name; do
      for n in "${names[@]}"; do
        if [ "$name" = "$n" ]; then
          found+=("$id")
        fi
      done
    done <<<"$remote"
  fi
  if [ "${#found[@]}" -gt 1 ]; then
    die "$ref is both a branch and a tag on origin; give refs/heads/$ref or refs/tags/$ref"
  elif [ "${#found[@]}" -eq 1 ]; then
    fetch_id "${found[0]}"
    commit="$(git -C "$repo" rev-parse --verify -q "${found[0]}^{commit}")" ||
      die "$ref on origin is not a commit"
  elif [[ $ref =~ ^[0-9a-f]{40}$ ]]; then
    fetch_id "$ref" || die "$ref: neither this repository nor origin has that commit"
    commit="$(git -C "$repo" rev-parse --verify -q "$ref^{commit}")" || die "$ref is not a commit"
  elif [[ $ref =~ ^[0-9a-f]{4,39}$ ]]; then
    candidates="$(git -C "$repo" rev-parse --disambiguate="$ref")"
    for id in $candidates; do
      kind="$(git -C "$repo" cat-file -t "$id")"
      if [ "$kind" = commit ]; then
        commits+=("$id")
      fi
    done
    case "${#commits[@]}" in
      0) die "$ref: no branch, tag or pull request of that name on origin, and no such commit here; give the full id to fetch it from origin" ;;
      1) commit="${commits[0]}" ;;
      *) die "$ref is ambiguous: it abbreviates ${commits[*]}" ;;
    esac
  else
    die "$ref: no branch, tag or pull request of that name on origin"
  fi
}

# Homebrew updates before a darwin activation, after any --rev resolved, so a
# refused --rev updates nothing.
brew_update() {
  if [ "$1" = darwin ] && [ -x "$brew" ]; then
    "$brew" update
  fi
}

activate() {
  local app="$1" target="$2" repo root directory flake commit where id above=false
  shift 2
  if [ -z "$rev" ]; then
    brew_update "$app"
    exec nix --accept-flake-config run ".#$app" -- "$target" . "$@"
  fi
  repo="$(git rev-parse --show-toplevel)"
  # Where the flake lies in the repository, empty at its top.
  root="$(vanixiets-root)"
  directory="$(git -C "$root" rev-parse --show-prefix)"
  git -C "$repo" fetch -q origin main
  resolve "$rev"
  # A floor this repository lacks counts as one the commit does not descend from.
  for id in "${floors[@]}"; do
    if git -C "$repo" merge-base --is-ancestor "$id" "$commit" 2>/dev/null; then
      above=true
    fi
  done
  if [ "$above" = false ]; then
    die "$rev resolves to $commit, which does not descend from the floor ${floors[*]} (the re-encryption of every secret to post-quantum readers), so its secrets do not decrypt with the hosts' present keys"
  fi
  if git -C "$repo" merge-base --is-ancestor "$commit" origin/main; then
    where="on main"
  elif [ "$unmerged" = true ]; then
    where="NOT on main: unmerged"
  else
    die "$rev resolves to $commit, which is not on main; add --unmerged to activate it anyway"
  fi
  clone="$(mktemp -d)"
  trap 'rm -rf "$clone"' EXIT
  git clone -q --shared --no-checkout "$repo" "$clone"
  git -C "$clone" checkout -q --detach "$commit"
  echo "vanixiets-activate: $app $target from $rev $commit ($where)"
  brew_update "$app"
  flake="$clone/$directory"
  flake="${flake%/}"
  nix --accept-flake-config run "$flake#$app" -- "$target" "$flake" "$@"
}

[ "$#" -ge 1 ] || usage
command="$1"
shift

case "$command" in
  auto)
    if [ "$(uname -s)" = Darwin ]; then
      host="$(uname -n)"
      activate darwin "${host%%.*}" "$@"
    elif [ -f "$nixos_marker" ]; then
      activate os "$(uname -n)" "$@"
    else
      activate home "$USER" "$@"
    fi
    ;;
  darwin | os | home)
    [ "$#" -ge 1 ] || usage
    activate "$command" "$@"
    ;;
  *)
    usage
    ;;
esac
