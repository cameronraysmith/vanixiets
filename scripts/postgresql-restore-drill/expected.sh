#!/usr/bin/env bash
# expected.sh DIR
# Records what magnetite's dump files of the last night hold: per table the
# row count and a checksum, per file its SHA-256. For the comparison only; the
# restore uses nothing from it. Read-only on magnetite: it reads the seven
# files in /var/backup/postgresql-nightly at low priority, writes no file
# there and never contacts PostgreSQL.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
directory=${1:?usage: expected.sh DIR}
new=$(mktemp "$directory/.new.XXXXXX")
trap 'rm -f "$new"' EXIT
ssh -o ConnectTimeout=15 cameron@magnetite.vanixiets.internal \
  'sudo nice -n 19 "$(command -v python3)" -B - dump /var/backup/postgresql-nightly' \
  <"$here/tables.py" >"$new"
night=$(sed -n 's/^ "night": "\(....-..-..\).*/\1/p' "$new")
[[ -n $night ]] || { echo "magnetite's answer names no night" >&2; exit 1; }
mv "$new" "$directory/$night.json"
echo "recorded the night of $night (UTC) in $directory/$night.json"
