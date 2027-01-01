#!/usr/bin/env bash
# Checks that the invoking user's age key decrypts secrets/shared.yaml, which
# only the root keys and the recovery key read.
# Runs before the devShell is entered, under the system bash, which is 3.2
# on macOS. Reads HOME for ~/.config/sops/age/keys.txt.
set -euo pipefail

cd "$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"

printf "\nChecking secrets access...\n\n"
if [ ! -f ~/.config/sops/age/keys.txt ]; then
  printf "⊘ No age key found. Generate your home key on this computer, never from an SSH key:\n"
  printf "  see 'Workstation age key' in packages/docs/src/content/docs/guides/secrets-management.md\n"
  exit 1
fi
if nix develop --accept-flake-config --command sops -d secrets/shared.yaml >/dev/null 2>&1; then
  printf "● Successfully decrypted shared secrets!\n"
  printf "You have proper access to the secrets system\n"
else
  printf "⊘ Cannot decrypt shared secrets\n"
  printf "A home key cannot: only the root keys and the recovery key open secrets/shared.yaml.\n"
  printf "To check your own secrets, run in the development environment:\n"
  printf "  export SOPS_AGE_KEY_FILE=~/.config/sops/age/keys.txt\n"
  printf "  sops -d secrets/home-manager/users/<user>/secrets.yaml >/dev/null && echo ok\n"
  printf "\nThe public half of your key, which .sops.yaml has to name:\n"
  age-keygen -y ~/.config/sops/age/keys.txt || true
  exit 1
fi
