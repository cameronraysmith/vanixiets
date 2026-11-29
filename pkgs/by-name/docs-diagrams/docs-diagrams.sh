# docs-diagrams build: compile packages/docs/diagrams/*.typ with typst and the
# fleet map's views (topology/fleet.d2, topology/network.d2) with d2 into
# packages/docs/public/diagrams/, then optimize every SVG there with svgo.
# docs-diagrams topology: write the committed fleet map files under
# packages/docs/diagrams/topology/ from flake.lib.fleetTopology.files, which
# fleet-topology-fresh compares against. Both run from the repository root.

usage() {
  cat >&2 <<'EOF'
usage: docs-diagrams build
       docs-diagrams topology
Run from the repository root.
EOF
}

build() {
  echo "Compiling typst diagrams to SVG..."
  cd packages/docs/diagrams
  for typ in *.typ; do
    [ -f "$typ" ] || continue
    name="${typ%.typ}"
    echo "  $typ -> $name.svg"
    typst compile --format svg "$typ" "../public/diagrams/$name.svg"
  done
  echo "Rendering fleet topology views with d2..."
  for view in fleet network; do
    echo "  topology/$view.d2 -> topology-$view.svg"
    d2 --layout elk "topology/$view.d2" "../public/diagrams/topology-$view.svg"
  done
  echo "Optimizing SVGs with svgo..."
  cd ..
  for svg in public/diagrams/*.svg; do
    [ -f "$svg" ] || continue
    echo "  Optimizing $(basename "$svg")"
    svgo --quiet "$svg" -o "$svg"
  done
  echo "Done. Diagrams in packages/docs/public/diagrams/"
}

topology() {
  dir=packages/docs/diagrams/topology
  mkdir -p "$dir"
  names=$(nix eval --raw .#lib.fleetTopology.files --apply 'files: builtins.concatStringsSep "\n" (builtins.attrNames files)')
  while IFS= read -r name; do
    nix eval --raw ".#lib.fleetTopology.files.\"$name\"" >"$dir/$name"
    echo "  $dir/$name"
  done <<<"$names"
}

if [ "$#" -ne 1 ]; then
  usage
  exit 2
fi

case "$1" in
build | topology)
  if [ ! -d packages/docs/diagrams ]; then
    echo "docs-diagrams: packages/docs/diagrams not found; run from the repository root" >&2
    exit 1
  fi
  "$1"
  ;;
-h | --help)
  usage
  ;;
*)
  usage
  exit 2
  ;;
esac
