# join-effect-secrets <out> <exceptions> <names> <file>...
#
# Writes the entries of several nixbot secrets files, each one JSON object,
# into one. It refuses, and leaves no <out>, when a file is missing or is not
# such an object, or when two entries would have the same name, since nixbot
# would then hand out one of the two and nobody would notice. No message quotes
# a file's content.
#
# <names>, a JSON object of { "<entry>": "<new name>" }, gives an entry the name
# that the effect asks for. An entry it does not list keeps its own. It refuses
# a name for an entry that no file has.
#
# nixbot gives an entry without a condition to every run, that of a pushed tag
# included, so each entry leaves here with one: "isDefaultBranch", or what
# <exceptions> says, a JSON object of { "<new name>": { "condition": …,
# "reason": "…" } }. It refuses an exception that no file has, and an entry that
# came with another condition than the one it would get.
usage="usage: join-effect-secrets <out> <exceptions> <names> <file>..."
out=${1:?$usage}
exceptions=${2:?$usage}
names=${3:?$usage}
shift 3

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
jq -es 'length == 1 and (.[0] | type == "object" and all(.[]; type == "string" and length > 0))' \
  "$names" >/dev/null 2>&1 ||
  refuse "$names does not give each entry a name"
[ $# -gt 0 ] || refuse "no file to join"
for file in "$@"; do
  [ -r "$file" ] || refuse "$file is missing or unreadable"
  jq -es 'length == 1 and (.[0] | type == "object" and length > 0)' "$file" >/dev/null 2>&1 ||
    refuse "$file is not one JSON object with entries"
done

# entries: every entry of every file as { key, value }, under its new name.
definitions='
  def entries: .[] | to_entries[] | .key |= ($names[0][.] // .);
  def expected($name): if $exceptions[0] | has($name) then $exceptions[0][$name].condition else "isDefaultBranch" end;
'
# over <program> <file>...: <program> over all the files.
over() {
  program=$1
  shift
  jq -rs --slurpfile exceptions "$exceptions" --slurpfile names "$names" "$definitions$program" "$@"
}
twice=$(over '[entries.key] | group_by(.) | map(select(length > 1)[0]) | join(", ")' "$@")
[ -z "$twice" ] || refuse "more than one entry would be $twice"
shapeless=$(over '[entries | select(.value | type != "object").key] | join(", ")' "$@")
[ -z "$shapeless" ] || refuse "these entries are not JSON objects: $shapeless"
unnamed=$(over '($names[0] | keys) - [.[] | keys[]] | join(", ")' "$@")
[ -z "$unnamed" ] || refuse "$names lists entries that no file has: $unnamed"
unused=$(over '($exceptions[0] | keys) - [entries.key] | join(", ")' "$@")
[ -z "$unused" ] || refuse "$exceptions lists entries that no file has: $unused"
other=$(over '[entries | select(.value.condition != null and .value.condition != expected(.key)).key] | join(", ")' "$@")
[ -z "$other" ] || refuse "these entries have another condition than expected: $other"
over '[entries | .value.condition = expected(.key)] | from_entries' "$@" >"$out.new"
mv "$out.new" "$out"
