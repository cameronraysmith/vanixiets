# ghq that defers to a host-shared, read-only ghq tree when, and only when, the
# caller's effective ghq root is that tree. Then read-only subcommands run
# nixpkgs ghq directly and `get` is carried out by the tree's writer account,
# one request per target; an unreachable writer fails. For any other root this
# is plain nixpkgs ghq, so it is safe on a PATH outside a sharing host.

# The package defines shared_root before this text and gives every program on
# PATH; the client lives in the same package, so its path is put in on install.
client=@client@

refuse() {
  printf 'ghq: %s\n' "$1" >&2
  exit 2
}

# ghq's own precedence: a nonempty GHQ_ROOT (first entry) wins over the last
# ghq.root in git configuration.
if [ -n "${GHQ_ROOT:-}" ]; then
  effective_root=${GHQ_ROOT%%:*}
else
  effective_root=$(git config --path --get ghq.root 2>/dev/null || true)
fi
if [ -z "$effective_root" ] \
  || [ "$(realpath -m -- "$effective_root")" != "$(realpath -m -- "$shared_root")" ]; then
  exec ghq "$@"
fi

if [ "$#" -eq 0 ]; then
  exec ghq
fi

case "$1" in
  -h | --help | -v | --version | help | h | list | root)
    exec ghq "$@"
    ;;
  get) shift ;;
  create | rm | migrate)
    refuse "$1 is unavailable: this host's ghq tree is shared and only its writer account changes it"
    ;;
  *)
    refuse "unsupported on a shared ghq tree: $1"
    ;;
esac

lazy=0
update=0
tags=0
targets=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    --shallow) lazy=1 ;;
    --partial)
      [ "${2:-}" = blobless ] || refuse "only --partial blobless is supported"
      shift
      ;;
    --partial=blobless) ;;
    --no-recursive | -P | --parallel | -s | --silent) ;;
    -u | --update) update=1 ;;
    --tags) tags=1 ;;
    --)
      shift
      targets+=("$@")
      break
      ;;
    -*) refuse "unsupported get option on a shared ghq tree: $1" ;;
    *) targets+=("$1") ;;
  esac
  shift
done

if [ "${#targets[@]}" -eq 0 ]; then
  while IFS= read -r line; do
    [ -n "$line" ] && targets+=("$line")
  done
fi

flags=()
if [ "$lazy" = 1 ]; then flags+=(--lazy); fi
if [ "$update" = 1 ]; then flags+=(--update); fi
if [ "$tags" = 1 ]; then flags+=(--tags); fi

# A directory inside the shared root names the repository that contains it, as
# host/owner/repo; the writer only ever receives that form. A submodule's
# working tree has a .git file, not a directory, so the walk passes it and names
# the superproject, which is what ghq clones. An explicit path outside the root
# is an error; a bare name that happens to exist locally is a ghq target, as it
# is for ghq itself. Any other bare name is refused: the writer would resolve it
# against its own ghq.user, which it does not have.
root_real=$(realpath -m -- "$shared_root")
normalize() {
  local target=$1 dir parent
  if [ ! -d "$target" ]; then
    case "$target" in
      */*) ;;
      *) refuse "name the repository as owner/repo, host/owner/repo, a URL, or a path (for example .)" ;;
    esac
    printf '%s\n' "$target"
    return 0
  fi
  dir=$(realpath -- "$target")
  case "$dir/" in
    "$root_real"/*/) ;;
    *)
      case "$target" in
        . | .. | /* | ./* | ../*)
          refuse "$target is outside the shared ghq root $shared_root"
          ;;
      esac
      printf '%s\n' "$target"
      return 0
      ;;
  esac
  # This runs inside a command substitution, where errexit does not stop a failed
  # dirname, so the walk stops itself when dirname fails or gets no further.
  while [ "$dir" != "$root_real" ] && [ ! -d "$dir/.git" ]; do
    if ! parent=$(dirname -- "$dir") || [ "$parent" = "$dir" ]; then
      refuse "$target is not inside a repository under $shared_root"
    fi
    dir=$parent
  done
  [ "$dir" != "$root_real" ] || refuse "$target is not inside a repository under $shared_root"
  printf '%s\n' "${dir#"$root_real"/}"
}

resolved=()
for target in "${targets[@]}"; do
  resolved+=("$(normalize "$target")") || exit 2
done

rc=0
for target in "${resolved[@]}"; do
  "$client" get "${flags[@]}" "$target" || rc=$?
done
exit "$rc"
