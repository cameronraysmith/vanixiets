#!/usr/bin/env bash
# Installs Nix, unless there is one, and then direnv, and prints the next
# steps. Runs before Nix and make exist, under the system bash, which is 3.2 on
# macOS.
set -euo pipefail

here=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
"$BASH" "$here/../bootstrap.sh" --with-direnv

printf "\n● Bootstrap of nix and direnv complete!\n\n"
printf "Next steps:\n"
echo "1. Start a new shell session (to load nix in PATH)"
echo "2. Run 'make verify' to check your installation"
echo "3. Run 'nix develop' to enter the development environment"
echo "4. In it, generate your home key on this computer (first time only), never from an SSH key:"
echo "   see 'Workstation age key' in packages/docs/src/content/docs/guides/secrets-management.md"
echo ""
printf "To enter it whenever you go into this directory, run 'direnv allow' here once.\n"
