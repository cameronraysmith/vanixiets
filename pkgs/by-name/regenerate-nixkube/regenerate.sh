# regenerate-nixkube [COMMIT]: writes modules/kubernetes/nixkube/nixkube.yaml of
# the checkout it is run in from that commit of github:nixidae/nixkube, by
# default the one the file names. From the same commit it writes nixkube's
# entries in modules/kubernetes/images.json, with one hash per processor. Needs
# the internet. With no argument, an unchanged working tree afterwards shows
# that both files are what the commit gives. Take commits from nixkube's branch
# `tested`: only those have a published image. An entry of the images files
# without `hashes` gets them, by the digest it names.
root=$(vanixiets-root)
cd "$root/modules/kubernetes"
commit=${1:-$(sed -n '1s/.*nixkube //p' nixkube/nixkube.yaml)}

# pin NAME TAG DIGEST: the image's entry.
pin() {
  local system arch hash hashes='{}'
  for system in x86_64-linux aarch64-linux; do
    case $system in x86_64-linux) arch=amd64 ;; *) arch=arm64 ;; esac
    hash=$(nix-prefetch-docker --os linux --arch "$arch" --image-name "$1" --image-digest "$3" \
      --image-tag "$2" --final-image-name "$1" --final-image-tag "$2" --json --quiet | jq -r .hash)
    hashes=$(jq --arg system "$system" --arg hash "$hash" '.[$system] = $hash' <<< "$hashes")
  done
  jq -n --arg name "$1" --arg tag "$2" --arg digest "$3" --argjson hashes "$hashes" \
    '{imageName: $name, imageDigest: $digest, finalImageTag: $tag, $hashes}'
}

manifest=$(nix --extra-experimental-features 'nix-command flakes' eval --raw --impure --builders '' \
  --option allow-import-from-derivation false --file "$render" --apply "render: render { commit = \"$commit\"; }")
images=$(grep -o '"image":"[^"]*"' <<< "$manifest" | cut -d '"' -f 4 | sort -u)
# Of the images already listed, those of the manifest before this one go.
others=$(jq --rawfile old nixkube/nixkube.yaml \
  'map(select("\(.imageName):\(.finalImageTag)" as $image | $old | contains($image) | not))' images.json)
entries=$(
  for image in $images; do
    pin "${image%:*}" "${image##*:}" \
      "$(skopeo --override-os linux --override-arch amd64 inspect --format '{{.Digest}}' "docker://$image")"
  done
)
printf '# Written by regenerate.sh from nixkube %s\n%s\n' "$commit" "$manifest" > nixkube/nixkube.yaml
listed=$(jq -s --argjson others "$others" '$others + . | sort_by(.imageName)' <<< "$entries")
printf '%s\n' "$listed" > images.json

for file in images.json */images.json; do
  missing=$(jq -r '.[] | select(has("hashes") | not) | [.imageName, .finalImageTag, .imageDigest] | @tsv' "$file")
  [ -n "$missing" ] || continue
  complete=$(
    jq -c '.[] | select(has("hashes"))' "$file"
    while read -r name tag digest; do pin "$name" "$tag" "$digest"; done <<< "$missing"
  )
  jq -s 'sort_by(.imageName)' <<< "$complete" > "$file"
done
