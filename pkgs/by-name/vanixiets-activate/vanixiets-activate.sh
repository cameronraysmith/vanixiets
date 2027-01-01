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
# On a Mac that is activated from itself, the activation is recorded for
# fleet-converge-gate as a hand deploy of a server is: a hold with the commit
# and the system before it, released after it. The commit is one of the main
# that the servers' source holds, found by its files, since a repository that
# holds this one in a folder has other commit ids. What that main does not
# hold (a changed working copy, an unmerged or unpublished commit) keeps its
# hold for 24 hours, at the newest commit of that main it contains.
# A Mac without deploy-record-append is activated without that hold, and the
# program says so.
# The package sets every VANIXIETS_ACTIVATE_ variable read here, so a caller
# cannot change one: otherwise a path that does not exist would switch the
# record off.

brew="$VANIXIETS_ACTIVATE_BREW"
nixos_marker="$VANIXIETS_ACTIVATE_NIXOS_MARKER"
append="$VANIXIETS_ACTIVATE_APPEND"
record="$VANIXIETS_ACTIVATE_RECORD"
# The session of these holds. A hold of the session `hand` keeps every other
# deploy away while it stands, which one that outlasts its activation must not.
session=activate
# The package sets the floors from modules/lib/secret-rotation/activation-floor.nix:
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

# cleanup: remove the clones, and say so when this run's hold stays behind an
# activation that did not end.
clone='' source_clone='' hold='' expires=''
cleanup() {
  rm -rf ${clone:+"$clone"} ${source_clone:+"$source_clone"}
  if [ -n "$hold" ]; then
    echo "vanixiets-activate: this run ended without releasing hold $hold, which stays until $expires" >&2
  fi
}
trap cleanup EXIT

# records <app> <target> <flags>: whether this run activates the Mac it runs on
# and that Mac has a deploy record to write. Says so when only the record is
# missing.
records() {
  local app="$1" target="$2" host flag
  shift 2
  [ "$app" = darwin ] && [ "$(uname -s)" = Darwin ] || return 1
  host="$(uname -n)"
  [ "${host%%.*}" = "$target" ] || return 1
  for flag in "$@"; do
    case "$flag" in
      --dry | -n) return 1 ;;
      --) break ;;
    esac
  done
  [ ! -x "$append" ] || return 0
  echo "vanixiets-activate: $append is not installed on $target, so the deploy record will not show which commit was activated" >&2
  return 1
}

# source_commit <repository> <directory> <commit>: the source's main as
# "<files> <commit>" lines, and the newest one whose files <commit> of the
# repository, or the newest of its ancestors that has one, holds in
# <directory>. Nothing when the source cannot be read. Only commits are
# fetched, into a repository of their own.
source_commit() {
  local url="$VANIXIETS_ACTIVATE_SOURCE"
  git init -q "$source_clone"
  if ! git -C "$source_clone" fetch -q --filter=tree:0 --no-tags "$url" refs/heads/main; then
    echo "vanixiets-activate: could not read main of $url" >&2
    return 0
  fi
  git -C "$source_clone" log --format='%T %H' FETCH_HEAD >"$source_clone/trees"
  # The commit itself first: the log leaves it out when it did not change the
  # directory.
  { echo "$3:$2"; git -C "$1" log --format="%H:$2" "$3" -- "${2:-.}"; } |
    git -C "$1" cat-file --batch-check='%(objectname)' |
    awk 'NR == FNR { if (!($1 in at)) at[$1] = $2; next } !found && $1 in at { print at[$1]; found = 1 }' "$source_clone/trees" -
}

# record_line <line>: append one line to the deploy record as root.
record_line() {
  sudo "$append" --file "$record" "$1"
}
release_line() {
  record_line "$(jq -cn --arg host "$1" --arg hold "$2" --arg by "$3" '{$host, kind: "release", release: $hold, $by}')"
}

