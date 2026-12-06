#!/bin/sh
# Sent with `ssh … sh -s <remote-install-nix.sh` after the repository's
# scripts/bootstrap directory was unpacked to /tmp/burst/bootstrap. Runs the
# repository's own installer, as root where sudo allows it, and prints the
# seconds it took. The installer installs root-only Nix with no daemon where
# no systemd runtime exists, and stops as non-root there (its own text says why).
set -eu
start=$(date +%s)
if [ "$(id -u)" -eq 0 ]; then
  bash /tmp/burst/bootstrap/install-nix.sh
elif sudo -n true 2>/dev/null; then
  sudo -n bash /tmp/burst/bootstrap/install-nix.sh
else
  bash /tmp/burst/bootstrap/install-nix.sh
fi
echo "install-nix seconds: $(($(date +%s) - start))"
