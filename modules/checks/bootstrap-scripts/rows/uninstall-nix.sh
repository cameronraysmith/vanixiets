# shellcheck shell=bash
row uninstall-nix-no-receipt uninstall-nix linux
run

row uninstall-nix-prompts uninstall-nix linux
fixture receipt
fixture installer
run

row uninstall-nix-confirm uninstall-nix linux
fixture receipt
fixture installer
makevar CONFIRM=1
run

row uninstall-nix-uninstaller-fails uninstall-nix linux
fixture receipt
fixture installer
rule /nix/nix-installer 'uninstall*' 3
run

row uninstall-nix-fallback uninstall-nix linux
fixture receipt
platform Linux aarch64
stub mktemp '-d *' 0 @mktemp
stub curl '*-o *' 0 @installer
run

row uninstall-nix-fallback-version-override uninstall-nix linux
fixture receipt
platform Darwin arm64
stub mktemp '-d *' 0 @mktemp
stub curl '*-o *' 0 @installer
makevar NIX_INSTALLER_VERSION=2.36.0
makevar CONFIRM=1
run

row uninstall-nix-fallback-download-fails uninstall-nix linux
fixture receipt
platform Linux x86_64
stub mktemp '-d *' 0 @mktemp
stub curl '*' 22 ''
run

row uninstall-nix-fallback-unsupported-platform uninstall-nix linux
fixture receipt
platform Linux riscv64
stub curl
run

row uninstall-nix-fallback-hostile-tmp uninstall-nix linux
fixture receipt
fixture hostile
platform Darwin arm64
stub mktemp '-d *' 0 @mktemp
stub curl '*' 23 ''
makevar CONFIRM=1
run
