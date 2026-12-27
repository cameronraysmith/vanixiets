# join-effect-secrets <out> <file>...
#
# Writes the entries of several nixbot secrets files, each one JSON object,
# into one. It refuses, and leaves no <out>, when a file is missing or is not
# such an object, or when two files name the same entry, since nixbot would
# then hand out one of the two and nobody would notice. No message quotes a
# file's content.
out=${1:?usage: join-effect-secrets <out> <file>...}
shift

refuse() {
  echo "join-effect-secrets: $*" >&2
  exit 1
}

umask 077
rm -f "$out"
[ $# -gt 0 ] || refuse "no file to join"
for file in "$@"; do
  [ -r "$file" ] || refuse "$file is missing or unreadable"
  jq -es 'length == 1 and (.[0] | type == "object" and length > 0)' "$file" >/dev/null 2>&1 ||
    refuse "$file is not one JSON object with entries"
done
twice=$(jq -rs '[.[] | keys[]] | group_by(.) | map(select(length > 1)[0]) | join(", ")' "$@")
[ -z "$twice" ] || refuse "more than one file has the entry $twice"
jq -s add "$@" >"$out.new"
mv "$out.new" "$out"
