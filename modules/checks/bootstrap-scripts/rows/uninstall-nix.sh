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

row uninstall-nix-no-copy uninstall-nix linux
fixture receipt
run
