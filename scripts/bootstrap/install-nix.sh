#!/usr/bin/env bash
# Installs Nix with the pinned NixOS/nix-installer release unless nix is
# already on PATH. Runs before Nix and make exist, under the system bash,
# which is 3.2 on macOS. Reads NIX_INSTALLER_VERSION (default: the pin in
# nix-installer-version beside this script) and SYSTEMD_RUNTIME_DIR
# (default /run/systemd/system), which exists so both branches of the
# systemd test can be exercised on a host that does not match.
set -euo pipefail

# The installer tag tracks the Nix it embeds (flake.nix: nix.url =
# github:NixOS/nix/<tag>), so the pin is also the Nix bootstrap lands. The
# 2.x line is current: NixOS/nix-installer removed its 3.x tags.
here=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
NIX_INSTALLER_VERSION=${NIX_INSTALLER_VERSION-$(<"$here/nix-installer-version")}

# From 2.34.4 nix-installer writes flakes into /etc/nix/nix.conf only with
# --enable-flakes (src/action/common/place_nix_configuration.rs:105-112,
# src/settings.rs:193-204); --no-confirm suppresses the only other route,
# a prompt. install-direnv.sh resolves nixpkgs#direnv and verify.sh runs
# 'nix flake --help', and every host declares nix-command and flakes.
# auto-allocate-uids, which the darwin hosts add, is left out: alone it
# changes no build behaviour, and the first 'just activate' rewrites
# nix.conf from the host's own modules.
enable_flakes=--enable-flakes

# Nix trusts only root by default, and an untrusted user cannot use the
# flake's substituters and keys, so rebuilds everything from source. One
# admin group per platform convention (@admin darwin, @wheel NixOS, Fedora
# and Arch, @sudo Debian and Ubuntu), since none exists everywhere and nix
# ignores those that do not resolve; groups keep the value static for a
# second admin, and trusting a sudoer grants nothing new.
trusted_users="root @admin @wheel @sudo"

# A usable systemd runtime is detected by the single existence test that
# /run/systemd/system is present if and only if the machine booted under systemd
# (sd_booted(3)). nix-installer makes the same one test in check_systemd_active
# (src/planner/linux.rs:244-254) and names --init none in its own failure text.
SYSTEMD_RUNTIME_DIR=${SYSTEMD_RUNTIME_DIR-/run/systemd/system}

echo "Installing Nix..."
if command -v nix >/dev/null 2>&1; then
  echo "Nix is already installed."
  exit 0
fi

case "$(uname -s)-$(uname -m)" in
  Linux-x86_64) PLATFORM="x86_64-linux" ;;
  Linux-aarch64) PLATFORM="aarch64-linux" ;;
  Darwin-arm64) PLATFORM="aarch64-darwin" ;;
  *)
    echo "Unsupported platform: $(uname -s)-$(uname -m)"
    exit 1
    ;;
esac

# Either the three words of the planner or none: an empty element would reach
# the installer as an empty argument on every systemd host.
planner_args=()
case "$PLATFORM" in
  *-linux)
    if [ ! -d "$SYSTEMD_RUNTIME_DIR" ]; then
      if [ "$(id -u)" -ne 0 ]; then
        echo "Cannot install Nix: no systemd runtime at $SYSTEMD_RUNTIME_DIR, and this process is uid $(id -u) rather than root."
        echo ""
        echo "Without systemd the only mode this installer supports is 'install linux --init none', which creates a system-wide /nix and the build users but no daemon, leaving the store writable only by root. Running it as a non-root user does not fail early: nix-installer re-executes itself under sudo, and the Nix it leaves behind is unusable by uid $(id -u)."
        echo ""
        echo "A true single-user installation - /nix owned by the invoking user, no build users, no daemon - is not implemented by this bootstrap. Re-run as root, or install Nix manually:"
        echo "  https://nix.dev/manual/nix/stable/installation/installing-binary"
        exit 1
      fi
      echo "No systemd runtime at $SYSTEMD_RUNTIME_DIR; installing root-only Nix with no daemon."
      planner_args=(linux --init none)
    fi
    ;;
esac

# The release binary from GitHub directly: the Fastly CDN fails with HTTP
# 618, and the shell wrapper's template placeholders are unfilled in the
# raw source.
INSTALLER_URL="https://github.com/NixOS/nix-installer/releases/download/$NIX_INSTALLER_VERSION/nix-installer-$PLATFORM"
echo "Platform: $PLATFORM"
echo "Downloading from: $INSTALLER_URL"
# A fresh directory only this user can write. The installer re-executes
# itself under sudo from it, so the directory goes only once that exits.
tmp=${TMPDIR:-/tmp}
installer_dir=$(mktemp -d "${tmp%/}/nix-installer.XXXXXX")
trap 'rm -rf "$installer_dir"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
installer=$installer_dir/nix-installer
max_attempts=3
attempt=1
while [ "$attempt" -le "$max_attempts" ]; do
  echo "Attempt $attempt of $max_attempts..."
  if curl --proto '=https' --tlsv1.2 -sSf -L --retry 3 --retry-delay 5 \
    "$INSTALLER_URL" -o "$installer" && chmod +x "$installer"; then
    # ${a[@]+"${a[@]}"}: bash 3.2 under nounset rejects "${a[@]}" when a is empty.
    "$installer" install ${planner_args[@]+"${planner_args[@]}"} --no-confirm \
      "$enable_flakes" \
      --extra-conf "trusted-users = $trusted_users" && break
  fi
  attempt=$((attempt + 1))
  if [ "$attempt" -le "$max_attempts" ]; then
    echo "Download or install failed, waiting 10 seconds before retry..."
    sleep 10
  fi
done
if [ "$attempt" -gt "$max_attempts" ]; then
  echo "Failed to install nix after $max_attempts attempts"
  exit 1
fi
