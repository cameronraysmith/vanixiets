#!/usr/bin/env bash
# Installs Nix and then direnv, each in its own process, and prints the
# next steps. Runs before Nix and make exist, under the system bash, which
# is 3.2 on macOS. Reads what install-nix.sh reads.
set -euo pipefail

here=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
"$BASH" "$here/install-nix.sh"
"$BASH" "$here/install-direnv.sh"

printf "\n● Bootstrap of nix and direnv complete!\n\n"
printf "Next steps:\n"
echo "1. Start a new shell session (to load nix in PATH)"
echo "2. Run 'make verify' to check your installation"
echo "3. Derive your sops age key from your Bitwarden SSH key (first time only):"
echo "   see 'Workstation age key' in packages/docs/src/content/docs/guides/secrets-management.md"
echo "4. Run 'nix develop' to enter the development environment"
echo ""
printf "Optional: Auto-activate development environment with direnv\n"
echo "  - See https://direnv.net/docs/hook.html to add direnv to your shell"
echo "  - Start a new shell session"
echo "  - cd out and back into the project directory"
echo "  - Run 'direnv allow' to activate"
echo ""
printf "For detailed documentation, see docs/new-user-host.md\n"
