# vanixiets-secrets <subcommand> [args], run from the repository root.
# The legacy sops tree is secrets/; clan's own store (sops/, vars/) is
# maintained with clan commands, not this program.

usage() {
  cat >&2 <<'EOF'
usage: vanixiets-secrets <subcommand> [args]
  show                                  decrypt secrets/shared.yaml and secrets/test.yaml to stdout
  check                                 list the GITHUB variable names secrets/shared.yaml sets, never their values
  validate                              try to decrypt every sops file under secrets/
  update-all-keys                       re-apply .sops.yaml's creation rules to every file under secrets/
  ghsecrets <owner/repo>                set the repository's GitHub secrets from secrets/shared.yaml
  provision-bridge-key <identity> [bw-item]
                                        encrypt a Bitwarden-derived age key to secrets/bridge/<identity>-age-key.enc
EOF
  exit 2
}

show() {
  sops -d secrets/shared.yaml
  sops -d secrets/test.yaml
}

# jq reads the names from its own environment; values never leave it.
check() {
  sops exec-env secrets/shared.yaml "jq -nr 'env | keys[] | select(test(\"GITHUB\")) | . + \"=***REDACTED***\"'"
}

validate() {
  find secrets -name '*.yaml' -not -name '.sops.yaml' -print0 | sort -z | while IFS= read -r -d '' file; do
    echo "Testing: $file"
    if sops -d "$file" >/dev/null; then
      echo "  ● Valid"
    else
      echo "  ⊘ Failed"
    fi
  done
}

update_all_keys() {
  fd -e yaml -e json -e enc . secrets/ -x sops updatekeys -y '{}'
}

# Each value goes to gh on stdin, never on its argv; GITHUB_TOKEN from
# shared.yaml is unset so gh uses the caller's own login.
ghsecrets() {
  [ "$#" -eq 1 ] || usage
  local repo="$1" name
  export PAGER=cat
  gh secret list --repo "$repo"
  for name in CACHIX_AUTH_TOKEN FAST_FORWARD_PAT; do
    GH_REPO="$repo" sops exec-env secrets/shared.yaml "unset GITHUB_TOKEN; printf %s \"\$$name\" | gh secret set $name"
  done
  gh secret list --repo "$repo"
}

# The age private key exists only in the pipe into sops; only ciphertext is
# written, first to a temporary file and then moved onto the target, so a
# failure leaves the previous target untouched and no plaintext on disk.
provision_bridge_key() {
  if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then usage; fi
  local identity="$1"
  local bw_item="${2:-sops-$identity-user-ssh}"

  if [ -z "${BW_SESSION:-}" ]; then
    echo "Error: BW_SESSION not set. Run:" >&2
    echo "  bw login          # if not logged in" >&2
    echo "  export BW_SESSION=\$(bw unlock --raw)" >&2
    exit 1
  fi

  mkdir -p secrets/bridge
  local target="secrets/bridge/$identity-age-key.enc"
  tmp=$(mktemp)
  trap 'rm -f "$tmp"' EXIT

  echo "Encrypting the age key derived from Bitwarden item $bw_item to the bridge recipients..."
  bw get item "$bw_item" 2>/dev/null \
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
  bw get item "$bw_item" 2>/dev/null \
    | jq -r '.sshKey.publicKey' \
    | ssh-to-age
}

[ "$#" -ge 1 ] || usage
subcommand="$1"
shift
case "$subcommand" in
  show) [ "$#" -eq 0 ] || usage; show ;;
  check) [ "$#" -eq 0 ] || usage; check ;;
  validate) [ "$#" -eq 0 ] || usage; validate ;;
  update-all-keys) [ "$#" -eq 0 ] || usage; update_all_keys ;;
  ghsecrets) ghsecrets "$@" ;;
  provision-bridge-key) provision_bridge_key "$@" ;;
  *) usage ;;
esac
