set working-directory := '..'

import 'common.just'

github_repo := "cameronraysmith/vanixiets"

[default]
[private]
list:
    @just --list secrets

# Show existing secrets using sops
show:
    @sops -d secrets/shared.yaml
    @sops -d secrets/test.yaml

# Check secrets are available in sops environment.
check:
    @sops exec-env secrets/shared.yaml 'env | grep -E "GITHUB" | sed "s/=.*$/=***REDACTED***/"'

# Edit a sops encrypted file
edit file:
    @sops {{ file }}

# Show specific secret value from shared secrets
get key:
    @sops -d --extract '["{{ key }}"]' secrets/shared.yaml

# Run command with all shared secrets as environment variables
run +command:
    @sops exec-env secrets/shared.yaml '{{ command }}'

# Validate all sops encrypted files can be decrypted
validate:
    @for file in $(find secrets -name "*.yaml" -not -name ".sops.yaml"); do \
      echo "Testing: $file"; \
      sops -d "$file" > /dev/null && echo "  ● Valid" || echo "  ⊘ Failed"; \
    done

# Update github secrets for repo from environment variables
[env('PAGER', 'cat')]
ghsecrets repo=github_repo:
    gh secret list --repo={{ repo }}
    sops exec-env secrets/shared.yaml 'unset GITHUB_TOKEN && gh secret set CACHIX_AUTH_TOKEN --repo={{ repo }} --body="$CACHIX_AUTH_TOKEN"'
    sops exec-env secrets/shared.yaml 'unset GITHUB_TOKEN && gh secret set FAST_FORWARD_PAT --repo={{ repo }} --body="$FAST_FORWARD_PAT"'
    gh secret list --repo={{ repo }}

# Re-apply .sops.yaml's creation rules to every file in the legacy secrets/ tree
# (sops updatekeys). Run after changing an anchor or a rule's recipients; then
# `sops rotate --in-place` any file that lost a recipient. Clan's own sops store
# (sops/, vars/) is maintained with clan commands, not this recipe.
[doc("Re-apply .sops.yaml's creation rules to every file in the legacy secrets/ tree (sops updatekeys); the secrets guide's procedure for changing recipients and rotating keys uses it")]
update-all-keys:
    fd -e yaml -e json -e enc . secrets/ -x sops updatekeys -y {}

# The age private key exists only in the pipe into sops; only ciphertext is
# written, first to a temporary file and then moved onto the target, so a
# failure leaves the previous target untouched and no plaintext on disk.
# Usage: just secrets provision-bridge-key <sops-identity> [bw-item-name]
# Examples:
#   just secrets provision-bridge-key raquel              -> looks up sops-raquel-user-ssh
# just secrets provision-bridge-key crs58 sops-admin-user-ssh  -> uses explicit item name
[doc("Encrypt a user's Bitwarden-derived age key to the NixOS bridge recipients (secrets/bridge/<identity>-age-key.enc), for home-manager key delivery on NixOS")]
provision-bridge-key identity bw_item=("sops-" + identity + "-user-ssh"):
    #!/usr/bin/env bash
    set -euo pipefail

    if ! command -v bw &>/dev/null; then
      echo "Error: bw (Bitwarden CLI) not found in PATH" >&2
      exit 1
    fi

    if [ -z "${BW_SESSION:-}" ]; then
      echo "Error: BW_SESSION not set. Run:" >&2
      echo "  bw login          # if not logged in" >&2
      echo "  export BW_SESSION=\$(bw unlock --raw)" >&2
      exit 1
    fi

    mkdir -p secrets/bridge
    target="secrets/bridge/{{ identity }}-age-key.enc"
    tmp=$(mktemp)
    trap 'rm -f "$tmp"' EXIT

    echo "Encrypting the age key derived from Bitwarden item {{ bw_item }} to the bridge recipients..."
    bw get item "{{ bw_item }}" 2>/dev/null \
      | jq -er '.sshKey.privateKey' \
      | ssh-to-age -private-key \
      | sops encrypt --filename-override "$target" --input-type binary --output-type binary /dev/stdin \
      > "$tmp"

    if ! jq -e '.sops.age | length > 0' "$tmp" >/dev/null 2>&1; then
      echo "Error: sops produced no encrypted envelope; $target left unchanged" >&2
      exit 1
    fi
    mv "$tmp" "$target"

    echo "Bridge secret written to: $target"
    echo ""
    echo "Corresponding age public key:"
    bw get item "{{ bw_item }}" 2>/dev/null \
      | jq -r '.sshKey.publicKey' \
      | ssh-to-age
