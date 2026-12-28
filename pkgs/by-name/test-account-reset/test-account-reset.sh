# test-account-reset app NAME | home
#
# Removes from a test account (flake.lib.testAccounts) one application's state
# (flake.testAccountAppResets) or everything in the home but a keep-list.
# Before that it refuses another account or host, a desktop session, and in
# app mode an unknown name, a running application or a path in a protected
# location. It never runs tccutil, whose reset reaches every account's privacy
# grants. package.nix sets $records and $resets, JSON files, above this text.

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

# Locations of the home where a read, creation or removal by a process
# without Full Disk Access asks the account's consent in a privacy (TCC)
# prompt, which needs a desktop session of the account to answer. The TCC
# services concerned are SystemPolicy{Desktop,Documents,Downloads}Folder,
# FileProviderDomain (iCloud Drive and other cloud storage),
# SystemPolicyAppData (application and group containers), AddressBook,
# Calendar, Photos and MediaLibrary. Only the libraries inside Movies, Music
# and Pictures prompt; those folders are guarded whole because a library's name
# and place in them are the user's choice, so no fixed path finds every one.
# Each entry is a path and why.
guarded=(
  Desktop "the Desktop folder"
  Documents "the Documents folder"
  Downloads "the Downloads folder"
  Movies "may hold the TV app's media library"
  Music "may hold the Music app's media library"
  Pictures "may hold the Photos library"
  "Library/Application Support/AddressBook" "contacts"
  Library/Calendars "calendars"
  Library/CloudStorage "cloud storage providers"
  Library/Containers "other applications' data containers"
  "Library/Group Containers" "application group containers"
  "Library/Mobile Documents" "iCloud Drive"
  Library/Photos "the Photos library"
)
# Locations macOS opens only to a process with Full Disk Access, refusing any
# other without a prompt. Every account that has logged in holds
# com.apple.TCC, so removing these would fail every whole-home reset.
full_disk=(
  .Trash "the Trash, which needs Full Disk Access"
  Library/Mail "Mail, which needs Full Disk Access"
  Library/Messages "Messages, which needs Full Disk Access"
  Library/Safari "Safari, which needs Full Disk Access"
  "Library/Application Support/com.apple.TCC" "the account's privacy grants, which need Full Disk Access"
)

# protecting REL: the protected location, guarded or Full Disk Access-only,
# that REL is or lies below, as "PATH (WHY)"; fails when there is none. Names
# compare case-insensitively, as APFS does.
protecting() {
  local rel=${1,,} i g
  local all=("${guarded[@]}" "${full_disk[@]}")
  for ((i = 0; i < ${#all[@]}; i += 2)); do
    g=${all[i],,}
    if [[ $rel == "$g" || $rel == "$g"/* ]]; then
      echo "$home/${all[i]} (${all[i + 1]})"
      return 0
    fi
  done
  return 1
}

# protected_below REL: the first protected location below REL, as
# "PATH (WHY)"; fails when there is none.
protected_below() {
  local rel=${1,,} i
  local all=("${guarded[@]}" "${full_disk[@]}")
  for ((i = 0; i < ${#all[@]}; i += 2)); do
    if [[ ${all[i],,} == "$rel"/* ]]; then
      echo "$home/${all[i]} (${all[i + 1]})"
      return 0
    fi
  done
  return 1
}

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

  # A path that is, lies in or holds a protected location is refused by its
  # name. Every path's parent must then resolve to the home or below it, so a
  # symlinked folder in the home cannot lead a removal outside it or into a
  # protected location. Resolving may stat a protected folder itself, which
  # reads nothing in it. Paths are read NUL-separated, so no character in one
  # splits it.
  home_real=$(realpath -m -- "$home")
  paths=()
  while IFS= read -r -d '' path; do
    if location=$(protecting "$path") || location=$(protected_below "$path"); then
      refuse "$home/$path touches $location, which macOS opens only after a privacy prompt or with Full Disk Access"
    fi
    parent=$(realpath -m -- "$(dirname -- "$home/$path")")
    if [[ $parent != "$home_real" && $parent != "$home_real"/* ]]; then
      refuse "the parent of $home/$path resolves to $parent, outside $home"
    fi
    resolved=$parent/$(basename -- "$path")
    if location=$(protecting "${resolved#"$home_real"/}") || location=$(protected_below "${resolved#"$home_real"/}"); then
      refuse "$home/$path resolves into $location, which macOS opens only after a privacy prompt or with Full Disk Access"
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
  exit 0
fi

# home mode: everything but the keep-list and the protected locations goes.
# macOS's stock `group:everyone deny delete` ACL (on Library, Public and stock
# folders in them such as Library/Caches or Public/Drop Box) stops a folder
# from being removed, but not what is in it, so such a folder is emptied in
# place. Library and Public come back if missing, a Public without the ACL as
# a plain folder without Drop Box. A folder that is still there after `rm` and
# whose listing fails with "Operation not permitted" is left and listed, as
# happens for a data vault, a System Integrity Protection location or a
# privacy location outside the lists. A folder still there that can be listed
# is cleared entry by entry, and is refused only if it stays though nothing is
# left in it. Any other entry still there is refused.
keep=(.ssh/id_ed25519 .ssh/id_ed25519.pub .config/sops/age/keys.txt .CFUserTextEncoding)
left=()
sealed=()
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

deny_delete() {
  [[ $(/bin/ls -lde -- "$1" 2>/dev/null) == *"group:everyone deny delete"* ]]
}

# A protected location is matched by its name before anything stats it.
prune() {
  local rel=$1 entry relative location listing
  shopt -s dotglob nullglob
  for entry in "$home${rel:+/$rel}"/*; do
    relative=${entry#"$home"/}
    if kept "$relative"; then
      continue
    elif location=$(protecting "$relative"); then
      left+=("$location")
    elif [[ -d $entry && ! -L $entry ]] &&
      { holds_kept "$relative" || protected_below "$relative" >/dev/null || deny_delete "$entry"; }; then
      prune "$relative"
    else
      /bin/rm -rf -- "$entry" 2>/dev/null || true
      if [[ ! -e $entry && ! -L $entry ]]; then
        continue
      elif [[ -L $entry || ! -d $entry ]]; then
        refused+=("$entry")
      elif ! listing=$(LC_ALL=C /bin/ls -A -- "$entry" 2>&1 >/dev/null); then
        if [[ $listing == *"Operation not permitted"* ]]; then
          sealed+=("$entry")
        else
          refused+=("$entry")
        fi
      else
        # What is left inside is classified entry by entry; the folder itself
        # is refused only when it stays though nothing is left in it.
        prune "$relative"
        if [[ -z $(/bin/ls -A -- "$entry" 2>/dev/null) ]]; then
          refused+=("$entry")
        fi
      fi
    fi
  done
}

prune ""
mkdir -p "$home/Library" "$home/Public"
chmod 0700 "$home/Library"
chmod 0755 "$home/Public"
echo "emptied $home except ${keep[*]} and the protected locations; privacy grants are left as they are"
if ((${#left[@]})); then
  echo "left as they are, since macOS opens them only after a privacy prompt, which needs a desktop session of $account, or with Full Disk Access:"
  printf '  %s\n' "${left[@]}"
fi
if ((${#sealed[@]})); then
  echo "left as they are, since macOS refuses to list them, even to their owner (data vaults, System Integrity Protection, or a privacy location outside the lists):"
  printf '  %s\n' "${sealed[@]}"
fi

if ((${#refused[@]})); then
  echo "test-account-reset: macOS refused to remove these; they remain:" >&2
  printf '  %s\n' "${refused[@]}" >&2
  exit 1
fi
