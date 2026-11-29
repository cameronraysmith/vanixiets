# apm-skills-index: print pkgs/by-name/apm-skills-compose/skills.json as the
# working tree's compose computes it: the skill directory names the compose
# emits, and the `nix hash path` of each remote (not first-party) skill, which
# the compose's tree oracle compares. --write writes it to that file instead.
# Runs from the repository root; new skill directories must be git-tracked first.

index=pkgs/by-name/apm-skills-compose/skills.json

usage() {
  cat >&2 <<'EOF'
usage: apm-skills-index [--write]
Run from the repository root.
EOF
}

write=false
case "$#:${1-}" in
  0:) ;;
  1:--write) write=true ;;
  *)
    usage
    exit 2
    ;;
esac

if [ ! -f "$index" ]; then
  echo "apm-skills-index: $index not found; run from the repository root" >&2
  exit 2
fi

out=$(nix build --no-link --print-out-paths .#apm-skills-compose.unindexed)
firstParty=$(nix eval --json .#apm-skills-compose.firstPartySkills)
names=$(find "$out/.claude/skills" -mindepth 1 -maxdepth 1 -type d -exec basename {} \; | LC_ALL=C sort | jq -R . | jq -s .)
remoteSkills=$(jq -r --argjson firstParty "$firstParty" '(. - $firstParty)[]' <<<"$names")
# Each hash is taken in this shell, not in a pipeline or command substitution
# where errexit does not apply, so a failed `nix hash path` stops before writing.
remote='{}'
while read -r n; do
  [ -n "$n" ] || continue
  hash=$(nix hash path "$out/.claude/skills/$n")
  remote=$(jq --arg n "$n" --arg hash "$hash" '. + {($n): $hash}' <<<"$remote")
done <<<"$remoteSkills"
json=$(jq -n --argjson names "$names" --argjson remote "$remote" '{names: $names, remote: $remote}')

if [ "$write" = true ]; then
  printf '%s\n' "$json" >"$index"
  echo "wrote $index ($(jq '.names | length' "$index") skills, $(jq '.remote | length' "$index") remote hashes)"
else
  printf '%s\n' "$json"
fi