# recorded <target> <flake> <repository> <directory> <commit> <changed> <flags>:
# activate <flake> between the two lines of its hold. <changed> says that the
# flake holds more than <commit> does.
recorded() {
  local host="$1" flake="$2" repo="$3" directory="$4" commit="$5" changed="$6"
  local base on_main=false closure facts by status=0 after busy id
  shift 6
  source_clone="$(mktemp -d)"
  base="$(source_commit "$repo" "$directory" "$commit")"
  if [ -n "$base" ] && [ "$changed" = false ] &&
    [ "$(git -C "$repo" rev-parse "$commit:$directory")" = "$(git -C "$source_clone" log -1 --format=%T "$base")" ]; then
    on_main=true
  fi
  closure="$(nix --accept-flake-config build --no-link --print-out-paths "$flake#darwinConfigurations.$host.config.system.build.toplevel")"
  # The leading dot: without it nix looks among the flake's packages first, and
  # nixpkgs' own lib is there.
  facts="$(nix --accept-flake-config eval --json "$flake#.lib" --apply "l: { by = l.personOf \"$(id -un)\"; inherit (l.fleetDeployer.requestConfig) cominWait probeTimeout; }")"
  by="$(jq -r .by <<<"$facts")"
  hold="$(od -An -N6 -tx1 /dev/urandom | tr -d ' \n')"
  expires="$(date -u -d '+24 hours' +%Y-%m-%dT%H:%M:%S.%3NZ)"
  # Without a closure the hold attributes nothing: its commit is unknown to the
  # source.
  record_line "$(jq -cn --arg host "$host" --arg hold "$hold" --arg by "$by" --arg session "$session" \
    --arg commit "${base:-$commit}" --arg closure "${base:+$closure}" --arg until "$expires" \
    '{$host, kind: "hold", $hold, $by, $session, $commit} + (if $closure == "" then {} else {$closure} end) + {$until}')"
  # With the hold written the gate accepts nothing new, so this waits only for
  # what comin already started and for a rollback watcher.
  busy="$(comin-idle-wait --sudo --prefix "vanixiets-activate: " "$host" "$(jq -r .cominWait <<<"$facts")" "$(jq -r .probeTimeout <<<"$facts")" bash -c)" || status=$?
  if [ "$status" = 0 ]; then
    nix --accept-flake-config run "$flake#darwin" -- "$host" "$flake" "$@" || status=$?
  else
    echo "vanixiets-activate: ${busy:-comin-idle-wait exited $status}; $host not activated" >&2
  fi
  # What was activated after the hold, then the holds of earlier runs that
  # still stand and end with this activation.
  after="$(jq -Rnr --arg own "$hold" --arg session "$session" '
    [inputs | fromjson? | objects] as $lines
    | ([$lines | to_entries[] | select(.value.kind == "hold" and .value.hold == $own).key][0]) as $at
    | ([$lines[$at + 1:][] | select((.kind // "activation") == "activation").closure] | last // ""),
      ($lines[:$at][] | select(.kind == "hold" and .session == $session) | .hold
        | select(. as $id | any($lines[]; .kind == "release" and .release == $id) | not))
  ' "$record")"
  if [ -z "$(head -n 1 <<<"$after")" ]; then
    release_line "$host" "$hold" "$by" && hold=
    return "$status"
  fi
  while read -r id; do
    [ -z "$id" ] || release_line "$host" "$id" "$by"
  done < <(tail -n +2 <<<"$after")
  if [ "$on_main" = true ] && [ "$(head -n 1 <<<"$after")" = "$closure" ]; then
    release_line "$host" "$hold" "$by" && hold=
    echo "vanixiets-activate: recorded in the deploy record that $host runs commit $base of $VANIXIETS_ACTIVATE_SOURCE (branch main)"
  else
    echo "vanixiets-activate: $host runs a configuration that is not on main of $VANIXIETS_ACTIVATE_SOURCE, so deploy hold $hold blocks releases on $host until $expires; to release the hold earlier, activate main or run: sudo $append '$(jq -cn --arg host "$host" --arg hold "$hold" --arg by "$by" '{$host, kind: "release", release: $hold, $by}')'"
    hold=
  fi
  return "$status"
}

activate() {
  local app="$1" target="$2" repo root directory flake commit where id above=false changed=false
  shift 2
  if [ -z "$rev" ] && records "$app" "$target" "$@"; then
    repo="$(git rev-parse --show-toplevel)"
    root="$(vanixiets-root)"
    directory="$(git -C "$root" rev-parse --show-prefix)"
    # Untracked files count for nothing: a flake in a repository does not see
    # them.
    [ -z "$(git -C "$root" status --porcelain --untracked-files=no -- .)" ] || changed=true
    brew_update "$app"
    recorded "$target" . "$repo" "${directory%/}" "$(git -C "$repo" rev-parse HEAD)" "$changed" "$@"
    return
  fi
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
  git clone -q --shared --no-checkout "$repo" "$clone"
  git -C "$clone" checkout -q --detach "$commit"
  echo "vanixiets-activate: $app $target from $rev $commit ($where)"
  brew_update "$app"
  flake="$clone/$directory"
  flake="${flake%/}"
  if records "$app" "$target" "$@"; then
    recorded "$target" "$flake" "$repo" "${directory%/}" "$commit" false "$@"
    return
  fi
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
