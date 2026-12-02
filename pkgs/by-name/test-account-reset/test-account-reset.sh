# test-account-reset app NAME | home
#
# Removes one application's state (flake.testAccountAppResets) or everything
# in the home but a keep-list from a test account (flake.lib.testAccounts).
# Before removing anything it refuses another account or host, a desktop
# session of the account, and in app mode an unknown name or a running
# application of the entry. package.nix sets $records and $resets, JSON files,
# above this text.

usage() {
  echo "usage: test-account-reset app NAME | home" >&2
}

refuse() {
  echo "test-account-reset: $*; nothing was removed" >&2
  exit 1
}

case "${1-}" in
app)
  [[ $# -eq 2 ]] || {
    usage
    exit 2
  }
  mode=app
  name=$2
  ;;
home)
  [[ $# -eq 1 ]] || {
    usage
    exit 2
  }
  mode=home
  ;;
*)
  usage
  exit 2
  ;;
esac

account=$(/usr/bin/id -un)
uid=$(/usr/bin/id -u)
host=$(/usr/sbin/scutil --get LocalHostName)
if ! jq -e --arg a "$account" --argjson u "$uid" --arg h "$host" \
  'any(.[]; .account == $a and .uid == $u and .host == $h)' "$records" >/dev/null; then
  refuse "$account (uid $uid) is no test account of $host; the test accounts are: $(jq -r 'map("\(.account) (uid \(.uid)) on \(.host)") | join(", ")' "$records")"
fi
home=/Users/$account

console_owner=$(/usr/bin/stat -f %Su /dev/console)
if [[ $console_owner == "$account" ]]; then
  refuse "$account is logged in at the console; log it out first"
fi
if /bin/launchctl print "gui/$uid" >/dev/null 2>&1; then
  refuse "$account has a desktop session (launchctl gui/$uid), in front or switched away from; log it out first"
fi

