#!/usr/bin/env bash
# Checks that the invoking user's age key decrypts secrets/shared.yaml.
# Runs before the devShell is entered, under the system bash, which is 3.2
# on macOS. Reads HOME for ~/.config/sops/age/keys.txt.
set -euo pipefail

cd "$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"

printf "\nChecking secrets access...\n\n"
if [ ! -f ~/.config/sops/age/keys.txt ]; then
  printf "⊘ No age key found. Derive it from your Bitwarden SSH key:\n"
  printf "  see 'Workstation age key' in packages/docs/src/content/docs/guides/secrets-management.md\n"
  exit 1
fi
if nix develop --accept-flake-config --command sops -d secrets/shared.yaml >/dev/null 2>&1; then
  printf "● Successfully decrypted shared secrets!\n"
  printf "You have proper access to the secrets system\n"
else
  printf "⊘ Cannot decrypt shared secrets\n"
  printf "Possible reasons:\n"
  printf "1. Admin hasn't added your key to .sops.yaml yet\n"
  printf "2. Admin hasn't run 'sops updatekeys' after adding you\n"
  printf "3. Your age key is incorrect\n"
  printf "\nSend your public key to admin:\n"
  age-keygen -y ~/.config/sops/age/keys.txt || true
  exit 1
fi
