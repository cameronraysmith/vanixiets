# test.sh <join-effect-secrets>: exits 1 at the first rule the program breaks.
join=$1
work=$(mktemp -d)
cd "$work"
out=$work/out

fail() {
  echo "FAIL: $*"
  exit 1
}

# refused <words of the message> <exceptions> <file>...: no output, and nothing
# quoted.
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

echo '{"h": "value-h"}' >bare
echo '{"i": {"condition": null, "data": {"privateKey": "value-i"}}}' >null
echo '{"j": {"condition": {"isBranch": "x"}, "data": {"privateKey": "value-j"}}}' >branch
echo '{"k": {"condition": false, "data": {"privateKey": "value-k"}}}' >false

echo '{}' >none
echo '{"b": {"condition": true, "reason": "r"}, "j": {"condition": {"isBranch": "x"}, "reason": "r"}}' >two-exceptions
echo '{"b": {"condition": true}}' >no-reason
echo '{"b": {"reason": "r"}}' >no-condition
echo '{"b": {"condition": true, "reason": ""}}' >empty-reason
echo '{"a": {"condition": true, "reason": "r"}}' >exception-for-a
echo '{"nowhere": {"condition": true, "reason": "r"}, "b": {"condition": true, "reason": "r"}}' >unused

umask 022
"$join" "$out" none a b null || fail "refused good files"
[ "$(jq -cS . "$out")" = '{"a":{"condition":"isDefaultBranch","data":{"privateKey":"value-a\n"}},"b":{"condition":"isDefaultBranch","data":{"privateKey":"value-b"}},"i":{"condition":"isDefaultBranch","data":{"privateKey":"value-i"}}}' ] || fail "joined otherwise"
[ "$(stat -c %a "$out")" = 600 ] || fail "others may read the output"
"$join" "$out" none b || fail "refused one good file"
[ "$(jq -c 'keys' "$out")" = '["b"]' ] || fail "kept an entry of the last run"
"$join" "$out" two-exceptions a b branch || fail "refused two exceptions"
[ "$(jq -c 'map_values(.condition)' "$out")" = '{"a":"isDefaultBranch","b":true,"j":{"isBranch":"x"}}' ] || fail "gave other conditions than the exceptions say"

refused "more than one file has the entry a" none a b a-again
refused "absent is missing or unreadable" none a absent
for bad in cut list empty two nothing; do
  refused "$bad is not one JSON object with entries" none a "$bad"
done
refused "no file to join" none
refused "no JSON object is the entry h" none a bare
refused "unused names what no file has: nowhere" unused a b
refused "another condition than expected has the entry j" none a branch
refused "another condition than expected has the entry k" none a false
refused "another condition than expected has the entry a" exception-for-a a b
for bad in absent cut list two nothing no-reason no-condition empty-reason; do
  refused "$bad does not give each exception a condition and a reason" "$bad" a b
done
