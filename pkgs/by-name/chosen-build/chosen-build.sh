# Usage: see package.nix. A build's name is the SHA-256 of its store path.
store=${CHOSEN_BUILD_STORE:-/nix/store}

stop() {
  echo "chosen-build: $1" >&2
  exit 1
}

# The store path that holds what $1 leads to.
path_of() {
  local real
  real=$(realpath -e -- "$1" 2>/dev/null) || return 1
  [[ $real == "$store"/* ]] || return 1
  real=${real#"$store"/}
  printf '%s/%s' "$store" "${real%%/*}"
}

# The name of the store path $1.
sum_of() {
  local sum
  sum=$(printf %s "$1" | sha256sum)
  printf %s "${sum%% *}"
}

name_of() {
  local path
  path=$(path_of "$1") || return 1
  sum_of "$path"
}

# Sets the link $1 to the store path $2, in one step. Whoever has a name for a
# build gives the very path that the name is of, since a link can move meanwhile.
point() {
  rm -f -- "$1.new" && ln -s -- "$2" "$1.new" && mv -T -- "$1.new" "$1"
}

# Makes the folder $1, which the program's own user has to enter: it starts the
# program through a link there, and needs no list of the others. A unit's umask
# would shut that user out.
enterable() { mkdir -p -- "$1" && chmod 0711 -- "$1"; }

keep() {
  local roots=$1 program=$2 path name old
  enterable "$roots" || stop "the folder $roots could not be made"
  path=$(path_of "$program") || stop "$program leads to no build"
  name=$(sum_of "$path")
  point "$roots/$name" "$path" || stop "the build $name could not be kept"
  touch -h -- "$roots/$name"
  # Sorted by when each ran last.
  find "$roots" -maxdepth 1 -type l -regextype posix-extended -regex '.*/[0-9a-f]{64}' -printf '%T@ %p\n' |
    sort -rn | tail -n "+$((kept + 1))" | cut -d ' ' -f 2- |
    while IFS= read -r old; do rm -- "$old"; done
}

# The store path with the name $1 that one of the candidates leads to.
found() {
  local wanted=$1 candidate path
  shift
  for candidate; do
    if path=$(path_of "$candidate") && [ "$(sum_of "$path")" = "$wanted" ]; then
      printf %s "$path"
      return
    fi
  done
  return 1
}

# Whether the build $1 can read the database, which nothing has open. It gets a
# copy in a folder of the database's owner, since it may change what it reads.
readable() {
  local path=$1 database=$2 copies=$3 work file status=0
  [ -n "${CHOSEN_BUILD_READS-}" ] && [ -e "$database" ] || return 0
  rm -rf -- "$copies".reads-*
  work=$(mktemp -d -- "$copies.reads-XXXXXX") || return 1
  for file in "$database" "$database-wal"; do
    [ ! -e "$file" ] || cp -a -- "$file" "$work/" || status=1
  done
  chown --reference="$database" -- "$work" || status=1
  [ "$status" != 0 ] || "$CHOSEN_BUILD_READS" "$path" "$work" || status=1
  rm -rf -- "$work"
  return "$status"
}

# Copies the database, which nothing has open, beside those of earlier changes.
set_aside() {
  local database=$1 copies=$2 wanted=$3 copy file old
  [ -e "$database" ] || return 0
  # A second change to the same build within a second would find its name taken.
  while copy=$copies/$(date -u +%Y%m%dT%H%M%S)-before-${wanted:0:12} && [ -e "$copy" ]; do
    sleep 1
  done
  rm -rf -- "$copy.new" && mkdir -p -- "$copy.new" || return 1
  for file in "$database" "$database-wal"; do
    [ ! -e "$file" ] || cp -a -- "$file" "$copy.new/" || return 1
  done
  sync -f "$copy.new" && mv -T -- "$copy.new" "$copy" || return 1
  find "$copies" -mindepth 1 -maxdepth 1 -type d -name '*-before-*' | sort -r |
    tail -n "+$((kept + 1))" |
    while IFS= read -r old; do rm -rf -- "$old"; done
}

# Whether the host starts from a system whose unit asks for the build $1. A
# release that is taken back would otherwise leave data that the build before
# refuses.
accepted() {
  local system
  [ -n "${CHOSEN_BUILD_START_UP-}" ] || return 0
  system=$(cat -- "$CHOSEN_BUILD_START_UP" 2>/dev/null) || return 1
  grep -qF -- "$1" "$system/etc/systemd/system/$CHOSEN_BUILD_UNIT" 2>/dev/null
}

change() {
  local link=$1 wanted=$2 database=$3 copies=$4 path
  shift 4
  if ! path=$(found "$wanted" "$@"); then
    echo "chosen-build: the build $wanted is not on this machine" >&2
    return 1
  fi
  if ! accepted "$wanted"; then
    echo "chosen-build: the build $wanted waits until the host starts from its release" >&2
    return 1
  fi
  if ! readable "$path" "$database" "$copies"; then
    echo "chosen-build: the build $wanted cannot read the data, so the build does not change" >&2
    return 1
  fi
  if ! set_aside "$database" "$copies" "$wanted"; then
    echo "chosen-build: the data could not be copied, so the build does not change" >&2
    return 1
  fi
  point "$link" "$path"
}

choose() {
  local link=$1 wanted=$2 program=$3
  [[ $wanted =~ ^[0-9a-f]{64}$ ]] || stop "'$wanted' is no SHA-256"
  enterable "$(dirname -- "$link")" || stop "the folder of $link could not be made"
  if [ "$(name_of "$link")" = "$wanted" ] || change "$link" "$wanted" "${@:4}"; then
    echo "chosen-build: starts the build $wanted"
  elif [ -x "$link/$program" ]; then
    echo "chosen-build: goes on with the build $(name_of "$link")" >&2
  else
    stop "there is no build to start"
  fi
}

kept=10
command=${1-}
[ "$#" = 0 ] || shift
case "$command:$#" in
keep:2) keep "$@" ;;
name:1) name_of "$1" || stop "$1 leads to no build" ;;
choose:[6-9]) choose "$@" ;;
accepted:1) accepted "$1" ;;
*) stop "usage: chosen-build keep <roots> <program> | name <program> | accepted <name> | choose <link> <name> <program in the build> <database> <copies> <candidate>..." ;;
esac
