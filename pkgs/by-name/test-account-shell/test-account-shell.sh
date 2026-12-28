# test-account-shell [--report | -c COMMAND]
#
# A shell for a test account (flake.lib.testAccounts) under a cleared
# environment with macOS's own PATH and the upstream Nix installer's profile
# script, sourced by a zsh -f, in place of the global zsh start-up files. The
# zsh -d that this zsh -f then starts runs the account's own start-up files
# once. --report prints every flake.lib.testAccountConfounders entry with its
# probe's output.
# package.nix sets $records and $confounders, JSON files, above this text.

usage() {
  echo "usage: test-account-shell [--report | -c COMMAND]" >&2
}

mode="shell"
command_line=
case "${1-}" in
"") ;;
--report) mode="report" ;;
-c)
  [[ $# -eq 2 ]] || {
    usage
    exit 2
  }
  mode="command"
  command_line=$2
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
  echo "test-account-shell: $account (uid $uid) is no test account of $host; the test accounts are: $(jq -r 'map("\(.account) (uid \(.uid)) on \(.host)") | join(", ")' "$records")" >&2
  exit 1
fi

profile=/nix/var/nix/profiles/default
daemon_script=$profile/etc/profile.d/nix-daemon.sh
bundle=$profile/etc/ssl/certs/ca-bundle.crt
for file in "$daemon_script" "$bundle"; do
  if [[ ! -r $file ]]; then
    echo "test-account-shell: $file is missing; Nix's default profile no longer holds the upstream installer's files, so there is no borrowed-Mac Nix setup to start from" >&2
    exit 1
  fi
done

# macOS's /etc/paths followed by its own /etc/paths.d entries.
stock_path=
for file in /etc/paths /etc/paths.d/10-cryptex /etc/paths.d/10-pmk-global; do
  [[ -r $file ]] || continue
  while IFS= read -r dir || [[ -n $dir ]]; do
    [[ -n $dir ]] || continue
    stock_path=${stock_path:+$stock_path:}$dir
  done <"$file"
done

environment=(
  HOME="/Users/$account"
  USER="$account"
  LOGNAME="$account"
  SHELL=/bin/zsh
  TERM="${TERM:-xterm-256color}"
  LANG="${LANG:-en_US.UTF-8}"
  TMPDIR="${TMPDIR:-/tmp}"
  PATH="$stock_path"
  NIX_SSL_CERT_FILE="$bundle"
)

case $mode in
shell)
  # shellcheck disable=SC2016 # expanded by the zsh it starts
  exec /usr/bin/env -i "${environment[@]}" /bin/zsh -f -c '. "$1"; exec /bin/zsh -d -i' zsh "$daemon_script"
  ;;
command)
  # shellcheck disable=SC2016 # expanded by the zsh it starts
  exec /usr/bin/env -i "${environment[@]}" /bin/zsh -f -c '. "$1"; exec /bin/zsh -d -c "$2"' zsh "$daemon_script" "$command_line"
  ;;
report)
  echo "test-account-shell report: $account (uid $uid) on $host, $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  while IFS= read -r row; do
    name=$(jq -r .name <<<"$row")
    handling=$(jq -r .handling <<<"$row")
    source=$(jq -r .source <<<"$row")
    probe=$(jq -r '.probe // empty' <<<"$row")
    echo
    echo "[$handling] $name"
    echo "  source: $source"
    if [[ -n $probe ]]; then
      echo "  probe: $probe"
      # shellcheck disable=SC2016 # expanded by the zsh it starts
      /usr/bin/env -i "${environment[@]}" /bin/zsh -f -c '. "$1"; exec /bin/zsh -d -c "$2"' zsh "$daemon_script" "$probe" 2>&1 |
        sed 's/^/    /' || echo "    (the probe failed)"
    fi
  done < <(jq -c '.[]' "$confounders")
  ;;
esac
