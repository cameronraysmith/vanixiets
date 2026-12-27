# join-effect-secrets <out> <exceptions> <file>...
#
# Writes the entries of several nixbot secrets files, each one JSON object,
# into one. It refuses, and leaves no <out>, when a file is missing or is not
# such an object, or when two files name the same entry, since nixbot would
# then hand out one of the two and nobody would notice. No message quotes a
# file's content.
#
# nixbot gives an entry without a condition to every run, that of a pushed tag
# included, so each entry leaves here with one: "isDefaultBranch", or what
# <exceptions> says, a JSON object of { "<entry>": { "condition": …, "reason":
# "…" } }. It refuses an exception that no file has, and an entry that came
# with another condition than the one it would get.
out=${1:?usage: join-effect-secrets <out> <exceptions> <file>...}
exceptions=${2:?usage: join-effect-secrets <out> <exceptions> <file>...}
shift 2

refuse() {
  echo "join-effect-secrets: $*" >&2
  exit 1
}

umask 077
rm -f "$out"
jq -es 'length == 1 and (.[0] | type == "object" and all(.[];
  type == "object" and .condition != null and (.reason | type == "string" and length > 0)))' \
  "$exceptions" >/dev/null 2>&1 ||
  refuse "$exceptions does not give each exception a condition and a reason"
[ $# -gt 0 ] || refuse "no file to join"
for file in "$@"; do
  [ -r "$file" ] || refuse "$file is missing or unreadable"
  jq -es 'length == 1 and (.[0] | type == "object" and length > 0)' "$file" >/dev/null 2>&1 ||
    refuse "$file is not one JSON object with entries"
done
twice=$(jq -rs '[.[] | keys[]] | group_by(.) | map(select(length > 1)[0]) | join(", ")' "$@")
[ -z "$twice" ] || refuse "more than one file has the entry $twice"
shapeless=$(jq -rs '[.[] | to_entries[] | select(.value | type != "object").key] | join(", ")' "$@")
[ -z "$shapeless" ] || refuse "no JSON object is the entry $shapeless"
unused=$(jq -rs --slurpfile exceptions "$exceptions" '($exceptions[0] | keys) - [.[] | keys[]] | join(", ")' "$@")
[ -z "$unused" ] || refuse "$exceptions names what no file has: $unused"
# shellcheck disable=SC2016
expected='def expected($name): if $exceptions[0] | has($name) then $exceptions[0][$name].condition else "isDefaultBranch" end;'
other=$(jq -rs --slurpfile exceptions "$exceptions" "$expected"'
  [.[] | to_entries[] | select(.value.condition != null and .value.condition != expected(.key)).key] | join(", ")' "$@")
[ -z "$other" ] || refuse "another condition than expected has the entry $other"
jq -s --slurpfile exceptions "$exceptions" "$expected"'
  add | with_entries(.value.condition = expected(.key))' "$@" >"$out.new"
mv "$out.new" "$out"
