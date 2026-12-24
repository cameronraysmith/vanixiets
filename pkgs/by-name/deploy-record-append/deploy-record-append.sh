# deploy-record-append [--file PATH] '<JSON object>'
#
# Appends the object, given without `ts` and carrying string `host` and
# `kind`, to the deploy record (default /var/log/deploy-record.jsonl, created
# mode 0644) with `ts` added last. The store keeps one row per host and
# timestamp, so every line of a host needs a later `ts` than the line before:
# under an exclusive lock on PATH.lock the helper reads the last line's `ts`
# and stamps the UTC clock at millisecond precision, or that `ts` plus 1 ms
# when the clock is not later (two lines in one millisecond, a clock that
# stepped back). A last line without a readable `ts` imposes no bound.
# fleet-converge-gate holds the same lock from its read of the record to
# comin's acceptance, and while it finishes an interrupted confirmation, so a
# line appended meanwhile waits for it; a wait is said once on stderr.
# Exit 2 on a malformed call, nothing appended.
file=/var/log/deploy-record.jsonl
if [ "$#" -ge 2 ] && [ "$1" = --file ]; then
  file=$2
  shift 2
fi
if [ "$#" -ne 1 ]; then
  echo "usage: deploy-record-append [--file PATH] '<JSON object with string host and kind, without ts>'" >&2
  exit 2
fi
line=$1
if ! jq -e 'type == "object" and (.host | type) == "string" and (.kind | type) == "string" and (has("ts") | not)' \
  <<<"$line" >/dev/null 2>&1; then
  echo "deploy-record-append: not a JSON object with string host and kind and without ts: $line" >&2
  exit 2
fi

if [ ! -e "$file" ]; then
  mkdir -p "$(dirname "$file")"
  touch "$file"
  chmod 0644 "$file"
fi
# package.nix cuts this block out for the caller that holds the lock itself.
exec 9>>"$file.lock"
if ! flock -n -x 9; then
  echo "deploy-record-append: waiting for $file.lock, which another writer or fleet-converge-gate holds" >&2
  flock -x 9
fi
# end of the lock block

now=$(date -u +%s%3N)
stamp=$now
last=$(tail -n 1 "$file" | jq -r '.ts // empty' 2>/dev/null) || last=
if [ -n "$last" ] && previous=$(date -u -d "$last" +%s%3N 2>/dev/null) && [ "$previous" -ge "$now" ]; then
  stamp=$((previous + 1))
fi
ts=$(date -u -d "@$((stamp / 1000)).$(printf '%03d' $((stamp % 1000)))" +%Y-%m-%dT%H:%M:%S.%3NZ)
jq -c --arg ts "$ts" '. + {ts: $ts}' <<<"$line" >>"$file"