if [[ $mode == app ]]; then
  if ! jq -e --arg n "$name" 'has($n)' "$resets" >/dev/null; then
    refuse "no reset entry for $name; the applications that can be reset are: $(jq -r 'keys | join(", ")' "$resets")"
  fi
  entry=$(jq -c --arg n "$name" '.[$n]' "$resets")

  # A process of the entry under the account: one running from an appPaths
  # bundle, one whose command line names a bundle id, or one running from a
  # bundle Spotlight finds for a bundle id. A process outside a desktop
  # session passes the logout checks above, so a failed Spotlight search
  # refuses rather than counting as no process.
  running_from() {
    /usr/bin/pgrep -u "$uid" -f "$1/Contents/MacOS/" >/dev/null 2>&1
  }
  while IFS= read -r app; do
    if running_from "$app"; then
      refuse "$app runs under $account; quit it first"
    fi
  done < <(jq -r '.appPaths[]' <<<"$entry")
  while IFS= read -r bundle; do
    if /usr/bin/pgrep -u "$uid" -f "$bundle" >/dev/null 2>&1; then
      refuse "$bundle runs under $account; quit it first"
    fi
    if ! found=$(/usr/bin/mdfind "kMDItemCFBundleIdentifier == '$bundle'" 2>/dev/null); then
      refuse "Spotlight could not search for $bundle, so whether it runs under $account is unknown"
    fi
    while IFS= read -r app; do
      if [[ -n $app ]] && running_from "$app"; then
        refuse "$app ($bundle) runs under $account; quit it first"
      fi
    done <<<"$found"
  done < <(jq -r '.bundleIds[]' <<<"$entry")

  # Every path's parent must resolve to the home or below it, so a symlinked
  # folder in the home cannot lead a removal outside it. Paths are read
  # NUL-separated, so no character in one splits it.
  home_real=$(realpath -m -- "$home")
  paths=()
  while IFS= read -r -d '' path; do
    parent=$(realpath -m -- "$(dirname -- "$home/$path")")
    if [[ $parent != "$home_real" && $parent != "$home_real"/* ]]; then
      refuse "the parent of $home/$path resolves to $parent, outside $home"
    fi
    paths+=("$path")
  done < <(jq -j '.paths[] | (., "\u0000")' <<<"$entry")

  while IFS= read -r domain; do
    if /usr/bin/defaults delete "$domain" 2>/dev/null; then
      echo "removed preferences $domain"
    fi
  done < <(jq -r '.domains[]' <<<"$entry")

  for path in "${paths[@]}"; do
    if [[ -e $home/$path || -L $home/$path ]]; then
      /bin/rm -rf -- "${home:?}/$path"
      echo "removed $home/$path"
    fi
  done

  while IFS= read -r service; do
    if /usr/bin/security find-generic-password -s "$service" >/dev/null 2>&1; then
      if ! /usr/bin/security show-keychain-info login.keychain >/dev/null 2>&1; then
        echo "the login keychain is locked; type $account's password to unlock it"
        /usr/bin/security unlock-keychain login.keychain
      fi
      while /usr/bin/security find-generic-password -s "$service" >/dev/null 2>&1; do
        /usr/bin/security delete-generic-password -s "$service" >/dev/null
        echo "removed keychain item $service"
      done
    fi
  done < <(jq -r '.keychainServices[]' <<<"$entry")

  hotkeys=$(mktemp)
  trap 'rm -f "$hotkeys"' EXIT
  while IFS= read -r key; do
    /usr/bin/defaults export com.apple.symbolichotkeys "$hotkeys"
    if /usr/bin/plutil -extract "AppleSymbolicHotKeys.$key" raw "$hotkeys" >/dev/null 2>&1; then
      /usr/bin/plutil -remove "AppleSymbolicHotKeys.$key" "$hotkeys"
      /usr/bin/defaults import com.apple.symbolichotkeys "$hotkeys"
      echo "removed symbolic hotkey $key"
    fi
  done < <(jq -r '.symbolicHotKeys[]' <<<"$entry")

  while IFS= read -r bundle; do
    /usr/bin/tccutil reset All "$bundle"
    echo "reset privacy grants of $bundle"
  done < <(jq -r '.bundleIds[]' <<<"$entry")
  exit 0
fi

# home mode: everything but the keep-list goes; the folders macOS creates for
# a new account come back empty.
keep=(.ssh/id_ed25519 .ssh/id_ed25519.pub .config/sops/age/keys.txt .CFUserTextEncoding)
refused=()

kept() {
  local k
  for k in "${keep[@]}"; do
    [[ $1 == "$k" ]] && return 0
  done
  return 1
}

holds_kept() {
  local k
  for k in "${keep[@]}"; do
    [[ $k == "$1"/* ]] && return 0
  done
  return 1
}

prune() {
  local rel=$1 entry relative
  shopt -s dotglob nullglob
  for entry in "$home${rel:+/$rel}"/*; do
    relative=${entry#"$home"/}
    if kept "$relative"; then
      continue
    elif [[ -d $entry && ! -L $entry ]] && holds_kept "$relative"; then
      prune "$relative"
    else
      /bin/rm -rf -- "$entry" 2>/dev/null || true
      if [[ -e $entry || -L $entry ]]; then
        refused+=("$entry")
      fi
    fi
  done
}

prune ""
for folder in Desktop Documents Downloads Library Movies Music Pictures; do
  mkdir -p "$home/$folder"
  chmod 0700 "$home/$folder"
done
mkdir -p "$home/Public"
chmod 0755 "$home/Public"
/usr/bin/tccutil reset All
echo "emptied $home except ${keep[*]}; reset its privacy grants"

if ((${#refused[@]})); then
  echo "test-account-reset: macOS refused to remove these; remove them by hand:" >&2
  printf '  %s\n' "${refused[@]}" >&2
  exit 1
fi
