#!/usr/bin/env bash
# Installs the Xcode Command Line Tools and Homebrew on a Mac.
# Runs before Nix and make exist, under the system bash, which is 3.2.
set -euo pipefail

printf "Installing darwin prerequisites...\n\n"
printf "Step 1: Xcode Command Line Tools\n"
if xcode-select -p &>/dev/null; then
  printf "  ● Xcode CLI tools already installed\n"
else
  printf "  Installing Xcode CLI tools (this will open a dialog)...\n"
  xcode-select --install || true
  printf "  ⏳ Wait for installation to complete, then re-run this target\n"
  exit 1
fi
printf "\nStep 2: Homebrew\n"
if command -v brew &>/dev/null; then
  printf "  ● Homebrew already installed\n"
else
  printf "  Installing Homebrew...\n"
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
fi
printf "\n● Darwin prerequisites complete!\n"
printf "Next: Run 'make bootstrap' to install Nix\n"
