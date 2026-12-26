# queue-delivery-probe <request, e.g. "POST /webhook/github"> <out.prom>
#
# journalctl comes from the caller's PATH. The value is 0 when the last seven
# days hold no such answer.
request=$1
out=$2
errors=$(mktemp)
trap 'rm -f -- "$errors"' EXIT

# nginx writes a quote inside a request as \x22, so no request can imitate
# the quoted one.
status=0
line=$(journalctl --quiet --no-pager --unit=nginx.service --since=-7d --reverse --lines=1 \
  --output=short-unix --grep="\] \"$request HTTP/[0-9.]+\" 200 " 2>"$errors") || status=$?
# journalctl exits 1 both without a match and when it cannot read the journal,
# and only then says why.
if [ "$status" -gt 1 ] || [ -s "$errors" ]; then
  cat "$errors" >&2
  echo "queue-delivery-probe: journalctl exited $status" >&2
  exit 1
fi
last=${line%%[. ]*}

{
  echo '# HELP vanixiets_queue_delivery_last_timestamp_seconds When nginx last answered a webhook delivery to the merge queue with 200; 0 when it did not in the last seven days.'
  echo '# TYPE vanixiets_queue_delivery_last_timestamp_seconds gauge'
  echo "vanixiets_queue_delivery_last_timestamp_seconds ${last:-0}"
} >"$out.tmp"
mv -f -- "$out.tmp" "$out"
