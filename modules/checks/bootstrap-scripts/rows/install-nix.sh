# shellcheck shell=bash
private() {
  stub mktemp '-d *' 0 @mktemp
}

downloads() {
  private
  stub curl '*-o *' 0 @installer
  stub sleep
}

installer() {
  # shellcheck disable=SC2154 # row in the harness sets rowdir
  echo "$rowdir/tmp/nix-installer.1/nix-installer"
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

row install-nix-darwin-arm64 install-nix any
platform Darwin arm64
downloads
run

row install-nix-darwin-version-override install-nix any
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
private
stub curl '*' 22 ''
stub sleep
run

row install-nix-install-fails-once install-nix any
platform Darwin arm64
downloads
rule "$(installer)" 'install *' 1,0
run

row install-nix-interrupted install-nix any
platform Darwin arm64
downloads
rule "$(installer)" 'install *' 1 @interrupt
run

row install-nix-honours-tmpdir install-nix any
platform Darwin arm64
downloads
setenv TMPDIR=/private/user-tmp/
run

row install-nix-hostile-tmp install-nix linux
platform Linux x86_64
fixture systemd
fixture hostile
downloads
run
