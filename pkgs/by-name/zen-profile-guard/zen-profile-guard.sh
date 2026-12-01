# zen-profile-guard CONFIG_ROOT PROFILE_PATH
#
# Exits 0 when a section of CONFIG_ROOT/installs.ini opens
# Profiles/PROFILE_PATH, and 1, printing every install's Default=, when none
# does. Without installs.ini (an account that has never launched Zen) it warns
# and exits 0. It reads installs.ini only and writes nothing.

if (($# != 2)); then
  echo "usage: zen-profile-guard CONFIG_ROOT PROFILE_PATH" >&2
  exit 2
fi

root=$1
path=$2
ini="$root/installs.ini"

if [[ ! -e $ini ]]; then
  echo "zen-profile-guard: $ini is absent; launch Zen once, then record the profile it creates" >&2
  exit 0
fi

if grep -Fxq "Default=Profiles/$path" "$ini"; then
  exit 0
fi

echo "zen-profile-guard: no install in $ini opens Profiles/$path; its installs open:" >&2
grep '^Default=' "$ini" >&2 || true
exit 1
