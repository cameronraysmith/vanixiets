# machine-key-guard: compare a darwin host's installed clan machine key with the
# public key the repository records for it.
#
# Usage: machine-key-guard <host> <expected-public-key> [--dry]
# Exit 0 when the installed key file holds one identity whose public key equals
# the expected one, or two of which the first is post-quantum and has the
# expected public key. Exit 1 otherwise (with a message naming the command that
# installs the key on that host). Prints public keys only.
# MACHINE_KEY_FILE overrides the key path (default /var/lib/sops-nix/key.txt).
#
# clan's upload creates /var/lib/sops-nix root-only (0700), so an unprivileged
# user cannot even tell whether the key file exists. When the file is not
# readable, existence and the public key are both decided as root through sudo.
# A dry run uses `sudo -n` so it never blocks on a password prompt; a real
# activation uses plain sudo, which may prompt (nh prompts in the same run).
# If sudo cannot run, the check fails closed and says so.

host=$1
expected=$2
dry=0
[ "${3:-}" = "--dry" ] && dry=1
key_file="${MACHINE_KEY_FILE:-/var/lib/sops-nix/key.txt}"
age_keygen=$(command -v age-keygen)

actual=""
if [ -r "$key_file" ]; then
  actual=$("$age_keygen" -y "$key_file" 2>/dev/null || true)
  found="${actual:-present but unreadable (age-keygen -y failed)}"
else
  if [ "$dry" -eq 1 ]; then
    sudo_cmd=(sudo -n)
  else
    sudo_cmd=(sudo)
  fi
  if "${sudo_cmd[@]}" true 2>/dev/null; then
    if "${sudo_cmd[@]}" test -e "$key_file"; then
      actual=$("${sudo_cmd[@]}" "$age_keygen" -y "$key_file" 2>/dev/null || true)
      found="${actual:-present but unreadable (age-keygen -y as root failed)}"
    else
      found="missing"
    fi
  else
    found="not checked: '${sudo_cmd[*]}' failed, so the root-only key file could not be inspected"
  fi
fi

# A key file may hold the machine's post-quantum key followed by the key it
# replaced, which a rollback to a generation encrypted to that earlier key
# still needs. No other second identity passes.
if [ -n "$actual" ]; then
  mapfile -t identities <<<"$actual"
  if [ "$actual" = "$expected" ]; then
    exit 0
  elif [ "${#identities[@]}" -eq 2 ] && [ "${identities[0]}" = "$expected" ] && [[ $expected == age1pq1* ]]; then
    exit 0
  fi
fi

cat >&2 <<EOF
Machine key check failed for $host ($key_file):
  expected: $expected (sops/machines/$host/key.json)
  found:    $found
sops-nix cannot install this host's secrets without it.
EOF
# The fleet deployer's deploy uploads no machine key, so a person with a root
# key installs it. stibnite cannot reach itself over SSH, so it installs the
# key from a local directory; every other Mac takes it from the hand deploy,
# which uploads it, or from such a directory copied to the host.
# with-root-key allows no --flake here, so a flake in a folder of a larger
# repository, which clan would not find, is named through CLAN_DIR.
if [ "$host" = stibnite ]; then
  cat >&2 <<'EOF'
Install it with a root key, in a checkout of the repository:
  dir=$(mktemp -d)
  with-root-key clan vars upload stibnite --directory "$dir"
  sudo install -d -m 700 -o root -g wheel /var/lib/sops-nix
  sudo install -m 600 -o root -g wheel "$dir/key.txt" /var/lib/sops-nix/key.txt
  rm -rf "$dir"
Where the flake is a folder of a larger git repository, begin in that folder of
a fresh clone with:
  export CLAN_DIR="path:$PWD"
EOF
else
  cat >&2 <<EOF
Install it with a root key, from a checkout of the repository: the hand deploy
  just host update-ask $host
uploads it; or
  dir=\$(mktemp -d)
  with-root-key clan vars upload $host --directory "\$dir"
and install "\$dir/key.txt" on $host as root at /var/lib/sops-nix/key.txt
(mode 600, in a directory of mode 700), then rm -rf "\$dir".
Where the flake is a folder of a larger git repository, begin in that folder of
a fresh clone with:
  export CLAN_DIR="path:\$PWD"
EOF
fi
exit 1
