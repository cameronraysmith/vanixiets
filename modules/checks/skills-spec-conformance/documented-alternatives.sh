# documented-alternatives.sh INDEX SKILL...
#
# INDEX is the directory of the preferred-stack skill, each SKILL a skill's
# directory. A tool is a documented alternative when a table row of INDEX has it
# alone in the second column and "Documented alternative" in the third. A
# skill's frontmatter may name such a tool as a whole word only if one of these
# holds:
# - the frontmatter also says "documented alternative";
# - the skill's own name contains the tool's;
# - a three-column row of INDEX gives the tool as the choice for a role and
#   names the skill as that role's owner.
set -euo pipefail

index=$1
shift

tools=$(awk -F'|' '
  $4 ~ /^ *Documented alternative *$/ { gsub(/^ +| +$/, "", $3); print $3 }
' "$index"/*.md)
if [ -z "$tools" ]; then
  echo "no table row in $index has the state \"Documented alternative\"" >&2
  exit 1
fi

status=0
for skill in "$@"; do
  name=$(basename "$skill")
  front=$(awk '/^---$/ { n++; next } n == 1' "$skill/SKILL.md" | tr '\n' ' ')
  if grep -qi 'documented alternative' <<<"$front"; then
    continue
  fi
  while IFS= read -r tool; do
    grep -qwF -- "$tool" <<<"$front" || continue
    case "${name,,}" in *"${tool,,}"*) continue ;; esac
    if awk -F'|' -v tool="$tool" -v owner="\`$name\`" '
      NF == 5 && index($3, tool) && index($4, owner) { found = 1 }
      END { exit !found }
    ' "$index"/*.md; then
      continue
    fi
    echo "FAIL: $name names $tool in its frontmatter without calling it a documented alternative" >&2
    status=1
  done <<<"$tools"
done
exit "$status"
