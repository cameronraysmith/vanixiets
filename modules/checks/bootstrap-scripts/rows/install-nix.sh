# shellcheck shell=bash
downloads() {
  stub curl '*-o /tmp/nix-installer' 0 @installer
  stub sleep
}

row install-nix-present install-nix any
stub nix
run

row install-nix-unsupported-platform install-nix any
platform Darwin x86_64
run

row install-nix-no-systemd-not-root install-nix any
platform Linux x86_64
stub id '-u' 0 1000
setenv SYSTEMD_RUNTIME_DIR=/nonexistent/systemd
run

row install-nix-darwin-arm64 install-nix tmp
platform Darwin arm64
downloads
run

row install-nix-darwin-version-override install-nix tmp
platform Darwin arm64
downloads
makevar NIX_INSTALLER_VERSION=2.36.0
run

row install-nix-linux-x86_64-systemd install-nix linux
platform Linux x86_64
fixture systemd
downloads
run

row install-nix-linux-aarch64-systemd install-nix linux
platform Linux aarch64
fixture systemd
downloads
run

row install-nix-linux-x86_64-no-systemd-root install-nix linux
platform Linux x86_64
stub id '-u' 0 0
downloads
run

row install-nix-linux-systemd-dir-override install-nix linux
platform Linux x86_64
stub id '-u' 0 0
fixture systemd
makevar SYSTEMD_RUNTIME_DIR=/nonexistent/systemd
downloads
run

row install-nix-download-fails install-nix linux
platform Linux x86_64
fixture systemd
stub curl '*' 22 ''
stub sleep
run

row install-nix-install-fails-once install-nix tmp
platform Darwin arm64
downloads
rule /tmp/nix-installer 'install *' 1,0
run
