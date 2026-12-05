usage="usage: record-kernel-module-sources [repository]"
case "${1:-}" in -h | --help) echo "$usage"; exit 0 ;; esac

# Builds each module's source manifest for pyrite's kernel from the given
# checkout and writes it over that checkout's record. Run only after
# revalidating as pkgs/kernel-modules/README.md says.
repo=$(realpath "${1:-.}")
if [ "$(git -C "$repo" rev-parse --show-toplevel 2>/dev/null)" != "$repo" ] ||
  [ ! -f "$repo/pkgs/kernel-modules/README.md" ]; then
  echo "record-kernel-module-sources: $repo is not the root of a vanixiets checkout" >&2
  echo "$usage" >&2
  exit 2
fi
for module in snd-hda-macbookpro hci-uart-macbook; do
  manifest=$(nix build --no-link --print-out-paths \
    "$repo#checks.x86_64-linux.kernel-module-source-gate.manifests.$module")
  install -m 644 "$manifest/sources.json" "$repo/pkgs/kernel-modules/$module.sources.json"
  echo "recorded pkgs/kernel-modules/$module.sources.json"
done
