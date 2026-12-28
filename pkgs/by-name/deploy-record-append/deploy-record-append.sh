# deploy-record-append [--file PATH] '<JSON object>'
#
# Appends the object, given without `ts` and carrying string `kind` and a
# `host` of the form host-form.nix gives, to the deploy record (default /var/log/deploy-record.jsonl, created
# mode 0644) with `ts` added last. The store keeps one row per host and
# timestamp, so every line of a host needs a later `ts` than the line before:
# under an exclusive lock on PATH.lock the helper reads the last line's `ts`
# and stamps the UTC clock at millisecond precision, or that `ts` plus 1 ms
# when the clock is not later (two lines in one millisecond, a clock that
# stepped back). A last line without a readable `ts` imposes no bound.
# fleet-converge-gate holds the same lock from its read of the record to
# comin's acceptance, and while it finishes an interrupted confirmation, so a
# line appended meanwhile waits for it; a wait is said once on stderr.
# What a hold and its release carry comes back in messages, and the hold's id in
# commands a person is asked to paste as root. So an id is 12 hexadecimal
# digits, as every program here makes it, `by` and `session` are names, and no
# other value of those lines holds a quote, a control character or anything
# else a shell reads. Values of other kinds, as a rejection's reason, are free.
# Exit 2 on a malformed call, nothing appended.
file=/var/log/deploy-record.jsonl
if [ "$#" -ge 2 ] && [ "$1" = --file ]; then
  file=$2
  shift 2
fi
if [ "$#" -ne 1 ]; then
  echo "usage: deploy-record-append [--file PATH] '<JSON object with host and kind, without ts>'" >&2
  exit 2
fi
line=$1
# shellcheck disable=SC2016
if ! jq -se --arg host "$hostForm" '
  def form($form): type == "string" and test("\\A(?:" + $form + ")\\z");
  def id: form("[0-9a-f]{12}");
  def name: form("[A-Za-z0-9 ._@+-]{1,128}");
  def plain: type == "boolean" or form("[A-Za-z0-9 ._@+:,/?=-]{1,255}");
  length == 1 and (.[0]
    | type == "object" and (.kind | type) == "string" and (has("ts") | not)
      and (.host | form($host))
      and (if .kind == "hold" then .hold | id else has("hold") | not end)
      and (if .kind == "release" then .release | id else has("release") | not end)
      and (if .kind == "hold" or .kind == "release"
           then (.by | name) and ((has("session") | not) or (.session | name)) and all(del(.hold, .release)[]; plain)
           else true end))' <<<"$line" >/dev/null 2>&1; then
  printf 'deploy-record-append: not one JSON object of the form the deploy programs write, without ts: %q\n' "$line" >&2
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
