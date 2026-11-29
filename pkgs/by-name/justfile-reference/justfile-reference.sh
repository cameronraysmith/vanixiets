# Generate the justfile recipe reference page from `just --dump` of the justfile
# in the current directory: printed, or written to the path given.
page=$(just --justfile justfile --working-directory . --dump --dump-format json | jq -r -f "$JUSTFILE_REFERENCE_JQ")
if [ "$#" -eq 0 ]; then
  printf '%s\n' "$page"
else
  printf '%s\n' "$page" >"$1"
  echo "wrote $1"
fi
