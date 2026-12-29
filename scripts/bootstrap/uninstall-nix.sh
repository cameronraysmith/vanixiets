#!/usr/bin/env bash
# Uninstalls Nix by reverting the plan nix-installer recorded in
# /nix/receipt.json. Runs under the system bash, which is 3.2 on macOS.
# Reads CONFIRM (1 skips the uninstaller's prompt).
set -euo pipefail

# Not part of bootstrap, but the pair composes to the identity, which is how
# a new release of the installer is verified on a real host:
#   make uninstall-nix CONFIRM=1 && make bootstrap && make verify
CONFIRM=${CONFIRM-}

echo "Uninstalling Nix..."
# nix-installer reverses exactly the plan it recorded in /nix/receipt.json
# (src/cli/subcommand/uninstall.rs); removing /nix by hand leaves the build
# users, the daemon unit and the shell profile snippets behind.
if [ ! -e /nix/receipt.json ]; then
  if [ -e /nix ]; then
    echo "No install receipt at /nix/receipt.json, but /nix exists: this Nix was not installed by nix-installer, so refusing to guess at how to remove it."
    exit 1
  fi
  echo "Nix is not installed."
  exit 0
fi

# The receipt is version-checked, and a binary older than the plan refuses
# it, so only the copy that the install left is used. No sudo: the installer
# re-executes itself under sudo (src/cli/mod.rs:133-141).
UNINSTALLER=/nix/nix-installer
if [ ! -x "$UNINSTALLER" ]; then
  echo "The installer's copy at $UNINSTALLER is gone. /nix/receipt.json names its version; run 'uninstall' with that release from https://github.com/NixOS/nix-installer/releases."
  exit 1
fi
if [ "$CONFIRM" = "1" ]; then
  "$UNINSTALLER" uninstall --no-confirm
else
  "$UNINSTALLER" uninstall
fi
