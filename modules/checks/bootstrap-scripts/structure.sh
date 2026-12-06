# shellcheck shell=bash
# Prints a finding for each script in DIR whose Makefile target is missing,
# takes prerequisites, or has a recipe other than the one line calling it.
# Usage: structure.sh MAKEFILE DIR
makefile=$1 dir=$2
for script in "$dir"/*.sh; do
  t=${script##*/}
  t=${t%.sh}
  want="	@bash scripts/bootstrap/$t.sh"
  report=$(awk -v t="$t" '
    /^[A-Za-z0-9_.-]+:/ {
      cur = substr($0, 1, index($0, ":") - 1)
      if (cur == t) {
        found = 1
        rest = substr($0, index($0, ":") + 1)
        sub(/##.*/, "", rest)
        gsub(/[ \t]/, "", rest)
        if (rest != "") print "prerequisites"
      }
      next
    }
    /^\t/ { if (cur == t) print "recipe " $0; next }
    /^#/ { next }
    { cur = "" }
    END { if (!found) print "missing" }
  ' "$makefile")
  recipes=$(printf '%s\n' "$report" | grep -c '^recipe ' || true)
  if printf '%s\n' "$report" | grep -qx missing; then
    echo "$t: scripts/bootstrap/$t.sh has no Makefile target"
    continue
  fi
  if printf '%s\n' "$report" | grep -qx prerequisites; then
    echo "$t: the target has prerequisites; its script runs whatever it composes"
  fi
  if [ "$recipes" -ne 1 ]; then
    echo "$t: $recipes recipe lines; expected one, \`${want#	}\`"
  elif [ "$(printf '%s\n' "$report" | sed -n 's/^recipe //p')" != "$want" ]; then
    echo "$t: the recipe is not \`${want#	}\`"
  fi
done
