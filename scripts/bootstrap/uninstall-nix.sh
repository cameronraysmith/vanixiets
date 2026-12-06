#!/usr/bin/env bash
# Uninstalls Nix by reverting the plan nix-installer recorded in
# /nix/receipt.json. Runs under the system bash, which is 3.2 on macOS.
# Reads CONFIRM (1 skips the uninstaller's prompt) and, for the fallback
# download, NIX_INSTALLER_VERSION (default: nix-installer-version here).
set -euo pipefail

# Not part of bootstrap, but the pair composes to the identity, which is how
# a pin bump is verified on a real host:
#   make uninstall-nix CONFIRM=1 && make bootstrap && make verify
here=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
NIX_INSTALLER_VERSION=${NIX_INSTALLER_VERSION-$(<"$here/nix-installer-version")}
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
# it and names /nix/nix-installer as the fix (uninstall.rs:110-149), so the
# pinned release is only a fallback for a host whose copy is gone. No sudo:
# the installer re-executes itself under sudo (src/cli/mod.rs:133-141).
UNINSTALLER=/nix/nix-installer
if [ ! -x "$UNINSTALLER" ]; then
  case "$(uname -s)-$(uname -m)" in
    Linux-x86_64) PLATFORM="x86_64-linux" ;;
    Linux-aarch64) PLATFORM="aarch64-linux" ;;
    Darwin-arm64) PLATFORM="aarch64-darwin" ;;
    *)
      echo "Unsupported platform: $(uname -s)-$(uname -m)"
      exit 1
      ;;
  esac
  echo "No installer at /nix/nix-installer; falling back to the pinned $NIX_INSTALLER_VERSION release."
  # A fresh directory only this user can write. The installer re-executes
  # itself under sudo from it, so the directory goes only once that exits.
  tmp=${TMPDIR:-/tmp}
  installer_dir=$(mktemp -d "${tmp%/}/nix-installer.XXXXXX")
  trap 'rm -rf "$installer_dir"' EXIT
  trap 'exit 129' HUP
  trap 'exit 130' INT
  trap 'exit 143' TERM
  UNINSTALLER=$installer_dir/nix-installer
  if ! {
    curl --proto '=https' --tlsv1.2 -sSf -L --retry 3 --retry-delay 5 \
      "https://github.com/NixOS/nix-installer/releases/download/$NIX_INSTALLER_VERSION/nix-installer-$PLATFORM" \
      -o "$UNINSTALLER" && chmod +x "$UNINSTALLER"
  }; then
    echo "Failed to download the pinned $NIX_INSTALLER_VERSION release; nothing was run."
    exit 1
  fi
fi
if [ "$CONFIRM" = "1" ]; then
  "$UNINSTALLER" uninstall --no-confirm
else
  "$UNINSTALLER" uninstall
fi
