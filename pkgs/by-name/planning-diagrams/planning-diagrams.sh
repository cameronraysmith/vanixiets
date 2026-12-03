# package.nix sets title_font.

root=$(git rev-parse --show-toplevel)
workspace=$root/docs/notes/planning/diagrams
build=$root/docs/notes/planning/build

# Pages of the PDF in order, as "view id|page title".
pages=(
  "repositories|Repositories"
  "ironstarToday|ironstar today"
  "ironstarPlanned|ironstar planned"
  "ironstarCached|ironstar with caches"
  "servers|Servers and services"
  "sequence|Sequence"
)

usage() {
  echo "usage: planning-diagrams validate|serve|pdf|gen" >&2
  exit 2
}

# The PDF is assembled in a temporary directory under build/ and moved into
# place, so a viewer that has it open reloads it whole.
pdf() {
  mkdir -p "$build"
  work=$(mktemp -d "$build/.pdf.XXXXXX")
  trap 'rm -rf "$work"' EXIT
  likec4 validate "$workspace"
  likec4 export png --project plan --flat --notation --notation-position bottom-left \
    -o "$work/png" "$workspace" >"$work/export.log" 2>&1 || {
    cat "$work/export.log" >&2
    exit 1
  }
  mkdir "$work/pages"
  pdfs=()
  for entry in "${pages[@]}"; do
    id=${entry%%|*}
    title=${entry#*|}
    # In a workspace of several projects LikeC4 writes each into its own directory.
    magick "$work/png/plan/$id.png" -background white -alpha remove -alpha off \
      -gravity north -splice 0x220 -font "$title_font" -pointsize 96 -fill '#222222' -annotate +0+60 "$title" \
      -bordercolor white -border 80 -units PixelsPerInch -density 144 "$work/pages/$id.pdf"
    pdfs+=("$work/pages/$id.pdf")
  done
  qpdf --empty --pages "${pdfs[@]}" -- "$work/big-picture.pdf"
  mv -f "$work/big-picture.pdf" "$build/big-picture.pdf"
  echo "rebuilt ${build#"$root"/}/big-picture.pdf ($(qpdf --show-npages "$build/big-picture.pdf") pages)"
}

# gen d2 and gen mermaid refuse a workspace of several projects, so each
# project is generated from its own directory.
gen() {
  rm -rf "$build/d2" "$build/mermaid"
  for project in plan stack; do
    likec4 gen d2 -o "$build/d2/$project" "$workspace/$project"
    likec4 gen mermaid -o "$build/mermaid/$project" "$workspace/$project"
  done
}

case ${1:-} in
validate) likec4 validate "$workspace" ;;
# BROWSER=none keeps vite from opening a browser; likec4 has no flag for it.
serve) BROWSER=none likec4 serve --port 5173 "$workspace" ;;
pdf) pdf ;;
gen) gen ;;
*) usage ;;
esac
