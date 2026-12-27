# test.sh <join-effect-secrets>: exits 1 at the first rule the program breaks.
join=$1
work=$(mktemp -d)
cd "$work"
out=$work/out

fail() {
  echo "FAIL: $*"
  exit 1
}

# refused <words of the message> <file>...: no output, and nothing quoted.
refused() {
  words=$1
  shift
  echo '{"stale": {}}' >"$out"
  if "$join" "$out" "$@" 2>message; then fail "accepted: $words"; fi
  grep -qF -- "$words" message || fail "another message than: $words"
  [ ! -e "$out" ] || fail "left an output: $words"
  if grep -q 'value-' message; then fail "quoted a value: $words"; fi
}

echo '{"a": {"condition": "isDefaultBranch", "data": {"privateKey": "value-a\n"}}}' >a
echo '{"b": {"data": {"privateKey": "value-b"}}}' >b
echo '{"c": {"data": {}}, "a": {"data": {"privateKey": "value-other"}}}' >a-again
echo '{"d": value-d' >cut
echo '["value-e"]' >list
echo '{}' >empty
echo '{"f": {}} {"g": "value-g"}' >two
: >nothing

umask 022
"$join" "$out" a b || fail "refused two good files"
[ "$(jq -cS . "$out")" = '{"a":{"condition":"isDefaultBranch","data":{"privateKey":"value-a\n"}},"b":{"data":{"privateKey":"value-b"}}}' ] || fail "joined otherwise"
[ "$(stat -c %a "$out")" = 600 ] || fail "others may read the output"
"$join" "$out" b || fail "refused one good file"
[ "$(jq -c 'keys' "$out")" = '["b"]' ] || fail "kept an entry of the last run"

refused "more than one file has the entry a" a b a-again
refused "absent is missing or unreadable" a absent
for bad in cut list empty two nothing; do
  refused "$bad is not one JSON object with entries" a "$bad"
done
refused "no file to join"
