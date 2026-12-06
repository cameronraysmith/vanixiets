#!/usr/bin/env bash
# Installs direnv into the invoking user's Nix profile.
# Runs in a shell that may predate the Nix install, so it loads the daemon
# profile itself; under the system bash, which is 3.2 on macOS.
set -euo pipefail

echo "Installing direnv..."
if command -v direnv >/dev/null 2>&1; then
  echo "direnv is already installed."
else
  # The daemon profile is Nix's own and is not written for nounset.
  set +u
  # shellcheck source=/dev/null
  . /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
  set -u
  nix profile install nixpkgs#direnv
fi
echo ""
echo "See https://direnv.net/docs/hook.html if you would like to add direnv to your shell"
