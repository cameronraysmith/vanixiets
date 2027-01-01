# test.sh <join-effect-secrets>: exits 1 at the first rule the program breaks.
join=$1
work=$(mktemp -d)
cd "$work"
out=$work/out

fail() {
  echo "FAIL: $*"
  exit 1
}

# refused <words of the message> <exceptions> <names> <file>...: no output, and
# nothing quoted.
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
"$join" "$out" none none a b null || fail "refused good files"
[ "$(jq -cS . "$out")" = '{"a":{"condition":"isDefaultBranch","data":{"privateKey":"value-a\n"}},"b":{"condition":"isDefaultBranch","data":{"privateKey":"value-b"}},"i":{"condition":"isDefaultBranch","data":{"privateKey":"value-i"}}}' ] || fail "joined otherwise"
[ "$(stat -c %a "$out")" = 600 ] || fail "others may read the output"
"$join" "$out" none none b || fail "refused one good file"
[ "$(jq -c 'keys' "$out")" = '["b"]' ] || fail "kept an entry of the last run"
"$join" "$out" two-exceptions none a b branch || fail "refused two exceptions"
[ "$(jq -c 'map_values(.condition)' "$out")" = '{"a":"isDefaultBranch","b":true,"j":{"isBranch":"x"}}' ] || fail "gave other conditions than the exceptions say"

echo '{"a": "z"}' >a-as-z
echo '{"a": "b"}' >a-as-b
echo '{"nowhere": "z", "a": "y"}' >name-unused
echo '{"a": 1}' >name-number
echo '{"a": ""}' >name-empty
echo '{"z": {"condition": true, "reason": "r"}}' >exception-for-z

"$join" "$out" none a-as-z a b || fail "refused a new name"
[ "$(jq -cS . "$out")" = '{"b":{"condition":"isDefaultBranch","data":{"privateKey":"value-b"}},"z":{"condition":"isDefaultBranch","data":{"privateKey":"value-a\n"}}}' ] || fail "named otherwise"

refused "more than one entry would be a" none none a b a-again
refused "more than one entry would be b" none a-as-b a b
refused "name-unused lists entries that no file has: nowhere" none name-unused a b
refused "these entries have another condition than expected: z" exception-for-z a-as-z a b
for bad in absent cut list two nothing name-number name-empty; do
  refused "$bad does not give each entry a name" none "$bad" a b
done
refused "absent is missing or unreadable" none none a absent
for bad in cut list empty two nothing; do
  refused "$bad is not one JSON object with entries" none none a "$bad"
done
refused "no file to join" none none
refused "these entries are not JSON objects: h" none none a bare
refused "unused lists entries that no file has: nowhere" unused none a b
refused "these entries have another condition than expected: j" none none a branch
refused "these entries have another condition than expected: k" none none a false
refused "these entries have another condition than expected: a" exception-for-a none a b
for bad in absent cut list two nothing no-reason no-condition empty-reason; do
  refused "$bad does not give each exception a condition and a reason" "$bad" none a b
done
