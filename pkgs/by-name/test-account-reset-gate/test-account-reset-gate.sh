# reset, operator, root and passed are set above. The reset runs only when a
# clone run of darwin-test-account-reset recorded that this exact output
# passed, in a record the deploy account owns under a root no one else may
# write; anything else refuses before it runs. No clone test of that name is
# defined, so every run refuses.
out=${reset%/bin/*}
hash=$(basename "$out")
hash=${hash%%-*}
record=$passed/darwin-test-account-reset/$hash.json

refuse() {
  echo "test-account-reset: $1." >&2
  echo "The reset $out has not passed in a clone, and the clone test it needs, darwin-test-account-reset, is not defined in darwinVmTests.aarch64-darwin. Nothing was reset." >&2
  exit 1
}

owner_of() {
  stat -c %U -- "$1"
}

[ -d "$root" ] || refuse "$root does not exist"
[ "$(owner_of "$root")" = "$operator" ] || refuse "$root is owned by $(owner_of "$root"), not $operator"
mode=$(stat -c %a -- "$root")
((8#$mode & 8#022)) && refuse "$root has mode $mode, writable by others than $operator"
[ -f "$record" ] || refuse "there is no passing record $record"
[ "$(owner_of "$record")" = "$operator" ] || refuse "$record is owned by $(owner_of "$record"), not $operator"
named=$(jq -r '.output // ""' "$record") || refuse "$record is not JSON"
[ "$named" = "$out" ] || refuse "$record names ${named:-no output}, not $out"
outcome=$(jq -r '.outcome // ""' "$record")
[ "$outcome" = passed ] || refuse "$record holds outcome ${outcome:-none}, not passed"

exec "$reset" "$@"
